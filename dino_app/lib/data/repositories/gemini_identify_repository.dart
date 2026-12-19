import 'dart:typed_data';

import '../../models/id_result.dart';
import '../../models/identify_evidence.dart';
import '../../models/pbdb_taxon.dart';
import '../catalog/id_catalog.dart';
import '../services/gemini_vision_service.dart';
import '../services/identification_heuristics.dart';
import '../services/image_compressor.dart';
import '../services/candidate_verifier.dart';
import '../services/rock_lithology.dart';
import '../services/taxon_fact_mapper.dart';
import 'identify_repository.dart';
import 'taxon_repository.dart';

/// Gemini vision + PBDB enrichment, grounded on the merged Identify catalog.
class GeminiIdentifyRepository
    implements IdentifyRepository, SpecimenDescriptionRepository {
  factory GeminiIdentifyRepository({
    required GeminiVisionService vision,
    required TaxonRepository taxonRepository,
    required IdCatalog catalog,
    MockIdentifyRepository? fallback,
    ImageCompressor? compressor,
    CandidateVerifier? verifier,
  }) => GeminiIdentifyRepository._(
    vision,
    taxonRepository,
    catalog,
    fallback ?? MockIdentifyRepository(),
    compressor ?? const ImageCompressor(),
    verifier,
  );

  GeminiIdentifyRepository._(
    this._vision,
    this._taxonRepository,
    this._catalog,
    this._fallback,
    this._compressor,
    this._verifier,
  );

  final GeminiVisionService _vision;
  final TaxonRepository _taxonRepository;
  final IdCatalog _catalog;
  final MockIdentifyRepository _fallback;
  final ImageCompressor _compressor;
  final CandidateVerifier? _verifier;

  @override
  Future<IdResult> getMockResult(String imageId) {
    return _fallback.getMockResult(imageId);
  }

  @override
  Future<IdResult> identifyDescription(String description) async {
    final normalized = description.trim();
    if (normalized.isEmpty) {
      throw GeminiVisionException('Describe the specimen or choose a photo.');
    }
    final initial = await _vision.identifyDescription(
      description: normalized,
      catalogGenera: _catalog.genusNames,
    );
    final vision = _assessmentForClassifications(initial);
    final classifications = _classificationsFor(vision);
    if (vision.assessment == IdentifyAssessment.mayNotBeFossil) {
      return _rockResult(
        GeminiVisionResult(
          assessment: IdentifyAssessment.mayNotBeFossil,
          rockType: vision.rockType,
          reason: vision.reason ?? 'Based on the description only.',
          confidence: vision.confidence,
          classifications: classifications,
        ),
      );
    }
    if (vision.candidates.isEmpty) {
      return IdResult(
        id: 'description-uncertain',
        specimenImage: 'assets/images/fossil_ammonite.png',
        confidenceLabel: 'LOW CONFIDENCE',
        matchLabel: 'Need a photo or more specimen details',
        tip:
            vision.reason ?? 'Add a clear photo, scale, and location if known.',
        taxonomy: const [],
        candidates: const [],
        facts: const [],
        assessment: IdentifyAssessment.uncertain,
        preliminaryClassifications: classifications,
        verificationStatus: VerificationStatus.unavailable,
        verificationSummary: 'A text description cannot be visually verified.',
        databaseRoutes: const [
          'Deep Time catalog: no candidate name to search.',
          'PBDB: no candidate name to search.',
          'Visual verification: unavailable without an image.',
        ],
      );
    }
    return _buildEnrichedFossilResult(
      vision.candidates,
      assessment: vision.assessment,
      matchLabel: 'Description-based candidate · photo recommended',
      tipOverride: vision.reason,
      idPrefix: 'description',
      imageBytes: Uint8List(0),
      classifications: classifications,
      imageQuality: null,
      userNotes: normalized,
    );
  }

  @override
  Future<IdResult> identify(Uint8List bytes, {String? userNotes}) async {
    if (bytes.isEmpty) {
      throw GeminiVisionException(
        'Choose a specimen photo or add a written description before identifying.',
      );
    }
    final jpegBytes = _compressor.forVision(bytes);
    final initial = await _vision.identifyPhoto(
      jpegBytes: jpegBytes,
      mimeType: ImageCompressor.mimeTypeFor(jpegBytes),
      catalogGenera: _catalog.genusNames,
      userNotes: userNotes,
    );
    final qualityChecked =
        initial.imageQuality != null && initial.imageQuality! < 35
        ? GeminiVisionResult(
            assessment: IdentifyAssessment.uncertain,
            candidates: initial.candidates,
            reason: initial.reason ?? 'The photo needs sharper focus, better lighting, or a closer view.',
            confidence: initial.confidence,
            imageQuality: initial.imageQuality,
            classifications: initial.classifications,
          )
        : initial;
    final vision = _assessmentForClassifications(qualityChecked);

    switch (vision.assessment) {
      case IdentifyAssessment.mayNotBeFossil:
        return _rockResult(vision);
      case IdentifyAssessment.uncertain:
        return _uncertainResult(vision, jpegBytes, userNotes);
      case IdentifyAssessment.fossil:
        return _fossilResult(vision, jpegBytes, userNotes);
    }
  }

  IdResult _rockResult(GeminiVisionResult vision) {
    final rockKey = RockLithology.normalize(vision.rockType);
    final confidence = vision.confidence ?? 70;
    final classifications = _classificationsFor(vision);
    final classId = classifications.isEmpty
        ? rockKey
        : classifications.first.wireValue;
    final classLabel = classifications
        .map((value) => value.wireValue)
        .join(', ');
    final facts = <TaxonFact>[
      if (vision.rockType != null)
        TaxonFact(
          icon: 'public',
          value: RockLithology.displayName(rockKey),
          label: 'Likely material',
        )
      else if (classLabel.isNotEmpty)
        TaxonFact(
          icon: 'public',
          value: classLabel,
          label: 'Preliminary class',
        ),
      TaxonFact(
        icon: 'straighten',
        value: '$confidence%',
        label: 'Model confidence',
      ),
    ];
    return IdResult(
      id: 'specimen-$classId',
      specimenImage: 'assets/images/fossil_trilobite.png',
      confidenceLabel: IdentificationHeuristics.confidenceLabel(confidence),
      matchLabel: 'Preliminary specimen classification',
      tip: vision.reason?.trim().isNotEmpty == true ? vision.reason!.trim() : 'This is a preliminary non-fossil classification. Add context or a clearer photo if it seems wrong.',
      taxonomy: const [],
      candidates: const [],
      facts: facts,
      source: IdentificationSource.geminiPbdb,
      assessment: IdentifyAssessment.mayNotBeFossil,
      rockType: vision.rockType == null ? null : rockKey,
      reason: vision.reason,
      pbdbVerified: false,
      primaryConfidence: confidence,
      preliminaryClassifications: _classificationsFor(vision),
      verificationStatus: VerificationStatus.notApplicable,
      verificationSummary:
          'No fossil catalog lookup was run for this assessment.',
      imageQuality: vision.imageQuality,
      databaseRoutes: const [
        'Deep Time fossil catalog: not queried for this non-fossil assessment.',
        'Rock, mineral, and modern-life external databases: no adapter configured.',
      ],
    );
  }

  Future<IdResult> _uncertainResult(
    GeminiVisionResult vision,
    Uint8List imageBytes,
    String? userNotes,
  ) async {
    final photoTip = vision.reason?.trim().isNotEmpty == true
        ? vision.reason!.trim()
        : imageBytes.isEmpty
        ? 'A photo is needed to check visible morphology. Add a clear image and scale if available.'
        : 'Photo quality is too weak for a reliable ID. Retake with sharper '
              'focus, even lighting, and a scale bar.';

    if (vision.candidates.isEmpty) {
      final confidence = vision.confidence ?? 40;
      return IdResult(
        id: 'uncertain',
        specimenImage: 'assets/images/fossil_ammonite.png',
        confidenceLabel: 'LOW CONFIDENCE',
        matchLabel: 'Potential — need more information',
        tip: photoTip,
        taxonomy: const [],
        candidates: const [],
        facts: [
          TaxonFact(
            icon: 'straighten',
            value: '$confidence%',
            label: 'Model confidence',
          ),
        ],
        source: IdentificationSource.geminiPbdb,
        assessment: IdentifyAssessment.uncertain,
        reason: photoTip,
        pbdbVerified: false,
        primaryConfidence: confidence,
        preliminaryClassifications: _classificationsFor(vision),
        verificationStatus: VerificationStatus.inconclusive,
        verificationSummary: 'No catalog candidates were available to verify.',
        imageQuality: vision.imageQuality,
        databaseRoutes: const [
          'Deep Time local/Firestore catalog: no candidate returned.',
          'External database lookups: not run without a candidate name.',
        ],
      );
    }

    // Provisional genera + photo-quality warning (top match still shown).
    final base = await _buildEnrichedFossilResult(
      vision.candidates,
      assessment: IdentifyAssessment.uncertain,
      matchLabel: 'Potential — provisional best guess',
      tipOverride: photoTip,
      idPrefix: 'uncertain',
      imageBytes: imageBytes,
      classifications: _classificationsFor(vision),
      imageQuality: vision.imageQuality,
      userNotes: userNotes,
    );
    return base;
  }

  Future<IdResult> _fossilResult(
    GeminiVisionResult vision,
    Uint8List imageBytes,
    String? userNotes,
  ) async {
    if (vision.candidates.isEmpty) {
      throw GeminiVisionException('No genera returned from vision model.');
    }
    return _buildEnrichedFossilResult(
      vision.candidates,
      assessment: IdentifyAssessment.fossil,
      matchLabel: 'AI candidate · evidence review pending',
      tipOverride: null,
      idPrefix: 'live',
      imageBytes: imageBytes,
      classifications: _classificationsFor(vision),
      imageQuality: vision.imageQuality,
      userNotes: userNotes,
    );
  }

  Future<IdResult> _buildEnrichedFossilResult(
    List<GeminiVisionCandidate> rawCandidates, {
    required IdentifyAssessment assessment,
    required String matchLabel,
    required String? tipOverride,
    required String idPrefix,
    required Uint8List imageBytes,
    required List<SpecimenClass> classifications,
    required int? imageQuality,
    required String? userNotes,
  }) async {
    final fossilRoute =
        classifications.any((category) => category.isFossil) ||
        rawCandidates.isNotEmpty;
    final enriched = await _retrieveCandidates(
      rawCandidates.take(3).toList(),
      queryExternalTaxa: fossilRoute,
    );

    CandidateVerificationResponse? verification;
    if (_verifier != null && enriched.isNotEmpty && imageBytes.isNotEmpty) {
      try {
        verification = await _verifier.verify(
          imageBytes: imageBytes,
          mimeType: ImageCompressor.mimeTypeFor(imageBytes),
          candidateEvidence: enriched
              .map(
                (candidate) => {
                  ..._evidenceFor(candidate),
                  if (userNotes?.trim().isNotEmpty == true)
                    'userObservations (unverified)': userNotes!.trim(),
                },
              )
              .toList(growable: false),
        );
        // One bounded expansion pass: retrieve model-suggested alternatives,
        // then independently verify the expanded set once more.
        final known = enriched.map((item) => item.genus.toLowerCase()).toSet();
        final additions = verification.additionalGenera
            .where((name) => !known.contains(name.toLowerCase()))
            .take(3)
            .map((name) => GeminiVisionCandidate(genus: name, confidence: 0))
            .toList(growable: false);
        if (additions.isNotEmpty) {
          enriched.addAll(
            await _retrieveCandidates(
              additions,
              queryExternalTaxa: fossilRoute,
            ),
          );
          verification = await _verifier.verify(
            imageBytes: imageBytes,
            mimeType: ImageCompressor.mimeTypeFor(imageBytes),
            candidateEvidence: enriched
                .map(
                  (candidate) => {
                    ..._evidenceFor(candidate),
                    if (userNotes?.trim().isNotEmpty == true)
                      'userObservations (unverified)': userNotes!.trim(),
                  },
                )
                .toList(growable: false),
          );
        }
      } catch (_) {
        // Identification still returns; unavailable verification stays explicit.
        verification = null;
      }
    }

    for (final item in enriched) {
      final finding = _findingFor(verification, item.genus);
      if (finding != null) item.verification = finding;
    }
    enriched.sort((a, b) {
      int verificationTier(CandidateVerification? finding) =>
          switch (finding?.status) {
            VerificationStatus.verified => 0,
            VerificationStatus.inconclusive || null => 1,
            VerificationStatus.mixed => 2,
            _ => 1,
          };
      final tierOrder = verificationTier(a.verification)
          .compareTo(verificationTier(b.verification));
      return tierOrder != 0
          ? tierOrder
          : b.adjustedConfidence.compareTo(a.adjustedConfidence);
    });
    if (enriched.isEmpty) {
      throw GeminiVisionException('No candidates could be retrieved.');
    }
    final best = enriched.first;

    List<String> taxonomy = best.catalog?.taxonomy ?? [];
    if (taxonomy.isEmpty && best.pbdb != null) {
      taxonomy = TaxonFactMapper.taxonomyLabelsFromChain(best.pbdbHierarchy);
    }

    final facts = _buildFacts(best);
    final tip =
        tipOverride ??
        IdentificationHeuristics.doubleCheckNote(
          modelConfidence: best.modelConfidence,
          inPbdb: best.pbdb != null,
          inLocalCatalog: best.catalog != null,
          pbdbOccurrences: best.pbdb?.occurrenceCount,
        );
    final bestFinding = best.verification;
    final conflict = bestFinding?.contradictions.isNotEmpty == true;
    final potential =
        best.adjustedConfidence < IdentificationHeuristics.boostFloor ||
        best.modelConfidence < IdentificationHeuristics.boostFloor ||
        assessment == IdentifyAssessment.uncertain ||
        conflict;
    final resolvedLabel = conflict
        ? 'Evidence conflicts — need more information'
        : best.verification?.status == VerificationStatus.verified &&
              best.verification?.supportedRank != 'unknown'
        ? 'Evidence supports ${best.verification!.supportedRank}-level match'
        : potential && assessment == IdentifyAssessment.fossil
        ? 'Potential match — needs more information'
        : matchLabel;

    final verificationStatus = _overallVerificationStatus(enriched);
    return IdResult(
      id: '$idPrefix-${best.genus.toLowerCase()}',
      specimenImage:
          best.catalog?.specimenImage ?? 'assets/images/fossil_ammonite.png',
      confidenceLabel: IdentificationHeuristics.confidenceLabel(
        best.adjustedConfidence,
      ),
      matchLabel: resolvedLabel,
      tip: tip,
      taxonomy: taxonomy,
      timelineLabel: _timelineLabel(best),
      pbdbVerified: best.pbdb != null,
      source: IdentificationSource.geminiPbdb,
      assessment: assessment,
      reason: tipOverride,
      primaryConfidence: best.adjustedConfidence,
      preliminaryClassifications: classifications,
      imageQuality: imageQuality,
      databaseRoutes: [
        ..._databaseRoutes(enriched, classifications),
        if (imageBytes.isEmpty) 'Visual verification skipped because this result came from text only.',
      ],
      verificationStatus: imageBytes.isEmpty
          ? VerificationStatus.unavailable
          : verificationStatus,
      verificationSummary: imageBytes.isEmpty
          ? 'No image was supplied, so morphology and image quality could not be verified.'
          : verification?.summary ??
                (_verifier == null
                    ? 'Independent verification unavailable in this Identify configuration.'
                    : 'Independent verification did not return a usable result.'),
      candidates: [
        for (var i = 0; i < enriched.length; i++)
          IdCandidate(
            genus: enriched[i].genus,
            commonGroup: enriched[i].catalog?.commonGroup ?? 'Fossil',
            family:
                enriched[i].catalog?.family ??
                _familyFromHierarchy(enriched[i].pbdbHierarchy),
            confidence: enriched[i].adjustedConfidence,
            modelConfidence: enriched[i].modelConfidence,
            thumbnail:
                enriched[i].catalog?.thumbnail ??
                'assets/images/fossil_ammonite.png',
            isBestMatch: i == 0,
            supportedRank:
                enriched[i].verification?.supportedRank ?? 'unassessed',
            supportedName:
                enriched[i].verification?.supportedName.trim().isEmpty == true
                ? null
                : enriched[i].verification?.supportedName,
            supportingEvidence:
                enriched[i].verification?.supportingEvidence ?? const [],
            contradictions:
                enriched[i].verification?.contradictions ?? const [],
            unknownEvidence:
                enriched[i].verification?.unknownEvidence ?? const [],
            citations: _citationsFor([enriched[i]]),
          ),
      ],
      facts: facts,
    );
  }

  Future<List<_EnrichedCandidate>> _retrieveCandidates(
    List<GeminiVisionCandidate> rawCandidates, {
    required bool queryExternalTaxa,
  }) async {
    final enriched = <_EnrichedCandidate>[];
    for (final raw in rawCandidates) {
      PbdbTaxon? pbdb;
      var pbdbHierarchy = <PbdbTaxon>[];
      var pbdbLookupCompleted = false;
      if (queryExternalTaxa) {
        try {
          pbdb = await _taxonRepository.findTaxon(raw.genus);
          pbdbLookupCompleted = true;
        } catch (_) {
          pbdb = null;
        }
        if (pbdb != null) {
          try {
            pbdbHierarchy = await _taxonRepository.getTimelineChain(raw.genus);
          } catch (_) {
            pbdbHierarchy = [];
          }
        }
      }

      final catalogEntry = _catalog.entryFor(raw.genus);
      final confidence = IdentificationHeuristics.adjustedConfidence(
        modelConfidence: raw.confidence,
        inLocalCatalog: catalogEntry != null,
        // PBDB is routed as candidate evidence; a matching record/count is not
        // visual proof, so it must not add points to the displayed estimate.
        pbdbGenusRank: false,
        pbdbOccurrences: null,
      );

      enriched.add(
        _EnrichedCandidate(
          genus: raw.genus,
          modelConfidence: raw.confidence,
          adjustedConfidence: confidence,
          catalog: catalogEntry,
          pbdb: pbdb,
          pbdbHierarchy: pbdbHierarchy,
          pbdbLookupCompleted: pbdbLookupCompleted,
        ),
      );
    }
    return enriched;
  }

  List<SpecimenClass> _classificationsFor(GeminiVisionResult vision) {
    if (vision.classifications.isNotEmpty) return vision.classifications;
    if (vision.assessment == IdentifyAssessment.mayNotBeFossil) {
      return [
        switch (RockLithology.normalize(vision.rockType)) {
          'sandstone' ||
          'limestone' ||
          'shale' ||
          'chert' ||
          'conglomerate' => SpecimenClass.sedimentaryRocks,
          'basalt' || 'granite' => SpecimenClass.igneousRocks,
          _ => SpecimenClass.unknownObjects,
        },
      ];
    }
    if (vision.assessment == IdentifyAssessment.fossil) {
      return const [SpecimenClass.unidentifiedFossils];
    }
    return const [SpecimenClass.unknownObjects];
  }

  GeminiVisionResult _assessmentForClassifications(GeminiVisionResult result) {
    final classes = result.classifications;
    if (classes.isEmpty) return result;
    final hasFossil = classes.any((category) => category.isFossil);
    final hasOther = classes.any((category) => !category.isFossil);
    final assessment =
        hasFossil &&
            (hasOther || result.assessment == IdentifyAssessment.mayNotBeFossil)
        ? IdentifyAssessment.uncertain
        : !hasFossil && result.assessment == IdentifyAssessment.fossil
        ? IdentifyAssessment.mayNotBeFossil
        : result.assessment;
    if (assessment == result.assessment) return result;
    return GeminiVisionResult(
      assessment: assessment,
      candidates: result.candidates,
      rockType: result.rockType,
      reason: result.reason,
      confidence: result.confidence,
      imageQuality: result.imageQuality,
      classifications: result.classifications,
    );
  }

  List<String> _databaseRoutes(
    List<_EnrichedCandidate> candidates,
    List<SpecimenClass> classifications,
  ) {
    if (candidates.isEmpty &&
        !classifications.any((category) => category.isFossil)) {
      return const [
        'No fossil candidate route used.',
        'Rock, mineral, and modern-life external databases are not configured.',
      ];
    }
    final notes = <String>[
      classifications.any((category) => category.isFossil)
          ? 'Deep Time catalog searched (bundled cache; Firestore taxa are included when available).'
          : 'Deep Time catalog searched for provisional candidates; specimen class remains uncertain.',
    ];
    if (candidates.any((candidate) => candidate.pbdbLookupCompleted)) {
      notes.add(
        candidates.any((candidate) => candidate.pbdb != null)
            ? 'PBDB searched; one or more taxon records were returned.'
            : 'PBDB searched; no matching taxon record was returned.',
      );
    } else {
      notes.add('PBDB lookup unavailable; catalog results remain usable.');
    }
    return notes;
  }

  String _familyFromHierarchy(List<PbdbTaxon> hierarchy) {
    for (final taxon in hierarchy) {
      if (taxon.rank.toLowerCase() == 'family') return taxon.name;
    }
    return 'Unknown';
  }

  Map<String, Object?> _evidenceFor(_EnrichedCandidate candidate) {
    final catalog = candidate.catalog;
    final pbdb = candidate.pbdb;
    return {
      'name': candidate.genus,
      if (catalog != null) 'taxonomy': catalog.taxonomy,
      if (catalog == null && candidate.pbdbHierarchy.isNotEmpty)
        'taxonomy': candidate.pbdbHierarchy.map((item) => item.name).toList(),
      if (catalog?.family.isNotEmpty == true) 'family': catalog!.family,
      if (catalog?.commonGroup.isNotEmpty == true)
        'commonGroup': catalog!.commonGroup,
      if (catalog?.tip.isNotEmpty == true) 'diagnosticNote': catalog!.tip,
      if (catalog?.facts.isNotEmpty == true)
        'catalogFacts': catalog!.facts
            .map((fact) => {'label': fact.label, 'value': fact.value})
            .toList(growable: false),
      if (pbdb != null)
        'pbdb': {
          'rank': pbdb.rank,
          if (pbdb.attribution != null) 'attribution': pbdb.attribution,
          if (pbdb.firstAppearanceMa != null)
            'oldestOccurrenceMa': pbdb.firstAppearanceMa,
          if (pbdb.lastAppearanceMa != null)
            'youngestOccurrenceMa': pbdb.lastAppearanceMa,
          if (pbdb.firstInterval != null) 'oldestInterval': pbdb.firstInterval,
          if (pbdb.lastInterval != null) 'youngestInterval': pbdb.lastInterval,
          if (pbdb.occurrenceCount != null)
            'occurrenceCount': pbdb.occurrenceCount,
          if (pbdb.taxonNo != null) 'recordId': pbdb.taxonNo,
        },
      'sources': _citationsFor([candidate])
          .map(
            (citation) => {
              'source': citation.source,
              'url': citation.url,
              if (citation.recordId != null) 'recordId': citation.recordId,
            },
          )
          .toList(growable: false),
      if (catalog != null) 'referenceImageAsset': catalog.thumbnail,
    };
  }

  CandidateVerification? _findingFor(
    CandidateVerificationResponse? response,
    String name,
  ) {
    for (final finding
        in response?.candidates ?? const <CandidateVerification>[]) {
      if (finding.name.toLowerCase() == name.toLowerCase()) return finding;
    }
    return null;
  }

  VerificationStatus _overallVerificationStatus(
    List<_EnrichedCandidate> candidates,
  ) {
    if (_verifier == null) return VerificationStatus.unavailable;
    if (candidates.isEmpty ||
        candidates.every((item) => item.verification == null)) {
      return VerificationStatus.inconclusive;
    }
    if (candidates.any(
      (item) => item.verification?.status == VerificationStatus.mixed,
    )) {
      return VerificationStatus.mixed;
    }
    if (candidates.every(
      (item) => item.verification?.status == VerificationStatus.verified,
    )) {
      return VerificationStatus.verified;
    }
    return VerificationStatus.inconclusive;
  }

  List<IdentifyCitation> _citationsFor(List<_EnrichedCandidate> candidates) {
    final citations = <String, IdentifyCitation>{};
    for (final candidate in candidates) {
      for (final source in candidate.catalog?.sources ?? const []) {
        citations.putIfAbsent(
          source.url,
          () => IdentifyCitation(source: source.name, url: source.url),
        );
      }
      final pbdb = candidate.pbdb;
      if (pbdb == null) continue;
      final uri = Uri.https('paleobiodb.org', '/data1.2/taxa/single.json', {
        'name': candidate.genus,
        'show': 'app,attr',
      });
      citations.putIfAbsent(
        uri.toString(),
        () => IdentifyCitation(
          source: 'Paleobiology Database',
          url: uri.toString(),
          recordId: pbdb.taxonNo,
        ),
      );
    }
    return citations.values.toList(growable: false);
  }

  /// Catalog / taxa.json ages beat live PBDB appearance when a catalog taxon
  /// exists. PBDB remains a double-check for scoring only.
  String? _timelineLabel(_EnrichedCandidate best) {
    final catalog = best.catalog;
    if (catalog != null) {
      for (final fact in catalog.facts) {
        if (fact.icon == 'schedule') {
          return fact.label == 'Age'
              ? fact.value
              : '${fact.value} · ${fact.label}';
        }
      }
      if (catalog.facts.isNotEmpty) return catalog.facts.first.value;
    }
    return best.pbdb?.ageRangeLabel;
  }

  List<TaxonFact> _buildFacts(_EnrichedCandidate best) {
    final facts = <TaxonFact>[];
    final catalog = best.catalog;
    // Curated taxa/{id} facts (asset or Firestore) replace PBDB age chips.
    // Scoring still uses PBDB only as a double-check.
    if (catalog != null && catalog.facts.isNotEmpty) {
      facts.addAll(catalog.facts.take(2));
    } else if (best.pbdb != null) {
      facts.addAll(TaxonFactMapper.factsFromTaxon(best.pbdb!, maxFacts: 2));
    }

    facts.add(
      TaxonFact(
        icon: 'straighten',
        value: '${best.modelConfidence}%',
        label: 'Raw AI score',
      ),
    );

    if (catalog != null) {
      for (final fact in catalog.facts) {
        if (facts.length >= 3) break;
        if (facts.any((f) => f.label == fact.label)) continue;
        facts.add(fact);
      }
    }

    return facts.take(3).toList();
  }
}

class _EnrichedCandidate {
  _EnrichedCandidate({
    required this.genus,
    required this.modelConfidence,
    required this.adjustedConfidence,
    required this.catalog,
    required this.pbdb,
    required this.pbdbHierarchy,
    required this.pbdbLookupCompleted,
  });

  final String genus;
  final int modelConfidence;
  final int adjustedConfidence;
  final IdCatalogEntry? catalog;
  final PbdbTaxon? pbdb;
  final List<PbdbTaxon> pbdbHierarchy;
  final bool pbdbLookupCompleted;
  CandidateVerification? verification;
}

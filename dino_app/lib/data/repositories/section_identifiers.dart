import 'dart:typed_data';
import 'dart:ui' show Offset;

import '../../models/id_result.dart';
import '../../models/identify_section.dart';
import '../services/footprint_outline.dart';
import '../services/gemini_vision_service.dart';
import '../services/identification_heuristics.dart';
import '../services/image_compressor.dart';
import '../services/rock_lithology.dart';
import '../services/section_vision.dart';
import 'gemini_identify_repository.dart';
import 'identify_repository.dart';

/// Runs the identifier for the section the user picked.
///
/// The sections are kept apart on purpose: each has its own prompt and its own
/// answers, and a photo never moves to another section unless the user says so.
class SectionedIdentifyRepository implements IdentifyRepository {
  SectionedIdentifyRepository({
    required this._fossil,
    required this._vision,
    this._compressor = const ImageCompressor(),
  });

  final GeminiIdentifyRepository _fossil;
  final SectionVision _vision;
  final ImageCompressor _compressor;

  @override
  Future<IdResult> getMockResult(String imageId) =>
      _fossil.getMockResult(imageId);

  /// Suggests an outline for the user to edit. Null if no print was found.
  Future<List<Offset>?> traceFootprint(Uint8List jpeg) =>
      _vision.traceFootprint(jpeg);

  @override
  Future<IdResult> identify(
    Uint8List bytes, {
    String? userNotes,
    IdentifySection section = IdentifySection.fossil,
    List<Offset>? outline,
  }) => switch (section) {
    IdentifySection.fossil => _fossil.identify(bytes, userNotes: userNotes),
    IdentifySection.rock => _rock(bytes, userNotes),
    IdentifySection.sharkTooth => _sharkTooth(bytes, userNotes),
    IdentifySection.footprint => _footprint(bytes, outline, userNotes),
  };

  Future<IdResult> _rock(Uint8List bytes, String? userNotes) async {
    final jpeg = _compressor.forVision(bytes);
    final result = await _vision.rock(
      jpeg,
      mimeType: ImageCompressor.mimeTypeFor(jpeg),
      userNotes: userNotes,
    );
    if (result.fit != SectionFit.match) {
      return _noMatch(IdentifySection.rock, result);
    }
    final best = result.labels.first;
    return IdResult(
      id: 'rock-${best.label}',
      specimenImage: 'assets/images/fossil_trilobite.png',
      confidenceLabel: IdentificationHeuristics.confidenceLabel(
        best.confidence,
      ),
      matchLabel: 'Likely rock type',
      title: RockLithology.displayName(best.label),
      tip: result.reason ?? 'Many rocks look alike, so treat this as a guess.',
      taxonomy: const [],
      candidates: const [],
      facts: _guessFacts(result, RockLithology.displayName),
      source: IdentificationSource.geminiPbdb,
      assessment: IdentifyAssessment.mayNotBeFossil,
      rockType: best.label,
      reason: result.reason,
      primaryConfidence: best.confidence,
      section: IdentifySection.rock,
    );
  }

  Future<IdResult> _sharkTooth(Uint8List bytes, String? userNotes) async {
    final jpeg = _compressor.forVision(bytes);
    final result = await _vision.sharkTooth(
      jpeg,
      mimeType: ImageCompressor.mimeTypeFor(jpeg),
      userNotes: userNotes,
    );
    if (result.fit != SectionFit.match) {
      return _noMatch(IdentifySection.sharkTooth, result);
    }
    final best = result.labels.first;
    if (best.label == SharkTeeth.other) {
      return IdResult(
        id: 'shark-other',
        specimenImage: 'assets/images/fossil_ammonite.png',
        confidenceLabel: IdentificationHeuristics.confidenceLabel(
          best.confidence,
        ),
        matchLabel: 'Shark tooth, kind not recognized',
        title: 'Other shark',
        tip: result.reason ?? 'This shark is not one the app knows yet.',
        taxonomy: const [],
        candidates: const [],
        facts: const [],
        source: IdentificationSource.geminiPbdb,
        reason: result.reason,
        primaryConfidence: best.confidence,
        section: IdentifySection.sharkTooth,
      );
    }
    return _fossil.buildGenusResult(
      [
        for (final guess in result.labels)
          if (guess.label != SharkTeeth.other)
            GeminiVisionCandidate(
              genus: guess.label,
              confidence: guess.confidence,
            ),
      ],
      assessment: IdentifyAssessment.fossil,
      matchLabel: 'Likely shark · PBDB double-check',
      tipOverride: result.reason,
      idPrefix: 'shark',
      section: IdentifySection.sharkTooth,
      knownTaxa: SharkTeeth.taxa,
    );
  }

  Future<IdResult> _footprint(
    Uint8List bytes,
    List<Offset>? outline,
    String? userNotes,
  ) async {
    if (outline == null || outline.length < FootprintOutline.minPoints) {
      throw ArgumentError('A footprint needs a traced outline.');
    }
    final result = await _vision.footprint(
      overlay: FootprintOutline.overlay(bytes, outline),
      silhouette: FootprintOutline.silhouette(
        outline,
        aspectRatio: FootprintOutline.aspectRatioOf(bytes),
      ),
      userNotes: userNotes,
    );
    if (result.fit != SectionFit.match) {
      return _noMatch(IdentifySection.footprint, result);
    }
    String name(String label) => TrackMakers.names[label]!;
    final best = result.labels.first;
    return IdResult(
      id: 'footprint-${best.label}',
      specimenImage: 'assets/images/fossil_ammonite.png',
      confidenceLabel: IdentificationHeuristics.confidenceLabel(
        best.confidence,
      ),
      matchLabel: 'Likely track-maker group',
      title: name(best.label),
      tip:
          result.reason ??
          'A footprint shows which group made it, not the species.',
      taxonomy: const [],
      candidates: const [],
      facts: _guessFacts(result, name),
      source: IdentificationSource.geminiPbdb,
      reason: result.reason,
      primaryConfidence: best.confidence,
      section: IdentifySection.footprint,
    );
  }

  IdResult _noMatch(IdentifySection section, SectionVisionResult result) {
    final mismatch = result.fit == SectionFit.mismatch;
    return IdResult(
      id: '${mismatch ? 'mismatch' : 'uncertain'}-${section.name}',
      specimenImage: 'assets/images/fossil_ammonite.png',
      confidenceLabel: mismatch ? 'NO MATCH' : 'LOW CONFIDENCE',
      matchLabel: mismatch
          ? 'You chose ${section.label}'
          : 'Potential — need more information',
      title: mismatch ? 'May not be ${section.noun}' : 'Uncertain',
      tip: result.reason ?? 'Try a sharper photo with even lighting.',
      taxonomy: const [],
      candidates: const [],
      facts: const [],
      source: IdentificationSource.geminiPbdb,
      assessment: IdentifyAssessment.uncertain,
      reason: result.reason,
      section: section,
      suggestedSection: result.suggestedSection,
    );
  }

  static List<TaxonFact> _guessFacts(
    SectionVisionResult result,
    String Function(String label) name,
  ) => [
    for (final (i, guess) in result.labels.indexed)
      TaxonFact(
        icon: i == 0 ? 'straighten' : 'public',
        value: '${guess.confidence}%',
        label: name(guess.label),
      ),
  ];
}

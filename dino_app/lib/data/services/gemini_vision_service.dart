import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:googleai_dart/googleai_dart.dart';

import '../../config/strata_config.dart';
import '../../models/id_result.dart';
import '../../models/identify_evidence.dart';
import 'rock_lithology.dart';

class GeminiVisionCandidate {
  const GeminiVisionCandidate({required this.genus, required this.confidence});

  final String genus;
  final int confidence;
}

/// Full vision response: fossil candidates and/or non-fossil rock assessment.
class GeminiVisionResult {
  const GeminiVisionResult({
    required this.assessment,
    this.candidates = const [],
    this.rockType,
    this.reason,
    this.confidence,
    this.imageQuality,
    this.classifications = const [],
  });

  final IdentifyAssessment assessment;
  final List<GeminiVisionCandidate> candidates;
  final String? rockType;
  final String? reason;
  final int? confidence;
  final int? imageQuality;
  final List<SpecimenClass> classifications;
}

class CandidateVerificationResponse {
  const CandidateVerificationResponse({
    required this.candidates,
    required this.summary,
    this.additionalGenera = const [],
  });

  final List<CandidateVerification> candidates;
  final String summary;
  final List<String> additionalGenera;
}

/// Fossil vision via the maintained [googleai_dart] client.
class GeminiVisionService {
  GeminiVisionService({
    required String apiKey,
    String? modelName,
    GoogleAIClient? client,
  }) : _modelName = modelName ?? StrataConfig.geminiModel,
       _client =
           client ??
           GoogleAIClient(
             config: GoogleAIConfig.googleAI(
               authProvider: ApiKeyProvider(apiKey),
               timeout: const Duration(seconds: 90),
               retryPolicy: RetryPolicy.defaultPolicy,
             ),
           ),
       _ownsClient = client == null;

  final String _modelName;
  final GoogleAIClient _client;
  final bool _ownsClient;

  static final _responseSchema = <String, dynamic>{
    'type': 'object',
    'properties': {
      'assessment': {
        'type': 'string',
        'enum': ['fossil', 'may_not_be_fossil', 'uncertain'],
      },
      'rockType': {'type': 'string', 'enum': RockLithology.labels},
      'reason': {'type': 'string'},
      'confidence': {'type': 'integer'},
      'imageQuality': {'type': 'integer'},
      'classifications': {
        'type': 'array',
        'items': {
          'type': 'string',
          'enum': SpecimenClass.values.map((item) => item.wireValue).toList(),
        },
      },
      'candidates': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'genus': {'type': 'string'},
            'confidence': {'type': 'integer'},
          },
          'required': ['genus', 'confidence'],
        },
      },
    },
    'required': ['assessment'],
  };

  Future<GeminiVisionResult> identifyPhoto({
    required Uint8List jpegBytes,
    required List<String> catalogGenera,
    String mimeType = 'image/jpeg',
    String? userNotes,
  }) async {
    if (catalogGenera.isEmpty) {
      throw StateError('Catalog genera list must not be empty.');
    }

    final genusList = catalogGenera.join(', ');
    final rockList = RockLithology.labels.join(', ');
    final notes = userNotes?.trim();
    final notesBlock = (notes == null || notes.isEmpty)
        ? ''
        : '''

User field notes (treat as helpful context from the photographer — not proven facts):
"""
$notes
"""
Weigh these notes together with the image. If notes conflict with the photo, prefer clear visual evidence but lower confidence.
''';

    final prompt =
        '''
Assess this photo for fossil identification.
$notesBlock
First assess whether the uploaded image contains a specimen and whether focus,
lighting, framing, and visible detail are sufficient (imageQuality 0-100).
When imageQuality is below 35, prefer uncertain and explain what to improve.
Choose one or more classifications from the supplied schema, including when
ambiguous. Then set assessment to one of:
- shark_teeth, other_teeth, complete_bones, bone_fragments, trace_fossils,
  invertebrate_fossils, plant_fossils, unidentified_fossils
- sedimentary_rocks, igneous_rocks, metamorphic_rocks, minerals,
  modern_biological, pseudofossils, unknown_objects
- "fossil" — clear or plausible biogenic fossil; then fill candidates
- "may_not_be_fossil" — abiotic rock / sediment / conglomerate / non-fossil object; do NOT invent fossil genera
- "uncertain" — cannot tell confidently; still suggest up to 3 provisional genera if any are plausible, but keep confidences modest

For "may_not_be_fossil": set rockType to EXACTLY one of: $rockList
(use other_rock if none fit). Add a brief reason. Leave candidates empty.

For "fossil": pick up to 3 fossil genera. Prefer names from this app catalog when
plausible: $genusList.
If none fit, you may suggest other published fossil genera.
Sort candidates by confidence descending. Confidence must be an integer 0-100.
Keep genus names short ASCII Latin (genus only).

For "uncertain": fill reason with what is wrong with the photo (blur, lighting,
no scale, ambiguous texture). Also fill candidates with up to 3 provisional
genera sorted by confidence — these are guesses, not authoritative IDs.

Respond with JSON only (no markdown). Examples:
{"assessment":"fossil","candidates":[{"genus":"Dactylioceras","confidence":92}]}
{"assessment":"may_not_be_fossil","rockType":"conglomerate","confidence":78,"reason":"Rounded pebbles in matrix; no biogenic structure."}
{"assessment":"uncertain","confidence":40,"reason":"Blurry; need scale and sharper focus.","candidates":[{"genus":"Dactylioceras","confidence":38}]}
Return imageQuality and classifications alongside the assessment.
''';

    try {
      final response = await _client.models.generateContent(
        model: _modelName,
        request: GenerateContentRequest(
          contents: [
            Content.user([Part.text(prompt), Part.bytes(jpegBytes, mimeType)]),
          ],
          generationConfig: GenerationConfig(
            // Gemini 3.x defaults to medium thinking; that can consume the
            // whole output budget and truncate JSON mid-string.
            thinkingConfig: const ThinkingConfig(
              thinkingLevel: ThinkingLevel.minimal,
            ),
            maxOutputTokens: 2048,
            responseMimeType: 'application/json',
            responseSchema: _responseSchema,
          ),
        ),
      );

      final text = response.text;
      if (text == null || text.trim().isEmpty) {
        throw GeminiVisionException('Empty response from Gemini.');
      }

      debugPrint('GeminiVision raw text (${text.length} chars): $text');
      return parseResult(text);
    } on ApiException catch (error) {
      throw GeminiVisionException(
        'Gemini API error ${error.statusCode}: ${error.message}',
      );
    } on GoogleAIException catch (error) {
      throw GeminiVisionException(error.toString());
    }
  }

  Future<GeminiVisionResult> identifyDescription({
    required String description,
    required List<String> catalogGenera,
  }) async {
    final text = description.trim();
    if (text.isEmpty) {
      throw GeminiVisionException('Add a short specimen description first.');
    }
    final prompt =
        '''
Classify and identify this user-described specimen. This is text only: do not
claim that an image was examined or that image quality was measured. Classify
using one or more schema labels, including when uncertain. Determine whether
it may be fossil, modern biology, rock, mineral, pseudofossil, or unknown.
For possible fossils, return up to three plausible genus candidates, preferring
the app catalog when appropriate: ${catalogGenera.join(', ')}. The genus names
are search leads, not confirmed IDs. If the description is insufficient, use
uncertain and explain what extra detail or photo is needed. Do not invent a
database response.

Specimen description (unverified user observation):
"""
$text
"""
Respond with JSON only, matching the assessment schema.
''';
    try {
      final response = await _client.models.generateContent(
        model: _modelName,
        request: GenerateContentRequest(
          contents: [
            Content.user([Part.text(prompt)]),
          ],
          generationConfig: GenerationConfig(
            thinkingConfig: const ThinkingConfig(
              thinkingLevel: ThinkingLevel.minimal,
            ),
            maxOutputTokens: 2048,
            responseMimeType: 'application/json',
            responseSchema: _responseSchema,
          ),
        ),
      );
      final raw = response.text;
      if (raw == null || raw.trim().isEmpty) {
        throw GeminiVisionException('Empty response from Gemini.');
      }
      return parseResult(raw);
    } on ApiException catch (error) {
      throw GeminiVisionException(
        'Gemini API error ${error.statusCode}: ${error.message}',
      );
    } on GoogleAIException catch (error) {
      throw GeminiVisionException(error.toString());
    }
  }

  /// Reviews each retrieved candidate against the original photo and the
  /// supplied database evidence. This does not treat a name match as proof.
  Future<CandidateVerificationResponse> verifyCandidates({
    required Uint8List jpegBytes,
    required String mimeType,
    required List<Map<String, Object?>> candidateEvidence,
  }) async {
    const schema = <String, dynamic>{
      'type': 'object',
      'properties': {
        'summary': {'type': 'string'},
        'additionalGenera': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'candidates': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
              'supportedName': {'type': 'string'},
              'supportedRank': {
                'type': 'string',
                'enum': [
                  'genus',
                  'family',
                  'order',
                  'class',
                  'phylum',
                  'unknown',
                ],
              },
              'supportingEvidence': {
                'type': 'array',
                'items': {'type': 'string'},
              },
              'contradictions': {
                'type': 'array',
                'items': {'type': 'string'},
              },
              'unknownEvidence': {
                'type': 'array',
                'items': {'type': 'string'},
              },
            },
            'required': [
              'name',
              'supportedName',
              'supportedRank',
              'supportingEvidence',
              'contradictions',
              'unknownEvidence',
            ],
          },
        },
      },
      'required': ['summary', 'candidates'],
    };
    final prompt =
        '''
Independently compare the specimen image with every candidate record below.
Assess each candidate separately. Do not simply endorse an earlier prediction.
Check observable morphology and contradictions, taxonomy, age compatibility,
geographic compatibility, and scale when those facts are supplied. Unknown or
missing data must go in unknownEvidence, never contradictions. Do not infer an
unsupported species-level name; these candidate records are genus-level, so
never claim a species rank. Set supportedName to an evidence-backed name from
the supplied taxonomy at supportedRank. If only family or broader is supported,
return that name and rank. If none fit, return up to three plausible additional genus names for one
bounded catalog search. Do not invent database records, facts, or citations.
Treat PBDB as one source with possible occurrence/taxonomic limitations: a name
match or occurrence count alone cannot verify the visible specimen. Do not
claim morphology support unless it is visible in the image and described in the
catalog evidence.

Candidate evidence JSON:
${jsonEncode(candidateEvidence)}
''';
    try {
      final response = await _client.models.generateContent(
        model: _modelName,
        request: GenerateContentRequest(
          contents: [
            Content.user([Part.text(prompt), Part.bytes(jpegBytes, mimeType)]),
          ],
          generationConfig: GenerationConfig(
            thinkingConfig: const ThinkingConfig(
              thinkingLevel: ThinkingLevel.minimal,
            ),
            maxOutputTokens: 2048,
            responseMimeType: 'application/json',
            responseSchema: schema,
          ),
        ),
      );
      final text = response.text;
      if (text == null || text.trim().isEmpty) {
        throw GeminiVisionException('Empty response from Gemini verifier.');
      }
      final decoded = jsonDecode(_extractJson(text)) as Map<String, dynamic>;
      final candidates = (decoded['candidates'] as List<dynamic>? ?? const [])
          .map((item) {
            final map = item as Map<String, dynamic>;
            final supporting =
                (map['supportingEvidence'] as List<dynamic>? ?? const [])
                    .cast<String>();
            final contradictions =
                (map['contradictions'] as List<dynamic>? ?? const [])
                    .cast<String>();
            final unknown =
                (map['unknownEvidence'] as List<dynamic>? ?? const [])
                    .cast<String>();
            final supportedName = (map['supportedName'] as String?)?.trim();
            final supportedRank = map['supportedRank'] as String? ?? 'unknown';
            final status = contradictions.isNotEmpty
                ? VerificationStatus.mixed
                : supporting.isNotEmpty &&
                      supportedRank != 'unknown' &&
                      supportedName?.isNotEmpty == true
                ? VerificationStatus.verified
                : VerificationStatus.inconclusive;
            return CandidateVerification(
              name: map['name'] as String? ?? '',
              supportedName: supportedName == null || supportedName.isEmpty
                  ? ''
                  : supportedName,
              supportedRank: supportedRank,
              supportingEvidence: supporting,
              contradictions: contradictions,
              unknownEvidence: unknown,
              status: status,
            );
          })
          .where((item) => item.name.isNotEmpty)
          .toList(growable: false);
      return CandidateVerificationResponse(
        candidates: candidates,
        summary: decoded['summary'] as String? ?? 'Verification completed.',
        additionalGenera:
            (decoded['additionalGenera'] as List<dynamic>? ?? const [])
                .cast<String>()
                .take(3)
                .toList(growable: false),
      );
    } on ApiException catch (error) {
      throw GeminiVisionException(
        'Gemini verifier error ${error.statusCode}: ${error.message}',
      );
    } on GoogleAIException catch (error) {
      throw GeminiVisionException(error.toString());
    } on FormatException catch (error) {
      throw GeminiVisionException(
        'Bad JSON from Gemini verifier (${error.message}).',
      );
    }
  }

  /// Backward-compatible: fossil candidates only.
  @Deprecated('Use identifyPhoto / parseResult')
  Future<List<GeminiVisionCandidate>> identifyGenera({
    required Uint8List jpegBytes,
    required List<String> catalogGenera,
  }) async {
    final result = await identifyPhoto(
      jpegBytes: jpegBytes,
      catalogGenera: catalogGenera,
    );
    return result.candidates;
  }

  /// Exposed for unit tests.
  @visibleForTesting
  static GeminiVisionResult parseResult(String raw) {
    final jsonText = _extractJson(raw);
    try {
      return _decodeResult(jsonText);
    } on FormatException catch (error) {
      final repaired = _repairTruncatedJson(jsonText);
      if (repaired != null) {
        try {
          return _decodeResult(repaired);
        } on FormatException {
          // Fall through.
        }
      }
      throw GeminiVisionException(
        'Bad JSON from Gemini (${error.message}). '
        'Raw: ${_preview(jsonText)}',
      );
    }
  }

  /// Exposed for unit tests (legacy fossil-only payloads).
  @visibleForTesting
  static List<GeminiVisionCandidate> parseCandidates(String raw) {
    return parseResult(raw).candidates;
  }

  static GeminiVisionResult _decodeResult(String jsonText) {
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    final assessment = IdentifyAssessment.fromWire(
      decoded['assessment'] as String?,
    );

    // Legacy payloads without assessment but with candidates → fossil.
    final list = decoded['candidates'] as List<dynamic>? ?? [];
    final candidates = list
        .map((item) {
          final map = item as Map<String, dynamic>;
          final genus = (map['genus'] as String? ?? '').trim();
          final confidenceRaw = map['confidence'];
          final confidence = confidenceRaw is num
              ? confidenceRaw.round().clamp(0, 100)
              : int.tryParse('$confidenceRaw')?.clamp(0, 100) ?? 0;
          return GeminiVisionCandidate(genus: genus, confidence: confidence);
        })
        .where((c) => c.genus.isNotEmpty)
        .toList();

    final inferred = decoded['assessment'] == null && candidates.isNotEmpty
        ? IdentifyAssessment.fossil
        : assessment;

    final confidenceRaw = decoded['confidence'];
    final confidence = confidenceRaw is num
        ? confidenceRaw.round().clamp(0, 100)
        : int.tryParse('$confidenceRaw')?.clamp(0, 100);

    final rockTypeRaw = (decoded['rockType'] as String?)?.trim();
    final reason = (decoded['reason'] as String?)?.trim();

    // Keep candidates for fossil + uncertain; drop for rock-only assessments.
    final keepCandidates =
        inferred == IdentifyAssessment.fossil ||
        inferred == IdentifyAssessment.uncertain;

    return GeminiVisionResult(
      assessment: inferred,
      candidates: keepCandidates ? candidates : const [],
      rockType: inferred == IdentifyAssessment.mayNotBeFossil
          ? RockLithology.normalize(rockTypeRaw)
          : null,
      reason: reason?.isEmpty == true ? null : reason,
      confidence: confidence,
      imageQuality: _parsePercent(decoded['imageQuality']),
      classifications:
          (decoded['classifications'] as List<dynamic>? ?? const [])
              .whereType<String>()
              .map(SpecimenClass.fromWire)
              .whereType<SpecimenClass>()
              .toList(growable: false),
    );
  }

  static int? _parsePercent(Object? raw) => raw is num
      ? raw.round().clamp(0, 100)
      : int.tryParse('$raw')?.clamp(0, 100);

  static String _extractJson(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('```')) {
      trimmed = trimmed
          .replaceFirst(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    if (trimmed.startsWith('{')) return trimmed;

    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return trimmed.substring(start, end + 1);
    }
    if (start >= 0) {
      return trimmed.substring(start);
    }
    throw GeminiVisionException(
      'Could not find JSON object in: ${_preview(raw)}',
    );
  }

  /// Best-effort close of truncated `{"candidates":[...` payloads.
  static String? _repairTruncatedJson(String raw) {
    if (!raw.contains('"candidates"') && !raw.contains('"assessment"')) {
      return null;
    }

    var s = raw.trim();
    final lastCompleteObject = s.lastIndexOf('}');
    if (lastCompleteObject > 0) {
      s = s.substring(0, lastCompleteObject + 1);
    } else {
      final lastQuote = s.lastIndexOf('"');
      if (lastQuote > 0) {
        s = '${s.substring(0, lastQuote)}"';
      }
    }

    var openBrace = '{'.allMatches(s).length - '}'.allMatches(s).length;
    var openBracket = '['.allMatches(s).length - ']'.allMatches(s).length;
    if (s.endsWith(':') || RegExp(r',[^\}\]]*$').hasMatch(s)) {
      s = s.replaceFirst(RegExp(r',\s*$'), '');
    }
    while (openBrace > 0 || openBracket > 0) {
      if (openBracket > 0) {
        s += ']';
        openBracket--;
      } else if (openBrace > 0) {
        s += '}';
        openBrace--;
      }
    }
    return s;
  }

  static String _preview(String text) {
    final oneLine = text.replaceAll('\n', r'\n');
    if (oneLine.length <= 120) return oneLine;
    return '${oneLine.substring(0, 120)}…';
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

class GeminiVisionException implements Exception {
  GeminiVisionException(this.message);
  final String message;

  @override
  String toString() => message;
}

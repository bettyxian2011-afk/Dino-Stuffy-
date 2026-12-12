import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Offset;

import '../../models/identify_section.dart';
import 'footprint_outline.dart';
import 'gemini_vision_service.dart';
import 'rock_lithology.dart';

/// Whether a photo shows what the user said it shows.
enum SectionFit { match, mismatch, uncertain }

/// Answer from the rock, shark tooth or footprint identifier.
class SectionVisionResult {
  const SectionVisionResult({
    required this.fit,
    this.labels = const [],
    this.reason,
    this.suggestedSection,
  });

  final SectionFit fit;

  /// Best guess first.
  final List<({String label, int confidence})> labels;
  final String? reason;
  final IdentifySection? suggestedSection;
}

/// Shark genera the shark tooth identifier may answer with.
abstract final class SharkTeeth {
  static const other = 'other_shark';

  static const taxa = <String, ({String commonGroup, String family})>{
    'Otodus': (commonGroup: 'Megatooth shark', family: 'Otodontidae'),
    'Hemipristis': (commonGroup: 'Snaggletooth shark', family: 'Hemigaleidae'),
    'Carcharhinus': (commonGroup: 'Gray shark', family: 'Carcharhinidae'),
    'Carcharias': (commonGroup: 'Sand tiger shark', family: 'Carchariidae'),
    'Carcharodon': (commonGroup: 'White shark', family: 'Lamnidae'),
    'Isurus': (commonGroup: 'Mako shark', family: 'Lamnidae'),
    'Galeocerdo': (commonGroup: 'Tiger shark', family: 'Galeocerdonidae'),
  };
}

/// Track-maker groups. A footprint cannot give a species.
abstract final class TrackMakers {
  static const names = <String, String>{
    'theropod': 'Meat-eating dinosaur (theropod)',
    'ornithopod': 'Plant-eating dinosaur (ornithopod)',
    'bird': 'Bird',
    'quadruped': 'Four-footed dinosaur',
    'other_track': 'Other track-maker',
  };
}

/// One prompt per section, so each can be tuned or replaced by a trained
/// model without touching the others.
class SectionVision {
  const SectionVision(this._vision);

  final GeminiVisionService _vision;

  Future<SectionVisionResult> rock(
    Uint8List jpeg, {
    required String mimeType,
    String? userNotes,
  }) => _classify(
    section: IdentifySection.rock,
    labels: RockLithology.labels,
    images: [(jpeg, mimeType)],
    userNotes: userNotes,
    task: '''
The user says this photo shows a rock. Name the rock type from grain size,
layering, crystals, pebbles and how it breaks. Use other_rock if none fit.''',
  );

  Future<SectionVisionResult> sharkTooth(
    Uint8List jpeg, {
    required String mimeType,
    String? userNotes,
  }) => _classify(
    section: IdentifySection.sharkTooth,
    labels: [...SharkTeeth.taxa.keys, SharkTeeth.other],
    images: [(jpeg, mimeType)],
    userNotes: userNotes,
    task: '''
The user says this photo shows a shark tooth. Name the genus from the crown
shape, serrations, side cusps, root and size. Megalodon is Otodus.
Use other_shark for any shark not in the list. Ray tooth plates and teeth of
other animals are a mismatch that belongs in "fossil".''',
  );

  /// [overlay] is the photo with the user's outline drawn on it, and
  /// [silhouette] is that outline alone.
  Future<SectionVisionResult> footprint({
    required Uint8List overlay,
    required Uint8List silhouette,
    String? userNotes,
  }) => _classify(
    section: IdentifySection.footprint,
    labels: TrackMakers.names.keys.toList(),
    images: [(overlay, 'image/jpeg'), (silhouette, 'image/png')],
    userNotes: userNotes,
    task: '''
The user says this photo shows a footprint and has checked the orange outline.
The second image is that outline alone. Name the track-maker group mainly from
the outline: number and spread of toes, toe length and width, claw marks and
heel shape.
- theropod: three narrow toes, often with claw marks, longer than wide
- ornithopod: three broad rounded toes, about as wide as long
- bird: thin toes spread very wide, usually small
- quadruped: sauropod, stegosaur or ankylosaur prints
Never name a species. Keep confidence low when groups are hard to separate.''',
  );

  /// Traces the clearest footprint. Returns null if none is visible.
  Future<List<Offset>?> traceFootprint(Uint8List jpeg) async {
    final raw = await _vision.generateJson(
      prompt: '''
Trace the edge of the single clearest footprint in this photo.
Return 16 to 32 points in order around the outline, including the tip of each
toe and the gaps between toes. x runs 0 to 1000 from left to right and y runs
0 to 1000 from top to bottom of the photo.
If there is no footprint, set found to false and leave points empty.
Respond with JSON only.''',
      schema: const {
        'type': 'object',
        'properties': {
          'found': {'type': 'boolean'},
          'points': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'x': {'type': 'integer'},
                'y': {'type': 'integer'},
              },
              'required': ['x', 'y'],
            },
          },
        },
        'required': ['found', 'points'],
      },
      images: [(jpeg, 'image/jpeg')],
    );
    return parseOutline(raw);
  }

  Future<SectionVisionResult> _classify({
    required IdentifySection section,
    required List<String> labels,
    required List<(Uint8List, String)> images,
    required String task,
    String? userNotes,
  }) async {
    final notes = userNotes?.trim() ?? '';
    final notesBlock = notes.isEmpty
        ? ''
        : '\nUser field notes (context, not proven facts):\n"""\n$notes\n"""\n';
    final raw = await _vision.generateJson(
      prompt:
          '''
$task
$notesBlock
Set fit to one of:
- "match": the photo shows this; give up to 3 answers, best first
- "mismatch": it clearly shows something else; leave answers empty and set
  suggestedSection to fossil, rock, shark_tooth or footprint if one fits
- "uncertain": the photo is too unclear to tell; leave answers empty

Allowed labels: ${labels.join(', ')}.
Confidence is an integer 0-100. Give a short reason in plain words.
Respond with JSON only.''',
      schema: {
        'type': 'object',
        'properties': {
          'fit': {
            'type': 'string',
            'enum': ['match', 'mismatch', 'uncertain'],
          },
          'answers': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'label': {'type': 'string', 'enum': labels},
                'confidence': {'type': 'integer'},
              },
              'required': ['label', 'confidence'],
            },
          },
          'reason': {'type': 'string'},
          'suggestedSection': {
            'type': 'string',
            'enum': ['fossil', 'rock', 'shark_tooth', 'footprint', 'none'],
          },
        },
        'required': ['fit', 'answers', 'reason'],
      },
      images: images,
    );
    return parseResult(raw, section: section, allowed: labels);
  }

  /// Labels outside [allowed] are dropped. A match with no usable label is
  /// reported as uncertain rather than shown as an answer.
  static SectionVisionResult parseResult(
    String raw, {
    required IdentifySection section,
    required List<String> allowed,
  }) {
    final data = _decode(raw);
    final answers = [
      for (final item in data['answers'] as List<dynamic>? ?? const [])
        if (item is Map && allowed.contains(item['label']))
          (
            label: item['label'] as String,
            confidence: switch (item['confidence']) {
              final num n => n.round().clamp(0, 100),
              _ => 0,
            },
          ),
    ]..sort((a, b) => b.confidence.compareTo(a.confidence));

    var fit = switch (data['fit']) {
      'match' => SectionFit.match,
      'mismatch' => SectionFit.mismatch,
      _ => SectionFit.uncertain,
    };
    if (fit == SectionFit.match && answers.isEmpty) fit = SectionFit.uncertain;

    final reason = (data['reason'] as String?)?.trim() ?? '';
    final suggested = IdentifySection.fromWire(
      data['suggestedSection'] as String?,
    );
    return SectionVisionResult(
      fit: fit,
      labels: fit == SectionFit.match ? answers.take(3).toList() : const [],
      reason: reason.isEmpty ? null : reason,
      suggestedSection: fit == SectionFit.mismatch && suggested != section
          ? suggested
          : null,
    );
  }

  /// Reads a traced outline. Null if there is no print or the trace is too
  /// crude to use.
  static List<Offset>? parseOutline(String raw) {
    final data = _decode(raw);
    if (data['found'] != true) return null;
    final points = [
      for (final p in data['points'] as List<dynamic>? ?? const [])
        if (p is Map && p['x'] is num && p['y'] is num)
          Offset(
            ((p['x'] as num) / 1000).clamp(0, 1).toDouble(),
            ((p['y'] as num) / 1000).clamp(0, 1).toDouble(),
          ),
    ];
    return FootprintOutline.simplify(points);
  }

  static Map<String, dynamic> _decode(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      // Reported below with a message the user can act on.
    }
    throw GeminiVisionException('The answer was cut off. Please try again.');
  }
}

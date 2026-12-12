import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'identify_section.dart';

/// User-captured or gallery-picked image passed from Identify → ID Result.
class CapturedSpecimen {
  const CapturedSpecimen({
    required this.bytes,
    this.path,
    this.section = IdentifySection.fossil,
    this.outline,
  });

  final Uint8List bytes;
  final String? path;
  final IdentifySection section;

  /// Footprint outline the user approved. Points run from (0, 0) at the top
  /// left of the photo to (1, 1) at the bottom right.
  final List<Offset>? outline;
}

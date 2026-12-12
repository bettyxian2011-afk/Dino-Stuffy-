import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:image/image.dart' as img;

/// Image work for footprint outlines. Outline points are fractions of the
/// photo size, so they stay valid at any resolution.
abstract final class FootprintOutline {
  static const minPoints = 3;

  /// Silhouette side length. Matches the published footprint outline data
  /// (Hartmann et al. 2026), so a trained outline model can replace Gemini.
  static const silhouetteSide = 100;

  /// Shown when no outline could be traced: a plain three-toed print.
  static const starter = <Offset>[
    Offset(0.50, 0.14),
    Offset(0.57, 0.30),
    Offset(0.58, 0.46),
    Offset(0.70, 0.34),
    Offset(0.81, 0.28),
    Offset(0.78, 0.44),
    Offset(0.65, 0.62),
    Offset(0.58, 0.82),
    Offset(0.50, 0.87),
    Offset(0.42, 0.82),
    Offset(0.35, 0.62),
    Offset(0.22, 0.44),
    Offset(0.19, 0.28),
    Offset(0.30, 0.34),
    Offset(0.42, 0.46),
    Offset(0.43, 0.30),
  ];

  /// [starter] kept in proportion and centered on a photo of this shape.
  static List<Offset> starterFor(double aspectRatio) {
    final dx = aspectRatio > 1 ? 1 / aspectRatio : 1.0;
    final dy = aspectRatio < 1 ? aspectRatio : 1.0;
    return [
      for (final p in starter)
        Offset(0.5 + (p.dx - 0.5) * dx, 0.5 + (p.dy - 0.5) * dy),
    ];
  }

  /// Cleans an automatic trace so it is easy to edit by hand.
  ///
  /// Raw traces can cross themselves or have a hundred points. This looks out
  /// from the middle in [sectors] directions and keeps the farthest point in
  /// each, which cannot cross itself. Returns null if too little is left.
  static List<Offset>? simplify(List<Offset> raw, {int sectors = 24}) {
    if (raw.isEmpty) return null;
    var box = Rect.fromPoints(raw.first, raw.first);
    for (final p in raw) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final farthest = List<Offset?>.filled(sectors, null);
    for (final p in raw) {
      final ray = p - box.center;
      final turn = (ray.direction + math.pi) / (2 * math.pi);
      final i = (turn * sectors).floor() % sectors;
      final kept = farthest[i];
      if (kept == null || ray.distance > (kept - box.center).distance) {
        farthest[i] = p;
      }
    }
    final outline = farthest.nonNulls.toList();
    return outline.length < 6 ? null : outline;
  }

  /// Turns the photo upright and shrinks it, so the picture the user traces on
  /// is the one that gets identified. Returns null for unreadable formats.
  static Uint8List? prepare(Uint8List bytes, {int maxSide = 1024}) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var photo = img.bakeOrientation(decoded);
    if (photo.width > maxSide || photo.height > maxSide) {
      photo = photo.width >= photo.height
          ? img.copyResize(photo, width: maxSide)
          : img.copyResize(photo, height: maxSide);
    }
    return img.encodeJpg(photo, quality: 85);
  }

  /// Draws the outline on the photo.
  static Uint8List overlay(Uint8List jpeg, List<Offset> outline) {
    final photo = img.decodeImage(jpeg);
    if (photo == null) throw const FormatException('Unreadable photo.');
    img.drawPolygon(
      photo,
      vertices: [
        for (final p in outline)
          img.Point(p.dx * (photo.width - 1), p.dy * (photo.height - 1)),
      ],
      color: img.ColorRgb8(255, 80, 0),
      thickness: 4,
    );
    return img.encodeJpg(photo, quality: 80);
  }

  /// Black footprint on white, centered, keeping its real proportions.
  static Uint8List silhouette(
    List<Offset> outline, {
    required double aspectRatio,
    int side = silhouetteSide,
  }) {
    final points = [for (final p in outline) Offset(p.dx * aspectRatio, p.dy)];
    var box = Rect.fromPoints(points.first, points.first);
    for (final p in points) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final scale = box.longestSide == 0 ? 0.0 : side * 0.9 / box.longestSide;
    final canvas = img.Image(width: side, height: side)
      ..clear(img.ColorRgb8(255, 255, 255));
    img.fillPolygon(
      canvas,
      vertices: [
        for (final p in points)
          img.Point(
            side / 2 + (p.dx - box.center.dx) * scale,
            side / 2 + (p.dy - box.center.dy) * scale,
          ),
      ],
      color: img.ColorRgb8(0, 0, 0),
    );
    return img.encodePng(canvas);
  }

  static double aspectRatioOf(Uint8List bytes) {
    final photo = img.decodeImage(bytes);
    if (photo == null || photo.height == 0) return 1;
    return photo.width / photo.height;
  }
}

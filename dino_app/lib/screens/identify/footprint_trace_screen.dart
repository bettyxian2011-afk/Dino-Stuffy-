import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/services/footprint_outline.dart';
import '../../data/strata_services.dart';
import '../../models/captured_specimen.dart';
import '../../models/identify_section.dart';
import '../../theme/strata_theme.dart';
import '../../widgets/gradient_cta_button.dart';

typedef FootprintTracer = Future<List<Offset>?> Function(Uint8List jpeg);

/// Traces the footprint, then lets the user fix the outline before it is sent
/// to the footprint identifier.
class FootprintTraceScreen extends StatefulWidget {
  const FootprintTraceScreen({
    super.key,
    required this.captured,
    this.tracer = StrataServices.traceFootprint,
    this.onIdentify,
  });

  final CapturedSpecimen captured;
  final FootprintTracer tracer;

  /// Defaults to opening the result screen.
  final ValueChanged<CapturedSpecimen>? onIdentify;

  @override
  State<FootprintTraceScreen> createState() => _FootprintTraceScreenState();
}

class _FootprintTraceScreenState extends State<FootprintTraceScreen> {
  Uint8List? _photo;
  double _aspectRatio = 1;
  bool _tracing = true;
  bool _traced = false;
  bool _failed = false;
  List<Offset> _suggested = FootprintOutline.starter;
  List<Offset> _points = const [];
  int? _dragging;

  @override
  void initState() {
    super.initState();
    _trace();
  }

  Future<void> _trace() async {
    // Let the loading state paint before the photo is decoded.
    await Future<void>.delayed(Duration.zero);
    final photo = FootprintOutline.prepare(widget.captured.bytes);
    if (!mounted) return;
    if (photo == null) {
      setState(() => _tracing = false);
      return;
    }
    setState(() {
      _photo = photo;
      _aspectRatio = FootprintOutline.aspectRatioOf(photo);
    });

    List<Offset>? outline;
    var failed = false;
    try {
      outline = await widget.tracer(photo);
    } catch (error) {
      // The user can still trace by hand from the starter shape.
      failed = true;
      debugPrint('Footprint trace failed: $error');
    }
    if (!mounted) return;
    setState(() {
      _tracing = false;
      _traced = outline != null;
      _failed = failed;
      _suggested = outline ?? FootprintOutline.starterFor(_aspectRatio);
      _points = [..._suggested];
    });
  }

  void _identify() {
    final specimen = CapturedSpecimen(
      bytes: _photo!,
      path: widget.captured.path,
      section: IdentifySection.footprint,
      outline: List.unmodifiable(_points),
    );
    final onIdentify = widget.onIdentify;
    if (onIdentify != null) {
      onIdentify(specimen);
    } else {
      context.pushReplacement('/id-result', extra: specimen);
    }
  }

  int? _pointNear(Offset position, Size size) {
    const reach = 28.0;
    int? nearest;
    var best = reach;
    for (final (i, p) in _points.indexed) {
      final distance = (_toScreen(p, size) - position).distance;
      if (distance < best) {
        best = distance;
        nearest = i;
      }
    }
    return nearest;
  }

  static Offset _toScreen(Offset p, Size size) =>
      Offset(p.dx * size.width, p.dy * size.height);

  static Offset _toPhoto(Offset p, Size size) => Offset(
    (p.dx / size.width).clamp(0.0, 1.0),
    (p.dy / size.height).clamp(0.0, 1.0),
  );

  /// Adds a point into the nearest edge of the outline.
  void _addPoint(Offset position, Size size) {
    if (_pointNear(position, size) != null) return;
    var edge = 0;
    var best = double.infinity;
    for (var i = 0; i < _points.length; i++) {
      final distance = _distanceToSegment(
        position,
        _toScreen(_points[i], size),
        _toScreen(_points[(i + 1) % _points.length], size),
      );
      if (distance < best) {
        best = distance;
        edge = i;
      }
    }
    setState(() => _points.insert(edge + 1, _toPhoto(position, size)));
  }

  void _removePoint(Offset position, Size size) {
    final i = _pointNear(position, size);
    if (i == null || _points.length <= FootprintOutline.minPoints) return;
    setState(() => _points.removeAt(i));
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    if (ab.distanceSquared == 0) return (p - a).distance;
    final t = ((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared;
    return (p - (a + ab * math.min(1, math.max(0, t)))).distance;
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final ready = photo != null && !_tracing;
    return Scaffold(
      backgroundColor: StrataColors.ink,
      appBar: AppBar(
        backgroundColor: StrataColors.ink,
        foregroundColor: Colors.white,
        title: Text(
          'Check the outline',
          style: GoogleFonts.dmSans(color: Colors.white),
        ),
        actions: [
          if (ready)
            TextButton(
              onPressed: () => setState(() => _points = [..._suggested]),
              child: const Text('Reset'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Text(
                _message(photo),
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
            Expanded(
              child: photo == null
                  ? const SizedBox.shrink()
                  : Center(
                      child: AspectRatio(
                        aspectRatio: _aspectRatio,
                        child: _editor(photo),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: ready
                  ? GradientCtaButton(
                      label: 'Identify footprint',
                      onPressed: _identify,
                    )
                  : photo == null && !_tracing
                  ? const SizedBox.shrink()
                  : const CircularProgressIndicator(color: StrataColors.gold),
            ),
          ],
        ),
      ),
    );
  }

  String _message(Uint8List? photo) {
    if (_tracing) return 'Tracing the footprint…';
    if (photo == null) {
      return 'This photo format cannot be traced. Go back and choose a JPEG '
          'or PNG photo.';
    }
    const help =
        'Drag a dot to move it, tap to add one, double tap to remove one.';
    if (_traced) return help;
    return _failed
        ? 'Automatic tracing is not available right now, so here is a '
              'starter shape. $help'
        : 'No footprint was found, so here is a starter shape. $help';
  }

  Widget _editor(Uint8List photo) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return GestureDetector(
          key: const Key('footprint-editor'),
          // onPanDown has the touch point before the drag threshold moves it.
          onPanDown: (d) => _dragging = _pointNear(d.localPosition, size),
          onPanUpdate: (d) {
            final i = _dragging;
            if (i == null || _tracing) return;
            setState(() => _points[i] = _toPhoto(d.localPosition, size));
          },
          onTapUp: _tracing ? null : (d) => _addPoint(d.localPosition, size),
          onDoubleTapDown: _tracing
              ? null
              : (d) => _removePoint(d.localPosition, size),
          // Without this, Flutter ignores onDoubleTapDown.
          onDoubleTap: () {},
          child: CustomPaint(
            foregroundPainter: _OutlinePainter(List.of(_points)),
            child: Image.memory(photo, fit: BoxFit.fill, gaplessPlayback: true),
          ),
        );
      },
    );
  }
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter(this.points);

  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final screen = [
      for (final p in points) Offset(p.dx * size.width, p.dy * size.height),
    ];
    final path = Path()..addPolygon(screen, true);
    canvas
      ..drawPath(
        path,
        Paint()..color = StrataColors.orange.withValues(alpha: 0.22),
      )
      ..drawPath(
        path,
        Paint()
          ..color = StrataColors.orange
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round,
      );
    for (final p in screen) {
      canvas
        ..drawCircle(p, 8, Paint()..color = Colors.white)
        ..drawCircle(p, 5.5, Paint()..color = StrataColors.orange);
    }
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => !listEquals(old.points, points);
}

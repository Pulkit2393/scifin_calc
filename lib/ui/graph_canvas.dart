import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/math/math_engine.dart';

/// One plotted function: expression in `x` plus its legend color (§2.2-G).
class GraphFunctionSpec {
  const GraphFunctionSpec(this.expression, this.color);
  final String expression;
  final Color color;
}

/// Interactive plot canvas: 60fps CustomPainter, pan/pinch-zoom, trace
/// crosshair, grid, root and intersection markers (spec §2.2-G).
class GraphCanvas extends StatefulWidget {
  const GraphCanvas({
    super.key,
    required this.functions,
    this.angleUnit = AngleUnit.deg,
    this.onTrace,
    this.viewResetToken = 0,
  });

  final List<GraphFunctionSpec> functions;
  final AngleUnit angleUnit;
  final void Function(double x, double? y)? onTrace;
  final int viewResetToken;

  @override
  State<GraphCanvas> createState() => GraphCanvasState();
}

class GraphCanvasState extends State<GraphCanvas> {
  double _centerX = 0;
  double _centerY = 0;
  double _spanX = 20;
  double _spanY = 14;
  double? _traceX;
  double _lastScale = 1;
  Offset _lastFocal = Offset.zero;

  @override
  void didUpdateWidget(GraphCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewResetToken != widget.viewResetToken) {
      setState(() {
        _centerX = 0;
        _centerY = 0;
        _spanX = 20;
        _spanY = 14;
        _traceX = null;
      });
    }
  }

  void _reportTrace(double x) {
    if (widget.functions.isEmpty) return;
    final fn = GraphEngine.fromExpression(
      widget.functions.first.expression,
      angleUnit: widget.angleUnit,
    );
    double? y;
    try {
      final v = fn(x);
      y = v.isFinite ? v : null;
    } catch (_) {
      y = null;
    }
    widget.onTrace?.call(x, y);
  }

  @override
  Widget build(BuildContext context) {
    final fns = [
      for (final f in widget.functions)
        (
          GraphEngine.fromExpression(f.expression, angleUnit: widget.angleUnit),
          f.color,
        ),
    ];
    final xMin = _centerX - _spanX / 2;
    final xMax = _centerX + _spanX / 2;

    final roots = <({double x, double y, Color color})>[];
    final intersections = <({double x, double y})>[];
    for (final (fn, color) in fns) {
      for (final r in GraphEngine.findRoots(fn, xMin, xMax, samples: 200)) {
        final y = _safe(fn, r);
        if (y != null) roots.add((x: r, y: y, color: color));
      }
    }
    for (var i = 0; i < fns.length; i++) {
      for (var j = i + 1; j < fns.length; j++) {
        intersections.addAll(
          GraphEngine.findIntersections(
            fns[i].$1,
            fns[j].$1,
            xMin,
            xMax,
            samples: 200,
          ),
        );
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          onScaleStart: (details) {
            _lastScale = 1;
            _lastFocal = details.focalPoint;
          },
          onScaleUpdate: (details) {
            final dx = details.focalPoint.dx - _lastFocal.dx;
            final dy = details.focalPoint.dy - _lastFocal.dy;
            final scaleDelta = details.scale / _lastScale;
            setState(() {
              final unitsPerPixelX = _spanX / size.width;
              final unitsPerPixelY = _spanY / size.height;
              _centerX -= dx * unitsPerPixelX;
              _centerY += dy * unitsPerPixelY;
              if (scaleDelta != 1 && scaleDelta > 0) {
                _spanX = (_spanX / scaleDelta).clamp(1e-3, 1e6);
                _spanY = (_spanY / scaleDelta).clamp(1e-3, 1e6);
              }
            });
            _lastScale = 1;
            _lastFocal = details.focalPoint;
          },
          onTapDown: (details) {
            final x =
                _centerX +
                (details.localPosition.dx / size.width - 0.5) * _spanX;
            setState(() => _traceX = x);
            _reportTrace(x);
          },
          child: CustomPaint(
            size: size,
            painter: _GraphPainter(
              samples: [
                for (final (fn, _) in fns)
                  GraphEngine.sampleAdaptive(
                    fn,
                    xMin,
                    xMax,
                    initialIntervals: 72,
                  ),
              ],
              colors: [for (final f in widget.functions) f.color],
              roots: roots,
              intersections: intersections,
              centerX: _centerX,
              centerY: _centerY,
              spanX: _spanX,
              spanY: _spanY,
              traceX: _traceX,
              traceY: _traceX == null ? null : _safe(fns.first.$1, _traceX!),
              dark: Theme.of(context).brightness == Brightness.dark,
            ),
          ),
        );
      },
    );
  }

  double? _safe(RealFunction fn, double x) {
    try {
      final y = fn(x);
      return y.isFinite ? y : null;
    } catch (_) {
      return null;
    }
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.samples,
    required this.colors,
    required this.roots,
    required this.intersections,
    required this.centerX,
    required this.centerY,
    required this.spanX,
    required this.spanY,
    required this.traceX,
    required this.traceY,
    required this.dark,
  });

  final List<List<({double x, double? y})>> samples;
  final List<Color> colors;
  final List<({double x, double y, Color color})> roots;
  final List<({double x, double y})> intersections;
  final double centerX;
  final double centerY;
  final double spanX;
  final double spanY;
  final double? traceX;
  final double? traceY;
  final bool dark;

  Offset _toPx(double x, double y, Size size) => Offset(
    (x - (centerX - spanX / 2)) / spanX * size.width,
    size.height - (y - (centerY - spanY / 2)) / spanY * size.height,
  );

  double _niceStep(double span) {
    final raw = span / 10;
    final pow10 = math.pow(10, (math.log(raw) / math.ln10).floor());
    final normalized = raw / pow10;
    final nice = normalized < 1.5
        ? 1
        : normalized < 3.5
        ? 2
        : normalized < 7.5
        ? 5
        : 10;
    return nice * pow10.toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bg = dark ? const Color(0xFF141519) : Colors.white;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final gridColor = dark ? const Color(0xFF2A2C33) : const Color(0xFFE3E6EC);
    final axisColor = dark ? const Color(0xFF9AA0AE) : const Color(0xFF6B7280);
    final xMin = centerX - spanX / 2;
    final xMax = centerX + spanX / 2;
    final yMin = centerY - spanY / 2;
    final yMax = centerY + spanY / 2;

    final gx = _niceStep(spanX);
    final gy = _niceStep(spanY);
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    var startX = (xMin / gx).floor() * gx;
    for (var x = startX; x <= xMax; x += gx) {
      final p = _toPx(x, yMin, size);
      canvas.drawLine(p, Offset(p.dx, 0), gridPaint);
    }
    var startY = (yMin / gy).floor() * gy;
    for (var y = startY; y <= yMax; y += gy) {
      final p = _toPx(xMin, y, size);
      canvas.drawLine(p, Offset(size.width, p.dy), gridPaint);
    }

    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 1.5;
    if (0 >= yMin && 0 <= yMax) {
      final a = _toPx(xMin, 0, size);
      canvas.drawLine(Offset(0, a.dy), Offset(size.width, a.dy), axisPaint);
    }
    if (0 >= xMin && 0 <= xMax) {
      final a = _toPx(0, yMin, size);
      canvas.drawLine(Offset(a.dx, 0), Offset(a.dx, size.height), axisPaint);
    }

    // Curves (broken at undefined/asymptote points).
    for (var fi = 0; fi < samples.length; fi++) {
      final pts = samples[fi];
      final paint = Paint()
        ..color = colors[fi % colors.length]
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      final path = Path();
      var pen = false;
      Offset? prev;
      for (final pt in pts) {
        if (pt.y == null || pt.y! < yMin - spanY || pt.y! > yMax + spanY) {
          pen = false;
          prev = null;
          continue;
        }
        final p = _toPx(pt.x, pt.y!, size);
        // Break across near-vertical asymptote jumps instead of
        // drawing a false vertical line (Rule of 9 §1.4).
        final jump = prev != null && (p.dy - prev.dy).abs() > size.height * 1.5;
        if (!pen || jump) {
          path.moveTo(p.dx, p.dy);
          pen = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
        prev = p;
      }
      canvas.drawPath(path, paint);
    }

    // Root markers.
    for (final r in roots) {
      final p = _toPx(r.x, r.y, size);
      canvas.drawCircle(p, 4, Paint()..color = r.color);
      canvas.drawCircle(p, 7, Paint()..color = r.color.withValues(alpha: 0.4));
    }
    // Intersection diamonds.
    final interPaint = Paint()..color = const Color(0xFF8E44AD);
    for (final it in intersections) {
      final p = _toPx(it.x, it.y, size);
      final d = Path()
        ..moveTo(p.dx, p.dy - 6)
        ..lineTo(p.dx + 6, p.dy)
        ..lineTo(p.dx, p.dy + 6)
        ..lineTo(p.dx - 6, p.dy)
        ..close();
      canvas.drawPath(d, interPaint);
    }
    // Trace crosshair.
    if (traceX != null && traceY != null) {
      final p = _toPx(traceX!, traceY!, size);
      final cross = Paint()
        ..color = axisColor
        ..strokeWidth = 1;
      canvas.drawLine(Offset(p.dx, 0), Offset(p.dx, size.height), cross);
      canvas.drawLine(Offset(0, p.dy), Offset(size.width, p.dy), cross);
      canvas.drawCircle(p, 5, Paint()..color = Colors.orange);
    }
  }

  @override
  bool shouldRepaint(covariant _GraphPainter old) => true;
}

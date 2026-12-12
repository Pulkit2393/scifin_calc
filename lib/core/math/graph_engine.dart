import 'dart:math' as math;

import 'angle_unit.dart';
import 'expression_engine.dart';

typedef RealFunction = double Function(double x);

/// Function sampling and root / extrema / intersection finding (§3.6-G).
/// Undefined points (domain errors, infinities) are reported as null so
/// the canvas can break the polyline instead of drawing asymptotes.
class GraphEngine {
  GraphEngine._();

  static double? _tryEval(RealFunction f, double x) {
    try {
      final y = f(x);
      return y.isFinite ? y : null;
    } on MathDomainException {
      return null;
    }
  }

  /// Uniform sampling; null entries mark undefined points.
  static List<({double x, double? y})> sample(
    RealFunction f,
    double xMin,
    double xMax, {
    int count = 200,
  }) {
    if (count < 2) throw ArgumentError('count must be at least 2');
    return [
      for (var i = 0; i < count; i++)
        (
          x: xMin + (xMax - xMin) * i / (count - 1),
          y: _tryEval(f, xMin + (xMax - xMin) * i / (count - 1)),
        ),
    ];
  }

  /// Adaptive sampling for steep/high-degree curves (Rule of 9 §1.4):
  /// intervals subdivide where the midpoint deviates from linear
  /// interpolation (curvature), so `x^9` stays smooth near ±1.5 while
  /// flat regions near 0 stay sparse. Intervals that straddle a
  /// discontinuity (sign flip with a blow-up midpoint, e.g. `tan(x)`
  /// or `1/(x-2)`) subdivide toward the singularity and then emit a
  /// null break marker so polylines never draw false verticals.
  static List<({double x, double? y})> sampleAdaptive(
    RealFunction f,
    double xMin,
    double xMax, {
    int initialIntervals = 60,
    int maxDepth = 12,
    int maxPoints = 2000,
  }) {
    if (initialIntervals < 1) {
      throw ArgumentError('initialIntervals must be at least 1');
    }
    final out = <({double x, double? y})>[];
    final y0 = _tryEval(f, xMin);
    out.add((x: xMin, y: y0));

    void walk(double a, double? ya, double b, double? yb, int depth) {
      final m = (a + b) / 2;
      final ym = _tryEval(f, m);
      var subdivide = false;
      var suspectDiscontinuity = false;
      if (ya != null && yb != null && ym != null) {
        final err = (ym - (ya + yb) / 2).abs();
        final tol = 2e-3 * (1 + ym.abs());
        final big = math.max(ya.abs(), yb.abs());
        final minAbs = math.min(ya.abs(), yb.abs());
        suspectDiscontinuity = ya != 0 &&
            yb != 0 &&
            ya.sign != yb.sign &&
            (ym.abs() > 2 * big ||
                // Near-terminal huge sign flip (e.g. tan at its grid
                // asymptote, where values stay finite but enormous).
                (depth >= maxDepth - 2 && minAbs > 1e4));
        subdivide = err > tol || suspectDiscontinuity;
      } else if (ym == null) {
        // Undefined midpoint: refine toward the singularity, then break.
        subdivide = true;
      }
      if (!subdivide || depth >= maxDepth || out.length >= maxPoints) {
        if ((ym == null || suspectDiscontinuity) &&
            ya != null &&
            yb != null) {
          out.add((x: m, y: null));
        }
        out.add((x: b, y: yb));
        return;
      }
      walk(a, ya, m, ym, depth + 1);
      walk(m, ym, b, yb, depth + 1);
    }

    for (var i = 0; i < initialIntervals; i++) {
      final a = xMin + (xMax - xMin) * i / initialIntervals;
      final b = xMin + (xMax - xMin) * (i + 1) / initialIntervals;
      // Re-evaluate endpoints directly to keep intervals independent
      // of previously emitted break markers.
      walk(a, _tryEval(f, a), b, _tryEval(f, b), 0);
    }
    // De-duplicate consecutive identical x (interval joins) keeping
    // the later sample, and drop a leading duplicate of xMin.
    final cleaned = <({double x, double? y})>[];
    for (final p in out) {
      if (cleaned.isNotEmpty && cleaned.last.x == p.x) {
        cleaned[cleaned.length - 1] = p;
      } else {
        cleaned.add(p);
      }
    }
    return cleaned;
  }


  static double _bisect(
      double Function(double) h, double a, double b, double fa) {
    var lo = a;
    var hi = b;
    var flo = fa;
    for (var i = 0; i < 90; i++) {
      final mid = (lo + hi) / 2;
      final fm = h(mid);
      if (fm == 0 || (hi - lo).abs() < 1e-13) return mid;
      if (flo.sign * fm.sign <= 0) {
        hi = mid;
      } else {
        lo = mid;
        flo = fm;
      }
    }
    return (lo + hi) / 2;
  }

  static void _addDistinct(List<double> roots, double candidate) {
    if (roots.any((r) => (r - candidate).abs() < 1e-6)) return;
    roots.add(candidate);
  }

  /// All real roots of [f] in [xMin, xMax] (sign-change bisection plus
  /// tangent-touch detection at local minima of |f|).
  static List<double> findRoots(
    RealFunction f,
    double xMin,
    double xMax, {
    int samples = 400,
  }) {
    final pts = sample(f, xMin, xMax, count: samples);
    final roots = <double>[];
    for (var i = 0; i + 1 < pts.length; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      if (a.y == null || b.y == null) continue;
      if (a.y == 0) _addDistinct(roots, a.x);
      if (a.y!.sign * b.y!.sign < 0) {
        final r = _bisect((x) => _tryEval(f, x) ?? double.nan, a.x, b.x, a.y!);
        // Reject convergence onto a singularity (e.g. asymptote).
        final fr = _tryEval(f, r);
        if (fr != null && fr.abs() < 1e-6) _addDistinct(roots, r);
      }
    }
    // Tangent touches: local minima of |f| that reach (near) zero.
    for (var i = 1; i + 1 < pts.length; i++) {
      final y0 = pts[i - 1].y;
      final y1 = pts[i].y;
      final y2 = pts[i + 1].y;
      if (y0 == null || y1 == null || y2 == null) continue;
      if (y1.abs() <= y0.abs() && y1.abs() <= y2.abs() && y1.abs() < 1e-2) {
        final r = _minimizeAbs(f, pts[i - 1].x, pts[i + 1].x);
        final fr = _tryEval(f, r);
        if (fr != null && fr.abs() < 1e-7) _addDistinct(roots, r);
      }
    }
    roots.sort();
    return roots;
  }

  static double _minimizeAbs(RealFunction f, double a, double b) {
    double g(double x) => _tryEval(f, x)?.abs() ?? double.infinity;
    const gr = 0.6180339887498949;
    var lo = a;
    var hi = b;
    var c = hi - gr * (hi - lo);
    var d = lo + gr * (hi - lo);
    var fc = g(c);
    var fd = g(d);
    for (var i = 0; i < 80; i++) {
      if (fc < fd) {
        hi = d;
        d = c;
        fd = fc;
        c = hi - gr * (hi - lo);
        fc = g(c);
      } else {
        lo = c;
        c = d;
        fc = fd;
        d = lo + gr * (hi - lo);
        fd = g(d);
      }
    }
    return (lo + hi) / 2;
  }

  /// Local extrema in [xMin, xMax] via derivative sign changes refined
  /// by golden-section search.
  static List<({double x, double y, bool isMax})> findExtrema(
    RealFunction f,
    double xMin,
    double xMax, {
    int samples = 200,
  }) {
    final pts = sample(f, xMin, xMax, count: samples);
    final extrema = <({double x, double y, bool isMax})>[];
    for (var i = 1; i + 1 < pts.length; i++) {
      final y0 = pts[i - 1].y;
      final y1 = pts[i].y;
      final y2 = pts[i + 1].y;
      if (y0 == null || y1 == null || y2 == null) continue;
      final isMax = y1 >= y0 && y1 >= y2 && (y1 > y0 || y1 > y2);
      final isMin = y1 <= y0 && y1 <= y2 && (y1 < y0 || y1 < y2);
      if (!isMax && !isMin) continue;
      final r = isMax
          ? _goldenExtremum(f, pts[i - 1].x, pts[i + 1].x, maximize: true)
          : _goldenExtremum(f, pts[i - 1].x, pts[i + 1].x, maximize: false);
      final yr = _tryEval(f, r);
      if (yr == null) continue;
      // Skip asymptote jumps masquerading as extrema.
      if (yr.abs() > 1e7) continue;
      if (extrema.any((e) => (e.x - r).abs() < 1e-5)) continue;
      extrema.add((x: r, y: yr, isMax: isMax));
    }
    extrema.sort((a, b) => a.x.compareTo(b.x));
    return extrema;
  }

  static double _goldenExtremum(RealFunction f, double a, double b,
      {required bool maximize}) {
    double g(double x) {
      final y = _tryEval(f, x);
      if (y == null) return maximize ? double.negativeInfinity : double.infinity;
      return maximize ? -y : y;
    }

    const gr = 0.6180339887498949;
    var lo = a;
    var hi = b;
    var c = hi - gr * (hi - lo);
    var d = lo + gr * (hi - lo);
    var fc = g(c);
    var fd = g(d);
    for (var i = 0; i < 80; i++) {
      if (fc < fd) {
        hi = d;
        d = c;
        fd = fc;
        c = hi - gr * (hi - lo);
        fc = g(c);
      } else {
        lo = c;
        c = d;
        fc = fd;
        d = lo + gr * (hi - lo);
        fd = g(d);
      }
    }
    return (lo + hi) / 2;
  }

  /// Intersection points of f and g in [xMin, xMax]; singularities are
  /// rejected so asymptotes never masquerade as intersections.
  static List<({double x, double y})> findIntersections(
    RealFunction f,
    RealFunction g,
    double xMin,
    double xMax, {
    int samples = 400,
  }) {
    double? h(double x) {
      final a = _tryEval(f, x);
      final b = _tryEval(g, x);
      if (a == null || b == null) return null;
      return a - b;
    }

    final xs = <double>[];
    final ys = <double?>[];
    for (var i = 0; i < samples; i++) {
      final x = xMin + (xMax - xMin) * i / (samples - 1);
      xs.add(x);
      ys.add(h(x));
    }
    final results = <({double x, double y})>[];
    void consider(double x) {
      final fx = _tryEval(f, x);
      final gx = _tryEval(g, x);
      if (fx == null || gx == null) return;
      if (fx.abs() > 1e7 || gx.abs() > 1e7) return;
      if ((fx - gx).abs() > 1e-5) return;
      if (results.any((p) => (p.x - x).abs() < 1e-6)) return;
      results.add((x: x, y: fx));
    }

    for (var i = 0; i + 1 < samples; i++) {
      final a = ys[i];
      final b = ys[i + 1];
      if (a == null || b == null) continue;
      if (a == 0) consider(xs[i]);
      if (a.sign * b.sign < 0) {
        consider(_bisect((x) => h(x) ?? double.nan, xs[i], xs[i + 1], a));
      }
    }
    results.sort((p, q) => p.x.compareTo(q.x));
    return results;
  }

  /// Convenience bindings from expression strings using variable `x`.
  static RealFunction fromExpression(String expression,
          {AngleUnit angleUnit = AngleUnit.deg}) =>
      (x) => ExpressionEngine.evaluateAt(expression, x, angleUnit: angleUnit);

  static List<double> rootsOfExpression(
    String expression,
    double xMin,
    double xMax, {
    AngleUnit angleUnit = AngleUnit.deg,
  }) =>
      findRoots(fromExpression(expression, angleUnit: angleUnit), xMin, xMax);

  static List<({double x, double y})> intersectionsOfExpressions(
    String fExpr,
    String gExpr,
    double xMin,
    double xMax, {
    AngleUnit angleUnit = AngleUnit.deg,
  }) =>
      findIntersections(
        fromExpression(fExpr, angleUnit: angleUnit),
        fromExpression(gExpr, angleUnit: angleUnit),
        xMin,
        xMax,
      );
}


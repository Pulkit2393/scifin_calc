import 'dart:math' as math;

import 'complex_number.dart';

/// Classification of a simultaneous linear system (spec §3.6).
enum LinearStatus { unique, noSolution, infiniteSolutions }

class LinearSolution {
  const LinearSolution(this.status, [this.x]);
  final LinearStatus status;

  /// Solution vector; non-null only for [LinearStatus.unique].
  final List<double>? x;
}

/// Equation solvers: linear systems and polynomial roots (§3.6).
class EquationEngine {
  EquationEngine._();

  /// Solves A·x = b by Gaussian elimination with partial pivoting and
  /// classifies the system (unique / inconsistent / dependent).
  /// Rule of 9: 2..9 unknowns x1..x9 (a trivial 1-unknown system is
  /// also accepted); larger systems are rejected.
  static LinearSolution solveLinear(List<List<double>> a, List<double> b) {
    final n = a.length;
    if (n == 0 || b.length != n) {
      throw ArgumentError('Coefficient matrix must be non-empty and square');
    }
    if (n > 9) {
      throw ArgumentError(
          'Linear system size must be within 1..9 unknowns (Rule of 9)');
    }
    // Augmented matrix copy.
    final m = [
      for (var i = 0; i < n; i++)
        [
          if (a[i].length != n) throw ArgumentError('Matrix must be square'),
          ...a[i],
          b[i],
        ],
    ];
    final pivotCols = <int>[];
    var row = 0;
    for (var col = 0; col < n && row < n; col++) {
      var pivot = row;
      var best = m[row][col].abs();
      for (var r = row + 1; r < n; r++) {
        if (m[r][col].abs() > best) {
          best = m[r][col].abs();
          pivot = r;
        }
      }
      if (best < 1e-12) continue;
      if (pivot != row) {
        final tmp = m[pivot];
        m[pivot] = m[row];
        m[row] = tmp;
      }
      pivotCols.add(col);
      final div = m[row][col];
      for (var c = col; c <= n; c++) {
        m[row][c] /= div;
      }
      for (var r = 0; r < n; r++) {
        if (r == row) continue;
        final factor = m[r][col];
        if (factor == 0) continue;
        for (var c = col; c <= n; c++) {
          m[r][c] -= factor * m[row][c];
        }
      }
      row++;
    }
    // Inconsistency: a zero coefficient row with a nonzero RHS.
    for (var r = 0; r < n; r++) {
      final allZero = m[r].sublist(0, n).every((v) => v.abs() < 1e-10);
      if (allZero && m[r][n].abs() > 1e-9) {
        return const LinearSolution(LinearStatus.noSolution);
      }
    }
    if (pivotCols.length < n) {
      return const LinearSolution(LinearStatus.infiniteSolutions);
    }
    final x = List<double>.filled(n, 0);
    for (var i = 0; i < pivotCols.length; i++) {
      x[pivotCols[i]] = m[i][n];
    }
    return LinearSolution(LinearStatus.unique, x);
  }

  /// All roots of the polynomial with coefficients highest-degree first,
  /// e.g. `[1, 2, 5]` for x² + 2x + 5. Sorted by real, then imaginary part.
  static List<ComplexNumber> polynomialRoots(List<double> coeffs) {
    final c = _trimLeadingZeros(coeffs);
    if (c.length < 2) {
      throw ArgumentError('Polynomial must have degree at least 1');
    }
    final degree = c.length - 1;
    if (degree == 1) {
      return [ComplexNumber(-c[1] / c[0], 0)];
    }
    if (degree == 2) {
      return quadraticRoots(c[0], c[1], c[2]);
    }
    return _durandKerner(c);
  }

  /// Closed-form quadratic roots (real or complex conjugate pair).
  static List<ComplexNumber> quadraticRoots(double a, double b, double c) {
    if (a == 0) {
      throw ArgumentError('Quadratic coefficient a must be non-zero');
    }
    final disc = b * b - 4 * a * c;
    if (disc >= 0) {
      final s = math.sqrt(disc);
      final roots = [
        ComplexNumber((-b + s) / (2 * a), 0),
        ComplexNumber((-b - s) / (2 * a), 0),
      ]..sort((u, v) {
          final byRe = u.re.compareTo(v.re);
          return byRe != 0 ? byRe : u.im.compareTo(v.im);
        });
      return roots;
    }
    final s = math.sqrt(-disc);
    return [
      ComplexNumber(-b / (2 * a), -s / (2 * a)),
      ComplexNumber(-b / (2 * a), s / (2 * a)),
    ];
  }

  static List<double> _trimLeadingZeros(List<double> coeffs) {
    var start = 0;
    while (start < coeffs.length - 1 && coeffs[start] == 0) {
      start++;
    }
    return coeffs.sublist(start);
  }

  static ComplexNumber _polyEval(List<double> c, ComplexNumber z) {
    var result = ComplexNumber(c[0], 0);
    for (var i = 1; i < c.length; i++) {
      result = result * z + ComplexNumber(c[i], 0);
    }
    return result;
  }

  /// Durand–Kerner simultaneous root finding with Newton polish (§3.6).
  static List<ComplexNumber> _durandKerner(List<double> c) {
    final degree = c.length - 1;
    final lead = c[0];
    final monic = [for (final v in c) v / lead];
    // Cauchy bound for initial radius.
    var maxCoeff = 0.0;
    for (var i = 1; i < monic.length; i++) {
      maxCoeff = math.max(maxCoeff, monic[i].abs());
    }
    final radius = 1 + maxCoeff;
    final seed = ComplexNumber(0.4, 0.9);
    var roots = [
      for (var k = 0; k < degree; k++)
        ComplexNumber(radius, 0) * seed.pow(ComplexNumber(k.toDouble(), 0)),
    ];
    for (var iter = 0; iter < 500; iter++) {
      var maxDelta = 0.0;
      final next = <ComplexNumber>[];
      for (var k = 0; k < degree; k++) {
        var denom = ComplexNumber.one;
        for (var j = 0; j < degree; j++) {
          if (j == k) continue;
          final diff = roots[k] - roots[j];
          denom = denom * (diff.abs < 1e-18
              ? ComplexNumber(1e-18, 0)
              : diff);
        }
        final delta = _polyEval(monic, roots[k]) / denom;
        next.add(roots[k] - delta);
        maxDelta = math.max(maxDelta, delta.abs);
      }
      roots = next;
      if (maxDelta < 1e-13) break;
    }
    // Newton polish on the original (non-monic) polynomial, using the
    // analytic derivative (Horner on the derived coefficients).
    final derivCoeffs = [
      for (var i = 0; i < c.length - 1; i++) c[i] * (c.length - 1 - i),
    ];
    final polished = <ComplexNumber>[];
    for (final r in roots) {
      var z = r;
      for (var i = 0; i < 50; i++) {
        final fz = _polyEval(c, z);
        final deriv = _polyEval(derivCoeffs, z);
        if (deriv.abs < 1e-18) break;
        final step = fz / deriv;
        z = z - step;
        if (step.abs < 1e-14) break;
      }
      // Keep the polished value only when it actually improves |P(z)|.
      polished.add(
          _polyEval(c, z).abs <= _polyEval(c, r).abs ? z : r);
    }
    polished.sort((u, v) {
      final byRe = u.re.compareTo(v.re);
      return byRe != 0 ? byRe : u.im.compareTo(v.im);
    });
    return polished;
  }

  /// Residual verification: max |P(root)| over [roots] for the
  /// highest-first coefficient list [coeffs] (Rule of 9 §1.3).
  static double maxResidual(
      List<double> coeffs, List<ComplexNumber> roots) {
    var worst = 0.0;
    for (final r in roots) {
      worst = math.max(worst, _polyEval(coeffs, r).abs);
    }
    return worst;
  }
}

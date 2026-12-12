library;

import 'dart:math' as math;

/// Classic 5-key TVM solver (FIN_GLOBAL_SPEC.md §4.1).
/// Equation: `FV + PV·q + PMT·(1 + r·B)·((q − 1)/r) = 0` with
/// `q = (1 + r)^N`, BEGIN flag `B`, per-period rate `r` derived from
/// `I/Y` with `P/Y` payments/year and `C/Y` compounds/year.
/// Sign convention: inflows positive, outflows negative.

class TvmInput {
  const TvmInput({
    this.n,
    this.iy,
    this.pv,
    this.pmt,
    this.fv,
    this.paymentsPerYear = 12,
    this.compoundsPerYear = 12,
    this.begin = false,
  });

  /// Number of periods (may be fractional when solved).
  final double? n;

  /// Annual interest rate in percent (nominal, compounded C/Y).
  final double? iy;

  /// Present value (positive = received at t=0).
  final double? pv;

  /// Periodic payment (negative = paid out).
  final double? pmt;

  /// Future value (negative = paid out at t=N).
  final double? fv;

  final int paymentsPerYear;
  final int compoundsPerYear;
  final bool begin;
}

class TvmResult {
  const TvmResult({
    required this.n,
    required this.iy,
    required this.pv,
    required this.pmt,
    required this.fv,
    required this.solvedVariable,
  });

  final double n;
  final double iy;
  final double pv;
  final double pmt;
  final double fv;

  /// One of `N`, `I/Y`, `PV`, `PMT`, `FV`.
  final String solvedVariable;
}

class TvmEngine {
  TvmEngine._();

  static double _periodicRate(double iyPct, int py, int cy) {
    final nominal = iyPct / 100;
    if (cy == py) return nominal / py;
    return math.pow(1 + nominal / cy, cy / py).toDouble() - 1;
  }

  static double _iyFromPeriodicRate(double r, int py, int cy) {
    if (cy == py) return r * py * 100;
    final nominal = math.pow(1 + r, py / cy).toDouble() - 1;
    return nominal * cy * 100;
  }

  /// Residual of the TVM equation at per-period rate [r].
  static double _residual(
    double r,
    double n,
    double pv,
    double pmt,
    double fv,
    bool begin,
  ) {
    final b = begin ? 1.0 : 0.0;
    if (r.abs() < 1e-15) return fv + pv + pmt * n;
    final q = math.pow(1 + r, n).toDouble();
    return fv + pv * q + pmt * (1 + r * b) * ((q - 1) / r);
  }

  static TvmResult solve(TvmInput input) {
    final blanks = <String>[
      if (input.n == null) 'N',
      if (input.iy == null) 'I/Y',
      if (input.pv == null) 'PV',
      if (input.pmt == null) 'PMT',
      if (input.fv == null) 'FV',
    ];
    if (blanks.length != 1) {
      throw ArgumentError(
        'TVM needs exactly one blank variable (got ${blanks.length})',
      );
    }
    if (input.paymentsPerYear < 1 || input.compoundsPerYear < 1) {
      throw ArgumentError('P/Y and C/Y must be at least 1');
    }
    final target = blanks.single;
    final py = input.paymentsPerYear;
    final cy = input.compoundsPerYear;
    final begin = input.begin;
    final b = begin ? 1.0 : 0.0;

    var n = input.n;
    var iy = input.iy;
    var pv = input.pv;
    var pmt = input.pmt;
    var fv = input.fv;

    if (target == 'I/Y') {
      final solvedRate = _solveRate(n!, pv!, pmt!, fv!, begin, py, cy);
      iy = _iyFromPeriodicRate(solvedRate, py, cy);
    } else {
      final r = _periodicRate(iy!, py, cy);
      switch (target) {
        case 'FV':
          fv = r.abs() < 1e-15
              ? -pv! - pmt! * n!
              : -pv! * math.pow(1 + r, n!).toDouble() -
                    pmt! *
                        (1 + r * b) *
                        ((math.pow(1 + r, n).toDouble() - 1) / r);
        case 'PV':
          final q = math.pow(1 + r, n!).toDouble();
          pv = r.abs() < 1e-15
              ? -fv! - pmt! * n
              : -(fv! + pmt! * (1 + r * b) * ((q - 1) / r)) / q;
        case 'PMT':
          final q = math.pow(1 + r, n!).toDouble();
          pmt = r.abs() < 1e-15
              ? -(fv! + pv!) / n
              : -(fv! + pv! * q) * r / ((1 + r * b) * (q - 1));
        case 'N':
          n = _solveN(r, pv!, pmt!, fv!, b);
      }
    }

    return TvmResult(
      n: n!,
      iy: iy,
      pv: pv!,
      pmt: pmt!,
      fv: fv!,
      solvedVariable: target,
    );
  }

  static double _solveN(double r, double pv, double pmt, double fv, double b) {
    if (r.abs() < 1e-15) {
      if (pmt == 0) {
        throw ArgumentError('Cannot solve N with PMT = 0 at zero rate');
      }
      return -(fv + pv) / pmt;
    }
    final k = pmt * (1 + r * b) / r;
    final denom = pv + k;
    if (denom == 0) {
      throw ArgumentError('Cannot solve N: degenerate TVM inputs');
    }
    final q = (k - fv) / denom;
    if (q <= 0) {
      throw ArgumentError('Cannot solve N: no positive solution exists');
    }
    return math.log(q) / math.log(1 + r);
  }

  static double _solveRate(
    double n,
    double pv,
    double pmt,
    double fv,
    bool begin,
    int py,
    int cy,
  ) {
    double f(double r) => _residual(r, n, pv, pmt, fv, begin);
    // Bracket scan over per-period rates.
    const grid = [
      -0.99,
      -0.9,
      -0.75,
      -0.5,
      -0.3,
      -0.2,
      -0.1,
      -0.05,
      -0.02,
      -0.01,
      0.0,
      0.001,
      0.005,
      0.01,
      0.02,
      0.05,
      0.1,
      0.25,
      0.5,
      1.0,
      2.0,
      5.0,
    ];
    for (var i = 0; i + 1 < grid.length; i++) {
      final a = grid[i];
      final c = grid[i + 1];
      final fa = f(a);
      final fb = f(c);
      if (!fa.isFinite || !fb.isFinite) continue;
      if (fa == 0) return a;
      if (fa.sign * fb.sign > 0) continue;
      var lo = a;
      var hi = c;
      var flo = fa;
      for (var iter = 0; iter < 200; iter++) {
        final mid = (lo + hi) / 2;
        final fm = f(mid);
        if (fm == 0 || (hi - lo).abs() < 1e-14) return mid;
        if (flo.sign * fm.sign <= 0) {
          hi = mid;
        } else {
          lo = mid;
          flo = fm;
        }
      }
      return (lo + hi) / 2;
    }
    throw ArgumentError('Cannot solve I/Y: no sign-change bracket found');
  }
}

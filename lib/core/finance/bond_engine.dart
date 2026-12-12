library;

import 'dart:math' as math;

/// Bond pricing and yield (FIN_GLOBAL_SPEC.md §4.5).
/// Settlement is assumed on a coupon date, so accrued interest is 0
/// and clean price equals dirty price.

class BondResult {
  const BondResult({
    required this.cleanPrice,
    required this.dirtyPrice,
    required this.accruedInterest,
    required this.couponPerPeriod,
    required this.currentYieldPct,
  });

  final double cleanPrice;
  final double dirtyPrice;
  final double accruedInterest;
  final double couponPerPeriod;
  final double currentYieldPct;
}

class BondEngine {
  BondEngine._();

  static void _validate(
    double faceValue,
    double couponRatePct,
    double years,
    int perYear,
  ) {
    if (faceValue <= 0) throw ArgumentError('faceValue must be > 0');
    if (couponRatePct < 0) throw ArgumentError('couponRatePct must be >= 0');
    if (years <= 0) throw ArgumentError('yearsToMaturity must be > 0');
    if (perYear < 1) throw ArgumentError('couponFrequency must be >= 1');
  }

  /// Price at a given yield-to-maturity (percent).
  static double priceAtYield({
    required double faceValue,
    required double couponRatePct,
    required double yearsToMaturity,
    required double ytmPct,
    int couponsPerYear = 2,
  }) {
    _validate(faceValue, couponRatePct, yearsToMaturity, couponsPerYear);
    final m = couponsPerYear;
    final n = yearsToMaturity * m;
    final c = faceValue * couponRatePct / 100 / m;
    final y = ytmPct / 100 / m;
    if (y.abs() < 1e-15) return c * n + faceValue;
    final discount = math.pow(1 + y, -n).toDouble();
    return c * ((1 - discount) / y) + faceValue * discount;
  }

  /// Full pricing result at [ytmPct]: clean = dirty (accrued 0).
  static BondResult price({
    required double faceValue,
    required double couponRatePct,
    required double yearsToMaturity,
    required double ytmPct,
    int couponsPerYear = 2,
  }) {
    final p = priceAtYield(
      faceValue: faceValue,
      couponRatePct: couponRatePct,
      yearsToMaturity: yearsToMaturity,
      ytmPct: ytmPct,
      couponsPerYear: couponsPerYear,
    );
    final annualCoupon = faceValue * couponRatePct / 100;
    return BondResult(
      cleanPrice: p,
      dirtyPrice: p,
      accruedInterest: 0,
      couponPerPeriod: annualCoupon / couponsPerYear,
      currentYieldPct: p == 0 ? 0 : annualCoupon / p * 100,
    );
  }

  /// Solves yield-to-maturity (percent) from a market price by bisection
  /// on the decreasing price–yield curve.
  static double yieldFromPrice({
    required double price,
    required double faceValue,
    required double couponRatePct,
    required double yearsToMaturity,
    int couponsPerYear = 2,
  }) {
    _validate(faceValue, couponRatePct, yearsToMaturity, couponsPerYear);
    if (price <= 0) throw ArgumentError('price must be > 0');
    double f(double ytm) =>
        priceAtYield(
          faceValue: faceValue,
          couponRatePct: couponRatePct,
          yearsToMaturity: yearsToMaturity,
          ytmPct: ytm,
          couponsPerYear: couponsPerYear,
        ) -
        price;
    var lo = -99.0;
    var hi = 1000.0;
    // Expand the high bracket until the residual changes sign.
    var flo = f(lo);
    var fhi = f(hi);
    var guard = 0;
    while (flo.sign * fhi.sign > 0 && guard < 40) {
      hi *= 2;
      fhi = f(hi);
      guard++;
    }
    if (flo.sign * fhi.sign > 0) {
      throw ArgumentError('Cannot solve YTM for the given price');
    }
    for (var i = 0; i < 200; i++) {
      final mid = (lo + hi) / 2;
      final fm = f(mid);
      if (fm == 0 || (hi - lo).abs() < 1e-12) return mid;
      if (flo.sign * fm.sign <= 0) {
        hi = mid;
        fhi = fm;
      } else {
        lo = mid;
        flo = fm;
      }
    }
    return (lo + hi) / 2;
  }

  /// Current yield (percent) of a bond bought at [price].
  static double currentYield({
    required double price,
    required double faceValue,
    required double couponRatePct,
  }) {
    if (price <= 0) throw ArgumentError('price must be > 0');
    if (faceValue <= 0) throw ArgumentError('faceValue must be > 0');
    return faceValue * couponRatePct / 100 / price * 100;
  }
}

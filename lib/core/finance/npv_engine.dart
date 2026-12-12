library;

import 'dart:math' as math;

/// NPV and capital budgeting (FIN_GLOBAL_SPEC.md §4.3).

class NpvResult {
  const NpvResult({
    required this.npv,
    required this.profitabilityIndex,
    required this.paybackYears,
    required this.discountedPaybackYears,
    required this.presentValueOfInflows,
  });

  final double npv;
  final double profitabilityIndex;

  /// Years until cumulative (undiscounted) flows recover the outlay,
  /// linearly interpolated; null when never recovered.
  final double? paybackYears;

  /// Same rule on discounted flows; null when never recovered.
  final double? discountedPaybackYears;

  final double presentValueOfInflows;
}

class NpvEngine {
  NpvEngine._();

  static NpvResult analyze({
    required double initialOutlay,
    required List<double> annualCashFlows,
    required double discountRatePct,
  }) {
    if (initialOutlay <= 0) {
      throw ArgumentError('initialOutlay must be > 0');
    }
    if (annualCashFlows.isEmpty) {
      throw ArgumentError('annualCashFlows must not be empty');
    }
    final d = discountRatePct / 100;
    if (1 + d <= 0) {
      throw ArgumentError('discountRatePct must be > -100');
    }
    var pvInflows = 0.0;
    for (var t = 1; t <= annualCashFlows.length; t++) {
      pvInflows += annualCashFlows[t - 1] / math.pow(1 + d, t).toDouble();
    }
    return NpvResult(
      npv: pvInflows - initialOutlay,
      profitabilityIndex: pvInflows / initialOutlay,
      paybackYears: _payback(
        initialOutlay,
        annualCashFlows,
        discount: false,
        d: d,
      ),
      discountedPaybackYears: _payback(
        initialOutlay,
        annualCashFlows,
        discount: true,
        d: d,
      ),
      presentValueOfInflows: pvInflows,
    );
  }

  static double? _payback(
    double outlay,
    List<double> flows, {
    required bool discount,
    required double d,
  }) {
    var cumulative = -outlay;
    for (var t = 1; t <= flows.length; t++) {
      final cf = discount
          ? flows[t - 1] / math.pow(1 + d, t).toDouble()
          : flows[t - 1];
      if (cumulative + cf >= 0) {
        if (cf == 0) return t.toDouble();
        final fraction = -cumulative / cf;
        return (t - 1) + fraction;
      }
      cumulative += cf;
    }
    return null;
  }
}

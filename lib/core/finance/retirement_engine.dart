library;

import 'dart:math' as math;

/// Retirement / FIRE planner (FIN_GLOBAL_SPEC.md §4.4).

class RetirementInput {
  const RetirementInput({
    required this.desiredAnnualSpending,
    required this.yearsToRetirement,
    required this.currentSavings,
    required this.annualContribution,
    this.swrPct = 4,
    this.expectedReturnPct = 7,
    this.inflationPct = 0,
  });

  /// First-year spending in retirement (today's money).
  final double desiredAnnualSpending;
  final double swrPct;
  final double currentSavings;
  final double annualContribution; // end-of-year
  final double expectedReturnPct;
  final double inflationPct;
  final int yearsToRetirement;
}

class RetirementResult {
  const RetirementResult({
    required this.requiredNestEgg,
    required this.requiredToday,
    required this.projectedSavings,
    required this.gap,
  });

  /// Nest egg needed at retirement (nominal, inflation-adjusted spending).
  final double requiredNestEgg;

  /// Present-day equivalent of the required nest egg.
  final double requiredToday;

  /// Projected savings at retirement from current savings + contributions.
  final double projectedSavings;

  /// requiredNestEgg − projectedSavings (negative = surplus).
  final double gap;

  double get surplus => gap < 0 ? -gap : 0;
  bool get onTrack => gap <= 0;
}

class RetirementEngine {
  RetirementEngine._();

  static RetirementResult calculate(RetirementInput input) {
    if (input.desiredAnnualSpending <= 0) {
      throw ArgumentError('desiredAnnualSpending must be > 0');
    }
    if (input.swrPct <= 0 || input.swrPct >= 100) {
      throw ArgumentError('swrPct must be within (0, 100)');
    }
    if (input.currentSavings < 0 || input.annualContribution < 0) {
      throw ArgumentError('savings and contributions must be >= 0');
    }
    if (input.yearsToRetirement < 0) {
      throw ArgumentError('yearsToRetirement must be >= 0');
    }
    final swr = input.swrPct / 100;
    final y = input.yearsToRetirement;
    final inflatedSpending =
        input.desiredAnnualSpending *
        math.pow(1 + input.inflationPct / 100, y).toDouble();
    final required = inflatedSpending / swr;
    final growth = math.pow(1 + input.expectedReturnPct / 100, y).toDouble();
    final requiredToday = required / growth;
    final r = input.expectedReturnPct / 100;
    final annuityFactor = r == 0 ? y.toDouble() : (growth - 1) / r;
    final projected =
        input.currentSavings * growth +
        input.annualContribution * annuityFactor;
    return RetirementResult(
      requiredNestEgg: required,
      requiredToday: requiredToday,
      projectedSavings: projected,
      gap: required - projected,
    );
  }
}

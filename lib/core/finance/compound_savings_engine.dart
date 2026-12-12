library;

import 'dart:math' as math;

/// Compound interest and recurring deposit (FIN_GLOBAL_SPEC.md §4.2).

enum CompoundingFrequency {
  daily(365, 'Daily'),
  monthly(12, 'Monthly'),
  quarterly(4, 'Quarterly'),
  semiAnnual(2, 'Semi-Annual'),
  annual(1, 'Annual'),
  continuous(0, 'Continuous');

  const CompoundingFrequency(this.perYear, this.label);

  /// Compounding periods per year; 0 marks continuous compounding.
  final int perYear;
  final String label;
}

enum SavingsTiming { beginningOfMonth, endOfMonth }

class CompoundSavingsInput {
  const CompoundSavingsInput({
    required this.lumpSum,
    required this.monthlyDeposit,
    required this.annualRatePct,
    required this.years,
    this.frequency = CompoundingFrequency.monthly,
    this.timing = SavingsTiming.endOfMonth,
  });

  final double lumpSum;
  final double monthlyDeposit;
  final double annualRatePct; // nominal % p.a.
  final int years; // 1..100
  final CompoundingFrequency frequency;
  final SavingsTiming timing;
}

class CompoundSavingsResult {
  const CompoundSavingsResult({
    required this.futureValue,
    required this.totalContributed,
    required this.interestEarned,
    required this.apyPct,
    required this.monthlyRatePct,
  });

  final double futureValue;
  final double totalContributed;
  final double interestEarned;

  /// Effective annual yield (APY/EAR) in percent.
  final double apyPct;

  /// Equivalent monthly rate in percent.
  final double monthlyRatePct;
}

class CompoundSavingsEngine {
  CompoundSavingsEngine._();

  /// Equivalent monthly rate (fraction) for nominal annual rate [pct]
  /// compounded per [frequency].
  static double monthlyRate(double pct, CompoundingFrequency frequency) {
    final nominal = pct / 100;
    if (frequency == CompoundingFrequency.continuous) {
      return math.exp(nominal / 12) - 1;
    }
    final m = frequency.perYear;
    return math.pow(1 + nominal / m, m / 12).toDouble() - 1;
  }

  /// Effective annual yield (fraction) for nominal annual rate [pct].
  static double apy(double pct, CompoundingFrequency frequency) {
    final nominal = pct / 100;
    if (frequency == CompoundingFrequency.continuous) {
      return math.exp(nominal) - 1;
    }
    final m = frequency.perYear;
    return math.pow(1 + nominal / m, m).toDouble() - 1;
  }

  static CompoundSavingsResult calculate(CompoundSavingsInput input) {
    if (input.lumpSum < 0 || input.monthlyDeposit < 0) {
      throw ArgumentError('lumpSum and monthlyDeposit must be >= 0');
    }
    if (input.lumpSum == 0 && input.monthlyDeposit == 0) {
      throw ArgumentError('lumpSum and monthlyDeposit cannot both be 0');
    }
    if (input.years < 1 || input.years > 100) {
      throw ArgumentError('years must be within [1, 100]');
    }
    if (input.annualRatePct < 0) {
      throw ArgumentError('annualRatePct must be >= 0');
    }
    final rm = monthlyRate(input.annualRatePct, input.frequency);
    var balance = input.lumpSum;
    final months = input.years * 12;
    for (var i = 0; i < months; i++) {
      balance = switch (input.timing) {
        SavingsTiming.beginningOfMonth =>
          (balance + input.monthlyDeposit) * (1 + rm),
        SavingsTiming.endOfMonth =>
          balance * (1 + rm) + input.monthlyDeposit,
      };
    }
    final contributed = input.lumpSum + input.monthlyDeposit * months;
    return CompoundSavingsResult(
      futureValue: balance,
      totalContributed: contributed,
      interestEarned: balance - contributed,
      apyPct: apy(input.annualRatePct, input.frequency) * 100,
      monthlyRatePct: rm * 100,
    );
  }
}

/// DCA / SIP recurring-investment engine (FIN_GLOBAL_SPEC.md §3.1).
library;

import 'dart:math' as math;

enum DcaTiming { beginningOfPeriod, endOfPeriod }

enum DcaStepUpMode { none, percentage, fixedAmount }

class DcaSipInput {
  const DcaSipInput({
    required this.periodicInvestment,
    required this.tenureYears,
    this.annualReturnRate = 12,
    this.extraMonths = 0,
    this.stepUpMode = DcaStepUpMode.none,
    this.stepUpValue = 0,
    this.timing = DcaTiming.beginningOfPeriod,
    this.adjustForInflation = false,
    this.inflationRate = 6.0,
  });

  final double periodicInvestment;
  final double annualReturnRate; // % p.a.
  final int tenureYears; // 1..50
  final int extraMonths; // 0..11
  final DcaStepUpMode stepUpMode;
  final double stepUpValue; // % p.a. or ₹ p.a. depending on mode
  final DcaTiming timing;
  final bool adjustForInflation;
  final double inflationRate; // % p.a.
}

class DcaYearRow {
  const DcaYearRow({
    required this.year,
    required this.monthlySip,
    required this.annualInvested,
    required this.interestEarned,
    required this.closingBalance,
  });

  final int year;
  final double monthlySip;
  final double annualInvested;
  final double interestEarned;
  final double closingBalance;
}

class DcaSipResult {
  const DcaSipResult({
    required this.totalInvested,
    required this.wealthGain,
    required this.maturityValue,
    required this.realValue,
    required this.schedule,
  });

  final double totalInvested;
  final double wealthGain;
  final double maturityValue;

  /// Inflation-adjusted purchasing power at the given inflation rate.
  final double realValue;
  final List<DcaYearRow> schedule;
}

/// Monthly iteration exactly as specified in §2.1:
/// beginning: B_m = (B_{m-1} + P_m)(1 + r_m);
/// end:       B_m = B_{m-1}(1 + r_m) + P_m.
class DcaSipEngine {
  DcaSipEngine._();

  static DcaSipResult calculate(DcaSipInput input) {
    if (input.periodicInvestment <= 0) {
      throw ArgumentError('periodicInvestment must be > 0');
    }
    if (input.tenureYears < 1 || input.tenureYears > 50) {
      throw ArgumentError('tenureYears must be within [1, 50]');
    }
    if (input.extraMonths < 0 || input.extraMonths > 11) {
      throw ArgumentError('extraMonths must be within [0, 11]');
    }
    final rm = input.annualReturnRate / 1200;
    final totalMonths = input.tenureYears * 12 + input.extraMonths;

    double monthlyForMonth(int m) {
      final y = (m - 1) ~/ 12;
      return switch (input.stepUpMode) {
        DcaStepUpMode.none => input.periodicInvestment,
        DcaStepUpMode.percentage =>
          input.periodicInvestment * _pow(1 + input.stepUpValue / 100, y),
        DcaStepUpMode.fixedAmount =>
          input.periodicInvestment + y * input.stepUpValue,
      };
    }

    var balance = 0.0;
    var invested = 0.0;
    final schedule = <DcaYearRow>[];
    var yearOpening = 0.0;
    var yearInvested = 0.0;
    var monthsInYear = 0;
    var currentMonthly = monthlyForMonth(1);

    for (var m = 1; m <= totalMonths; m++) {
      final pm = monthlyForMonth(m);
      if (monthsInYear == 0) {
        yearOpening = balance;
        currentMonthly = pm;
      }
      invested += pm;
      yearInvested += pm;
      monthsInYear++;
      balance = switch (input.timing) {
        DcaTiming.beginningOfPeriod => (balance + pm) * (1 + rm),
        DcaTiming.endOfPeriod => balance * (1 + rm) + pm,
      };
      final isYearEnd = m % 12 == 0 || m == totalMonths;
      if (isYearEnd) {
        schedule.add(
          DcaYearRow(
            year: schedule.length + 1,
            monthlySip: currentMonthly,
            annualInvested: yearInvested,
            interestEarned: balance - yearOpening - yearInvested,
            closingBalance: balance,
          ),
        );
        yearInvested = 0;
        monthsInYear = 0;
      }
    }

    final realValue =
        balance / _pow(1 + input.inflationRate / 100, totalMonths / 12);
    return DcaSipResult(
      totalInvested: invested,
      wealthGain: balance - invested,
      maturityValue: balance,
      realValue: realValue,
      schedule: schedule,
    );
  }

  static double _pow(double base, num exponent) =>
      math.pow(base, exponent).toDouble();
}

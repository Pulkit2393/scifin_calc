library;

import 'dart:math' as math;

/// Retirement drawdown engine (FIN_GLOBAL_SPEC.md §3.2).

enum DrawdownTiming { endOfPeriod, beginningOfPeriod }

class DrawdownInput {
  const DrawdownInput({
    required this.initialCorpus,
    required this.monthlyWithdrawal,
    required this.tenureYears,
    this.annualReturnRate = 8,
    this.annualHikePct = 0,
    this.timing = DrawdownTiming.endOfPeriod,
  });

  final double initialCorpus;
  final double monthlyWithdrawal;
  final double annualReturnRate; // % p.a.
  final int tenureYears;
  final double annualHikePct; // % p.a.
  final DrawdownTiming timing;
}

class DrawdownMonthRow {
  const DrawdownMonthRow({
    required this.month,
    required this.year,
    required this.opening,
    required this.withdrawal,
    required this.interestEarned,
    required this.closing,
  });

  final int month;
  final int year;
  final double opening;
  final double withdrawal;
  final double interestEarned;
  final double closing;
}

class DrawdownYearRow {
  const DrawdownYearRow({
    required this.year,
    required this.opening,
    required this.withdrawn,
    required this.interestEarned,
    required this.closing,
  });

  final int year;
  final double opening;
  final double withdrawn;
  final double interestEarned;
  final double closing;
}

class DrawdownResult {
  const DrawdownResult({
    required this.totalWithdrawn,
    required this.finalCorpus,
    required this.totalReturnEarned,
    required this.depletedAtMonth,
    required this.monthlySchedule,
    required this.yearlySchedule,
  });

  final double totalWithdrawn;
  final double finalCorpus;
  final double totalReturnEarned;

  /// First month that could not be paid in full, or null when sustained.
  final int? depletedAtMonth;

  bool get isDepleted => depletedAtMonth != null;

  String get depletionStatus {
    final m = depletedAtMonth;
    if (m == null) return 'Sustained';
    final year = (m - 1) ~/ 12 + 1;
    final month = (m - 1) % 12 + 1;
    return 'Depleted in Year $year, Month $month';
  }

  final List<DrawdownMonthRow> monthlySchedule;
  final List<DrawdownYearRow> yearlySchedule;
}

/// Monthly iteration exactly as specified in §2.2, with depletion
/// recorded at the first month whose scheduled withdrawal is capped.
class DrawdownEngine {
  DrawdownEngine._();

  static DrawdownResult calculate(DrawdownInput input) {
    if (input.initialCorpus <= 0) {
      throw ArgumentError('initialCorpus must be > 0');
    }
    if (input.monthlyWithdrawal <= 0) {
      throw ArgumentError('monthlyWithdrawal must be > 0');
    }
    if (input.tenureYears < 1) {
      throw ArgumentError('tenureYears must be at least 1');
    }
    final rm = input.annualReturnRate / 1200;
    final totalMonths = input.tenureYears * 12;
    var balance = input.initialCorpus;
    var totalWithdrawn = 0.0;
    int? depletedAtMonth;
    final monthly = <DrawdownMonthRow>[];
    final yearly = <DrawdownYearRow>[];

    var yearOpening = balance;
    var yearWithdrawn = 0.0;
    var yearInterest = 0.0;

    for (var m = 1; m <= totalMonths; m++) {
      final y = (m - 1) ~/ 12;
      final scheduled =
          input.monthlyWithdrawal *
          math.pow(1 + input.annualHikePct / 100, y).toDouble();
      final opening = balance;
      double actual;
      double interest;
      if (input.timing == DrawdownTiming.endOfPeriod) {
        final pre = balance * (1 + rm);
        actual = math.min(pre, scheduled);
        interest = pre - balance;
        balance = pre - actual;
      } else {
        actual = math.min(balance, scheduled);
        final afterWithdrawal = balance - actual;
        balance = afterWithdrawal * (1 + rm);
        interest = balance - afterWithdrawal;
      }
      if (actual < scheduled - 1e-9 && depletedAtMonth == null) {
        depletedAtMonth = m;
      }
      if (balance.abs() < 1e-9) balance = 0;
      totalWithdrawn += actual;
      yearWithdrawn += actual;
      yearInterest += interest;
      monthly.add(
        DrawdownMonthRow(
          month: m,
          year: y + 1,
          opening: opening,
          withdrawal: actual,
          interestEarned: interest,
          closing: balance,
        ),
      );
      if (m % 12 == 0 || m == totalMonths) {
        yearly.add(
          DrawdownYearRow(
            year: y + 1,
            opening: yearOpening,
            withdrawn: yearWithdrawn,
            interestEarned: yearInterest,
            closing: balance,
          ),
        );
        yearOpening = balance;
        yearWithdrawn = 0;
        yearInterest = 0;
      }
    }

    return DrawdownResult(
      totalWithdrawn: totalWithdrawn,
      finalCorpus: balance,
      totalReturnEarned: totalWithdrawn + balance - input.initialCorpus,
      depletedAtMonth: depletedAtMonth,
      monthlySchedule: monthly,
      yearlySchedule: yearly,
    );
  }
}

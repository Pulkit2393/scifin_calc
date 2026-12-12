library;

import 'dart:math' as math;

/// Fixed-rate loan / mortgage amortization engine (FIN_GLOBAL_SPEC.md §3.4).

enum LoanPrepaymentMode {
  /// Keep payment constant; loan ends early.
  reduceTenure,

  /// Recompute a lower payment over the remaining original tenure.
  reduceEmi,
}

class LoanInput {
  const LoanInput({
    required this.principal,
    required this.annualRatePct,
    required this.paymentsCount,
    this.extraPerPeriod = 0,
    this.annualExtraPayment = 0,
    this.oneTimeExtra = 0,
    this.oneTimePeriod = 0,
    this.prepaymentMode = LoanPrepaymentMode.reduceTenure,
  });

  final double principal;
  final double annualRatePct;
  final int paymentsCount;
  final double extraPerPeriod;
  final double annualExtraPayment;
  final double oneTimeExtra;
  final int oneTimePeriod;
  final LoanPrepaymentMode prepaymentMode;

  bool get hasExtraPayment =>
      extraPerPeriod > 0 || annualExtraPayment > 0 || oneTimeExtra > 0;
}

class LoanPeriodRow {
  const LoanPeriodRow({
    required this.period,
    required this.opening,
    required this.payment,
    required this.extraPayment,
    required this.principal,
    required this.interest,
    required this.closing,
  });

  final int period;
  final double opening;
  final double payment;
  final double extraPayment;
  final double principal;
  final double interest;
  final double closing;
}

class LoanResult {
  const LoanResult({
    required this.basePayment,
    required this.revisedPayment,
    required this.totalInterest,
    required this.interestSaved,
    required this.tenureReducedPeriods,
    required this.actualPayments,
    required this.schedule,
  });

  final double basePayment;

  /// Final payment after reduceEmi recomputations (equals [basePayment] in
  /// reduceTenure mode).
  final double revisedPayment;
  final double totalInterest;
  final double interestSaved;
  final int tenureReducedPeriods;
  final int actualPayments;
  final List<LoanPeriodRow> schedule;
}

class LoanEngine {
  LoanEngine._();

  /// Standard reducing-balance payment (§3.1).
  static double computePayment(
    double principal,
    double annualRatePct,
    int periods,
  ) {
    if (principal <= 0) throw ArgumentError('principal must be > 0');
    if (periods < 1) throw ArgumentError('paymentsCount must be at least 1');
    final rm = annualRatePct / 1200;
    if (rm == 0) return principal / periods;
    final factor = math.pow(1 + rm, periods).toDouble();
    return principal * rm * factor / (factor - 1);
  }

  static LoanResult calculate(LoanInput input) {
    if (input.annualRatePct < 0) {
      throw ArgumentError('annualRatePct must be >= 0');
    }
    final rm = input.annualRatePct / 1200;
    final basePayment = computePayment(
      input.principal,
      input.annualRatePct,
      input.paymentsCount,
    );

    double scheduledExtra(int period) {
      var prepay = input.extraPerPeriod;
      if (period % 12 == 0) prepay += input.annualExtraPayment;
      if (input.oneTimeExtra > 0 && period == input.oneTimePeriod) {
        prepay += input.oneTimeExtra;
      }
      return prepay;
    }

    var balance = input.principal;
    var payment = basePayment;
    var totalInterest = 0.0;
    final schedule = <LoanPeriodRow>[];
    var period = 0;
    // Safety bound: with prepayments the loan still amortizes because the
    // base payment always exceeds the first period's interest for valid loans.
    final maxPeriods = input.paymentsCount * 3 + 1200;

    while (balance > 1e-9 && period < maxPeriods) {
      period++;
      final opening = balance;
      final interest = balance * rm;
      final due = balance + interest;
      final scheduledPayment = payment;
      var paidPayment = math.min(scheduledPayment, due);
      // Final-period snap: avoid a residue extra period.
      if (due <= scheduledPayment * (1 + 1e-9)) paidPayment = due;
      var prepay = scheduledExtra(period);
      final remainingAfterEmi = due - paidPayment;
      if (prepay > remainingAfterEmi) prepay = remainingAfterEmi;
      if (prepay < 0) prepay = 0;
      final principalPaid = paidPayment - interest + prepay;
      if (principalPaid <= 0 && balance > 0) {
        throw StateError(
          'Payment does not cover interest; loan never amortizes',
        );
      }
      balance = due - paidPayment - prepay;
      if (balance.abs() < 1e-7) balance = 0;
      totalInterest += interest;
      schedule.add(
        LoanPeriodRow(
          period: period,
          opening: opening,
          payment: paidPayment,
          extraPayment: prepay,
          principal: principalPaid,
          interest: interest,
          closing: balance,
        ),
      );
      if (input.prepaymentMode == LoanPrepaymentMode.reduceEmi &&
          prepay > 0 &&
          balance > 0 &&
          period < input.paymentsCount) {
        final remaining = input.paymentsCount - period;
        payment = computePayment(balance, input.annualRatePct, remaining);
      }
    }

    // Baseline (no extraPayment) interest for the savings comparison.
    final baseline = _baselineInterest(
      input.principal,
      input.annualRatePct,
      input.paymentsCount,
      basePayment,
    );
    return LoanResult(
      basePayment: basePayment,
      revisedPayment: payment,
      totalInterest: totalInterest,
      interestSaved: baseline - totalInterest,
      tenureReducedPeriods: input.paymentsCount - schedule.length,
      actualPayments: schedule.length,
      schedule: schedule,
    );
  }

  static double _baselineInterest(
    double principal,
    double annualRatePct,
    int periods,
    double payment,
  ) {
    final rm = annualRatePct / 1200;
    var balance = principal;
    var total = 0.0;
    for (var m = 0; m < periods && balance > 1e-9; m++) {
      final interest = balance * rm;
      total += interest;
      final due = balance + interest;
      final paid = due <= payment * (1 + 1e-9) ? due : payment;
      balance = due - paid;
      if (balance.abs() < 1e-7) balance = 0;
    }
    return total;
  }
}

library;

import 'dart:math' as math;

/// Universal marginal-bracket and capital-gains tax
/// (FIN_GLOBAL_SPEC.md §4.6). All brackets/rates are user inputs;
/// no jurisdiction law is hardcoded.

/// One marginal bracket: income up to [upTo] is taxed at [ratePct]%
/// on the slice inside this bracket. The last bracket uses
/// `double.infinity` as [upTo].
class MarginalBracket {
  const MarginalBracket(this.upTo, this.ratePct);
  final double upTo;
  final double ratePct;
}

class MarginalTaxResult {
  const MarginalTaxResult({
    required this.baseTax,
    required this.marginalRatePct,
    required this.effectiveRatePct,
    required this.breakdown,
  });

  final double baseTax;
  final double marginalRatePct;
  final double effectiveRatePct;

  /// Per-bracket lines: (bracket upper limit, rate %, amount in bracket,
  /// tax from bracket).
  final List<({double upTo, double ratePct, double amount, double tax})>
  breakdown;
}

class CapitalGainsResult {
  const CapitalGainsResult({
    required this.gain,
    required this.kind,
    required this.taxableGain,
    required this.tax,
  });

  final double gain;

  /// `short-term` or `long-term`.
  final String kind;
  final double taxableGain;
  final double tax;
}

class GlobalTaxEngine {
  GlobalTaxEngine._();

  static void _validateBrackets(List<MarginalBracket> brackets) {
    if (brackets.isEmpty) {
      throw ArgumentError('At least one tax bracket is required');
    }
    var prev = 0.0;
    for (final b in brackets) {
      if (b.upTo <= prev) {
        throw ArgumentError('Bracket limits must strictly ascend');
      }
      if (b.ratePct < 0 || b.ratePct > 100) {
        throw ArgumentError('Bracket rates must be within [0, 100]');
      }
      prev = b.upTo;
    }
    if (brackets.last.upTo != double.infinity) {
      throw ArgumentError(
        'Last bracket must extend to infinity (double.infinity)',
      );
    }
  }

  /// Progressive marginal tax on [taxableIncome] under [brackets].
  static MarginalTaxResult marginalIncomeTax({
    required double taxableIncome,
    required List<MarginalBracket> brackets,
  }) {
    _validateBrackets(brackets);
    if (taxableIncome < 0) {
      throw ArgumentError('taxableIncome must be >= 0');
    }
    var tax = 0.0;
    var lower = 0.0;
    var marginal = 0.0;
    final breakdown =
        <({double upTo, double ratePct, double amount, double tax})>[];
    for (final b in brackets) {
      if (taxableIncome <= lower) break;
      final amount = math.min(taxableIncome, b.upTo) - lower;
      if (amount > 0) {
        final t = amount * b.ratePct / 100;
        tax += t;
        marginal = b.ratePct;
        breakdown.add((
          upTo: b.upTo,
          ratePct: b.ratePct,
          amount: amount,
          tax: t,
        ));
      }
      lower = b.upTo;
    }
    return MarginalTaxResult(
      baseTax: tax,
      marginalRatePct: marginal,
      effectiveRatePct: taxableIncome == 0 ? 0 : tax / taxableIncome * 100,
      breakdown: breakdown,
    );
  }

  /// Flat-rate capital-gains estimate with a short/long threshold.
  static CapitalGainsResult capitalGains({
    required double saleValue,
    required double cost,
    required double holdingYears,
    required double shortTermRatePct,
    required double longTermRatePct,
    double shortTermThresholdYears = 1,
    double longTermExemption = 0,
  }) {
    if (holdingYears < 0) {
      throw ArgumentError('holdingYears must be >= 0');
    }
    final gain = saleValue - cost;
    if (holdingYears <= shortTermThresholdYears) {
      final taxable = math.max(0.0, gain);
      return CapitalGainsResult(
        gain: gain,
        kind: 'short-term',
        taxableGain: taxable,
        tax: taxable * shortTermRatePct / 100,
      );
    }
    final taxable = math.max(0.0, gain - longTermExemption);
    return CapitalGainsResult(
      gain: gain,
      kind: 'long-term',
      taxableGain: taxable,
      tax: taxable * longTermRatePct / 100,
    );
  }
}

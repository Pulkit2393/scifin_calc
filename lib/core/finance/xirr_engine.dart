library;

import 'dart:math' as math;

/// XIRR (Actual/365) and periodic IRR engines (FIN_GLOBAL_SPEC.md §3.3).
/// Damped Newton–Raphson with bracketed bisection fallback;
/// matches Excel `XIRR(values, dates)` / `IRR(values)`.

class CashFlow {
  const CashFlow(this.date, this.amount);
  final DateTime date;
  final double amount;
  @override
  String toString() => '${_fmtDate(date)}: $amount';
}

String _fmtDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

class XirrEngine {
  XirrEngine._();

  /// Years from [d0] to [d] on the Actual/365 convention.
  static double _yearFraction(DateTime d, DateTime d0) =>
      _dateOnly(d).difference(_dateOnly(d0)).inDays / 365.0;

  /// Net present value of [flows] at annual rate [rate], discounted
  /// from the earliest cash-flow date.
  static double xnpv(double rate, List<CashFlow> flows) {
    if (rate <= -1) return double.nan;
    final sorted = [...flows]..sort((a, b) => a.date.compareTo(b.date));
    final d0 = sorted.first.date;
    var sum = 0.0;
    for (final f in sorted) {
      final t = _yearFraction(f.date, d0);
      sum += f.amount / math.pow(1 + rate, t).toDouble();
    }
    return sum;
  }

  static double _xnpvDerivative(
    double rate,
    List<CashFlow> sorted,
    DateTime d0,
  ) {
    var sum = 0.0;
    for (final f in sorted) {
      final t = _yearFraction(f.date, d0);
      if (t == 0) continue;
      sum += -t * f.amount / math.pow(1 + rate, t + 1).toDouble();
    }
    return sum;
  }

  static void _validate(List<CashFlow> flows) {
    if (flows.length < 2) {
      throw ArgumentError('XIRR requires at least 2 cash flows');
    }
    final hasNegative = flows.any((f) => f.amount < 0);
    final hasPositive = flows.any((f) => f.amount > 0);
    if (!hasNegative || !hasPositive) {
      throw ArgumentError(
        'XIRR requires at least one negative and one positive cash flow',
      );
    }
    var minDate = flows.first.date;
    var maxDate = flows.first.date;
    for (final f in flows) {
      if (f.date.isBefore(minDate)) minDate = f.date;
      if (f.date.isAfter(maxDate)) maxDate = f.date;
    }
    if (!_dateOnly(maxDate).isAfter(_dateOnly(minDate))) {
      throw ArgumentError('XIRR requires max(date) > min(date)');
    }
  }

  /// Solves XIRR (returned as a fraction, e.g. 0.1248 for 12.48%).
  ///
  /// Primary solver: damped Newton–Raphson from the spec guess ladder.
  /// Fallback: sign-change scan over [−0.9999, 100] + bisection.
  static double xirr(List<CashFlow> flows) {
    _validate(flows);
    final sorted = [...flows]..sort((a, b) => a.date.compareTo(b.date));
    final d0 = sorted.first.date;
    final totalAbs = sorted.fold<double>(0, (s, f) => s + f.amount.abs());

    for (final guess in const [0.10, -0.5, 0.0, 0.05, 0.25, 0.5, 1.0]) {
      final solved = _newton(sorted, d0, guess, totalAbs);
      if (solved != null) return solved;
    }

    // Bisection fallback over a logarithmic bracket scan.
    const grid = [
      -0.9999,
      -0.99,
      -0.9,
      -0.75,
      -0.5,
      -0.25,
      -0.1,
      0.0,
      0.01,
      0.02,
      0.05,
      0.1,
      0.2,
      0.35,
      0.5,
      0.75,
      1.0,
      1.5,
      2.0,
      3.0,
      5.0,
      8.0,
      12.0,
      20.0,
      35.0,
      55.0,
      80.0,
      100.0,
    ];
    double f(double r) => xnpv(r, sorted);
    for (var i = 0; i + 1 < grid.length; i++) {
      final a = grid[i];
      final b = grid[i + 1];
      final fa = f(a);
      final fb = f(b);
      if (!fa.isFinite || !fb.isFinite) continue;
      if (fa == 0) return a;
      if (fa.sign * fb.sign > 0) continue;
      var lo = a;
      var hi = b;
      var flo = fa;
      for (var iter = 0; iter < 200; iter++) {
        final mid = (lo + hi) / 2;
        final fm = f(mid);
        if (fm == 0 || (hi - lo).abs() < 1e-12) return mid;
        if (flo.sign * fm.sign <= 0) {
          hi = mid;
        } else {
          lo = mid;
          flo = fm;
        }
      }
      return (lo + hi) / 2;
    }
    throw StateError('XIRR could not converge: no sign-change bracket found');
  }

  static double? _newton(
    List<CashFlow> sorted,
    DateTime d0,
    double start,
    double totalAbs,
  ) {
    var r = start;
    for (var iter = 0; iter < 100; iter++) {
      final fr = xnpv(r, sorted);
      if (!fr.isFinite) return null;
      if (fr.abs() < 1e-9 * math.max(1.0, totalAbs)) return r;
      final dfr = _xnpvDerivative(r, sorted, d0);
      if (!dfr.isFinite || dfr == 0) return null;
      var step = fr / dfr;
      // Damping: clamp the step so iterates stay in a sane region.
      if (step.abs() > 0.5) step = step.sign * 0.5;
      var next = r - step;
      if (1 + next <= 1e-8) next = -1 + 1e-8;
      if ((next - r).abs() < 1e-12) {
        // Confirm: only accept when NPV is effectively zero.
        final fn = xnpv(next, sorted);
        return fn.isFinite && fn.abs() <= 1e-6 * math.max(1.0, totalAbs)
            ? next
            : null;
      }
      r = next;
    }
    final fr = xnpv(r, sorted);
    return fr.isFinite && fr.abs() <= 1e-6 * math.max(1.0, totalAbs) ? r : null;
  }

  // -------------------------------------------------------------------------
  // Input ergonomics (spec §2.3): clipboard parser + SIP generator.
  // -------------------------------------------------------------------------

  static const Map<String, int> _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Parses one date token in YYYY-MM-DD, DD/MM/YYYY, DD-MM-YYYY or
  /// DD-MMM-YYYY form. Returns null when the token is not a date.
  static DateTime? tryParseDate(String token) {
    final t = token.trim();
    // YYYY-MM-DD
    var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(t);
    if (m != null) {
      return DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    // DD/MM/YYYY
    m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(t);
    if (m != null) {
      return DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }
    // DD-MM-YYYY
    m = RegExp(r'^(\d{1,2})-(\d{1,2})-(\d{4})$').firstMatch(t);
    if (m != null) {
      return DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }
    // DD-MMM-YYYY (also DD MMM YYYY after whitespace tokenisation joins)
    m = RegExp(r'^(\d{1,2})[- ]([A-Za-z]{3,9})[- ](\d{4})$').firstMatch(t);
    if (m != null) {
      final month = _months[m.group(2)!.toLowerCase().substring(0, 3)];
      if (month != null) {
        return DateTime(int.parse(m.group(3)!), month, int.parse(m.group(1)!));
      }
    }
    return null;
  }

  static double? _tryParseAmount(String token) {
    var t = token.replaceAll('₹', '').replaceAll(',', '').trim();
    var negative = false;
    if (t.startsWith('(') && t.endsWith(')')) {
      negative = true;
      t = t.substring(1, t.length - 1);
    }
    final value = double.tryParse(t);
    if (value == null) return null;
    return negative ? -value : value;
  }

  /// Two-column clipboard parser (spec §2.3): tab-, comma-, semicolon- or
  /// space-separated (Date, Amount) lines. Header/unparseable lines are
  /// skipped; ₹ and commas are stripped automatically.
  static List<CashFlow> parseClipboard(String text) {
    final flows = <CashFlow>[];
    final datePattern = RegExp(
      r'(\d{4}-\d{1,2}-\d{1,2}|\d{1,2}/\d{1,2}/\d{4}|\d{1,2}-\d{1,2}-\d{4}|\d{1,2}[- ]\d{1,2}[- ]\d{4}|\d{1,2}[- ][A-Za-z]{3,9}[- ]\d{4})',
    );
    final amountPattern = RegExp(r'[+\-−]?\s*₹?\s*\(?[\d][\d,]*(?:\.\d+)?\)?');
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final dateMatch = datePattern.firstMatch(line);
      if (dateMatch == null) continue;
      final date = tryParseDate(dateMatch.group(0)!);
      if (date == null) continue;
      // Amount: first numeric token outside the date span (commas in
      // thousands separators are preserved, then stripped).
      final rest =
          line.substring(0, dateMatch.start) +
          ' ' +
          line.substring(dateMatch.end);
      double? amount;
      for (final m in amountPattern.allMatches(rest)) {
        final token = m.group(0)!;
        if (!token.contains(RegExp(r'\d'))) continue;
        amount = _tryParseAmount(token.replaceAll('−', '-'));
        if (amount != null) break;
      }
      if (amount != null) flows.add(CashFlow(date, amount));
    }
    return flows;
  }

  static CashFlow? tryParseClipboardLine(String line) {
    // Handles "05 Jan 2025    -10,000" style lines.
    final m = RegExp(
      r'^(\d{1,2})[\s\-]([A-Za-z]{3,9})[\s\-](\d{4})\s*[\t, ]\s*([+\-]?\s*[₹]?[\d,]+(?:\.\d+)?)\)?$',
    ).firstMatch(line.trim());
    if (m == null) return null;
    final token = '${m.group(1)}-${m.group(2)}-${m.group(3)}';
    final date = tryParseDate(token);
    final amount = _tryParseAmount(m.group(4)!.replaceAll('₹', ''));
    if (date == null || amount == null) return null;
    return CashFlow(date, amount);
  }

  /// Recurring SIP generator (spec §2.3): monthly outflows on
  /// [dayOfMonth] from [startDate] through [endDate], plus the current
  /// value as a positive flow on [redemptionDate].
  static List<CashFlow> generateSipFlows({
    required DateTime startDate,
    required DateTime endDate,
    required int dayOfMonth,
    required double monthlyAmount,
    required DateTime redemptionDate,
    required double currentValue,
  }) {
    final flows = <CashFlow>[];
    var year = startDate.year;
    var month = startDate.month;
    while (year < endDate.year ||
        (year == endDate.year && month <= endDate.month)) {
      final daysInMonth = DateTime(year, month + 1, 0).day;
      final day = math.min(dayOfMonth, daysInMonth);
      final date = DateTime(year, month, day);
      if (!date.isBefore(_dateOnly(startDate)) &&
          !date.isAfter(_dateOnly(endDate))) {
        flows.add(CashFlow(date, -monthlyAmount));
      }
      month++;
      if (month > 12) {
        month = 1;
        year++;
      }
    }
    flows.add(CashFlow(_dateOnly(redemptionDate), currentValue));
    return flows;
  }

  /// Alias of [generateSipFlows] under global DCA naming.
  static List<CashFlow> generateDcaFlows({
    required DateTime startDate,
    required DateTime endDate,
    required int dayOfMonth,
    required double monthlyAmount,
    required DateTime redemptionDate,
    required double currentValue,
  }) => generateSipFlows(
    startDate: startDate,
    endDate: endDate,
    dayOfMonth: dayOfMonth,
    monthlyAmount: monthlyAmount,
    redemptionDate: redemptionDate,
    currentValue: currentValue,
  );

  // -------------------------------------------------------------------------
  // Periodic IRR for equal-interval cash flows (spec §3.3).
  // -------------------------------------------------------------------------

  static double _periodicNpv(double rate, List<double> flows) {
    var sum = 0.0;
    for (var t = 0; t < flows.length; t++) {
      sum += flows[t] / math.pow(1 + rate, t).toDouble();
    }
    return sum;
  }

  static double _periodicNpvDerivative(double rate, List<double> flows) {
    var sum = 0.0;
    for (var t = 1; t < flows.length; t++) {
      sum += -t * flows[t] / math.pow(1 + rate, t + 1).toDouble();
    }
    return sum;
  }

  /// Per-period IRR (fraction) of equal-interval [cashFlowsPerPeriod],
  /// first flow at t=0 undiscounted. Newton–Raphson with a bisection
  /// fallback over a sign-change scan.
  static double irr(List<double> cashFlowsPerPeriod, {double guess = 0.1}) {
    if (cashFlowsPerPeriod.length < 2) {
      throw ArgumentError('IRR requires at least 2 cash flows');
    }
    final hasNegative = cashFlowsPerPeriod.any((f) => f < 0);
    final hasPositive = cashFlowsPerPeriod.any((f) => f > 0);
    if (!hasNegative || !hasPositive) {
      throw ArgumentError(
        'IRR requires at least one negative and one positive cash flow',
      );
    }
    final totalAbs = cashFlowsPerPeriod.fold<double>(0, (s, f) => s + f.abs());

    for (final start in [guess, 0.0, 0.05, 0.25, -0.5, 0.5, 1.0]) {
      var r = start;
      var ok = true;
      for (var iter = 0; iter < 100; iter++) {
        final fr = _periodicNpv(r, cashFlowsPerPeriod);
        if (!fr.isFinite) {
          ok = false;
          break;
        }
        if (fr.abs() < 1e-9 * math.max(1.0, totalAbs)) return r;
        final dfr = _periodicNpvDerivative(r, cashFlowsPerPeriod);
        if (!dfr.isFinite || dfr == 0) {
          ok = false;
          break;
        }
        var step = fr / dfr;
        if (step.abs() > 0.5) step = step.sign * 0.5;
        var next = r - step;
        if (1 + next <= 1e-8) next = -1 + 1e-8;
        if ((next - r).abs() < 1e-12) {
          final fn = _periodicNpv(next, cashFlowsPerPeriod);
          if (fn.isFinite && fn.abs() <= 1e-6 * math.max(1.0, totalAbs)) {
            return next;
          }
          ok = false;
          break;
        }
        r = next;
      }
      if (ok) {
        final fr = _periodicNpv(r, cashFlowsPerPeriod);
        if (fr.isFinite && fr.abs() <= 1e-6 * math.max(1.0, totalAbs)) {
          return r;
        }
      }
    }

    const grid = [
      -0.9999,
      -0.99,
      -0.9,
      -0.75,
      -0.5,
      -0.25,
      -0.1,
      0.0,
      0.01,
      0.02,
      0.05,
      0.1,
      0.2,
      0.35,
      0.5,
      0.75,
      1.0,
      1.5,
      2.0,
      3.0,
      5.0,
      8.0,
      12.0,
      20.0,
      35.0,
      55.0,
      80.0,
      100.0,
    ];
    for (var i = 0; i + 1 < grid.length; i++) {
      final a = grid[i];
      final b = grid[i + 1];
      final fa = _periodicNpv(a, cashFlowsPerPeriod);
      final fb = _periodicNpv(b, cashFlowsPerPeriod);
      if (!fa.isFinite || !fb.isFinite) continue;
      if (fa == 0) return a;
      if (fa.sign * fb.sign > 0) continue;
      var lo = a;
      var hi = b;
      var flo = fa;
      for (var iter = 0; iter < 200; iter++) {
        final mid = (lo + hi) / 2;
        final fm = _periodicNpv(mid, cashFlowsPerPeriod);
        if (fm == 0 || (hi - lo).abs() < 1e-12) return mid;
        if (flo.sign * fm.sign <= 0) {
          hi = mid;
        } else {
          lo = mid;
          flo = fm;
        }
      }
      return (lo + hi) / 2;
    }
    throw StateError('IRR could not converge: no sign-change bracket found');
  }
}

/// Multi-currency formatting with international and South Asian grouping
/// (FIN_GLOBAL_SPEC.md §2). Pure Dart, no locale packages.
library;

/// Digit grouping style applied to the integer part of an amount.
enum GroupingMode {
  /// Groups of three: `1,234,567` (default).
  international,

  /// Rightmost three, then groups of two: `12,34,567` (lakh/crore style).
  southAsian,
}

/// A selectable display-currency preset.
class CurrencyPreset {
  const CurrencyPreset(this.code, this.symbol, this.name, this.decimals);

  final String code;
  final String symbol;
  final String name;
  final int decimals;
}

const CurrencyPreset kUsd = CurrencyPreset('USD', r'$', 'US Dollar', 2);
const CurrencyPreset kEur = CurrencyPreset('EUR', '€', 'Euro', 2);
const CurrencyPreset kGbp = CurrencyPreset('GBP', '£', 'British Pound', 2);
const CurrencyPreset kJpy = CurrencyPreset('JPY', '¥', 'Japanese Yen', 0);
const CurrencyPreset kInr = CurrencyPreset('INR', '₹', 'Indian Rupee', 2);
const CurrencyPreset kAud = CurrencyPreset(
  'AUD',
  r'A$',
  'Australian Dollar',
  2,
);
const CurrencyPreset kCad = CurrencyPreset('CAD', r'C$', 'Canadian Dollar', 2);
const CurrencyPreset kChf = CurrencyPreset('CHF', 'CHF ', 'Swiss Franc', 2);

/// All selectable presets, USD first (the default).
const List<CurrencyPreset> kCurrencyPresets = [
  kUsd,
  kEur,
  kGbp,
  kJpy,
  kInr,
  kAud,
  kCad,
  kChf,
];

/// Looks up a preset by ISO-style code; unknown codes fall back to USD.
CurrencyPreset currencyByCode(String? code) {
  for (final p in kCurrencyPresets) {
    if (p.code == code?.toUpperCase()) return p;
  }
  return kUsd;
}

/// Groups an unsigned integer string per [mode].
String groupIntegerDigits(String digits, GroupingMode mode) {
  if (digits.length <= 3) return digits;
  if (mode == GroupingMode.international) {
    final parts = <String>[];
    var rest = digits;
    while (rest.length > 3) {
      parts.insert(0, rest.substring(rest.length - 3));
      rest = rest.substring(0, rest.length - 3);
    }
    parts.insert(0, rest);
    return parts.join(',');
  }
  // South Asian: last three digits, then pairs.
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[last3];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return parts.join(',');
}

/// Formats [value] as a grouped plain number (no currency symbol),
/// rounded to [decimals] fraction digits.
String formatGroupedAmount(
  double value, {
  GroupingMode grouping = GroupingMode.international,
  int decimals = 2,
}) {
  final fixed = value.abs().toStringAsFixed(decimals);
  final dot = fixed.indexOf('.');
  final intPart = dot < 0 ? fixed : fixed.substring(0, dot);
  final fracPart = dot < 0 ? '' : fixed.substring(dot);
  final negative =
      value < 0 && (decimals == 0 ? value.abs() >= 0.5 : value.abs() >= 0.005);
  return '${negative ? '-' : ''}${groupIntegerDigits(intPart, grouping)}$fracPart';
}

/// Full currency format, e.g. `$1,234,567.89`, `¥1,234,568`, `-$42.50`.
String formatCurrency(
  double value,
  CurrencyPreset preset, {
  GroupingMode grouping = GroupingMode.international,
}) {
  final grouped = formatGroupedAmount(
    value,
    grouping: grouping,
    decimals: preset.decimals,
  );
  if (grouped.startsWith('-'))
    return '-${preset.symbol}${grouped.substring(1)}';
  return '${preset.symbol}$grouped';
}

/// Secondary shorthand subtitle: `$1.50K`, `$1.25M`, `$2.50B`, `$1.00T`.
/// Returns an empty string when |value| < 1000.
String currencyShorthand(double value, CurrencyPreset preset) {
  final abs = value.abs();
  String fmt(double v) => v.toStringAsFixed(2);
  String sign = value < 0 ? '-' : '';
  if (abs >= 1e12) return '$sign${preset.symbol}${fmt(value.abs() / 1e12)}T';
  if (abs >= 1e9) return '$sign${preset.symbol}${fmt(value.abs() / 1e9)}B';
  if (abs >= 1e6) return '$sign${preset.symbol}${fmt(value.abs() / 1e6)}M';
  if (abs >= 1e3) return '$sign${preset.symbol}${fmt(value.abs() / 1e3)}K';
  return '';
}

/// Parses a user-typed amount, stripping currency symbols/codes, commas
/// and spaces. Parenthesised values are negative.
double parseAmount(String text) {
  var cleaned = text
      .replaceAll('€', '')
      .replaceAll('£', '')
      .replaceAll('¥', '')
      .replaceAll('₹', '')
      .replaceAll(r'$', '')
      .replaceAll(',', '')
      .replaceAll(' ', '')
      .trim();
  for (final p in kCurrencyPresets) {
    cleaned = cleaned.replaceAll(p.code, '');
  }
  var negative = false;
  if (cleaned.startsWith('(') && cleaned.endsWith(')')) {
    negative = true;
    cleaned = cleaned.substring(1, cleaned.length - 1);
  }
  final value = double.tryParse(cleaned);
  if (value == null) {
    throw FormatException('Invalid amount: "$text"');
  }
  return negative ? -value : value;
}

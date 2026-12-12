import 'dart:math' as math;

/// Exact rational number with normalized sign (denominator > 0).
class Rational {
  Rational(this.numerator, this.denominator) {
    if (denominator == 0) {
      throw ArgumentError('Rational denominator must not be zero');
    }
    final g = _gcd(numerator.abs(), denominator.abs());
    final sign = denominator < 0 ? -1 : 1;
    numerator = sign * numerator ~/ g;
    denominator = sign * denominator ~/ g;
    if (numerator == 0) denominator = 1;
  }

  int numerator;
  int denominator;

  static int _gcd(int a, int b) {
    while (b != 0) {
      final t = a % b;
      a = b;
      b = t;
    }
    return a == 0 ? 1 : a;
  }

  double toDouble() => numerator / denominator;

  /// Mixed form, e.g. `1 3/8`, or plain `3/8` when |value| < 1.
  String toMixedString() {
    if (denominator == 1) return '$numerator';
    final sign = numerator < 0 ? '-' : '';
    final absNum = numerator.abs();
    final whole = absNum ~/ denominator;
    final rem = absNum % denominator;
    if (whole == 0) return '$sign$rem/$denominator';
    if (rem == 0) return '$sign$whole';
    return '$sign$whole $rem/$denominator';
  }

  /// Improper form, e.g. `11/8`.
  String toImproperString() =>
      denominator == 1 ? '$numerator' : '$numerator/$denominator';

  @override
  String toString() => toMixedString();

  @override
  bool operator ==(Object other) =>
      other is Rational &&
      numerator == other.numerator &&
      denominator == other.denominator;

  @override
  int get hashCode => Object.hash(numerator, denominator);
}

/// Converts a finite decimal [value] to the best rational approximation
/// with denominator at most [maxDenominator] (continued fractions).
/// Returns null when [value] is not finite.
Rational? rationalFromDecimal(double value, {int maxDenominator = 100000}) {
  if (!value.isFinite) return null;
  if (value == value.truncateToDouble()) {
    return Rational(value.toInt(), 1);
  }
  // Continued-fraction convergents.
  var pPrev = 0, pCurr = 1;
  var qPrev = 1, qCurr = 0;
  var x = value;
  for (var i = 0; i < 64; i++) {
    final a = x.floor();
    final pNext = a * pCurr + pPrev;
    final qNext = a * qCurr + qPrev;
    if (qNext.abs() > maxDenominator) break;
    pPrev = pCurr;
    pCurr = pNext;
    qPrev = qCurr;
    qCurr = qNext;
    final frac = x - a;
    if (frac.abs() < 1e-12) break;
    x = 1 / frac;
    if (!x.isFinite) break;
  }
  if (qCurr == 0) return null;
  final approx = pCurr / qCurr;
  // Accept only when the approximation is essentially exact (spec: exact
  // rational simplification, e.g. 0.375 -> 3/8).
  if ((approx - value).abs() > 1e-9 * math.max(1, value.abs())) return null;
  return Rational(pCurr, qCurr);
}

import 'dart:math' as math;

import 'angle_unit.dart';
import 'real_math.dart';

/// Immutable complex number `re + im*i` (CALC_PRO_SPEC.md §3.3).
class ComplexNumber {
  const ComplexNumber(this.re, this.im);

  static const ComplexNumber zero = ComplexNumber(0, 0);
  static const ComplexNumber one = ComplexNumber(1, 0);
  static const ComplexNumber i = ComplexNumber(0, 1);

  final double re;
  final double im;

  bool get isReal => im == 0;
  double get abs => math.sqrt(re * re + im * im);
  double get argRad => math.atan2(im == 0 ? 0.0 : im, re == 0 ? 0.0 : re);
  ComplexNumber get conjugate => ComplexNumber(re, -im);

  ComplexNumber operator +(ComplexNumber o) =>
      ComplexNumber(re + o.re, im + o.im);
  ComplexNumber operator -(ComplexNumber o) =>
      ComplexNumber(re - o.re, im - o.im);
  ComplexNumber operator *(ComplexNumber o) =>
      ComplexNumber(re * o.re - im * o.im, re * o.im + im * o.re);
  ComplexNumber operator /(ComplexNumber o) {
    final d = o.re * o.re + o.im * o.im;
    if (d == 0) {
      throw const MathDomainException('Math Error: Division by zero');
    }
    return ComplexNumber(
      (re * o.re + im * o.im) / d,
      (im * o.re - re * o.im) / d,
    );
  }

  ComplexNumber operator -() => ComplexNumber(-re, -im);

  /// Principal polar form: magnitude and argument in [unit].
  ({double r, double theta}) toPolar(AngleUnit unit) =>
      (r: abs, theta: unit.fromRad(argRad));

  /// Builds from polar coordinates; [theta] is expressed in [unit].
  static ComplexNumber fromPolar(double r, double theta, AngleUnit unit) {
    final t = unit.toRad(theta);
    return ComplexNumber(r * math.cos(t), r * math.sin(t));
  }

  ComplexNumber pow(ComplexNumber exponent) {
    if (isReal && re > 0 && exponent.isReal) {
      return ComplexNumber(math.pow(re, exponent.re).toDouble(), 0);
    }
    if (exponent.isReal && exponent.re == exponent.re.truncateToDouble()) {
      var n = exponent.re.toInt();
      if (n == 0) return one;
      var base = this;
      var result = one;
      if (n < 0) {
        base = one / this;
        n = -n;
      }
      while (n > 0) {
        if (n.isOdd) result = result * base;
        base = base * base;
        n >>= 1;
      }
      return result;
    }
    // General: exp(exponent * ln(this)).
    return (ln() * exponent).exp();
  }

  ComplexNumber sqrt() {
    if (im == 0 && re >= 0) return ComplexNumber(math.sqrt(re), 0);
    if (im == 0) return ComplexNumber(0, math.sqrt(-re)); // principal root
    final r = abs;
    final theta = argRad / 2;
    final s = math.sqrt(r);
    return ComplexNumber(s * math.cos(theta), s * math.sin(theta));
  }

  ComplexNumber exp() {
    final e = math.exp(re);
    return ComplexNumber(e * math.cos(im), e * math.sin(im));
  }

  ComplexNumber ln() {
    if (re == 0 && im == 0) {
      throw const MathDomainException('Math Error: ln(0) undefined');
    }
    return ComplexNumber(math.log(abs), argRad);
  }

  ComplexNumber sin() =>
      ComplexNumber(math.sin(re) * coshR(im), math.cos(re) * sinhR(im));

  ComplexNumber cos() =>
      ComplexNumber(math.cos(re) * coshR(im), -math.sin(re) * sinhR(im));

  /// Formats as `a + bi` / `a - bi` with calculator-style trimming.
  String toRectString() {
    String fmt(double v) {
      if (v == v.truncateToDouble() && v.abs() < 1e15)
        return v.toInt().toString();
      var s = v.toStringAsFixed(10);
      while (s.contains('.') && s.endsWith('0')) {
        s = s.substring(0, s.length - 1);
      }
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
      return s == '-0' ? '0' : s;
    }

    if (im == 0) return fmt(re);
    if (re == 0) return '${fmt(im)}i';
    final sign = im < 0 ? '-' : '+';
    return '${fmt(re)} $sign ${fmt(im.abs())}i';
  }

  @override
  bool operator ==(Object other) =>
      other is ComplexNumber && re == other.re && im == other.im;

  @override
  int get hashCode => Object.hash(re, im);

  @override
  String toString() => toRectString();
}

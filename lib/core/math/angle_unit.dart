import 'dart:math' as math;

/// Angle unit for trigonometric functions (CALC_PRO_SPEC.md §3.2).
enum AngleUnit {
  deg,
  rad,
  gra;

  String get label => switch (this) {
        AngleUnit.deg => 'DEG',
        AngleUnit.rad => 'RAD',
        AngleUnit.gra => 'GRA',
      };

  /// Converts a value expressed in this unit to radians.
  double toRad(double value) => switch (this) {
        AngleUnit.deg => value * math.pi / 180,
        AngleUnit.rad => value,
        AngleUnit.gra => value * math.pi / 200,
      };

  /// Converts radians to this unit (used by inverse trig results).
  double fromRad(double rad) => switch (this) {
        AngleUnit.deg => rad * 180 / math.pi,
        AngleUnit.rad => rad,
        AngleUnit.gra => rad * 200 / math.pi,
      };

  AngleUnit next() => switch (this) {
        AngleUnit.deg => AngleUnit.rad,
        AngleUnit.rad => AngleUnit.gra,
        AngleUnit.gra => AngleUnit.deg,
      };

  static AngleUnit fromLabel(String label) => switch (label.toUpperCase()) {
        'RAD' => AngleUnit.rad,
        'GRA' => AngleUnit.gra,
        _ => AngleUnit.deg,
      };
}

/// Descriptive domain error raised by the math engine (spec §3.2).
class MathDomainException implements Exception {
  const MathDomainException(this.message);
  final String message;
  @override
  String toString() => message;
}

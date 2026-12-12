import 'dart:math' as math;

/// Real hyperbolic helpers (absent from dart:math), defined via exp/log.
double sinhR(double x) {
  final e = math.exp(x);
  return (e - 1 / e) / 2;
}

double coshR(double x) {
  final e = math.exp(x);
  return (e + 1 / e) / 2;
}

double tanhR(double x) => sinhR(x) / coshR(x);

double asinhR(double x) => math.log(x + math.sqrt(x * x + 1));

double acoshR(double x) =>
    math.log(x + math.sqrt(x - 1) * math.sqrt(x + 1));

double atanhR(double x) => 0.5 * math.log((1 + x) / (1 - x));

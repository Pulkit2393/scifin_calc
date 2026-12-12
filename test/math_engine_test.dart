import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:scifin_calc/core/math/math_engine.dart';

double eval(
  String expr, {
  AngleUnit angleUnit = AngleUnit.deg,
  double ans = 0,
  Map<String, double> memory = const {},
}) => ExpressionEngine.evaluate(
  expr,
  context: EvalContext(angleUnit: angleUnit, ans: ans, memory: memory),
);

void main() {
  group('M1 precedence & implicit multiplication', () {
    test('2 + 3 * 4^2 - 2(3 + 1) == 42', () {
      expect(eval('2 + 3 * 4^2 - 2(3 + 1)'), 42);
    });
    test('implicit multiplication forms', () {
      expect(eval('2pi'), closeTo(2 * 3.141592653589793, 1e-12));
      expect(eval('3(4+5)'), 27);
      expect(eval('(2+3)(4+5)'), 45);
      expect(eval('2sin(30)'), closeTo(1.0, 1e-12));
      expect(eval('2e'), closeTo(2 * 2.718281828459045, 1e-12));
    });
    test('exponent is right-associative; unary sits below ^', () {
      expect(eval('2^3^2'), 512);
      expect(eval('-2^2'), -4);
      expect(eval('2^-2'), closeTo(0.25, 1e-12));
      expect(eval('2 * -3'), -6);
    });
    test('postfix operators', () {
      expect(eval('3²'), 9);
      expect(eval('2³'), 8);
      expect(eval('50%'), closeTo(0.5, 1e-12));
      expect(eval('4⁻¹'), closeTo(0.25, 1e-12));
    });
  });

  group('M2 trig in DEG / RAD / GRA', () {
    test('sin(30°) in DEG', () {
      expect(eval('sin(30)'), closeTo(0.5, 1e-12));
    });
    test('sin(π/6) in RAD', () {
      expect(eval('sin(pi/6)', angleUnit: AngleUnit.rad), closeTo(0.5, 1e-12));
    });
    test('sin(100/3) in GRA (33⅓ gon = 30°)', () {
      expect(eval('sin(100/3)', angleUnit: AngleUnit.gra), closeTo(0.5, 1e-12));
    });
    test('inverse trig returns active-unit degrees', () {
      expect(eval('asin(0.5)'), closeTo(30, 1e-9));
      expect(
        eval('asin(0.5)', angleUnit: AngleUnit.rad),
        closeTo(0.5235987755982988, 1e-12),
      );
      expect(eval('acos(0.5)'), closeTo(60, 1e-9));
    });
  });

  group('M3 combinatorics', () {
    test('10 nPr 3 == 720 and 10 nCr 3 == 120', () {
      expect(eval('10 nPr 3'), 720);
      expect(eval('10 nCr 3'), 120);
    });
    test('domain guards', () {
      expect(() => eval('3 nCr 10'), throwsA(isA<MathDomainException>()));
      expect(() => eval('2.5 nPr 1'), throwsA(isA<MathDomainException>()));
    });
  });

  group('M4 fraction toggle', () {
    test('0.375 → 3/8', () {
      expect(rationalFromDecimal(0.375)?.toImproperString(), '3/8');
    });
    test('mixed and negative forms', () {
      expect(rationalFromDecimal(1.375)?.toMixedString(), '1 3/8');
      expect(rationalFromDecimal(-0.5)?.toImproperString(), '-1/2');
      expect(rationalFromDecimal(0.1)?.toImproperString(), '1/10');
    });
  });

  group('M5 complex arithmetic', () {
    test('(3 + 4i) * (1 - 2i) == 11 - 2i', () {
      final z = ExpressionEngine.evaluateComplex('(3 + 4i) * (1 - 2i)');
      expect(z.re, closeTo(11, 1e-9));
      expect(z.im, closeTo(-2, 1e-9));
    });
    test('polar of 3 + 4i in DEG is 5 ∠ 53.13010235°', () {
      final p = const ComplexNumber(3, 4).toPolar(AngleUnit.deg);
      expect(p.r, closeTo(5, 1e-9));
      expect(p.theta, closeTo(53.13010235, 1e-6));
    });
    test('polar construction and arg() round-trip', () {
      final z = ComplexNumber.fromPolar(5, 53.13010235, AngleUnit.deg);
      expect(z.re, closeTo(3, 1e-6));
      expect(z.im, closeTo(4, 1e-6));
      final a = ExpressionEngine.evaluateComplex('arg(3 + 4i)');
      expect(a.re, closeTo(53.13010235, 1e-6));
      expect(a.im, 0);
    });
    test('sqrt of a negative is imaginary', () {
      final z = ExpressionEngine.evaluateComplex('sqrt(-4)');
      expect(z.re, closeTo(0, 1e-12));
      expect(z.im, closeTo(2, 1e-12));
    });
  });

  group('M6 base-N and bitwise', () {
    test('HEX FF converts to BIN/OCT/DEC', () {
      final v = BaseEngine.parseInteger('FF', Radix.hex);
      expect(BaseEngine.formatInteger(v, Radix.bin), '11111111');
      expect(BaseEngine.formatInteger(v, Radix.oct), '377');
      expect(BaseEngine.formatInteger(v, Radix.dec), '255');
    });
    test('DEC 12 AND 10 == 8 (API and expression)', () {
      expect(BaseEngine.bitAnd(12, 10), 8);
      expect(BaseEngine.evaluate('12 AND 10', Radix.dec), 8);
      expect(BaseEngine.evaluate('12 & 10', Radix.dec), 8);
    });
    test('shifts, NOT, XOR/OR expressions', () {
      expect(BaseEngine.evaluate('1 << 4', Radix.dec), 16);
      expect(BaseEngine.evaluate('256 >> 4', Radix.dec), 16);
      expect(BaseEngine.evaluate('~0', Radix.dec), -1);
      expect(BaseEngine.evaluate('5 XOR 3', Radix.dec), 6);
      expect(BaseEngine.evaluate('5 OR 2', Radix.dec), 7);
      expect(BaseEngine.evaluate('FF AND 0F', Radix.hex), 15);
    });
    test('invalid digits rejected per radix', () {
      expect(
        () => BaseEngine.parseInteger('2', Radix.bin),
        throwsA(isA<MathDomainException>()),
      );
      expect(
        () => BaseEngine.evaluate('9', Radix.oct),
        throwsA(isA<MathDomainException>()),
      );
    });
  });

  group('M7 3x3 matrix determinant and inverse', () {
    final a = Matrix.fromRows([
      [1, 2, 3],
      [0, 1, 4],
      [5, 6, 0],
    ]);
    test('det(A) == 1', () {
      expect(a.determinant(), closeTo(1, 1e-9));
    });
    test('A⁻¹ equals the reference inverse', () {
      final inv = a.inverse();
      final expected = [
        [-24.0, 18.0, 5.0],
        [20.0, -15.0, -4.0],
        [-5.0, 4.0, 1.0],
      ];
      for (var i = 0; i < 3; i++) {
        for (var j = 0; j < 3; j++) {
          expect(inv.data[i][j], closeTo(expected[i][j], 1e-9));
        }
      }
      // A · A⁻¹ = I cross-check.
      final product = a.mul(inv);
      for (var i = 0; i < 3; i++) {
        for (var j = 0; j < 3; j++) {
          expect(product.data[i][j], closeTo(i == j ? 1 : 0, 1e-9));
        }
      }
    });
    test('transpose, add/sub dimension guards, singular inverse', () {
      expect(a.transpose().data[0][2], 5);
      expect(
        () => a.add(
          Matrix.fromRows([
            [1],
          ]),
        ),
        throwsA(isA<MathDomainException>()),
      );
      final singular = Matrix.fromRows([
        [1, 2],
        [2, 4],
      ]);
      expect(
        () => singular.inverse(),
        throwsA(
          isA<MathDomainException>().having(
            (e) => e.message,
            'message',
            contains('Singular'),
          ),
        ),
      );
      expect(singular.rank, 1);
    });
  });

  group('M8 simultaneous linear system', () {
    test('2x+y−z=8, −3x−y+2z=−11, −2x+y+2z=−3 → (2, 3, −1)', () {
      final sol = EquationEngine.solveLinear(
        [
          [2, 1, -1],
          [-3, -1, 2],
          [-2, 1, 2],
        ],
        [8, -11, -3],
      );
      expect(sol.status, LinearStatus.unique);
      expect(sol.x![0], closeTo(2, 1e-9));
      expect(sol.x![1], closeTo(3, 1e-9));
      expect(sol.x![2], closeTo(-1, 1e-9));
    });
    test('inconsistent and dependent classification', () {
      final inconsistent = EquationEngine.solveLinear(
        [
          [1, 1],
          [1, 1],
        ],
        [1, 2],
      );
      expect(inconsistent.status, LinearStatus.noSolution);
      final dependent = EquationEngine.solveLinear(
        [
          [1, 1],
          [2, 2],
        ],
        [1, 2],
      );
      expect(dependent.status, LinearStatus.infiniteSolutions);
    });
  });

  group('M9 quadratic complex roots', () {
    test('x² + 2x + 5 = 0 → −1 ± 2i', () {
      final roots = EquationEngine.polynomialRoots([1, 2, 5]);
      expect(roots.length, 2);
      expect(roots[0].re, closeTo(-1, 1e-9));
      expect(roots[0].im, closeTo(-2, 1e-9));
      expect(roots[1].re, closeTo(-1, 1e-9));
      expect(roots[1].im, closeTo(2, 1e-9));
    });
    test('cubic and quartic via Durand–Kerner', () {
      final cubic = EquationEngine.polynomialRoots([1, -6, 11, -6]);
      for (var i = 0; i < 3; i++) {
        expect(cubic[i].im, closeTo(0, 1e-6));
        expect(cubic[i].re, closeTo((i + 1).toDouble(), 1e-6));
      }
      final quartic = EquationEngine.polynomialRoots([1, -10, 35, -50, 24]);
      expect(quartic.length, 4);
      for (var i = 0; i < 4; i++) {
        expect(quartic[i].re, closeTo((i + 1).toDouble(), 1e-5));
      }
    });
  });

  group('M10 graph roots and intersections', () {
    // NOTE (spec correction): CALC_PRO_SPEC M10 claims f(x)=6−x and
    // g(x)=36/x meet tangentially at (6,0). Algebraically 6−x=36/x
    // gives x²−6x+36=0 (no real root): the line never meets the
    // hyperbola; (6,0) is f's x-intercept. These tests assert the
    // mathematically correct behaviour.
    test('f(x) = 6 − x has its root at x = 6 (point (6, 0))', () {
      final roots = GraphEngine.rootsOfExpression('6 - x', -10, 10);
      expect(roots.length, 1);
      expect(roots.first, closeTo(6, 1e-6));
    });
    test('6 − x and 36/x genuinely have no intersection', () {
      final hits = GraphEngine.intersectionsOfExpressions(
        '6 - x',
        '36 / x',
        -15,
        15,
      );
      expect(hits, isEmpty);
    });
    test('finder locates a genuine intersection', () {
      final hits = GraphEngine.intersectionsOfExpressions(
        'x',
        '6 - x',
        -10,
        10,
      );
      expect(hits.length, 1);
      expect(hits.first.x, closeTo(3, 1e-6));
      expect(hits.first.y, closeTo(3, 1e-6));
    });
    test('extrema of x² at the origin', () {
      final ex = GraphEngine.findExtrema((x) => x * x, -5, 5);
      expect(ex.length, 1);
      expect(ex.first.x, closeTo(0, 1e-4));
      expect(ex.first.isMax, isFalse);
    });
    test('sampling breaks at singularities', () {
      final pts = GraphEngine.sample((x) => 1 / x, -1, 1, count: 41);
      expect(pts.any((p) => p.y == null), isTrue);
    });
  });

  group('domain and syntax edges', () {
    test('division by zero', () {
      expect(
        () => eval('1/0'),
        throwsA(
          isA<MathDomainException>().having(
            (e) => e.message,
            'message',
            contains('Division by zero'),
          ),
        ),
      );
    });
    test('asin(|x| > 1) domain error', () {
      expect(
        () => eval('asin(2)'),
        throwsA(
          isA<MathDomainException>().having(
            (e) => e.message,
            'message',
            contains('asin(|x| > 1)'),
          ),
        ),
      );
    });
    test('tan(90°) is undefined', () {
      expect(
        () => eval('tan(90)'),
        throwsA(
          isA<MathDomainException>().having(
            (e) => e.message,
            'message',
            contains('Undefined: tan'),
          ),
        ),
      );
    });
    test('factorial integers and Gamma half-integer', () {
      expect(eval('5!'), 120);
      expect(eval('0!'), 1);
      expect(eval('0.5!'), closeTo(0.886226925452758, 1e-9)); // Γ(1.5)=√π/2
      expect(() => eval('(-1)!'), throwsA(isA<MathDomainException>()));
    });
    test('syntax errors are descriptive', () {
      expect(() => eval('2 +'), throwsA(isA<MathDomainException>()));
      expect(() => eval('(3'), throwsA(isA<MathDomainException>()));
      expect(() => eval(''), throwsA(isA<MathDomainException>()));
    });
    test('Ans and memory variables', () {
      expect(eval('Ans + M1', ans: 5, memory: const {'M1': 2}), 7);
      expect(() => eval('M9'), throwsA(isA<MathDomainException>()));
    });
    test('logn, log10, ln and scientific notation', () {
      expect(eval('log10(1000)'), closeTo(3, 1e-12));
      expect(eval('logn(2, 8)'), closeTo(3, 1e-12));
      expect(eval('ln(e)'), closeTo(1, 1e-12));
      expect(eval('1.5E2'), 150);
      expect(eval('1.5E-2'), closeTo(0.015, 1e-15));
    });
    test('hyperbolic round-trip', () {
      expect(eval('sinh(1)'), closeTo(1.1752011936438014, 1e-12));
      expect(eval('asinh(sinh(1))'), closeTo(1, 1e-12));
    });
  });
  group('Rule of 9 matrices (1x1 .. 9x9)', () {
    test('9x9 triangular determinant equals 9!', () {
      final m = Matrix.fromRows([
        for (var i = 0; i < 9; i++)
          [
            for (var j = 0; j < 9; j++)
              j < i
                  ? 0.0
                  : (j == i
                        ? (i + 1).toDouble()
                        : ((i * 9 + j) % 5 - 2).toDouble()),
          ],
      ]);
      expect(m.determinant(), closeTo(362880, 1e-6));
      expect(m.trace, 45);
    });
    test('9x9 inverse satisfies A * A-inverse = I9', () {
      final m = Matrix.fromRows([
        for (var i = 0; i < 9; i++)
          [for (var j = 0; j < 9; j++) j < i ? 0.0 : 1.0],
      ]);
      expect(m.determinant(), closeTo(1, 1e-9));
      final product = m.mul(m.inverse());
      for (var i = 0; i < 9; i++) {
        for (var j = 0; j < 9; j++) {
          expect(product.data[i][j], closeTo(i == j ? 1 : 0, 1e-8));
        }
      }
      expect(m.rank, 9);
      final rrefDiag = m.rref();
      for (var i = 0; i < 9; i++) {
        expect(rrefDiag.data[i][i], closeTo(1, 1e-9));
      }
    });
    test('singular 9x9 throws Singular / Ill-conditioned', () {
      final rows = [
        for (var i = 0; i < 9; i++)
          [for (var j = 0; j < 9; j++) j < i ? 0.0 : 1.0],
      ];
      rows[8] = List<double>.from(rows[0]);
      final m = Matrix.fromRows(rows);
      expect(m.determinant().abs(), lessThan(1e-9));
      expect(
        () => m.inverse(),
        throwsA(
          isA<MathDomainException>().having(
            (e) => e.message,
            'message',
            allOf(contains('Singular'), contains('Ill-conditioned')),
          ),
        ),
      );
    });
    test('rectangular 9x2 by 2x9 multiplication and transpose', () {
      final tall = Matrix.fromRows([
        for (var i = 0; i < 9; i++) [1.0, 2.0],
      ]);
      final wide = Matrix.fromRows([
        for (var i = 0; i < 2; i++) List<double>.filled(9, 1.0),
      ]);
      final product = tall.mul(wide);
      expect(product.rows, 9);
      expect(product.cols, 9);
      expect(product.data[0][0], 3);
      expect(tall.transpose().rows, 2);
      expect(tall.transpose().cols, 9);
    });
    test('dimensions beyond 9 are rejected', () {
      expect(() => Matrix.zeros(10, 10), throwsArgumentError);
      expect(() => Matrix.zeros(1, 10), throwsArgumentError);
    });
  });

  group('Rule of 9 linear systems (x1..x9)', () {
    List<List<double>> bidiagonal() => [
      for (var i = 0; i < 9; i++)
        [for (var j = 0; j < 9; j++) j == i ? 2.0 : (j == i - 1 ? 1.0 : 0.0)],
    ];
    test('9-unknown system solves exactly', () {
      final a = bidiagonal();
      final xTrue = [for (var i = 1; i <= 9; i++) i.toDouble()];
      final b = [
        for (var i = 0; i < 9; i++)
          [for (var j = 0; j < 9; j++) a[i][j] * xTrue[j]]
              .fold<double>(0, (s, v) => s + v),
      ];
      final sol = EquationEngine.solveLinear(a, b);
      expect(sol.status, LinearStatus.unique);
      for (var i = 0; i < 9; i++) {
        expect(sol.x![i], closeTo(xTrue[i], 1e-9));
      }
    });
    test('inconsistent 9x9 system reports No Solution', () {
      final a = Matrix.identity(9).data
          .map((r) => List<double>.from(r))
          .toList();
      a[1] = List<double>.from(a[0]);
      final sol = EquationEngine.solveLinear(a, [1, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(sol.status, LinearStatus.noSolution);
      expect(sol.x, isNull);
    });
    test('more than 9 unknowns rejected', () {
      final a = Matrix.identity(9).data; // placeholder replaced below
      final big = [
        for (var i = 0; i < 10; i++)
          [for (var j = 0; j < 10; j++) i == j ? 1.0 : 0.0],
      ];
      expect(
        () => EquationEngine.solveLinear(big, List.filled(10, 1.0)),
        throwsArgumentError,
      );
      expect(a.length, 9);
    });
  });

  group('Rule of 9 polynomials (degree 2..9)', () {
    test('x^9 - 1 = 0 yields 1 plus four conjugate pairs', () {
      final coeffs = <double>[1, 0, 0, 0, 0, 0, 0, 0, 0, -1];
      final roots = EquationEngine.polynomialRoots(coeffs);
      expect(roots.length, 9);
      expect(EquationEngine.maxResidual(coeffs, roots), lessThan(1e-9));
      for (var k = 0; k < 9; k++) {
        final expected = ComplexNumber(
          math.cos(2 * math.pi * k / 9),
          math.sin(2 * math.pi * k / 9),
        );
        var best = double.infinity;
        for (final r in roots) {
          best = math.min(best, (r - expected).abs);
        }
        expect(best, lessThan(1e-6), reason: 'root k=$k');
      }
      final realRoots = roots.where((r) => r.im.abs() < 1e-9).toList();
      expect(realRoots.length, 1);
      expect(realRoots.first.re, closeTo(1, 1e-9));
    });
    test('general degree-9 polynomial with known roots', () {
      // (x-1)(x-2)(x^2+1)(x^2-2x+2)(x-3)(x^2+x+1) expanded.
      final coeffs = <double>[1, -7, 19, -30, 37, -41, 41, -30, 22, -12];
      final roots = EquationEngine.polynomialRoots(coeffs);
      expect(roots.length, 9);
      expect(EquationEngine.maxResidual(coeffs, roots), lessThan(1e-9));
      final expected = <ComplexNumber>[
        const ComplexNumber(1, 0),
        const ComplexNumber(2, 0),
        const ComplexNumber(0, 1),
        const ComplexNumber(0, -1),
        const ComplexNumber(1, 1),
        const ComplexNumber(1, -1),
        const ComplexNumber(3, 0),
        ComplexNumber(math.cos(2 * math.pi / 3), math.sin(2 * math.pi / 3)),
        ComplexNumber(math.cos(2 * math.pi / 3), -math.sin(2 * math.pi / 3)),
      ];
      for (final e in expected) {
        var best = double.infinity;
        for (final r in roots) {
          best = math.min(best, (r - e).abs);
        }
        expect(best, lessThan(1e-6), reason: 'root $e');
      }
    });
    test('sparse monomial x^9 has nine zero roots', () {
      final roots = EquationEngine.polynomialRoots(<double>[
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
      ]);
      expect(roots.length, 9);
      for (final r in roots) {
        expect(r.abs, lessThan(1e-6));
      }
    });
  });

  group('Rule of 9 adaptive graph sampling', () {
    test('x^9 sampling is dense near steep edges, sparse near centre', () {
      double f9(double x) => math.pow(x, 9).toDouble();
      final pts = GraphEngine.sampleAdaptive(f9, -2, 2);
      expect(pts.length, greaterThan(150));
      for (var i = 1; i < pts.length; i++) {
        expect(pts[i].x, greaterThan(pts[i - 1].x));
      }
      for (final pt in pts) {
        if (pt.y != null) {
          expect(pt.y, closeTo(f9(pt.x), 1e-9));
        }
      }
      double minGap(double lo, double hi) {
        var m = double.infinity;
        for (var i = 1; i < pts.length; i++) {
          if (pts[i].x >= lo && pts[i].x <= hi) {
            m = math.min(m, pts[i].x - pts[i - 1].x);
          }
        }
        return m;
      }

      final edge = math.min(minGap(1.0, 1.6), minGap(-1.6, -1.0));
      final centre = minGap(-0.3, 0.3);
      expect(edge, lessThan(centre));
    });
    test('asymptotes break instead of drawing verticals', () {
      final inv = GraphEngine.sampleAdaptive((x) => 1 / (x - 2), 0, 4);
      expect(inv.any((pt) => pt.y == null && (pt.x - 2).abs() < 0.2), isTrue);
      final tanPts = GraphEngine.sampleAdaptive((x) => math.tan(x), 0, math.pi);
      expect(
        tanPts.any((pt) => pt.y == null && (pt.x - math.pi / 2).abs() < 0.05),
        isTrue,
      );
    });
  });
}

import 'dart:math' as math;

import 'angle_unit.dart';
import 'complex_number.dart';
import 'real_math.dart';

/// Evaluation context: angle unit plus named variable values.
class EvalContext {
  const EvalContext({
    this.angleUnit = AngleUnit.deg,
    this.ans = 0,
    this.memory = const <String, double>{},
    this.x,
  });

  final AngleUnit angleUnit;
  final double ans;
  final Map<String, double> memory;

  /// Value of variable `x` (graph mode); null when undefined.
  final double? x;

  double variableValue(String name) {
    switch (name.toLowerCase()) {
      case 'ans':
        return ans;
      case 'x':
        final v = x;
        if (v == null) {
          throw const MathDomainException('Undefined variable: x');
        }
        return v;
      default:
        final key = name.toUpperCase();
        final v = memory[key];
        if (v == null) {
          throw MathDomainException('Undefined variable: $name');
        }
        return v;
    }
  }
}

enum _TokKind { number, ident, op, lparen, rparen, comma, postfix }

class _Token {
  const _Token(this.kind, this.text, [this.numberValue = 0]);
  final _TokKind kind;
  final String text;
  final double numberValue;
  @override
  String toString() => '$kind($text)';
}

/// Deterministic tokenizer + recursive-descent AST parser (spec §3.1).
/// Never uses `eval`; implicit multiplication is inserted between a
/// value-ending token and a value-starting token.
List<_Token> _tokenizeExpression(String input) {
  final tokens = <_Token>[];
  var i = 0;
  final s = input;
  bool isDigit(String c) => c.compareTo('0') >= 0 && c.compareTo('9') <= 0;

  while (i < s.length) {
    final c = s[i];
    if (c == ' ' || c == '\t' || c == '\n') {
      i++;
      continue;
    }
    // Number literal: digits[.digits][E[+-]digits], or .digits...
    if (isDigit(c) || (c == '.' && i + 1 < s.length && isDigit(s[i + 1]))) {
      final start = i;
      var seenDot = false;
      while (i < s.length && (isDigit(s[i]) || s[i] == '.')) {
        if (s[i] == '.') {
          if (seenDot) break;
          seenDot = true;
        }
        i++;
      }
      // Scientific exponent only when E/e is followed by [+-]?digit.
      if (i < s.length && (s[i] == 'e' || s[i] == 'E')) {
        var j = i + 1;
        if (j < s.length && (s[j] == '+' || s[j] == '-')) j++;
        if (j < s.length && isDigit(s[j])) {
          i = j;
          while (i < s.length && isDigit(s[i])) {
            i++;
          }
        }
      }
      final text = s.substring(start, i);
      final value = double.tryParse(text);
      if (value == null) {
        throw MathDomainException('Syntax Error: invalid number "$text"');
      }
      tokens.add(_Token(_TokKind.number, text, value));
      continue;
    }
    // Postfix superscript two / three.
    if (c == '²' || c == '³') {
      tokens.add(_Token(_TokKind.postfix, c));
      i++;
      continue;
    }
    // Postfix inverse: sequence U+207B U+00B9 ("⁻¹").
    if (c == '⁻' && i + 1 < s.length && s[i + 1] == '¹') {
      tokens.add(const _Token(_TokKind.postfix, '⁻¹'));
      i += 2;
      continue;
    }
    if (c == '(') {
      tokens.add(const _Token(_TokKind.lparen, '('));
      i++;
      continue;
    }
    if (c == ')') {
      tokens.add(const _Token(_TokKind.rparen, ')'));
      i++;
      continue;
    }
    if (c == ',') {
      tokens.add(const _Token(_TokKind.comma, ','));
      i++;
      continue;
    }
    if (c == '!' || c == '%' || c == '°') {
      tokens.add(_Token(_TokKind.postfix, c));
      i++;
      continue;
    }
    if (c == '×') {
      tokens.add(const _Token(_TokKind.op, '*'));
      i++;
      continue;
    }
    if (c == '÷') {
      tokens.add(const _Token(_TokKind.op, '/'));
      i++;
      continue;
    }
    if (c == '−') {
      tokens.add(const _Token(_TokKind.op, '-'));
      i++;
      continue;
    }
    if (c == '+' || c == '-' || c == '*' || c == '/' || c == '^') {
      tokens.add(_Token(_TokKind.op, c));
      i++;
      continue;
    }
    if (c == '∠') {
      tokens.add(const _Token(_TokKind.op, '∠'));
      i++;
      continue;
    }
    if (c == '√') {
      tokens.add(const _Token(_TokKind.ident, 'sqrt'));
      i++;
      continue;
    }
    if (c == '∛') {
      tokens.add(const _Token(_TokKind.ident, 'cbrt'));
      i++;
      continue;
    }
    if (c == 'π') {
      tokens.add(const _Token(_TokKind.ident, 'pi'));
      i++;
      continue;
    }
    // Identifier: letters, optionally followed by digits (M1, log10).
    if ((c.compareTo('a') >= 0 && c.compareTo('z') <= 0) ||
        (c.compareTo('A') >= 0 && c.compareTo('Z') <= 0)) {
      final start = i;
      while (i < s.length &&
          ((s[i].compareTo('a') >= 0 && s[i].compareTo('z') <= 0) ||
              (s[i].compareTo('A') >= 0 && s[i].compareTo('Z') <= 0) ||
              isDigit(s[i]))) {
        i++;
      }
      tokens.add(_Token(_TokKind.ident, s.substring(start, i)));
      continue;
    }
    throw MathDomainException('Syntax Error: unexpected character "$c"');
  }
  return tokens;
}

// ---------------------------------------------------------------------------
// AST nodes. Evaluation always yields a [ComplexNumber]; purely real
// expressions simply carry a zero imaginary part.
// ---------------------------------------------------------------------------

abstract class _Node {
  ComplexNumber eval(EvalContext ctx);
}

class _NumberNode extends _Node {
  _NumberNode(this.value);
  final double value;
  @override
  ComplexNumber eval(EvalContext ctx) => ComplexNumber(value, 0);
}

class _VariableNode extends _Node {
  _VariableNode(this.name);
  final String name;
  @override
  ComplexNumber eval(EvalContext ctx) {
    final lower = name.toLowerCase();
    return switch (lower) {
      'pi' => ComplexNumber(math.pi, 0),
      'e' => ComplexNumber(math.e, 0),
      'i' => ComplexNumber.i,
      _ => ComplexNumber(ctx.variableValue(name), 0),
    };
  }
}

class _NegateNode extends _Node {
  _NegateNode(this.child);
  final _Node child;
  @override
  ComplexNumber eval(EvalContext ctx) => -child.eval(ctx);
}

class _BinaryNode extends _Node {
  _BinaryNode(this.op, this.left, this.right);
  final String op;
  final _Node left;
  final _Node right;
  @override
  ComplexNumber eval(EvalContext ctx) {
    if (op == '∠') {
      final r = left.eval(ctx);
      final theta = right.eval(ctx);
      if (!r.isReal || !theta.isReal) {
        throw const MathDomainException(
          'Domain Error: polar r and θ must be real',
        );
      }
      return ComplexNumber.fromPolar(r.re, theta.re, ctx.angleUnit);
    }
    final a = left.eval(ctx);
    final b = right.eval(ctx);
    return switch (op) {
      '+' => a + b,
      '-' => a - b,
      '*' => a * b,
      '/' => a / b,
      '^' => a.pow(b),
      'nroot' => a.pow(ComplexNumber.one / b),
      'nPr' => ComplexNumber(_permute(a, b), 0),
      'nCr' => ComplexNumber(_combine(a, b), 0),
      _ => throw MathDomainException('Syntax Error: unknown operator "$op"'),
    };
  }
}

class _PostfixNode extends _Node {
  _PostfixNode(this.op, this.child);
  final String op;
  final _Node child;
  @override
  ComplexNumber eval(EvalContext ctx) {
    final v = child.eval(ctx);
    return switch (op) {
      '!' => _factorial(v),
      '%' => ComplexNumber(v.re / 100, v.im / 100),
      '²' => v * v,
      '³' => v * v * v,
      '⁻¹' => ComplexNumber.one / v,
      '°' => _degreesPostfix(v, ctx.angleUnit),
      _ => throw MathDomainException('Syntax Error: unknown postfix "$op"'),
    };
  }
}

class _FunctionNode extends _Node {
  _FunctionNode(this.name, this.args);
  final String name;
  final List<_Node> args;
  @override
  ComplexNumber eval(EvalContext ctx) {
    final values = [for (final a in args) a.eval(ctx)];
    return _applyFunction(name, values, ctx.angleUnit);
  }
}

ComplexNumber _degreesPostfix(ComplexNumber v, AngleUnit unit) {
  // `30°` re-expresses the degree measure in the active angle unit.
  final converted = switch (unit) {
    AngleUnit.deg => v.re,
    AngleUnit.rad => v.re * math.pi / 180,
    AngleUnit.gra => v.re * 200 / 180,
  };
  return ComplexNumber(converted, v.im);
}

double _permute(ComplexNumber a, ComplexNumber b) {
  final (n, r) = _checkedCombOperands(a, b, 'nPr');
  var result = 1.0;
  for (var i = 0; i < r; i++) {
    result *= (n - i).toDouble();
  }
  return result;
}

double _combine(ComplexNumber a, ComplexNumber b) {
  final (n, r) = _checkedCombOperands(a, b, 'nCr');
  final k = math.min(r, n - r);
  var result = 1.0;
  for (var i = 1; i <= k; i++) {
    result = result * (n - k + i) / i;
  }
  return result;
}

(int, int) _checkedCombOperands(ComplexNumber a, ComplexNumber b, String op) {
  bool isInt(double v) => v == v.truncateToDouble();
  if (!a.isReal ||
      !b.isReal ||
      !isInt(a.re) ||
      !isInt(b.re) ||
      a.re < 0 ||
      b.re < 0 ||
      b.re > a.re) {
    throw MathDomainException('Domain Error: $op requires integers 0 ≤ r ≤ n');
  }
  return (a.re.toInt(), b.re.toInt());
}

ComplexNumber _factorial(ComplexNumber v) {
  if (v.isReal) {
    final x = v.re;
    if (x == x.truncateToDouble()) {
      final n = x.toInt();
      if (n < 0) {
        throw const MathDomainException(
          'Domain Error: factorial of a negative integer',
        );
      }
      var result = 1.0;
      for (var i = 2; i <= n; i++) {
        result *= i;
      }
      return ComplexNumber(result, 0);
    }
    return ComplexNumber(_gammaReal(x + 1), 0);
  }
  return _gammaComplex(v + ComplexNumber.one);
}

// Lanczos approximation (g = 7) for the Gamma function.
const List<double> _lanczos = [
  0.99999999999980993,
  676.5203681218851,
  -1259.1392167224028,
  771.32342877765313,
  -176.61502916214059,
  12.507343278686905,
  -0.13857109526572012,
  9.9843695780195716e-6,
  1.5056327351493116e-7,
];

double _gammaReal(double z) {
  if (z < 0.5) {
    // Reflection: Γ(z) = π / (sin(πz) Γ(1−z)).
    return math.pi / (math.sin(math.pi * z) * _gammaReal(1 - z));
  }
  final zz = z - 1;
  var x = _lanczos[0];
  for (var i = 1; i < _lanczos.length; i++) {
    x += _lanczos[i] / (zz + i);
  }
  final t = zz + 7.5;
  return math.sqrt(2 * math.pi) *
      math.pow(t, zz + 0.5).toDouble() *
      math.exp(-t) *
      x;
}

ComplexNumber _gammaComplex(ComplexNumber z) {
  if (z.re < 0.5) {
    // Reflection: Γ(z) = π / (sin(πz) Γ(1−z)).
    final sinPiz = ComplexNumber(
      math.sin(math.pi * z.re) * coshR(math.pi * z.im),
      math.cos(math.pi * z.re) * sinhR(math.pi * z.im),
    );
    return ComplexNumber(math.pi, 0) /
        (sinPiz * _gammaComplex(ComplexNumber.one - z));
  }
  final zz = z - ComplexNumber.one;
  var x = ComplexNumber(_lanczos[0], 0);
  for (var i = 1; i < _lanczos.length; i++) {
    x =
        x +
        ComplexNumber(_lanczos[i], 0) / (zz + ComplexNumber(i.toDouble(), 0));
  }
  final t = zz + const ComplexNumber(7.5, 0);
  return ComplexNumber(math.sqrt(2 * math.pi), 0) *
      t.pow(zz + const ComplexNumber(0.5, 0)) *
      (-t).exp() *
      x;
}

ComplexNumber _real(double v) => ComplexNumber(v, 0);

ComplexNumber _applyFunction(
  String name,
  List<ComplexNumber> args,
  AngleUnit unit,
) {
  ComplexNumber oneArg() {
    if (args.length != 1) {
      throw MathDomainException(
        'Syntax Error: $name expects exactly 1 argument',
      );
    }
    return args[0];
  }

  switch (name) {
    case 'sin':
      final z = oneArg();
      if (!z.isReal) return z.sin();
      return _real(math.sin(unit.toRad(z.re)));
    case 'cos':
      final z = oneArg();
      if (!z.isReal) return z.cos();
      return _real(math.cos(unit.toRad(z.re)));
    case 'tan':
      final z = oneArg();
      if (!z.isReal) return z.sin() / z.cos();
      final t = unit.toRad(z.re);
      if (math.cos(t).abs() < 1e-12) {
        throw const MathDomainException(
          'Undefined: tan(90°) at asymptote (cos(θ) = 0)',
        );
      }
      return _real(math.tan(t));
    case 'asin':
      final z = oneArg();
      if (z.isReal) {
        if (z.re.abs() > 1) {
          throw const MathDomainException('Domain Error: asin(|x| > 1)');
        }
        return _real(unit.fromRad(math.asin(z.re)));
      }
      // asin(z) = −i·ln(iz + √(1−z²))
      final iz = ComplexNumber(-z.im, z.re);
      final inner = iz + (ComplexNumber.one - z * z).sqrt();
      final w = inner.ln();
      return ComplexNumber(w.im, -w.re);
    case 'acos':
      final z = oneArg();
      if (z.isReal) {
        if (z.re.abs() > 1) {
          throw const MathDomainException('Domain Error: acos(|x| > 1)');
        }
        return _real(unit.fromRad(math.acos(z.re)));
      }
      // acos(z) = −i·ln(z + i√(1−z²))
      final s = (ComplexNumber.one - z * z).sqrt();
      final inner = z + ComplexNumber(-s.im, s.re);
      final w = inner.ln();
      return ComplexNumber(w.im, -w.re);
    case 'atan':
      final z = oneArg();
      if (z.isReal) return _real(unit.fromRad(math.atan(z.re)));
      // atan(z) = (1/2i)·ln((1+iz)/(1−iz))
      final iz = ComplexNumber(-z.im, z.re);
      final q = ((ComplexNumber.one + iz) / (ComplexNumber.one - iz)).ln();
      return ComplexNumber(q.im / 2, -q.re / 2);
    case 'sinh':
      final z = oneArg();
      if (z.isReal) return _real(sinhR(z.re));
      final ep = z.exp();
      final em = (-z).exp();
      return (ep - em) * const ComplexNumber(0.5, 0);
    case 'cosh':
      final z = oneArg();
      if (z.isReal) return _real(coshR(z.re));
      final ep = z.exp();
      final em = (-z).exp();
      return (ep + em) * const ComplexNumber(0.5, 0);
    case 'tanh':
      final z = oneArg();
      if (z.isReal) return _real(tanhR(z.re));
      final ep = (z * const ComplexNumber(2, 0)).exp();
      return (ep - ComplexNumber.one) / (ep + ComplexNumber.one);
    case 'asinh':
      final z = oneArg();
      if (z.isReal) return _real(asinhR(z.re));
      return (z + (z * z + ComplexNumber.one).sqrt()).ln();
    case 'acosh':
      final z = oneArg();
      if (z.isReal) {
        if (z.re < 1) {
          throw const MathDomainException('Domain Error: acosh(x < 1)');
        }
        return _real(acoshR(z.re));
      }
      return (z + (z * z - ComplexNumber.one).sqrt()).ln();
    case 'atanh':
      final z = oneArg();
      if (z.isReal) {
        if (z.re.abs() >= 1) {
          throw const MathDomainException('Domain Error: atanh(|x| ≥ 1)');
        }
        return _real(atanhR(z.re));
      }
      final q = ((ComplexNumber.one + z) / (ComplexNumber.one - z)).ln();
      return q * const ComplexNumber(0.5, 0);
    case 'ln':
      final z = oneArg();
      if (z.re == 0 && z.im == 0) {
        throw const MathDomainException('Math Error: ln(0) undefined');
      }
      return z.ln();
    case 'log10':
      final z = oneArg();
      if (z.re == 0 && z.im == 0) {
        throw const MathDomainException('Math Error: log10(0) undefined');
      }
      return z.ln() / _real(math.log(10));
    case 'logn':
      if (args.length != 2) {
        throw const MathDomainException(
          'Syntax Error: logn expects 2 arguments (base, value)',
        );
      }
      final base = args[0];
      final value = args[1];
      if (base.isReal && (base.re <= 0 || base.re == 1)) {
        throw const MathDomainException(
          'Domain Error: log base must be > 0 and ≠ 1',
        );
      }
      final denom = base.ln();
      if (denom.abs == 0) {
        throw const MathDomainException(
          'Domain Error: log base must be > 0 and ≠ 1',
        );
      }
      return value.ln() / denom;
    case 'sqrt':
      return oneArg().sqrt();
    case 'cbrt':
      final z = oneArg();
      if (z.isReal) {
        final x = z.re;
        final r = math.pow(x.abs(), 1 / 3).toDouble();
        return _real(x < 0 ? -r : r);
      }
      return z.pow(const ComplexNumber(1 / 3, 0));
    case 'abs':
      return _real(oneArg().abs);
    case 'arg':
      return _real(unit.fromRad(oneArg().argRad));
    case 'exp':
      return oneArg().exp();
    default:
      throw MathDomainException('Syntax Error: unknown function "$name"');
  }
}

// ---------------------------------------------------------------------------
// Recursive-descent parser.
// Precedence (spec §3.1, high → low): parentheses/functions, postfix,
// ^/nroot (right-assoc), unary minus, nPr/nCr/∠, ×/÷/implicit, +/−.
// ---------------------------------------------------------------------------

const Set<String> kFunctionNames = {
  'sin',
  'cos',
  'tan',
  'asin',
  'acos',
  'atan',
  'sinh',
  'cosh',
  'tanh',
  'asinh',
  'acosh',
  'atanh',
  'ln',
  'log10',
  'logn',
  'sqrt',
  'cbrt',
  'abs',
  'exp',
  'arg',
};

bool _isBinaryWord(String lower) =>
    lower == 'npr' || lower == 'ncr' || lower == 'nroot';

class _Parser {
  _Parser(this.tokens);
  final List<_Token> tokens;
  int pos = 0;

  _Token? get _peek => pos < tokens.length ? tokens[pos] : null;

  bool _peekOp(String op) {
    final t = _peek;
    return t != null && t.kind == _TokKind.op && t.text == op;
  }

  bool _peekIdent(String lower) {
    final t = _peek;
    return t != null &&
        t.kind == _TokKind.ident &&
        t.text.toLowerCase() == lower;
  }

  bool _startsOperand() {
    final t = _peek;
    if (t == null) return false;
    if (t.kind == _TokKind.number || t.kind == _TokKind.lparen) return true;
    if (t.kind == _TokKind.ident) {
      return !_isBinaryWord(t.text.toLowerCase());
    }
    return false;
  }

  _Node parse() {
    if (tokens.isEmpty) {
      throw const MathDomainException('Syntax Error: empty expression');
    }
    final node = _parseAddSub();
    if (pos != tokens.length) {
      throw MathDomainException(
        'Syntax Error: unexpected token "${_peek!.text}"',
      );
    }
    return node;
  }

  _Node _parseAddSub() {
    var left = _parseMulDiv();
    while (_peekOp('+') || _peekOp('-')) {
      final op = tokens[pos++].text;
      left = _BinaryNode(op, left, _parseMulDiv());
    }
    return left;
  }

  _Node _parseMulDiv() {
    var left = _parseComb();
    while (true) {
      if (_peekOp('*') || _peekOp('/')) {
        final op = tokens[pos++].text;
        left = _BinaryNode(op, left, _parseComb());
      } else if (_startsOperand()) {
        left = _BinaryNode('*', left, _parseComb());
      } else {
        break;
      }
    }
    return left;
  }

  _Node _parseComb() {
    var left = _parseUnary();
    while (true) {
      if (_peekIdent('npr')) {
        pos++;
        left = _BinaryNode('nPr', left, _parseUnary());
      } else if (_peekIdent('ncr')) {
        pos++;
        left = _BinaryNode('nCr', left, _parseUnary());
      } else if (_peekOp('∠')) {
        pos++;
        left = _BinaryNode('∠', left, _parseUnary());
      } else {
        break;
      }
    }
    return left;
  }

  _Node _parseUnary() {
    if (_peekOp('-')) {
      pos++;
      return _NegateNode(_parseUnary());
    }
    if (_peekOp('+')) {
      pos++;
      return _parseUnary();
    }
    return _parsePower();
  }

  _Node _parsePower() {
    final base = _parsePostfix();
    if (_peekOp('^')) {
      pos++;
      return _BinaryNode('^', base, _parseUnary());
    }
    if (_peekIdent('nroot')) {
      pos++;
      return _BinaryNode('nroot', base, _parseUnary());
    }
    return base;
  }

  _Node _parsePostfix() {
    var node = _parsePrimary();
    while (_peek != null && _peek!.kind == _TokKind.postfix) {
      node = _PostfixNode(tokens[pos++].text, node);
    }
    return node;
  }

  _Node _parsePrimary() {
    final t = _peek;
    if (t == null) {
      throw const MathDomainException('Syntax Error: unexpected end');
    }
    if (t.kind == _TokKind.number) {
      pos++;
      return _NumberNode(t.numberValue);
    }
    if (t.kind == _TokKind.lparen) {
      pos++;
      final inner = _parseAddSub();
      _expectRparen();
      return inner;
    }
    if (t.kind == _TokKind.ident) {
      final lower = t.text.toLowerCase();
      if (_isBinaryWord(lower)) {
        throw MathDomainException(
          'Syntax Error: unexpected operator "${t.text}"',
        );
      }
      if (kFunctionNames.contains(lower)) {
        pos++;
        return _parseFunctionCall(lower, t.text);
      }
      pos++;
      return _VariableNode(t.text);
    }
    throw MathDomainException('Syntax Error: unexpected token "${t.text}"');
  }

  _Node _parseFunctionCall(String lower, String displayName) {
    final args = <_Node>[];
    final t = _peek;
    if (t != null && t.kind == _TokKind.lparen) {
      pos++;
      if (_peek != null && _peek!.kind == _TokKind.rparen) {
        pos++;
      } else {
        while (true) {
          args.add(_parseAddSub());
          if (_peek != null && _peek!.kind == _TokKind.comma) {
            pos++;
            continue;
          }
          break;
        }
        _expectRparen();
      }
    } else {
      // Bare argument form, e.g. `sin30` = sin(30).
      args.add(_parsePostfix());
    }
    if (lower == 'logn') {
      if (args.length != 2) {
        throw MathDomainException(
          'Syntax Error: $displayName expects 2 arguments (base, value)',
        );
      }
    } else if (args.length != 1) {
      throw MathDomainException(
        'Syntax Error: $displayName expects exactly 1 argument',
      );
    }
    return _FunctionNode(lower, args);
  }

  void _expectRparen() {
    final t = _peek;
    if (t == null || t.kind != _TokKind.rparen) {
      throw const MathDomainException('Syntax Error: missing closing ")"');
    }
    pos++;
  }
}

/// Public entry point for the tokenizer + AST evaluator (spec §3.1).
class ExpressionEngine {
  ExpressionEngine._();

  /// Parses and evaluates [expression] as a complex number.
  static ComplexNumber evaluateComplex(
    String expression, {
    EvalContext context = const EvalContext(),
  }) {
    final node = _Parser(_tokenizeExpression(expression)).parse();
    return node.eval(context);
  }

  /// Parses and evaluates [expression], requiring a real result.
  /// Throws [MathDomainException] when the result has a significant
  /// imaginary part.
  static double evaluate(
    String expression, {
    EvalContext context = const EvalContext(),
  }) {
    final result = evaluateComplex(expression, context: context);
    final tolerance = 1e-9 * math.max(1.0, result.abs);
    if (result.im.abs() > tolerance) {
      throw MathDomainException(
        'Complex result (${result.toRectString()}); use Complex mode',
      );
    }
    // Normalize −0 to 0 for display.
    return result.re == 0 ? 0 : result.re;
  }

  /// Evaluates [expression] with variable `x` bound to [x] (graph mode).
  static double evaluateAt(
    String expression,
    double x, {
    AngleUnit angleUnit = AngleUnit.deg,
    double ans = 0,
    Map<String, double> memory = const <String, double>{},
  }) => evaluate(
    expression,
    context: EvalContext(angleUnit: angleUnit, ans: ans, memory: memory, x: x),
  );
}

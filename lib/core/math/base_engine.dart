import 'angle_unit.dart';

/// Radix for Base-In (programmer) mode (CALC_PRO_SPEC.md §3.4).
enum Radix {
  dec(10, 'DEC'),
  bin(2, 'BIN'),
  oct(8, 'OCT'),
  hex(16, 'HEX');

  const Radix(this.value, this.label);
  final int value;
  final String label;

  Radix next() => switch (this) {
    Radix.dec => Radix.bin,
    Radix.bin => Radix.oct,
    Radix.oct => Radix.hex,
    Radix.hex => Radix.dec,
  };
}

/// Signed 64-bit integer arithmetic with bitwise operations (§3.4).
class BaseEngine {
  BaseEngine._();

  static int parseInteger(String text, Radix radix) {
    final trimmed = text.trim();
    final value = int.tryParse(trimmed, radix: radix.value);
    if (value == null) {
      throw MathDomainException('Invalid digit for ${radix.label}: "$text"');
    }
    return value;
  }

  static String formatInteger(int value, Radix radix) {
    if (radix == Radix.dec) return value.toString();
    if (value < 0) {
      // 64-bit two's-complement bit pattern (spec §3.4).
      return value.toUnsigned(64).toRadixString(radix.value).toUpperCase();
    }
    return value.toRadixString(radix.value).toUpperCase();
  }

  /// Simultaneous live conversions for all four bases (spec §2.2-D).
  static Map<Radix, String> convertAll(int value) => {
    for (final r in Radix.values) r: formatInteger(value, r),
  };

  static int bitAnd(int a, int b) => a & b;
  static int bitOr(int a, int b) => a | b;
  static int bitXor(int a, int b) => a ^ b;
  static int bitNot(int a) => ~a;
  static int shiftLeft(int a, int n) => a << n;
  static int shiftRight(int a, int n) => a >> n;

  /// Evaluates a base-N integer expression in [radix].
  /// Supports + - * / %, &, |, ^ (XOR), ~, <<, >> and the word forms
  /// AND OR XOR NOT SHL SHR. Literals are read in [radix] unless they
  /// carry a 0x / 0b / 0o prefix.
  static int evaluate(String expression, Radix radix) {
    final parser = _BaseParser(_tokenizeBase(expression, radix), radix);
    return parser.parseAll();
  }
}

enum _BaseKind { number, op, lparen, rparen }

class _BaseToken {
  const _BaseToken(this.kind, this.text, [this.value = 0]);
  final _BaseKind kind;
  final String text;
  final int value;
}

bool _isDigitFor(String c, int radix) {
  final code = c.codeUnitAt(0);
  int digit;
  if (code >= 48 && code <= 57) {
    digit = code - 48;
  } else if (code >= 97 && code <= 102) {
    digit = code - 97 + 10;
  } else if (code >= 65 && code <= 70) {
    digit = code - 65 + 10;
  } else {
    return false;
  }
  return digit < radix;
}

List<_BaseToken> _tokenizeBase(String input, Radix radix) {
  final tokens = <_BaseToken>[];
  var i = 0;
  final s = input;
  while (i < s.length) {
    final c = s[i];
    if (c == ' ' || c == '\t') {
      i++;
      continue;
    }
    // Prefixed literal: 0x…, 0b…, 0o…
    if (c == '0' &&
        i + 1 < s.length &&
        (s[i + 1] == 'x' ||
            s[i + 1] == 'X' ||
            s[i + 1] == 'b' ||
            s[i + 1] == 'B' ||
            s[i + 1] == 'o' ||
            s[i + 1] == 'O')) {
      final r = switch (s[i + 1].toLowerCase()) {
        'x' => 16,
        'b' => 2,
        _ => 8,
      };
      i += 2;
      final start = i;
      while (i < s.length && _isDigitFor(s[i], r)) {
        i++;
      }
      final text = s.substring(start, i);
      if (text.isEmpty) {
        throw const MathDomainException('Syntax Error: invalid literal');
      }
      tokens.add(_BaseToken(_BaseKind.number, text, int.parse(text, radix: r)));
      continue;
    }
    // In HEX, word operators (AND/OR/XOR/NOT/SHL/SHR) must win over
    // hex-letter literals such as the leading 'A' of 'AND'.
    if (radix == Radix.hex &&
        ((c.compareTo('a') >= 0 && c.compareTo('z') <= 0) ||
            (c.compareTo('A') >= 0 && c.compareTo('Z') <= 0))) {
      var j = i;
      while (j < s.length &&
          ((s[j].compareTo('a') >= 0 && s[j].compareTo('z') <= 0) ||
              (s[j].compareTo('A') >= 0 && s[j].compareTo('Z') <= 0))) {
        j++;
      }
      final word = s.substring(i, j).toUpperCase();
      if (const {'AND', 'OR', 'XOR', 'NOT', 'SHL', 'SHR'}.contains(word)) {
        tokens.add(_BaseToken(_BaseKind.op, word));
        i = j;
        continue;
      }
    }
    if (_isDigitFor(c, radix.value) ||
        (radix == Radix.hex &&
            ((c.compareTo('a') >= 0 && c.compareTo('f') <= 0) ||
                (c.compareTo('A') >= 0 && c.compareTo('F') <= 0)))) {
      final start = i;
      while (i < s.length && _isDigitFor(s[i], radix.value)) {
        i++;
      }
      final text = s.substring(start, i);
      tokens.add(
        _BaseToken(_BaseKind.number, text, int.parse(text, radix: radix.value)),
      );
      continue;
    }
    if (c == '(') {
      tokens.add(const _BaseToken(_BaseKind.lparen, '('));
      i++;
      continue;
    }
    if (c == ')') {
      tokens.add(const _BaseToken(_BaseKind.rparen, ')'));
      i++;
      continue;
    }
    if (c == '+' ||
        c == '-' ||
        c == '*' ||
        c == '/' ||
        c == '%' ||
        c == '&' ||
        c == '|' ||
        c == '^' ||
        c == '~') {
      final op = switch (c) {
        '&' => 'AND',
        '|' => 'OR',
        '^' => 'XOR',
        '~' => 'NOT',
        _ => c,
      };
      tokens.add(_BaseToken(_BaseKind.op, op));
      i++;
      continue;
    }
    if (c == '<' && i + 1 < s.length && s[i + 1] == '<') {
      tokens.add(const _BaseToken(_BaseKind.op, 'SHL'));
      i += 2;
      continue;
    }
    if (c == '>' && i + 1 < s.length && s[i + 1] == '>') {
      tokens.add(const _BaseToken(_BaseKind.op, 'SHR'));
      i += 2;
      continue;
    }
    if ((c.compareTo('a') >= 0 && c.compareTo('z') <= 0) ||
        (c.compareTo('A') >= 0 && c.compareTo('Z') <= 0)) {
      final start = i;
      while (i < s.length &&
          ((s[i].compareTo('a') >= 0 && s[i].compareTo('z') <= 0) ||
              (s[i].compareTo('A') >= 0 && s[i].compareTo('Z') <= 0))) {
        i++;
      }
      final word = s.substring(start, i).toUpperCase();
      if (const {'AND', 'OR', 'XOR', 'NOT', 'SHL', 'SHR'}.contains(word)) {
        tokens.add(_BaseToken(_BaseKind.op, word));
        continue;
      }
      throw MathDomainException('Invalid digit for ${radix.label}: "$word"');
    }
    throw MathDomainException('Syntax Error: unexpected character "$c"');
  }
  return tokens;
}

class _BaseParser {
  _BaseParser(this.tokens, this.radix);
  final List<_BaseToken> tokens;
  final Radix radix;
  int pos = 0;

  _BaseToken? get _peek => pos < tokens.length ? tokens[pos] : null;

  bool _peekOp(String op) {
    final t = _peek;
    return t != null && t.kind == _BaseKind.op && t.text == op;
  }

  int parseAll() {
    if (tokens.isEmpty) {
      throw const MathDomainException('Syntax Error: empty expression');
    }
    final value = _parseOr();
    if (pos != tokens.length) {
      throw MathDomainException(
        'Syntax Error: unexpected token "${_peek!.text}"',
      );
    }
    return value;
  }

  int _parseOr() {
    var left = _parseXor();
    while (_peekOp('OR')) {
      pos++;
      left = BaseEngine.bitOr(left, _parseXor());
    }
    return left;
  }

  int _parseXor() {
    var left = _parseAnd();
    while (_peekOp('XOR')) {
      pos++;
      left = BaseEngine.bitXor(left, _parseAnd());
    }
    return left;
  }

  int _parseAnd() {
    var left = _parseShift();
    while (_peekOp('AND')) {
      pos++;
      left = BaseEngine.bitAnd(left, _parseShift());
    }
    return left;
  }

  int _parseShift() {
    var left = _parseAdd();
    while (_peekOp('SHL') || _peekOp('SHR')) {
      final op = tokens[pos++].text;
      final right = _parseAdd();
      left = op == 'SHL'
          ? BaseEngine.shiftLeft(left, right)
          : BaseEngine.shiftRight(left, right);
    }
    return left;
  }

  int _parseAdd() {
    var left = _parseMul();
    while (_peekOp('+') || _peekOp('-')) {
      final op = tokens[pos++].text;
      final right = _parseMul();
      left = op == '+' ? left + right : left - right;
    }
    return left;
  }

  int _parseMul() {
    var left = _parseUnary();
    while (_peekOp('*') || _peekOp('/') || _peekOp('%')) {
      final op = tokens[pos++].text;
      final right = _parseUnary();
      if (op == '*') {
        left = left * right;
      } else {
        if (right == 0) {
          throw const MathDomainException('Math Error: Division by zero');
        }
        left = op == '/' ? left ~/ right : left.remainder(right);
      }
    }
    return left;
  }

  int _parseUnary() {
    if (_peekOp('NOT')) {
      pos++;
      return BaseEngine.bitNot(_parseUnary());
    }
    if (_peekOp('-')) {
      pos++;
      return -_parseUnary();
    }
    if (_peekOp('+')) {
      pos++;
      return _parseUnary();
    }
    return _parsePrimary();
  }

  int _parsePrimary() {
    final t = _peek;
    if (t == null) {
      throw const MathDomainException('Syntax Error: unexpected end');
    }
    if (t.kind == _BaseKind.number) {
      pos++;
      return t.value;
    }
    if (t.kind == _BaseKind.lparen) {
      pos++;
      final value = _parseOr();
      final close = _peek;
      if (close == null || close.kind != _BaseKind.rparen) {
        throw const MathDomainException('Syntax Error: missing closing ")"');
      }
      pos++;
      return value;
    }
    throw MathDomainException('Syntax Error: unexpected token "${t.text}"');
  }
}

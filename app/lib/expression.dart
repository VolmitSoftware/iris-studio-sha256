import 'dart:math' as math;

/// The two horizontal arguments of an Iris 2D expression are x and y.
/// Compile arithmetic only. Engine streams and custom functions are sampled
/// by Iris when the standalone preview needs a runtime.
typedef Sample = double Function(double x, double y);

const expressionTemplates = {
  'Rings': '0.5 + sin(sqrt(x*x + y*y) / 16) * 0.5',
  'Ripples': '0.5 + sin(x/25) * cos(y/20) * 0.5',
  'Ridges': 'abs(sin(x/37 + cos(y/42)))',
  'Terraces': 'floor((1 + sin(x/48) * cos(y/48)) * 5) / 10',
  'Island': 'max(0, 1 - sqrt(x*x + y*y) / 195)',
};

class Formula {
  final String source;
  final Map<String, Sample> variables;
  int _offset = 0;
  String _token = '';
  static final _lexeme = RegExp(
    r'(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?|[a-zA-Z][a-zA-Z0-9_]*|!=|<=|>=|\*\*|&&|\|\||\S',
  );
  static const _precedence = {
    '||': 1,
    '&&': 1,
    '=': 2,
    '!=': 2,
    '>': 2,
    '<': 2,
    '>=': 2,
    '<=': 2,
    '+': 3,
    '-': 3,
    '*': 4,
    '/': 4,
    '%': 4,
    '^': 5,
    '**': 5,
  };
  Formula(this.source, [this.variables = const {}]);

  Sample parse() {
    _offset = 0;
    if (source.length > 4096) {
      throw const FormatException('Use Iris to sample long expressions.');
    }
    _next();
    final value = _read(1, 0);
    if (_token.isNotEmpty) {
      throw FormatException('Unexpected $_token near column $_offset.');
    }
    return value;
  }

  void _next() {
    final m = _lexeme.allMatches(source, _offset).firstOrNull;
    _token = m?[0] ?? '';
    _offset = m?.end ?? source.length;
  }

  bool _take(String token) {
    if (_token != token) return false;
    _next();
    return true;
  }

  void _expect(String expected) {
    if (!_take(expected)) {
      throw FormatException('Expected $expected near column $_offset.');
    }
  }

  Sample _read(int min, int depth) {
    if (depth > 60) {
      throw const FormatException(
        'Use Iris to sample deeply nested expressions.',
      );
    }
    var result = _atom(depth + 1);
    while ((_precedence[_token] ?? 0) >= min) {
      final op = _token;
      _next();
      final a = result, b = _read(_precedence[op]! + 1, depth + 1);
      result = switch (op) {
        '+' => (x, y) => a(x, y) + b(x, y),
        '-' => (x, y) => a(x, y) - b(x, y),
        '*' => (x, y) => a(x, y) * b(x, y),
        '/' => (x, y) => a(x, y) / b(x, y),
        '%' => (x, y) => a(x, y).remainder(b(x, y)),
        '^' || '**' => (x, y) => math.pow(a(x, y), b(x, y)).toDouble(),
        '>' => (x, y) => a(x, y) > b(x, y) ? 1 : 0,
        '<' => (x, y) => a(x, y) < b(x, y) ? 1 : 0,
        '>=' => (x, y) => a(x, y) >= b(x, y) ? 1 : 0,
        '<=' => (x, y) => a(x, y) <= b(x, y) ? 1 : 0,
        '=' => (x, y) => a(x, y) == b(x, y) ? 1 : 0,
        '!=' => (x, y) => a(x, y) != b(x, y) ? 1 : 0,
        '&&' => (x, y) => a(x, y) != 0 && b(x, y) != 0 ? 1 : 0,
        _ => (x, y) => a(x, y) != 0 || b(x, y) != 0 ? 1 : 0,
      };
    }
    return result;
  }

  Sample _atom(int depth) {
    final name = _token;
    if (name.isEmpty) {
      throw const FormatException('An expression needs a value.');
    }
    _next();
    final literal = double.tryParse(name);
    if (literal != null) return (_, _) => literal;
    if (name == '(' || name == '|') {
      final a = _read(1, depth);
      _expect(name == '(' ? ')' : '|');
      return name == '(' ? a : (x, y) => a(x, y).abs();
    }
    if (name == '+' || name == '-') {
      final a = _read(6, depth);
      return name == '+' ? a : (x, y) => -a(x, y);
    }
    if (!_take('(')) {
      return switch (name) {
        'x' => (x, _) => x,
        'y' => (_, y) => y,
        'z' => (_, _) => -1,
        'pi' => (_, _) => math.pi,
        'euler' => (_, _) => math.e,
        _ =>
          variables[name] ?? (throw FormatException('Unknown variable $name.')),
      };
    }
    final a = _read(1, depth);
    if (_take(',')) {
      final b = _read(1, depth);
      if (name == 'if') {
        _expect(',');
        final c = _read(1, depth);
        _expect(')');
        return (x, y) => a(x, y) != 0 ? b(x, y) : c(x, y);
      }
      _expect(')');
      return switch (name) {
        'min' => (x, y) => math.min(a(x, y), b(x, y)),
        'max' => (x, y) => math.max(a(x, y), b(x, y)),
        'pow' => (x, y) => math.pow(a(x, y), b(x, y)).toDouble(),
        'atan2' => (x, y) => math.atan2(a(x, y), b(x, y)),
        'sigmoid' => (x, y) => 1 / math.exp(-a(x, y) * b(x, y)),
        _ => throw FormatException(
          'Use Iris to sample $name with two arguments.',
        ),
      };
    }
    _expect(')');
    final double Function(double) f = switch (name) {
      'sin' => math.sin,
      'cos' => math.cos,
      'tan' => math.tan,
      'asin' => math.asin,
      'acos' => math.acos,
      'atan' => math.atan,
      'sinh' => (n) => (math.exp(n) - math.exp(-n)) / 2,
      'cosh' => (n) => (math.exp(n) + math.exp(-n)) / 2,
      'tanh' => (n) => 2 / (1 + math.exp(-2 * n)) - 1,
      'sqrt' => math.sqrt,
      'abs' => (n) => n.abs(),
      'sign' => (n) => n.sign,
      'floor' => (n) => n.floorToDouble(),
      'ceil' => (n) => n.ceilToDouble(),
      'round' => (n) => (n + .5).floorToDouble(),
      'rad' => (n) => n * math.pi / 180,
      'deg' => (n) => n * 180 / math.pi,
      'ln' => math.log,
      'log' => (n) => math.log(n) / math.ln10,
      'exp' => math.exp,
      _ => throw FormatException('Use Iris to sample $name with one argument.'),
    };
    return (x, y) => f(a(x, y));
  }
}

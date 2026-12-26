/// JavaScript semantics needed to port the web logic exactly.
library;

typedef Json = Map<String, dynamic>;

bool truthy(Object? v) =>
    !(v == null || v == false || v == '' || (v is num && (v == 0 || v.isNaN)));

/// `String(v)`.
String jsStr(Object? v) {
  if (v == null) return 'null';
  if (v is String) return v;
  if (v is double) {
    if (v.isNaN) return 'NaN';
    if (v.isInfinite) return v > 0 ? 'Infinity' : '-Infinity';
    if (v == v.truncateToDouble() && v.abs() < 1e21) return v.toStringAsFixed(0);
    return v.toString();
  }
  if (v is List) return v.map((e) => e == null ? '' : jsStr(e)).join(',');
  if (v is Map) return '[object Object]';
  return v.toString();
}

/// `${obj.key}` inside a template string (a missing key prints "undefined").
String tpl(Map m, String key) => m.containsKey(key) ? jsStr(m[key]) : 'undefined';

/// `String(v || '')`.
String str(Object? v) => truthy(v) ? jsStr(v) : '';

final _intRe = RegExp(r'^[+-]?\d+');
final _floatRe = RegExp(r'^[+-]?(Infinity|(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?)');
final _fullRe = RegExp(r'^[+-]?(Infinity|(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?)$');

/// `parseInt(v)`, null for NaN.
int? parseIntJs(Object? v) {
  if (v is int) return v;
  final m = _intRe.stringMatch(jsStr(v).trimLeft());
  if (m == null) return null;
  return int.tryParse(m) ?? double.parse(m).toInt();
}

/// `parseInt(v) || 0`.
int intOf(Object? v) => parseIntJs(v) ?? 0;

double _parse(String s) {
  if (s.endsWith('Infinity')) {
    return s.startsWith('-') ? double.negativeInfinity : double.infinity;
  }
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  s = s.replaceFirst('.e', 'e').replaceFirst('.E', 'E');
  if (s.startsWith('+')) s = s.substring(1);
  if (s.startsWith('.')) s = '0$s';
  if (s.startsWith('-.')) s = '-0${s.substring(1)}';
  return double.parse(s);
}

/// `parseFloat(v)`, NaN when not a number.
double parseFloatJs(Object? v) {
  if (v is num) return v.toDouble();
  final m = _floatRe.stringMatch(jsStr(v).trimLeft());
  return m == null ? double.nan : _parse(m);
}

/// `parseFloat(v) || 0`.
double floatOf(Object? v) {
  final d = parseFloatJs(v);
  return d.isNaN ? 0 : d;
}

/// `Number(v)` (null is 0; use [numberAt] where a missing key matters).
double numberOf(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String || v is List) {
    final s = jsStr(v).trim();
    if (s.isEmpty) return 0;
    return _fullRe.hasMatch(s) ? _parse(s) : double.nan;
  }
  return double.nan;
}

double numberAt(Map m, String key) =>
    m.containsKey(key) ? numberOf(m[key]) : double.nan;

/// `Number(v) || 0`.
double num0(Object? v) {
  final d = numberOf(v);
  return d.isNaN ? 0 : d;
}

/// `Math.round(x)`.
int jsRound(num x) => x.isFinite ? (x + 0.5).floor() : 0;

/// Integral doubles become ints so ids and counts print the same way as on the web.
num tidy(num v) =>
    (v.isFinite && v == v.truncateToDouble() && v.abs() < 9e15) ? v.toInt() : v;

/// `n.toLocaleString('en-US', {maximumFractionDigits: 2})` of `Number(n) || 0`.
String fmtNum(Object? n) {
  var x = numberOf(n);
  if (x.isNaN || x == 0) return '0';
  final neg = x < 0;
  x = x.abs();
  final sign = neg ? '-' : '';
  if (x.isInfinite) return '$sign∞';
  String whole;
  var frac = '';
  if (x >= 1e21) {
    whole = BigInt.from(x).toString();
  } else if (x < 0.001) {
    whole = '0';
  } else {
    final parts = x.toString().split('.');
    whole = parts[0];
    frac = parts.length > 1 ? parts[1] : '';
    if (frac.length > 2) {
      var digits = BigInt.parse(whole + frac.substring(0, 2));
      if (frac.codeUnitAt(2) >= 0x35) digits += BigInt.one;
      final s = digits.toString().padLeft(3, '0');
      whole = s.substring(0, s.length - 2);
      frac = s.substring(s.length - 2);
    }
    frac = frac.replaceFirst(RegExp(r'0+$'), '');
  }
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
    b.write(whole[i]);
  }
  return '$sign$b${frac.isEmpty ? '' : '.$frac'}';
}

/// Array.prototype.sort is stable in JS; Dart's List.sort is not.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) cmp) {
  final src = items.toList();
  final idx = List<int>.generate(src.length, (i) => i);
  idx.sort((a, b) {
    final c = cmp(src[a], src[b]);
    return c != 0 ? c : a - b;
  });
  return [for (final i in idx) src[i]];
}

// Port of data.js barcode helpers (cleaning, GTIN check digit, GS1, matching).
import 'js.dart';

String cleanBarcode(Object? v) {
  final s = str(v).replaceAll(RegExp(r'[^0-9A-Za-z\-]'), '');
  return s.length > 40 ? s.substring(0, 40) : s;
}

bool gtinOk(String s) {
  if (!RegExp(r'^\d+$').hasMatch(s) || ![8, 12, 13, 14].contains(s.length)) return false;
  var sum = 0;
  for (var i = 0; i < s.length - 1; i++) {
    final d = s.codeUnitAt(s.length - 2 - i) - 48;
    sum += d * (i % 2 == 0 ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == s.codeUnitAt(s.length - 1) - 48;
}

String gs1Exp(Object? v) {
  final m = RegExp(r'^(\d{2})(\d{2})').firstMatch(str(v));
  if (m == null) return '';
  final month = int.parse(m.group(2)!);
  return month >= 1 && month <= 12 ? '20${m.group(1)}-${m.group(2)}' : '';
}

String _clip(String s, int start, int len) {
  if (start >= s.length) return '';
  return s.substring(start, start + len > s.length ? s.length : start + len);
}

/// {gtin, batch, exp, serial} or null when [raw] is not GS1.
Json? parseGS1(Object? raw) {
  final s = str(raw).replaceFirst(RegExp(r'^\]d2|^\]C1|^\]Q3'), '');
  if (s.contains('(')) {
    final m = <String, String>{};
    for (final x in RegExp(r'\((\d{2,4})\)([^(]*)').allMatches(s)) {
      m[x.group(1)!] = x.group(2)!.replaceAll(RegExp(r'[\x00-\x1f]'), '');
    }
    final g = m['01'] ?? '';
    if (g.isEmpty) return null;
    return {'gtin': _clip(g, 0, 14), 'batch': m['10'] ?? '', 'exp': gs1Exp(m['17']), 'serial': m['21'] ?? ''};
  }
  if (!RegExp(r'^01\d{14}').hasMatch(s)) return null;
  final out = <String, dynamic>{'gtin': s.substring(2, 16), 'batch': '', 'exp': '', 'serial': ''};
  var i = 16;
  const fixed = {'11': 6, '12': 6, '13': 6, '15': 6, '16': 6, '17': 6, '20': 2};
  while (i < s.length) {
    final ai = _clip(s, i, 2);
    if (ai == '10' || ai == '21') {
      var j = i + 2;
      while (j < s.length && s[j] != '\x1d') {
        j++;
      }
      final v = i + 2 <= j ? s.substring(i + 2, j) : '';
      out[ai == '10' ? 'batch' : 'serial'] = v;
      i = j + 1;
    } else if (fixed.containsKey(ai)) {
      if (ai == '17') out['exp'] = gs1Exp(_clip(s, i + 2, 6));
      i += 2 + fixed[ai]!;
    } else {
      break;
    }
  }
  return out;
}

/// Match keys: full text, GTIN and the number core (EAN-13 / GTIN-14 differences).
Set<String> barcodeKeys(Object? code) {
  final keys = <String>{};
  final c = cleanBarcode(code);
  if (c.isEmpty) return keys;
  keys.add(c);
  final g = parseGS1(c);
  final d = g != null ? g['gtin'] as String : (RegExp(r'^\d{8,14}$').hasMatch(c) ? c : '');
  if (g != null) keys.add(g['gtin'] as String);
  var core = '';
  if (d.length == 14) {
    core = d.substring(1, 13);
  } else if (d.length == 13) {
    core = d.substring(0, 12);
  } else if (d.length == 12) {
    core = '0${d.substring(0, 11)}';
  }
  if (core.isNotEmpty) keys.add('core:$core');
  return keys;
}

List<String> barcodesOf(Map p) {
  final out = <String>[];
  for (final b in [p['barcode'], if (p['barcodes'] is List) ...(p['barcodes'] as List)]) {
    final c = cleanBarcode(b);
    if (c.isNotEmpty && !out.contains(c)) out.add(c);
  }
  return out;
}

/// Precomputed key -> product, first product in list order wins (same as `find`).
class BarcodeIndex {
  BarcodeIndex(List<Json> products) {
    for (var i = 0; i < products.length; i++) {
      for (final b in barcodesOf(products[i])) {
        for (final k in barcodeKeys(b)) {
          _map.putIfAbsent(k, () => (i, products[i]));
        }
      }
    }
  }
  final _map = <String, (int, Json)>{};

  Json? find(Object? code) {
    (int, Json)? best;
    for (final k in barcodeKeys(code)) {
      final hit = _map[k];
      if (hit != null && (best == null || hit.$1 < best.$1)) best = hit;
    }
    return best?.$2;
  }
}

/// data.js bcAccept: GS1 or a valid check digit passes at once; anything else
/// needs two identical reads within 1.5 s.
class BarcodeAcceptor {
  String _pending = '';
  int _pendingAt = 0;

  bool accept(String code, Object? gs1, int nowMs) {
    if (gs1 != null || gtinOk(code)) return true;
    if (_pending == code && nowMs - _pendingAt < 1500) {
      _pending = '';
      return true;
    }
    _pending = code;
    _pendingAt = nowMs;
    return false;
  }
}

/// labels.js lblEanCheck: the 13th digit of an EAN-13.
int ean13Check(String d12) {
  var s = 0;
  for (var i = 0; i < 12; i++) {
    s += int.parse(d12[i]) * (i.isOdd ? 3 : 1);
  }
  return (10 - s % 10) % 10;
}

/// labels.js lblNextCode: the next internal EAN-13 (it starts with 2) after
/// [last] and after every internal code of [products], skipping a [taken] one.
({String code, int seq}) nextInternalCode(int last, Iterable<Map> products, bool Function(String) taken) {
  var seq = last;
  final internal = RegExp(r'^2\d{12}$');
  for (final p in products) {
    for (final b in barcodesOf(p)) {
      if (!internal.hasMatch(b)) continue;
      final n = int.parse(b.substring(1, 12));
      if (n > seq) seq = n;
    }
  }
  while (true) {
    seq++;
    final d = '2${'$seq'.padLeft(11, '0')}';
    final code = '$d${ean13Check(d)}';
    if (!taken(code)) return (code: code, seq: seq);
  }
}

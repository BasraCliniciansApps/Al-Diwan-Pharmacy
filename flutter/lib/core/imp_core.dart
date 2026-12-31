// Port of impcore.js (ImpCore: the supplier-invoice import core — the text of
// a photographed or PDF invoice is grouped into lines, each line is read by
// arithmetic (qty × price = value, in any column order), then matched to the
// stock), with the parts of fuzzy.js it uses (norm, fold, osa, tol), and the
// end of impui.js (apply(): the reviewed rows into the purchase draft) as a
// pure function. Same behaviour, edge cases and numbers as the web
// (test/imp_core_test.dart, golden from tool/gen_imp_golden.js).
//
// Shapes are the web's, as maps, so the results compare as JSON:
//   word:   {t, l, r, t0, b}           (+ cy once grouped)
//   row:    {raw, qty, price, value, bonus, expiry, pack, uncertain, y} (+ sug)
//   result: {n, raw, qty, price, value, bonus, expiry, pack, unc, sug, key,
//            state, pid, alts, note} (+ mem)
//   product: {id, name, brand, costPrice, arch}
import 'dart:collection';
import 'dart:math' as math;

import 'js.dart';

// ---------------------------------------------------------------- fuzzy.js

/// String.prototype.normalize('NFD') reduced to what [fuzzyNorm] can see: only
/// the characters whose decomposition changes norm's result (the rest either
/// stay or become a space either way). Generated from node's NFD.
const Map<int, String> _nfd = {
  0xe0: 'a\u{300}', 0xe1: 'a\u{301}', 0xe2: 'a\u{302}', 0xe3: 'a\u{303}', 0xe4: 'a\u{308}', 0xe5: 'a\u{30a}',
  0xe7: 'c\u{327}', 0xe8: 'e\u{300}', 0xe9: 'e\u{301}', 0xea: 'e\u{302}', 0xeb: 'e\u{308}', 0xec: 'i\u{300}',
  0xed: 'i\u{301}', 0xee: 'i\u{302}', 0xef: 'i\u{308}', 0xf1: 'n\u{303}', 0xf2: 'o\u{300}', 0xf3: 'o\u{301}',
  0xf4: 'o\u{302}', 0xf5: 'o\u{303}', 0xf6: 'o\u{308}', 0xf9: 'u\u{300}', 0xfa: 'u\u{301}', 0xfb: 'u\u{302}',
  0xfc: 'u\u{308}', 0xfd: 'y\u{301}', 0xff: 'y\u{308}', 0x101: 'a\u{304}', 0x103: 'a\u{306}', 0x105: 'a\u{328}',
  0x107: 'c\u{301}', 0x109: 'c\u{302}', 0x10b: 'c\u{307}', 0x10d: 'c\u{30c}', 0x10f: 'd\u{30c}', 0x113: 'e\u{304}',
  0x115: 'e\u{306}', 0x117: 'e\u{307}', 0x119: 'e\u{328}', 0x11b: 'e\u{30c}', 0x11d: 'g\u{302}', 0x11f: 'g\u{306}',
  0x121: 'g\u{307}', 0x123: 'g\u{327}', 0x125: 'h\u{302}', 0x129: 'i\u{303}', 0x12b: 'i\u{304}', 0x12d: 'i\u{306}',
  0x12f: 'i\u{328}', 0x135: 'j\u{302}', 0x137: 'k\u{327}', 0x13a: 'l\u{301}', 0x13c: 'l\u{327}', 0x13e: 'l\u{30c}',
  0x144: 'n\u{301}', 0x146: 'n\u{327}', 0x148: 'n\u{30c}', 0x14d: 'o\u{304}', 0x14f: 'o\u{306}', 0x151: 'o\u{30b}',
  0x155: 'r\u{301}', 0x157: 'r\u{327}', 0x159: 'r\u{30c}', 0x15b: 's\u{301}', 0x15d: 's\u{302}', 0x15f: 's\u{327}',
  0x161: 's\u{30c}', 0x163: 't\u{327}', 0x165: 't\u{30c}', 0x169: 'u\u{303}', 0x16b: 'u\u{304}', 0x16d: 'u\u{306}',
  0x16f: 'u\u{30a}', 0x171: 'u\u{30b}', 0x173: 'u\u{328}', 0x175: 'w\u{302}', 0x177: 'y\u{302}', 0x17a: 'z\u{301}',
  0x17c: 'z\u{307}', 0x17e: 'z\u{30c}', 0x1a1: 'o\u{31b}', 0x1b0: 'u\u{31b}', 0x1ce: 'a\u{30c}', 0x1d0: 'i\u{30c}',
  0x1d2: 'o\u{30c}', 0x1d4: 'u\u{30c}', 0x1d6: 'u\u{308}\u{304}', 0x1d8: 'u\u{308}\u{301}', 0x1da: 'u\u{308}\u{30c}',
  0x1dc: 'u\u{308}\u{300}', 0x1df: 'a\u{308}\u{304}', 0x1e1: 'a\u{307}\u{304}', 0x1e7: 'g\u{30c}', 0x1e9: 'k\u{30c}',
  0x1eb: 'o\u{328}', 0x1ed: 'o\u{328}\u{304}', 0x1f0: 'j\u{30c}', 0x1f5: 'g\u{301}', 0x1f9: 'n\u{300}',
  0x1fb: 'a\u{30a}\u{301}', 0x201: 'a\u{30f}', 0x203: 'a\u{311}', 0x205: 'e\u{30f}', 0x207: 'e\u{311}',
  0x209: 'i\u{30f}', 0x20b: 'i\u{311}', 0x20d: 'o\u{30f}', 0x20f: 'o\u{311}', 0x211: 'r\u{30f}', 0x213: 'r\u{311}',
  0x215: 'u\u{30f}', 0x217: 'u\u{311}', 0x219: 's\u{326}', 0x21b: 't\u{326}', 0x21f: 'h\u{30c}', 0x227: 'a\u{307}',
  0x229: 'e\u{327}', 0x22b: 'o\u{308}\u{304}', 0x22d: 'o\u{303}\u{304}', 0x22f: 'o\u{307}', 0x231: 'o\u{307}\u{304}',
  0x233: 'y\u{304}', 0x622: '\u{627}\u{653}', 0x623: '\u{627}\u{654}', 0x624: '\u{648}\u{654}',
  0x625: '\u{627}\u{655}', 0x626: '\u{64a}\u{654}', 0x6c0: '\u{6d5}\u{654}', 0x6c2: '\u{6c1}\u{654}',
  0x6d3: '\u{6d2}\u{654}', 0x1e01: 'a\u{325}', 0x1e03: 'b\u{307}', 0x1e05: 'b\u{323}', 0x1e07: 'b\u{331}',
  0x1e09: 'c\u{327}\u{301}', 0x1e0b: 'd\u{307}', 0x1e0d: 'd\u{323}', 0x1e0f: 'd\u{331}', 0x1e11: 'd\u{327}',
  0x1e13: 'd\u{32d}', 0x1e15: 'e\u{304}\u{300}', 0x1e17: 'e\u{304}\u{301}', 0x1e19: 'e\u{32d}', 0x1e1b: 'e\u{330}',
  0x1e1d: 'e\u{327}\u{306}', 0x1e1f: 'f\u{307}', 0x1e21: 'g\u{304}', 0x1e23: 'h\u{307}', 0x1e25: 'h\u{323}',
  0x1e27: 'h\u{308}', 0x1e29: 'h\u{327}', 0x1e2b: 'h\u{32e}', 0x1e2d: 'i\u{330}', 0x1e2f: 'i\u{308}\u{301}',
  0x1e31: 'k\u{301}', 0x1e33: 'k\u{323}', 0x1e35: 'k\u{331}', 0x1e37: 'l\u{323}', 0x1e39: 'l\u{323}\u{304}',
  0x1e3b: 'l\u{331}', 0x1e3d: 'l\u{32d}', 0x1e3f: 'm\u{301}', 0x1e41: 'm\u{307}', 0x1e43: 'm\u{323}',
  0x1e45: 'n\u{307}', 0x1e47: 'n\u{323}', 0x1e49: 'n\u{331}', 0x1e4b: 'n\u{32d}', 0x1e4d: 'o\u{303}\u{301}',
  0x1e4f: 'o\u{303}\u{308}', 0x1e51: 'o\u{304}\u{300}', 0x1e53: 'o\u{304}\u{301}', 0x1e55: 'p\u{301}',
  0x1e57: 'p\u{307}', 0x1e59: 'r\u{307}', 0x1e5b: 'r\u{323}', 0x1e5d: 'r\u{323}\u{304}', 0x1e5f: 'r\u{331}',
  0x1e61: 's\u{307}', 0x1e63: 's\u{323}', 0x1e65: 's\u{301}\u{307}', 0x1e67: 's\u{30c}\u{307}',
  0x1e69: 's\u{323}\u{307}', 0x1e6b: 't\u{307}', 0x1e6d: 't\u{323}', 0x1e6f: 't\u{331}', 0x1e71: 't\u{32d}',
  0x1e73: 'u\u{324}', 0x1e75: 'u\u{330}', 0x1e77: 'u\u{32d}', 0x1e79: 'u\u{303}\u{301}', 0x1e7b: 'u\u{304}\u{308}',
  0x1e7d: 'v\u{303}', 0x1e7f: 'v\u{323}', 0x1e81: 'w\u{300}', 0x1e83: 'w\u{301}', 0x1e85: 'w\u{308}',
  0x1e87: 'w\u{307}', 0x1e89: 'w\u{323}', 0x1e8b: 'x\u{307}', 0x1e8d: 'x\u{308}', 0x1e8f: 'y\u{307}',
  0x1e91: 'z\u{302}', 0x1e93: 'z\u{323}', 0x1e95: 'z\u{331}', 0x1e96: 'h\u{331}', 0x1e97: 't\u{308}',
  0x1e98: 'w\u{30a}', 0x1e99: 'y\u{30a}', 0x1ea1: 'a\u{323}', 0x1ea3: 'a\u{309}', 0x1ea5: 'a\u{302}\u{301}',
  0x1ea7: 'a\u{302}\u{300}', 0x1ea9: 'a\u{302}\u{309}', 0x1eab: 'a\u{302}\u{303}', 0x1ead: 'a\u{323}\u{302}',
  0x1eaf: 'a\u{306}\u{301}', 0x1eb1: 'a\u{306}\u{300}', 0x1eb3: 'a\u{306}\u{309}', 0x1eb5: 'a\u{306}\u{303}',
  0x1eb7: 'a\u{323}\u{306}', 0x1eb9: 'e\u{323}', 0x1ebb: 'e\u{309}', 0x1ebd: 'e\u{303}', 0x1ebf: 'e\u{302}\u{301}',
  0x1ec1: 'e\u{302}\u{300}', 0x1ec3: 'e\u{302}\u{309}', 0x1ec5: 'e\u{302}\u{303}', 0x1ec7: 'e\u{323}\u{302}',
  0x1ec9: 'i\u{309}', 0x1ecb: 'i\u{323}', 0x1ecd: 'o\u{323}', 0x1ecf: 'o\u{309}', 0x1ed1: 'o\u{302}\u{301}',
  0x1ed3: 'o\u{302}\u{300}', 0x1ed5: 'o\u{302}\u{309}', 0x1ed7: 'o\u{302}\u{303}', 0x1ed9: 'o\u{323}\u{302}',
  0x1edb: 'o\u{31b}\u{301}', 0x1edd: 'o\u{31b}\u{300}', 0x1edf: 'o\u{31b}\u{309}', 0x1ee1: 'o\u{31b}\u{303}',
  0x1ee3: 'o\u{31b}\u{323}', 0x1ee5: 'u\u{323}', 0x1ee7: 'u\u{309}', 0x1ee9: 'u\u{31b}\u{301}',
  0x1eeb: 'u\u{31b}\u{300}', 0x1eed: 'u\u{31b}\u{309}', 0x1eef: 'u\u{31b}\u{303}', 0x1ef1: 'u\u{31b}\u{323}',
  0x1ef3: 'y\u{300}', 0x1ef5: 'y\u{323}', 0x1ef7: 'y\u{309}', 0x1ef9: 'y\u{303}',
};

final _fzMarks = RegExp(r'[\u0300-\u036f\u064b-\u065f\u0670\u06d6-\u06ed\u0640]');
final _fzArDigit = RegExp(r'[\u0660-\u0669]');
final _fzFaDigit = RegExp(r'[\u06f0-\u06f9]');
final _fzAlef = RegExp('[\u0623\u0625\u0622\u0671]');
final _fzYa = RegExp('[\u0649\u06cc\u0626]');
final _fzKaf = RegExp('[\u06af\u06a9]');
final _fzJunk = RegExp(r'[^a-z0-9\u0600-\u06ff]+');
final _fzNumLetter = RegExp(r'([0-9])(?=[a-z\u0600-\u06ff])');
final _fzLetterNum = RegExp(r'([a-z\u0600-\u06ff])(?=[0-9])');
final _fzDouble = RegExp(r'([a-z\u0600-\u06ff])\1+');

String _nfdOf(String s) {
  var plain = true;
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 0xc0) {
      plain = false;
      break;
    }
  }
  if (plain) return s;
  final b = StringBuffer();
  for (final r in s.runes) {
    final d = _nfd[r];
    if (d != null) {
      b.write(d);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Fuzzy.norm: Arabic/Latin normalisation (marks, tatweel, digits, hamzas,
/// «ال»), a digit and a letter are split apart.
String fuzzyNorm(Object? s) {
  var t = _nfdOf((s == null ? '' : jsStr(s)).toLowerCase()).replaceAll(_fzMarks, '');
  t = t
      .replaceAllMapped(_fzArDigit, (m) => '${m[0]!.codeUnitAt(0) - 0x660}')
      .replaceAllMapped(_fzFaDigit, (m) => '${m[0]!.codeUnitAt(0) - 0x6f0}');
  t = t
      .replaceAll(_fzAlef, '\u0627')
      .replaceAll(_fzYa, '\u064a')
      .replaceAll('\u0629', '\u0647')
      .replaceAll('\u0624', '\u0648')
      .replaceAll('\u0621', '')
      .replaceAll('\u06a4', '\u0641')
      .replaceAll('\u067e', '\u0628')
      .replaceAll('\u0686', '\u062c')
      .replaceAll(_fzKaf, '\u0643');
  t = t.replaceAll(_fzJunk, ' ');
  t = t.replaceAllMapped(_fzNumLetter, (m) => '${m[1]} ').replaceAllMapped(_fzLetterNum, (m) => '${m[1]} ');
  final out = <String>[];
  for (var x in t.split(' ')) {
    if (x.isEmpty) continue;
    if (x.length >= 4 && x.codeUnitAt(0) == 0x627 && x.codeUnitAt(1) == 0x644) x = x.substring(2);
    out.add(x);
  }
  return out.join(' ');
}

/// fuzzy.js phon (s already normalised).
String _phon(String s) => s
    .replaceAll('ph', 'f')
    .replaceAll('ck', 'k')
    .replaceAll('c', 'k')
    .replaceAll('y', 'i')
    .replaceAll('z', 's')
    .replaceAll('x', 'ks')
    .replaceAll('q', 'k')
    .replaceAll('p', 'b')
    .replaceAll('v', 'f')
    .replaceAllMapped(_fzDouble, (m) => m[1]!);

/// fuzzy.js phon, for text already through [fuzzyNorm] (Fuzzy.build / search).
String fuzzyPhon(String s) => _phon(s);

/// Fuzzy.fold: norm, then a Latin phonetic fold and doubled letters merged.
String fuzzyFold(Object? s) => _phon(fuzzyNorm(s));

/// Fuzzy.tol: typos allowed for a word of [len] letters.
int fuzzyTol(int len) => len <= 3 ? 0 : len <= 6 ? 1 : 2;

/// Fuzzy.osa: Damerau-OSA distance, [max] + 1 once it is over [max].
int fuzzyOsa(String a, String b, int max) {
  final n = a.length, m = b.length;
  if ((n - m).abs() > max) return max + 1;
  if (a == b) return 0;
  if (n == 0 || m == 0) return math.max(n, m) <= max ? math.max(n, m) : max + 1;
  if (m > 150 || n > 150) return max + 1;
  var p2 = List<int>.filled(m + 1, 0), p1 = List<int>.generate(m + 1, (j) => j), c = List<int>.filled(m + 1, 0);
  for (var i = 1; i <= n; i++) {
    c[0] = i;
    var rowMin = i;
    final ai = a.codeUnitAt(i - 1);
    for (var j = 1; j <= m; j++) {
      final bj = b.codeUnitAt(j - 1);
      var v = p1[j - 1] + (ai == bj ? 0 : 1);
      if (p1[j] + 1 < v) v = p1[j] + 1;
      if (c[j - 1] + 1 < v) v = c[j - 1] + 1;
      if (i > 1 && j > 1 && ai == b.codeUnitAt(j - 2) && a.codeUnitAt(i - 2) == bj && p2[j - 2] + 1 < v) v = p2[j - 2] + 1;
      c[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > max) return max + 1;
    final tmp = p2;
    p2 = p1;
    p1 = c;
    c = tmp;
  }
  return p1[m] > max ? max + 1 : p1[m];
}

// ---------------------------------------------------------------- helpers

final _ws = RegExp(r'^\s+|\s+$');
final _wsRun = RegExp(r'\s+');

/// String.prototype.trim (Dart's trim also drops U+0085, the web's does not).
String _trim(String s) => s.replaceAll(_ws, '');

/// Array.prototype.join(' ') (null prints as nothing).
String _join(Iterable list) => list.map((x) => x == null ? '' : jsStr(x)).join(' ');

/// `m.key` as a JS number in arithmetic (a missing key is NaN, null is 0).
double _numAt(Map m, String key) => numberAt(m, key);

/// String.prototype.slice(a, b) for a >= 0.
String _slice(String s, int a, [int? b]) {
  final e = math.min(b ?? s.length, s.length);
  return a >= e ? '' : s.substring(a, e);
}

/// A JS number as the web prints it: whole numbers as ints.
num _n(num v) => tidy(v);

/// Array.prototype.sort((a, b) => key(a) - key(b)), NaN as equal.
List<T> _sortBy<T>(Iterable<T> list, double Function(T x) key) => stableSorted<T>(list, (a, b) {
      final d = key(a) - key(b);
      return d < 0 ? -1 : d > 0 ? 1 : 0;
    });

// ---------------------------------------------------------------- numbers

final _numRe = RegExp(r"^[0-9\u0660-\u0669]{1,3}(?:[,'\u2019\u066c.][0-9\u0660-\u0669]{3})+$|^[0-9\u0660-\u0669]+$");
final _numSep = RegExp(r"[,'\u2019\u066c.]");

/// ImpCore.numOf: a whole number token (Arabic-Indic digits, thousands
/// separators , ' ’ ٬ .), else null.
num? impNumOf(Object? tok) {
  var s = _trim(str(tok));
  if (!_numRe.hasMatch(s)) return null;
  s = s.replaceAllMapped(_fzArDigit, (m) => '${m[0]!.codeUnitAt(0) - 0x660}').replaceAll(_numSep, '');
  final n = double.parse(s);
  return n.isFinite ? _n(n) : null;
}

// ---------------------------------------------------------------- lines

/// ImpCore.groupLines: words into lines by their vertical centre
/// ([{cy, w: [words + cy, left to right]}], top to bottom).
List<Json> impGroupLines(List? words) {
  final ws = <Json>[
    for (final w in words ?? const [])
      if (w is Map && truthy(w['t']) && _trim(jsStr(w['t'])).isNotEmpty && _numAt(w, 'r') > _numAt(w, 'l')) Map<String, dynamic>.from(w)
  ];
  if (ws.isEmpty) return [];
  final hs = _sortBy<double>([for (final w in ws) _numAt(w, 'b') - _numAt(w, 't0')], (x) => x);
  final mh0 = hs[hs.length ~/ 2];
  final double mh = truthy(mh0) ? mh0 : 10;
  final tol = math.max(3.0, mh * 0.6);
  for (final w in ws) {
    w['cy'] = (_numAt(w, 't0') + _numAt(w, 'b')) / 2;
  }
  final sorted = _sortBy<Json>(ws, (w) => w['cy'] as double);
  final lines = <Json>[];
  for (final w in sorted) {
    final l = lines.isNotEmpty ? lines.last : null;
    if (l != null && ((w['cy'] as double) - (l['cy'] as double)).abs() <= tol) {
      final lw = l['w'] as List<Json>..add(w);
      l['cy'] = ((l['cy'] as double) * (lw.length - 1) + (w['cy'] as double)) / lw.length;
    } else {
      lines.add({'cy': w['cy'], 'w': <Json>[w]});
    }
  }
  for (final l in lines) {
    l['w'] = _sortBy<Json>(l['w'] as List<Json>, (w) => _numAt(w, 'l'));
  }
  return lines;
}

// ---------------------------------------------------------------- names

final _packRe = RegExp(r'\*\s*([0-9]+)\s*([a-zA-Z\u0600-\u06ff]*)');
final _serialGlued = RegExp(r'^[0-9]{1,2}(?=[A-Za-z])');
final _serialSpaced = RegExp(r'^[0-9]{1,2}\s+(?=[A-Za-z])');

/// ImpCore.packOf: the pack size written as «* 6 amp» → {n: 6, u: 'amp'}.
Json? impPackOf(Object? text) {
  final m = _packRe.firstMatch(str(text));
  if (m == null) return null;
  return {'n': _n(double.parse(m[1]!)), 'u': (m[2] ?? '').toLowerCase()};
}

/// ImpCore.nameOf: the name up to the end of the pack (a company or a batch
/// follows it), without the line's serial number glued to it.
String impNameOf(Object? text) {
  var t = str(text);
  final m = _packRe.firstMatch(t);
  t = _trim((m != null ? t.substring(0, m.end) : t).replaceAll(_wsRun, ' '));
  return t.replaceFirst(_serialGlued, '').replaceFirst(_serialSpaced, '');
}

String _cutPack(Object? text) => _trim(str(text).replaceFirst(_packRe, ' ').replaceAll(_wsRun, ' '));

/// ImpCore.keyOf: the supplier memory's key (normalised name + pack).
String impKeyOf(Object? name) {
  final pk = impPackOf(name), base = fuzzyNorm(_cutPack(name));
  return base + (pk != null ? '|${jsStr(pk['n'])}' : '');
}

final _expYm = RegExp(r'(20[2-4][0-9])\s*[\/\-.]\s*(0?[1-9]|1[0-2])\b');
final _expMy = RegExp(r'\b(0?[1-9]|1[0-2])\s*[\/\-.]\s*(20[2-4][0-9])\b');

/// ImpCore.expiryOf: a printed expiry (YYYY-MM), else ''.
String impExpiryOf(Object? text) {
  final s = str(text);
  var m = _expYm.firstMatch(s);
  if (m != null) return '${m[1]}-${_slice('0${m[2]}', '0${m[2]}'.length - 2)}';
  m = _expMy.firstMatch(s);
  if (m != null) return '${m[2]}-${_slice('0${m[1]}', '0${m[1]}'.length - 2)}';
  return '';
}

/// ImpCore.expParse: quick expiry typing, 1228 / 12/28 / 122028 → 2028-12
/// ('' when incomplete or not a date).
String impExpParse(Object? v) {
  final d = (v == null ? '' : jsStr(v)).replaceAllMapped(_fzArDigit, (m) => '${m[0]!.codeUnitAt(0) - 0x660}').replaceAll(RegExp(r'\D'), '');
  int m, y;
  if (d.length == 4) {
    m = int.parse(d.substring(0, 2));
    y = 2000 + int.parse(d.substring(2));
  } else if (d.length == 6) {
    m = int.parse(d.substring(0, 2));
    y = int.parse(d.substring(2));
  } else if (d.length == 5) {
    m = int.parse(d.substring(0, 1));
    y = int.parse(d.substring(1));
  } else if (d.length == 3) {
    m = int.parse(d.substring(0, 1));
    y = 2000 + int.parse(d.substring(1));
  } else {
    return '';
  }
  if (!(m >= 1 && m <= 12) || !(y >= 2000 && y <= 2099)) return '';
  return '$y-${'0$m'.substring('0$m'.length - 2)}';
}

double _el(Object? list, int i) => list is List && i < list.length ? numberOf(list[i]) : double.nan;

/// ImpCore.wordsFromPdfItems: pdf.js text items of page [pageIdx] (height
/// [pageH]) into words; an item with several words is split in proportion.
List<Json> impWordsFromPdfItems(List? items, [Object? pageIdx, Object? pageH]) {
  final out = <Json>[];
  final ph = truthy(pageH) ? numberOf(pageH) : 1000.0;
  final off = (truthy(pageIdx) ? numberOf(pageIdx) : 0) * ph;
  for (final it in items ?? const []) {
    if (it is! Map || !truthy(it['str']) || _trim(jsStr(it['str'])).isEmpty) continue;
    final Object tr = truthy(it['transform']) ? it['transform'] : const [1, 0, 0, 1, 0, 0];
    final Object? h0 = truthy(it['height']) ? it['height'] : (tr is List && tr.length > 3 && truthy(tr[3]) ? tr[3] : 8);
    final ha = numberOf(h0).abs();
    final double h = truthy(ha) ? ha : 8;
    final s = jsStr(it['str']);
    final double w = truthy(it['width']) ? numberOf(it['width']) : s.length * h * 0.5;
    final x = _el(tr, 4), y = ph - _el(tr, 5);
    final parts = s.split(_wsRun).where((p) => p.isNotEmpty);
    final tot = s.isNotEmpty ? s.length : 1;
    var pos = 0;
    for (final p in parts) {
      final i = s.indexOf(p, pos);
      pos = i + p.length;
      out.add({'t': p, 'l': _n(x + w * i / tot), 'r': _n(x + w * pos / tot), 't0': _n(off + y - h), 'b': _n(off + y)});
    }
  }
  return out;
}

// ---------------------------------------------------------------- parseLines

final _totRe = RegExp(r'مجموع|اجمالي|إجمالي|الاجمالي|الصافي|\b(?:total|sum|net)\b', caseSensitive: false);
final _dateTok = RegExp(r'^[0-9A-Za-z]{0,2}[\/\\|][0-9]{0,4}$');
final _noise = RegExp(r'page|print|printed|time|date|phone|salesman|invoice', caseSensitive: false);
final _hdrRe = RegExp(r'qty|price|الكمية|السعر|المادة|item|batch|الوجبة', caseSensitive: false);
final _balRe = RegExp(r'balance|رصيد', caseSensitive: false);
final _notLetter = RegExp(r'[^a-zA-Z\u0600-\u06ff]');
final _word3 = RegExp(r'[a-zA-Z\u0600-\u06ff]{3,}');

class _Nt {
  _Nt(this.v, this.ix);
  final num v;
  final int ix;
}

class _Found {
  _Found(this.q, this.p, this.v, [this.er = 0]);
  final _Nt q, p, v;
  final double er;
}

double _cx(Json w) => (_numAt(w, 'l') + _numAt(w, 'r')) / 2;

/// ImpCore.parseLines: words → {rows, totals: {nums: [max], qty} | null,
/// hasHeader, unparsed: [line text]}.
Json impParseLines(List? words) {
  final lines = impGroupLines(words);
  var rows = <Json>[];
  final totCand = <List<num>>[], unparsed = <String>[];
  var hdr = false;
  num? totQ;
  for (final l in lines) {
    final lw = l['w'] as List<Json>;
    final toks = [for (final w in lw) w['t']];
    final text = _join(toks);
    final pk0 = impPackOf(text);
    num pkSkip = pk0 != null ? pk0['n'] as num : -1;
    final nt = <_Nt>[], alpha = <Object?>[];
    for (var ix = 0; ix < toks.length; ix++) {
      final t = toks[ix], n = impNumOf(t);
      if (n != null && n == pkSkip) {
        pkSkip = -1;
        alpha.add(t);
      } else if (n != null) {
        nt.add(_Nt(n, ix));
      } else {
        alpha.add(t);
      }
    }
    final nums = [for (final x in nt) x.v];
    final alphaText = _join(alpha), letters = alphaText.replaceAll(_notLetter, '');
    if (_hdrRe.hasMatch(text) && nums.length < 2) {
      hdr = true;
      continue;
    }
    if (letters.isEmpty && nums.length >= 2 && rows.length >= 2) {
      totCand.add(nums);
      if (nums.length == 2 && math.min(nums[0], nums[1]) <= 9999 && math.max(nums[0], nums[1]) >= 100) totQ = math.min(nums[0], nums[1]);
    }
    if (_totRe.hasMatch(text) && !_balRe.hasMatch(text) && nums.isNotEmpty && pk0 == null) {
      totCand.add(nums);
      continue;
    }
    if (_balRe.hasMatch(text) && pk0 == null) continue;
    // qty × price = value, in any column order
    _Found? found;
    var uncertain = false;
    for (var i = 0; i < nt.length && found == null; i++) {
      for (var j = 0; j < nt.length && found == null; j++) {
        if (i == j || nt[i].v < 1 || nt[i].v > 9999 || nt[j].v < 50) continue;
        for (var k = 0; k < nt.length; k++) {
          if (k == i || k == j) continue;
          final v = nt[i].v.toDouble() * nt[j].v.toDouble();
          if (nt[k].v > 0 && (v - nt[k].v).abs() <= math.max(2, nt[k].v * 0.005)) {
            found = _Found(nt[i], nt[j], nt[k]);
            break;
          }
        }
      }
    }
    if (found == null && rows.isNotEmpty && letters.length >= 3 && nt.isNotEmpty) {
      // a bonus line: the line above's item with a count and no value (the price may repeat)
      final pv = rows.last;
      final na = fuzzyNorm(_cutPack(alphaText)).split(' ').where((x) => x.length > 2).toList();
      final nb = fuzzyNorm(_cutPack(pv['raw'])).split(' ');
      var ht = 0;
      for (final x in na) {
        if (nb.contains(x)) ht++;
      }
      if (na.isNotEmpty && ht >= (na.length * 0.6).ceil()) {
        num? bq;
        for (final z in nt) {
          if (z.ix > 0 && z.v >= 1 && z.v <= 999 && z.v != pv['price']) {
            bq = z.v;
            break;
          }
        }
        if (bq != null) {
          pv['bonus'] = _n((pv['bonus'] as num) + bq);
          continue;
        }
      }
    }
    if (found == null && letters.length >= 3 && nt.length >= 2) {
      // a misread digit: the best guess, marked for review
      _Found? best;
      for (var a1 = 0; a1 < nt.length; a1++) {
        for (var b1 = 0; b1 < nt.length; b1++) {
          if (a1 == b1 || nt[a1].ix == 0 || nt[a1].v < 1 || nt[a1].v > 999 || nt[b1].v < 50) continue;
          _Nt? tgt;
          double er = 9;
          for (var c1 = 0; c1 < nt.length; c1++) {
            if (c1 == a1 || c1 == b1) continue;
            final e1 = (nt[a1].v.toDouble() * nt[b1].v.toDouble() - nt[c1].v).abs() / math.max(1, nt[c1].v);
            if (e1 < er) {
              er = e1;
              tgt = nt[c1];
            }
          }
          if (tgt != null && er <= 0.12 && (best == null || er < best.er)) best = _Found(nt[a1], nt[b1], tgt, er);
        }
      }
      if (best == null) {
        // the count was not read at all: value ÷ price is about whole (or price = value → 1)
        double? bkEr;
        _Nt? bkP, bkV;
        int bkK = 0;
        for (var pa = 0; pa < nt.length; pa++) {
          for (var va = 0; va < nt.length; va++) {
            if (pa == va || nt[pa].ix == 0 || nt[va].ix == 0 || nt[pa].v < 50 || nt[va].v < nt[pa].v) continue;
            final kk = nt[va].v / nt[pa].v;
            final kr = jsRound(kk);
            final er2 = (kk - kr).abs() / kk;
            if (kr >= 1 && kr <= 999 && er2 <= 0.03 && (bkEr == null || er2 < bkEr || (er2 == bkEr && nt[pa].v > bkP!.v))) {
              bkEr = er2;
              bkP = nt[pa];
              bkV = nt[va];
              bkK = kr;
            }
          }
        }
        if (bkEr != null) best = _Found(_Nt(bkK, bkP!.ix), bkP, bkV!, bkEr);
      }
      if (best == null && nt.length == 2) {
        final s2 = _sortBy<_Nt>(nt, (x) => x.v.toDouble());
        if (s2[0].v <= 999 && s2[1].v >= 100) best = _Found(s2[0], s2[1], _Nt(_n(s2[0].v.toDouble() * s2[1].v.toDouble()), s2[1].ix));
      }
      if (best != null) {
        found = best;
        uncertain = true;
      }
    }
    if (letters.length < 3 && found == null) continue;
    if (found != null) {
      final f = found;
      final minCx = math.min(math.min(_cx(lw[f.q.ix]), _cx(lw[f.p.ix])), _cx(lw[f.v.ix]));
      final left = <String>[];
      var right = 0;
      for (final w in lw) {
        final t = w['t'];
        final nv = impNumOf(t);
        if (nv != null && !(pk0 != null && nv == pk0['n'] && alpha.contains(t))) continue;
        final ts = jsStr(t);
        if (_dateTok.hasMatch(ts)) continue;
        if (_cx(w) < minCx) {
          left.add(ts);
        } else if (_word3.hasMatch(ts)) {
          right++;
        }
      }
      String name;
      if (left.isNotEmpty && left.join(' ').replaceAll(_notLetter, '').length >= 3 && left.length >= right) {
        name = left.join(' ');
      } else {
        final rest = [...toks];
        for (final x in [f.q.v, f.p.v, f.v.v]) {
          for (var z = 0; z < rest.length; z++) {
            if (impNumOf(rest[z]) == x) {
              rest.removeAt(z);
              break;
            }
          }
        }
        name = _join(rest.where((t) => !_dateTok.hasMatch(jsStr(t))));
      }
      name = _trim(name.replaceFirst(_serialGlued, '').replaceFirst(_serialSpaced, '').replaceAll(_wsRun, ' '));
      rows.add({
        'raw': name,
        'qty': f.q.v,
        'price': f.p.v,
        'value': f.v.v,
        'bonus': 0,
        'expiry': impExpiryOf(text),
        'pack': impPackOf(name),
        'uncertain': uncertain,
        'y': _n(l['cy'] as double),
      });
    } else if (rows.isNotEmpty && nums.isNotEmpty && nums[0] <= 9999 && letters.length >= 3) {
      // a bonus line: the line above's name with a count and no price
      final prev = rows.last;
      final a = fuzzyNorm(_cutPack(alphaText)).split(' '), b = fuzzyNorm(_cutPack(prev['raw'])).split(' ');
      var hit = 0;
      for (final x in a) {
        if (x.length > 2 && b.contains(x)) hit++;
      }
      if (hit >= math.max(1, (a.where((x) => x.length > 2).length * 0.6).ceil())) {
        prev['bonus'] = _n((prev['bonus'] as num) + nums[0]);
      } else if (!_noise.hasMatch(text)) {
        unparsed.add(text);
      }
    } else if (letters.length >= 3 && nums.isNotEmpty && !_noise.hasMatch(text)) {
      unparsed.add(text);
    }
  }
  Json? totals;
  if (totCand.isNotEmpty) {
    final all = [for (final n in totCand) ...n];
    totals = {'nums': [all.reduce((a, b) => math.max(a, b))], 'qty': totQ};
  }
  if (totals != null) {
    final t = (totals['nums'] as List)[0] as num;
    // the totals line with the supplier's stamp is not an item
    rows = [for (final r in rows) if (!(r['uncertain'] == true && (r['price'] == t || r['value'] == t || r['qty'] == t))) r];
  }
  return {'rows': rows, 'totals': totals, 'hasHeader': hdr, 'unparsed': unparsed};
}

/// ImpCore.suggestMissing: one line whose count and price were not read, while
/// the invoice total and the count total were: the gap gives its value, and
/// over the missing count its price. {text, row} to confirm, or null unless
/// the numbers fit exactly.
Json? impSuggestMissing(Map? res) {
  if (res == null || !truthy(res['totals']) || !truthy(res['rows'])) return null;
  final rows = res['rows'], totals = res['totals'], up = res['unparsed'];
  if (rows is! List || rows.isEmpty || !truthy(up) || up is! List || up.length != 1 || totals is! Map) return null;
  final nums = totals['nums'];
  final double t = truthy(nums) ? (nums is List && nums.isNotEmpty ? numberOf(nums[0]) : double.nan) : numberOf(nums);
  final double q0 = numberAt(totals, 'qty');
  final text = up[0];
  if (!(t > 0) || !(q0 > 0)) return null;
  double sum = 0, sq = 0, sb = 0;
  for (final r in rows) {
    final m = r as Map;
    sum += _numAt(m, 'qty') * _numAt(m, 'price');
    sq += _numAt(m, 'qty');
    sb += truthy(m['bonus']) ? numberOf(m['bonus']) : 0;
  }
  final gap = t - sum;
  if (!(gap > 0)) return null;
  final opts = [q0 - sq, q0 - sq - sb];
  double q = 0;
  for (final o in opts) {
    if (o >= 1 && o <= 999 && gap % o == 0 && gap / o >= 50) {
      q = o;
      break;
    }
  }
  if (q == 0 || q.isNaN) return null;
  final name = _trim(jsStr(text).replaceFirst(_serialGlued, '').replaceFirst(_serialSpaced, '').replaceAll(_wsRun, ' '));
  return {
    'text': text,
    'row': {
      'raw': name,
      'qty': _n(q),
      'price': _n(gap / q),
      'value': _n(gap),
      'bonus': 0,
      'expiry': '',
      'pack': impPackOf(name),
      'uncertain': false,
      'sug': true,
      'y': 0,
    },
  };
}

// ---------------------------------------------------------------- matching

// `UNIT[t]`, `FORMW[t]`, `ABBR[a]` are plain objects on the web, so the
// inherited «constructor» is truthy in each of them (ABBR's never matches).
const _unit = {'mg', 'g', 'gm', 'ml', 'iu', 'mcg', 'ug', 'l', 'cm', 'mm', 'w', 'constructor'};
const _formW = {
  'hard', 'soft', 'capsules', 'capsule', 'cap', 'tablet', 'tablets', 'tab', 'film', 'coated', 'ointment', 'oint', //
  'cream', 'syrup', 'gel', 'drops', 'drop', 'eye', 'solution', 'injection', 'suspension', 'sachet', 'vial', 'ampoule',
  'amp', 'granules', 'lozenges', 'spray', 'lotion', 'shampoo', 'piece', 'pcs', 'size', 'color', 'colour', 'pack', 'for',
  'of', 'and', 'oral', 'sterile', 'constructor',
};
const _abbr = {
  'cap': 'caps', 'caps': 'caps', 'tab': 'tab', 'tabs': 'tab', 'oint': 'oint', 'supp': 'supp', 'amp': 'amp', 'inj': 'inj', //
  'syr': 'syr', 'susp': 'susp', 'sol': 'sol', 'sach': 'sach', 'gran': 'gran', 'loz': 'loz', 'cr': 'cream',
};
const _red = 'red', _yellow = 'yellow', _green = 'green';
const _noteSug = 'لم يُقرأ هذا السطر؛ الكمية والسعر مقترحان من فرق مجموع الفاتورة — راجعهما';
const _noteUnc = 'لم تُقرأ الكمية/السعر بدقة — راجعهما';
const _notePrice = 'السعر يختلف كثيراً عن آخر سعر شراء';

/// ImpCore.tokens: the normalised words.
List<String> impTokens(Object? s) {
  final n = fuzzyNorm(s);
  return n.isNotEmpty ? n.split(' ') : [];
}

final _digits = RegExp(r'^[0-9]+$');
bool _isNum(String t) => _digits.hasMatch(t);

/// impcore.js tokMatch: [a] from the invoice, [b] from the item.
double _tokMatch(String a, String b) {
  if (a == b) return 1;
  final ab = _abbr[a];
  if (ab != null && b.startsWith(ab)) return 0.9; // form abbreviations only: cap ← capsules (not med ← medomycin)
  if (a.length < 4 || b.length < 4) return 0;
  final tl = fuzzyTol(math.min(a.length, b.length));
  final d = fuzzyOsa(fuzzyFold(a), fuzzyFold(b), tl);
  return d <= tl ? 0.85 : 0;
}

final _sizeA = RegExp(r'\bsize\s*:?\s*(XXL|XL|XS|S|M|L)\b', caseSensitive: false);
final _sizeB = RegExp(r'(?:^|[\s)\]])(XXL|XL|XS|S|M|L)\s*$');
final _sizeC = RegExp(r'\)\s*(XXL|XL|XS|S|M|L)\b');
final _sizeD = RegExp(r'\s(XXL|XL|XS|S|M|L)(?=\s+[A-Za-z]{3,}\s*$)');

/// ImpCore.sizeOf: the size (S/M/L/XL...) — «Size: M» in the stock against «L»
/// on the invoice is another item.
String impSizeOf(Object? text) {
  final t = str(text);
  final m = _sizeA.firstMatch(t);
  if (m != null) return m[1]!.toUpperCase();
  // (the web's replace() there returns its match unchanged)
  final m2 = _sizeB.firstMatch(t) ?? _sizeC.firstMatch(t) ?? _sizeD.firstMatch(t);
  return m2 != null ? m2[1]! : '';
}

/// ImpCore.score: how well item [p] fits the invoice words [invToks] (0..1);
/// [cache] is the item's {nm, t} (t is filled when missing).
double impScore(List invToks, Map p, Map cache, Object? rawInv) {
  if (!truthy(cache['t'])) {
    cache['t'] = impTokens(truthy(cache['nm']) ? cache['nm'] : (truthy(p['name']) ? p['name'] : ''));
  }
  final pt = [for (final t in cache['t'] as List) t as String];
  final pa = pt.where((t) => !_isNum(t) && !_unit.contains(t) && t.length > 1).toList(), pn = pt.where(_isNum).toList();
  if (pa.isEmpty) return 0;
  final inv = [for (final t in invToks) t as String];
  final iA = inv.where((t) => !_isNum(t) && !_unit.contains(t)).toList(), iN = inv.where(_isNum).toList();
  double got = 0, wt = 0;
  for (final t in pa) {
    final double w = _formW.contains(t) ? 1.5 : math.min(t.length, 8).toDouble();
    wt += w;
    double best = 0;
    for (final a in iA) {
      final m = _tokMatch(a, t);
      if (m > best) best = m;
      if (best == 1) break;
    }
    got += w * best;
  }
  var s = got / wt;
  // extra invoice words (a company...) do not hurt; the numbers (strength) must agree
  final iN2 = iN.where((x) => x.length >= 2).toList(); // a one-digit number is mostly handwriting, not a pack
  if (pn.isNotEmpty && iN2.isEmpty) {
    s *= 0.9;
  } else if (pn.isNotEmpty) {
    final ok = pn.where(iN.contains).length;
    s *= ok == pn.length ? 1 : (ok > 0 ? 0.8 : 0.6);
  } else if (iN.isNotEmpty) {
    s *= 0.97;
  }
  if (pn.isNotEmpty) {
    final extra = iN.where((x) => !pn.contains(x) && double.parse(x) > 1).length;
    if (extra > 0) s *= 0.93;
  }
  final sz = impSizeOf(rawInv), pz = impSizeOf(truthy(cache['nm']) ? cache['nm'] : p['name']);
  if (sz.isNotEmpty && pz.isNotEmpty) {
    s *= sz == pz ? 1 : 0.4;
  } else if (sz.isNotEmpty && pz.isEmpty) {
    s *= 0.92;
  }
  return s;
}

void _copy(Json out, Map r, String key) {
  if (r.containsKey(key)) out[key] = r[key];
}

/// ImpCore.match: invoice rows against [products]; [map] is the supplier's
/// memory {key: {pid, n, c, ts}}; [nameOf] the full shown name (name + pack +
/// form + company), by default the name.
List<Json> impMatch(List rows, List products, [Map? map, String Function(Json p)? nameOf]) {
  map ??= const {};
  String nameOf0(Json p) => nameOf != null ? nameOf(p) : str(p['name']);
  final byId = <String, Json>{};
  for (final p in products) {
    final m = (p as Map).cast<String, dynamic>();
    byId[tpl(m, 'id')] = m;
  }
  final caches = <Object?, Json>{};
  final prods = <Json>[
    for (final p in products)
      if (p is Map && (truthy(p['name']) || truthy(nameOf0(p.cast<String, dynamic>()))) && !truthy(p['arch'])) p.cast<String, dynamic>()
  ];
  // first index: the first 3 folded letters of each word → items (also from the
  // second letter: the first may be struck through with a pen)
  final idx = <String, List<Json>>{};
  for (final p in prods) {
    final c = <String, dynamic>{};
    caches[p['id']] = c;
    c['nm'] = nameOf0(p);
    final ts = impTokens(c['nm']);
    c['t'] = ts;
    for (final t in ts) {
      if (!_isNum(t) && t.length >= 3) {
        final f = fuzzyFold(t);
        for (final k in ['a${_slice(f, 0, 2)}', 'b${_slice(f, 1, 3)}']) {
          (idx[k] ??= []).add(p);
        }
      }
    }
  }
  Json fin(Json o) {
    final p = o['pid'] != null ? byId[jsStr(o['pid'])] : null;
    if (o['sug'] == true) {
      if (o['state'] == _green) o['state'] = _yellow;
      o['note'] = _noteSug;
    } else if (o['unc'] == true && o['state'] == _green) {
      o['state'] = _yellow;
      o['note'] = _noteUnc;
    }
    if (p != null && o['state'] != _red) {
      // the buying price against the last one recorded
      final lc = parseFloatJs(p['costPrice']);
      final price = _numAt(o, 'price');
      if (lc > 0 && price > 0) {
        final ratio = price / lc;
        if ((ratio > 3 || ratio < 1 / 3) && o['state'] == _green) {
          o['state'] = _yellow;
          o['note'] = _notePrice;
        }
      }
    }
    return o;
  }

  final out = <Json>[];
  for (var n = 0; n < rows.length; n++) {
    final r = rows[n] as Map;
    final key = impKeyOf(r['raw']);
    final o = <String, dynamic>{'n': n};
    _copy(o, r, 'raw');
    _copy(o, r, 'qty');
    _copy(o, r, 'price');
    _copy(o, r, 'value');
    _copy(o, r, 'bonus');
    o['expiry'] = truthy(r['expiry']) ? r['expiry'] : '';
    _copy(o, r, 'pack');
    o['unc'] = truthy(r['uncertain']);
    o['sug'] = truthy(r['sug']);
    o['key'] = key;
    o['state'] = _red;
    o['pid'] = null;
    o['alts'] = <Object?>[];
    o['note'] = truthy(r['sug']) ? _noteSug : '';
    final mem = map[key];
    if (mem is Map && byId.containsKey(tpl(mem, 'pid'))) {
      o['state'] = _green;
      o['pid'] = mem['pid'];
      o['mem'] = true;
      o['alts'] = <Object?>[];
      out.add(fin(o));
      continue;
    }
    final it = impTokens(tpl(r, 'raw').replaceAll('*', ' ')); // the pack number stays: it tells 14 from 56
    final cand = LinkedHashSet<Json>.identity();
    for (final t in it) {
      if (!_isNum(t) && t.length >= 2) {
        final f = fuzzyFold(t), s0 = _slice(f, 0, 2), s1 = _slice(f, 1, 3);
        for (final k in ['a$s0', 'a$s1', 'b$s0', 'b$s1']) {
          cand.addAll(idx[k] ?? const []);
        }
      }
    }
    final sc = <(Json, double)>[];
    for (final p in cand) {
      final s = impScore(it, p, caches[p['id']]!, r['raw']);
      if (s >= 0.45) sc.add((p, s));
    }
    final ranked = _sortBy<(Json, double)>(sc, (x) => -x.$2);
    if (ranked.isEmpty) {
      out.add(o);
      continue;
    }
    final top = ranked[0], second = ranked.length > 1 ? ranked[1] : null;
    o['pid'] = top.$1['id'];
    o['alts'] = [for (final x in ranked.skip(1).take(4)) x.$1['id']];
    final clear = top.$2 >= 0.88 && (second == null || top.$2 - second.$2 >= 0.12);
    o['state'] = clear ? _green : (top.$2 >= 0.55 ? _yellow : _red);
    if (o['state'] == _red) {
      o['alts'] = [for (final x in ranked.take(4)) x.$1['id']];
      o['pid'] = null;
    }
    out.add(fin(o));
  }
  return out;
}

// ---------------------------------------------------------------- the draft

Object? _deep(Object? v) => v is Map
    ? <String, dynamic>{for (final e in v.entries) e.key as String: _deep(e.value)}
    : v is List
        ? [for (final x in v) _deep(x)]
        : v;

/// purchase.js puHasX: the line has extra expiry batches.
bool _puHasX(Json it) => it['xb'] is List && (it['xb'] as List).isNotEmpty;

/// purchase.js puSyncQty: the line's count over all its batches.
void _puSyncQty(Json it) {
  if (!_puHasX(it)) {
    if (it['q0'] != null) {
      it['qty'] = it['q0'];
      it.remove('q0');
    }
    it.remove('xb');
    return;
  }
  it['qty'] = intOf(it['q0']) + (it['xb'] as List).fold<int>(0, (s, b) => s + intOf((b as Map)['q']));
}

/// impui.js apply(): the reviewed rows (not skipped, linked, not red) into the
/// purchase draft's [items] — a new line, or added to the line of the same item
/// (same or no expiry → its count, a new expiry → an extra batch, the first
/// count becoming q0) — and the rows linked by hand or by memory learned in the
/// supplier's [map]. A row is the review row: {pid, qty, bonus, price, exp,
/// key, state, skip, picked, mem}. [name] is the item's shown name, [hasRetail]
/// whether it sells in parts, [now] the time stamp (ms).
///
/// Returns {items, map, added, learned, unarch: [pid of an archived item that
/// the web takes out of the archive]}; the inputs are not changed.
Json impApplyRows(List items, Map? map, List rows, List products,
    {required String Function(Json p) name, required bool Function(Json p) hasRetail, required num now}) {
  final its = [for (final x in items) _deep(x) as Json];
  final mem = (_deep(map ?? const {}) as Json);
  final unarch = <Object?>[], opened = HashSet<Object>.identity();
  var added = 0, learned = false;
  for (final r0 in rows) {
    final r = r0 as Map;
    if (truthy(r['skip']) || r['pid'] == null || r['state'] == _red) continue;
    Map? p0;
    for (final x in products) {
      if (x is Map && x['id'] == r['pid']) {
        p0 = x;
        break;
      }
    }
    if (p0 == null) continue;
    final p = p0.cast<String, dynamic>();
    final q = intOf(r['qty']), bn = intOf(r['bonus']);
    final Object cost = intOf(r['price']) != 0 ? intOf(r['price']) : '';
    if (truthy(p['arch']) && !opened.contains(p0)) {
      opened.add(p0);
      unarch.add(p['id']);
    }
    final exp = r['exp'];
    Json? ex;
    for (final it in its) {
      if (it['pid'] == r['pid']) {
        ex = it;
        break;
      }
    }
    if (ex == null) {
      its.add({
        'pid': r['pid'],
        'name': name(p),
        'qty': q,
        'bonus': bn != 0 ? bn : '',
        'cost': cost,
        'expiry': truthy(exp) ? exp : '',
        'batch': '',
        'open': false,
        'ropen': hasRetail(p),
      });
    } else {
      final b0 = intOf(ex['bonus']) + bn;
      ex['bonus'] = b0 != 0 ? b0 : '';
      if (!truthy(ex['expiry']) && truthy(exp) && !_puHasX(ex)) {
        ex['expiry'] = exp;
        ex['qty'] = intOf(ex['qty']) + q;
      } else if (!truthy(exp) || exp == ex['expiry']) {
        if (_puHasX(ex)) {
          ex['q0'] = intOf(ex['q0']) + q;
        } else {
          ex['qty'] = intOf(ex['qty']) + q;
        }
      } else {
        Map? b;
        for (final x in (ex['xb'] is List ? ex['xb'] as List : const [])) {
          if (x is Map && x['expiry'] == exp) {
            b = x;
            break;
          }
        }
        if (b != null) {
          b['q'] = intOf(b['q']) + q;
        } else {
          if (!_puHasX(ex)) {
            ex['q0'] = ex['qty'];
            ex['xb'] = <Object?>[];
          }
          (ex['xb'] as List).add(<String, dynamic>{'q': q, 'expiry': exp, 'batch': ''});
        }
      }
      if (_puHasX(ex)) _puSyncQty(ex);
    }
    added++;
    if (truthy(r['picked']) || truthy(r['mem'])) {
      final key = tpl(r, 'key'), e = mem[key];
      final Object? c0 = e is Map && truthy(e['c']) ? e['c'] : 0;
      final rec = <String, dynamic>{'pid': r['pid']};
      if (p.containsKey('name')) rec['n'] = p['name'];
      rec['c'] = c0 is String ? '${c0}1' : _n(numberOf(c0) + 1);
      rec['ts'] = now;
      mem[key] = rec;
      learned = true;
    }
  }
  return {'items': its, 'map': mem, 'added': added, 'learned': learned, 'unarch': unarch};
}

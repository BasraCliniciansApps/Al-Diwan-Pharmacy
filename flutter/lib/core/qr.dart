// The web's QR code (vendor: qrcode-generator, © 2009 Kazuhiko Arase, MIT),
// byte mode at level M, versions 1 to 10: enough for a page's link.
import 'dart:convert';

const _blocks = [
  [1, 26, 16], [1, 44, 28], [1, 70, 44], [2, 50, 32], [2, 67, 43],
  [4, 43, 27], [4, 49, 31], [2, 60, 38, 2, 61, 39], [3, 58, 36, 2, 59, 37], [4, 69, 43, 1, 70, 44],
];
const _align = [<int>[], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]];

final List<int> _exp = () {
  final e = List<int>.filled(256, 0);
  for (var i = 0; i < 8; i++) {
    e[i] = 1 << i;
  }
  for (var i = 8; i < 256; i++) {
    e[i] = e[i - 4] ^ e[i - 5] ^ e[i - 6] ^ e[i - 8];
  }
  return e;
}();
final List<int> _log = () {
  final l = List<int>.filled(256, 0);
  for (var i = 0; i < 255; i++) {
    l[_exp[i]] = i;
  }
  return l;
}();

int _mul(int a, int b) => a == 0 || b == 0 ? 0 : _exp[(_log[a] + _log[b]) % 255];

/// The error correction words of [data].
List<int> _correction(List<int> data, int count) {
  var gen = [1];
  for (var i = 0; i < count; i++) {
    final next = List<int>.filled(gen.length + 1, 0);
    for (var j = 0; j < gen.length; j++) {
      next[j] ^= gen[j];
      next[j + 1] ^= _mul(gen[j], _exp[i]);
    }
    gen = next;
  }
  final rest = [...data, ...List<int>.filled(count, 0)];
  for (var i = 0; i < data.length; i++) {
    final lead = rest[i];
    if (lead == 0) continue;
    for (var j = 0; j < gen.length; j++) {
      rest[i + j] ^= _mul(gen[j], lead);
    }
  }
  return rest.sublist(data.length);
}

List<(int, int)> _split(int version) {
  final b = _blocks[version - 1];
  return [for (var i = 0; i < b.length; i += 3) for (var k = 0; k < b[i]; k++) (b[i + 1], b[i + 2])];
}

List<int> _codewords(List<int> bytes, int version) {
  final split = _split(version), room = split.fold(0, (s, b) => s + b.$2) * 8;
  final bits = <bool>[];
  void put(int v, int n) {
    for (var i = n - 1; i >= 0; i--) {
      bits.add((v >> i) & 1 == 1);
    }
  }

  put(4, 4);
  put(bytes.length, version < 10 ? 8 : 16);
  for (final b in bytes) {
    put(b, 8);
  }
  if (bits.length + 4 <= room) put(0, 4);
  while (bits.length % 8 != 0) {
    bits.add(false);
  }
  while (bits.length < room) {
    put(0xEC, 8);
    if (bits.length >= room) break;
    put(0x11, 8);
  }
  final words = [for (var i = 0; i < bits.length; i += 8) [for (var j = 0; j < 8; j++) bits[i + j] ? 1 : 0].fold(0, (s, x) => s * 2 + x)];
  var at = 0;
  final data = <List<int>>[], fix = <List<int>>[];
  for (final (total, n) in split) {
    final d = words.sublist(at, at + n);
    at += n;
    data.add(d);
    fix.add(_correction(d, total - n));
  }
  List<int> weave(List<List<int>> all) {
    final longest = all.fold(0, (s, x) => x.length > s ? x.length : s);
    return [for (var i = 0; i < longest; i++) for (final x in all) if (i < x.length) x[i]];
  }

  return [...weave(data), ...weave(fix)];
}

int _bch(int v) => v == 0 ? 0 : v.bitLength;

bool _masked(int mask, int r, int c) => switch (mask) {
      0 => (r + c) % 2 == 0,
      1 => r % 2 == 0,
      2 => c % 3 == 0,
      3 => (r + c) % 3 == 0,
      4 => (r ~/ 2 + c ~/ 3) % 2 == 0,
      5 => (r * c) % 2 + (r * c) % 3 == 0,
      6 => ((r * c) % 2 + (r * c) % 3) % 2 == 0,
      _ => ((r * c) % 3 + (r + c) % 2) % 2 == 0,
    };

List<List<bool>> _draw(int version, List<int> words, int mask, bool test) {
  final n = 4 * version + 17;
  final m = List.generate(n, (_) => List<bool?>.filled(n, null));
  void finder(int row, int col) {
    for (var r = -1; r <= 7; r++) {
      if (row + r <= -1 || n <= row + r) continue;
      for (var c = -1; c <= 7; c++) {
        if (col + c <= -1 || n <= col + c) continue;
        m[row + r][col + c] = (r >= 0 && r <= 6 && (c == 0 || c == 6)) || (c >= 0 && c <= 6 && (r == 0 || r == 6)) || (r >= 2 && r <= 4 && c >= 2 && c <= 4);
      }
    }
  }

  finder(0, 0);
  finder(n - 7, 0);
  finder(0, n - 7);
  for (final row in _align[version - 1]) {
    for (final col in _align[version - 1]) {
      if (m[row][col] != null) continue;
      for (var r = -2; r <= 2; r++) {
        for (var c = -2; c <= 2; c++) {
          m[row + r][col + c] = r.abs() == 2 || c.abs() == 2 || (r == 0 && c == 0);
        }
      }
    }
  }
  for (var i = 8; i < n - 8; i++) {
    m[i][6] ??= i % 2 == 0;
    m[6][i] ??= i % 2 == 0;
  }
  // level M is 0 in the format bits
  var d = mask << 10;
  while (_bch(d) - _bch(1335) >= 0) {
    d ^= 1335 << (_bch(d) - _bch(1335));
  }
  final info = ((mask << 10) | d) ^ 21522;
  for (var i = 0; i < 15; i++) {
    final dark = !test && (info >> i) & 1 == 1;
    m[i < 6 ? i : (i < 8 ? i + 1 : n - 15 + i)][8] = dark;
    m[8][i < 8 ? n - i - 1 : (i < 9 ? 15 - i : 15 - i - 1)] = dark;
  }
  m[n - 8][8] = !test;
  if (version >= 7) {
    var v = version << 12;
    while (_bch(v) - _bch(7973) >= 0) {
      v ^= 7973 << (_bch(v) - _bch(7973));
    }
    final code = (version << 12) | v;
    for (var i = 0; i < 18; i++) {
      final dark = !test && (code >> i) & 1 == 1;
      m[i ~/ 3][i % 3 + n - 11] = dark;
      m[i % 3 + n - 11][i ~/ 3] = dark;
    }
  }
  var inc = -1, row = n - 1, bit = 7, byte = 0;
  for (var col = n - 1; col > 0; col -= 2) {
    if (col == 6) col -= 1;
    while (true) {
      for (var c = 0; c < 2; c++) {
        if (m[row][col - c] != null) continue;
        var dark = byte < words.length && (words[byte] >> bit) & 1 == 1;
        if (_masked(mask, row, col - c)) dark = !dark;
        m[row][col - c] = dark;
        if (--bit == -1) {
          byte++;
          bit = 7;
        }
      }
      row += inc;
      if (row < 0 || n <= row) {
        row -= inc;
        inc = -inc;
        break;
      }
    }
  }
  return [for (final r in m) [for (final x in r) x ?? false]];
}

double _penalty(List<List<bool>> m) {
  final n = m.length;
  var score = 0.0;
  for (var r = 0; r < n; r++) {
    for (var c = 0; c < n; c++) {
      var same = 0;
      for (var i = -1; i <= 1; i++) {
        if (r + i < 0 || n <= r + i) continue;
        for (var j = -1; j <= 1; j++) {
          if (c + j < 0 || n <= c + j || (i == 0 && j == 0)) continue;
          if (m[r + i][c + j] == m[r][c]) same++;
        }
      }
      if (same > 5) score += 3 + same - 5;
    }
  }
  for (var r = 0; r < n - 1; r++) {
    for (var c = 0; c < n - 1; c++) {
      final k = [m[r][c], m[r + 1][c], m[r][c + 1], m[r + 1][c + 1]].where((x) => x).length;
      if (k == 0 || k == 4) score += 3;
    }
  }
  const run = [true, false, true, true, true, false, true];
  for (var a = 0; a < n; a++) {
    for (var b = 0; b < n - 6; b++) {
      if (List.generate(7, (i) => m[a][b + i] == run[i]).every((x) => x)) score += 40;
      if (List.generate(7, (i) => m[b + i][a] == run[i]).every((x) => x)) score += 40;
    }
  }
  var dark = 0;
  for (final r in m) {
    dark += r.where((x) => x).length;
  }
  return score + (100 * dark / n / n - 50).abs() / 5 * 10;
}

/// The dark squares of [text]; null: too long for ten versions.
List<List<bool>>? qrModules(String text) {
  final bytes = utf8.encode(text);
  var version = 0;
  for (var v = 1; v <= _blocks.length && version == 0; v++) {
    if (4 + (v < 10 ? 8 : 16) + bytes.length * 8 <= _split(v).fold(0, (s, b) => s + b.$2) * 8) version = v;
  }
  if (version == 0) return null;
  final words = _codewords(bytes, version);
  var best = 0;
  var low = double.infinity;
  for (var mask = 0; mask < 8; mask++) {
    final p = _penalty(_draw(version, words, mask, true));
    if (p < low) {
      low = p;
      best = mask;
    }
  }
  return _draw(version, words, best, false);
}

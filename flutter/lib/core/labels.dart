// «ملصقات الباركود» (web labels.js): the A4 sheets, the label settings of this
// phone and the bars of a code. No drawing here.
import 'dart:math';

import 'barcode.dart';
import 'js.dart';

/// [count, columns, rows, width mm, height mm, gap across, gap down]
const labelSheets = <List<num>>[
  [2, 1, 2, 199.6, 143.5, 0, 0], [4, 2, 2, 99.1, 139, 2.5, 0], [6, 2, 3, 99.1, 93.1, 2.5, 0], [8, 2, 4, 99.1, 67.7, 2.5, 0],
  [10, 2, 5, 99.1, 57, 2.5, 0], [12, 2, 6, 99.1, 42.3, 2.5, 0], [14, 2, 7, 99.1, 38.1, 2.5, 0], [16, 2, 8, 99.1, 33.9, 2.5, 0],
  [18, 3, 6, 63.5, 46.6, 2.5, 0], [21, 3, 7, 63.5, 38.1, 2.5, 0], [24, 3, 8, 63.5, 33.9, 2.5, 0], [27, 3, 9, 63.5, 29.6, 2.5, 0],
  [30, 3, 10, 63.5, 25.4, 2.5, 0], [33, 3, 11, 63.5, 25.4, 2.5, 0], [40, 4, 10, 48.5, 25.4, 0, 0], [44, 4, 11, 48.5, 25.4, 0, 0],
  [48, 4, 12, 45.7, 21.2, 2.5, 0], [56, 4, 14, 52.5, 21.2, 0, 0], [65, 5, 13, 38.1, 21.2, 2.5, 0], [84, 4, 21, 52.5, 14.1, 0, 0],
  [100, 5, 20, 42, 14.85, 0, 0]
];

/// Thermal roll sizes; 'custom' takes the typed ones.
const labelRolls = [('50x25', '50×25 ملم'), ('50x15', '50×15 ملم'), ('40x30', '40×30 ملم'), ('60x40', '60×40 ملم'), ('30x20', '30×20 ملم'), ('custom', 'مخصّص (أدخل القياسات)')];

/// The web's LBL_DEF, kept on the phone.
const labelDefaults = <String, Object>{
  'target': 'a4', 'sheet': '24', 'cols': '3', 'rows': '8', 'w': '63.5', 'h': '33.9', 'gx': '2.5', 'gy': '0', 'ml': '', 'mt': '',
  'name': true, 'num': true, 'price': false, 'shop': false, 'exp': false, 'guides': false,
  'shopName': 'صيدلية الديوان', 'copies': '1', 'start': '1', 'offX': '0', 'offY': '0',
  'size': '50x25', 'thW': '50', 'thH': '25', 'gap': '3', 'perRow': '0', 'tear': '10', 'ox': '0',
};

/// One label's content.
class LabelItem {
  const LabelItem({required this.name, required this.code, this.price = 0, this.expiry = ''});
  final String name, code, expiry;
  final double price;
}

double _num(Map c, String k, double other) => double.tryParse('${c[k]}'.trim()) ?? other;
int labelCopies(Map c) => max(1, intOf(c['copies']));

class SheetGeom {
  const SheetGeom(this.cols, this.rows, this.w, this.h, this.gx, this.gy, this.ml, this.mt);
  final int cols, rows;
  final double w, h, gx, gy, ml, mt;
  int get per => cols * rows;
}

/// lblGeom: a ready sheet is centred on A4; a typed one may name its margins.
SheetGeom sheetGeom(Map c) {
  final int cols, rows;
  final double w, h, gx, gy;
  var ml = double.nan, mt = double.nan;
  if (c['sheet'] == 'custom') {
    cols = max(1, intOf(c['cols']));
    rows = max(1, intOf(c['rows']));
    w = _num(c, 'w', 50);
    h = _num(c, 'h', 25);
    gx = _num(c, 'gx', 0);
    gy = _num(c, 'gy', 0);
    ml = _num(c, 'ml', double.nan);
    mt = _num(c, 'mt', double.nan);
  } else {
    final s = labelSheets.firstWhere((x) => '${x[0]}' == '${c['sheet']}', orElse: () => labelSheets[10]);
    cols = s[1].toInt();
    rows = s[2].toInt();
    w = s[3].toDouble();
    h = s[4].toDouble();
    gx = s[5].toDouble();
    gy = s[6].toDouble();
  }
  if (!ml.isFinite) ml = (210 - (cols * w + (cols - 1) * gx)) / 2;
  if (!mt.isFinite) mt = (297 - (rows * h + (rows - 1) * gy)) / 2;
  return SheetGeom(cols, rows, w, h, gx, gy, ml, mt);
}

class RollDims {
  const RollDims({required this.cols, required this.w, required this.h, required this.paper, required this.gap, required this.tear, required this.ox, required this.between});

  /// Sizes in printer dots (8 a millimetre).
  final int cols, w, h, paper, gap, tear, ox, between;
}

/// lblThDims, for paper of [paperDots] (384 or 576).
RollDims rollDims(Map c, int paperDots) {
  final pw = paperDots / 8;
  var w = 50.0, h = 25.0;
  if (c['size'] == 'custom') {
    w = _num(c, 'thW', 50);
    h = _num(c, 'thH', 25);
  } else {
    final m = '${c['size']}'.split('x');
    if (m.length == 2) {
      w = double.tryParse(m[0]) ?? 50;
      h = double.tryParse(m[1]) ?? 25;
    }
  }
  w = w.clamp(10, pw).toDouble();
  h = h.clamp(8, 120).toDouble();
  const gx = 2.0;
  final most = max(1, ((pw + gx) / (w + gx)).floor());
  final asked = intOf(c['perRow']);
  return RollDims(
      cols: asked > 0 ? min(asked, most) : most,
      w: (w * 8).round(),
      h: (h * 8).round(),
      paper: paperDots,
      gap: (max(0.0, _num(c, 'gap', 0)) * 8).round(),
      tear: (max(0.0, _num(c, 'tear', 0)) * 8).round(),
      ox: (_num(c, 'ox', 0) * 8).round(),
      between: (gx * 8).round());
}

const _l = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011'];
const _g = ['0100111', '0110011', '0011011', '0100001', '0011101', '0111001', '0000101', '0010001', '0001001', '0010111'];
const _r = ['1110010', '1100110', '1101100', '1000010', '1011100', '1001110', '1010000', '1000100', '1001000', '1110100'];
const _parity = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];
const _c128 = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312', '132212', '221213', '221312', '231212', '112232', '122132', '122231', '113222', //
  '123122', '123221', '223211', '221132', '221231', '213212', '223112', '312131', '311222', '321122', '321221', '312212', '322112', '322211', '212123', '212321', //
  '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313', '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121', //
  '313121', '211331', '231131', '213113', '213311', '213131', '311123', '311321', '331121', '312113', '312311', '332111', '314111', '221411', '431111', '111224', //
  '111422', '121124', '121421', '141122', '141221', '112214', '112412', '122114', '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111', //
  '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112', '421211', '212141', '214121', '412121', '111143', '111341', '131141', '114113', //
  '114311', '411113', '411311', '113141', '114131', '311141', '411131', '211412', '211214', '211232', '2331112'
];

/// lblBits: EAN-13, UPC-A and EAN-8 when the check digit holds, else Code 128-B.
/// A '1' is a bar; [quiet] is the white needed at each side.
({String bits, int quiet}) barsOf(String code) {
  final digits = RegExp(r'^\d+$').hasMatch(code);
  String ean13(String d) {
    final par = _parity[int.parse(d[0])];
    final b = StringBuffer('101');
    for (var i = 0; i < 6; i++) {
      b.write((par[i] == 'L' ? _l : _g)[int.parse(d[i + 1])]);
    }
    b.write('01010');
    for (var i = 7; i < 13; i++) {
      b.write(_r[int.parse(d[i])]);
    }
    return '${b}101';
  }

  if (digits && code.length == 13 && ean13Check(code.substring(0, 12)) == int.parse(code[12])) return (bits: ean13(code), quiet: 9);
  if (digits && code.length == 12 && ean13Check('0${code.substring(0, 11)}') == int.parse(code[11])) return (bits: ean13('0$code'), quiet: 9);
  if (digits && code.length == 8) {
    var s = 0;
    for (var i = 0; i < 7; i++) {
      s += int.parse(code[i]) * (i.isOdd ? 1 : 3);
    }
    if ((10 - (s % 10)) % 10 == int.parse(code[7])) {
      final b = StringBuffer('101');
      for (var i = 0; i < 4; i++) {
        b.write(_l[int.parse(code[i])]);
      }
      b.write('01010');
      for (var i = 4; i < 8; i++) {
        b.write(_r[int.parse(code[i])]);
      }
      return (bits: '${b}101', quiet: 7);
    }
  }
  final values = [104];
  var sum = 104;
  for (var i = 0; i < code.length; i++) {
    final v = code.codeUnitAt(i) - 32;
    if (v < 0 || v > 94) continue;
    values.add(v);
    sum += v * (values.length - 1);
  }
  values
    ..add(sum % 103)
    ..add(106);
  final b = StringBuffer();
  for (final v in values) {
    var bar = true;
    for (final w in _c128[v].split('')) {
      b.write((bar ? '1' : '0') * int.parse(w));
      bar = !bar;
    }
  }
  return (bits: '$b', quiet: 10);
}

// The barcode labels as pixels (web labels.js lblPagesHtml and lblDrawOne):
// A4 sheets, or a thermal roll at the printer's 8 dots a millimetre.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../core/js.dart';
import '../../core/labels.dart';
import '../../core/print/pdf.dart';
import 'canvas.dart';
import 'job.dart';

const _dpm = 8.0;

/// The bars of [code] across [x, x+w]; [whole] keeps every bar a whole number
/// of dots (thermal paper).
void _bars(Sheet s, String code, double x, double y, double w, double h, {required bool whole}) {
  final r = barsOf(code);
  final total = r.bits.length + r.quiet * 2;
  final mod = whole ? max(1, (w / total).floor()).toDouble() : w / total;
  final x0 = whole ? x + ((w - total * mod) / 2).roundToDouble() + r.quiet * mod : x + r.quiet * mod;
  final paint = Paint()
    ..color = const Color(0xFF000000)
    ..isAntiAlias = false;
  for (var i = 0; i < r.bits.length;) {
    if (r.bits[i] != '1') {
      i++;
      continue;
    }
    var j = i;
    while (j < r.bits.length && r.bits[j] == '1') {
      j++;
    }
    s.canvas.drawRect(Rect.fromLTWH(x0 + i * mod, y, (j - i) * mod, h), paint);
    i = j;
  }
}

/// One label inside [x, y, w, h]: the lines of text, and the bars take the rest.
void _label(Sheet s, Map c, LabelItem it, double x, double y, double w, double h, double base, {required bool whole, required bool expiry}) {
  final padX = (whole ? 1.2 : 1.2) * _dpm, padY = (whole ? 1.2 : .8) * _dpm;
  final iw = w - padX * 2;
  TextPainter text(String v, double size, FontWeight weight, {int lines = 1, bool mono = false}) {
    final style = ink(size, weight, const Color(0xFF000000), 1.2);
    final p = TextPainter(text: TextSpan(text: v, style: style), textAlign: TextAlign.center, textDirection: mono ? TextDirection.ltr : directionOf(v), maxLines: lines, ellipsis: '…');
    p.layout(minWidth: iw, maxWidth: iw);
    return p;
  }

  List<TextPainter?> plan(double k) => [
        c['shop'] == true && str(c['shopName']).isNotEmpty ? text(str(c['shopName']), base * .8 * k, FontWeight.w700) : null,
        c['name'] == true && it.name.isNotEmpty ? text(it.name, base * k, FontWeight.w700, lines: k > .8 ? 2 : 1) : null,
        c['num'] == true ? text(it.code, base * .8 * k, FontWeight.w500, mono: true) : null,
        c['price'] == true && it.price > 0 ? text('${fmtNum(it.price)} د.ع', base * 1.05 * k, FontWeight.w800) : null,
        expiry && c['exp'] == true && it.expiry.isNotEmpty ? text('ينتهي ${it.expiry}', base * .75 * k, FontWeight.w500) : null,
      ];

  var k = 1.0;
  var parts = plan(k);
  double barsHeight() => h - padY * 2 - parts.fold(0.0, (a, p) => a + (p?.height ?? 0)) - 6;
  while (barsHeight() < h * .3 && k > .5) {
    for (final p in parts) {
      p?.dispose();
    }
    k -= .08;
    parts = plan(k);
  }
  final bh = max(12.0, barsHeight());
  var top = y + padY;
  void put(TextPainter? p) {
    if (p != null) top += s.put(p, x + padX, top);
  }

  s.canvas.save();
  s.canvas.clipRect(Rect.fromLTWH(x, y, w, h));
  put(parts[0]);
  put(parts[1]);
  _bars(s, it.code, x + padX, top + 3, iw, bh, whole: whole);
  top += bh + 6;
  put(parts[2]);
  put(parts[3]);
  put(parts[4]);
  s.canvas.restore();
}

Uint8List _rgb(Raster r) {
  final out = Uint8List(r.width * r.height * 3);
  for (var i = 0, j = 0; i < r.rgba.length; i += 4, j += 3) {
    out[j] = r.rgba[i];
    out[j + 1] = r.rgba[i + 1];
    out[j + 2] = r.rgba[i + 2];
  }
  return out;
}

Future<Rendered> _sheets(Map c, List<LabelItem?> slots) async {
  final g = sheetGeom(c);
  const width = 210 * _dpm, height = 297 * _dpm;
  final points = (g.h > 60 ? 15.0 : 10.0);
  final base = min(points, max(4.5, g.h * .26)) * 25.4 / 72 * _dpm;
  final ox = double.tryParse('${c['offX']}') ?? 0, oy = double.tryParse('${c['offY']}') ?? 0;
  final pages = <Raster>[];
  for (var first = 0; first < slots.length; first += g.per) {
    final s = Sheet(width);
    for (var i = 0; i < g.per && first + i < slots.length; i++) {
      final x = (g.ml + (i % g.cols) * (g.w + g.gx) + ox) * _dpm, y = (g.mt + (i ~/ g.cols) * (g.h + g.gy) + oy) * _dpm;
      if (c['guides'] == true) {
        s.canvas.drawRect(
            Rect.fromLTWH(x, y, g.w * _dpm, g.h * _dpm),
            Paint()
              ..style = PaintingStyle.stroke
              ..color = const Color(0xFF888888));
      }
      final it = slots[first + i];
      if (it != null) _label(s, c, it, x, y, g.w * _dpm, g.h * _dpm, base, whole: false, expiry: false);
    }
    pages.add(await s.finish(height: height));
  }
  return Rendered(
      preview: pages,
      images: [for (final r in pages) PdfImage(r.width, r.height, _rgb(r))],
      pages: [for (var i = 0; i < pages.length; i++) PdfPage(a4Width, a4Height, [PdfPlace(i, 0, 0, a4Width, a4Height)])],
      clipped: const [],
      paperMm: null);
}

Future<Rendered> _roll(Map c, List<LabelItem> list, int paper) async {
  final d = rollDims(c, paper);
  final rows = (list.length / d.cols).ceil();
  final rowH = d.h + d.gap;
  final s = Sheet(paper.toDouble());
  final left = max(0, ((paper - (d.cols * d.w + (d.cols - 1) * d.between)) / 2).round() + d.ox);
  final base = (d.h / 8).clamp(12, 30).toDouble();
  for (var i = 0; i < list.length; i++) {
    _label(s, c, list[i], (left + (i % d.cols) * (d.w + d.between)).toDouble(), ((i ~/ d.cols) * rowH).toDouble(), d.w.toDouble(), d.h.toDouble(), base, whole: true, expiry: true);
  }
  final r = await s.finish(height: (rows * rowH + d.tear).toDouble());
  return Rendered(
      preview: [r],
      images: [PdfImage(r.width, r.height, _rgb(r))],
      pages: [thermalPage(0, r.width, r.height)],
      clipped: const [],
      paperMm: (w: r.width / 8, h: r.height / 8),
      dots: r);
}

/// The labels of [items] as this phone's settings say; [paper] is the thermal
/// printer's width in dots.
Future<Rendered> renderLabels(Map c, List<LabelItem> items, {required int paper}) async {
  final list = [for (final it in items) for (var k = 0; k < labelCopies(c); k++) it];
  if (c['target'] == 'th') return _roll(c, list, paper);
  final per = sheetGeom(c).per;
  // the first labels of a used sheet are left empty
  final skip = intOf(c['start']).clamp(1, per) - 1;
  return _sheets(c, [...List<LabelItem?>.filled(skip, null), ...list]);
}

// The A4 pages: the captured #billSheet and the customer statement. Laid out at
// 780 logical pixels (the web captures at that width), painted at 2x.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../core/print/document.dart';
import '../../core/print/pdf.dart';
import 'canvas.dart';

const sheetWidth = 780.0;

/// A page of the statement: the same proportion as A4 inside its margins.
const sheetPageHeight = sheetWidth * (a4Height - 2 * a4Margin) / (a4Width - 2 * a4Margin);

const _navy = Color(0xFF0F1C38), _text = Color(0xFF111111), _muted = Color(0xFF475569), _cell = Color(0xFF94A3B8), _underline = Color(0xFF555555), _white = Color(0xFFFFFFFF);

class Painted {
  const Painted(this.pages, this.clipped);
  final List<Raster> pages;
  final List<String> clipped;
}

TextStyle _t(double size, [FontWeight weight = FontWeight.w600, Color color = _text]) => ink(size, weight, color, 1.4);

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

void _dashedBox(Canvas c, RRect r) {
  final paint = _stroke(_cell, 1.5);
  for (final m in (Path()..addRRect(r)).computeMetrics()) {
    for (var d = 0.0; d < m.length; d += 7) {
      c.drawPath(m.extractPath(d, d + 4), paint);
    }
  }
}

/// Logo, pharmacy lines on the right; the title box on the left.
void _letterhead(Sheet s, ui.Image logo, String shop, List<String> lines, String title, String under, {bool underlineSub = false}) {
  final c = s.canvas;
  final top = s.y;
  final box = RRect.fromRectAndRadius(Rect.fromLTWH(sheetWidth - 64, top + 2, 64, 64), const Radius.circular(12));
  c.save();
  c.clipRRect(box);
  c.drawImageRect(logo, Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()), box.outerRect, Paint()..filterQuality = FilterQuality.medium);
  c.restore();
  const textRight = sheetWidth - 64 - 14, textWidth = 480.0;
  var y = top;
  final name = s.text(TextSpan(text: shop, style: const TextStyle(fontFamily: 'ArefRuqaa', fontFamilyFallback: ['ArefRuqaaLatin', 'Tajawal'], fontSize: 27, fontWeight: FontWeight.w700, color: _navy, height: 1.25)), width: textWidth);
  y += s.put(name, textRight - textWidth, y);
  for (final l in lines) {
    y += s.put(s.text(TextSpan(text: l, style: _t(12.5, FontWeight.w400, _muted)), width: textWidth), textRight - textWidth, y);
  }
  // wider only for a title that would not fit on one line
  final measure = TextPainter(text: TextSpan(text: title, style: _t(20, FontWeight.w800, _navy)), textDirection: TextDirection.rtl)..layout();
  final boxWidth = math.max(176.0, measure.width + 28);
  measure.dispose();
  c.drawRRect(RRect.fromLTRBR(1, top + 1, boxWidth - 1, top + 41, const Radius.circular(8)), _stroke(_navy, 2));
  s.put(s.text(TextSpan(text: title, style: _t(20, FontWeight.w800, _navy)), width: boxWidth, align: TextAlign.center), 0, top + 7);
  final subHeight = s.put(s.text(TextSpan(text: under, style: _t(underlineSub ? 12.8 : 14, FontWeight.w800, underlineSub ? _text : _navy)), width: boxWidth, align: TextAlign.center), 0, top + 46);
  if (underlineSub) s.rule(0, boxWidth - 26, top + 46 + subHeight + 3, color: _cell);
  s.y = math.max(y, top + 68) + 12;
  s.rule(0, sheetWidth, s.y, color: _navy);
  s.rule(0, sheetWidth, s.y + 2, color: _navy);
  s.y += 3;
}

/// «label: value____» in [left, left+width]; returns its height.
double _field(Sheet s, String label, String value, double left, double width, {bool centered = false}) {
  final l = s.text(TextSpan(text: label, style: _t(13.6, FontWeight.w800)), width: width, shrink: true);
  final room = width - l.width - 8;
  final v = s.text(TextSpan(text: value.isEmpty ? ' ' : value, style: _t(15)), width: room - 8, align: centered ? TextAlign.center : TextAlign.right);
  final h = math.max(40.0, v.height + 14);
  final labelHeight = l.height;
  s.put(l, left + width - l.width, s.y + (h - labelHeight) / 2);
  s.put(v, left + 4, s.y + 6);
  s.rule(left, left + room, s.y + h - 1, color: _underline);
  return h;
}

/// The web shows «📅»; drawn here, as phones differ in their symbol fonts.
void _calendar(Canvas c, Offset at) {
  final p = _stroke(const Color(0xFF5B6B80), 1.2);
  c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(at.dx, at.dy + 1.5, 11, 10), const Radius.circular(2)), p);
  c.drawLine(at + const Offset(0, 5), at + const Offset(11, 5), p);
  c.drawLine(at + const Offset(3, 0), at + const Offset(3, 3), p);
  c.drawLine(at + const Offset(8, 0), at + const Offset(8, 3), p);
}

/// Column edges from the right: #, name, qty, price, total.
const _columns = [780.0, 746.0, 340.0, 210.0, 110.0, 0.0];

void _cells(Sheet s, double top, double height, Color color) {
  for (final x in _columns) {
    s.canvas.drawLine(Offset(x == 0 ? .5 : (x == sheetWidth ? x - .5 : x), top), Offset(x == 0 ? .5 : (x == sheetWidth ? x - .5 : x), top + height), _stroke(color, 1));
  }
  s.canvas.drawLine(Offset(0, top + height - .5), Offset(sheetWidth, top + height - .5), _stroke(color, 1));
}

Future<Painted> paintInvoice(List<Block> doc, {required ui.Image logo, ui.Image? signature, ui.Image? seal}) async {
  final s = Sheet(sheetWidth, scale: 2);
  final c = s.canvas;
  Block? one(String kind) => doc.where((b) => b.kind == kind).firstOrNull;
  List<Block> all(String kind) => [for (final b in doc) if (b.kind == kind) b];

  _letterhead(s, logo, one('shop')!.cell(0), [if (one('addr') != null) one('addr')!.cell(0), if (one('contact') != null) one('contact')!.cell(0)], one('title')!.cell(0), one('no')!.cell(0), underlineSub: true);

  final fields = all('field');
  s.y += 14;
  var h = _field(s, fields[0].cell(0), fields[0].cell(1), 206, sheetWidth - 206);
  h = math.max(h, _field(s, fields[1].cell(0), fields[1].cell(1), 0, 190, centered: true));
  s.y += h + 18;
  h = math.max(_field(s, fields[2].cell(0), fields[2].cell(1), 398, 382), _field(s, fields[3].cell(0), fields[3].cell(1), 0, 382));
  s.y += h + 8;

  // the table
  final head = one('head')!;
  c.drawRect(Rect.fromLTWH(0, s.y, sheetWidth, 36), Paint()..color = _navy);
  for (var i = 0; i < 5; i++) {
    s.put(s.text(TextSpan(text: head.cell(i), style: _t(13, FontWeight.w800, _white)), width: _columns[i] - _columns[i + 1], align: TextAlign.center), _columns[i + 1], s.y + 8);
  }
  s.y += 36;
  for (final row in all('row')) {
    final dir = directionOf(row.cell(1));
    final name = s.text(TextSpan(text: unbroken(row.cell(1)), style: _t(14.4)), width: _columns[1] - _columns[2] - 20, direction: dir, align: TextAlign.start);
    final exp = row.cell(2).isEmpty ? null : s.text(TextSpan(text: ltr(row.cell(2)), style: _t(12, FontWeight.w800, const Color(0xFF5B6B80))), width: 120, shrink: true);
    final nameHeight = name.height;
    final height = math.max(37.0, nameHeight + 12 + (exp == null ? 0 : exp.height + 2));
    s.put(name, _columns[2] + 10, s.y + 6);
    if (exp != null) {
      final ew = exp.width;
      _calendar(c, Offset(_columns[1] - 10 - 11, s.y + 8 + nameHeight + 2));
      s.put(exp, _columns[1] - 10 - 16 - ew, s.y + 8 + nameHeight);
    }
    for (final (i, column) in const [(0, 0), (3, 2), (4, 3), (5, 4)]) {
      final price = column == 3;
      final p = s.text(TextSpan(text: row.cell(i), style: _t(14.4, column == 4 ? FontWeight.w800 : FontWeight.w700)), width: _columns[column] - _columns[column + 1] - 12, align: price ? TextAlign.right : TextAlign.center);
      final ph = p.height;
      s.put(p, _columns[column + 1] + 6, s.y + (height - ph) / 2);
    }
    _cells(s, s.y, height, _cell);
    s.y += height;
  }

  // totals, against the right edge
  s.y += 12;
  const boxLeft = sheetWidth - 330;
  final top = s.y;
  // the navy row stays inside the rounded corners, as in the web
  final totals = all('trow').length;
  final foot = top + [for (final r in all('trow')) r.cell(0) == 'المبلغ الكلي' ? 40.0 : 37.0].fold(0.0, (a, b) => a + b);
  c.save();
  c.clipRRect(RRect.fromLTRBR(boxLeft, top, sheetWidth, foot, const Radius.circular(8)));
  for (final (i, row) in all('trow').indexed) {
    final grand = row.cell(0) == 'المبلغ الكلي';
    final style = _t(grand ? 16.8 : 15, grand ? FontWeight.w800 : FontWeight.w700, grand ? _white : _text);
    final height = grand ? 40.0 : 37.0;
    if (grand) c.drawRect(Rect.fromLTWH(boxLeft, s.y, 330, height), Paint()..color = _navy);
    final l = s.text(TextSpan(text: row.cell(0), style: style), width: 180, shrink: true);
    final v = s.text(TextSpan(text: row.cell(1), style: style), width: 160, shrink: true);
    final lw = l.width, lh = l.height;
    s.put(l, sheetWidth - 12 - lw, s.y + (height - lh) / 2);
    s.put(v, boxLeft + 16, s.y + (height - lh) / 2);
    s.y += height;
    if (i + 1 < totals) s.rule(boxLeft, sheetWidth, s.y - 1, color: const Color(0xFFD5DBE6));
  }
  c.restore();
  c.drawRRect(RRect.fromLTRBR(boxLeft + .75, top, sheetWidth - .75, s.y, const Radius.circular(8)), _stroke(_navy, 1.5));

  final words = one('words');
  if (words != null) {
    s.y += 10;
    final at = words.cell(0).indexOf(':') + 1;
    s.y += s.put(s.text(TextSpan(children: [TextSpan(text: words.cell(0).substring(0, at), style: _t(13.6, FontWeight.w800, _navy)), TextSpan(text: words.cell(0).substring(at), style: _t(13.6, FontWeight.w700, const Color(0xFF334155)))])), 0, s.y);
  }
  s.y += 8;
  s.y += _field(s, fields[4].cell(0), fields[4].cell(1), 0, sheetWidth);

  // signature and stamp: this phone's pictures, or empty boxes to sign by hand
  s.y += 26;
  final signs = all('sign');
  for (var i = 0; i < 2; i++) {
    final left = i == 0 ? 400.0 : 0.0;
    _dashedBox(c, RRect.fromRectAndRadius(Rect.fromLTWH(left + .75, s.y, 378.5, 96), const Radius.circular(10)));
    final picture = signs[i].cell(0).contains('توقيع') ? signature : seal;
    if (picture != null) paintImage(canvas: c, rect: Rect.fromLTWH(left + 8, s.y + 6, 364, 84), image: picture, fit: BoxFit.contain);
    s.put(s.text(TextSpan(text: signs[i].cell(0), style: _t(13.6, FontWeight.w800, _navy)), width: 380, align: TextAlign.center), left, s.y + 102);
  }
  s.y += 126;
  if (one('ret') != null) {
    s.y += 12;
    s.line(one('ret')!.cell(0), _t(12.5, FontWeight.w700, const Color(0xFF334155)));
  }
  if (one('foot') != null) {
    s.y += 16;
    s.rule(0, sheetWidth, s.y, color: const Color(0xFFCBD5E1));
    s.y += 9;
    s.line(one('foot')!.cell(0), _t(12.5, FontWeight.w400, _muted));
  }
  s.y += 4;

  final stamp = one('cancelled');
  if (stamp != null) {
    const red = Color(0x38B91C1C);
    final p = s.text(TextSpan(text: stamp.cell(0), style: ink(80, FontWeight.w800, red, 1.4)), width: 500, shrink: true);
    final w = p.width + 56, ph = p.height;
    c.save();
    c.translate(sheetWidth / 2, s.y * .38);
    c.rotate(-18 * math.pi / 180);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w + 16, height: ph + 16), const Radius.circular(18)), _stroke(red, 8));
    s.put(p, -p.width / 2, -ph / 2);
    c.restore();
  }
  return Painted([await s.finish()], s.clipped);
}

/// The statement, page by page: the table header repeats and no row is cut.
Future<Painted> paintStatement(List<Block> doc, {required ui.Image logo}) async {
  const edges = [780.0, 650.0, 420.0, 263.0, 108.0, 0.0];
  Block one(String kind) => doc.firstWhere((b) => b.kind == kind);
  final rows = [for (final b in doc) if (b.kind == 'tr') b];
  final header = rows.first, total = rows.last, body = rows.sublist(1, rows.length - 1);
  final pages = <Raster>[];
  final clipped = <String>[];
  var s = Sheet(sheetWidth, scale: 2);
  var tableTop = 0.0;

  double measure(Block row) {
    var h = 0.0;
    final width = row == total ? edges[0] - edges[2] : edges[1] - edges[2];
    final p = s.text(TextSpan(text: row.cell(row == total ? 0 : 1), style: _t(12.8, FontWeight.w700)), width: width - 10);
    h = p.height;
    p.dispose();
    return math.max(31.0, h + 12);
  }

  void cells(List<double> xs, double height) {
    final paint = _stroke(_cell, 1);
    for (final x in xs) {
      final at = x == 0 ? .5 : (x == sheetWidth ? x - .5 : x);
      s.canvas.drawLine(Offset(at, s.y), Offset(at, s.y + height), paint);
    }
    s.canvas.drawLine(Offset(0, s.y + height - .5), Offset(sheetWidth, s.y + height - .5), paint);
  }

  void drawRow(Block row, double height, {bool head = false, bool foot = false}) {
    if (head) s.canvas.drawRect(Rect.fromLTWH(0, s.y, sheetWidth, height), Paint()..color = _navy);
    if (foot) s.canvas.drawRect(Rect.fromLTWH(0, s.y, sheetWidth, height), Paint()..color = const Color(0xFFEEF2F8));
    final style = _t(12.8, head || foot ? FontWeight.w800 : FontWeight.w600, head ? _white : _navy);
    // the totals label spans the date and description columns
    final xs = foot ? [edges[0], ...edges.sublist(2)] : edges;
    for (var i = 0; i < xs.length - 1; i++) {
      final p = s.text(TextSpan(text: row.cell(i), style: style), width: xs[i] - xs[i + 1] - 10, align: TextAlign.center);
      final ph = p.height;
      s.put(p, xs[i + 1] + 5, s.y + (height - ph) / 2);
    }
    cells(xs, height);
    s.y += height;
  }

  Future<void> newPage() async {
    pages.add(await s.finish(height: sheetPageHeight));
    clipped.addAll(s.clipped);
    s = Sheet(sheetWidth, scale: 2);
    drawRow(header, 33, head: true);
    tableTop = s.y;
  }

  _letterhead(s, logo, one('shop').cell(0), [for (final b in doc) if (b.kind == 'line') b.cell(0)], one('title').cell(0), one('date').cell(0));
  s.y += 8;
  s.line(one('name').cell(0), _t(15, FontWeight.w800, _navy));
  s.y += 8;
  drawRow(header, 33, head: true);
  tableTop = s.y;
  for (final row in body) {
    final h = measure(row);
    if (s.y + h > sheetPageHeight && s.y > tableTop) await newPage();
    drawRow(row, h);
  }
  // the totals and what is owed stay together
  if (s.y + 70 > sheetPageHeight) await newPage();
  drawRow(total, measure(total), foot: true);
  s.y += 10;
  s.line(one('due').cell(0), _t(15, FontWeight.w800, _navy), align: TextAlign.right);
  pages.add(await s.finish(height: sheetPageHeight));
  clipped.addAll(s.clipped);
  return Painted(pages, clipped);
}

/// «الملخص المالي»: nothing is cut between pages, and a table's rows go on
/// under its head again.
Future<Painted> paintSummary(List<Block> doc, {required ui.Image logo}) async {
  Block one(String kind) => doc.firstWhere((b) => b.kind == kind);
  List<Block> all(String kind) => [for (final b in doc) if (b.kind == kind) b];
  final pages = <Raster>[];
  final clipped = <String>[];
  var s = Sheet(sheetWidth, scale: 2);

  Future<bool> room(double h) async {
    if (s.y + h <= sheetPageHeight) return false;
    pages.add(await s.finish(height: sheetPageHeight));
    clipped.addAll(s.clipped);
    s = Sheet(sheetWidth, scale: 2);
    return true;
  }

  /// A row of cells from the right; [xs] are its edges.
  void row(List<String> cells, List<double> xs, double height, {Color? fill, Color color = _text, FontWeight weight = FontWeight.w600, TextAlign align = TextAlign.center}) {
    if (fill != null) s.canvas.drawRect(Rect.fromLTWH(xs.last, s.y, xs.first - xs.last, height), Paint()..color = fill);
    for (var i = 0; i < cells.length; i++) {
      // one line always: a long word or number is set smaller, and a minus stays at its left
      final w = xs[i] - xs[i + 1] - 16;
      final t = cells[i].startsWith('-') ? '\u200E${cells[i]}' : cells[i];
      var size = 13.0;
      while (size > 8) {
        final m = TextPainter(text: TextSpan(text: t, style: _t(size, weight, color)), textDirection: TextDirection.rtl)..layout();
        final wide = m.width;
        m.dispose();
        if (wide <= w) break;
        size -= .5;
      }
      final p = s.text(TextSpan(text: t, style: _t(size, weight, color)), width: w, align: align);
      final ph = p.height;
      s.put(p, xs[i + 1] + 8, s.y + (height - ph) / 2);
    }
    for (final x in xs) {
      s.canvas.drawLine(Offset(x, s.y), Offset(x, s.y + height), _stroke(_cell, 1));
    }
    s.rule(xs.last, xs.first, s.y, color: _cell);
    s.rule(xs.last, xs.first, s.y + height - 1, color: _cell);
    s.y += height;
  }

  _letterhead(s, logo, one('shop').cell(0), [for (final b in all('line')) b.cell(0)], one('title').cell(0), one('date').cell(0));
  s.y += 14;

  // the months' table; «الحسابات الختامية» has none
  for (final head in all('head')) {
    final n = head.cells.length;
    final months = [for (var i = 0; i <= n; i++) sheetWidth - sheetWidth * i / n];
    row(head.cells, months, 30, fill: _navy, color: _white, weight: FontWeight.w800);
    for (final b in all('month')) {
      row(b.cells, months, 28);
    }
    row(one('foot').cells, months, 30, fill: const Color(0xFFEEF2F8), weight: FontWeight.w800);
  }

  // in the order of [doc]; the small tables go two to a line, the first at the right
  const half = (sheetWidth - 12) / 2;
  const pairs = [sheetWidth, 220.0, 0.0];
  var cap = '', side = 0, top = 0.0;
  for (final b in doc) {
    if (b.kind != 'box') side = 0;
    if (b.kind == 'box' && b.cells.length > 2) {
      side = 0;
      const cols = [sheetWidth, 260.0, 0.0];
      await room(90);
      s.y += 10;
      row([b.cell(0)], const [sheetWidth, 0], 28, fill: const Color(0xFFE2E8F0), color: _navy, weight: FontWeight.w800);
      for (var i = 2; i + 1 < b.cells.length; i += 2) {
        if (await room(29)) row([b.cell(0)], const [sheetWidth, 0], 28, fill: const Color(0xFFE2E8F0), color: _navy, weight: FontWeight.w800);
        row([b.cell(i), b.cell(i + 1)], cols, 29);
      }
      row(['المجموع', b.cell(1)], cols, 30, weight: FontWeight.w800);
    } else if (b.kind == 'box') {
      if (side == 0) {
        await room(70);
        s.y += 10;
        top = s.y;
      }
      final xs = side == 0 ? [sheetWidth, sheetWidth - half] : [half, 0.0];
      s.y = top;
      row([b.cell(0)], xs, 28, fill: const Color(0xFFE2E8F0), color: _navy, weight: FontWeight.w800);
      row([b.cell(1)], xs, 30, weight: FontWeight.w800);
      side = 1 - side;
    } else if (b.kind == 'cap') {
      cap = b.cell(0);
      await room(90);
      s.y += 14;
      row([cap], const [sheetWidth, 0], 30, fill: _navy, color: _white, weight: FontWeight.w800);
    } else if (b.kind == 'pair') {
      if (await room(29)) row([cap], const [sheetWidth, 0], 30, fill: _navy, color: _white, weight: FontWeight.w800);
      row([b.cell(0), b.cell(1)], pairs, 29, align: TextAlign.right);
    } else if (b.kind == 'verdict') {
      await room(56);
      s.y += 14;
      row([b.cell(0)], const [sheetWidth, 0], 40, color: _navy, weight: FontWeight.w800);
    }
  }
  pages.add(await s.finish(height: sheetPageHeight));
  clipped.addAll(s.clipped);
  return Painted(pages, clipped);
}

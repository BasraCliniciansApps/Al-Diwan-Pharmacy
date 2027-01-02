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
    final p = s.text(TextSpan(text: row.cell(row == total ? 0 : 1), style: _t(12.8, FontWeight.w400)), width: width - 10);
    h = p.height;
    p.dispose();
    return math.max(34.0, h + 12);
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
    final style = _t(12.8, head || foot ? FontWeight.w800 : FontWeight.w400, head ? _white : _navy);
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
  void row(List<String> cells, List<double> xs, double height, {Color? fill, Color color = _text, FontWeight weight = FontWeight.w400, TextAlign align = TextAlign.center}) {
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
    // on the line of the row above, so the two make one
    s.rule(xs.last, xs.first, s.y - 1, color: _cell);
    s.rule(xs.last, xs.first, s.y + height - 1, color: _cell);
    s.y += height;
  }

  _letterhead(s, logo, one('shop').cell(0), [for (final b in all('line')) b.cell(0)], one('title').cell(0), one('date').cell(0));
  s.y += 14;

  // the months' table; «الحسابات الختامية» has none
  for (final head in all('head')) {
    final n = head.cells.length;
    // the web's widths for its three columns: the month narrow, the orders wide
    final months = n == 3 ? const [sheetWidth, sheetWidth * .753, sheetWidth * .317, 0.0] : [for (var i = 0; i <= n; i++) sheetWidth - sheetWidth * i / n];
    row(head.cells, months, 36, fill: _navy, color: _white, weight: FontWeight.w800);
    for (final b in all('month')) {
      row(b.cells, months, 34);
    }
    row(one('foot').cells, months, 34, fill: const Color(0xFFEEF2F8), weight: FontWeight.w800);
  }

  // in the order of [doc]; the small tables go two to a line, the first at the right
  const half = (sheetWidth - 12) / 2;
  const pairs = [sheetWidth, sheetWidth * .2, 0.0];
  // the lines the web sets in bold
  const strong = {'كلفة البضاعة المباعة', 'صافي مبيعات الصيدلية', 'صافي الربح'};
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
        if (await room(34)) row([b.cell(0)], const [sheetWidth, 0], 28, fill: const Color(0xFFE2E8F0), color: _navy, weight: FontWeight.w800);
        row([b.cell(i), b.cell(i + 1)], cols, 34);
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
      row([b.cell(1)], xs, 34, weight: FontWeight.w800);
      side = 1 - side;
    } else if (b.kind == 'cap') {
      cap = b.cell(0);
      await room(90);
      s.y += 14;
      row([cap], const [sheetWidth, 0], 30, fill: _navy, color: _white, weight: FontWeight.w800);
    } else if (b.kind == 'pair') {
      if (await room(34)) row([cap], const [sheetWidth, 0], 30, fill: _navy, color: _white, weight: FontWeight.w800);
      row([b.cell(0), b.cell(1)], pairs, 34, weight: strong.any((x) => b.cell(0) == x || b.cell(0).startsWith('$x ')) || b.cell(0) == 'الربح' ? FontWeight.w800 : FontWeight.w400);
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

/// The web's registers (reports.dart): every table's columns as wide as their
/// cells need and then share the sheet, its head again on a new page.
Future<Painted> paintReport(List<Block> doc, {required ui.Image logo}) async {
  Block? one(String kind) => doc.where((b) => b.kind == kind).firstOrNull;
  final pages = <Raster>[];
  final clipped = <String>[];
  var s = Sheet(sheetWidth, scale: 2);
  const rowKinds = {'tr', 'grp', 'adj', 'sub', 'tfoot'};

  Future<void> newPage() async {
    pages.add(await s.finish(height: sheetPageHeight));
    clipped.addAll(s.clipped);
    s = Sheet(sheetWidth, scale: 2);
  }

  TextStyle style(String kind, bool seq) => switch (kind) {
        'thead' => _t(12.8, FontWeight.w700, _white),
        'grp' || 'tfoot' => _t(12.8, FontWeight.w800, _navy),
        'sub' => _t(12, FontWeight.w400, _muted),
        _ => _t(12.8, seq ? FontWeight.w700 : FontWeight.w400),
      };

  /// How many columns the cell at [i] takes.
  int span(Block b, int i) {
    var n = 1;
    while (i + n < b.cells.length && b.cells[i + n] == '\u0000') {
      n++;
    }
    return n;
  }

  double natural(String text, TextStyle st) {
    final p = TextPainter(text: TextSpan(text: text, style: st), textDirection: TextDirection.rtl)..layout();
    final w = p.width;
    p.dispose();
    return w;
  }

  List<double> edgesOf(List<Block> table) {
    final n = table.first.cells.length;
    final want = List<double>.filled(n, 22);
    for (final b in table) {
      for (var i = 0; i < n && i < b.cells.length; i++) {
        if (b.cells[i] == '\u0000' || span(b, i) > 1) continue;
        want[i] = math.max(want[i], natural(b.cells[i], style(b.kind, i == 0 && table.first.cells[0] == '#')) + 14);
      }
    }
    final total = want.fold(0.0, (a, b) => a + b);
    if (total <= sheetWidth) {
      for (var i = 0; i < n; i++) {
        want[i] *= sheetWidth / total;
      }
    } else {
      // too wide: the widest columns give way and their words wrap
      var lo = 0.0, hi = sheetWidth;
      for (var k = 0; k < 40; k++) {
        final cap = (lo + hi) / 2;
        want.fold(0.0, (a, w) => a + math.min(w, cap)) > sheetWidth ? hi = cap : lo = cap;
      }
      for (var i = 0; i < n; i++) {
        want[i] = math.min(want[i], lo);
      }
    }
    final xs = [sheetWidth];
    for (final w in want) {
      xs.add(xs.last - w);
    }
    xs[n] = 0;
    return xs;
  }

  /// The height of the row, or (with [draw]) the row itself.
  double row(Block b, List<double> xs, bool numbered, {bool draw = false}) {
    final texts = <(TextPainter, double, double, bool)>[];
    var tallest = 0.0;
    for (var i = 0; i < b.cells.length && i < xs.length - 1; i++) {
      if (b.cells[i] == '\u0000') continue;
      final n = span(b, i);
      final left = xs[math.min(i + n, xs.length - 1)];
      final width = xs[i] - left - 10;
      final tick = b.cells[i] == '✓';
      final t = b.cells[i].startsWith('-') ? '\u200E${b.cells[i]}' : b.cells[i];
      final p = s.text(TextSpan(text: tick ? '' : t, style: style(b.kind, i == 0 && numbered)), width: width, align: TextAlign.center);
      tallest = math.max(tallest, p.height);
      texts.add((p, left, xs[i] - left, tick));
    }
    final head = b.kind == 'thead';
    final height = math.max(head ? 38.0 : 37.0, tallest + 14);
    if (!draw) {
      for (final (p, _, _, _) in texts) {
        p.dispose();
      }
      return height;
    }
    final fill = switch (b.kind) { 'thead' => _navy, 'grp' || 'tfoot' => const Color(0xFFEEF2F8), 'adj' => const Color(0xFFFFF7ED), 'sub' => const Color(0xFFFAFBFD), _ => null };
    if (fill != null) s.canvas.drawRect(Rect.fromLTWH(0, s.y, sheetWidth, height), Paint()..color = fill);
    for (final (p, left, width, tick) in texts) {
      if (tick) {
        // the font has no ✓
        final mid = Offset(left + width / 2, s.y + height / 2);
        final path = Path()
          ..moveTo(mid.dx - 5, mid.dy)
          ..lineTo(mid.dx - 1.5, mid.dy + 3.5)
          ..lineTo(mid.dx + 5, mid.dy - 4);
        s.canvas.drawPath(path, _stroke(head ? _white : const Color(0xFF047857), 1.6));
        p.dispose();
      } else {
        final h = p.height;
        s.put(p, left + 5, s.y + (height - h) / 2);
      }
      for (final x in [left, left + width]) {
        final at = x < 1 ? .5 : (x > sheetWidth - 1 ? sheetWidth - .5 : x);
        s.canvas.drawLine(Offset(at, s.y), Offset(at, s.y + height), _stroke(head ? _navy : _cell, 1));
      }
    }
    s.rule(0, sheetWidth, s.y + height - .5, color: head ? _navy : _cell);
    s.y += height;
    return height;
  }

  _letterhead(s, logo, one('shop')!.cell(0), [for (final b in doc) if (b.kind == 'line') b.cell(0)], one('title')!.cell(0), one('date')!.cell(0));
  s.y += 6;

  for (var at = 0; at < doc.length; at++) {
    final b = doc[at];
    switch (b.kind) {
      case 'thead':
        final table = [b, ...doc.skip(at + 1).takeWhile((x) => rowKinds.contains(x.kind))];
        final xs = edgesOf(table);
        final numbered = b.cells[0] == '#';
        // a head is never the last thing on a page
        if (s.y + 38 + (table.length > 1 ? row(table[1], xs, numbered) : 0) > sheetPageHeight) await newPage();
        row(b, xs, numbered, draw: true);
        for (final r in table.skip(1)) {
          if (s.y + row(r, xs, numbered) > sheetPageHeight) {
            await newPage();
            row(b, xs, numbered, draw: true);
          }
          row(r, xs, numbered, draw: true);
        }
        at += table.length - 1;
        s.y += 8;
      case 'page':
        await newPage();
      case 'h':
        if (s.y + 110 > sheetPageHeight) await newPage();
        s.y += 4;
        s.line(b.cell(0), _t(14.4, FontWeight.w700, _navy), align: TextAlign.right);
        s.y += 4;
      case 'grand':
        if (s.y + 90 > sheetPageHeight) await newPage();
        s.y += 6;
        const left = sheetWidth - 330;
        s.canvas.drawRRect(RRect.fromLTRBR(left, s.y, sheetWidth, s.y + 40, const Radius.circular(8)), Paint()..color = _navy);
        final label = s.text(TextSpan(text: b.cell(0), style: _t(16.8, FontWeight.w800, _white)), width: 180, shrink: true);
        final lw = label.width, lh = label.height;
        s.put(label, sheetWidth - 12 - lw, s.y + (40 - lh) / 2);
        final value = s.text(TextSpan(text: b.cell(1), style: _t(16.8, FontWeight.w800, _white)), width: 170, shrink: true);
        s.put(value, left + 12, s.y + (40 - lh) / 2);
        s.y += 40;
      case 'words':
        if (s.y + 50 > sheetPageHeight) await newPage();
        s.y += 10;
        s.line(b.cell(0), _t(13.6, FontWeight.w700, const Color(0xFF334155)), align: TextAlign.right);
    }
  }
  pages.add(await s.finish(height: sheetPageHeight));
  clipped.addAll(s.clipped);
  return Painted(pages, clipped);
}

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'a4_render.dart';
import 'a4_view.dart';
import 'print_service.dart';
import 'win_printer.dart';

/// رسم صفحة A4 مباشرة على لوحة بإحداثيات المليمتر، ثم تحويلها لصورة للطباعة أو PDF.
Future<A4Page> paintA4(int dpi, void Function(Canvas c) paint) async {
  final w = (210 / 25.4 * dpi).round(), h = (297 / 25.4 * dpi).round();
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
  c.scale(dpi / 25.4);
  paint(c);
  final img = await rec.endRecording().toImage(w, h);
  final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  img.dispose();
  return A4Page(w, h, Uint8List.fromList(bytes));
}

/// نص داخل مستطيل بالمليمتر (حجم الخط بالنقاط). يرجع ارتفاعه.
double paintText(Canvas c, String s, Rect box, {double pt = 10, bool bold = false, TextAlign align = TextAlign.center, TextDirection? dir, int maxLines = 1}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(fontFamily: 'packages/diwan_ui/Tajawal', fontSize: pt * 25.4 / 72, height: 1.2, color: const Color(0xFF000000), fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
    textDirection: dir ?? (RegExp(r'[\u0600-\u06FF]').hasMatch(s) ? TextDirection.rtl : TextDirection.ltr),
    textAlign: align,
    maxLines: maxLines,
    ellipsis: '…',
  )..layout(minWidth: box.width, maxWidth: box.width);
  tp.paint(c, box.topLeft);
  return tp.height;
}

/// حفظ الصفحات PDF في المستندات وفتحه.
Future<String> saveA4Pdf(String name, List<A4Page> pages) async {
  final dir = pdfDir();
  await dir.create(recursive: true);
  final f = File('${dir.path}\\${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.pdf');
  await f.writeAsBytes(buildPdf(pages));
  await Process.run('cmd', ['/c', 'start', '', f.path]);
  return f.path;
}

/// طباعة على طابعة A4 المختارة في إعدادات الطباعة (أو الافتراضية).
Future<void> printA4Pages(String docName, List<A4Page> pages) async {
  final s = await PrintSettings.load();
  final name = s.a4Printer ?? WinPrinter.defaultPrinter();
  if (name == null) throw PrinterError('لم تُحدَّد طابعة A4. افتح إعدادات الطباعة واخترها.');
  WinPrinter.printPages(name, [for (final p in pages) (w: p.w, h: p.h, rgba: p.rgba)], docName: docName);
}

/// جداول تقرير على صفحات A4: أقسام بعنوان ورأس وأسطر. [widths] بالملم ومجموعها 190.
Future<List<A4Page>> paintA4Tables(String title, List<({String name, List<String> head, List<List<String>> rows})> sections, List<double> widths) async {
  const rowH = 6.4, perPage = 40;
  final lines = <({String kind, List<String> cells})>[];
  for (final s in sections) {
    if (s.name.isNotEmpty) lines.add((kind: 'name', cells: [s.name]));
    if (s.head.isNotEmpty) lines.add((kind: 'head', cells: s.head));
    for (final r in s.rows) {
      lines.add((kind: 'row', cells: r));
    }
  }
  final pages = <A4Page>[];
  for (var at = 0; at < lines.length; at += perPage) {
    final part = lines.skip(at).take(perPage).toList();
    final no = pages.length + 1, of = (lines.length / perPage).ceil();
    pages.add(await paintA4(200, (c) {
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.2
        ..color = const Color(0xFF777777);
      paintText(c, title, const Rect.fromLTWH(10, 10, 190, 8), pt: 14, bold: true);
      paintText(c, '$no / $of', const Rect.fromLTWH(10, 283, 190, 6), pt: 8, dir: TextDirection.ltr);
      var y = 22.0;
      for (final l in part) {
        if (l.kind == 'name') {
          paintText(c, l.cells[0], Rect.fromLTWH(10, y + 1, 190, rowH), pt: 11, bold: true, align: TextAlign.right, dir: TextDirection.rtl);
        } else {
          var right = 200.0;
          for (var i = 0; i < widths.length && i < l.cells.length; i++) {
            final box = Rect.fromLTWH(right - widths[i], y, widths[i], rowH);
            c.drawRect(box, line);
            paintText(c, l.cells[i], box.deflate(0.8).translate(0, 0.3), pt: 9, bold: l.kind == 'head', align: TextAlign.center, dir: TextDirection.rtl);
            right -= widths[i];
          }
        }
        y += rowH;
      }
    }));
  }
  return pages;
}

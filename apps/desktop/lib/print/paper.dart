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

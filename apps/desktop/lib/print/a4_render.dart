import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'a4_view.dart';
import 'receipt_view.dart';

ui.Image? _a4Logo;
Future<ui.Image> _logo() async {
  if (_a4Logo != null) return _a4Logo!;
  final data = await rootBundle.load('packages/diwan_ui/images/logo.jpg');
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: 256, targetHeight: 256);
  return _a4Logo = (await codec.getNextFrame()).image;
}

/// يرسم الفاتورة بتصميم A4 ويقطعها إلى صفحات (210×297 ملم) بدقة [scale]. صفحة واحدة غالباً.
Future<List<A4Page>> renderA4(BuildContext context, ReceiptData data, {double scale = 2.0}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final key = GlobalKey();
  final logo = await _logo();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -20000,
      top: 0,
      width: kA4W,
      child: UnconstrainedBox(
        alignment: Alignment.topLeft,
        constrainedAxis: Axis.horizontal,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.noScaling, devicePixelRatio: 1),
          child: RepaintBoundary(key: key, child: A4View(data: data, logo: logo)),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final full = await b.toImage(pixelRatio: scale);
    final pw = full.width, ph = (kA4H * scale).round();
    final n = (full.height / ph - 0.02).ceil().clamp(1, 40);
    final pages = <A4Page>[];
    for (var i = 0; i < n; i++) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      c.drawRect(Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
      c.drawImage(full, Offset(0, -i * ph.toDouble()), Paint());
      final img = await rec.endRecording().toImage(pw, ph);
      final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      pages.add(A4Page(pw, ph, bytes));
    }
    return pages;
  } finally {
    entry.remove();
  }
}

/// PDF بصفحات صور (A4: 595.28×841.89 نقطة). بلا مكتبات: كل صفحة صورة RGB مضغوطة بـ Flate.
Uint8List buildPdf(List<A4Page> pages) {
  final out = BytesBuilder();
  final offs = <int>[];
  var len = 0;
  void w(List<int> b) {
    out.add(b);
    len += b.length;
  }

  void ws(String s) => w(s.codeUnits);
  void obj(int id, void Function() body) {
    offs.add(len);
    ws('$id 0 obj\n');
    body();
    ws('\nendobj\n');
  }

  ws('%PDF-1.4\n');
  w([0x25, 0xE2, 0xE3, 0xCF, 0xD3, 10]);
  final n = pages.length;
  // الأرقام: 1 الكتالوج، 2 الصفحات، ثم لكل صفحة (صفحة، محتوى، صورة)
  obj(1, () => ws('<< /Type /Catalog /Pages 2 0 R >>'));
  obj(2, () => ws('<< /Type /Pages /Count $n /Kids [${[for (var i = 0; i < n; i++) '${3 + i * 3} 0 R'].join(' ')}] >>'));
  for (var i = 0; i < n; i++) {
    final pid = 3 + i * 3, cid = pid + 1, iid = pid + 2;
    obj(pid, () => ws('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] /Resources << /XObject << /Im0 $iid 0 R >> >> /Contents $cid 0 R >>'));
    const content = 'q 595.28 0 0 841.89 0 0 cm /Im0 Do Q';
    obj(cid, () {
      ws('<< /Length ${content.length} >>\nstream\n$content\nendstream');
    });
    final p = pages[i];
    final rgb = Uint8List(p.w * p.h * 3);
    for (var s = 0, d = 0; s < p.rgba.length; s += 4) {
      rgb[d++] = p.rgba[s];
      rgb[d++] = p.rgba[s + 1];
      rgb[d++] = p.rgba[s + 2];
    }
    final z = ZLibCodec(level: 6).encode(rgb);
    obj(iid, () {
      ws('<< /Type /XObject /Subtype /Image /Width ${p.w} /Height ${p.h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${z.length} >>\nstream\n');
      w(z);
      ws('\nendstream');
    });
  }
  final xref = len;
  ws('xref\n0 ${offs.length + 1}\n0000000000 65535 f \n');
  for (final o in offs) {
    ws('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  ws('trailer\n<< /Size ${offs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF');
  return out.takeBytes();
}

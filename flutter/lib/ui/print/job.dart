// From an invoice or a statement to pixels and a PDF. Nothing here reads or
// writes the cloud.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/print/document.dart';
import '../../core/print/escpos.dart';
import '../../core/print/pdf.dart';
import 'canvas.dart';
import 'receipt.dart';
import 'sheets.dart';

/// Per phone: they survive logout.
class PrintSettings {
  const PrintSettings({this.a4 = false, this.width = 576, this.previewFirst = false, this.bt, this.usb});
  final bool a4, previewFirst;
  final int width;

  /// The chosen thermal printer of each connection.
  final PrinterDevice? bt, usb;

  PrinterDevice? device(Link link) => link == Link.bt ? bt : usb;

  PrintSettings copy({bool? a4, int? width, bool? previewFirst, PrinterDevice? bt, PrinterDevice? usb}) =>
      PrintSettings(a4: a4 ?? this.a4, width: width ?? this.width, previewFirst: previewFirst ?? this.previewFirst, bt: bt ?? this.bt, usb: usb ?? this.usb);

  PrintSettings withDevice(Link link, PrinterDevice d) => link == Link.bt ? copy(bt: d) : copy(usb: d);
}

/// Direct ESC/POS connections, as in the web's Android app.
enum Link { bt, usb }

class PrinterDevice {
  const PrinterDevice(this.key, this.name);

  /// Bluetooth address, or USB vendor:product.
  final String key;
  final String name;
}

/// What went wrong with a thermal printer, in the words shown to the user.
class PrinterError implements Exception {
  const PrinterError(this.code, [this.detail = '']);
  final String code, detail;

  String message(Link link) => switch (code) {
        'permission' => 'لم يُمنح التطبيق إذن البلوتوث. اسمح به من إعدادات الهاتف ثم أعد المحاولة.',
        'off' => 'البلوتوث مغلق. شغّله ثم أعد المحاولة.',
        'unsupported' => link == Link.bt ? 'هذا الهاتف لا يدعم البلوتوث.' : 'هذا الهاتف لا يدعم توصيل أجهزة USB.',
        'notfound' => link == Link.bt
            ? 'الطابعة المحفوظة غير مقترنة بالهاتف. اقرنها من إعدادات البلوتوث، أو اختر غيرها من «إعدادات الطباعة».'
            : 'الطابعة غير متصلة بكابل USB. تحقّق من محوّل OTG والكابل وتشغيل الطابعة.',
        'usbdenied' => 'لم يُمنح إذن USB للطابعة.',
        'connect' => link == Link.bt
            ? 'تعذّر الاتصال بالطابعة. تأكد من تشغيلها وقربها، وأنها غير متصلة بهاتف آخر.'
            : 'تعذّر فتح الاتصال بالطابعة. أعد وصل الكابل ثم حاول.',
        'send' => 'انقطع الإرسال إلى الطابعة. تحقّق من الورق والاتصال، وانظر ما طُبع قبل إعادة المحاولة.',
        'busy' => 'توجد طباعة جارية، انتظر حتى تنتهي.',
        _ => 'تعذّرت الطباعة.',
      };

  @override
  String toString() => 'PrinterError($code $detail)';
}

/// What is shown and what goes into the file: the same pixels.
class Rendered {
  const Rendered({required this.preview, required this.images, required this.pages, required this.clipped, required this.paperMm, this.dots});
  final List<Raster> preview;
  final List<PdfImage> images;
  final List<PdfPage> pages;
  final List<String> clipped;

  /// Width and height of a thermal page; null for A4.
  final ({double w, double h})? paperMm;

  /// The thermal receipt at the printer's own width (no paper margins).
  final Raster? dots;

  Future<Uint8List> escPosBytes() {
    final rgba = dots!.rgba, w = dots!.width, h = dots!.height;
    return Isolate.run(() => escPos(rgba, w, h));
  }

  Future<Uint8List> pdf() {
    final i = images, p = pages;
    return Isolate.run(() => writePdf(i, p));
  }
}

PdfImage _rgb(Raster r) {
  final out = Uint8List(r.width * r.height * 3);
  for (var i = 0, j = 0; i < r.rgba.length; i += 4, j += 3) {
    out[j] = r.rgba[i];
    out[j + 1] = r.rgba[i + 1];
    out[j + 2] = r.rgba[i + 2];
  }
  return PdfImage(r.width, r.height, out);
}

PdfImage _grey(Raster r) => PdfImage(r.width, r.height, Uint8List.fromList([for (var i = 0; i < r.rgba.length; i += 4) r.rgba[i]]), grey: true);

Future<ui.Image> _decode(Uint8List bytes, {int? size}) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: size, targetHeight: size);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

Future<Uint8List> _logoBytes() async => (await rootBundle.load(logoAsset)).buffer.asUint8List();

Future<ui.Image> thermalLogo(Uint8List jpg, {required bool clear}) async {
  final small = await _decode(jpg, size: 96);
  final rgba = (await small.toByteData())!.buffer.asUint8List();
  small.dispose();
  return Raster(96, 96, ditherLogo(rgba, clear: clear)).image();
}

Future<Receipt> renderReceipt(Json invoice, InvMeta meta, ProductOf product, {required int width, required DateTime now}) async {
  final logo = await thermalLogo(await _logoBytes(), clear: meta.clear);
  final r = await paintReceipt(thermalDoc(invoice, meta, product, now: now), width: width, clear: meta.clear, logo: logo);
  logo.dispose();
  return r;
}

String? _lastKey;
Rendered? _last;

/// The thermal receipt or the A4 sheet of an invoice.
Future<Rendered> renderInvoice(Json invoice, InvMeta meta, ProductOf product, {required bool a4, required int width, required DateTime now, Uint8List? signature, Uint8List? stamp}) async {
  final doc = a4 ? a4Doc(invoice, meta, product) : thermalDoc(invoice, meta, product, now: now);
  final key = jsonEncode([a4, width, meta.clear, identityHashCode(signature), identityHashCode(stamp), [for (final b in doc) [b.kind, b.cells, b.bold]]]);
  final hit = _last;
  if (key == _lastKey && hit != null) return hit;
  final Rendered out;
  if (a4) {
    final logo = await _decode(await _logoBytes());
    final sig = signature == null ? null : await _decode(signature);
    final seal = stamp == null ? null : await _decode(stamp);
    final p = await paintInvoice(doc, logo: logo, signature: sig, seal: seal);
    logo.dispose();
    sig?.dispose();
    seal?.dispose();
    final image = _rgb(p.pages.single);
    out = Rendered(preview: p.pages, images: [image], pages: flowPages(0, image.width, image.height), clipped: p.clipped, paperMm: null);
  } else {
    final r = await renderReceipt(invoice, meta, product, width: width, now: now);
    final paper = onPaper(r.raster, greyMargins: false);
    out = Rendered(
        preview: [onPaper(r.raster, greyMargins: true)],
        images: [_grey(paper)],
        pages: [thermalPage(0, paper.width, paper.height)],
        clipped: r.clipped,
        paperMm: (w: paper.width / 8, h: paper.height / 8),
        dots: r.raster);
  }
  _lastKey = key;
  return _last = out;
}

/// The test slip of the print settings.
Future<Rendered> renderTest(InvMeta meta, {required int width, required DateTime now}) async {
  final logo = await thermalLogo(await _logoBytes(), clear: meta.clear);
  final r = await paintReceipt(testDoc(meta, width: width, now: now), width: width, clear: meta.clear, logo: logo);
  logo.dispose();
  return Rendered(preview: [r.raster], images: const [], pages: const [], clipped: r.clipped, paperMm: null, dots: r.raster);
}

Future<Rendered> renderStatement(CustomerGroup group, InvMeta meta, {required String today}) async {
  final logo = await _decode(await _logoBytes());
  final p = await paintStatement(statementDoc(group, meta, today: today), logo: logo);
  logo.dispose();
  final images = [for (final r in p.pages) _rgb(r)];
  return Rendered(preview: p.pages, images: images, pages: sheetPages(images), clipped: p.clipped, paperMm: null);
}

Future<Rendered> renderSummary(List<Block> doc) async {
  final logo = await _decode(await _logoBytes());
  final p = await paintSummary(doc, logo: logo);
  logo.dispose();
  final images = [for (final r in p.pages) _rgb(r)];
  return Rendered(preview: p.pages, images: images, pages: sheetPages(images), clipped: p.clipped, paperMm: null);
}

Future<Rendered> renderReport(List<Block> doc) async {
  final logo = await _decode(await _logoBytes());
  final p = await paintReport(doc, logo: logo);
  logo.dispose();
  final images = [for (final r in p.pages) _rgb(r)];
  return Rendered(preview: p.pages, images: images, pages: sheetPages(images), clipped: p.clipped, paperMm: null);
}

/// Android's share sheet, print service, «save as» and the two thermal
/// printer links (tool/MainActivity.kt.in).
class PrintPlatform {
  static const _channel = MethodChannel('diwan/print');
  static const _thermal = MethodChannel('diwan/thermal');

  /// Paired Bluetooth devices, or USB devices that accept data. For USB with
  /// none, [seen] tells what the phone sees on the port.
  Future<({List<PrinterDevice> devices, List<String> seen})> printers(Link link) async {
    try {
      final r = (await _thermal.invokeMapMethod<String, Object?>('list', {'link': link.name}))!;
      return (
        devices: [for (final d in r['devices']! as List) PrinterDevice((d as Map)['key'] as String, d['name'] as String)],
        seen: [for (final s in r['seen']! as List) s as String],
      );
    } on PlatformException catch (e) {
      throw PrinterError(e.code, e.message ?? '');
    }
  }

  /// Connects, sends everything and disconnects, so another phone can print.
  Future<void> send(Link link, String key, Uint8List data) async {
    try {
      await _thermal.invokeMethod('send', {'link': link.name, 'key': key, 'data': data});
    } on PlatformException catch (e) {
      throw PrinterError(e.code, e.message ?? '');
    }
  }

  /// Only this folder of the cache is visible to other apps.
  Future<Directory> folder() async => Directory('${(await getTemporaryDirectory()).path}/share');

  Future<String> write(String name, Uint8List bytes, {String ext = 'pdf'}) async {
    final dir = await folder();
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/${safeName(name)}.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static String safeName(String name) {
    final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    return s.isEmpty ? 'invoice' : s;
  }

  Future<void> share(String path, String title) => _channel.invokeMethod('share', {'path': path, 'title': title});

  /// [paperMm] sizes the dialog for a thermal page.
  Future<void> print(String path, String job, ({double w, double h})? paperMm) =>
      _channel.invokeMethod('print', {'path': path, 'job': job, if (paperMm != null) 'wmm': paperMm.w, if (paperMm != null) 'hmm': paperMm.h});

  /// False: the user closed the dialog.
  Future<bool> save(String path, String name, {String ext = 'pdf', String mime = 'application/pdf'}) async =>
      await _channel.invokeMethod<bool>('save', {'path': path, 'name': '${safeName(name)}.$ext', 'mime': mime}) ?? false;
}

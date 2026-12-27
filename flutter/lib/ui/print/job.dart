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
import '../../core/print/pdf.dart';
import 'canvas.dart';
import 'receipt.dart';
import 'sheets.dart';

/// Per phone: they survive logout.
class PrintSettings {
  const PrintSettings({this.a4 = false, this.width = 576, this.previewFirst = false});
  final bool a4, previewFirst;
  final int width;

  PrintSettings copy({bool? a4, int? width, bool? previewFirst}) => PrintSettings(a4: a4 ?? this.a4, width: width ?? this.width, previewFirst: previewFirst ?? this.previewFirst);
}

/// What is shown and what goes into the file: the same pixels.
class Rendered {
  const Rendered({required this.preview, required this.images, required this.pages, required this.clipped, required this.paperMm});
  final List<Raster> preview;
  final List<PdfImage> images;
  final List<PdfPage> pages;
  final List<String> clipped;

  /// Width and height of a thermal page; null for A4.
  final ({double w, double h})? paperMm;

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
Future<Rendered> renderInvoice(Json invoice, InvMeta meta, ProductOf product, {required bool a4, required int width, required DateTime now}) async {
  final doc = a4 ? a4Doc(invoice, meta, product) : thermalDoc(invoice, meta, product, now: now);
  final key = jsonEncode([a4, width, meta.clear, [for (final b in doc) [b.kind, b.cells, b.bold]]]);
  final hit = _last;
  if (key == _lastKey && hit != null) return hit;
  final Rendered out;
  if (a4) {
    final logo = await _decode(await _logoBytes());
    final p = await paintInvoice(doc, logo: logo);
    logo.dispose();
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
        paperMm: (w: paper.width / 8, h: paper.height / 8));
  }
  _lastKey = key;
  return _last = out;
}

Future<Rendered> renderStatement(CustomerGroup group, InvMeta meta, {required String today}) async {
  final logo = await _decode(await _logoBytes());
  final p = await paintStatement(statementDoc(group, meta, today: today), logo: logo);
  logo.dispose();
  final images = [for (final r in p.pages) _rgb(r)];
  return Rendered(preview: p.pages, images: images, pages: sheetPages(images), clipped: p.clipped, paperMm: null);
}

/// Android's share sheet, print service and «save as» (tool/MainActivity.kt.in).
class PrintPlatform {
  static const _channel = MethodChannel('diwan/print');

  /// Only this folder of the cache is visible to other apps.
  Future<Directory> folder() async => Directory('${(await getTemporaryDirectory()).path}/share');

  Future<String> write(String name, Uint8List bytes) async {
    final dir = await folder();
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/${safeName(name)}.pdf');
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
  Future<bool> save(String path, String name) async => await _channel.invokeMethod<bool>('save', {'path': path, 'name': '${safeName(name)}.pdf'}) ?? false;
}

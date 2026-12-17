import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'bitmap.dart';
import 'receipt_view.dart';

ui.Image? _logoCache, _logoDither;

/// الشعار بالأبيض والأسود (عتبة Otsu: الحبر هو الخط الذهبي على الخلفية الداكنة) فيطبع خطاً أسود على ورق أبيض، كوضع «الوضوح» في الويب.
Future<ui.Image> receiptLogo({bool clear = true}) async {
  if (!clear) return _logoDither ??= await _ditherLogo();
  if (_logoCache != null) return _logoCache!;
  const s = 96;
  final data = await rootBundle.load('packages/diwan_ui/images/logo.jpg');
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: s, targetHeight: s);
  final img = (await codec.getNextFrame()).image;
  final px = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  final n = s * s, g = Uint8List(n), hist = List<int>.filled(256, 0);
  var sum = 0;
  for (var i = 0; i < n; i++) {
    g[i] = (px[i * 4] * 0.299 + px[i * 4 + 1] * 0.587 + px[i * 4 + 2] * 0.114).round();
    hist[g[i]]++;
    sum += g[i];
  }
  var wB = 0, sB = 0, th = 128;
  double best = 0;
  for (var t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final wF = n - wB;
    if (wF == 0) break;
    sB += t * hist[t];
    final mB = sB / wB, mF = (sum - sB) / wF, v = wB * wF * (mB - mF) * (mB - mF);
    if (v > best) {
      best = v;
      th = t;
    }
  }
  final dark = sum / n < 128;
  final out = Uint8List(n * 4);
  for (var i = 0; i < n; i++) {
    final ink = dark ? g[i] > th : g[i] <= th, v = ink ? 0 : 255;
    out[i * 4] = out[i * 4 + 1] = out[i * 4 + 2] = v;
    out[i * 4 + 3] = 255;
  }
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(out, s, s, ui.PixelFormat.rgba8888, c.complete);
  return _logoCache = await c.future;
}

/// الشعار بتنقيط Floyd-Steinberg (الوضع الافتراضي في الويب عند إيقاف الوضوح).
Future<ui.Image> _ditherLogo() async {
  const s = 96;
  final data = await rootBundle.load('packages/diwan_ui/images/logo.jpg');
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: s, targetHeight: s);
  final img = (await codec.getNextFrame()).image;
  final px = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  final g = List<double>.generate(s * s, (i) => px[i * 4] * 0.299 + px[i * 4 + 1] * 0.587 + px[i * 4 + 2] * 0.114);
  for (var y = 0; y < s; y++) {
    for (var x = 0; x < s; x++) {
      final i = y * s + x, o = g[i], v = o < 128 ? 0.0 : 255.0, e = o - v;
      g[i] = v;
      if (x + 1 < s) g[i + 1] += e * 7 / 16;
      if (y + 1 < s) {
        if (x > 0) g[i + s - 1] += e * 3 / 16;
        g[i + s] += e * 5 / 16;
        if (x + 1 < s) g[i + s + 1] += e / 16;
      }
    }
  }
  final out = Uint8List(s * s * 4);
  for (var i = 0; i < s * s; i++) {
    final v = g[i] > 127 ? 255 : 0;
    out[i * 4] = out[i * 4 + 1] = out[i * 4 + 2] = v;
    out[i * 4 + 3] = 255;
  }
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(out, s, s, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

/// يرسم الإيصال خارج الشاشة بعرض [width] نقطة (بكسل واحد لكل نقطة) ويحوّله إلى صورة بلونين كما ستطبعها الطابعة.
Future<Bitmap1> renderReceipt(BuildContext context, ReceiptData data, {int width = 576, bool clear = false}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final key = GlobalKey();
  final logo = await receiptLogo(clear: clear);
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -20000,
      top: 0,
      width: width.toDouble(),
      child: UnconstrainedBox(
        alignment: Alignment.topLeft,
        constrainedAxis: Axis.horizontal,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.noScaling, devicePixelRatio: 1),
          child: RepaintBoundary(key: key, child: ReceiptView(data: data, width: width.toDouble(), logo: logo, clear: clear)),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    return Bitmap1.fromRgba(bytes, img.width, img.height);
  } finally {
    entry.remove();
  }
}

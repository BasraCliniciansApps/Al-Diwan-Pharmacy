// A small top-to-bottom painter: text is shaped by Flutter (TextPainter), so
// Arabic joins and runs right to left without any PDF text support.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Rendered pixels (RGBA).
class Raster {
  const Raster(this.width, this.height, this.rgba);
  final int width, height;
  final Uint8List rgba;

  Future<ui.Image> image() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final d = ui.ImageDescriptor.raw(buffer, width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888);
    final codec = await d.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    d.dispose();
    buffer.dispose();
    return frame.image;
  }
}

const _fallback = ['TajawalLatin'];

TextStyle ink(double size, [FontWeight weight = FontWeight.w400, Color color = const Color(0xFF000000), double height = 1.35]) =>
    TextStyle(fontFamily: 'Tajawal', fontFamilyFallback: _fallback, fontSize: size, fontWeight: weight, color: color, height: height);

/// The web's dir="auto": the first strong letter decides.
TextDirection directionOf(String s) {
  for (final c in s.runes) {
    if ((c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFF)) return TextDirection.rtl;
    if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0xC0 && c <= 0x24F)) return TextDirection.ltr;
  }
  return TextDirection.ltr;
}

/// «120mg/5ml» stays on one line, as in the web (no break after the slash).
String unbroken(String s) => s.replaceAll(RegExp(r'/(?=[A-Za-z0-9])'), '/\u2060');

class Sheet {
  Sheet(this.width, {this.scale = 1}) {
    canvas = Canvas(_recorder)..scale(scale);
  }

  /// Logical width; the raster is [scale] times larger.
  final double width;
  final double scale;
  final _recorder = ui.PictureRecorder();
  late final Canvas canvas;
  double y = 0;

  /// Set when a word was wider than its box (it would be cut on paper).
  final clipped = <String>[];

  TextPainter text(TextSpan span, {double? width, TextAlign align = TextAlign.right, TextDirection direction = TextDirection.rtl, bool shrink = false, int? maxLines}) {
    final p = TextPainter(text: span, textAlign: align, textDirection: direction, maxLines: maxLines, textWidthBasis: shrink ? TextWidthBasis.longestLine : TextWidthBasis.parent);
    final w = width ?? this.width;
    p.layout(minWidth: shrink ? 0 : w, maxWidth: w);
    if (p.minIntrinsicWidth > w + 0.5) clipped.add(span.toPlainText());
    return p;
  }

  /// Paints at [x],[top] and returns the height.
  double put(TextPainter p, double x, double top) {
    p.paint(canvas, Offset(x, top));
    final h = p.height;
    p.dispose();
    return h;
  }

  /// A block of text across [x, x+w] at the current height.
  void line(String s, TextStyle style, {double x = 0, double? w, TextAlign align = TextAlign.center, TextDirection direction = TextDirection.rtl}) {
    y += put(text(TextSpan(text: s, style: style), width: w ?? width - 2 * x, align: align, direction: direction), x, y);
  }

  void rule(double from, double to, double at, {double thickness = 1, Color color = const Color(0xFF000000), double dash = 0, double gap = 0}) {
    final paint = Paint()..color = color;
    if (dash == 0) {
      canvas.drawRect(Rect.fromLTRB(from, at, to, at + thickness), paint);
      return;
    }
    for (var x = from; x < to; x += dash + gap) {
      canvas.drawRect(Rect.fromLTRB(x, at, x + dash > to ? to : x + dash, at + thickness), paint);
    }
  }

  /// White paper of the given height (default: as far as was painted).
  Future<Raster> finish({double? height}) async {
    final picture = _recorder.endRecording();
    final w = (width * scale).round(), h = ((height ?? y) * scale).ceil();
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFFFFFFFF))
      ..drawPicture(picture);
    final whole = recorder.endRecording();
    final image = await whole.toImage(w, h);
    final bytes = await image.toByteData();
    image.dispose();
    whole.dispose();
    picture.dispose();
    return Raster(w, h, bytes!.buffer.asUint8List());
  }
}

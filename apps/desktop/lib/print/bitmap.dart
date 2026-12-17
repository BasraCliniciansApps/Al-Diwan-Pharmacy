import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// صورة بلونين (1 = أسود)، صف بعد صف، البت الأعلى = أقصى اليسار: صيغة طابعات ESC/POS.
class Bitmap1 {
  Bitmap1(this.width, this.height, this.bytes);
  final int width, height;
  final Uint8List bytes;
  int get rowBytes => (width + 7) >> 3;
  bool at(int x, int y) => (bytes[y * rowBytes + (x >> 3)] >> (7 - (x & 7))) & 1 == 1;

  /// كما pvThermalOf في الويب: الإضاءة < 170 → أسود.
  static Bitmap1 fromRgba(Uint8List rgba, int w, int h) {
    final rb = (w + 7) >> 3;
    final out = Uint8List(rb * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final a = rgba[i + 3] / 255.0;
        // الشفاف = أبيض
        final r = rgba[i] * a + 255 * (1 - a), g = rgba[i + 1] * a + 255 * (1 - a), b = rgba[i + 2] * a + 255 * (1 - a);
        if (r * 0.299 + g * 0.587 + b * 0.114 < 170) out[y * rb + (x >> 3)] |= 0x80 >> (x & 7);
      }
    }
    return Bitmap1(w, h, out);
  }

  Future<ui.Image> toImage() async {
    final px = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final v = at(x, y) ? 0 : 255, i = (y * width + x) * 4;
        px[i] = px[i + 1] = px[i + 2] = v;
        px[i + 3] = 255;
      }
    }
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, width, height, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }
}

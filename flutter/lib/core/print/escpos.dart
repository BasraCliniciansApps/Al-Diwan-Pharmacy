// pngToEscPos of native.js, on pixels that already have the paper's width.
import 'dart:typed_data';

/// ESC @, centre, GS v 0 in bands of 128 rows, feed five lines, partial cut
/// (printers without a cutter ignore it). [rgba] is 4 bytes per pixel and
/// [width] is 384 (58 mm) or 576 (80 mm).
Uint8List escPos(Uint8List rgba, int width, int height) {
  assert(width % 8 == 0 && rgba.length == width * height * 4);
  final wb = width ~/ 8;
  final out = BytesBuilder()..add(const [0x1B, 0x40, 0x1B, 0x61, 0x01]);
  for (var y0 = 0; y0 < height; y0 += 128) {
    final rows = height - y0 < 128 ? height - y0 : 128;
    out.add([0x1D, 0x76, 0x30, 0x00, wb & 255, wb >> 8, rows & 255, rows >> 8]);
    final band = Uint8List(wb * rows);
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < width; x++) {
        final i = ((y0 + y) * width + x) * 4;
        if (rgba[i] * 0.299 + rgba[i + 1] * 0.587 + rgba[i + 2] * 0.114 < 170) band[y * wb + (x >> 3)] |= 0x80 >> (x & 7);
      }
    }
    out.add(band);
  }
  out.add(const [0x1B, 0x64, 0x05, 0x1D, 0x56, 0x42, 0x00]);
  return out.takeBytes();
}

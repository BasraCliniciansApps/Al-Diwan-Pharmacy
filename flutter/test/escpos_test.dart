// The bytes sent to a thermal printer equal those of the web's pngToEscPos.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diwan_next/core/print/escpos.dart';
import 'package:flutter_test/flutter_test.dart';

/// The picture of tool/gen_receipt_golden.js.
Uint8List picture(int w, int h) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4, v = (x * 7 + y * 13 + ((x * y) % 11)) % 256;
      out[i] = out[i + 1] = out[i + 2] = v;
      out[i + 3] = 255;
    }
  }
  return out;
}

void main() {
  final golden = (jsonDecode(File('test/golden/receipt.json').readAsStringSync()) as Map)['escpos'] as List;

  test('ESC/POS equals the web bytes on both widths', () {
    expect(golden.map((g) => (g as Map)['width']), [384, 576]);
    for (final g in golden.cast<Map>()) {
      final w = g['width'] as int, h = g['height'] as int;
      expect(escPos(picture(w, h), w, h), base64Decode(g['bytes'] as String), reason: '$w');
    }
  });

  test('init, centred raster in bands of 128, feed and partial cut', () {
    final bytes = escPos(picture(576, 300), 576, 300);
    expect(bytes.sublist(0, 13), [0x1B, 0x40, 0x1B, 0x61, 1, 0x1D, 0x76, 0x30, 0, 72, 0, 128, 0]);
    expect(bytes.sublist(bytes.length - 7), [0x1B, 0x64, 5, 0x1D, 0x56, 0x42, 0]);
    expect(bytes.length, 5 + 3 * 8 + 72 * 300 + 7);
  });
}

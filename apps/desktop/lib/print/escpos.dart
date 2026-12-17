import 'dart:typed_data';

import 'bitmap.dart';

/// أوامر ESC/POS لطابعة حرارية 80 ملم (576 نقطة) أو 58 ملم (384): صورة نقطية بشرائح + تغذية + قص + درج النقود.
class EscPos {
  /// [band]: عدد الصفوف في كل أمر GS v 0 (شرائح صغيرة أضمن لذاكرة الطابعة).
  static Uint8List receipt(Bitmap1 b, {bool cut = true, bool drawer = false, int feedLines = 4, int band = 128}) {
    final o = BytesBuilder();
    o.add([0x1B, 0x40]); // ESC @ تهيئة
    if (drawer) o.add([0x1B, 0x70, 0x00, 0x19, 0xFA]); // ESC p 0 : نبضة الدرج
    final rb = b.rowBytes;
    for (var y = 0; y < b.height; y += band) {
      final h = (y + band > b.height) ? b.height - y : band;
      o.add([0x1D, 0x76, 0x30, 0x00, rb & 0xFF, rb >> 8, h & 0xFF, h >> 8]);
      o.add(b.bytes.sublist(y * rb, (y + h) * rb));
    }
    o.add([0x1B, 0x64, feedLines]); // ESC d n : تغذية
    if (cut) o.add([0x1D, 0x56, 0x42, 0x00]); // GS V 66 0 : قص جزئي بعد التغذية
    return o.toBytes();
  }

  /// نبضة درج النقود وحدها.
  static Uint8List drawerPulse() => Uint8List.fromList([0x1B, 0x40, 0x1B, 0x70, 0x00, 0x19, 0xFA]);

  /// فك أوامر الصورة (للاختبار فقط): يعيد الصورة التي ستطبعها الطابعة.
  static Bitmap1 decodeRaster(Uint8List d) {
    final rows = <Uint8List>[];
    var rb = 0, i = 0;
    while (i < d.length) {
      if (d[i] == 0x1D && d[i + 1] == 0x76 && d[i + 2] == 0x30) {
        rb = d[i + 4] | (d[i + 5] << 8);
        final h = d[i + 6] | (d[i + 7] << 8);
        i += 8;
        for (var r = 0; r < h; r++) {
          rows.add(Uint8List.sublistView(d, i, i + rb));
          i += rb;
        }
      } else {
        i++;
      }
    }
    final out = BytesBuilder();
    for (final r in rows) {
      out.add(r);
    }
    return Bitmap1(rb * 8, rows.length, out.toBytes());
  }
}

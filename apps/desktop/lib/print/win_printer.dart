import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

class PrinterError implements Exception {
  PrinterError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// الطباعة الخام (RAW) إلى طابعة ويندوز عبر winspool.drv: تُرسل أوامر ESC/POS كما هي بلا برنامج تشغيل رسومي.
class WinPrinter {
  static final DynamicLibrary? _lib = Platform.isWindows ? DynamicLibrary.open('winspool.drv') : null;

  static final _enum = _lib!.lookupFunction<Int32 Function(Uint32, Pointer<Utf16>, Uint32, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Uint32>), int Function(int, Pointer<Utf16>, int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Uint32>)>('EnumPrintersW');
  static final _getDefault = _lib!.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Uint32>), int Function(Pointer<Utf16>, Pointer<Uint32>)>('GetDefaultPrinterW');
  static final _open = _lib!.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<IntPtr>, Pointer<Void>), int Function(Pointer<Utf16>, Pointer<IntPtr>, Pointer<Void>)>('OpenPrinterW');
  static final _startDoc = _lib!.lookupFunction<Uint32 Function(IntPtr, Uint32, Pointer<Void>), int Function(int, int, Pointer<Void>)>('StartDocPrinterW');
  static final _startPage = _lib!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('StartPagePrinter');
  static final _write = _lib!.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>), int Function(int, Pointer<Uint8>, int, Pointer<Uint32>)>('WritePrinter');
  static final _endPage = _lib!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('EndPagePrinter');
  static final _endDoc = _lib!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('EndDocPrinter');
  static final _close = _lib!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('ClosePrinter');

  /// أسماء الطابعات المثبّتة (محلية ومشتركة).
  static List<String> list() {
    if (_lib == null) return const [];
    const flags = 0x2 | 0x4; // LOCAL | CONNECTIONS
    final need = calloc<Uint32>(), ret = calloc<Uint32>();
    try {
      _enum(flags, nullptr, 4, nullptr, 0, need, ret);
      final n = need.value;
      if (n == 0) return const [];
      final buf = calloc<Uint8>(n);
      try {
        if (_enum(flags, nullptr, 4, buf, n, need, ret) == 0) return const [];
        final out = <String>[];
        // PRINTER_INFO_4W: pPrinterName, pServerName, Attributes (24 بايت على x64)
        const sz = 24;
        for (var i = 0; i < ret.value; i++) {
          final p = Pointer<IntPtr>.fromAddress(buf.address + i * sz).value;
          if (p != 0) out.add(Pointer<Utf16>.fromAddress(p).toDartString());
        }
        return out;
      } finally {
        calloc.free(buf);
      }
    } finally {
      calloc.free(need);
      calloc.free(ret);
    }
  }

  static String? defaultPrinter() {
    if (_lib == null) return null;
    final len = calloc<Uint32>();
    try {
      _getDefault(nullptr, len);
      if (len.value == 0) return null;
      final b = calloc<Uint16>(len.value).cast<Utf16>();
      try {
        return _getDefault(b, len) == 0 ? null : b.toDartString();
      } finally {
        calloc.free(b);
      }
    } finally {
      calloc.free(len);
    }
  }

  static final DynamicLibrary? _gdi = Platform.isWindows ? DynamicLibrary.open('gdi32.dll') : null;
  static final _createDC = _gdi!.lookupFunction<IntPtr Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>), int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)>('CreateDCW');
  static final _startDocGdi = _gdi!.lookupFunction<Int32 Function(IntPtr, Pointer<Void>), int Function(int, Pointer<Void>)>('StartDocW');
  static final _startPageGdi = _gdi!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('StartPage');
  static final _endPageGdi = _gdi!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('EndPage');
  static final _endDocGdi = _gdi!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('EndDoc');
  static final _abortDoc = _gdi!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('AbortDoc');
  static final _deleteDC = _gdi!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');
  static final _caps = _gdi!.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('GetDeviceCaps');
  static final _stretchMode = _gdi!.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('SetStretchBltMode');
  static final _stretch = _gdi!.lookupFunction<Int32 Function(IntPtr, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Pointer<Uint8>, Pointer<Uint8>, Uint32, Uint32), int Function(int, int, int, int, int, int, int, int, int, Pointer<Uint8>, Pointer<Uint8>, int, int)>('StretchDIBits');

  /// طباعة صفحات صور (RGBA، نسبة A4) عبر برنامج تشغيل الطابعة (GDI). كل صفحة تملأ الورقة الفيزيائية.
  /// [outputFile] اختياري (طابعات «الطباعة إلى ملف» مثل Microsoft Print to PDF) فلا تظهر نافذة حفظ.
  static void printPages(String printer, List<({int w, int h, Uint8List rgba})> pages, {String docName = 'Diwan invoice', String? outputFile}) {
    if (_gdi == null) throw PrinterError('الطباعة متاحة على ويندوز فقط.');
    final pn = printer.toNativeUtf16(), winspool = 'WINSPOOL'.toNativeUtf16();
    final dc = _createDC(winspool, pn, nullptr, nullptr);
    calloc.free(winspool);
    calloc.free(pn);
    if (dc == 0) throw PrinterError('تعذّر فتح الطابعة «$printer». تأكد أنها تعمل ومتصلة.');
    final di = calloc<Uint8>(40), dn = docName.toNativeUtf16();
    final of = outputFile?.toNativeUtf16();
    try {
      di.cast<Int32>().value = 40;
      final pp = Pointer<IntPtr>.fromAddress(di.address + 8);
      pp[0] = dn.address;
      pp[1] = of?.address ?? 0;
      pp[2] = 0;
      if (_startDocGdi(dc, di.cast()) <= 0) throw PrinterError('رفضت الطابعة بدء المهمة.');
      var ok = true;
      try {
        final pw = _caps(dc, 110), ph = _caps(dc, 111), ox = _caps(dc, 112), oy = _caps(dc, 113); // PHYSICALWIDTH/HEIGHT/OFFSETX/Y
        final hdr = calloc<Uint8>(40);
        try {
          final hi = hdr.cast<Int32>();
          for (final pg in pages) {
            if (_startPageGdi(dc) <= 0) throw PrinterError('تعذّر بدء صفحة الطباعة.');
            _stretchMode(dc, 4); // HALFTONE
            hi[0] = 40;
            hi[1] = pg.w;
            hi[2] = -pg.h; // من الأعلى للأسفل
            hdr.cast<Int16>()[6] = 1; // planes
            hdr.cast<Int16>()[7] = 32; // bit count
            hi[4] = 0;
            final px = calloc<Uint8>(pg.w * pg.h * 4);
            try {
              final v = px.asTypedList(pg.w * pg.h * 4);
              for (var i = 0; i < v.length; i += 4) {
                v[i] = pg.rgba[i + 2];
                v[i + 1] = pg.rgba[i + 1];
                v[i + 2] = pg.rgba[i];
              }
              _stretch(dc, -ox, -oy, pw, ph, 0, 0, pg.w, pg.h, px, hdr, 0, 0x00CC0020);
            } finally {
              calloc.free(px);
            }
            _endPageGdi(dc);
          }
        } finally {
          calloc.free(hdr);
        }
      } catch (e) {
        ok = false;
        _abortDoc(dc);
        rethrow;
      } finally {
        if (ok) _endDocGdi(dc);
      }
    } finally {
      calloc.free(di);
      calloc.free(dn);
      if (of != null) calloc.free(of);
      _deleteDC(dc);
    }
  }

  /// يرسل [data] خاماً. يرمي PrinterError برسالة عربية عند الفشل.
  static void sendRaw(String printer, Uint8List data, {String docName = 'Diwan receipt'}) {
    if (_lib == null) throw PrinterError('الطباعة متاحة على ويندوز فقط.');
    final name = printer.toNativeUtf16();
    final h = calloc<IntPtr>();
    try {
      if (_open(name, h, nullptr) == 0) throw PrinterError('تعذّر فتح الطابعة «$printer». تأكد أنها تعمل ومتصلة.');
      final hp = h.value;
      // DOC_INFO_1W { pDocName, pOutputFile, pDatatype }
      final di = calloc<IntPtr>(3);
      final dn = docName.toNativeUtf16(), dt = 'RAW'.toNativeUtf16();
      di[0] = dn.address;
      di[1] = 0;
      di[2] = dt.address;
      try {
        if (_startDoc(hp, 1, di.cast()) == 0) throw PrinterError('رفضت الطابعة بدء المهمة.');
        _startPage(hp);
        final buf = calloc<Uint8>(data.length);
        final wr = calloc<Uint32>();
        try {
          buf.asTypedList(data.length).setAll(0, data);
          if (_write(hp, buf, data.length, wr) == 0 || wr.value != data.length) throw PrinterError('تعذّر إرسال البيانات إلى الطابعة.');
        } finally {
          calloc.free(buf);
          calloc.free(wr);
          _endPage(hp);
          _endDoc(hp);
        }
      } finally {
        calloc.free(di);
        calloc.free(dn);
        calloc.free(dt);
        _close(hp);
      }
    } finally {
      calloc.free(name);
      calloc.free(h);
    }
  }
}

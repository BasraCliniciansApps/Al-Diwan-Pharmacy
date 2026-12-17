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

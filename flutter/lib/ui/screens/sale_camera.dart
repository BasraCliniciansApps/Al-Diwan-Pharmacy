// The camera window of the sales screen (data.js openBarcodeScanner with
// keep): it stays open and adds item after item until it is closed.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/barcode.dart';
import '../beep.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../widgets/common.dart';
import 'scanner.dart';

/// What the bar shows after a registered code was taken.
typedef Read = ({String name, String price});

/// Returns a code to be handled outside the window (typed by hand, read from a
/// picture, or an unknown one with «إضافة»), or null when closed.
Future<String?> showSaleCamera(BuildContext context, Future<Read?> Function(String code) read) => showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x9E0A1428),
      pageBuilder: (_, _, _) => SaleCamera(read: read),
    );

class SaleCamera extends StatefulWidget {
  const SaleCamera({super.key, required this.read});

  /// Adds the item of a registered code; null: the code is not registered.
  final Future<Read?> Function(String code) read;

  @override
  State<SaleCamera> createState() => SaleCameraState();
}

class SaleCameraState extends State<SaleCamera> {
  /// data.js BC_REARM / BC_GAP: one reading while the same code stays in view.
  static const rearm = 700, gap = 400;

  final _manual = TextEditingController();
  final _acceptor = BarcodeAcceptor();
  late final MobileScannerController? _camera = ScannerScreen.camera ? MobileScannerController() : null;
  String _lastCode = '', _unsure = '', _status = '';
  int _lastAt = 0, _quietUntil = 0, _unsureAt = 0;
  bool _busy = false;

  /// The bar under the picture.
  Read? _found;
  String? _unknown;
  (String, bool)? _note;
  Timer? _noteOff;
  bool Function(String, SheetKind)? _sink;

  @override
  void initState() {
    super.initState();
    _sink = (text, kind) {
      if (!mounted) return false;
      _noteOff?.cancel();
      setState(() => _note = (text, kind == SheetKind.info));
      _noteOff = Timer(const Duration(milliseconds: 2800), () {
        if (mounted) setState(() => _note = null);
      });
      return true;
    };
    webToastSink = _sink;
  }

  @override
  void dispose() {
    if (webToastSink == _sink) webToastSink = null;
    _noteOff?.cancel();
    _manual.dispose();
    _camera?.dispose();
    super.dispose();
  }

  void _detect(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      detected(raw);
      return;
    }
  }

  /// One sighting of a code (data.js barcodeFound with keep).
  Future<void> detected(String raw) async {
    // a sheet or a window over the camera: nothing is read
    if (_busy || !mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final gs1 = parseGS1(raw);
    final code = gs1 != null ? gs1['gtin'] as String : cleanBarcode(raw);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (code.isEmpty || !_acceptor.accept(code, gs1, now) || now < _quietUntil) return;
    if (code == _lastCode && now - _lastAt < rearm) {
      _lastAt = now;
      return;
    }
    _lastCode = code;
    _lastAt = now;
    _quietUntil = now + gap;
    _busy = true;
    try {
      final r = await widget.read(code);
      if (!mounted) return;
      if (r != null) {
        unawaited(HapticFeedback.mediumImpact());
        setState(() {
          _found = r;
          _unknown = null;
        });
        return;
      }
      // an unknown code is believed only when read twice (web p2ByCode)
      if (_unsure != code || now - _unsureAt > 1500) {
        _unsure = code;
        _unsureAt = now;
        _lastCode = '';
        _quietUntil = now + 150;
        return;
      }
      _unsure = '';
      beep(Beep.unknown);
      setState(() {
        _unknown = code;
        _found = null;
      });
    } finally {
      _busy = false;
    }
  }

  void _typed() {
    final c = cleanBarcode(_manual.text);
    if (c.isNotEmpty) Navigator.pop(context, c);
  }

  Future<void> _photo() async {
    String? code;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.camera);
      if (file == null) return;
      final seen = await _camera?.analyzeImage(file.path);
      for (final b in seen?.barcodes ?? const <Barcode>[]) {
        final gs1 = parseGS1(b.rawValue ?? '');
        code = gs1 != null ? gs1['gtin'] as String : cleanBarcode(b.rawValue ?? '');
        if (code.isNotEmpty) break;
      }
    } catch (_) {
      // no camera app, or a picture that cannot be read
    }
    if (!mounted) return;
    if (code == null || code.isEmpty) return setState(() => _status = 'لم يُعثر على باركود في الصورة');
    Navigator.pop(context, code);
  }

  Widget _button(String t, {double? width, double height = 44, String? icon, required VoidCallback onTap, Key? key}) => Box(
        key: key,
        width: width,
        height: height,
        color: Colors.white,
        radius: 12,
        border: wPillLine,
        // a button of a set width centres its word; the web's padding is for the others
        padding: EdgeInsets.symmetric(horizontal: width == null ? 16 : 6),
        onTap: onTap,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(t, style: css(14.08, FontWeight.w700, wNavy, 21.12)),
          if (icon != null) ...[const SizedBox(width: 6), WebIc(icon, size: 16.89)],
        ]),
      );

  Widget? _bar() {
    Widget box(Color bg, Widget child) => Container(
          key: const Key('cam-bar'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: child,
        );
    TextStyle ink(Color c, [FontWeight w = FontWeight.w800]) => css(13.6, w, c, 20.4);
    final note = _note;
    if (note != null) {
      final c = note.$2 ? wOkText : wAmber;
      return box(note.$2 ? const Color(0xFFE8F7EE) : wAmberSoft, Text('${note.$2 ? '✓' : '⚠'} ${note.$1}', textAlign: TextAlign.center, style: ink(c)));
    }
    final found = _found, unknown = _unknown;
    if (found != null) {
      return box(
        const Color(0xFFE8F7EE),
        SizedBox(
          height: 21.45,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const WebIc('lu_check', size: 16.31, color: wOkText),
            const SizedBox(width: 4),
            Flexible(child: Text(found.name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ink(wOkText))),
            const SizedBox(width: 8),
            Text(found.price, maxLines: 1, style: ink(wOkText, FontWeight.w800)),
          ]),
        ),
      );
    }
    if (unknown != null) {
      const red = Color(0xFFB91C1C);
      return box(
        const Color(0xFFFDECEC),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Flexible(child: Text('باركود غير مسجّل: \u2066$unknown\u2069', maxLines: 1, overflow: TextOverflow.ellipsis, style: ink(red))),
          const SizedBox(width: 8),
          Box(key: const Key('cam-add'), height: 30, radius: 8, border: red, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => Navigator.pop(context, unknown), child: Text('إضافة', style: css(13.3333, FontWeight.w400, red))),
        ]),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bar = _bar();
    final video = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFF0B1220)),
          if (_camera != null)
            MobileScanner(
              controller: _camera,
              onDetect: _detect,
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('تعذّر تشغيل الكاميرا. اسمح للتطبيق باستعمال الكاميرا من إعدادات الهاتف.', textAlign: TextAlign.center, style: css(13.6, FontWeight.w700, Colors.white, 20.4)),
                ),
              ),
            ),
          const IgnorePointer(child: CustomPaint(painter: _Frame())),
        ]),
      ),
    );
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            key: const Key('cam-head'),
            height: 68.8,
            color: wNavy,
            child: CustomPaint(
              painter: const WebOrnament(),
              foregroundPainter: const _Gold(),
              child: DecoratedBox(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000F1C38), Color(0x800F1C38)])),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                  child: Row(children: [
                    const WebIc('lu_scan_barcode', size: 23.03, color: Colors.white),
                    const SizedBox(width: 3),
                    Text(' مسح الباركود', style: cssRuqaa(19.2, Colors.white, 28.8)),
                  ]),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              KeyedSubtree(key: const Key('cam-video'), child: video),
              const SizedBox(height: 8),
              if (bar != null) bar,
              const SizedBox(height: 6),
              SizedBox(height: 17.91, child: Text(_status, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.8, FontWeight.w700, const Color(0xFFA85D08), 19.2))),
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      key: const Key('cam-code'),
                      controller: _manual,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _typed(),
                      contextMenuBuilder: arabicMenu,
                      style: css(14.4, FontWeight.w400, Colors.black),
                      textAlignVertical: TextAlignVertical.center,
                      expands: true,
                      maxLines: null,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'أو اكتب رقم الباركود',
                        hintStyle: css(14.4, FontWeight.w400, wMute),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wPillLine)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _button('بحث', key: const Key('cam-search'), width: 61.31, height: 48, onTap: _typed),
                ]),
              ),
              const SizedBox(height: 8),
              _button('قراءة من صورة', key: const Key('cam-photo'), icon: 'lu_image', onTap: _photo),
              const SizedBox(height: 10),
              Center(child: _button('إغلاق', key: const Key('cam-close'), width: 150, onTap: () => Navigator.pop(context))),
            ]),
          ),
        ]),
      ),
    );
    return BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
      child: Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(15, 15, 15, 15 + MediaQuery.viewInsetsOf(context).bottom),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: card),
        ),
      ),
    );
  }
}

/// .bc-frame: the gold square, the picture darkened around it.
class _Frame extends CustomPainter {
  const _Frame();

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Rect.fromLTRB(size.width * .1, size.height * .22, size.width * .9, size.height * .78), const Radius.circular(12));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(r),
      Paint()..color = const Color(0x590B1220),
    );
    canvas.drawRRect(
      r.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = wGold,
    );
  }

  @override
  bool shouldRepaint(_Frame old) => false;
}

/// The head's inset lines: navy 3px, gold 1.5px above it.
class _Gold extends CustomPainter {
  const _Gold();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, size.height - 4.5, size.width, 1.5), Paint()..color = const Color(0xD9F4B73F));
    canvas.drawRect(Rect.fromLTWH(0, size.height - 3, size.width, 3), Paint()..color = wNavy);
  }

  @override
  bool shouldRepaint(_Gold old) => false;
}

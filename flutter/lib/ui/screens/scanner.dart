// Camera barcode reader (bundled ML Kit, works offline) with name search and
// manual entry, as the web's scan window.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/barcode.dart';
import '../../core/js.dart';
import '../app_state.dart';
import '../stock_changes.dart';
import '../theme.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'inspector.dart';
import 'stock_forms.dart';

/// Returns the id of the chosen product, or null. [offerNew]: an unknown code
/// may become a new item, or be added to an existing one.
Future<String?> scanProduct(BuildContext context, {bool offerNew = false}) => Navigator.push<String>(context, MaterialPageRoute(builder: (_) => ScannerScreen(offerNew: offerNew)));

/// The camera for one code: returns what was read, registered or not.
Future<String?> scanCode(BuildContext context) => Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScannerScreen(capture: true)));

/// The home tile: camera first; the inspector opens once an item is chosen.
Future<void> openInspector(BuildContext context) async {
  final id = await scanProduct(context, offerNew: true);
  if (id != null && context.mounted) {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InspectorScreen(id)));
  }
}

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, this.capture = false, this.offerNew = false, this.attach});
  final bool capture, offerNew;

  /// An unknown code already read: the next item chosen gets it.
  final String? attach;

  /// Widget tests have no camera: they type the code.
  static bool camera = true;
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _acceptor = BarcodeAcceptor();
  String? _unknown;
  bool _done = false;

  /// The code that the next chosen item gets.
  late String? _attach = widget.attach;
  @override
  void initState() {
    super.initState();
    _unknown = widget.attach;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  void _finish(String id) {
    if (_done || !mounted) return;
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.pop(context, id);
  }

  Future<void> _new(String code) async {
    final id = await Navigator.push<int>(context, MaterialPageRoute<int>(builder: (_) => NewItemScreen(barcode: code)));
    if (id != null) _finish('$id');
  }

  Future<void> _pick(Map<String, dynamic> m) async {
    final code = _attach;
    if (code == null) return _finish(jsStr(m['id']));
    final s = AppScope.read(context);
    final pid = intOf(m['id']);
    final held = truthy(m['arch']) ? 'المادة مؤرشفة. تُعدَّل من الموقع.' : s.stockBlock(pid);
    if (held != null) return appNotice(context, title: 'انتظر', text: held);
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EditItemScreen(pid, barcode: code)));
    _finish(jsStr(m['id']));
  }

  void _lookup(String code) {
    if (widget.capture) return _finish(code);
    final p = AppScope.read(context).barcodes.find(code);
    if (p != null) {
      _finish(jsStr(p['id']));
    } else if (_unknown != code) {
      setState(() => _unknown = code);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    // Ignore frames while another screen is on top.
    if (_done || !mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final gs1 = parseGS1(raw);
      final code = gs1 != null ? gs1['gtin'] as String : cleanBarcode(raw);
      if (code.isEmpty || !_acceptor.accept(code, gs1, DateTime.now().millisecondsSinceEpoch)) continue;
      _lookup(code);
      return;
    }
  }

  void _manual() {
    final c = cleanBarcode(_code.text);
    if (c.isNotEmpty) _lookup(c);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = _name.text.trim();
    var matches = const <Map<String, dynamic>>[];
    if (q.isNotEmpty) {
      final hit = RegExp(r'^\d{6,}$').hasMatch(q) ? s.barcodes.find(q) : null;
      matches = hit != null ? [hit] : s.search(q).take(6).toList();
    }
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'مسح الباركود', icon: 'barcode_btn', close: HeaderClose.x),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 260,
                child: Stack(fit: StackFit.expand, children: [
                  const ColoredBox(color: Colors.black),
                  if (ScannerScreen.camera) MobileScanner(
                    onDetect: _onDetect,
                    errorBuilder: (context, error) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('تعذّر تشغيل الكاميرا. اسمح للتطبيق باستعمال الكاميرا من إعدادات الهاتف.',
                            textAlign: TextAlign.center, style: ts(14, FontWeight.w700, Colors.white)),
                      ),
                    ),
                  ),
                  Center(child: Container(width: 230, height: 110, decoration: BoxDecoration(border: Border.all(color: gold, width: 2), borderRadius: BorderRadius.circular(12)))),
                ]),
              ),
            ),
            SizedBox(
              height: 36,
              child: _unknown == null
                  ? Center(child: Text('وجّه الكاميرا نحو الباركود', style: ts(13, FontWeight.w700, textSub)))
                  : Center(
                      child: Text('باركود غير مسجّل: \u2066$_unknown\u2069', key: const Key('unknown'), maxLines: 1, style: ts(13.5, FontWeight.w800, const Color(0xFFB91C1C))),
                    ),
            ),
            if (widget.offerNew && _unknown != null && s.canEditStock) ...[
              if (_attach == null)
                Row(children: [
                  Expanded(child: AppButton('صنف جديد', key: const Key('scan-new'), onTap: () => _new(_unknown!))),
                  const SizedBox(width: 8),
                  Expanded(child: AppButton('إضافته لمادة موجودة', key: const Key('scan-attach'), color: soft, textColor: navy, onTap: () => setState(() => _attach = _unknown))),
                ])
              else
                SizedBox(height: 48, child: ChoiceBox('اختر المادة بالبحث بالاسم، أو اضغط للإلغاء', on: true, onTap: () => setState(() => _attach = null))),
              const SizedBox(height: 8),
            ],
            Row(children: [
              Expanded(child: AppField(key: const Key('scan-code'), controller: _code, hint: 'أو اكتب رقم الباركود', keyboard: TextInputType.number, onSubmitted: (_) => _manual())),
              const SizedBox(width: 8),
              SizedBox(width: 90, child: AppButton('بحث', onTap: _manual)),
            ]),
            const SizedBox(height: 8),
            if (!widget.capture) AppField(key: const Key('scan-name'), controller: _name, hint: 'بحث يدوي (اكتب اسم المادة)', onChanged: (_) => setState(() {})),
            for (final m in matches)
              InkWell(
                onTap: () => _pick(m),
                child: Container(
                  height: 48,
                  decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: border))),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    Expanded(child: Text(s.forms.dispName(m), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(14, FontWeight.w700, navy))),
                    const SizedBox(width: 10),
                    Text(fmtNum(truthy(m['price']) ? m['price'] : 0), style: ts(14, FontWeight.w800, priceColor)),
                  ]),
                ),
              ),
            const SizedBox(height: 10),
            AppButton('إغلاق', color: Colors.white, textColor: navy, onTap: () => Navigator.pop(context)),
          ]),
        ),
      ]),
    );
  }
}

// Camera barcode reader (bundled ML Kit, works offline) with name search and
// manual entry, as the web's scan window.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/barcode.dart';
import '../../core/js.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'inspector.dart';

/// Returns the id of the chosen product, or null.
Future<String?> scanProduct(BuildContext context) => Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScannerScreen()));

/// The camera for one code: returns what was read, registered or not.
Future<String?> scanCode(BuildContext context) => Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScannerScreen(capture: true)));

/// The home tile: camera first; the inspector opens once an item is chosen.
Future<void> openInspector(BuildContext context) async {
  final id = await scanProduct(context);
  if (id != null && context.mounted) {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InspectorScreen(id)));
  }
}

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, this.capture = false});
  final bool capture;
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _acceptor = BarcodeAcceptor();
  String? _unknown;
  bool _done = false;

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
        const AppHeader(title: 'مسح الباركود', icon: 'barcode_btn', brand: false),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 260,
                child: Stack(fit: StackFit.expand, children: [
                  const ColoredBox(color: Colors.black),
                  MobileScanner(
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
            Row(children: [
              Expanded(child: AppField(controller: _code, hint: 'أو اكتب رقم الباركود', keyboard: TextInputType.number, onSubmitted: (_) => _manual())),
              const SizedBox(width: 8),
              SizedBox(width: 90, child: AppButton('بحث', onTap: _manual)),
            ]),
            const SizedBox(height: 8),
            if (!widget.capture) AppField(controller: _name, hint: 'بحث يدوي (اكتب اسم المادة)', onChanged: (_) => setState(() {})),
            for (final m in matches)
              InkWell(
                onTap: () => _finish(jsStr(m['id'])),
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

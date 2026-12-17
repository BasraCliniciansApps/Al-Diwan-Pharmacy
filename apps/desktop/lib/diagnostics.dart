import 'dart:convert';
import 'dart:io';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';

/// فحوص م0: QuickJS على ويندوز (تكافؤ مع V8) + قراءة REST محسوبة.
Future<Map<String, dynamic>> runDiagnostics({String? goldenPath, FirebaseRest? rest}) async {
  final res = <String, dynamic>{};
  // 1) QuickJS: تحميل ملفات المنطق بلا تعديل ثم مقارنة المخرجات بمرجع Node حرفياً
  try {
    final sw = Stopwatch()..start();
    final eng = await QuickJsFinanceEngine.load();
    res['quickjs_load_ms'] = sw.elapsedMilliseconds;
    sw.reset();
    final out = eng.runParityCases();
    res['quickjs_cases_ms'] = sw.elapsedMilliseconds;
    res['quickjs_bytes'] = out.length;
    if (goldenPath != null && File(goldenPath).existsSync()) {
      final g = await File(goldenPath).readAsString();
      res['golden_bytes'] = g.length;
      res['parity_identical'] = g == out;
      if (g != out) {
        final a = jsonDecode(g) as Map, b = jsonDecode(out) as Map;
        res['parity_diff_sections'] = [for (final k in a.keys) if (jsonEncode(a[k]) != jsonEncode(b[k])) k];
        var i = 0;
        while (i < g.length && i < out.length && g[i] == out[i]) {
          i++;
        }
        res['first_diff_at'] = i;
        res['golden_ctx'] = g.substring(i > 40 ? i - 40 : 0, (i + 60).clamp(0, g.length));
        res['quickjs_ctx'] = out.substring(i > 40 ? i - 40 : 0, (i + 60).clamp(0, out.length));
      }
    }
    eng.dispose();
  } catch (e) {
    res['quickjs_error'] = '$e';
  }
  // 2) REST (قراءة فقط، محسوبة)
  final r = rest ?? FirebaseRest();
  try {
    final sw = Stopwatch()..start();
    res['products_count'] = await r.count('pharmacy_products');
    res['rest_count_ms'] = sw.elapsedMilliseconds;
    sw.reset();
    final delta = await r.changedSince('pharmacy_products', DateTime.now().toUtc().subtract(const Duration(days: 3)), limit: 5);
    res['delta_docs_returned'] = delta.length;
    res['delta_ms'] = sw.elapsedMilliseconds;
    res['delta_has_su'] = delta.isEmpty ? null : delta.every((d) => d['_su'] is DateTime);
  } catch (e) {
    res['rest_error'] = '$e';
  }
  res['reads_charged'] = r.reads;
  res['requests'] = r.requests;
  res['ok'] = res['quickjs_error'] == null && res['rest_error'] == null && res['parity_identical'] != false;
  return res;
}

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key, required this.profile});
  final UserProfile profile;
  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  Map<String, dynamic>? _res;

  Future<void> _run() async {
    final r = await DiwanBusy.instance.run(() => runDiagnostics(rest: ref.read(restProvider)));
    if (mounted) setState(() => _res = r);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('فحوص المرحلة 0 — ${widget.profile.displayName}', style: ruqaa(size: 20, color: Colors.white)), backgroundColor: DiwanColors.navy),
      body: Column(children: [
        const DiwanProgressBar(),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(onPressed: _run, child: const Text('تشغيل الفحوص')),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(_res == null ? '' : const JsonEncoder.withIndent('  ').convert(_res)),
            ),
          ),
        ),
      ]),
    );
  }
}

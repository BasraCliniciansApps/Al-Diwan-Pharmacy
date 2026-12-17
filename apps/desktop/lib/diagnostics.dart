import 'dart:convert';
import 'dart:io';

import 'package:diwan_core/diwan_core.dart';
import 'package:drift/native.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';

/// فحوص م0: QuickJS على ويندوز (تكافؤ مع V8) + قراءة REST محسوبة.
Future<Map<String, dynamic>> runDiagnostics({String? goldenPath, String? m1Dir, FirebaseRest? rest}) async {
  final res = <String, dynamic>{};
  if (m1Dir != null) res['m1'] = await _m1Parity(m1Dir);
  if (m1Dir != null && File('$m1Dir/../m2/golden.json').existsSync()) res['m2'] = await _m2Parity(m1Dir, '$m1Dir/../m2');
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
  res['ok'] = res['quickjs_error'] == null && res['rest_error'] == null && res['parity_identical'] != false && (res['m1'] == null || (res['m1'] as Map)['ok'] == true) && (res['m2'] == null || (res['m2'] as Map)['ok'] == true);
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

/// تكافؤ M1: بيانات تركيبية → قاعدة SQLite → CatalogEngine (QuickJS) مقابل مخرجات V8 المرجعية.
Future<Map<String, dynamic>> _m1Parity(String dir) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$dir/fixture.json').readAsString()) as Map<String, dynamic>;
    final gold = jsonDecode(await File('$dir/golden.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    if (fx['meta'] != null) await db.setKv('meta', jsonEncode(fx['meta']));
    final sw = Stopwatch()..start();
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    final mt = await db.getKv('meta');
    if (mt != null) eng.setMeta(mt);
    r['load_ms'] = sw.elapsedMilliseconds;
    r['summary_identical'] = eng.summaryJson() == gold['all'];
    r['products_identical'] = eng.productsJson() == gold['products'];
    final bad = <String>[];
    var worst = 0;
    final times = <String, int>{};
    eng.searchJson('warm', tab: 'all');
    (gold['searches'] as Map).forEach((k, v) {
      final parts = (k as String).split('|');
      sw
        ..reset()
        ..start();
      final got = eng.searchJson(parts[0], tab: parts[1]);
      times[k] = sw.elapsedMilliseconds;
      if (sw.elapsedMilliseconds > worst) worst = sw.elapsedMilliseconds;
      if (got != v) bad.add(k);
    });
    // الأقسام والفلاتر والفرز (getFiltered بكامل الشروط) والقوائم المساندة
    final qbad = <int>[];
    var qi = 0;
    for (final e in gold['queries'] as List) {
      final s = (e as Map)['spec'] as Map<String, dynamic>;
      List<String> l(String k) => [for (final x in (s[k] as List? ?? const [])) x as String];
      final q = StockQuery(q: (s['q'] ?? '') as String, tab: (s['tab'] ?? 'all') as String, dept: s['dept'] as String?, cats: l('cats').toSet(), depts: l('depts').toSet(), brands: l('brands').toSet(), forms: l('forms').toSet(), inStock: s['inStock'] == true, noCost: s['noCost'] == true, sort: (s['sort'] ?? '') as String);
      if (eng.queryJson(q) != e['ids']) qbad.add(qi);
      qi++;
    }
    final sbad = <String>[];
    (gold['sheets'] as Map).forEach((k, v) {
      final got = eng.sheetJson(int.parse(k as String));
      if (got != v) {
        sbad.add(k);
        if (sbad.length == 1) {
          var i = 0;
          while (i < got.length && i < (v as String).length && got[i] == v[i]) {
            i++;
          }
          r['sheet_diff'] = {'at': i, 'got': got.substring(i > 30 ? i - 30 : 0, (i + 60).clamp(0, got.length)), 'want': v.substring(i > 30 ? i - 30 : 0, (i + 60).clamp(0, v.length))};
        }
      }
    });
    r['sheet_mismatch'] = sbad;
    r['query_mismatch'] = qbad;
    final fbad = <int>[];
    var fi = 0;
    for (final e in gold['facets'] as List) {
      final s = (e as Map)['spec'] as Map<String, dynamic>;
      final q = StockQuery(tab: (s['tab'] ?? 'all') as String, dept: s['dept'] as String?, inStock: s['inStock'] == true, noCost: s['noCost'] == true);
      if (eng.facetsJson(q) != e['f']) fbad.add(fi);
      fi++;
    }
    r['facets_mismatch'] = fbad;
    r['search_mismatch'] = bad;
    r['search_worst_ms'] = worst;
    r['search_ms'] = times;
    eng.dispose();
    await db.close();
    r['ok'] = r['summary_identical'] == true && r['products_identical'] == true && bad.isEmpty && qbad.isEmpty && fbad.isEmpty && sbad.isEmpty;
  } catch (e, st) {
    r['error'] = '$e';
    r['stack'] = '$st'.split('\n').take(4).toList();
    r['ok'] = false;
  }
  return r;
}

/// تكافؤ حسابات البيع: نفس الفواتير على V8 وQuickJS يجب أن تعطي نفس الأسطر والمجاميع والخطة وسجل الإصدار حرفياً.
Future<Map<String, dynamic>> _m2Parity(String m1, String dir) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final gold = jsonDecode(await File('$dir/golden.json').readAsString()) as List;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final meta = jsonEncode(fx['meta']);
    final pub = await db.readColl('pharmacy_products'), stock = await db.readColl('pharmacy_stock'), cost = await db.readColl('pharmacy_cost');
    CatalogEngine? eng;
    Future<CatalogEngine> fresh(bool owner) async {
      eng ??= await CatalogEngine.load(fixMs: fx['fixMs'] as int);
      eng!.setData(pub: pub, stock: stock, cost: cost, owner: owner);
      eng!.setMeta(meta);
      return eng!;
    }
    final bad = <String>[];
    final sw = Stopwatch()..start();
    var n = 0, evalMax = 0;
    for (final g in gold) {
      final m = g as Map<String, dynamic>;
      final bill = jsonDecode(m['bill'] as String) as Map<String, dynamic>;
      final owner = (jsonDecode(m['eval'] as String) as Map)['limits']['own'] as bool;
      final e = await fresh(owner);
      // سطور الفاتورة كما يبنيها __m2Item
      final raws = [for (final it in bill['items'] as List) e.m2ItemJson(((it as Map)['pid'] as num).toInt(), it['unit'] as String)];
      if (jsonEncode(raws) != jsonEncode(m['raws'])) bad.add('item#$n');
      final t = Stopwatch()..start();
      final ev = e.m2EvalJson(m['bill'] as String);
      if (t.elapsedMilliseconds > evalMax) evalMax = t.elapsedMilliseconds;
      if (ev != m['eval']) bad.add('eval#$n');
      final e2 = await fresh(owner);
      if (e2.m2IssueJson(m['bill'] as String) != m['issue']) bad.add('issue#$n');
      n++;
    }
    r['cases'] = n;
    r['total_ms'] = sw.elapsedMilliseconds;
    r['eval_worst_ms'] = evalMax;
    r['mismatch'] = bad;
    r['ok'] = bad.isEmpty && n > 0;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

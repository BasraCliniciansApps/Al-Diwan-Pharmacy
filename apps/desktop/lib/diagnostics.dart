import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diwan_core/diwan_core.dart';
import 'package:drift/native.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'pages/count_actions.dart';
import 'pages/money_actions.dart';
import 'print/bitmap.dart';
import 'print/xlsx.dart';
import 'print/code128.dart';
import 'print/escpos.dart';
import 'print/win_printer.dart';
import 'providers.dart';

/// فحوص م0: QuickJS على ويندوز (تكافؤ مع V8) + قراءة REST محسوبة.
Future<Map<String, dynamic>> runDiagnostics({String? goldenPath, String? m1Dir, FirebaseRest? rest}) async {
  final res = <String, dynamic>{};
  res['print'] = _printChecks();
  if (m1Dir != null) res['m1'] = await _m1Parity(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m2_e2e'] = await _m2E2E(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['setup_e2e'] = await _setupE2E(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m3_e2e'] = await _m3E2E(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m4_e2e'] = await _m4E2E(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m5_e2e'] = await _m5E2E(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m6_e2e'] = await _m6E2E(m1Dir);
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m8_e2e'] = await _m8E2E(m1Dir);
  if (m1Dir != null && File('$m1Dir/../m2/golden.json').existsSync()) res['m2'] = await _m2Parity(m1Dir, '$m1Dir/../m2');
  if (m1Dir != null && File('$m1Dir/../m3/golden.json').existsSync()) res['m3'] = await _m3Parity(m1Dir, '$m1Dir/../m3');
  if (m1Dir != null && File('$m1Dir/../m4/golden.json').existsSync()) res['m4'] = await _m4Parity(m1Dir, '$m1Dir/../m4');
  if (m1Dir != null && File('$m1Dir/../m5/golden.json').existsSync()) res['m5'] = await _m4Parity(m1Dir, '$m1Dir/../m5');
  if (m1Dir != null && File('$m1Dir/../m6/golden.json').existsSync()) res['m6'] = await _m4Parity(m1Dir, '$m1Dir/../m6');
  if (m1Dir != null && File('$m1Dir/../m7/golden.json').existsSync()) res['m7'] = await _m4Parity(m1Dir, '$m1Dir/../m7');
  if (m1Dir != null && File('$m1Dir/../m8/golden.json').existsSync()) res['m8'] = await _m4Parity(m1Dir, '$m1Dir/../m8');
  if (m1Dir != null && File('$m1Dir/../m9/golden.json').existsSync()) res['m9'] = await _m4Parity(m1Dir, '$m1Dir/../m9');
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m9_e2e'] = await _m9E2E(m1Dir);
  if (m1Dir != null && File('$m1Dir/../m10/golden.json').existsSync()) res['m10'] = await _m4Parity(m1Dir, '$m1Dir/../m10');
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m10_e2e'] = await _m10E2E(m1Dir);
  if (m1Dir != null && File('$m1Dir/../m11/golden.json').existsSync()) res['m11'] = await _m4Parity(m1Dir, '$m1Dir/../m11');
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m11_e2e'] = await _m11E2E(m1Dir);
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
  res['ok'] = (res['m11'] == null || (res['m11'] as Map)['ok'] == true) && (res['m11_e2e'] == null || (res['m11_e2e'] as Map)['ok'] == true) && (res['setup_e2e'] == null || (res['setup_e2e'] as Map)['ok'] == true) && (res['m10'] == null || (res['m10'] as Map)['ok'] == true) && (res['m10_e2e'] == null || (res['m10_e2e'] as Map)['ok'] == true) && (res['m9'] == null || (res['m9'] as Map)['ok'] == true) && (res['m9_e2e'] == null || (res['m9_e2e'] as Map)['ok'] == true) && res['quickjs_error'] == null && res['rest_error'] == null && res['parity_identical'] != false && (res['m1'] == null || (res['m1'] as Map)['ok'] == true) && (res['m2'] == null || (res['m2'] as Map)['ok'] == true) && (res['m3'] == null || (res['m3'] as Map)['ok'] == true) && (res['m4'] == null || (res['m4'] as Map)['ok'] == true) && (res['m4_e2e'] == null || (res['m4_e2e'] as Map)['ok'] == true) && (res['m5_e2e'] == null || (res['m5_e2e'] as Map)['ok'] == true) && (res['m6'] == null || (res['m6'] as Map)['ok'] == true) && (res['m7'] == null || (res['m7'] as Map)['ok'] == true) && (res['m8'] == null || (res['m8'] as Map)['ok'] == true) && (res['m6_e2e'] == null || (res['m6_e2e'] as Map)['ok'] == true) && (res['m8_e2e'] == null || (res['m8_e2e'] as Map)['ok'] == true) && (res['m3_e2e'] == null || (res['m3_e2e'] as Map)['ok'] == true) && (res['m2_e2e'] == null || (res['m2_e2e'] as Map)['ok'] == true) && (res['print'] as Map)['ok'] == true;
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
/// م3: puSave0/puCancel/puPay الحقيقية داخل QuickJS تعطي حرفياً ما تعطيه V8 (110 حالة).
Future<Map<String, dynamic>> _m3Parity(String m1, String dir) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final gold = jsonDecode(await File('$dir/golden.json').readAsString()) as List;
    final cases = jsonDecode(await File('$dir/cases.json').readAsString()) as List;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final meta = jsonEncode(fx['meta']);
    final pub = await db.readColl('pharmacy_products'), stock = await db.readColl('pharmacy_stock'), cost = await db.readColl('pharmacy_cost');
    CatalogEngine? eng;
    final bad = <String>[];
    final sw = Stopwatch()..start();
    var worst = 0;
    var worstCase = '';
    final slow = <String>[];
    for (var i = 0; i < cases.length; i++) {
      final c = cases[i] as Map<String, dynamic>;
      eng ??= await CatalogEngine.load(fixMs: fx['fixMs'] as int);
      eng.setData(pub: pub, stock: stock, cost: cost, owner: true);
      eng.setMeta(meta);
      final t = Stopwatch()..start();
      final out = c['fn'] == 'save' ? eng.m3Save(jsonEncode(c['draft']), jsonEncode(c['ctx'] ?? {})) : eng.m3Go(c['fn'] as String, c['arg'] as String, jsonEncode(c['ctx'] ?? {}));
      if (t.elapsedMilliseconds > worst) { worst = t.elapsedMilliseconds; worstCase = '${c['fn']}#$i'; }
      if (t.elapsedMilliseconds > 1500) slow.add('${c['fn']}#$i=${t.elapsedMilliseconds}');
      final norm = RegExp(r'"sup":\{"id":"s\d+"');
      if (out.replaceAll(norm, '"sup":{"id":"S"') != (gold[i] as String).replaceAll(norm, '"sup":{"id":"S"')) {
        bad.add('${c['fn']}#$i');
        if (!r.containsKey('first_diff')) {
          final g = gold[i] as String;
          var k = 0;
          while (k < g.length && k < out.length && g[k] == out[k]) k++;
          r['first_diff'] = {'i': i, 'at': k, 'gold': g.substring(k > 60 ? k - 60 : 0, (k + 160) > g.length ? g.length : k + 160), 'got': out.substring(k > 60 ? k - 60 : 0, (k + 160) > out.length ? out.length : k + 160)};
        }
      }
    }
    r['cases'] = cases.length;
    r['total_ms'] = sw.elapsedMilliseconds;
    r['worst_ms'] = worst; r['worst_case'] = worstCase; r['slow'] = slow;
    r['mismatch'] = bad;
    r['ok'] = bad.isEmpty && cases.isNotEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

Future<Map<String, dynamic>> _m9E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load();
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final svc = PurchaseService(rest, UserProfile.owner(diwanOwnerUid));
    final stockIds = {for (final k in (fx['stock'] as Map).keys) '$k'};
    final problems = <String>[];
    Map<String, dynamic> run(String j) => jsonDecode(j) as Map<String, dynamic>;
    var answers = <String, bool>{};
    Object? val;
    String? name;
    String ctx() => jsonEncode({'m9': 1, 'role': 'owner', 'uname': 'المدير', 'puAll': [], 'suppliers': [], 'ledger': [], 'answers': answers, 'val': val, 'name': name});
    final ids = {...stockIds};
    Future<Map<String, dynamic>> go(String fn, List<String> args) async {
      final res = run(eng.m4Call(fn, [...args, ctx()], wait: true));
      if ('${res['err']}'.isNotEmpty) problems.add('$fn: ${res['err']}');
      final docs = [];
      for (final b in (res['batches'] as List? ?? const [])) {
        b as Map;
        if (b['entries'] != null) {
          await svc.apply({'entries': b['entries'], 'op': b['op']}, stockIds: ids);
          for (final e in b['entries'] as List) {
            ids.add('${(e as Map)['pid']}');
          }
        } else {
          docs.addAll(b['docs'] as List);
        }
      }
      if (docs.isNotEmpty) await svc.apply({'docs': docs}, stockIds: ids);
      return res;
    }

    Future<Map<String, dynamic>?> doc(String c, String id) => rest.getDoc('$c/$id');
    Map<String, dynamic> draft(Map<String, dynamic> x) => {
          'id': 0, 'name': 'E2E Test Drug', 'brand': 'ACME', 'activeIngredient': '', 'department': (fx['meta'] as Map)['departments'] is List ? ((fx['meta'] as Map)['departments'] as List).first : 'قسم', 'category': '',
          'extraDepartments': [], 'extraCategories': [], 'form': '', 'formOther': '', 'details': '', 'meta': '', 'keywords': '', 'qty': 6, 'loose': 0, 'minQty': '', 'pricing': 'manual', 'costPrice': 1000, 'price': 1500, 'markupPct': '',
          'subCount': 0, 'subType': '', 'subPrice': '', 'batches': [], 'barcodes': ['9990001112223'], 'img': '', ...x
        };
    await go('__m9Save', [jsonEncode(draft({}))]);
    final made = (jsonDecode(eng.m4Call('__m9ByBarcode', ['9990001112223'])) as Map?)?['id'];
    final id = '$made';
    var pub = await doc('pharmacy_products', id), st = await doc('pharmacy_stock', id), co = await doc('pharmacy_cost', id);
    if (pub == null || pub['_su'] is! DateTime || pub['price'] != 1500) problems.add('new pub ${pub?['price']}');
    if (st == null || st['qty'] != 6) problems.add('new stock ${st?['qty']}');
    if (co == null || co['costPrice'] != 1000) problems.add('new cost ${co?['costPrice']}');
    await go('__m9Save', [jsonEncode(draft({'id': made, 'price': 2000, 'qty': 9, 'minQty': '4', 'name': 'E2E Test Drug 2'}))]);
    pub = await doc('pharmacy_products', id);
    st = await doc('pharmacy_stock', id);
    if (pub?['price'] != 2000 || pub?['name'] != 'E2E Test Drug 2') problems.add('edit pub ${pub?['price']} ${pub?['name']}');
    if (st?['qty'] != 9 || st?['minQty'] != 4 || st?['counted'] != true) problems.add('edit stock ${st?['qty']} ${st?['minQty']} ${st?['counted']}');
    val = {'q': 4, 'l': 0};
    await go('__m9Act', [jsonEncode({'kind': 'qty', 'id': made})]);
    if ((await doc('pharmacy_stock', id))?['qty'] != 4) problems.add('count ${(await doc('pharmacy_stock', id))?['qty']}');
    answers = {'أرشفة المادة؟': true};
    await go('__m9Act', [jsonEncode({'kind': 'arch', 'id': made})]);
    if ((await doc('pharmacy_products', id))?['arch'] != true) problems.add('arch');
    await go('__m9Act', [jsonEncode({'kind': 'unarch', 'id': made})]);
    await go('__m9Act', [jsonEncode({'kind': 'addcode', 'id': made, 'code': '9990001112230'})]);
    final codes = (await doc('pharmacy_products', id))?['barcodes'] as List?;
    if (codes == null || codes.length != 2) problems.add('codes $codes');
    await go('__m9Save', [jsonEncode(draft({'name': 'E2E Second', 'qty': 2, 'barcodes': ['9990001119999']}))]);
    final made2 = (jsonDecode(eng.m4Call('__m9ByBarcode', ['9990001119999'])) as Map?)?['id'];
    await go('__m9Act', [jsonEncode({'kind': 'merge', 'id': made2, 'dst': made})]);
    if ((await doc('pharmacy_stock', id))?['qty'] != 6) problems.add('merge qty ${(await doc('pharmacy_stock', id))?['qty']}');
    if (await doc('pharmacy_products', '$made2') != null) problems.add('merged product not deleted');
    if (await doc('pharmacy_tomb', '$made2') == null) problems.add('no tombstone');
    if (await doc('pharmacy_trash', '$made2') == null) problems.add('no trash');
    await go('__m9Act', [jsonEncode({'kind': 'delete', 'id': made})]);
    if (await doc('pharmacy_products', id) != null || await doc('pharmacy_stock', id) != null) problems.add('delete left docs');
    final before = await doc('pharmacy', 'metadata');
    await go('__m9Tax', [jsonEncode({'kind': 'addDept', 'name': 'قسم اختبار'})]);
    final md = await doc('pharmacy', 'metadata');
    if (md == null || !(md['departments'] as List).contains('قسم اختبار')) problems.add('dept not saved');
    if (before != null && md != null && before.keys.any((k) => !md.containsKey(k))) problems.add('metadata fields lost');
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}
Future<Map<String, dynamic>> _m4Parity(String m1, String dir) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final gold = jsonDecode(await File('$dir/golden.json').readAsString()) as List;
    final cases = jsonDecode(await File('$dir/cases.json').readAsString()) as List;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final meta = jsonEncode(fx['meta']);
    final pub = await db.readColl('pharmacy_products'), stock = await db.readColl('pharmacy_stock'), cost = await db.readColl('pharmacy_cost');
    CatalogEngine? eng;
    final bad = <String>[];
    final sw = Stopwatch()..start();
    var worst = 0;
    var worstCase = '';
    final slow = <String>[];
    final norm = RegExp(r'"id":"(lg|s)\d{6,}"|lg\d{12,}|\bf[um][0-9a-z]{10,14}\b|\bc[0-9a-z]{11,15}\b|\bex[0-9a-z]{10,16}\b');
    for (var i = 0; i < cases.length; i++) {
      final c = cases[i] as Map<String, dynamic>;
      eng ??= await CatalogEngine.load(fixMs: fx['fixMs'] as int);
      eng.setData(pub: pub, stock: stock, cost: cost, owner: true);
      eng.setMeta(meta);
      if (File('$dir/data.json').existsSync()) eng.m4Call('__m11Data', [File('$dir/data.json').readAsStringSync()]);
      final t = Stopwatch()..start();
      final out = eng.m4Call(c['fn'] as String, [for (final a in c['args'] as List) a as String], wait: c['wait'] == true);
      if (t.elapsedMilliseconds > worst) { worst = t.elapsedMilliseconds; worstCase = '${c['fn']}#$i'; }
      if (t.elapsedMilliseconds > 1500) slow.add('${c['fn']}#$i=${t.elapsedMilliseconds}');
      final g = gold[i] as String;
      if (out.replaceAll(norm, '"id":"R"') != g.replaceAll(norm, '"id":"R"')) {
        bad.add('${c['fn']}#$i');
        if (!r.containsKey('first_diff')) {
          var k = 0;
          while (k < g.length && k < out.length && g[k] == out[k]) k++;
          r['first_diff'] = {'i': i, 'at': k, 'gold': g.substring(k > 60 ? k - 60 : 0, (k + 160) > g.length ? g.length : k + 160), 'got': out.substring(k > 60 ? k - 60 : 0, (k + 160) > out.length ? out.length : k + 160)};
        }
      }
    }
    r['cases'] = cases.length;
    r['total_ms'] = sw.elapsedMilliseconds;
    r['worst_ms'] = worst; r['worst_case'] = worstCase; r['slow'] = slow;
    r['mismatch'] = bad;
    r['ok'] = bad.isEmpty && cases.isNotEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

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
      if (e.m2ReceiptJson(m['bill'] as String) != m['rc']) bad.add('receipt#$n');
      final e2 = await fresh(owner);
      final ij = e2.m2IssueJson(m['bill'] as String);
      if (ij != m['issue']) bad.add('issue#$n');
      if (jsonEncode(e2.m2Eligible(m['bill'] as String)) != m['elig']) bad.add('elig#$n');
      if (e2.m2CancelJson(jsonEncode((jsonDecode(ij) as Map)['bill'])) != m['can']) bad.add('cancel#$n');
      {
        final e3 = await fresh(owner);
        final i3 = jsonDecode(e3.m2IssueJson(m['bill'] as String)) as Map<String, dynamic>;
        final res = jsonDecode(e3.m2EditJson(jsonEncode(i3['bill']), m['editNew'] as String)) as Map<String, dynamic>;
        (res['bill'] as Map).remove('editedAt');
        if (jsonEncode(res) != m['edit']) bad.add('edit#$n');
      }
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

/// من البداية للنهاية على محاكي Firestore المحلي (ليس السحابة): فاتورة حقيقية عبر منطق الويب ثم SaleService.
/// م3 على المحاكي: وارد → إعادة إرسال → تسديد → تعديل → إلغاء، والتحقق من الكميات والأختام في السحابة.
Future<Map<String, dynamic>> _m4E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final svc = PurchaseService(rest, UserProfile.owner(diwanOwnerUid));
    final stockIds = {for (final k in (fx['stock'] as Map).keys) '$k'};
    final prods = eng.products().where((p) => ((p['subCount'] as num?) ?? 0) < 2).skip(2).take(2).toList();
    final ids = [for (final p in prods) '${p['id']}'];
    await rest.commit([
      for (final id in ids)
        FsWrite.merge('pharmacy_stock/$id', set: {'qty': (fx['stock'] as Map)[id]['qty'], 'loose': (fx['stock'] as Map)[id]['loose'], if ((fx['stock'] as Map)[id]['bt'] != null) 'bt': (fx['stock'] as Map)[id]['bt']}, serverTime: const ['_su'], mustExist: false),
    ]);
    Future<Map<String, num>> qtys() async => {for (final id in ids) id: ((await rest.getDoc('pharmacy_stock/$id'))!['qty'] as num)};
    final before = await qtys();
    final problems = <String>[];
    final uid = 'f${DateTime.now().millisecondsSinceEpoch}';
    Map<String, dynamic> run(String j) => jsonDecode(j) as Map<String, dynamic>;
    // وارد أساسي (قائمة شراء ترتبط بها المردودات)
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < prods.length; i++) {
      final it = jsonDecode(eng.m3NewItem((prods[i]['id'] as num).toInt(), false)) as Map<String, dynamic>;
      it['qty'] = 4;
      it['bonus'] = i == 0 ? 2 : '';
      it['cost'] = 2000 + i * 500;
      it['expiry'] = '2029-0${i + 1}';
      items.add(it);
    }
    final d1 = {'supplier': 'مذخر مردود', 'no': 'R-$uid', 'date': '2026-12-17', 'items': items, 'returnAmt': '', 'paid': '', 'notes': '', 'stmt': false, 'useEntry': false, 'cash': false, 'updStock': true, 'uid': uid};
    final r1 = run(eng.m3Save(jsonEncode(d1), jsonEncode({'puAll': [], 'answers': {}})));
    if (r1['rec'] == null) problems.add('purchase: ${r1['warn']} ${r1['err']}');
    final pu = Map<String, dynamic>.from(r1['rec'] as Map);
    await svc.apply(r1, stockIds: stockIds);
    final q1 = await qtys();
    if (q1[ids[0]]! - before[ids[0]]! != 6) problems.add('purchase qty0 +${q1[ids[0]]! - before[ids[0]]!} want 6');
    final ledger = <Map<String, dynamic>>[];
    String ctx({Map<String, dynamic> dom = const {}, Map<String, bool> answers = const {}, Object? input}) => jsonEncode({'puAll': [pu], 'suppliers': [], 'ledger': ledger, 'dom': dom, 'answers': answers, 'input': input, 'days': 30});
    // 1) مردود مرتبط بالقائمة: مادة 1 عدد 1 + بونص 2 (مجموع -3)، مادة 2 عدد 1 (-1)
    final lines = [for (final l in jsonDecode(eng.m4Call('__m4Lines', ['${pu['id']}', ctx()])) as List) Map<String, dynamic>.from(l as Map)];
    if (lines.length != 2) problems.add('lines=${lines.length}');
    lines[0]['qty'] = 1;
    lines[0]['bon'] = true;
    lines[0]['bq'] = 2;
    lines[1]['qty'] = 1;
    final evId = 'lg${DateTime.now().millisecondsSinceEpoch}1';
    final draft = {'sup': 'مذخر مردود', 'date': '2026-12-17', 'listId': pu['id'], 'lines': lines, 'reason': 'تالف', 'amount': '', 'note': '', 'cn': '', 'cnDate': '', 'mode': 'net', 'deduct': true, 'stmt': false, 'evId': evId};
    final a1 = run(eng.m4Call('__m4Ret', [jsonEncode(draft), ctx()], wait: true));
    if ('${a1['err']}'.isNotEmpty || (a1['evs'] as List).isEmpty) problems.add('ret: ${a1['warn']} ${a1['err']}');
    final o1 = await svc.apply(a1, stockIds: stockIds);
    final q2 = await qtys();
    if (q1[ids[0]]! - q2[ids[0]]! != 3) problems.add('ret qty0 -${q1[ids[0]]! - q2[ids[0]]!} want 3');
    if (q1[ids[1]]! - q2[ids[1]]! != 1) problems.add('ret qty1 -${q1[ids[1]]! - q2[ids[1]]!} want 1');
    final ev = await rest.getDoc('pharmacy_ledger/$evId');
    if (ev == null) {
      problems.add('no ledger doc');
    } else {
      if (ev['_su'] is! DateTime || ev['_u'] is! String) problems.add('ledger doc missing _su/_u');
    }
    if ((await rest.getDoc('pharmacy_moves/${Uri.encodeComponent('lgret:$evId')}')) == null) problems.add('no lgret move');
    // إعادة الإرسال لا تنقص مرتين
    final o1b = await svc.apply(a1, stockIds: stockIds);
    final q2b = await qtys();
    if (q2b[ids[0]] != q2[ids[0]]) problems.add('double deduct after replay');
    r['ret_replay'] = '$o1/$o1b';
    ledger.add(Map<String, dynamic>.from((a1['evs'] as List).first as Map));
    // 2) فاتورة المردود
    final a2 = run(eng.m4Call('__m4Go', ['lgSetCn', jsonEncode([evId]), ctx(dom: {'swCnNo': 'CN-77', 'swCnDate': '2026-12-18'})], wait: true));
    await svc.apply(a2, stockIds: stockIds);
    final ev2 = await rest.getDoc('pharmacy_ledger/$evId');
    if (ev2?['cnNo'] != 'CN-77') problems.add('cnNo=${ev2?['cnNo']}');
    ledger
      ..clear()
      ..add(Map<String, dynamic>.from((a2['evs'] as List).first as Map));
    // 3) تسديد لمذخر بخصم + وصل مقبوض
    final a3 = run(eng.m4Call('__m4Go', ['lgPayForm', jsonEncode(['pay', null]), ctx(dom: {'swPS': 'مذخر مردود', 'swPDt': '2026-12-17', 'swPG': '95000', 'swPP': '5', 'swPD': {'value': '5000'}, 'swPBy': 'me', 'swPNo': '', 'swPNote': '', 'swPSt': {'checked': true}})], wait: true));
    await svc.apply(a3, stockIds: stockIds);
    final payEv = (a3['evs'] as List).first as Map;
    final pd = await rest.getDoc('pharmacy_ledger/${payEv['id']}');
    if (pd == null || (pd['gross'] as num?) != 100000 || (pd['disc'] as num?) != 5000) problems.add('pay doc gross=${pd?['gross']} disc=${pd?['disc']}');
    final a4 = run(eng.m4Call('__m4Go', ['lgPayForm', jsonEncode(['recv', null]), ctx(dom: {'swPDt': '2026-12-17', 'swPNo': 'W9', 'swPA': '250000', 'swPNote': ''})], wait: true));
    await svc.apply(a4, stockIds: stockIds);
    final rcv = (a4['evs'] as List).first as Map;
    if ((await rest.getDoc('pharmacy_ledger/${rcv['id']}')) == null) problems.add('no receipt doc');
    // 4) إغلاق الشهر
    final a5 = run(eng.m4Call('__m4Go', ['lgToggleClose', jsonEncode(['2026-12']), ctx(answers: {'إغلاق شهر 12/2026؟': true})], wait: true));
    await svc.apply(a5, stockIds: stockIds);
    final cd = await rest.getDoc('pharmacy_ledger/close-2026-12');
    if (cd == null || cd['_su'] is! DateTime) problems.add('close doc');
    // 5) حذف المردود مع إعادة الكميات
    final a6 = run(eng.m4Call('__m4Go', ['lgDelRet', jsonEncode([evId]), ctx(answers: {'حذف المردود؟': true}, input: 1)], wait: true));
    await svc.apply(a6, stockIds: stockIds);
    final q6 = await qtys();
    for (final id in ids) {
      if (q6[id] != q1[id]) problems.add('del restore $id cloud=${q6[id]} want=${q1[id]}');
    }
    final ev6 = await rest.getDoc('pharmacy_ledger/$evId');
    if (ev6?['del'] != true) problems.add('ret not deleted');
    await svc.apply(a6, stockIds: stockIds);
    final q6b = await qtys();
    for (final id in ids) {
      if (q6b[id] != q6[id]) problems.add('del double restore $id');
    }
    // 6) إلغاء الوارد: كل شيء يعود كما كان
    final a7 = run(eng.m3Go('puCancel', '${pu['id']}', jsonEncode({'puAll': [pu], 'answers': {'إلغاء الوارد؟': true}})));
    await svc.apply(a7, oldRec: pu, stockIds: stockIds);
    final q7 = await qtys();
    for (final id in ids) {
      if (q7[id] != before[id]) problems.add('final qty $id cloud=${q7[id]} was=${before[id]}');
    }
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

Future<Map<String, dynamic>> _m5E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final svc = PurchaseService(rest, UserProfile.owner(diwanOwnerUid));
    final stockIds = {for (final k in (fx['stock'] as Map).keys) '$k'};
    final seenNames = <String>{};
    final prods = eng.products().where((p) => ((p['subCount'] as num?) ?? 0) < 2 && seenNames.add('${p['name']}'.toLowerCase())).skip(4).take(2).toList();
    final ids = [for (final p in prods) '${p['id']}'];
    await rest.commit([
      for (final id in ids)
        FsWrite.merge('pharmacy_stock/$id', set: {'qty': (fx['stock'] as Map)[id]['qty'], 'loose': (fx['stock'] as Map)[id]['loose'], if ((fx['stock'] as Map)[id]['bt'] != null) 'bt': (fx['stock'] as Map)[id]['bt']}, serverTime: const ['_su'], mustExist: false),
    ]);
    Future<Map<String, num>> qtys() async => {for (final id in ids) id: ((await rest.getDoc('pharmacy_stock/$id'))!['qty'] as num)};
    final before = await qtys();
    final problems = <String>[];
    final ledger = <Map<String, dynamic>>[];
    Map<String, dynamic> run(String j) => jsonDecode(j) as Map<String, dynamic>;
    String ctx({Map<String, dynamic> dom = const {}, Map<String, bool> answers = const {}, Object? input}) => jsonEncode({'puAll': [], 'suppliers': [], 'ledger': ledger, 'dom': dom, 'answers': answers, 'input': input, 'days': 30});
    Future<void> doApply(Map<String, dynamic> res) async {
      if ('${res['err']}'.isNotEmpty) problems.add('bridge: ${res['err']}');
      for (final p in (res['pre'] as List? ?? const [])) {
        await svc.apply({'entries': (p as Map)['entries'], 'op': p['op']}, stockIds: stockIds);
      }
      await svc.apply(res, stockIds: stockIds);
      for (final e in (res['evs'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(e as Map);
        ledger.removeWhere((x) => x['id'] == m['id']);
        ledger.add(m);
      }
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // 1) مناقلة إرسال: إنقاص 3 من المادة 0
    final xId = 'lgx$stamp';
    final xd = {
      'evId': xId, 'pharmacy': 'صيدلية اختبار', 'dir': 'out', 'mode': 'credit', 'date': '2026-12-17', 'note': '', 'stock': true,
      'lines': [{'pid': prods[0]['id'], 'name': prods[0]['name'], 'qty': 1, 'cost': 1000, 'expiry': ''}],
    };
    final x1 = run(eng.m4Call('__m5Xsave', [jsonEncode(xd), ctx(answers: {'الكمية أكبر من الموجود في المخزن': true})], wait: true));
    await doApply(x1);
    final q1 = await qtys();
    final want1 = before[ids[0]]! - 1 < 0 ? 0 : before[ids[0]]! - 1;
    if (q1[ids[0]] != want1) problems.add('xfer out qty ${q1[ids[0]]} want $want1');
    final xd1 = await rest.getDoc('pharmacy_ledger/$xId');
    if (xd1 == null || xd1['_su'] is! DateTime || xd1['kind'] != 'xfer') problems.add('xfer doc ${xd1?['kind']}');
    await doApply(x1);
    if ((await qtys())[ids[0]] != q1[ids[0]]) problems.add('xfer replay double');
    // 2) مناقلة استلام: زيادة 2 للمادة 1
    final yId = 'lgy$stamp';
    final x2 = run(eng.m4Call('__m5Xsave', [jsonEncode({...xd, 'evId': yId, 'dir': 'in', 'lines': [{'pid': prods[1]['id'], 'name': prods[1]['name'], 'qty': 2, 'cost': 500, 'expiry': ''}]}), ctx()], wait: true));
    await doApply(x2);
    final q2 = await qtys();
    if (q2[ids[1]]! - before[ids[1]]! != 2) problems.add('xfer in +${q2[ids[1]]! - before[ids[1]]!}');
    // 3) دفعة بين الصيدليات
    final x3 = run(eng.m4Call('__m4Go', ['lgXpayForm', jsonEncode([]), ctx(dom: {'lgxfSel': 'صيدلية اختبار', 'swXP': 'صيدلية اختبار', 'swXD': 'recv', 'swXA': '40000', 'swXT': '2026-12-17', 'swXN': ''})], wait: true));
    await doApply(x3);
    final xv = run(eng.m4Call('__m5Xfer', [ctx(), jsonEncode({'type': 'month', 'month': '2026-12', 'ph': 'صيدلية اختبار'})]));
    if (_n5(xv['out']) != 1000 || _n5(xv['inn']) != 1000 || _n5(xv['recv']) != 40000) problems.add('xfer view ${xv['out']}/${xv['inn']}/${xv['recv']}');
    // 4) حذف المناقلة الأولى مع عكس المخزن
    final d1 = run(eng.m4Call('__m4Go', ['lgDelEvent', jsonEncode([xId]), ctx(answers: {'حذف هذا السجل؟': true}, input: 1)], wait: true));
    await doApply(d1);
    final q4 = await qtys();
    if (q4[ids[0]] != before[ids[0]]) problems.add('xfer del restore ${q4[ids[0]]} want ${before[ids[0]]}');
    await doApply(d1);
    if ((await qtys())[ids[0]] != q4[ids[0]]) problems.add('xfer del replay double');
    // 5) بونص مستلم مع إضافة للمخزن ثم تعديل (عكس + إضافة) ثم حذف
    final bd = {'name': prods[0]['name'], 'company': 'Co', 'qty': 5, 'expiry': '', 'supplier': 'مذخر بونص', 'listNo': 'B1', 'date': '2026-12-17', 'rep': '', 'sale': '', 'stockAdd': true};
    Map<String, dynamic> bdom(Map<String, dynamic> v) => {'swQN': v['name'], 'swQC': v['company'], 'swQQ': '${v['qty']}', 'swQX': v['expiry'], 'swQS': v['supplier'], 'swQL': v['listNo'], 'swQD': v['date'], 'swQR': v['rep'], 'swQV': v['sale'], 'swQK': {'checked': v['stockAdd']}};
    final b1 = run(eng.m4Call('__m4Go', ['lgBreqAdd', jsonEncode([null]), ctx(dom: bdom(bd))], wait: true));
    await doApply(b1);
    final qb1 = await qtys();
    if (qb1[ids[0]]! - q4[ids[0]]! != 5) problems.add('bonus +${qb1[ids[0]]! - q4[ids[0]]!}');
    final bId = '${((b1['evs'] as List).first as Map)['id']}';
    final bdoc = await rest.getDoc('pharmacy_ledger/$bId');
    if (bdoc == null || bdoc['_su'] is! DateTime || bdoc['applied'] != true) problems.add('bonus doc ${bdoc?['applied']}');
    await doApply(b1);
    if ((await qtys())[ids[0]] != qb1[ids[0]]) problems.add('bonus replay double');
    final b2 = run(eng.m4Call('__m4Go', ['lgBreqAdd', jsonEncode([bId]), ctx(dom: bdom({...bd, 'qty': 7}))], wait: true));
    if ((b2['pre'] as List? ?? const []).length != 1) problems.add('bonus edit pre=${(b2['pre'] as List?)?.length}');
    await doApply(b2);
    final qb2 = await qtys();
    if (qb2[ids[0]]! - q4[ids[0]]! != 7) problems.add('bonus edit net +${qb2[ids[0]]! - q4[ids[0]]!} want 7');
    final b3 = run(eng.m4Call('__m4Go', ['lgBreqDel', jsonEncode([bId]), ctx(answers: {'حذف هذا البونص؟': true})], wait: true));
    await doApply(b3);
    final qb3 = await qtys();
    if (qb3[ids[0]] != q4[ids[0]]) problems.add('bonus del ${qb3[ids[0]]} want ${q4[ids[0]]}');
    // 6) حذف المناقلة الثانية مع العكس ثم المقارنة النهائية
    final d2 = run(eng.m4Call('__m4Go', ['lgDelEvent', jsonEncode([yId]), ctx(answers: {'حذف هذا السجل؟': true}, input: 1)], wait: true));
    await doApply(d2);
    final qf = await qtys();
    for (final id in ids) {
      if (qf[id] != before[id]) problems.add('final qty $id cloud=${qf[id]} was=${before[id]}');
    }
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

Future<Map<String, dynamic>> _m3E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final svc = PurchaseService(rest, UserProfile.owner(diwanOwnerUid));
    final stockIds = {for (final k in (fx['stock'] as Map).keys) '$k'};
    final prods = eng.products().where((p) => ((p['subCount'] as num?) ?? 0) < 2).take(2).toList();
    final ids = [for (final p in prods) '${p['id']}'];
    // إعادة الكميات في المحاكي إلى قيم الاختبار
    await rest.commit([
      for (final id in ids)
        FsWrite.merge('pharmacy_stock/$id', set: {'qty': (fx['stock'] as Map)[id]['qty'], 'loose': (fx['stock'] as Map)[id]['loose'], if ((fx['stock'] as Map)[id]['bt'] != null) 'bt': (fx['stock'] as Map)[id]['bt']}, serverTime: const ['_su'], mustExist: false),
    ]);
    Future<Map<String, num>> qtys() async => {for (final id in ids) id: ((await rest.getDoc('pharmacy_stock/$id'))!['qty'] as num)};
    final before = await qtys();
    final problems = <String>[];
    final uid = 'e${DateTime.now().millisecondsSinceEpoch}';
    Map<String, dynamic> draft(int q, {String? editId}) {
      final items = <Map<String, dynamic>>[];
      for (var i = 0; i < prods.length; i++) {
        final it = jsonDecode(eng.m3NewItem((prods[i]['id'] as num).toInt(), false)) as Map<String, dynamic>;
        it['qty'] = q;
        it['bonus'] = i == 0 ? 1 : '';
        it['cost'] = 1000 + i * 500;
        it['expiry'] = '2029-0${i + 1}';
        items.add(it);
      }
      return {if (editId != null) 'editId': editId, 'supplier': 'مذخر اختبار', 'no': 'E2E-$uid', 'date': '2026-12-17', 'items': items, 'returnAmt': '', 'paid': '', 'notes': '', 'stmt': false, 'useEntry': false, 'cash': false, 'updStock': true, 'uid': editId == null ? uid : '${uid}x'};
    }
    Map<String, dynamic> run(String j) => jsonDecode(j) as Map<String, dynamic>;
    // 1) وارد جديد
    final d1 = draft(3);
    final r1 = run(eng.m3Save(jsonEncode(d1), jsonEncode({'puAll': [], 'answers': {}})));
    if ((r1['warn'] as String).isNotEmpty || r1['rec'] == null) problems.add('save warn=${r1['warn']} err=${r1['err']}');
    final rec1 = Map<String, dynamic>.from(r1['rec'] as Map);
    final recId = rec1['id'] as String;
    final o1 = await svc.apply(r1, stockIds: stockIds);
    var q1 = await qtys();
    if ((q1[ids[0]]! - before[ids[0]]!) != 4) problems.add('qty0 +${q1[ids[0]]! - before[ids[0]]!} want 4');
    if ((q1[ids[1]]! - before[ids[1]]!) != 3) problems.add('qty1 +${q1[ids[1]]! - before[ids[1]]!} want 3');
    final pdoc = await rest.getDoc('pharmacy_purchases/$recId');
    if (pdoc == null) problems.add('no purchase doc');
    if (pdoc != null && (pdoc['_su'] is! DateTime || pdoc['_u'] is! String)) problems.add('purchase missing _su/_u');
    if ((await rest.getDoc('pharmacy_moves/${Uri.encodeComponent((r1['op'] as Map)['key'] as String)}')) == null) problems.add('no move');
    if (((await rest.getDoc('pharmacy_cost/${ids[0]}'))?['costPrice'] as num?) != 1000) problems.add('cost not set');
    // 2) إعادة إرسال نفسها: لا تضاعف
    final o2 = await svc.apply(r1, stockIds: stockIds);
    final q2 = await qtys();
    if (q2[ids[0]] != q1[ids[0]]) problems.add('double add after replay');
    r['replay'] = '$o1/$o2';
    // 3) تسديد
    final r3 = run(eng.m3Go('puPay', recId, jsonEncode({'puAll': [rec1], 'input': '1000'})));
    await svc.apply(r3, oldRec: rec1);
    final p3 = await rest.getDoc('pharmacy_purchases/$recId');
    if ((p3?['paid'] as num?) != 1000) problems.add('paid=${p3?['paid']}');
    final rec3 = Map<String, dynamic>.from((r3['rec'] as Map));
    // 4) تعديل: العدد 3 → 5 (+2 لكل مادة)
    final r4 = run(eng.m3Save(jsonEncode(draft(5, editId: recId)), jsonEncode({'puAll': [rec3], 'answers': {}})));
    if ((r4['warn'] as String).isNotEmpty || r4['rec'] == null) problems.add('edit warn=${r4['warn']} err=${r4['err']}');
    await svc.apply(r4, oldRec: rec3, stockIds: stockIds);
    final q4 = await qtys();
    if ((q4[ids[0]]! - before[ids[0]]!) != 6) problems.add('edit qty0 +${q4[ids[0]]! - before[ids[0]]!} want 6');
    if ((q4[ids[1]]! - before[ids[1]]!) != 5) problems.add('edit qty1 +${q4[ids[1]]! - before[ids[1]]!} want 5');
    final rec4 = Map<String, dynamic>.from(r4['rec'] as Map);
    // 5) إلغاء: ترجع الكميات كما كانت
    final r5 = run(eng.m3Go('puCancel', recId, jsonEncode({'puAll': [rec4], 'answers': {'إلغاء الوارد؟': true}})));
    await svc.apply(r5, oldRec: rec4, stockIds: stockIds);
    final q5 = await qtys();
    for (final id in ids) {
      if (q5[id] != before[id]) problems.add('cancel qty $id cloud=${q5[id]} was=${before[id]}');
    }
    final p5 = await rest.getDoc('pharmacy_purchases/$recId');
    if (p5?['cancelled'] != true) problems.add('not cancelled');
    if (p5 != null && p5['_su'] is! DateTime) problems.add('cancel lost _su');
    final r6 = await svc.apply(r5, oldRec: rec4, stockIds: stockIds);
    final q6 = await qtys();
    for (final id in ids) {
      if (q6[id] != before[id]) problems.add('cancel double $id');
    }
    r['cancel_replay'] = '$r6';
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

Future<Map<String, dynamic>> _m2E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    // مواد متوفرة بكمية كافية
    final prods = eng.products().where((p) => (p['qty'] as num) >= 6 && ((p['subCount'] as num?) ?? 0) < 2).take(3).toList();
    final items = [for (final p in prods) (jsonDecode(eng.m2ItemJson((p['id'] as num).toInt(), 'pack')) as Map<String, dynamic>)..['qty'] = 2];
    final billId = 'e2e${DateTime.now().millisecondsSinceEpoch}';
    final bill = {'id': billId, 'no': 'INV-1E2E-0001', 'items': items, 'discount': '', 'paid': '', 'deduct': true, 'issued': false, 'date': '2026-12-17'};
    // إعادة المخزون في المحاكي إلى قيم الاختبار (يجعل الفحص قابلاً للتكرار)
    await rest.commit([
      for (final p in prods) FsWrite.merge('pharmacy_stock/${p['id']}', set: {'qty': (fx['stock'] as Map)['${p['id']}']['qty'], 'loose': (fx['stock'] as Map)['${p['id']}']['loose'], if ((fx['stock'] as Map)['${p['id']}']['bt'] != null) 'bt': (fx['stock'] as Map)['${p['id']}']['bt']}, mustExist: false)
    ]);
    final before = {for (final p in prods) '${p['id']}': (await rest.getDoc('pharmacy_stock/${p['id']}'))!};
    final issue = jsonDecode(eng.m2IssueJson(jsonEncode(bill))) as Map<String, dynamic>;
    final svc = SaleService(rest, UserProfile.owner(diwanOwnerUid));
    final o1 = await svc.issue(issue);
    final problems = <String>[];
    for (final e in issue['entries'] as List) {
      final id = '${e['pid']}';
      final after = (await rest.getDoc('pharmacy_stock/$id'))!;
      if (after['qty'] != e['tq']) problems.add('qty $id cloud=${after['qty']} web=${e['tq']}');
      if ((after['qty'] as num) != (before[id]!['qty'] as num) + (e['dq'] as num)) problems.add('delta $id');
      if (after['_su'] is! DateTime) problems.add('no _su $id');
    }
    if (await rest.getDoc('pharmacy_invoices/$billId') == null) problems.add('no invoice');
    if (await rest.getDoc('pharmacy_moves/${Uri.encodeComponent('$billId:sale')}') == null) problems.add('no move');
    final o2 = await svc.issue(issue); // إعادة إرسال
    for (final e in issue['entries'] as List) {
      final after = (await rest.getDoc('pharmacy_stock/${e['pid']}'))!;
      if (after['qty'] != e['tq']) problems.add('double-deduct ${e['pid']}');
    }
    // إلغاء الفاتورة: يرجع المخزون لما كان عليه، والتكرار لا يرجّع مرتين
    final issuedBill = Map<String, dynamic>.from(issue['bill'] as Map);
    final cj = jsonDecode(eng.m2CancelJson(jsonEncode(issuedBill))) as Map<String, dynamic>;
    final c1 = await svc.cancel(issuedBill, cj);
    for (final p in prods) {
      final id = '${p['id']}';
      final after = (await rest.getDoc('pharmacy_stock/$id'))!;
      if (after['qty'] != before[id]!['qty']) problems.add('cancel qty $id cloud=${after['qty']} was=${before[id]!['qty']}');
    }
    final invDoc = await rest.getDoc('pharmacy_invoices/$billId');
    if (invDoc?['cancelled'] != true) problems.add('invoice not cancelled');
    final c2 = await svc.cancel(issuedBill, cj);
    for (final p in prods) {
      final after = (await rest.getDoc('pharmacy_stock/${p['id']}'))!;
      if (after['qty'] != before['${p['id']}']!['qty']) problems.add('cancel double ${p['id']}');
    }
    r['cancel'] = '$c1/$c2';
    // تعديل ثم إلغاء ثم حذف نهائي (فاتورة جديدة)
    try {
      final eid = 'e2ee${DateTime.now().millisecondsSinceEpoch}';
      final eBill = {...bill, 'id': eid, 'no': 'INV-1E2E-0002'};
      final eBefore = {for (final p in prods) '${p['id']}': (await rest.getDoc('pharmacy_stock/${p['id']}'))!['qty']};
      final eIssue = jsonDecode(eng.m2IssueJson(jsonEncode(eBill))) as Map<String, dynamic>;
      await svc.issue(eIssue);
      final inv1 = (await rest.getDoc('pharmacy_invoices/$eid'))!;
      if (inv1['_su'] is! DateTime || inv1['_u'] is! String) problems.add('invoice missing _su/_u');
      final nb = Map<String, dynamic>.from(jsonDecode(jsonEncode(eIssue['bill'])) as Map);
      final its = [for (final i in nb['items'] as List) Map<String, dynamic>.from(i as Map)];
      its[0]['qty'] = ((its[0]['qty'] as num?) ?? 0) + 1;
      nb['items'] = its;
      nb['discount'] = '';
      final ed = jsonDecode(eng.m2EditJson(jsonEncode(eIssue['bill']), jsonEncode(nb))) as Map<String, dynamic>;
      await svc.edit(ed);
      for (final e in ed['entries'] as List) {
        final after = (await rest.getDoc('pharmacy_stock/${e['pid']}'))!['qty'];
        if (after != e['tq']) problems.add('edit qty ${e['pid']} cloud=$after web=${e['tq']}');
      }
      final inv2 = (await rest.getDoc('pharmacy_invoices/$eid'))!;
      if (((inv2['items'] as List)[0] as Map)['qty'] != its[0]['qty']) problems.add('edit items not saved');
      if (inv2['editedAt'] == null) problems.add('no editedAt');
      final ec = jsonDecode(eng.m2CancelJson(jsonEncode(ed['bill']))) as Map<String, dynamic>;
      await svc.cancel(Map<String, dynamic>.from(ed['bill'] as Map), ec);
      for (final p in prods) {
        final after = (await rest.getDoc('pharmacy_stock/${p['id']}'))!['qty'];
        if (after != eBefore['${p['id']}']) problems.add('edit+cancel qty ${p['id']}');
      }
      final cInv = (await rest.getDoc('pharmacy_invoices/$eid'))!;
      await svc.deleteCancelled(cInv);
      if (await rest.getDoc('pharmacy_invoices/$eid') != null) problems.add('not deleted');
      if (await rest.getDoc('pharmacy_trash/invoice_$eid') == null) problems.add('no trash copy');
      r['edit_delete'] = 'ok';
    } catch (e) {
      problems.add('edit flow: $e');
    }
    // موظف (بيع فقط): يصدر فاتورة ثم يلغيها بقواعد Firestore الحقيقية
    try {
      await rest.commit([FsWrite.merge('pharmacy_users/seller1', set: {'active': true, 'perms': {'sell': true, 'cancelOwn': true}, 'name': 'بائع'}, mustExist: false)]);
      final srest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
        ..session = RestSession(uid: 'seller1', email: '', idToken: devJwt('seller1'), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
      final su = UserProfile.fromDoc('seller1', {'perms': {'sell': true, 'cancelOwn': true}, 'name': 'بائع'});
      final ssvc = SaleService(srest, su);
      final sid = 'e2es${DateTime.now().millisecondsSinceEpoch}';
      final sBill = {...bill, 'id': sid, 'no': 'INV-XAB-0001'};
      final sBefore = {for (final p in prods) '${p['id']}': (await rest.getDoc('pharmacy_stock/${p['id']}'))!['qty']};
      final sIssue = jsonDecode(eng.m2IssueJson(jsonEncode(sBill))) as Map<String, dynamic>;
      final so1 = await ssvc.issue(sIssue);
      final sCancel = jsonDecode(eng.m2CancelJson(jsonEncode(sIssue['bill']))) as Map<String, dynamic>;
      final so2 = await ssvc.cancel(Map<String, dynamic>.from(sIssue['bill'] as Map), sCancel);
      for (final p in prods) {
        final after = (await rest.getDoc('pharmacy_stock/${p['id']}'))!['qty'];
        if (after != sBefore['${p['id']}']) problems.add('seller cancel qty ${p['id']}');
      }
      if ((await rest.getDoc('pharmacy_invoices/$sid'))?['cancelled'] != true) problems.add('seller invoice not cancelled');
      r['seller'] = '$so1/$so2';
    } catch (e) {
      problems.add('seller flow: $e');
    }
    if (c1 != SaleOutcome.committed || c2 != SaleOutcome.alreadyDone) problems.add('cancel outcomes');
    r['outcome_first'] = '$o1';
    r['outcome_replay'] = '$o2';
    r['lines'] = items.length;
    r['problems'] = problems;
    r['ok'] = problems.isEmpty && o1 == SaleOutcome.committed && o2 == SaleOutcome.alreadyDone && items.isNotEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

/// فحوص الطباعة التي لا تحتاج طابعة: تسلسل ESC/POS يُفك فيعيد الصورة نفسها، وباركود Code128 وعتبة التحويل.
Map<String, dynamic> _printChecks() {
  final r = <String, dynamic>{};
  final bad = <String>[];
  for (final (w, h) in [(576, 301), (384, 10), (576, 128), (576, 1)]) {
    final rb = w >> 3;
    final bytes = Uint8List(rb * h);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = (i * 31 + (i >> 3) * 7) & 0xFF;
    }
    final b = Bitmap1(w, h, bytes);
    final out = EscPos.receipt(b, cut: true, drawer: true);
    final back = EscPos.decodeRaster(out);
    if (back.width != w || back.height != h || !_same(back.bytes, bytes)) bad.add('raster ${w}x$h');
    if (out[0] != 0x1B || out[1] != 0x40) bad.add('init');
    if (!_same(out.sublist(out.length - 4), [0x1D, 0x56, 0x42, 0x00])) bad.add('cut');
  }
  final c = code128B('INV-1ABC-0001');
  if (!c.bits.startsWith('11010010000') || !c.bits.endsWith('1100011101011') || c.quiet != 10) bad.add('code128');
  final t = Bitmap1.fromRgba(Uint8List.fromList([169, 169, 169, 255, 171, 171, 171, 255]), 2, 1);
  if (!t.at(0, 0) || t.at(1, 0)) bad.add('threshold');
  r['mismatch'] = bad;
  r['printers_found'] = WinPrinter.list().length;
  r['ok'] = bad.isEmpty;
  return r;
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

num _n5(Object? v) => v is num ? v : (num.tryParse("$v") ?? 0);

Future<Map<String, dynamic>> _m6E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final svc = PurchaseService(rest, UserProfile.owner(diwanOwnerUid));
    final stockIds = {for (final k in (fx['stock'] as Map).keys) '$k'};
    final seenNames = <String>{};
    final prods = eng.products().where((p) => ((p['subCount'] as num?) ?? 0) < 2 && seenNames.add('${p['name']}'.toLowerCase())).skip(4).take(2).toList();
    final ids = [for (final p in prods) '${p['id']}'];
    await rest.commit([
      for (final id in ids)
        FsWrite.merge('pharmacy_stock/$id', set: {'qty': (fx['stock'] as Map)[id]['qty'], 'loose': (fx['stock'] as Map)[id]['loose'], if ((fx['stock'] as Map)[id]['bt'] != null) 'bt': (fx['stock'] as Map)[id]['bt']}, serverTime: const ['_su'], mustExist: false),
    ]);
    Future<Map<String, num>> qtys() async => {for (final id in ids) id: ((await rest.getDoc('pharmacy_stock/$id'))!['qty'] as num)};
    final before = await qtys();
    final problems = <String>[];
    final ledger = <Map<String, dynamic>>[];
    Map<String, dynamic> run(String j) => jsonDecode(j) as Map<String, dynamic>;
    String ctx({Map<String, dynamic> dom = const {}, Map<String, bool> answers = const {}, Object? input}) => jsonEncode({'puAll': [], 'suppliers': [], 'ledger': ledger, 'dom': dom, 'answers': answers, 'input': input, 'days': 30});
    Future<void> doApply(Map<String, dynamic> res) async {
      if ('${res['err']}'.isNotEmpty) problems.add('bridge: ${res['err']}');
      for (final p in (res['pre'] as List? ?? const [])) {
        await svc.apply({'entries': (p as Map)['entries'], 'op': p['op']}, stockIds: stockIds);
      }
      await svc.apply(res, stockIds: stockIds);
      for (final e in (res['evs'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(e as Map);
        ledger.removeWhere((x) => x['id'] == m['id']);
        ledger.add(m);
      }
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    // 1) منتهي: إنقاص 2 من المادة 0 وإعادة الإرسال لا تضاعف
    final eId = 'lge$stamp';
    final ed = {'evId': eId, 'reason': 'تالف', 'date': '2026-12-17', 'note': '', 'stock': true, 'lines': [{'pid': prods[0]['id'], 'name': prods[0]['name'], 'qty': 1, 'cost': 1500, 'expiry': ''}]};
    final e1 = run(eng.m4Call('__m6Esave', [jsonEncode(ed), ctx(answers: {'الكمية أكبر من الموجود في المخزن': true})], wait: true));
    await doApply(e1);
    final q1 = await qtys();
    final want1 = before[ids[0]]! - 1 < 0 ? 0 : before[ids[0]]! - 1;
    if (q1[ids[0]] != want1) problems.add('exp qty ${q1[ids[0]]} want $want1');
    final edoc = await rest.getDoc('pharmacy_ledger/$eId');
    if (edoc == null || edoc['_su'] is! DateTime || edoc['kind'] != 'exp' || edoc['reason'] != 'تالف') problems.add('exp doc ${edoc?['kind']}');
    await doApply(e1);
    if ((await qtys())[ids[0]] != q1[ids[0]]) problems.add('exp replay double');
    // 2) بلا تعديل مخزن: لا تغيّر بالكمية
    final e2 = run(eng.m4Call('__m6Esave', [jsonEncode({...ed, 'evId': 'lgf$stamp', 'stock': false, 'lines': [{'pid': prods[1]['id'], 'name': prods[1]['name'], 'qty': 3, 'cost': 700, 'expiry': ''}]}), ctx()], wait: true));
    await doApply(e2);
    if ((await qtys())[ids[1]] != before[ids[1]]) problems.add('exp no-stock changed qty');
    // 3) العرض: مجموع الخسارة
    final ev = run(eng.m4Call('__m6Exp', [ctx(), jsonEncode({'type': 'month', 'month': '2026-12'})]));
    if (_n5(ev['total']) != 1500 + 2100 || _n5(ev['count']) != 2) problems.add('exp view ${ev['total']}/${ev['count']}');
    // 4) الملخص المالي: حفظ حقل ثم القراءة
    final f1 = run(eng.m4Call('__m4Go', ['lgFinSaveField', jsonEncode([2026, 'margin', 20]), ctx()], wait: true));
    await doApply(f1);
    final fdoc = await rest.getDoc('pharmacy_ledger/finset');
    if (fdoc == null || _n5(fdoc['margin']) != 20 || fdoc['_su'] is! DateTime) problems.add('finset ${fdoc?['margin']}');
    final sm = run(eng.m4Call('__m6Sum', [ctx(), jsonEncode({'year': 2026, 'bills': []})]));
    if (_n5((sm['T'] as Map)['exp']) != 3600) problems.add('sum exp ${(sm['T'] as Map)['exp']}');
    if (_n5(sm['margin']) != 20) problems.add('sum margin ${sm['margin']}');
    // 5) حذف المنتهي الأول مع إرجاع المخزن ثم تكراره
    final d1 = run(eng.m4Call('__m4Go', ['lgDelEvent', jsonEncode([eId]), ctx(answers: {'حذف هذا السجل؟': true}, input: 1)], wait: true));
    await doApply(d1);
    final q5 = await qtys();
    if (q5[ids[0]] != before[ids[0]]) problems.add('exp del restore ${q5[ids[0]]} want ${before[ids[0]]}');
    await doApply(d1);
    if ((await qtys())[ids[0]] != q5[ids[0]]) problems.add('exp del replay double');
    final d2 = run(eng.m4Call('__m4Go', ['lgDelEvent', jsonEncode(['lgf$stamp']), ctx(answers: {'حذف هذا السجل؟': true}, input: 0)], wait: true));
    await doApply(d2);
    final qf = await qtys();
    for (final id in ids) {
      if (qf[id] != before[id]) problems.add('final qty $id cloud=${qf[id]} was=${before[id]}');
    }
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

Future<Map<String, dynamic>> _m8E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final svc = PurchaseService(rest, UserProfile.owner(diwanOwnerUid));
    final stockIds = {for (final k in (fx['stock'] as Map).keys) '$k'};
    final seen = <String>{};
    final prods = eng.products().where((p) => ((p['subCount'] as num?) ?? 0) < 2 && seen.add('${p['name']}'.toLowerCase())).skip(6).take(1).toList();
    final pid = '${prods[0]['id']}';
    await rest.commit([FsWrite.merge('pharmacy_stock/$pid', set: {'qty': 20, 'loose': 0}, serverTime: const ['_su'], mustExist: false)]);
    Future<num> qty() async => (await rest.getDoc('pharmacy_stock/$pid'))!['qty'] as num;
    final problems = <String>[];
    var fu = <Map<String, dynamic>>[], fm = <Map<String, dynamic>>[];
    Map<String, dynamic> run(String j) => jsonDecode(j) as Map<String, dynamic>;
    String ctx({Map<String, bool> answers = const {}, Map<String, bool> deny = const {}, Object? input}) =>
        jsonEncode({'m8': 1, 'role': 'owner', 'uname': 'المدير', 'fu': fu, 'fm': fm, 'per': 30, 'puAll': [], 'suppliers': [], 'ledger': [], 'answers': answers, 'denyAns': deny, 'input': input, 'ls': {}, 'lsx': {}});
    Future<Map<String, dynamic>> apply(Map<String, dynamic> res) async {
      if ('${res['err']}'.isNotEmpty) problems.add('bridge: ${res['err']}');
      final docs = [for (final d in (res['docs'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)];
      if (docs.isNotEmpty || (res['entries'] as List? ?? const []).isNotEmpty) await svc.apply({'docs': docs, 'entries': res['entries'], 'op': res['op']}, stockIds: stockIds);
      for (final d in docs) {
        final list = d['coll'] == 'pharmacy_followups' ? fu : fm;
        list.removeWhere((x) => x['id'] == d['id']);
        if (d['op'] == 'set') list.add(Map<String, dynamic>.from(d['data'] as Map));
      }
      return res;
    }
    final base = await qty();
    final loan = {'type': 'loan', 'person': 'اختبار', 'rep': '', 'company': '', 'phone': '', 'pid': prods[0]['id'], 'item': prods[0]['name'], 'mode': 'item', 'qty': '3', 'loose': '', 'amount': '', 'date': '2026-12-17', 'note': '', 'deduct': true};
    final s1 = await apply(run(eng.m4Call('__m8Save', [jsonEncode(loan), '', ctx()], wait: true)));
    final id = fu.isNotEmpty ? '${fu.last['id']}' : '';
    if (id.isEmpty) problems.add('loan not saved ${s1['warn']}');
    if (await qty() != base - 3) problems.add('loan out qty ${await qty()} want ${base - 3}');
    final d1 = await rest.getDoc('pharmacy_followups/$id');
    if (d1 == null || d1['_su'] is! DateTime || d1['stockOut'] != true || d1['status'] != 'open') problems.add('loan doc ${d1?['status']}');
    await apply(s1);
    if (await qty() != base - 3) problems.add('loan replay double');
    await apply(run(eng.m4Call('__m8Go', ['fuAct', jsonEncode([id, 'returned']), ctx(answers: {'تأكيد إعادة المادة؟': true})], wait: true)));
    if (await qty() != base) problems.add('return qty ${await qty()} want $base');
    final d2 = await rest.getDoc('pharmacy_followups/$id');
    if (d2 == null || d2['status'] != 'returned') problems.add('returned doc ${d2?['status']}');
    await apply(run(eng.m4Call('__m8Go', ['fuAct', jsonEncode([id, 'reopen']), ctx(answers: {'إعادة فتح المادة؟': true})], wait: true)));
    if (await qty() != base - 3) problems.add('reopen qty ${await qty()} want ${base - 3}');
    final d3 = await rest.getDoc('pharmacy_followups/$id');
    if (d3 == null || d3['status'] != 'open' || d3.containsKey('doneAt')) problems.add('reopen doc ${d3?['status']} doneAt=${d3?['doneAt']}');
    await apply(run(eng.m4Call('__m8Go', ['fuAct', jsonEncode([id, 'del']), ctx(answers: {'حذف هذا السجل؟': true})], wait: true)));
    if (await qty() != base) problems.add('del restore qty ${await qty()} want $base');
    if (await rest.getDoc('pharmacy_followups/$id') != null) problems.add('loan doc not deleted');
    // وعد ثم طلب غير متوفر
    final prom = {'type': 'promise', 'rep': 'مندوب اختبار', 'company': 'شركة', 'phone': '', 'pid': null, 'item': 'مادة اختبار', 'qty': '5', 'supplier': '', 'bonus': '2', 'date': '2026-12-10', 'pulled': false, 'note': ''};
    await apply(run(eng.m4Call('__m8Save', [jsonEncode(prom), '', ctx()], wait: true)));
    final pid2 = fu.isNotEmpty ? '${fu.last['id']}' : '';
    await apply(run(eng.m4Call('__m8Go', ['fuAct', jsonEncode([pid2, 'pulled']), ctx()], wait: true)));
    final p1 = await rest.getDoc('pharmacy_followups/$pid2');
    if (p1 == null || p1['status'] != 'wait_bonus') problems.add('promise status ${p1?['status']}');
    await apply(run(eng.m4Call('__m8Go', ['fuAct', jsonEncode([pid2, 'del']), ctx(answers: {'حذف هذا السجل؟': true})], wait: true)));
    final mq = {'pid': prods[0]['id'], 'item': '', 'date': '2026-12-16', 'alt': 'none', 'why': '', 'qty': '2', 'rx': false, 'cust': 'زبون', 'phone': '0770000'};
    await apply(run(eng.m4Call('__m8MissSave', [jsonEncode(mq), ctx()], wait: true)));
    final mid = fm.isNotEmpty ? '${fm.last['id']}' : '';
    final m1d = await rest.getDoc('pharmacy_missed/$mid');
    if (m1d == null || m1d['_su'] is! DateTime || m1d['status'] != 'open') problems.add('missed doc ${m1d?['status']}');
    await apply(run(eng.m4Call('__m8Go', ['fmCallAct', jsonEncode([mid, 'called']), ctx()], wait: true)));
    if ((await rest.getDoc('pharmacy_missed/$mid'))?['status'] != 'called') problems.add('missed called');
    await apply(run(eng.m4Call('__m8Go', ['fmCallAct', jsonEncode([mid, 'del']), ctx(answers: {'حذف هذا الطلب؟': true})], wait: true)));
    if (await rest.getDoc('pharmacy_missed/$mid') != null) problems.add('missed not deleted');
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

/// فحص الجرد على المحاكي: المالك ثم موظف بصلاحية الجرد فقط، بقواعد Firestore الحقيقية.
Future<Map<String, dynamic>> _m10E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load();
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    eng.setMeta(jsonEncode(fx['meta']));
    FirebaseRest restFor(String uid) => FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: uid, email: '', idToken: devJwt(uid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final owner = restFor(diwanOwnerUid);
    await owner.commit([FsWrite.merge('pharmacy_users/counter1', set: {'active': true, 'perms': {'invList': true}, 'name': 'جارد'}, mustExist: false)]);
    final problems = <String>[];
    var lists = <Map<String, dynamic>>[];
    final prods = eng.products().where((p) => ((p['subCount'] as num?) ?? 0) < 2 && (fx['stock'] as Map).containsKey('${p['id']}')).skip(5).take(2).toList();
    Future<Map<String, dynamic>?> stockOf(Object id) => owner.getDoc('pharmacy_stock/$id');

    Future<void> flow(String who, FirebaseRest rest, UserProfile user, Map<String, dynamic> p, int count, int price) async {
      final svc = PurchaseService(rest, user);
      String? lid;
      Future<void> op(Map<String, dynamic> a) async {
        final ctx = jsonEncode({'m9': 1, 'lists': lists, 'lid': lid, 'role': user.isOwner ? 'owner' : 'staff', 'perms': user.perms, 'uname': user.name, 'puAll': [], 'suppliers': [], 'ledger': [], 'answers': {}});
        final res = jsonDecode(eng.m4Call(a['kind'] == 'form' ? '__m10FormSave' : '__m10Op', [jsonEncode(a['kind'] == 'form' ? a['fm'] : a), ctx], wait: true)) as Map<String, dynamic>;
        if ('${res['err']}'.isNotEmpty) problems.add('$who ${a['kind']}: ${res['err']}');
        await writeCountMoves(rest, db, user, res);
        final list = res['list'] as Map?;
        if (list != null) {
          await writeCountList(svc, db, list);
          lid = '${list['id']}';
          lists = [Map<String, dynamic>.from(list), ...lists.where((x) => x['id'] != lid)];
        }
        if (res['delList'] != null) {
          await svc.apply({'docs': [{'op': 'del', 'coll': SyncService.counts, 'id': res['delList']}]});
          lists = lists.where((x) => x['id'] != res['delList']).toList();
        }
      }

      final id = p['id'] as Object;
      await op({'kind': 'new', 'name': 'جرد $who'});
      await op({'kind': 'add', 'pid': id});
      final row = '${((lists.first['rows'] as List).first as Map)['id']}';
      await op({'kind': 'cnt', 'row': row, 'value': '$count'});
      await op({'kind': 'price', 'row': row, 'value': '$price'});
      final st = await stockOf(id), pub = await owner.getDoc('pharmacy_products/$id'), doc = await owner.getDoc('pharmacy_counts/$lid');
      if (st?['qty'] != count || st?['counted'] != true) problems.add('$who stock ${st?['qty']} ${st?['counted']} != $count');
      if (pub?['price'] != price) problems.add('$who price ${pub?['price']} != $price');
      if (doc == null || (doc['rows'] as List).isEmpty || doc['_su'] is! DateTime) problems.add('$who list doc');
      // إعادة نفس العدد لا تحرّك المخزون
      await op({'kind': 'cnt', 'row': row, 'value': '$count'});
      if ((await stockOf(id))?['qty'] != count) problems.add('$who repeat moved stock');
      // ملف Excel: نفس أجزاء الويب مضغوطة هنا
      final xctx = jsonEncode({'m9': 1, 'lists': lists, 'lid': lid, 'role': user.isOwner ? 'owner' : 'staff', 'perms': user.perms, 'uname': user.name, 'puAll': [], 'suppliers': [], 'ledger': [], 'answers': {}});
      final parts = jsonDecode(eng.m4Call('__m10Xlsx', [jsonEncode({'mode': 'cur'}), xctx])) as List;
      await File('${Directory.systemTemp.path}\\diwan-inv-test.xlsx').writeAsBytes(zipStore([for (final x in parts) (name: '${(x as Map)['name']}', data: utf8.encode('${x['data']}'))]));
      // العدد من قسم «الجرد» في بطاقة المادة
      final card = count + 1;
      await op({'kind': 'form', 'fm': {'pid': id, 'list': lid, 'group': '', 'counted': true, 'cp': '$card', 'cp0': '$count'}});
      if ((await stockOf(id))?['qty'] != card) problems.add('$who card count ${(await stockOf(id))?['qty']} != $card');
      await op({'kind': 'delete'});
      if (await owner.getDoc('pharmacy_counts/$lid') != null) problems.add('$who list not deleted');
      if ((await stockOf(id))?['qty'] != card) problems.add('$who delete changed stock');
    }

    await flow('المالك', owner, UserProfile.owner(diwanOwnerUid), prods[0], 17, 7750);
    await flow('موظف', restFor('counter1'), UserProfile.fromDoc('counter1', {'perms': {'invList': true}, 'name': 'جارد'}), prods[1], 13, 6250);
    // توليد باركود داخلي لمادة بلا باركود
    final bare = eng.products().where((p) => (fx['stock'] as Map).containsKey('${p['id']}')).skip(9).first['id'];
    final pubs = await db.readColl('pharmacy_products');
    final stripped = (jsonDecode(pubs['$bare']!) as Map<String, dynamic>)..remove('barcodes')..remove('barcode');
    await db.upsertDocs('pharmacy_products', {'$bare': enc(stripped)});
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: await db.readColl('pharmacy_cost'), owner: true);
    final gctx = jsonEncode({'m9': 1, 'lists': [], 'role': 'owner', 'perms': {}, 'uname': 'المدير', 'puAll': [], 'suppliers': [], 'ledger': [], 'answers': {}});
    final gres = jsonDecode(eng.m4Call('__m10LblGen', [jsonEncode([bare]), gctx], wait: true)) as Map<String, dynamic>;
    if ('${gres['err']}'.isNotEmpty) problems.add('gen: ${gres['err']}');
    await writeCountMoves(owner, db, UserProfile.owner(diwanOwnerUid), gres);
    final made = await owner.getDoc('pharmacy_products/$bare');
    if (!RegExp(r'^2\d{12}$').hasMatch('${made?['barcode']}')) problems.add('barcode ${made?['barcode']}');
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
    await db.close();
  } catch (e, st) {
    r['ok'] = false;
    r['error'] = '$e\n$st';
  }
  return r;
}

/// وضع التأسيس: يصل بالمزامنة من pharmacy_stock/_setup، والمادة غير المجرودة لا يُخصم منها بالبيع.
Future<Map<String, dynamic>> _setupE2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    final rest = FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final eng = await CatalogEngine.load(fixMs: fx['fixMs'] as int);
    Future<int> planned(bool on) async {
      await rest.commit([FsWrite.merge('pharmacy_stock/_setup', set: {'on': on}, mustExist: false)]);
      await SyncService(rest, db).sync();
      eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: const {}, owner: true);
      eng.setMeta(jsonEncode(fx['meta']));
      final stock = await db.readColl('pharmacy_stock');
      final p = eng.products().firstWhere((p) => (p['qty'] as num) >= 3 && ((p['subCount'] as num?) ?? 0) < 2 && (jsonDecode(stock['${p['id']}'] ?? '{}') as Map)['counted'] != true);
      final item = (jsonDecode(eng.m2ItemJson((p['id'] as num).toInt(), 'pack')) as Map<String, dynamic>)..['qty'] = 1;
      final issue = jsonDecode(eng.m2IssueJson(jsonEncode({'id': 'setup$on', 'no': 'INV-1E2E-0009', 'items': [item], 'discount': '', 'paid': '', 'deduct': true, 'issued': false, 'date': '2026-12-18'}))) as Map<String, dynamic>;
      return (issue['entries'] as List).where((e) => ((e as Map)['dq'] as num) != 0).length;
    }

    final problems = <String>[];
    final off = await planned(false), on = await planned(true);
    if (off != 1) problems.add('off: $off stock changes, expected 1');
    if (on != 0) problems.add('on: $on stock changes, expected 0');
    await rest.commit([FsWrite.merge('pharmacy_stock/_setup', set: {'on': false}, mustExist: false)]);
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
    await db.close();
  } catch (e, st) {
    r['ok'] = false;
    r['error'] = '$e\n$st';
  }
  return r;
}

/// م5أ على المحاكي: مصروف (حفظ، تعديل، حذف ناعم) وتسديد دفعة زبون بالمالك وبموظف «الزبائن» فقط، بقواعد Firestore الحقيقية.
Future<Map<String, dynamic>> _m11E2E(String m1) async {
  final r = <String, dynamic>{};
  try {
    final fx = jsonDecode(await File('$m1/fixture.json').readAsString()) as Map<String, dynamic>;
    final db = LocalDb(NativeDatabase.memory());
    String enc(Object o) => jsonEncode(o);
    await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': enc(p)});
    await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: enc(e.value as Object)});
    final eng = await CatalogEngine.load();
    eng.setData(pub: await db.readColl('pharmacy_products'), stock: await db.readColl('pharmacy_stock'), cost: const {}, owner: true);
    FirebaseRest restFor(String uid) => FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
      ..session = RestSession(uid: uid, email: '', idToken: devJwt(uid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 1)));
    final owner = restFor(diwanOwnerUid);
    await owner.commit([FsWrite.merge('pharmacy_users/cashier1', set: {'active': true, 'perms': {'customers': true}, 'name': 'محاسب'}, mustExist: false)]);
    final problems = <String>[];
    final run = DateTime.now().millisecondsSinceEpoch;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final boss = UserProfile(uid: diwanOwnerUid, name: 'المالك', role: DiwanRole.owner, perms: const {});
    final cashier = UserProfile(uid: 'cashier1', name: 'محاسب', role: DiwanRole.staff, perms: const {'customers': true});
    final customer = 'زبون فحص $run';
    final bills = <Map<String, dynamic>>[
      for (var i = 0; i < 2; i++)
        {'id': 'm11-$run-$i', 'no': 'T-$i', 'date': today, 'issued': true, 'issuedTs': run + i, 'customer': customer, 'items': [{'name': 'x', 'qty': 1, 'price': 1000}], 'discount': 0, 'paid': 0, 'total': 1000, 'byUid': diwanOwnerUid, 'by': 'المالك'},
    ];
    for (final b in bills) {
      await owner.commit([FsWrite.merge('pharmacy_invoices/${b['id']}', set: b, mustExist: false)]);
    }
    Map<String, dynamic> op(Map<String, dynamic> q, UserProfile u, List bs, List ex) {
      eng.m4Call('__m11Data', [jsonEncode({'role': u.isOwner ? 'owner' : 'staff', 'perms': u.perms, 'uname': u.name, 'uid': u.uid, 'bills': bs, 'expenses': ex})]);
      final res = jsonDecode(eng.m4Call('__m11Op', [jsonEncode(q)], wait: true)) as Map<String, dynamic>;
      if ('${res['err']}'.isNotEmpty) problems.add('${q['kind']}: ${res['err']}');
      return res;
    }

    // مصروف
    var res = op({'kind': 'save', 'e': {'date': today, 'cat': 'إيجار', 'amount': 5000, 'note': 'فحص', 'type': ''}}, boss, const [], const []);
    final ex = Map<String, dynamic>.from(((res['docs'] as List).single as Map)['data'] as Map);
    await PurchaseService(owner, boss).apply({'docs': res['docs']});
    final path = 'pharmacy_expenses/${ex['id']}';
    var cloud = await owner.getDoc(path);
    if (cloud?['amount'] != 5000 || cloud?['_su'] == null) problems.add('expense not saved: $cloud');
    res = op({'kind': 'save', 'e': {...ex, 'amount': 7000}}, boss, const [], [ex]);
    await PurchaseService(owner, boss).apply({'docs': res['docs']});
    cloud = await owner.getDoc(path);
    if (cloud?['amount'] != 7000) problems.add('expense not edited');
    res = op({'kind': 'del', 'id': ex['id']}, boss, const [], [{...ex, 'amount': 7000}]);
    await PurchaseService(owner, boss).apply({'docs': res['docs']});
    if ((await owner.getDoc(path))?['del'] != true) problems.add('expense not soft-deleted');

    // تسديد دفعة: 1500 توزّع على أقدم فاتورتين (موظف الزبائن يكتب paid وpayments فقط)
    for (final (who, u, amount, want) in [('owner', boss, 1500, [1000, 500]), ('cashier', cashier, 500, [1000, 1000])]) {
      final rest = restFor(u.uid);
      final fresh = <Map<String, dynamic>>[];
      for (final b in bills) {
        final d = await rest.getDoc('pharmacy_invoices/${b['id']}');
        fresh.add(jsonDecode(encodeDoc(d!)) as Map<String, dynamic>);
      }
      final p = op({'kind': 'pay', 'key': customer, 'amount': amount}, u, fresh, const []);
      await rest.commit(paymentWrites(p['docs'] as List));
      for (var i = 0; i < 2; i++) {
        final d = await owner.getDoc('pharmacy_invoices/${bills[i]['id']}');
        if (d?['paid'] != want[i] || d?['total'] != 1000) problems.add('$who pay invoice $i: ${d?['paid']} != ${want[i]}');
      }
    }
    for (final b in bills) {
      await owner.commit([FsWrite.remove('pharmacy_invoices/${b['id']}')]);
    }
    await owner.commit([FsWrite.remove(path)]);
    r['problems'] = problems;
    r['ok'] = problems.isEmpty;
  } catch (e, st) {
    r['error'] = '$e\n$st';
    r['ok'] = false;
  }
  return r;
}

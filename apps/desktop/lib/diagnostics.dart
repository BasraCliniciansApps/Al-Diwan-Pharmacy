import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diwan_core/diwan_core.dart';
import 'package:drift/native.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'print/bitmap.dart';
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
  if (m1Dir != null && Platform.environment['SELFTEST_EMU'] == '1') res['m3_e2e'] = await _m3E2E(m1Dir);
  if (m1Dir != null && File('$m1Dir/../m2/golden.json').existsSync()) res['m2'] = await _m2Parity(m1Dir, '$m1Dir/../m2');
  if (m1Dir != null && File('$m1Dir/../m3/golden.json').existsSync()) res['m3'] = await _m3Parity(m1Dir, '$m1Dir/../m3');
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
  res['ok'] = res['quickjs_error'] == null && res['rest_error'] == null && res['parity_identical'] != false && (res['m1'] == null || (res['m1'] as Map)['ok'] == true) && (res['m2'] == null || (res['m2'] as Map)['ok'] == true) && (res['m3'] == null || (res['m3'] as Map)['ok'] == true) && (res['m3_e2e'] == null || (res['m3_e2e'] as Map)['ok'] == true) && (res['m2_e2e'] == null || (res['m2_e2e'] as Map)['ok'] == true) && (res['print'] as Map)['ok'] == true;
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
    for (var i = 0; i < cases.length; i++) {
      final c = cases[i] as Map<String, dynamic>;
      eng ??= await CatalogEngine.load(fixMs: fx['fixMs'] as int);
      eng.setData(pub: pub, stock: stock, cost: cost, owner: true);
      eng.setMeta(meta);
      final t = Stopwatch()..start();
      final out = c['fn'] == 'save' ? eng.m3Save(jsonEncode(c['draft']), jsonEncode(c['ctx'] ?? {})) : eng.m3Go(c['fn'] as String, c['arg'] as String, jsonEncode(c['ctx'] ?? {}));
      if (t.elapsedMilliseconds > worst) worst = t.elapsedMilliseconds;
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
    r['worst_ms'] = worst;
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

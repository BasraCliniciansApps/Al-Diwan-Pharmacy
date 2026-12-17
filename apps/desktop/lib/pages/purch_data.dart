import 'dart:async';
import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

num numOf(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
String keyOf(dynamic s) => '$s'.trim().toLowerCase();

/// مجاميع وارد واحد كما تحسبها الويب (puTotalOf / puNetOf مع المردود المربوط / puRemaining).
class PuRow {
  PuRow(this.total, this.net, this.rem, this.bonusOnly);
  final num total, net, rem;
  final bool bonusOnly;
}

class PurchData {
  PurchData({required this.purchases, required this.suppliers, required this.ledger, required this.rows, required this.at, this.error});
  final List<Map<String, dynamic>> purchases, suppliers, ledger;
  final Map<String, PuRow> rows;
  final DateTime at;
  final String? error;

  PuRow row(Map<String, dynamic> r) => rows['${r['id']}'] ?? PuRow(0, 0, 0, false);

  /// أسماء المذاخر: المسجّلة + الواردة في السجلات (puSupplierNames).
  List<String> get supplierNames {
    final seen = <String, String>{};
    for (final s in suppliers) {
      final n = '${s['name'] ?? ''}'.trim();
      if (n.isNotEmpty) seen.putIfAbsent(keyOf(n), () => n);
    }
    for (final r in purchases) {
      final n = '${r['supplier'] ?? ''}'.trim();
      if (n.isNotEmpty) seen.putIfAbsent(keyOf(n), () => n);
    }
    final l = seen.values.toList()..sort((a, b) => a.compareTo(b));
    return l;
  }

  Map<String, dynamic>? supplierRec(String name) {
    for (final s in suppliers) {
      if (keyOf(s['name']) == keyOf(name)) return s;
    }
    return null;
  }

  /// مجموع مستحقات المذخر (غير الملغاة).
  num owedOf(String name) => purchases.where((r) => keyOf(r['supplier']) == keyOf(name)).fold<num>(0, (s, r) => s + row(r).rem);
}

class PurchController extends AsyncNotifier<PurchData?> {
  @override
  Future<PurchData?> build() async {
    final u = ref.watch(sessionProvider).value;
    if (u == null) return null;
    ref.listen(catalogProvider, (prev, next) {
      if (prev?.value == null && next.value != null) reload();
    });
    final first = await _compose();
    unawaited(Future.microtask(() => sync()));
    return first;
  }

  Future<List<Map<String, dynamic>>> _read(String coll) async {
    final m = await ref.read(dbProvider).readColl(coll);
    return [for (final v in m.values) jsonDecode(v) as Map<String, dynamic>];
  }

  Future<PurchData> _compose({String? err}) async {
    final p = await _read(SyncService.purchases);
    final s = await _read(SyncService.suppliers);
    final l = await _read(SyncService.ledger);
    p.sort((a, b) {
      final c = '${b['date']}'.compareTo('${a['date']}');
      return c != 0 ? c : '${b['createdTs']}'.compareTo('${a['createdTs']}');
    });
    final rows = <String, PuRow>{};
    final cat = ref.read(catalogProvider).value;
    if (cat != null && p.isNotEmpty) {
      final out = jsonDecode(cat.engine.m3Rows(jsonEncode({'puAll': p, 'ledger': l}))) as List;
      for (final r in out) {
        rows['${(r as Map)['id']}'] = PuRow(r['total'] as num, r['net'] as num, r['rem'] as num, r['bonusOnly'] == true);
      }
    }
    return PurchData(purchases: p, suppliers: s, ledger: l, rows: rows, at: DateTime.now(), error: err);
  }

  /// يعيد القراءة من القاعدة المحلية (بعد كتابة أو مزامنة).
  Future<void> reload() async {
    state = AsyncData(await _compose(err: state.value?.error));
  }

  /// مزامنة بالفرق (وقراءة كاملة كل 24 ساعة). [manual]: يظهر الشريط الذهبي.
  Future<void> sync({bool manual = false, bool force = false}) async {
    final u = ref.read(sessionProvider).value;
    if (u == null || (kFixtureDir != null && !kEmulator)) return;
    Future<void> job() async {
      await SyncService(ref.read(restProvider), ref.read(dbProvider)).syncPurchasing(force: force);
      state = AsyncData(await _compose());
    }

    try {
      if (manual) {
        await DiwanBusy.instance.run(job);
      } else {
        await job();
      }
    } catch (e) {
      final cur = state.value ?? await _compose();
      state = AsyncData(PurchData(purchases: cur.purchases, suppliers: cur.suppliers, ledger: cur.ledger, rows: cur.rows, at: cur.at, error: '$e'));
    }
  }

  /// يحفظ سجلات كُتبت للتو في السحابة بالقاعدة المحلية فتظهر فوراً (الفرق يلتقطها لاحقاً بختمها).
  Future<void> putLocal({List<Map<String, dynamic>> recs = const [], List<Map<String, dynamic>> evs = const [], Map<String, dynamic>? supplier}) async {
    final db = ref.read(dbProvider);
    if (recs.isNotEmpty) await db.upsertDocs(SyncService.purchases, {for (final r in recs) '${r['id']}': encodeDoc(r)});
    if (evs.isNotEmpty) await db.upsertDocs(SyncService.ledger, {for (final e in evs) '${e['id']}': encodeDoc(e)});
    if (supplier != null) await db.upsertDocs(SyncService.suppliers, {'${supplier['id']}': encodeDoc(supplier)});
    await reload();
  }

  /// تعدّل مجموعة الوارد يدوياً (حذف نهائي).
  Future<void> removeLocal(String id) async {
    await ref.read(dbProvider).deleteDoc(SyncService.purchases, id);
    await reload();
  }
}

final purchProvider = AsyncNotifierProvider<PurchController, PurchData?>(PurchController.new);

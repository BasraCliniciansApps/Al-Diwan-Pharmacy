import 'dart:convert';

import 'local_db.dart';
import 'rest_client.dart';

class SyncReport {
  SyncReport();
  bool firstLoad = false;
  final changed = <String, int>{};
  final skipped = <String>[];
  int removed = 0;
  int readsBefore = 0, readsAfter = 0;
  int get reads => readsAfter - readsBefore;
  Map<String, dynamic> toJson() => {'firstLoad': firstLoad, 'changed': changed, 'skipped': skipped, 'removed': removed, 'reads': reads};
}

String encodeDoc(Map<String, dynamic> m) =>
    jsonEncode(m, toEncodable: (o) => o is DateTime ? o.toUtc().toIso8601String() : o);

/// مزامنة قراءة فقط: تحميل أول كامل ثم تحديث بالفرق عبر `_su` + سجل المحذوفات `pharmacy_tomb`.
/// لا تكتب أي شيء على السحابة.
class SyncService {
  SyncService(this.rest, this.db);
  final FirebaseRest rest;
  final LocalDb db;

  static const overlap = Duration(minutes: 2);
  static const products = 'pharmacy_products', stock = 'pharmacy_stock', cost = 'pharmacy_cost', tomb = 'pharmacy_tomb';

  Future<SyncReport> sync({bool owner = true, void Function(String)? progress}) async {
    final rep = SyncReport()..readsBefore = rest.reads;
    final colls = [products, stock, if (owner) cost];
    for (final c in colls) {
      progress?.call(c);
      try {
        await _syncColl(c, rep);
      } on StateError catch (e) {
        if (c == products) rethrow;
        if ('$e'.contains('403')) {
          rep.skipped.add(c);
        } else {
          rethrow;
        }
      }
    }
    try {
      // وضع التأسيس وثيقة بلا ضمان ختم المزامنة: تُقرأ مباشرة (قراءة واحدة) كما يفعل الويب.
      final sm = await rest.getDoc('$stock/_setup');
      if (sm != null) {
        await db.upsertDocs(stock, {'_setup': encodeDoc(sm..remove('_id'))});
      } else {
        await db.deleteDoc(stock, '_setup');
      }
    } on StateError catch (e) {
      if (!'$e'.contains('403')) rethrow;
    }
    try {
      // pharmacy/metadata: الأقسام والتصنيفات وحدود التنبيه (وثيقة واحدة، قراءة واحدة)
      final md = await rest.getDoc('pharmacy/metadata');
      if (md != null) {
        const keys = ['departments', 'subCategories', 'deptSubs', 'taxLegacy', 'lowStockThreshold', 'alertMonths', 'invMeta'];
        await db.setKv('meta', encodeDoc({for (final k in keys) if (md[k] != null) k: md[k]}));
      }
    } on StateError catch (e) {
      if (!'$e'.contains('403')) rethrow;
    }
    try {
      await _syncTomb(rep);
    } on StateError catch (e) {
      if (!'$e'.contains('403')) rethrow;
      rep.skipped.add(tomb);
    }
    rep.readsAfter = rest.reads;
    return rep;
  }

  static const purchases = 'pharmacy_purchases', suppliers = 'pharmacy_suppliers', ledger = 'pharmacy_ledger';
  static const fullEvery = Duration(hours: 24);
  static const followups = 'pharmacy_followups', missed = 'pharmacy_missed';

  /// المتابعات والطلبات غير المتوفرة (بالفرق، وقراءة كاملة كل 24 ساعة). فشل مجموعة (صلاحية) لا يوقف الأخرى.
  Future<SyncReport> syncFollowups({bool force = false}) async {
    final rep = SyncReport()..readsBefore = rest.reads;
    for (final c in [followups, missed]) {
      try {
        final full = _cur(await db.getKv('full:$c'));
        final stale = full == null || DateTime.now().toUtc().difference(full) > fullEvery;
        if (force || stale || _cur(await db.getKv('cur:$c')) == null) {
          await _fullReplace(c, rep);
        } else {
          await _syncColl(c, rep);
        }
      } catch (_) {
        /* لا صلاحية أو القاعدة غير مضافة */
      }
    }
    rep.readsAfter = rest.reads;
    return rep;
  }

  static const expenses = 'pharmacy_expenses';
  static const invoices = 'pharmacy_invoices';

  /// المصروفات (للمالك) والفواتير (للمالك ولصلاحية الزبائن): بالفرق، وقراءة كاملة كل 24 ساعة (الفواتير كل 7 أيام لتقليل القراءات).
  Future<SyncReport> syncMoney({required bool owner, bool force = false}) async {
    final rep = SyncReport()..readsBefore = rest.reads;
    for (final c in [if (owner) expenses, invoices]) {
      final full = _cur(await db.getKv('full:$c'));
      final stale = full == null || DateTime.now().toUtc().difference(full) > (c == invoices ? const Duration(days: 7) : fullEvery);
      if (force || stale || _cur(await db.getKv('cur:$c')) == null) {
        await _fullReplace(c, rep);
      } else {
        await _syncColl(c, rep);
      }
    }
    rep.readsAfter = rest.reads;
    return rep;
  }

  static const counts = 'pharmacy_counts';

  /// قوائم الجرد: وثائق قليلة تُقرأ كاملة (الحذف لا يظهر بالفرق).
  Future<void> syncCounts() => _fullReplace(counts, SyncReport());

  /// مزامنة الوارد والمذاخر والسجلات: بالفرق عبر _su، وكل 24 ساعة قراءة كاملة (لأن الحذف النهائي لا يُنشر بالفرق، كالويب).
  Future<SyncReport> syncPurchasing({bool force = false}) async {
    final rep = SyncReport()..readsBefore = rest.reads;
    for (final c in [purchases, suppliers, ledger]) {
      final full = _cur(await db.getKv('full:$c'));
      final stale = full == null || DateTime.now().toUtc().difference(full) > fullEvery;
      if (force || stale || _cur(await db.getKv('cur:$c')) == null) {
        await _fullReplace(c, rep);
      } else {
        await _syncColl(c, rep);
      }
    }
    rep.readsAfter = rest.reads;
    return rep;
  }

  Future<void> _fullReplace(String coll, SyncReport rep) async {
    rep.firstLoad = true;
    final seen = <String>{};
    DateTime? max;
    String? tok;
    var n = 0;
    do {
      final page = await rest.listPage(coll, pageToken: tok);
      final batch = <String, String>{};
      for (final d in page.docs) {
        final id = d.remove('_id') as String;
        final su = d['_su'];
        if (su is DateTime && (max == null || su.isAfter(max))) max = su;
        seen.add(id);
        batch[id] = encodeDoc(d);
      }
      await db.upsertDocs(coll, batch);
      n += batch.length;
      tok = page.next;
    } while (tok != null);
    for (final id in (await db.readColl(coll)).keys) {
      if (!seen.contains(id)) await db.deleteDoc(coll, id);
    }
    if (max != null) await db.setKv('cur:$coll', max.toUtc().toIso8601String());
    await db.setKv('full:$coll', DateTime.now().toUtc().toIso8601String());
    rep.changed[coll] = n;
  }

  DateTime? _cur(String? s) => s == null ? null : DateTime.tryParse(s);

  Future<void> _syncColl(String coll, SyncReport rep) async {
    final curKey = 'cur:$coll';
    var cursor = _cur(await db.getKv(curKey));
    DateTime? max = cursor;
    var n = 0;
    void track(Map<String, dynamic> m) {
      final su = m['_su'];
      if (su is DateTime && (max == null || su.isAfter(max!))) max = su;
    }

    if (cursor == null) {
      rep.firstLoad = true;
      String? tok;
      do {
        final page = await rest.listPage(coll, pageToken: tok);
        final batch = <String, String>{};
        for (final d in page.docs) {
          final id = d.remove('_id') as String;
          track(d);
          batch[id] = encodeDoc(d);
        }
        await db.upsertDocs(coll, batch);
        n += batch.length;
        tok = page.next;
      } while (tok != null);
    } else {
      var from = cursor.subtract(overlap);
      while (true) {
        final docs = await rest.changedSince(coll, from, limit: 300);
        final batch = <String, String>{};
        for (final d in docs) {
          final id = d.remove('_id') as String;
          track(d);
          batch[id] = encodeDoc(d);
        }
        await db.upsertDocs(coll, batch);
        n += batch.length;
        if (docs.length < 300) break;
        final last = docs.last['_su'];
        if (last is! DateTime || !last.isAfter(from)) break;
        from = last;
      }
    }
    if (max != null) await db.setKv(curKey, max!.toUtc().toIso8601String());
    rep.changed[coll] = n;
  }

  Future<void> _syncTomb(SyncReport rep) async {
    final curKey = 'cur:$tomb';
    final cursor = _cur(await db.getKv(curKey));
    DateTime? max = cursor;
    final from = cursor == null ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true) : cursor.subtract(overlap);
    final docs = await rest.changedSince(tomb, from, limit: 300);
    for (final d in docs) {
      final su = d['_su'];
      if (su is DateTime && (max == null || su.isAfter(max))) max = su;
      if (d['c'] == 'products' && d['id'] != null) {
        for (final c in [products, stock, cost]) {
          await db.deleteDoc(c, '${d['id']}');
        }
        rep.removed++;
      }
    }
    if (max != null) await db.setKv(curKey, max.toUtc().toIso8601String());
  }
}

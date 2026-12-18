import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'purch_data.dart';

/// عمليات قوائم الجرد والملصقات فوق جسر الويب `_m10.js`. قبل كل تعديل تُقرأ أحدث نسخة من القائمة من السحابة
/// حتى لا يُمسح ما أدخله الهاتف، ثم تُكتب حركة المخزون فالقائمة.
class CountActions {
  CountActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  UserProfile? get _user => ref.read(sessionProvider).value;
  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;
  PurchData? get _pd => ref.read(purchProvider).value;
  bool get ready => _eng != null && _user != null && _pd != null;

  Future<List<Map<String, dynamic>>> localLists() async {
    final m = await ref.read(dbProvider).readColl(SyncService.counts);
    return [for (final v in m.values) jsonDecode(v) as Map<String, dynamic>];
  }

  Future<List<Map<String, dynamic>>> fetchLists() async {
    await SyncService(ref.read(restProvider), ref.read(dbProvider)).syncCounts();
    return localLists();
  }

  String ctx(List<Map<String, dynamic>> lists, {String? lid, Map<String, bool> answers = const {}}) {
    final u = _user!, d = _pd!;
    return jsonEncode({
      'm9': 1,
      'lists': lists,
      'lid': lid,
      'role': u.isOwner ? 'owner' : 'staff',
      'perms': u.perms,
      'uname': u.displayName,
      'puAll': d.purchases,
      'suppliers': d.suppliers,
      'ledger': d.ledger,
      'answers': answers,
    });
  }

  dynamic _read(String fn, List<String> args) => jsonDecode(_eng!.m4Call(fn, args));

  List<Map<String, dynamic>> summaries(List<Map<String, dynamic>> lists) => !ready ? const [] : [for (final x in _read('__m10Lists', [ctx(lists)]) as List) x as Map<String, dynamic>];
  Map<String, dynamic>? view(List<Map<String, dynamic>> lists, String lid) => !ready ? null : _read('__m10View', [ctx(lists, lid: lid)]) as Map<String, dynamic>?;
  Map<String, dynamic>? sections(List<Map<String, dynamic>> lists, String lid, Map<String, dynamic> opt) => !ready ? null : _read('__m10Sections', [jsonEncode(opt), ctx(lists, lid: lid)]) as Map<String, dynamic>?;
  Map<String, dynamic>? pending(List<Map<String, dynamic>> lists, String q, String f) => !ready ? null : _read('__m10Pending', [jsonEncode({'q': q, 'f': f}), ctx(lists)]) as Map<String, dynamic>;

  Map<String, dynamic>? hub(List<Map<String, dynamic>> lists) => !ready ? null : _read('__m10Hub', [ctx(lists)]) as Map<String, dynamic>;
  Map<String, dynamic>? form(List<Map<String, dynamic>> lists, int pid) => !ready ? null : _read('__m10Form', ['$pid', ctx(lists)]) as Map<String, dynamic>;
  List? xlsx(List<Map<String, dynamic>> lists, String lid, Map<String, dynamic> opt) => !ready ? null : _read('__m10Xlsx', [jsonEncode(opt), ctx(lists, lid: lid)]) as List?;

  /// رقم أحدث مادة بهذا الاسم (بعد إضافة مادة جديدة).
  int? newestByName(String name) => !ready ? null : (_read('__m10FindByName', [jsonEncode(name)]) as num?)?.toInt();

  /// وضع التأسيس (للمالك): وثيقة pharmacy_stock/_setup كما يكتبها الويب.
  Future<bool> setSetup(bool on) async {
    final u = _user;
    if (u == null || !u.isOwner) return false;
    final ok = await showDiwanConfirm(context,
        title: on ? 'تشغيل وضع التأسيس؟' : 'إيقاف وضع التأسيس؟',
        message: on ? 'المواد التي لم تُجرد بعد لا يغيّر كميتها الوارد ولا البيع ولا المردود على كل الأجهزة.' : 'تعود كل المواد لتتأثر بالوارد والبيع والمردود، ومنها غير المجرودة. تأكد من انتهاء الجرد وخذ نسخة احتياطية.',
        confirmLabel: on ? 'تشغيل' : 'إيقاف',
        cancelLabel: 'رجوع');
    if (!ok) return false;
    try {
      await DiwanBusy.instance.run(() async {
        final now = DateTime.now().toUtc().toIso8601String();
        final doc = <String, dynamic>{'on': on, 'at': now, 'by': u.name, '_u': now};
        await ref.read(restProvider).commit([FsWrite.merge('pharmacy_stock/_setup', set: doc, serverTime: const ['_su'], mustExist: false)]);
        await ref.read(dbProvider).upsertDocs(SyncService.stock, {'_setup': encodeDoc(doc)});
        await ref.read(catalogProvider.notifier).reload();
      });
      return true;
    } catch (_) {
      if (context.mounted) await alert('تعذّر الحفظ', 'تعذّر الاتصال. تحقق من الإنترنت وأعد المحاولة.');
      return false;
    }
  }

  Future<void> alert(String t, String m) => showDiwanConfirm(context, title: t, message: m, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');

  /// ينفّذ عملية على القائمة [lid]. يعيد (القوائم بعد العملية، معرّف القائمة) أو null إن لم تُنفَّذ.
  Future<({List<Map<String, dynamic>> lists, String? lid})?> op(Map<String, dynamic> a, {String? lid}) async {
    if (!ready) return null;
    final db = ref.read(dbProvider), rest = ref.read(restProvider);
    try {
      return await DiwanBusy.instance.run(() async {
        if (lid != null) {
          final cloud = await rest.getDoc('${SyncService.counts}/$lid');
          if (cloud != null) {
            await db.upsertDocs(SyncService.counts, {lid: encodeDoc(cloud..remove('_id'))});
          }
        }
        final lists = await localLists();
        final answers = <String, bool>{};
        Map<String, dynamic> res = {};
        for (var round = 0;; round++) {
          res = jsonDecode(_eng!.m4Call(a['kind'] == 'form' ? '__m10FormSave' : '__m10Op', [jsonEncode(a['kind'] == 'form' ? a['fm'] : a), ctx(lists, lid: lid, answers: answers)], wait: true)) as Map<String, dynamic>;
          if ('${res['err']}'.isNotEmpty) throw PurchaseException('${res['err']}');
          final ask = [for (final q in (res['asks'] as List? ?? const [])) if (answers['${(q as Map)['title']}'] != true) q];
          if (ask.isEmpty || round >= 3) break;
          for (final q in ask) {
            if (!context.mounted) return null;
            final t = '${q['title']}';
            final del = t.contains('حذف');
            if (!await showDiwanConfirm(context, title: t, message: '${q['text'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), ' ').trim(), confirmLabel: del ? 'حذف' : 'متابعة', cancelLabel: 'رجوع', danger: del)) return null;
            answers[t] = true;
          }
        }
        await applyCountWrites(res);
        final list = res['list'] as Map?;
        final gone = res['delList'] as String?;
        final svc = PurchaseService(rest, _user!);
        if (list != null) {
          await writeCountList(svc, db, list);
        }
        if (gone != null) {
          await svc.apply({'docs': [{'op': 'del', 'coll': SyncService.counts, 'id': gone}]});
          await db.deleteDoc(SyncService.counts, gone);
        }
        final warn = '${res['warn'] ?? ''}';
        if (warn.isNotEmpty && context.mounted) await alert('تنبيه', warn);
        return (lists: await localLists(), lid: list != null ? '${list['id']}' : (gone != null ? null : lid));
      });
    } on PurchaseException catch (e) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await alert('تعذّر الحفظ', e.message);
    } catch (_) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await alert('تعذّر الحفظ', 'تعذّر الاتصال. تحقق من الإنترنت وأعد المحاولة.');
    }
    return null;
  }

  Future<void> applyCountWrites(Map<String, dynamic> res) => writeCountMoves(ref.read(restProvider), ref.read(dbProvider), _user!, res);

  /// بعد ضم مادتين في السجل: توجيه أسطر قوائم الجرد إلى المادة الباقية (cnRepoint).
  Future<void> repoint(int from, int to) async {
    if (!ready) return;
    try {
      final lists = await fetchLists();
      final changed = _read('__m10Repoint', ['$from', '$to', ctx(lists)]) as List;
      final svc = PurchaseService(ref.read(restProvider), _user!);
      for (final l in changed) {
        await writeCountList(svc, ref.read(dbProvider), l as Map);
      }
    } catch (_) {
      if (context.mounted) await alert('تنبيه', 'تم الضم، لكن تعذّر تحديث قوائم الجرد. تحقق من الإنترنت.');
    }
  }
}

/// يكتب وثيقة قائمة الجرد كاملة (كما يفعل cnPush في الويب) ويحفظها محلياً.
Future<void> writeCountList(PurchaseService svc, LocalDb db, Map list) async {
  final data = Map<String, dynamic>.from(list)..remove('_su');
  await svc.apply({'docs': [{'op': 'set', 'coll': SyncService.counts, 'id': data['id'], 'data': data, 'gone': const []}]});
  await db.upsertDocs(SyncService.counts, {'${data['id']}': encodeDoc(data)});
}

/// يكتب حركات المخزون التي التقطها الجسر ثم يعكسها على القاعدة المحلية (بلا إعادة تحميل كاملة لكل سطر).
Future<void> writeCountMoves(FirebaseRest rest, LocalDb db, UserProfile user, Map<String, dynamic> res) async {
  final svc = PurchaseService(rest, user);
  for (final b in (res['batches'] as List? ?? const [])) {
    b as Map;
    if (b['entries'] == null) continue;
    final stock = await db.readColl(SyncService.stock), pub = await db.readColl(SyncService.products);
    await svc.apply({'entries': b['entries'], 'op': b['op']}, stockIds: stock.keys.toSet());
    for (final e in b['entries'] as List) {
      e as Map;
      final id = '${e['pid']}';
      final s = stock[id] == null ? Map<String, dynamic>.from((e['stock'] as Map?) ?? {'id': e['pid']}) : jsonDecode(stock[id]!) as Map<String, dynamic>;
      s['qty'] = e['tq'];
      s['loose'] = e['tl'];
      if (e['stockSet'] is Map) s.addAll(Map<String, dynamic>.from(e['stockSet'] as Map));
      if (e['btOut'] == true && e['bt'] is Map) s['bt'] = e['bt'];
      await db.upsertDocs(SyncService.stock, {id: encodeDoc(s)});
      if (e['pubSet'] is Map && pub[id] != null) {
        await db.upsertDocs(SyncService.products, {id: encodeDoc((jsonDecode(pub[id]!) as Map<String, dynamic>)..addAll(Map<String, dynamic>.from(e['pubSet'] as Map)))});
      }
    }
  }
}

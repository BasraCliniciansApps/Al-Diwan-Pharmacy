import 'dart:async';
import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'purch_data.dart';

/// بيانات المصروفات والزبائن من القاعدة المحلية.
class MoneyData {
  MoneyData(this.expenses, this.bills, {this.error});
  final List<Map<String, dynamic>> expenses, bills;
  final String? error;
}

class MoneyController extends AsyncNotifier<MoneyData?> {
  @override
  Future<MoneyData?> build() async {
    final u = ref.watch(sessionProvider).value;
    if (u == null || !(u.isOwner || u.can('customers'))) return null;
    final first = await _compose();
    unawaited(Future.microtask(() => sync()));
    return first;
  }

  Future<List<Map<String, dynamic>>> _read(String coll) async {
    final m = await ref.read(dbProvider).readColl(coll);
    return [for (final v in m.values) jsonDecode(v) as Map<String, dynamic>];
  }

  Future<MoneyData> _compose({String? error}) async => MoneyData(await _read(SyncService.expenses), await _read(SyncService.invoices), error: error);

  Future<void> reload() async {
    state = AsyncData(await _compose());
  }

  Future<void> sync({bool manual = false, bool force = false}) async {
    final u = ref.read(sessionProvider).value;
    if (u == null || (kFixtureDir != null && !kEmulator)) return;
    Future<void> job() async {
      await SyncService(ref.read(restProvider), ref.read(dbProvider)).syncMoney(owner: u.isOwner, force: force);
      state = AsyncData(await _compose());
    }

    try {
      manual ? await DiwanBusy.instance.run(job) : await job();
    } catch (e) {
      state = AsyncData(await _compose(error: '$e'));
    }
  }
}

final moneyProvider = AsyncNotifierProvider<MoneyController, MoneyData?>(MoneyController.new);

/// إعدادات التقارير وتصنيفات المصروفات (على هذا الجهاز كالويب).
final moneyLsProvider = StateProvider<Map<String, String>?>((ref) => null);
const _lsKv = 'moneyLs';

/// تسديد الزبون: دمج paid وpayments فقط (قاعدة صلاحية «الزبائن» لا تسمح بغيرهما)، في دفعة ذرّية واحدة.
List<FsWrite> paymentWrites(List docs) => [
      for (final d in docs)
        if ((d as Map)['op'] == 'pay')
          FsWrite.merge('pharmacy_invoices/${d['id']}', set: {...Map<String, dynamic>.from(d['data'] as Map), '_u': DateTime.now().toUtc().toIso8601String()}, serverTime: const ['_su']),
    ];

/// المصروفات والزبائن فوق جسر الويب `_m11.js`: الحسابات من expenses.js وcustomers.js أنفسهما.
class MoneyActions {
  MoneyActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  static Object? _loaded; // ما حُمّل آخر مرة داخل المحرك: (المحرك، البيانات)

  UserProfile? get _user => ref.read(sessionProvider).value;
  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;
  bool get ready => _eng != null && _user != null && ref.read(moneyProvider).value != null;

  static Future<void> loadLocal(WidgetRef ref) async {
    if (ref.read(moneyLsProvider) != null) return;
    final raw = await ref.read(dbProvider).getKv(_lsKv);
    ref.read(moneyLsProvider.notifier).state = raw == null ? <String, String>{} : (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
  }

  Future<void> _saveLs(Map? ls) async {
    if (ls == null) return;
    final m = ls.map((k, v) => MapEntry('$k', '$v'));
    ref.read(moneyLsProvider.notifier).state = m;
    await ref.read(dbProvider).setKv(_lsKv, jsonEncode(m));
  }

  void _load({List<Map<String, dynamic>>? bills}) {
    final d = ref.read(moneyProvider).value!, p = ref.read(purchProvider).value, u = _user!, eng = _eng!;
    final key = (identityHashCode(eng), identityHashCode(d), identityHashCode(p), u.uid);
    if (bills == null && key == _loaded) return;
    eng.m4Call('__m11Data', [
      jsonEncode({
        'role': u.isOwner ? 'owner' : 'staff',
        'perms': u.perms,
        'uname': u.displayName,
        'uid': u.uid,
        'expenses': d.expenses,
        'bills': bills ?? d.bills,
        'ledger': p?.ledger ?? const [],
        'purchases': p?.purchases ?? const [],
        'suppliers': p?.suppliers ?? const [],
      })
    ]);
    _loaded = bills == null ? key : null;
  }

  Object? _call(String fn, Map<String, dynamic> q, {bool wait = false}) => jsonDecode(_eng!.m4Call(fn, [
        jsonEncode({...q, 'ls': ref.read(moneyLsProvider) ?? const {}})
      ], wait: wait));

  /// قراءة: [fn] من دوال الجسر (__m11Rep, __m11Yr ...).
  Map<String, dynamic>? read(String fn, [Map<String, dynamic> q = const {}]) {
    if (!ready) return null;
    _load();
    return _call(fn, q) as Map<String, dynamic>?;
  }

  Future<void> setReport(String which, String k, Object v) async {
    if (!ready) return;
    _load();
    await _saveLs(_call('__m11Set', {'which': which, 'k': k, 'v': v}) as Map);
  }

  Future<Map<String, dynamic>> category({String? add, String? del, String? check}) async {
    _load();
    final r = _call('__m11CatOp', {'add': add, 'del': del, 'check': check}) as Map<String, dynamic>;
    if (add != null || del != null) await _saveLs(r['ls'] as Map);
    return r;
  }

  Future<void> alert(String t, String m) => showDialog<void>(context: context, builder: (ctx) => AlertDialog(title: Text(t), content: Text(m), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))]));

  /// حفظ مصروف أو حذفه: المستند الذي كان الويب سيكتبه.
  Future<bool> expense(Map<String, dynamic> q) async {
    final u = _user;
    if (u == null || !u.isOwner || !ready) return false;
    _load();
    final res = _call('__m11Op', q, wait: true) as Map<String, dynamic>;
    final docs = [for (final d in (res['docs'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)];
    if ('${res['err'] ?? ''}'.isNotEmpty || docs.isEmpty) {
      await alert('تعذّر التنفيذ', '${res['err'] ?? ''}'.isNotEmpty ? '${res['err']}' : 'لم يتغير شيء.');
      return false;
    }
    try {
      await DiwanBusy.instance.run(() async {
        await PurchaseService(ref.read(restProvider), u).apply({'docs': docs});
        await ref.read(dbProvider).upsertDocs(SyncService.expenses, {for (final d in docs) '${d['id']}': encodeDoc(Map<String, dynamic>.from(d['data'] as Map))});
      });
    } catch (e) {
      if (context.mounted) await alert('تعذّر الحفظ', 'تعذّر الاتصال بالسحابة. تحقق من الإنترنت وأعد المحاولة.');
      return false;
    }
    await _saveLs(res['ls'] as Map?);
    await ref.read(moneyProvider.notifier).reload();
    return true;
  }

  /// تسديد دفعة: تُقرأ فواتير الدين من السحابة أولاً، ويُعاد التقسيم عليها، ثم كتابة ذرّية واحدة.
  Future<bool> pay(String key, String name, num amount, List<String> debtIds) async {
    if (!ready) return false;
    final rest = ref.read(restProvider), db = ref.read(dbProvider);
    _load();
    final shown = _call('__m11CusPlan', {'key': key, 'amount': amount}) as Map<String, dynamic>?;
    if (shown == null || (shown['plan'] as List).isEmpty) return false;
    final plan = shown['plan'] as List;
    final ok = await showDiwanConfirm(context,
        title: 'تأكيد تسجيل الدفعة',
        message: 'سيُسجَّل ${fmtNum(shown['amount'] as num)} د.ع على $name، موزَّعاً على ${plan.length} فاتورة:\n${[for (final x in plan.take(12)) '${(x as Map)['no']}: ${fmtNum(x['take'] as num)}'].join('\n')}${plan.length > 12 ? '\n…' : ''}',
        confirmLabel: 'تسجيل الدفعة',
        cancelLabel: 'رجوع');
    if (!ok || !context.mounted) return false;
    var sent = false;
    try {
      return await DiwanBusy.instance.run(() async {
        final fresh = <String, Map<String, dynamic>>{};
        for (final id in debtIds) {
          final doc = await rest.getDoc('pharmacy_invoices/$id');
          if (doc != null) fresh[id] = jsonDecode(encodeDoc(doc)) as Map<String, dynamic>;
        }
        final bills = [
          for (final b in ref.read(moneyProvider).value!.bills)
            if (!debtIds.contains('${b['id']}')) b else if (fresh['${b['id']}'] != null) fresh['${b['id']}']!
        ];
        _load(bills: bills);
        final now = _call('__m11CusPlan', {'key': key, 'amount': amount}) as Map<String, dynamic>?;
        if (jsonEncode(now?['plan']) != jsonEncode(plan)) {
          await db.upsertDocs(SyncService.invoices, {for (final e in fresh.entries) e.key: jsonEncode(e.value)});
          await ref.read(moneyProvider.notifier).reload();
          if (context.mounted) await alert('تغيّر الحساب', 'تغيّرت فواتير الزبون من جهاز آخر. حُدّثت الأرقام، راجعها ثم أعد التسديد.');
          return false;
        }
        final res = _call('__m11Op', {'kind': 'pay', 'key': key, 'amount': amount}, wait: true) as Map<String, dynamic>;
        final docs = res['docs'] as List? ?? const [];
        if ('${res['err'] ?? ''}'.isNotEmpty || docs.length != plan.length) throw StateError('${res['err']}');
        sent = true;
        await rest.commit(paymentWrites(docs));
        await db.upsertDocs(SyncService.invoices, {
          for (final d in docs) '${(d as Map)['id']}': jsonEncode({...fresh['${d['id']}']!, ...Map<String, dynamic>.from(d['data'] as Map)})
        });
        await ref.read(moneyProvider.notifier).reload();
        return true;
      });
    } catch (e) {
      if (context.mounted) {
        await alert('تعذّر تسجيل الدفعة', sent ? 'انقطع الاتصال أثناء الحفظ. حدّث الصفحة وتحقق من كشف الزبون قبل إعادة المحاولة.' : 'تعذّر الاتصال بالسحابة، ولم تُسجَّل الدفعة.');
      }
      return false;
    }
  }
}

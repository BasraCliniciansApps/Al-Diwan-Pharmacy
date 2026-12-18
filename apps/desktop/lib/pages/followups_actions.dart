import 'dart:async';
import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'needs_actions.dart';
import 'purch_data.dart';

/// بيانات المتابعات (pharmacy_followups) والطلبات غير المتوفرة (pharmacy_missed) من القاعدة المحلية.
class FuData {
  FuData(this.fu, this.fm, {this.error});
  final List<Map<String, dynamic>> fu, fm;
  final String? error;
}

class FuController extends AsyncNotifier<FuData?> {
  @override
  Future<FuData?> build() async {
    final u = ref.watch(sessionProvider).value;
    if (u == null || !u.can('followups')) return null;
    final first = await _compose();
    unawaited(Future.microtask(() => sync()));
    return first;
  }

  Future<List<Map<String, dynamic>>> _read(String coll) async {
    final m = await ref.read(dbProvider).readColl(coll);
    return [for (final v in m.values) jsonDecode(v) as Map<String, dynamic>];
  }

  Future<FuData> _compose({String? err}) async => FuData(await _read(SyncService.followups), await _read(SyncService.missed), error: err);

  Future<void> reload() async => state = AsyncData(await _compose());

  Future<void> sync({bool manual = false, bool force = false}) async {
    final u = ref.read(sessionProvider).value;
    if (u == null || !u.can('followups') || (kFixtureDir != null && !kEmulator)) return;
    Future<void> job() async {
      await SyncService(ref.read(restProvider), ref.read(dbProvider)).syncFollowups(force: force);
      state = AsyncData(await _compose());
    }

    try {
      manual ? await DiwanBusy.instance.run(job) : await job();
    } catch (e) {
      state = AsyncData(FuData(state.value?.fu ?? const [], state.value?.fm ?? const [], error: '$e'));
    }
  }

  /// يطبّق ما كُتب للتو في السحابة على القاعدة المحلية فيظهر فوراً.
  Future<void> putLocal(List<Map<String, dynamic>> docs) async {
    final db = ref.read(dbProvider);
    final last = <String, Map<String, dynamic>>{for (final d in docs) '${d['coll']}/${d['id']}': d};
    for (final d in last.values) {
      final coll = '${d['coll']}';
      if (d['op'] == 'del') {
        await db.deleteDoc(coll, '${d['id']}');
      } else {
        final m = Map<String, dynamic>.from(d['data'] as Map)..remove('sy');
        await db.upsertDocs(coll, {'${d['id']}': encodeDoc(m)});
      }
    }
    await reload();
  }
}

final fuProvider = AsyncNotifierProvider<FuController, FuData?>(FuController.new);

/// إعدادات المتابعات المحلية (مدة التذكير، مرادفات الطلبات، التجارب، الحذف المعلّق) على هذا الجهاز كالويب.
final fuLsxProvider = StateProvider<Map<String, String>?>((ref) => null);
const _lsxKv = 'fuLsx';

/// عمليات المتابعات فوق جسر الويب `_m8.js`: القواعد والحسابات من followups.js نفسه؛ هنا العرض وتنفيذ الكتابة.
class FollowActions {
  FollowActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  UserProfile? get _user => ref.read(sessionProvider).value;
  FuData? get _fd => ref.read(fuProvider).value;
  PurchData? get _pd => ref.read(purchProvider).value;
  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;

  static Future<void> loadLocal(WidgetRef ref) async {
    await NeedsActions.loadLocal(ref);
    if (ref.read(fuLsxProvider) != null) return;
    final raw = await ref.read(dbProvider).getKv(_lsxKv);
    ref.read(fuLsxProvider.notifier).state = raw == null ? <String, String>{} : (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
  }

  bool get ready => _eng != null && _fd != null && _pd != null && _user != null;

  String _ctx({Map<String, bool> answers = const {}, Map<String, bool> deny = const {}, Object? input, int per = 30}) {
    final d = _pd!, f = _fd!, u = _user!;
    final b = ref.read(needsBillsProvider);
    return jsonEncode({
      'm8': 1,
      'role': u.isOwner ? 'owner' : 'staff',
      'perms': u.perms,
      'uname': u.displayName,
      'fu': f.fu,
      'fm': f.fm,
      'per': per,
      'puAll': d.purchases,
      'suppliers': d.suppliers,
      'ledger': const [],
      'answers': answers,
      'denyAns': deny,
      'input': input,
      'ls': ref.read(needsLsProvider) ?? const {},
      'lsx': ref.read(fuLsxProvider) ?? const {},
      if (b != null) 'bills': b.bills,
      if (b != null) 'billsReady': b.day == NeedsActions.todayStr(),
    });
  }

  Map<String, dynamic>? _q(String fn, Map<String, dynamic> q, {int per = 30}) {
    if (!ready) return null;
    return jsonDecode(_eng!.m4Call(fn, [_ctx(per: per), jsonEncode(q)])) as Map<String, dynamic>;
  }

  Map<String, dynamic>? rows(Map<String, dynamic> q) => _q('__m8Rows', q);
  Map<String, dynamic>? reps() => !ready ? null : jsonDecode(_eng!.m4Call('__m8Reps', [_ctx()])) as Map<String, dynamic>;
  Map<String, dynamic>? repInfo(String name) => !ready ? null : jsonDecode(_eng!.m4Call('__m8RepInfo', [name, _ctx()])) as Map<String, dynamic>;
  Map<String, dynamic>? miss(String view, int per) => _q('__m8Miss', {'view': view}, per: per);

  Future<void> _alert(String t, String m) => showDiwanConfirm(context, title: t, message: m, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');

  /// ينفّذ عملية جسر ثم يكتب ما التقطه (مستندات/حركة مخزون) ويحفظ الحالة المحلية. يعيد true عند الإنجاز.
  Future<bool> _run(String fn, List<dynamic> args, {bool direct = false, Map<String, bool> pre = const {}, Map<String, bool> deny = const {}, Object? input, int per = 30}) async {
    if (!ready) return false;
    final answers = <String, bool>{...pre};
    Map<String, dynamic> res = {};
    for (var round = 0; round < 5; round++) {
      final ctx = _ctx(answers: answers, deny: deny, input: input, per: per);
      final out = direct ? _eng!.m4Call(fn, [...args.map((a) => a is String ? a : jsonEncode(a)), ctx], wait: true) : _eng!.m4Call('__m8Go', [fn, jsonEncode(args), ctx], wait: true);
      res = jsonDecode(out) as Map<String, dynamic>;
      if ('${res['err']}'.isNotEmpty) {
        if (context.mounted) await _alert('تعذّرت العملية', '${res['err']}');
        return false;
      }
      final pending = [for (final a in (res['asks'] as List? ?? const [])) if (answers['${(a as Map)['title']}'] != true && deny['${a['title']}'] != true) a];
      if (pending.isEmpty) break;
      for (final a in pending) {
        if (!context.mounted) return false;
        final t = '${a['title']}';
        final ok = await showDiwanConfirm(context, title: t, message: '${a['text'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), ' ').trim(), confirmLabel: t.contains('حذف') ? 'حذف' : 'متابعة', cancelLabel: 'رجوع', danger: t.contains('حذف'));
        if (!ok) return false;
        answers[t] = true;
      }
    }
    final docs = [for (final d in (res['docs'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)];
    final entries = (res['entries'] as List?) ?? const [];
    if (docs.isEmpty && entries.isEmpty) {
      final w = '${res['warn']}';
      if (w.isNotEmpty && context.mounted) await _alert('تنبيه', w);
      await _saveLocal(res);
      return (res['ls'] != null || res['lsx'] != null) && w.isEmpty;
    }
    final user = _user!;
    try {
      final stockIds = (await ref.read(dbProvider).readColl(SyncService.stock)).keys.toSet();
      await DiwanBusy.instance.run(() => PurchaseService(ref.read(restProvider), user).apply({'docs': docs, 'entries': entries, 'op': res['op']}, stockIds: stockIds));
    } on PurchaseException catch (e) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحفظ', e.message);
      return false;
    } catch (_) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحفظ', 'حدث خطأ غير متوقع. لم يُفقد شيء، أعد المحاولة.');
      return false;
    }
    await ref.read(fuProvider.notifier).putLocal(docs);
    await _saveLocal(res);
    if (entries.isNotEmpty) unawaited(ref.read(catalogProvider.notifier).sync());
    return true;
  }

  Future<void> _saveLocal(Map<String, dynamic> res) async {
    final ls = (res['ls'] as Map?)?.map((k, v) => MapEntry('$k', '$v'));
    if (ls != null) {
      ref.read(needsLsProvider.notifier).state = ls;
      await ref.read(dbProvider).setKv('needsLs', jsonEncode(ls));
    }
    final lsx = (res['lsx'] as Map?)?.map((k, v) => MapEntry('$k', '$v'));
    if (lsx != null) {
      ref.read(fuLsxProvider.notifier).state = lsx;
      await ref.read(dbProvider).setKv(_lsxKv, jsonEncode(lsx));
    }
  }

  /// حفظ وعد/مادة مأخوذة (جديد أو تعديل). [confirmQty]: تأكيد الكمية الأكبر من المتوفر.
  Future<bool> save(Map<String, dynamic> draft, {String? editId}) =>
      _run('__m8Save', [draft, editId ?? ''], direct: true, pre: const {'الكمية أكبر من المتوفر': true});

  Future<bool> saveMiss(Map<String, dynamic> draft) => _run('__m8MissSave', [draft], direct: true);

  Future<bool> action(String id, String a, {Map<String, bool> pre = const {}, Map<String, bool> deny = const {}, Object? input}) =>
      _run('fuAct', [id, a], pre: pre, deny: deny, input: input);

  Future<bool> callAct(String id, String a, {Map<String, bool> pre = const {}}) => _run('fmCallAct', [id, a], pre: pre);
  Future<bool> toOrder(String key, int per) => _run('fmToOrder', [key], per: per);
  Future<bool> trialStart(String key, int per) => _run('fmTrialStart', [key], per: per);
  Future<bool> trialDel(String id) => _run('fmTrialDel', [id], pre: const {'حذف هذه التجربة؟': true});
  Future<bool> merge(String srcKey, Object? pid, String name, int per) => _run('fmApplyMerge', [srcKey, pid, name], per: per);
  Future<bool> mergePair(String a, String b, int per, {bool ask = false}) => _run('fmMergePair', [a, b], pre: ask ? const {'دمج الاسمين؟': true} : const {}, per: per);
  Future<bool> delGroup(String key, int per) => _run('fmDelGroup', [key], pre: const {'حذف سجلات هذه المادة؟': true}, per: per);
  Future<bool> setDays(int d) => _run('fuDaysSet', [d]);
}

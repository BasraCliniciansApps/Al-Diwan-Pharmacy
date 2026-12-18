import 'dart:async';
import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'purch_data.dart';

/// عمليات السجلات (مردود المذاخر، التسديد، الوصولات، إغلاق الأشهر) فوق جسر الويب `_m4.js` وخدمة الكتابة.
/// كل حساب وكل قاعدة تأتي من ledger.js / ledger2.js نفسها؛ هنا فقط عرض النتائج وتنفيذ الكتابة.
class LedgerActions {
  LedgerActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  /// آخر ناتج جسر (للقراءة بعد _run: info مثلاً).
  Map<String, dynamic>? lastRes;

  UserProfile? get _user => ref.read(sessionProvider).value;
  PurchData? get _data => ref.read(purchProvider).value;
  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;

  Future<void> _alert(String title, String msg) => showDiwanConfirm(context, title: title, message: msg, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');

  String _ctx({Map<String, bool> answers = const {}, Map<String, dynamic> dom = const {}, Object? input, bool deny = false, int days = 30}) {
    final d = _data!;
    return jsonEncode({'puAll': d.purchases, 'suppliers': d.suppliers, 'ledger': d.ledger, 'answers': answers, 'dom': dom, 'input': input, 'deny': deny, 'days': days});
  }

  // ---------- استعلامات (قراءة فقط) ----------
  Map<String, dynamic>? _query(String fn, Map<String, dynamic> q, {int days = 30}) {
    if (_eng == null || _data == null) return null;
    return jsonDecode(_eng!.m4Call(fn, [_ctx(days: days), jsonEncode(q)])) as Map<String, dynamic>;
  }

  Map<String, dynamic>? statement(Map<String, dynamic> q) => _query('__m4Stmt', q);
  Map<String, dynamic>? returns(Map<String, dynamic> q, int days) => _query('__m4Rets', q, days: days);
  Map<String, dynamic>? payments(Map<String, dynamic> q) => _query('__m4Pay', q);

  List<Map<String, dynamic>> balances() {
    if (_eng == null || _data == null) return const [];
    return [for (final r in jsonDecode(_eng!.m4Call('__m4Bal', [_ctx()])) as List) Map<String, dynamic>.from(r as Map)];
  }

  List<String> supplierNames() => _data?.supplierNames ?? const [];

  /// مواد قائمة شراء قابلة للإرجاع (المتاح بعد ما أُرجع سابقاً).
  List<Map<String, dynamic>> listLines(String listId) {
    if (_eng == null || _data == null || listId.isEmpty) return [];
    return [for (final l in jsonDecode(_eng!.m4Call('__m4Lines', [listId, _ctx()])) as List) Map<String, dynamic>.from(l as Map)];
  }

  /// طريقة الاحتساب المقترحة (يُخصم من كشف الشهر أو غير مقطوع) وشهر القائمة.
  Map<String, dynamic> autoMode(String listId, String date) {
    if (_eng == null || _data == null) return {'mode': 'net', 'closed': false, 'refMonth': ''};
    return jsonDecode(_eng!.m4Call('__m4Auto', [listId, date, _ctx()])) as Map<String, dynamic>;
  }

  /// نسبة الخصم → مبلغ الخصم والمبلغ قبل الخصم كما تحسبهما الويب.
  Map<String, dynamic> payCalc(String net, String pct) {
    if (_eng == null || _data == null) return {'disc': '', 'gross': '0'};
    return jsonDecode(_eng!.m4Call('__m4PayCalc', [net, pct, _ctx()])) as Map<String, dynamic>;
  }

  // ---------- كتابة ----------
  Future<Set<String>> _stockIds() async => (await ref.read(dbProvider).readColl(SyncService.stock)).keys.toSet();

  Future<bool> _apply(Map<String, dynamic> res, {Map<String, dynamic>? oldRec}) async {
    final user = _user!;
    final svc = PurchaseService(ref.read(restProvider), user);
    final stockIds = await _stockIds();
    try {
      await DiwanBusy.instance.run(() async {
        for (final p in (res['pre'] as List? ?? const [])) {
          await svc.apply({'entries': (p as Map)['entries'], 'op': p['op']}, stockIds: stockIds);
        }
        await svc.apply(res, oldRec: oldRec, stockIds: stockIds);
      });
    } on PurchaseException catch (e) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحفظ', e.message);
      return false;
    } catch (e) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحفظ', 'حدث خطأ غير متوقع. لم يُفقد شيء، أعد المحاولة.');
      return false;
    }
    final u = DateTime.now().toUtc().toIso8601String();
    final recs = [for (final r in (res['recs'] as List? ?? const [])) {...Map<String, dynamic>.from(r as Map), '_u': u}];
    final evs = [for (final e in (res['evs'] as List? ?? const [])) {...Map<String, dynamic>.from(e as Map), '_u': u}];
    await ref.read(purchProvider.notifier).putLocal(recs: recs, evs: evs, supplier: res['sup'] is Map ? Map<String, dynamic>.from(res['sup'] as Map) : null);
    if ((res['entries'] as List? ?? const []).isNotEmpty || (res['pre'] as List? ?? const []).isNotEmpty) unawaited(ref.read(catalogProvider.notifier).sync());
    return true;
  }

  /// يشغّل دالة الويب ويتولى أسئلة التأكيد التي تطرحها (كما تفعل Swal في الويب) ثم ينفّذ الكتابة.
  Future<bool> _run(Future<String> Function(Map<String, bool> answers) call, {bool syncFirst = false, Map<String, dynamic>? oldRec, Map<String, bool> preAnswers = const {}}) async {
    if (_eng == null || _data == null || _user == null) return false;
    if (syncFirst) {
      try {
        await DiwanBusy.instance.run(() => ref.read(catalogProvider.notifier).sync());
      } catch (_) {}
    }
    final answers = <String, bool>{...preAnswers};
    Map<String, dynamic> res = {};
    for (var round = 0; round < 5; round++) {
      res = jsonDecode(await call(answers)) as Map<String, dynamic>;
      if ('${res['err']}'.isNotEmpty) {
        if (context.mounted) await _alert('تعذّرت العملية', '${res['err']}');
        return false;
      }
      final pending = [for (final a in (res['asks'] as List? ?? const [])) if (answers['${(a as Map)['title']}'] != true) a];
      if (pending.isEmpty) break;
      for (final a in pending) {
        if (!context.mounted) return false;
        final t = '${a['title']}';
        final ok = await showDiwanConfirm(context, title: t, message: '${a['text']}', confirmLabel: t.contains('حذف') ? 'حذف' : 'متابعة', cancelLabel: 'رجوع', danger: t.contains('حذف'));
        if (!ok) return false;
        answers[t] = true;
      }
    }
    lastRes = res;
    final hasWork = ((res['evs'] as List?) ?? const []).isNotEmpty || ((res['recs'] as List?) ?? const []).isNotEmpty;
    if (!hasWork) {
      final w = '${res['warn']}';
      if (w.isNotEmpty && context.mounted) await _alert('تنبيه', w);
      return false;
    }
    return _apply(res, oldRec: oldRec);
  }

  Future<String> _go(String fn, List<dynamic> args, Map<String, bool> answers, {Map<String, dynamic> dom = const {}, Object? input, bool deny = false, int days = 30}) async =>
      _eng!.m4Call('__m4Go', [fn, jsonEncode(args), _ctx(answers: answers, dom: dom, input: input, deny: deny, days: days)], wait: true);

  /// مردود جديد. [draft] بصيغة __m4Ret (sup, date, listId, lines, reason, amount, note, cn, cnDate, mode, deduct, stmt).
  Future<bool> saveReturn(Map<String, dynamic> draft, String evId) async {
    final d = {...draft, 'evId': evId};
    final deduct = d['deduct'] == true && ((d['lines'] as List).isNotEmpty);
    return _run((a) async => _eng!.m4Call('__m4Ret', [jsonEncode(d), _ctx(answers: a)], wait: true), syncFirst: deduct);
  }

  Future<bool> setCn(String id, String no, String date) => _run((a) => _go('lgSetCn', [id], a, dom: {'swCnNo': no, 'swCnDate': date}));
  Future<bool> setDeduct(String id, String month, {bool cancel = false}) => _run((a) => _go('lgSetDeduct', [id], a, dom: {'swDedM': month}, deny: cancel));
  Future<bool> editReturn(String id, Map<String, dynamic> v) => _run((a) => _go('lgEditRet', [id], a, dom: {'swRDate': v['date'], 'swRReason': v['reason'], 'swRAmt': '${v['amount']}', 'swRMode': v['mode'], 'swRNote': v['note']}));
  Future<bool> deleteReturn(String id, {required bool restoreStock}) => _run((a) => _go('lgDelRet', [id], a, input: restoreStock ? 1 : 0), syncFirst: restoreStock, preAnswers: const {'حذف المردود؟': true});
  Future<bool> toggleStmt(String kind, String id) {
    Map<String, dynamic>? old;
    if (kind == 'inv') {
      for (final r in _data?.purchases ?? const <Map<String, dynamic>>[]) {
        if (r['id'] == id) old = r;
      }
    }
    return _run((a) => _go('lgToggleStmt', [kind, id], a), oldRec: old);
  }

  Future<bool> toggleClose(String month) => _run((a) => _go('lgToggleClose', [month], a));
  Future<bool> togglePay(String id) => _run((a) => _go('lgPayToggle', [id], a));
  Future<bool> deletePay(String id) => _run((a) => _go('lgPayDel', [id], a));

  /// وصل مقبوض جديد/معدّل. [ev] السجل القائم عند التعديل.
  Future<bool> saveReceipt({Map<String, dynamic>? ev, required String date, required String no, required String amount, required String note}) =>
      _run((a) => _go('lgPayForm', ['recv', ev], a, dom: {'swPDt': date, 'swPNo': no, 'swPA': amount, 'swPNote': note}));

  Future<bool> savePayment({Map<String, dynamic>? ev, required String supplier, required String date, required String net, required String pct, required String disc, required bool manualDisc, required String by, required String no, required String note, required bool stmt}) => _run((a) => _go('lgPayForm', [
        'pay',
        ev
      ], a, dom: {
        'swPS': supplier,
        'swPDt': date,
        'swPG': net,
        'swPP': pct,
        'swPD': {'value': disc, if (manualDisc) 'dataset': {'manual': '1'}},
        'swPBy': by,
        'swPNo': no,
        'swPNote': note,
        'swPSt': {'checked': stmt},
      }));

  // ================= الدفعة 3: البونص، ربط البونص، توحيد الوارد، المناقلة بين الصيدليات =================
  Map<String, dynamic>? bonus(Map<String, dynamic> q) => _query('__m5Bonus', q);
  Map<String, dynamic>? xfers(Map<String, dynamic> q) => _query('__m5Xfer', q);
  Map<String, dynamic>? blink(Map<String, dynamic> q) => _query('__m5Blink', q);
  Map<String, dynamic>? unifyRows(Map<String, dynamic> q) => _query('__m5UnRows', q);

  List<Map<String, dynamic>> blinkCandidates(String id) {
    if (_eng == null || _data == null) return const [];
    return [for (final r in jsonDecode(_eng!.m4Call('__m5BlCands', [id, _ctx()])) as List) Map<String, dynamic>.from(r as Map)];
  }

  Future<String> _m5(String fn, List<String> args, Map<String, bool> answers, {Map<String, dynamic> dom = const {}, Object? input}) async =>
      _eng!.m4Call(fn, [...args, _ctx(answers: answers, dom: dom, input: input)], wait: true);

  /// مناقلة جديدة بين الصيدليات (إرسال/استلام) مع تعديل المخزن اختيارياً.
  Future<bool> saveTransfer(Map<String, dynamic> draft) {
    final stock = draft['stock'] != false;
    return _run((a) async => _eng!.m4Call('__m5Xsave', [jsonEncode(draft), _ctx(answers: a)], wait: true), syncFirst: stock);
  }

  Future<bool> addPharmacy(String name) => _run((a) => _m5('__m5AddPharm', [name], a));

  Future<bool> savePharmPayment({required String pharmacy, required String dir, required String amount, required String date, required String note}) =>
      _run((a) => _go('lgXpayForm', [], a, dom: {'lgxfSel': pharmacy, 'swXP': pharmacy, 'swXD': dir, 'swXA': amount, 'swXT': date, 'swXN': note}));

  /// حذف مناقلة/دفعة بين الصيدليات؛ [restoreStock] يعكس أثرها على المخزن إن كانت قد عدّلته.
  Future<bool> deleteLedgerEvent(String id, {required bool restoreStock}) =>
      _run((a) => _go('lgDelEvent', [id], a, input: restoreStock ? 1 : 0), syncFirst: restoreStock, preAnswers: const {'حذف هذا السجل؟': true});

  /// بونص مستلم جديد/معدّل (هدية مندوب/عرض). v: name, company, qty, expiry, supplier, listNo, date, rep, sale, stockAdd.
  Future<bool> saveBonusRequest(String? id, Map<String, dynamic> v) => _run(
      (a) => _go('lgBreqAdd', [id], a, dom: {
            'swQN': v['name'],
            'swQC': v['company'] ?? '',
            'swQQ': '${v['qty']}',
            'swQX': v['expiry'] ?? '',
            'swQS': v['supplier'] ?? '',
            'swQL': v['listNo'] ?? '',
            'swQD': v['date'],
            'swQR': v['rep'] ?? '',
            'swQV': v['sale'] ?? '',
            'swQK': {'checked': v['stockAdd'] == true},
          }),
      syncFirst: true);

  Future<bool> deleteBonusRequest(String id) => _run((a) => _go('lgBreqDel', [id], a), syncFirst: true, preAnswers: const {'حذف هذا البونص؟': true});
  Future<bool> editBonusLine(String rid, int li, String sale) => _run((a) => _go('lgBonusLine', [rid, li], a, dom: {'swBP': sale}));
  Future<bool> deleteBonusLine(String rid, int li) => _run((a) => _go('lgBonusLine', [rid, li], a, deny: true), preAnswers: const {'حذف هذا السطر؟': true});

  Future<bool> blinkSet(String id, {String rid = '', String rep = ''}) => _run((a) => _m5('__m5BlSet', [id, rid, rep], a));
  Future<bool> blinkUnlink(String id) => _run((a) => _m5('__m5BlUnlink', [id], a));
  Future<bool> blinkDelete(String id) => _run((a) => _go('blDel', [id], a), preAnswers: const {'حذف هذا البونص؟': true});

  /// توحيد الصفوف المحددة على مادة من المخزن. يرجع ملخّص ما طُبّق (أو null عند الفشل).
  Future<Map<String, dynamic>?> unifyApply(List<String> keys, String pid) async {
    final ok = await _run((a) async => _eng!.m4Call('__m5UnApply', [jsonEncode(keys), pid, _ctx(answers: a)], wait: true));
    return ok ? (lastRes?['info'] as Map?)?.cast<String, dynamic>() : null;
  }

  // ================= الدفعة 4: المنتهي والتالف، الملخص المالي، مسحوبات المواد =================
  Map<String, dynamic>? expired(Map<String, dynamic> q) => _query('__m6Exp', q);
  Map<String, dynamic>? summary(Map<String, dynamic> q) => _query('__m6Sum', q);

  /// سجل منتهي/تالف جديد. draft: evId, reason, date, note, stock, lines[{pid,name,qty,cost,expiry,unit}].
  Future<bool> saveExpired(Map<String, dynamic> draft) {
    final stock = draft['stock'] != false;
    return _run((a) async => _eng!.m4Call('__m6Esave', [jsonEncode(draft), _ctx(answers: a)], wait: true), syncFirst: stock);
  }

  /// حقل إعدادات الملخص المالي (الهامش، الرصيد السابق، الجرد، خيارات الربح).
  Future<bool> saveFinField(int year, String key, Object? value) => _run((a) => _go('lgFinSaveField', [year, key, value], a));

  Map<String, dynamic> pullInit() => _eng == null || _data == null ? {'brands': [], 'years': []} : jsonDecode(_eng!.m4Call('__m6PullInit', [_ctx()])) as Map<String, dynamic>;
  List<Map<String, dynamic>> pullItems(String brand) => _eng == null || _data == null
      ? const []
      : [for (final r in jsonDecode(_eng!.m4Call('__m6PullItems', [brand, _ctx()])) as List) Map<String, dynamic>.from(r as Map)];
  List<Map<String, dynamic>> pullRows(String brand, List<Object?> pids, String year) => _eng == null || _data == null
      ? const []
      : [for (final r in jsonDecode(_eng!.m4Call('__m6PullRows', [brand, jsonEncode(pids), year, _ctx()])) as List) Map<String, dynamic>.from(r as Map)];
}

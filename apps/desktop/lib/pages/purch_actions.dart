import 'dart:async';
import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'needs_actions.dart';
import 'purch_data.dart';

String todayIso() {
  final d = DateTime.now();
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)}';
}

Map<String, dynamic> emptyDraft({bool gift = false}) => {
      'supplier': '',
      'no': '',
      'date': todayIso(),
      'items': <dynamic>[],
      'returnAmt': '',
      'paid': '',
      'notes': '',
      'stmt': false,
      'useEntry': false,
      'cash': false,
      'updStock': true,
      if (gift) 'gift': true,
    };

/// مسودة الوارد الحالية (نفس بنية pu في الويب) وتُحفظ محلياً فتصمد أمام إغلاق البرنامج.
class PurchDraft extends Notifier<Map<String, dynamic>> {
  Timer? _t;
  var _k = 0;

  @override
  Map<String, dynamic> build() => emptyDraft();

  String newKey() => 'k${DateTime.now().microsecondsSinceEpoch}_${_k++}';

  void set(Map<String, dynamic> d) {
    state = d;
    _persist();
  }

  /// يعدّل نسخة من المسودة. العمق: items قائمة خرائط تُنسخ هنا.
  void edit(void Function(Map<String, dynamic> d) fn) {
    final d = Map<String, dynamic>.from(state);
    d['items'] = [for (final it in (d['items'] as List)) Map<String, dynamic>.from(it as Map)];
    fn(d);
    state = d;
    _persist();
  }

  void clear({bool gift = false}) {
    state = emptyDraft(gift: gift);
    _persist(now: true);
  }

  void _persist({bool now = false}) {
    _t?.cancel();
    Future<void> w() async => ref.read(dbProvider).setKv('purDraft', jsonEncode(state));
    if (now) {
      w();
    } else {
      _t = Timer(const Duration(milliseconds: 400), w);
    }
  }

  Future<void> restore() async {
    if ((state['items'] as List).isNotEmpty) return;
    final s = await ref.read(dbProvider).getKv('purDraft');
    if (s == null) return;
    try {
      final d = jsonDecode(s) as Map<String, dynamic>;
      if ((d['items'] as List).isNotEmpty || '${d['supplier']}'.isNotEmpty) state = d;
    } catch (_) {}
  }
}

final purchDraftProvider = NotifierProvider<PurchDraft, Map<String, dynamic>>(PurchDraft.new);

/// عمليات الوارد (حفظ، إلغاء، تسديد...) فوق جسر الويب وخدمة الكتابة. كلها تحت الشريط الذهبي وبمعرّفات عمليات ثابتة.
class PurchActions {
  PurchActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  UserProfile? get _user => ref.read(sessionProvider).value;

  Future<void> _alert(String title, String msg) => showDiwanConfirm(context, title: title, message: msg, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');

  Map<String, dynamic> _ctx(PurchData d, {Map<String, bool> answers = const {}, Map<String, String> dec = const {}, String? input}) =>
      {'puAll': d.purchases, 'suppliers': d.suppliers, 'ledger': d.ledger, 'answers': answers, 'dec': dec, if (input != null) 'input': input};

  Future<Set<String>> _stockIds() async => (await ref.read(dbProvider).readColl(SyncService.stock)).keys.toSet();

  /// ينفّذ ناتج الجسر على السحابة ثم يحدّث العرض. يعيد true عند النجاح.
  Future<bool> _apply(Map<String, dynamic> result, {Map<String, dynamic>? oldRec}) async {
    final user = _user!;
    final svc = PurchaseService(ref.read(restProvider), user);
    final stockIds = await _stockIds();
    try {
      await DiwanBusy.instance.run(() => svc.apply(result, oldRec: oldRec, stockIds: stockIds));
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
    final recs = [for (final r in (result['recs'] as List? ?? const [])) {...Map<String, dynamic>.from(r as Map), '_u': u}];
    final evs = [for (final e in (result['evs'] as List? ?? const [])) {...Map<String, dynamic>.from(e as Map), '_u': u}];
    await ref.read(purchProvider.notifier).putLocal(recs: recs, evs: evs, supplier: result['sup'] is Map ? Map<String, dynamic>.from(result['sup'] as Map) : null);
    // طلبات الشراء الصادرة: توزيع الكميات الواصلة على أقدم الطلبات المفتوحة (استلام جزئي/كامل) كالويب
    if (oldRec == null && context.mounted) {
      for (final r in recs) {
        if (r['cancelled'] != true && (r['items'] as List?)?.isNotEmpty == true) await NeedsActions(ref, context).afterPurchase(r);
      }
    }
    unawaited(ref.read(catalogProvider.notifier).sync());
    return true;
  }

  /// حفظ الوارد (جديد أو تعديل). يعيد true عند النجاح.
  Future<bool> save() async {
    final cat = ref.read(catalogProvider).value;
    final data = ref.read(purchProvider).value;
    final user = _user;
    if (cat == null || data == null || user == null) return false;
    final draft = Map<String, dynamic>.from(ref.read(purchDraftProvider));
    if ('${draft['uid'] ?? ''}'.isEmpty) {
      draft['uid'] = 'u${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${(DateTime.now().microsecond * 7919).toRadixString(36)}';
      ref.read(purchDraftProvider.notifier).set(draft);
    }
    // أحدث مخزون قبل الحساب (دفعات المواد تُكتب من نسخة محلية حديثة)
    try {
      await DiwanBusy.instance.run(() => ref.read(catalogProvider.notifier).sync());
    } catch (_) {}
    final engine = ref.read(catalogProvider).value!.engine;
    // مراجعة الأسعار (puPriceReview): مواد سيتغير سعرها وبقي منها مخزون قديم
    final dec = <String, String>{};
    final cands = (jsonDecode(engine.m3Cand(jsonEncode(draft))) as List).cast<Map<String, dynamic>>();
    final basicOk = '${draft['supplier']}'.trim().isNotEmpty && ('${draft['no']}'.trim().isNotEmpty || draft['gift'] == true) && (draft['items'] as List).isNotEmpty;
    if (cands.isNotEmpty && basicOk && draft['editId'] == null) {
      if (!context.mounted) return false;
      final r = await _priceReview(cands);
      if (r == null) return false;
      dec.addAll(r);
    }
    final answers = <String, bool>{};
    Map<String, dynamic> res;
    while (true) {
      res = jsonDecode(engine.m3Save(jsonEncode(draft), jsonEncode(_ctx(data, answers: answers, dec: dec)))) as Map<String, dynamic>;
      final asks = (res['asks'] as List).cast<Map>();
      final pending = [for (final a in asks) if (answers['${a['title']}'] != true) a];
      if (res['rec'] != null || pending.isEmpty) break;
      if (!context.mounted) return false;
      final a = pending.first;
      final ok = await showDiwanConfirm(context, title: '${a['title']}', message: '${a['text']}', confirmLabel: 'متابعة', cancelLabel: 'رجوع');
      if (!ok) return false;
      answers['${a['title']}'] = true;
    }
    if (res['err'] != null && '${res['err']}'.isNotEmpty) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحساب', 'خطأ داخلي: ${res['err']}');
      return false;
    }
    if ('${res['warn']}'.isNotEmpty || res['rec'] == null) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تنبيه', '${res['warn']}'.isNotEmpty ? '${res['warn']}' : 'تعذّر إتمام الوارد.');
      return false;
    }
    Map<String, dynamic>? old;
    if (draft['editId'] != null) {
      for (final r in data.purchases) {
        if (r['id'] == draft['editId']) old = r;
      }
    }
    final ok = await _apply(res, oldRec: old);
    if (ok) ref.read(purchDraftProvider.notifier).clear();
    return ok;
  }

  Future<Map<String, String>?> _priceReview(List<Map<String, dynamic>> cands) async {
    final dec = {for (final c in cands) '${c['pid']}': 'keep'};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            backgroundColor: ctx.cSurface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text('مراجعة أسعار الوارد', style: ruqaa(size: 20, color: ctx.cTitle)),
            content: SizedBox(
              width: 560,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('إبقاء: القديم بسعره والوارد بالجديد. استبدال: كل المخزون بالسعر الجديد.', style: TextStyle(color: ctx.cTextSub, fontSize: 13)),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    for (final c in cands)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(border: Border.all(color: ctx.cBorder), borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Directionality(textDirection: TextDirection.ltr, child: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
                              Text('${c['stock']} قديمة • ${fmtNum(numOf(c['oldP']))} ← ${fmtNum(numOf(c['newP']))}', style: TextStyle(color: ctx.cTextSub, fontSize: 12)),
                            ]),
                          ),
                          SegmentedButton<String>(
                            showSelectedIcon: false,
                            segments: const [ButtonSegment(value: 'keep', label: Text('إبقاء القديم')), ButtonSegment(value: 'replace', label: Text('استبدال'))],
                            selected: {dec['${c['pid']}']!},
                            onSelectionChanged: (s) => set(() => dec['${c['pid']}'] = s.first),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('رجوع', style: TextStyle(color: ctx.cTextSub))),
              FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: DiwanColors.navy), onPressed: () => Navigator.pop(ctx, true), child: const Text('اعتماد')),
            ],
          ),
        ),
      ),
    );
    return ok == true ? dec : null;
  }

  /// فتح وارد للتعديل: يحمّل المسودة كما يفعل puEdit.
  void loadForEdit(Map<String, dynamic> r) {
    final n = ref.read(purchDraftProvider.notifier);
    final items = <Map<String, dynamic>>[];
    for (final l0 in (r['items'] as List? ?? const [])) {
      final l = l0 as Map;
      final xb = l['xb'] as List?;
      items.add({
        '_k': n.newKey(),
        'pid': l['pid'],
        'name': l['name'],
        'qty': l['qty'],
        'bonus': l['bonus'] ?? '',
        if (l['bc'] == true) 'bc': true,
        'cost': l['cost'],
        'expiry': l['expiry'] ?? '',
        'batch': l['batch'] ?? '',
        if (xb != null && xb.isNotEmpty) 'xb': [for (final b in xb) Map<String, dynamic>.from(b as Map)],
        if (xb != null && xb.isNotEmpty) 'q0': (numOf(l['qty']).toInt()) - xb.fold<int>(0, (s, b) => s + numOf((b as Map)['q']).toInt()),
        'open': false,
      });
    }
    n.set({
      'editId': r['id'],
      if (r['gift'] == true) 'gift': true,
      'stmt': r['stmt'] == true,
      'useEntry': r['useEntry'] == true,
      'cash': r['cash'] == true,
      'supplier': r['supplier'] ?? '',
      'no': r['no'] ?? '',
      'date': r['date'] ?? todayIso(),
      'returnAmt': r['returnAmt'] == 0 || r['returnAmt'] == null ? '' : r['returnAmt'],
      'paid': r['paid'] == 0 || r['paid'] == null ? '' : r['paid'],
      'notes': r['notes'] ?? '',
      'updStock': true,
      'items': items,
    });
  }

  /// إلغاء وارد: ينقص الكميات المضافة (حركة `pu:<id>:cancel`) ويلغي مبلغه من المستحقات.
  Future<void> cancelPurchase(Map<String, dynamic> r) async {
    final data = ref.read(purchProvider).value;
    final cat = ref.read(catalogProvider).value;
    if (data == null || cat == null) return;
    final ok = await showDiwanConfirm(context,
        title: 'إلغاء الوارد؟', message: 'ستُنقص الكميات المضافة من المخزن ويُلغى مبلغها من المستحقات.', confirmLabel: 'نعم، إلغاء', cancelLabel: 'رجوع', danger: true);
    if (!ok) return;
    try {
      await DiwanBusy.instance.run(() => ref.read(catalogProvider.notifier).sync());
    } catch (_) {}
    final res = jsonDecode(cat.engine.m3Go('puCancel', '${r['id']}', jsonEncode(_ctx(data, answers: {'إلغاء الوارد؟': true})))) as Map<String, dynamic>;
    if (res['rec'] == null) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الإلغاء', '${res['err']}'.isEmpty ? 'لم يتم الإلغاء.' : '${res['err']}');
      return;
    }
    await _apply(res, oldRec: r);
  }

  /// تسديد دفعة لوارد واحد.
  Future<void> pay(Map<String, dynamic> r, num amount) async {
    final data = ref.read(purchProvider).value;
    final cat = ref.read(catalogProvider).value;
    if (data == null || cat == null || !(amount > 0)) return;
    final res = jsonDecode(cat.engine.m3Go('puPay', '${r['id']}', jsonEncode(_ctx(data, input: '$amount')))) as Map<String, dynamic>;
    if (res['rec'] == null) return;
    await _apply(res, oldRec: r);
  }

  /// تسديد لمذخر: يوزَّع على الفواتير الأقدم أولاً.
  Future<void> paySupplier(String name, num amount) async {
    final data = ref.read(purchProvider).value;
    final cat = ref.read(catalogProvider).value;
    if (data == null || cat == null || !(amount > 0)) return;
    final res = jsonDecode(cat.engine.m3Go('puPaySupplier', name, jsonEncode(_ctx(data, input: '$amount')))) as Map<String, dynamic>;
    if (((res['recs'] as List?) ?? const []).isEmpty) return;
    await _apply(res);
  }

  /// حذف نهائي لوارد ملغى (نسخة في السلة ثم حذف).
  Future<void> deletePermanently(Map<String, dynamic> r) async {
    if (r['cancelled'] != true) return;
    final ok = await showDiwanConfirm(context,
        title: 'حذف الوارد نهائياً؟',
        message: 'سيُحذف الوارد ${r['no']} من السحابة ولا يمكن استرجاعه من البرنامج (تبقى نسخة في سلة المحذوفات).\nلا يتأثر المخزون ولا مستحقات المذاخر لأنه ملغى أصلاً.',
        confirmLabel: 'حذف نهائي',
        cancelLabel: 'رجوع',
        danger: true);
    if (!ok) return;
    final rest = ref.read(restProvider);
    try {
      await DiwanBusy.instance.run(() async {
        final copy = {...Map<String, dynamic>.from(r), 'kind': 'purchase', 'deletedAt': DateTime.now().toUtc().toIso8601String()}..remove('_su');
        try {
          await rest.commit([FsWrite.create('pharmacy_trash/purchase_${r['id']}', copy, serverTime: const ['_su'])]);
        } on FirestoreWriteError catch (e) {
          if (!e.alreadyExists) rethrow;
        }
        await rest.commit([FsWrite.remove('pharmacy_purchases/${r['id']}')]);
      });
      await ref.read(purchProvider.notifier).removeLocal('${r['id']}');
    } catch (e) {
      if (context.mounted) await _alert('تعذّر الحذف', 'لم يُحذف الوارد. تحقق من الاتصال وأعد المحاولة.');
    }
  }

  /// إضافة/تعديل مذخر (الاسم والهاتف والإغلاق). إعادة التسمية تنعكس على الواردات السابقة كالويب.
  Future<void> saveSupplier({required Map<String, dynamic>? old, required String name, required String phone, required bool closed}) async {
    final data = ref.read(purchProvider).value;
    if (data == null) return;
    final rest = ref.read(restProvider);
    final id = (old?['id'] as String?) ?? 's${DateTime.now().millisecondsSinceEpoch}';
    final u = DateTime.now().toUtc().toIso8601String();
    final rec = {'id': id, 'name': name, 'phone': phone, 'closed': closed, '_u': u};
    final writes = <FsWrite>[FsWrite.merge('pharmacy_suppliers/$id', set: rec, serverTime: const ['_su'], mustExist: false)];
    final oldName = '${old?['name'] ?? ''}';
    final renamed = oldName.isNotEmpty && keyOf(oldName) != keyOf(name);
    final touched = <Map<String, dynamic>>[];
    if (renamed) {
      for (final r in data.purchases) {
        if (keyOf(r['supplier']) == keyOf(oldName)) {
          touched.add({...r, 'supplier': name, '_u': u});
          writes.add(FsWrite.merge('pharmacy_purchases/${r['id']}', set: {'supplier': name, '_u': u}, serverTime: const ['_su'], mustExist: false));
        }
      }
    }
    try {
      await DiwanBusy.instance.run(() async {
        for (var i = 0; i < writes.length; i += 400) {
          await rest.commit(writes.sublist(i, i + 400 > writes.length ? writes.length : i + 400));
        }
      });
    } catch (e) {
      if (context.mounted) await _alert('تعذّر الحفظ', 'لم يُحفظ المذخر. تحقق من الاتصال وأعد المحاولة.');
      return;
    }
    await ref.read(purchProvider.notifier).putLocal(recs: touched, supplier: rec);
  }
}

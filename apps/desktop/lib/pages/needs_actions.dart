import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'purch_data.dart';

/// حالة النواقص والطلبات الصادرة: محفوظة على هذا الجهاز فقط (كما في الويب: localStorage)، بمفاتيح الويب نفسها.
final needsLsProvider = StateProvider<Map<String, String>?>((ref) => null);

/// مبيعات الفترة اللازمة لمعدل البيع (فواتير صادرة بالحقول الضرورية فقط). from = أقدم تاريخ محمّل.
final needsBillsProvider = StateProvider<({String from, String day, List<Map<String, dynamic>> bills})?>((ref) => null);

const _lsKv = 'needsLs';

/// عمليات صفحة النواقص فوق جسر الويب `_m7.js`: كل الاقتراحات والحسابات من needs.js وsmartpo.js نفسهما.
class NeedsActions {
  NeedsActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;
  PurchData? get _data => ref.read(purchProvider).value;

  static Future<void> loadLocal(WidgetRef ref) async {
    if (ref.read(needsLsProvider) != null) return;
    final raw = await ref.read(dbProvider).getKv(_lsKv);
    ref.read(needsLsProvider.notifier).state = raw == null ? <String, String>{} : (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
  }

  String _ctx({Map<String, bool> answers = const {}, bool deny = false, bool withBills = true}) {
    final d = _data!;
    final b = ref.read(needsBillsProvider);
    return jsonEncode({
      'puAll': d.purchases,
      'suppliers': d.suppliers,
      'ledger': const [],
      'answers': answers,
      'deny': deny,
      'ls': ref.read(needsLsProvider) ?? const {},
      if (withBills && b != null) 'bills': b.bills,
      if (withBills && b != null) 'billsReady': b.day == todayStr() && b.from.isNotEmpty,
    });
  }

  static String todayStr() => DateTime.now().toIso8601String().substring(0, 10);

  Map<String, dynamic>? list(Map<String, dynamic> q) {
    if (_eng == null || _data == null) return null;
    return jsonDecode(_eng!.m4Call('__m7List', [_ctx(), jsonEncode(q)])) as Map<String, dynamic>;
  }

  List<Map<String, dynamic>> search(String q) {
    if (_eng == null || _data == null) return const [];
    return [for (final r in jsonDecode(_eng!.m4Call('__m7Search', [_ctx(withBills: false), q])) as List) Map<String, dynamic>.from(r as Map)];
  }

  String orderText(String id) => _eng == null || _data == null ? '' : _eng!.m4Call('__m7Text', [id, _ctx(withBills: false)]);
  String supplierPhone(String sup) => _eng == null || _data == null ? '' : _eng!.m4Call('__m7Phone', [sup, _ctx(withBills: false)]);

  /// ينفّذ عملية تعدّل الحالة المحلية فقط (لا كتابة سحابية) ويحفظ الناتج. يمرّر أسئلة التأكيد إلى نوافذ التطبيق.
  Future<bool> _mut(String fn, List<dynamic> args, {Map<String, bool> pre = const {}, bool direct = false}) async {
    if (_eng == null || _data == null) return false;
    final answers = <String, bool>{...pre};
    Map<String, dynamic> res = {};
    for (var round = 0; round < 4; round++) {
      final a = [fn, jsonEncode(args), _ctx(answers: answers)];
      res = jsonDecode(_eng!.m4Call(direct ? '__m7D' : '__m7Go', a, wait: true)) as Map<String, dynamic>;
      if ('${res['err']}'.isNotEmpty) {
        if (context.mounted) await showDiwanConfirm(context, title: 'تعذّرت العملية', message: '${res['err']}', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
        return false;
      }
      final pending = [for (final a in (res['asks'] as List? ?? const [])) if (answers['${(a as Map)['title']}'] != true) a];
      if (pending.isEmpty) break;
      for (final a in pending) {
        if (!context.mounted) return false;
        final t = '${a['title']}';
        final ok = await showDiwanConfirm(context, title: t, message: '${a['text'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), ' ').trim(), confirmLabel: t.contains('استلام') ? 'تم الاستلام' : 'نعم', cancelLabel: 'رجوع', danger: t.contains('حذف') || t.contains('إزالة'));
        if (!ok) return false;
        answers[t] = true;
      }
    }
    final ls = (res['ls'] as Map?)?.map((k, v) => MapEntry('$k', '$v'));
    if (ls != null) {
      ref.read(needsLsProvider.notifier).state = ls;
      await ref.read(dbProvider).setKv(_lsKv, jsonEncode(ls));
    }
    return true;
  }

  Future<bool> setQty(Object id, int v) => _mut('__m7Qty', [id, '$v'], direct: true);
  Future<bool> addPick(Object id) => _mut('__m7AddPick', [id], direct: true);
  Future<bool> counted(bool on) => _mut('__m7Counted', [on], direct: true);
  Future<bool> spo(String k, Object v) => _mut('__m7Spo', [k, v], direct: true);
  Future<bool> supSet(Object id, String sup) => _mut('__m7SupSet', [id, sup], direct: true);
  Future<bool> issue(List<Object> ids, String sup, String note) => _mut('__m7Issue', [jsonEncode(ids), sup, note], direct: true);
  Future<bool> addCustom(String name) => _mut('ndAddCustom', [name]);
  Future<bool> remove(Object id) => _mut('ndRemove', [id]);
  Future<bool> unmine(Object id) => _mut('ndUnmine', [id]);
  Future<bool> keep(Object id) => _mut('ndKeep', [id]);
  Future<bool> receive(String id) => _mut('ndReceive', [id]);
  Future<bool> reopen(String id) => _mut('ndReopen', [id]);
  Future<bool> deleteOrder(String id) => _mut('ndDelOrder', [id]);

  /// يُستدعى بعد حفظ وارد: يوزّع الكميات الواصلة على أقدم الطلبات المفتوحة (استلام جزئي أو كامل).
  Future<void> afterPurchase(Map<String, dynamic> rec) async {
    await loadLocal(ref);
    if ((ref.read(needsLsProvider) ?? const {})['diwanNeedOrders'] == null) return;
    await _mut('__m7After', [jsonEncode(rec)], direct: true);
  }

  /// يحمّل فواتير الفترة اللازمة (مرة باليوم) لحساب معدل البيع. من = اليوم − أبعد نافذة (أسابيع القياس أو الركود).
  Future<void> loadSales(Map<String, dynamic> cfg, {bool force = false}) async {
    final days = [(cfg['weeks'] as num? ?? 12).toInt() * 7, if (cfg['deadOn'] != false) (cfg['dead'] as num? ?? 90).toInt(), 30].reduce((a, b) => a > b ? a : b);
    final from = DateTime.now().subtract(Duration(days: days)).toIso8601String().substring(0, 10);
    final cur = ref.read(needsBillsProvider);
    if (!force && cur != null && cur.day == todayStr() && cur.from.compareTo(from) <= 0) return;
    await DiwanBusy.instance.run(() async {
      final docs = await ref.read(restProvider).queryDocs('pharmacy_invoices', gteField: 'date', gteValue: from, limit: 30000);
      final bills = [
        for (final b in docs)
          {
            'issued': b['issued'],
            'cancelled': b['cancelled'],
            'date': b['date'],
            'items': [for (final it in (b['items'] as List? ?? const [])) {'pid': (it as Map)['pid'], 'qty': it['qty'], 'unit': it['unit']}],
          }
      ];
      ref.read(needsBillsProvider.notifier).state = (from: from, day: todayStr(), bills: bills);
    });
  }
}

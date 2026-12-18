import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'purch_data.dart';

/// عمليات سجل الأدوية ونموذج المادة والأقسام فوق جسر الويب `_m9.js`: الحفظ والأرشفة والضم والحذف هي دوال الويب نفسها؛
/// هنا العرض وتنفيذ ما التقطه الجسر على السحابة ثم مزامنة القاعدة المحلية.
class RegistryActions {
  RegistryActions(this.ref, this.context);
  final WidgetRef ref;
  final BuildContext context;

  UserProfile? get _user => ref.read(sessionProvider).value;
  PurchData? get _pd => ref.read(purchProvider).value;
  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;
  bool get ready => _eng != null && _pd != null && _user != null;

  String _ctx({Map<String, bool> answers = const {}, Object? val, String? name}) {
    final d = _pd!, u = _user!;
    return jsonEncode({
      'm9': 1,
      'role': u.isOwner ? 'owner' : 'staff',
      'perms': u.perms,
      'uname': u.displayName,
      'puAll': d.purchases,
      'suppliers': d.suppliers,
      'ledger': d.ledger,
      'answers': answers,
      'val': val,
      'name': name,
    });
  }

  dynamic _call(String fn, List<String> args) => jsonDecode(_eng!.m4Call(fn, args));

  Map<String, dynamic>? list(Map<String, dynamic> q) => !ready ? null : _call('__m9List', [_ctx(), jsonEncode(q)]) as Map<String, dynamic>;
  Map<String, dynamic>? form(int id) => !ready ? null : _call('__m9Form', ['$id']) as Map<String, dynamic>;
  Map<String, dynamic>? price(String mode, num cost, num markup, int sc, num price) => !ready ? null : _call('__m9Price', [mode, '$cost', '$markup', '$sc', '$price']) as Map<String, dynamic>;
  String partSize(String meta, int sc) => !ready || sc < 2 ? '' : _eng!.m4Call('__m9Part', [meta, '$sc']);
  Map<String, dynamic>? byBarcode(String code) => !ready ? null : _call('__m9ByBarcode', [code]) as Map<String, dynamic>?;

  Future<void> _alert(String t, String m) => showDiwanConfirm(context, title: t, message: m, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');

  Future<bool> save(Map<String, dynamic> draft) => _run('__m9Save', [jsonEncode(draft)]);
  Future<bool> act(Map<String, dynamic> a, {Object? val, Map<String, bool> pre = const {}}) => _run('__m9Act', [jsonEncode(a)], val: val, pre: pre);
  Future<bool> taxonomy(Map<String, dynamic> a, {String? name}) => _run('__m9Tax', [jsonEncode(a)], name: name);

  /// ينفّذ عملية جسر ثم يكتب دفعاتها بالترتيب. يعيد true عند النجاح.
  Future<bool> _run(String fn, List<String> args, {Object? val, String? name, Map<String, bool> pre = const {}}) async {
    if (!ready) return false;
    final answers = <String, bool>{...pre};
    Map<String, dynamic> res = {};
    for (var round = 0;; round++) {
      res = jsonDecode(_eng!.m4Call(fn, [...args, _ctx(answers: answers, val: val, name: name)], wait: true)) as Map<String, dynamic>;
      if ('${res['err']}'.isNotEmpty) {
        await ref.read(catalogProvider.notifier).reload();
        if (context.mounted) await _alert('تعذّرت العملية', '${res['err']}');
        return false;
      }
      final pending = [for (final a in (res['asks'] as List? ?? const [])) if (answers['${(a as Map)['title']}'] != true) a];
      if (pending.isEmpty || round >= 4) break;
      // العملية التي تسأل لم تُنفَّذ بعد: نعرض السؤال ثم نعيدها بالجواب على نسخة سليمة من المواد
      for (final a in pending) {
        if (!context.mounted) return false;
        final t = '${a['title']}';
        final del = t.contains('حذف');
        final ok = await showDiwanConfirm(context, title: t, message: '${a['text'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), ' ').trim(), confirmLabel: del ? 'حذف' : 'متابعة', cancelLabel: 'رجوع', danger: del);
        if (!ok) {
          await ref.read(catalogProvider.notifier).reload();
          return false;
        }
        answers[t] = true;
      }
      await ref.read(catalogProvider.notifier).reload();
    }
    final batches = [for (final b in (res['batches'] as List? ?? const [])) Map<String, dynamic>.from(b as Map)];
    // ما أنشأه الضم من سجلات وارد وأحداث دفتر مرتبطة بالمادة الباقية
    final recs = (res['recs'] as List?) ?? const [];
    final evs = (res['evs'] as List?) ?? const [];
    if (batches.isEmpty) {
      final w = '${res['warn']}';
      if (w.isNotEmpty && context.mounted) await _alert('تنبيه', w);
      await ref.read(catalogProvider.notifier).reload();
      return false;
    }
    final svc = PurchaseService(ref.read(restProvider), _user!);
    try {
      await DiwanBusy.instance.run(() async {
        final stockIds = (await ref.read(dbProvider).readColl(SyncService.stock)).keys.toSet();
        final docs = <dynamic>[];
        for (final b in batches) {
          if (b['entries'] != null) {
            await svc.apply({'entries': b['entries'], 'op': b['op']}, stockIds: stockIds);
          } else {
            docs.addAll(b['docs'] as List);
          }
        }
        // السجلات قبل الحذف حتى لا يبقى سجل مرتبطاً بمادة محذوفة
        if (recs.isNotEmpty || evs.isNotEmpty) await svc.apply({'recs': recs, 'evs': evs}, stockIds: stockIds);
        if (docs.isNotEmpty) await svc.apply({'docs': docs}, stockIds: stockIds);
        await ref.read(catalogProvider.notifier).sync();
        if (recs.isNotEmpty || evs.isNotEmpty) await ref.read(purchProvider.notifier).sync();
      });
    } on PurchaseException catch (e) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحفظ', e.message);
      return false;
    } catch (_) {
      await ref.read(catalogProvider.notifier).reload();
      if (context.mounted) await _alert('تعذّر الحفظ', 'حدث خطأ غير متوقع. تحقق من المادة ثم أعد المحاولة.');
      return false;
    }
    return true;
  }
}

// The incoming «الفواتير» tab's writes: a saved list's number, statement,
// return amount, deletion and one list's payment. The manager only, with the
// write switch on, online only; decided on the server's copy (core/list_edits.dart).
import 'dart:async';
import 'dart:math';

import '../core/js.dart';
import '../core/ledger.dart' show ledgerPath;
import '../core/ledger_pay.dart';
import '../core/list_edits.dart';
import '../core/list_stock.dart';
import '../core/purchases.dart';
import '../core/list_pay.dart';
import '../data/list_pay.dart';
import '../data/remote_source.dart';
import 'app_state.dart';
import 'selling.dart';

extension ListEdits on AppState {
  /// Why the manager cannot change lists from here, or null.
  String? get listEditBlocked {
    final r = role;
    if (r == null || !r.owner) return 'تعديل القوائم للمدير فقط';
    if (!outbox.sellingEnabled) return 'الكتابة متوقفة. فعّلها من الإعدادات.';
    return null;
  }

  // as the web's toISOString: milliseconds, three digits
  String _at() => DateTime.fromMillisecondsSinceEpoch(outbox.serverNow.millisecondsSinceEpoch, isUtc: true).toIso8601String();

  /// Runs [plan] on [id]'s list. Null when written, else why not.
  Future<String?> _change(String id, ListPlan plan, {List<String> more = const []}) async {
    final why = listEditBlocked;
    if (why != null) return why;
    try {
      await cloud.commitListChange(role!, id, [listPath(id), ...more], plan).timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
    } on ListRefused catch (e) {
      return e.message;
    } on RemoteError catch (e) {
      return e.isPermission ? 'رفض الخادم الحفظ.' : 'تعذّر الحفظ. تحقّق من الاتصال وأعد المحاولة.';
    } catch (_) {
      return 'تعذّر الحفظ';
    }
    unawaited(purchases.refresh(soon: true));
    return null;
  }

  /// puSeqEdit / lgToggleStmt.
  Future<String?> listEdit(String id, Json fields) => _change(id, planListFields(id, fields, _at()));

  /// «سجل الطلبيات»: a ledger event's mark, the order of the lines, a month
  /// closed (core/ledger.dart). Null when written, else why not.
  Future<String?> ledgerChange(List<String> reads, ListPlan plan) async {
    final why = listEditBlocked;
    if (why != null) return why;
    try {
      await cloud.commitListChange(role!, '', reads, plan).timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
    } on StateError {
      return 'السجل غير موجود. حدّث الصفحة.';
    } on ListRefused catch (e) {
      return e.message;
    } on RemoteError catch (e) {
      return e.isPermission ? 'رفض الخادم الحفظ.' : 'تعذّر الحفظ. تحقّق من الاتصال وأعد المحاولة.';
    } catch (_) {
      return 'تعذّر الحفظ';
    }
    unawaited(purchases.refresh(soon: true));
    return null;
  }

  String get ledgerNow => _at();

  /// lgDelRet with «إعادة الكميات إلى المخزن»: the items back, then the return
  /// deleted, in one go; the items read again after.
  Future<String?> retDeleteStock(Json e) async {
    final why = listEditBlocked;
    if (why != null) return why;
    final pids = {for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) intOf(l['pid'])}..remove(0);
    if (pids.any(outbox.hasOpForItem)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final id = jsStr(e['id']);
    final out = await ledgerChange(retStockReads(e, retDelMoveKey(id)), planRetDeleteStock(id, upd: _at(), mt: outbox.serverNow.millisecondsSinceEpoch, actor: actor()));
    await outbox.rereadPaths({for (final pid in pids) ...['pharmacy_products/$pid', 'pharmacy_stock/$pid', 'pharmacy_cost/$pid']});
    return out;
  }

  /// lgrSave: the new return, with its stock out when [deduct], and the
  /// supplier added when new; the items read again after.
  Future<String?> retCreate(Json ev, List<RetLine> lines, {required bool deduct}) async {
    final why = listEditBlocked;
    if (why != null) return why;
    final pids = {for (final l in lines) l.pid}..remove(0);
    if (deduct && pids.any(outbox.hasOpForItem)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final d = purchases.data;
    // the suppliers' own records only, as puSuppliers
    final known = d != null && d.suppliers.any((x) => puKey(x['name']) == puKey(ev['supplier']));
    final now = outbox.serverNow;
    // puUpsertSupplier: 's' + Date.now() + 0..98
    final supplierId = known ? null : 's${now.millisecondsSinceEpoch}${Random().nextInt(99)}';
    final out = await ledgerChange(retCreateReads(jsStr(ev['id']), lines, supplierId: supplierId), planRetCreate(ev, lines, deduct: deduct, supplierId: supplierId, upd: _at(), mt: now.millisecondsSinceEpoch, actor: actor()));
    if (deduct) await outbox.rereadPaths({for (final pid in pids) ...['pharmacy_products/$pid', 'pharmacy_stock/$pid', 'pharmacy_cost/$pid']});
    return out;
  }

  /// puUpsertSupplier: a new supplier's id when [name] is not one of the records.
  String? _newSupplierId(Object? name) {
    final d = purchases.data;
    if (str(name).trim().isEmpty || (d != null && d.suppliers.any((x) => puKey(x['name']) == puKey(name)))) return null;
    return 's${outbox.serverNow.millisecondsSinceEpoch}${Random().nextInt(99)}';
  }

  /// lgPayForm without a record: a receipt ('recv') or a payment ('pay') with [id], fixed for the form.
  Future<String?> payNew(String kind, String id, Json fields) {
    final now = _at(), t = today;
    final sid = kind == 'pay' ? _newSupplierId(fields['supplier']) : null;
    return ledgerChange([ledgerPath(id), if (sid != null) 'pharmacy_suppliers/$sid'], planPayNew(kind, id, fields, now: now, today: _isoDay(t), supplierId: sid));
  }

  /// lgPayForm(kind, ev).
  Future<String?> payEdit(String id, Json fields) {
    final now = _at(), t = today;
    final sid = fields.containsKey('supplier') ? _newSupplierId(fields['supplier']) : null;
    return ledgerChange([ledgerPath(id), if (sid != null) 'pharmacy_suppliers/$sid'], planPayEdit(id, fields, now: now, today: _isoDay(t), supplierId: sid));
  }

  /// lgPayDel.
  Future<String?> payDelete(String id) => ledgerChange([ledgerPath(id)], planPayDelete(id, now: _at(), by: actorEmail));

  static String _isoDay(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// lgId: 'lg' + Date.now() + 0..998, fixed for one window (two taps write it once).
  String newLgId() => 'lg${outbox.serverNow.millisecondsSinceEpoch}${Random().nextInt(999)}';

  /// Who deletes, as the web's actorName(): the account's email.
  String get actorEmail => actor().email.isEmpty ? 'غير معروف' : actor().email;

  /// puSetReturn.
  Future<String?> listSetReturn(String id, double amount) {
    final r = purchases.data?.list(id);
    final linked = r == null ? 0.0 : purchases.data!.linked(r);
    return _change(id, planListReturn(id, amount, linked, _at()));
  }

  /// puDeletePermanently.
  Future<String?> listDelete(String id) => _change(id, planListDelete(id, at: _at(), by: actor().by, trash: true));

  /// puPay: one list, as «تسديد» pays (list_pay.dart). Null: nothing sent.
  Future<ListSent?> payOneList(Json r, double amount) async {
    if (listPay.blocked != null || listPay.pending != null) return null;
    final pay = buildListPay(pid: newPayPid(outbox.serverNow), today: today, supplier: str(r['supplier']), shares: [(id: jsStr(r['id']), no: str(r['no']), amount: amount)]);
    return listPay.send(pay);
  }

  /// Runs a plan that also changes the stock of [r]'s items, then reads
  /// those items again. Null when written, else why not.
  Future<String?> _stockChange(Json r, String key, ListPlan plan) async {
    final why = listEditBlocked;
    if (why != null) return why;
    final pids = {for (final l in puLines(r)) intOf(l['pid'])}..remove(0);
    if (pids.any(outbox.hasOpForItem)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final id = jsStr(r['id']);
    final reads = listStockReads(r, key);
    final out = await _change(id, plan, more: reads.where((x) => x != listPath(id)).toList());
    await outbox.rereadPaths({for (final pid in pids) ...['pharmacy_products/$pid', 'pharmacy_stock/$pid', 'pharmacy_cost/$pid']});
    return out;
  }

  /// puCancel: the stock back as it was before the list, the list cancelled.
  Future<String?> listCancel(String id) {
    final r = purchases.data?.list(id);
    if (r == null) return Future.value('القائمة غير موجودة. حدّث الصفحة.');
    final now = outbox.serverNow;
    return _stockChange(r, cancelMoveKey(id), planListCancel(id, others: purchases.data!.purchases, today: '${today.year}-${'${today.month}'.padLeft(2, '0')}-${'${today.day}'.padLeft(2, '0')}', ts: _at(), mt: now.millisecondsSinceEpoch, actor: actor()));
  }

  /// puApplyLines: the picked lines that were left out go in the stock.
  Future<String?> listApply(String id, List<int> lines) {
    final r = purchases.data?.list(id);
    if (r == null) return Future.value('القائمة غير موجودة. حدّث الصفحة.');
    final now = outbox.serverNow;
    return _stockChange(r, applyMoveKey(id, lines), planListApply(id, lines, ts: _at(), mt: now.millisecondsSinceEpoch, actor: actor()));
  }
}

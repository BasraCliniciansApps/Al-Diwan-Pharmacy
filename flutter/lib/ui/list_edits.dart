// The incoming «الفواتير» tab's writes: a saved list's number, statement,
// return amount, deletion and one list's payment. The manager only, with the
// write switch on, online only; decided on the server's copy (core/list_edits.dart).
import 'dart:async';
import 'dart:math';

import '../core/backfill.dart';
import '../core/js.dart';
import '../core/ledger.dart' show ledgerPath;
import '../core/ledger_bonus.dart';
import '../core/ledger_pay.dart';
import '../core/ledger_sum.dart' show planFinField;
import '../core/ledger_unify.dart';
import '../core/ledger_xfer.dart';
import '../core/list_edits.dart';
import '../core/list_stock.dart';
import '../core/purchases.dart';
import '../core/suppliers.dart';
import '../core/list_pay.dart';
import '../data/cloud_writer.dart' show backfillChange, bonusChange, impMapChange, supplierChange, unifyChange, xferChange;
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

  /// The lists, suppliers and ledger read whole again: what «المذاخر» writes is
  /// decided on these, never on an older copy. False when the read failed.
  Future<bool> freshPurchases() async {
    await purchases.refresh(full: true);
    final p = purchases;
    // with no connection the copy is used: the queue sends only if the server
    // still holds the same
    return p.data != null && !p.denied && !p.loading;
  }

  /// A new supplier's id, made once a form so a second «حفظ» writes the same one.
  String newSupplierId() => 's${outbox.serverNow.millisecondsSinceEpoch}${Random().nextInt(99)}';

  /// puEditSupplier's save, and its close: [s] with an empty id gets one; a
  /// name other than [old] is carried to [listIds].
  Future<String?> supplierSave(Supplier s, {String old = '', List<String> listIds = const []}) async {
    final why = listEditBlocked;
    if (why != null) return why;
    final id = s.id.isNotEmpty ? s.id : newSupplierId();
    final renamed = old.isNotEmpty && puKey(old) != puKey(s.name);
    final ids = renamed ? listIds : const <String>[];
    try {
      await cloud
          .commitListChange(role!, supplierChange, ['pharmacy_suppliers/$id', for (final l in ids) listPath(l)], planSupplierSave((id: id, name: s.name, phone: s.phone, closed: s.closed), old: old, listIds: ids, at: _at()))
          .timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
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

  /// «استيراد فاتورة المذخر»'s memory (impui.js saveMap): [changes] to the
  /// memory of [supplier] (a key's entry, or null: forgotten), on the server's
  /// copy; a supplier not yet saved is made, as puUpsertSupplier does. Null
  /// when written, else why not (the web ignores a failure: so may the caller).
  Future<String?> impMapSave(String supplier, Map<String, Json?> changes) async {
    final why = listEditBlocked;
    if (why != null) return why;
    final name = supplier.trim();
    if (name.isEmpty || changes.isEmpty) return null;
    final rec = purchases.data?.suppliers.where((x) => puKey(x['name']) == puKey(name)).firstOrNull;
    // a record under an id of another shape is never written over, nor doubled
    if (rec != null && !RegExp(r'^s\d{10,20}$').hasMatch(jsStr(rec['id']))) return 'تعذّر الحفظ';
    final id = rec != null ? jsStr(rec['id']) : newSupplierId();
    try {
      await cloud
          .commitListChange(role!, impMapChange, ['pharmacy_suppliers/$id'], planImpMapSave(id, name, changes))
          .timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
    } on RemoteError catch (e) {
      return e.isPermission ? 'رفض الخادم الحفظ.' : 'تعذّر الحفظ. تحقّق من الاتصال وأعد المحاولة.';
    } catch (_) {
      return 'تعذّر الحفظ';
    }
    unawaited(purchases.refresh(soon: true));
    return null;
  }

  /// puBackfill's save, 15 items at a time. Null when all is written, else why
  /// not; [done] counts the items of the parts that went in.
  Future<String?> backfillSave(List<Backfill> plan, {void Function(int)? done}) async {
    final why = listEditBlocked;
    if (why != null) return why;
    if (plan.any((b) => outbox.hasOpForItem(b.pid))) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final mt = outbox.serverNow.millisecondsSinceEpoch;
    var n = 0;
    try {
      for (var i = 0; i < plan.length; i += 15) {
        final part = plan.skip(i).take(15).toList();
        await cloud
            .commitListChange(role!, backfillChange, backfillReads(part), planBackfill(part, mt: mt, mtSet: plan.length <= 25))
            .timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
        done?.call(n += part.length);
      }
    } on RemoteError catch (e) {
      return e.isPermission ? 'رفض الخادم الحفظ.' : 'تعذّر الحفظ. تحقّق من الاتصال وأعد المحاولة.';
    } catch (_) {
      return 'تعذّر الحفظ';
    } finally {
      unawaited(purchases.refresh(soon: true));
    }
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
  /// lgFinSaveField: one setting of «الملخص المالي».
  Future<String?> finSave(int year, String k, Object? v) => ledgerChange([ledgerPath('finset')], planFinField(year, k, v, now: _at()));
  Future<String?> payDelete(String id) => ledgerChange([ledgerPath(id)], planPayDelete(id, now: _at(), by: actorEmail));

  /// lgBonusLine: the line's whole sale value ([sale]), or, for a list of
  /// bonus only that was imported, the line taken out (the list deleted with
  /// its last line); the stock is never touched. [pid], [bonus]: the line as
  /// shown, so a list changed meanwhile is not.
  Future<String?> bonusLine(String rid, int li, {required int pid, required int bonus, double? sale}) => _bonusChange([listPath(rid)], (docs) {
        final r = docs[listPath(rid)];
        if (r == null || truthy(r['cancelled'])) throw ListRefused('القائمة غير موجودة. حدّث الصفحة.');
        final lines = puLines(r);
        if (li >= lines.length || intOf(lines[li]['pid']) != pid || intOf(lines[li]['bonus']) != bonus) throw ListRefused('تغيّرت القائمة. حدّث الصفحة وأعد المحاولة.');
        if (sale == null && !bonusOnlyImported(r)) throw ListRefused('لا يُحذف إلا سطر من وارد بونص مستورد.');
        final ch = bonusLineChange(r, li, sale: sale)!;
        return [
          if (ch.empty) {'m': 'delete', 'path': listPath(rid), 'data': <String, dynamic>{}} else {'m': 'update', 'path': listPath(rid), 'data': {'items': ch.items, '_u': _at()}},
        ];
      });

  /// unApply: [sel]'s lines, returns and imported bonus take [to]'s name and
  /// link, 20 documents a save as the web's (each decided on the server's
  /// copy). How many lists changed, the lines kept (already put in the stock
  /// of another item), and why it stopped, if it did.
  Future<({String? why, int lists, int skipped, String name})> unifyApply(List<UnGroup> sel, int pid) async {
    var lists = 0, skipped = 0, name = '';
    final why = listEditBlocked;
    final d = purchases.data;
    if (why != null || d == null) return (why: why ?? 'لم تكتمل المزامنة بعد', lists: 0, skipped: 0, name: '');
    final keys = {for (final g in sel) g.key}, names = {for (final g in sel) for (final n in g.names.keys) unNorm(n)};
    final ids = {for (final p in products) jsStr(p['id'])};
    final reads = unifyReads(d, sel, pid);
    String? stop;
    for (var i = 0; i < reads.docs.length; i += 20) {
      UnOutcome? out;
      Json? item;
      try {
        await cloud.commitListChange(role!, unifyChange, [...reads.items, ...reads.docs.skip(i).take(20)], (docs) {
          item = docs['pharmacy_products/$pid'];
          out = planUnify(docs, keys: keys, names: names, pid: pid, isItem: (p) => ids.contains(jsStr(p)), upd: _at());
          return out!.writes;
        }).timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
      } on StateError {
        stop = 'المادة غير موجودة. حدّث الصفحة.';
      } on RemoteError catch (e) {
        stop = e.isPermission ? 'رفض الخادم الحفظ.' : 'تعذّر الحفظ. تحقّق من الاتصال وأعد المحاولة.';
      } catch (_) {
        stop = 'تعذّر التوحيد';
      }
      if (stop != null) break;
      lists += out?.lists ?? 0;
      skipped += out?.skipped ?? 0;
      name = str(item?['name']);
    }
    unawaited(purchases.refresh(soon: true));
    return (why: stop, lists: lists, skipped: skipped, name: name);
  }

  Future<String?> _xferChange(List<String> reads, ListPlan plan) async {
    final why = listEditBlocked;
    if (why != null) return why;
    try {
      await cloud.commitListChange(role!, xferChange, reads, plan).timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
    } on StateError {
      return 'تعذّر الحفظ. أعد المحاولة.';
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

  /// lgAddPharmacy.
  Future<String?> pharmAdd(String name) {
    final id = newLgId();
    return _xferChange([ledgerPath(id)], planPharmAdd(id, name, now: _at()));
  }

  /// lgXpayForm: [fields] pharmacy, dir, amount, date, note.
  Future<String?> xpayNew(String id, Json fields) => _xferChange([ledgerPath(id)], planXpayNew(id, fields, now: _at()));

  /// lgxSave_ for a transfer: the event, its stock moved when [touch]; the items read again after.
  Future<String?> xferCreate(Json ev, List<XLine> lines, {required bool touch}) async {
    final pids = {for (final l in lines) l.pid}..remove(0);
    if (touch && pids.any(outbox.hasOpForItem)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final id = jsStr(ev['id']);
    final out = await _xferChange(xferReads(id, touch ? pids : const [], moveKey: xferMoveKey(id)), planXferCreate(ev, lines, touch: touch, upd: _at(), mt: outbox.serverNow.millisecondsSinceEpoch, actor: actor()));
    if (touch) await outbox.rereadPaths({for (final pid in pids) ...['pharmacy_products/$pid', 'pharmacy_stock/$pid', 'pharmacy_cost/$pid']});
    return out;
  }

  /// lgxSave_ with editId: an item written off edited, its stock left alone.
  Future<String?> expEdit(Json ev) => _xferChange([ledgerPath(jsStr(ev['id']))], planExpEdit(ev, upd: _at()));

  /// lgDelEvent: [reverse] «عكس أثره على المخزن».
  Future<String?> xferDelete(Json e, {required bool reverse}) async {
    final id = jsStr(e['id']);
    final pids = {for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) intOf(l['pid'])}..remove(0);
    if (reverse && pids.any(outbox.hasOpForItem)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final out = await _xferChange(xferReads(id, reverse ? pids : const [], moveKey: xferDelMoveKey(id)), planXferDelete(id, reverse: reverse, upd: _at(), mt: outbox.serverNow.millisecondsSinceEpoch, actor: actor()));
    if (reverse) await outbox.rereadPaths({for (final pid in pids) ...['pharmacy_products/$pid', 'pharmacy_stock/$pid', 'pharmacy_cost/$pid']});
    return out;
  }

  Future<String?> _bonusChange(List<String> reads, ListPlan plan) async {
    final why = listEditBlocked;
    if (why != null) return why;
    try {
      await cloud.commitListChange(role!, bonusChange, reads, plan).timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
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

  /// lgBreqAdd: a new gift ([was] null) or [was] edited; [pid] the stock item
  /// of its name (0 for none). What [was] had put in the stock goes back
  /// first (one save), then the new quantity goes in (another), as the web's;
  /// the stock read again after.
  Future<String?> breqSave(String id, Json fields, {required int pid, Json? was}) async {
    final old = was != null && truthy(was['applied']) ? intOf(was['pid']) : 0;
    final pids = {pid, old}..remove(0);
    if (pids.any(outbox.hasOpForItem)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final gen = was == null ? 0 : intOf(was['gen']);
    String? out;
    if (old > 0) {
      out = await _bonusChange(breqReads(id, [old], gen: gen), planBreqSave(id, fields, pid: pid, editing: true, gen: gen, back: true, upd: _at(), mt: outbox.serverNow.millisecondsSinceEpoch, actor: actor()));
    }
    if (out == null) {
      out = await _bonusChange(breqReads(id, [pid], gen: gen), planBreqSave(id, fields, pid: pid, editing: was != null, gen: gen, upd: _at(), mt: outbox.serverNow.millisecondsSinceEpoch, actor: actor()));
      if (out != null && old > 0) out = 'أُرجعت كمية البونص السابقة من المخزن، ولم تُضف الكمية الجديدة: $out';
    }
    if (pids.isNotEmpty) await outbox.rereadPaths({for (final p in pids) ...['pharmacy_products/$p', 'pharmacy_stock/$p', 'pharmacy_cost/$p']});
    return out;
  }

  /// lgBreqDel: what it put in the stock taken out, then marked deleted.
  Future<String?> breqDelete(Json e) async {
    final pid = truthy(e['applied']) ? intOf(e['pid']) : 0;
    if (pid > 0 && outbox.hasOpForItem(pid)) return 'لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها ثم أعد المحاولة.';
    final id = jsStr(e['id']);
    final out = await _bonusChange(breqReads(id, [pid], gen: intOf(e['gen'])), planBreqDelete(id, upd: _at(), mt: outbox.serverNow.millisecondsSinceEpoch, actor: actor()));
    if (pid > 0) await outbox.rereadPaths({'pharmacy_products/$pid', 'pharmacy_stock/$pid', 'pharmacy_cost/$pid'});
    return out;
  }

  /// lgBreqDelImported: [ids] deleted twenty at a time; how many went, or why not.
  Future<(int, String?)> breqDeleteImported(List<String> ids) async {
    var n = 0;
    for (var i = 0; i < ids.length; i += 20) {
      final part = ids.skip(i).take(20).toList();
      final why = await _bonusChange([for (final id in part) ledgerPath(id)], planBreqDeleteImported(part));
      if (why != null) return (n, why);
      n += part.length;
    }
    return (n, null);
  }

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
    if (listPay.queue.waiting.any((w) => puKey((w['pay'] as Map)['supplier']) == puKey(r['supplier']))) return null;
    if (listPay.blocked != null || listPay.pending != null || listPay.sending) return null;
    final pay = buildListPay(pid: newPayPid(outbox.serverNow), today: today, supplier: str(r['supplier']), shares: [(id: jsStr(r['id']), no: str(r['no']), amount: amount)]);
    return _paid(await listPay.send(pay));
  }

  /// Once a payment is answered, the lists are read again here, whether or not
  /// the screen that sent it is still open, so no old owed amount stays on view.
  ListSent _paid(ListSent sent) {
    unawaited(busy(() => purchases.refresh(soon: true)));
    return sent;
  }

  /// puPaySupplier: [amount] over the supplier's lists that still owe, the
  /// oldest first (list_pay.dart). Null: nothing sent.
  Future<ListSent?> paySupplierLists(String name, double amount) async {
    final d = purchases.data;
    if (d == null || listPay.blocked != null || listPay.pending != null || listPay.sending) return null;
    if (listPay.queue.waiting.any((w) => puKey((w['pay'] as Map)['supplier']) == puKey(name))) return null;
    final shares = spreadPayment(d, owingLists(d, puKey(name)).take(maxPayLists).toList(), amount);
    if (shares.isEmpty) return null;
    return _paid(await listPay.send(buildListPay(pid: newPayPid(outbox.serverNow), today: today, supplier: name, shares: shares)));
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

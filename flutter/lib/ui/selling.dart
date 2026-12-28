// Selling, as the screens see it: the switch, issuing, cancelling.
import '../core/customers.dart';
import '../core/js.dart';
import '../core/merge.dart';
import '../core/sale/bill.dart';
import '../core/sale/cart.dart';
import '../core/sale/writes.dart';
import '../data/invoice_delete.dart';
import '../data/shared_edits.dart';
import '../data/shared_edits.dart';
import '../data/cloud_writer.dart';
import '../data/outbox.dart';
import '../data/remote_source.dart';
import 'app_state.dart';

/// A refusal to show to the user.
class Refused implements Exception {
  Refused(this.message);
  final String message;
  String get title => 'لم تصدر الفاتورة';
  @override
  String toString() => message;
}

/// The request was sent and no answer came: it may or may not have happened.
class Unconfirmed extends Refused {
  Unconfirmed(super.message);
}

/// The sale is stored but the server refused it: it waits in «الصادرة».
class SaleNotSynced extends Refused {
  SaleNotSynced() : super('رفض الخادم هذه الفاتورة، وهي محفوظة في «الصادرة» ضمن ما لم يتزامن. عالجها من هناك ولا تُدخلها من جديد.');
  @override
  String get title => 'لم تتزامن الفاتورة';
}

/// An edit of an issued invoice that was not made.
class NotEdited extends Refused {
  NotEdited(super.message);
  @override
  String get title => 'لم يُحفظ التعديل';
}

const editUnconfirmed = 'يجري التأكد من تعديل هذه الفاتورة. انتظر قليلاً.';

const incompleteHistory = 'لم يكتمل تحميل الفواتير، فالأرصدة قد تكون ناقصة';

/// Which invoices of a payment were recorded and which were not.
String paymentReport(OutboxOp o) {
  final lines = <String>[];
  for (var i = 0; i < o.chunks.length; i++) {
    final no = str(o.chunks[i]['no']);
    final amount = fmtNum(num0((o.chunks[i]['pay'] as Map)['amount']));
    final reason = o.bad[i];
    lines.add(o.done.contains(i)
        ? 'سُجّلت $amount د.ع على الفاتورة $no'
        : switch (reason) {
            null => 'بانتظار الإرسال: $amount د.ع على الفاتورة $no',
            'cancelled' => 'لم تُسجَّل الدفعة لأن الفاتورة $no أُلغيت. راجِع المبلغ المستلم مع الزبون. ($amount د.ع)',
            'missing' => 'لم تُسجَّل الدفعة لأن الفاتورة $no لم تعد موجودة. راجِع المبلغ المستلم مع الزبون. ($amount د.ع)',
            'permission-denied' => 'لا تملك صلاحية تسجيل الدفعة على السحابة. يلزم أن يسجّلها المدير. ($amount د.ع، الفاتورة $no)',
            _ => 'رفض الخادم تسجيل $amount د.ع على الفاتورة $no ($reason)',
          });
  }
  return lines.join('\n');
}

extension Selling on AppState {
  bool get canSell => role?.canSell ?? false;
  bool get sellingOn => outbox.sellingEnabled;

  bool get canPay => isOwner || can('customers');

  /// Why a payment cannot be recorded now (null: it can).
  String? get payBlock {
    if (!canPay) return 'لا تملك صلاحية تسجيل الدفعات';
    if (!sellingOn) return 'البيع غير مفعّل على هذا الهاتف';
    if (!invoices.complete) return incompleteHistory;
    return null;
  }

  /// Records the confirmed [parts] of one payment and says what happened.
  Future<({bool failed, String message})> pay(String customer, List<PayPart> parts, {Duration wait = const Duration(seconds: 6)}) async {
    final block = payBlock;
    if (block != null) throw Refused(block);
    final r = role!;
    if (parts.any((p) => outbox.editPending(str(p.invoice['id'])))) throw Refused(editUnconfirmed);
    final OutboxOp op;
    try {
      op = await outbox.enqueuePayment(user: r.uid, customer: customer, parts: [
        for (final p in parts)
          (
            inv: str(p.invoice['id']),
            no: str(p.invoice['no']),
            pay: newPay(pid: newPid(), now: today, amount: p.take, by: r.name.isNotEmpty ? r.name : (r.owner ? 'المدير' : ''), byUid: r.uid),
          )
      ]);
    } on SellingDisabled catch (e) {
      throw Refused('$e');
    }
    await outbox.settle(op, wait);
    if (op.failed) return (failed: true, message: paymentReport(op));
    final waiting = outbox.ops.any((o) => o.seq == op.seq);
    final behind = saleWait([for (final p in parts) str(p.invoice['id'])]);
    return (failed: false, message: !waiting ? 'تم تسجيل الدفعة' : (behind == null ? 'حُفظت على الهاتف وستُرسل عند توفر الاتصال' : 'حُفظت على الهاتف. $behind'));
  }

  /// The catalogue and stock a new sale or cancel is written from: unsent
  /// operations counted, refused ones not.
  ({Json? Function(int id) product, Json? Function(int id) rawStock}) writeBase() {
    final pub = outbox.overlay(engine.pub, 'pharmacy_products', failed: false);
    final stock = outbox.overlay(engine.stock, 'pharmacy_stock', failed: false);
    Json? product(int id) {
      final p = pub['$id'];
      return p == null || !engine.ready ? null : mergeProduct(p, stock['$id'], engine.cost['$id']);
    }

    return (product: product, rawStock: (id) => stock['$id']);
  }

  SaleEnv saleEnv([Json? Function(int id)? from]) => SaleEnv(
        product: from ?? (id) => product('$id'),
        today: today,
        dispName: (p, part) => forms.dispName(p, part: part),
        owner: isOwner,
        perms: {
          for (final e in (role?.perms ?? const <String, bool>{}).entries)
            if (e.value) e.key
        },
        setupMode: engine.setupMode,
        lowAt: sgAlert,
        sgOn: sgOn,
        ownOver: sgOwnOver,
      );

  Actor actor() {
    final r = role!;
    return Actor(uid: r.uid, owner: r.owner, name: r.name, email: auth.email ?? '', perms: saleEnv().perms);
  }

  /// The manager's switch. Turning it on needs a working connection.
  Future<void> setSelling(bool on) async {
    if (!isOwner) throw Refused('هذا الإعداد للمدير فقط');
    if (on) {
      try {
        await remote.getDoc('pharmacy', 'metadata').timeout(const Duration(seconds: 8));
      } catch (_) {
        throw Refused('تفعيل البيع يحتاج اتصالاً بالإنترنت');
      }
    }
    await outbox.setSelling(on);
  }

  /// Stores the sale on the phone and sends it. Returns the invoice as stored.
  Future<Json> issue(Bill bill) async {
    if (!canSell) throw Refused('لا تملك صلاحية البيع');
    if (!ready) throw Refused('لم تكتمل المزامنة بعد');
    if (issuing) throw Refused('يجري إصدار فاتورة الآن');
    if (bill.isEmpty) throw Refused('أضف مادة أولاً');
    final r = role!;
    issuing = true;
    try {
      final op = await outbox.enqueueSale(
        user: r.uid,
        userCode: Outbox.userCode(owner: r.owner, ord: r.ord, uid: r.uid),
        build: (invId, no) {
          final base = writeBase();
          return buildSale(bill: bill, env: saleEnv(base.product), actor: actor(), rawStock: base.rawStock, invId: invId, no: no, now: outbox.serverNow);
        },
      );
      // stored: the same bill can never be issued again, whatever happens next
      billStored(bill);
      // the new quantities show at once, before the next sale can be started
      refresh();
      await outbox.settle(op);
      if (op.failed) throw SaleNotSynced();
      return op.invoice;
    } on SaleBlocked catch (e) {
      throw Refused(e.message);
    } on SellingDisabled catch (e) {
      throw Refused('$e');
    } finally {
      issuing = false;
    }
  }

  /// Cancels an issued invoice. Needs the server: the fresh invoice decides.
  Future<String> cancelInvoice(String invId) async {
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    // before the first sync the phone does not know the stock it would restore
    if (!ready) throw Refused('لم تكتمل المزامنة بعد');
    final held = cancelBlock(invId);
    if (held != null) throw Refused(held);
    Future<Json?> server(String c, String id) => remote.getDoc(c, id).timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout'));
    final Json inv;
    try {
      final fresh = await server('pharmacy_invoices', invId);
      if (fresh == null || fresh['deleted'] == true) {
        await invoices.adopt(invId, null);
        throw Refused('هذه الفاتورة محذوفة');
      }
      inv = {...fresh, 'id': invId}..remove('_su');
      final me = role;
      if (me == null || !(me.owner || (me.can('cancelOwn') && inv['byUid'] == me.uid))) throw Refused('لا تملك صلاحية إلغاء هذه الفاتورة');
      if (inv['cancelled'] == true) {
        await invoices.adopt(invId, inv);
        throw Refused('الفاتورة ملغاة مسبقاً، وقد أُرجعت كمياتها');
      }
      if (await server('pharmacy_moves', '$invId:cancel') != null || await server('pharmacy_moves', '$invId:cancel#0') != null) {
        throw Refused('أُرجعت كميات هذه الفاتورة مسبقاً');
      }
      // restore onto what the server holds now
      final docs = <String, Json?>{};
      for (final l in (inv['deductedLines'] is List ? inv['deductedLines'] as List : const [])) {
        if (l is! Map) continue;
        final path = 'pharmacy_stock/${intOf(l['pid'])}';
        if (!docs.containsKey(path)) docs[path] = await server('pharmacy_stock', '${intOf(l['pid'])}');
      }
      if (inv['deducted'] == true && docs.values.any((d) => d == null)) throw Refused('مادة من هذه الفاتورة لم تعد موجودة في المخزن، فلا يمكن إلغاؤها من هنا');
      await engine.adopt(docs);
      refresh();
    } on RemoteError {
      throw Refused('الإلغاء يحتاج اتصالاً بالإنترنت');
    }
    try {
      final op = await outbox.enqueueCancel(
        user: role!.uid,
        invId: invId,
        before: inv,
        build: () {
          final base = writeBase();
          return buildCancel(invoice: inv, product: base.product, actor: actor(), rawStock: base.rawStock, now: outbox.serverNow);
        },
      );
      // the debt and the invoice follow at once, whichever screen asked
      await invoices.reload();
      refresh();
      await outbox.settle(op, const Duration(seconds: 4));
      if (op.failed) return 'رفض الخادم الإلغاء، ولم تُلغَ الفاتورة';
      return outbox.hasOpFor(invId) ? 'سُجّل الإلغاء على الهاتف وينتظر الإرسال' : 'أُلغيت الفاتورة';
    } on SaleBlocked catch (e) {
      throw Refused(e.message);
    } on SellingDisabled catch (e) {
      throw Refused('$e');
    } on StateError {
      // something was queued on it while the server was being asked
      throw Refused(cancelBlock(invId) ?? 'لهذه الفاتورة عملية لم تُرسل بعد. انتظر إرسالها أولاً.');
    }
  }

  /// invoice.js deleteInvoicePermanently: a cancelled invoice only.
  Future<void> deleteInvoice(Json inv) async {
    final id = str(inv['id']);
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    final held = cancelBlock(id);
    if (held != null) throw Refused(held);
    // «نسخة في سلة المحذوفات»: the web keeps one on the device whoever deletes;
    // the cloud trash takes it only from the manager or «stockEdit»
    await _keepInTrash(inv);
    try {
      await deleteCancelledInvoice(writer: cloud, enabled: () => sellingOn, by: role!, invoice: inv, now: outbox.serverNow, actor: actor().by).timeout(const Duration(seconds: 12), onTimeout: () => throw RemoteError('timeout'));
    } on RemoteError catch (e) {
      if (e.code == 'permission-denied') throw Refused('لا تملك صلاحية حذف هذه الفاتورة على السحابة.');
      if (e.code == 'refused') throw Refused('تغيّرت الفاتورة على السحابة، فلم تُحذف.');
      unawaited(invoices.reload().then((_) => invoices.refresh()).catchError((Object _) {}));
      throw Unconfirmed('لم يصل ردّ السحابة، وقد تكون الفاتورة حُذفت أو لم تُحذف. تأكد من الاتصال وراجع القائمة قبل إعادة المحاولة.');
    } on StateError {
      throw Refused('لا تملك صلاحية حذف هذه الفاتورة. راجع المدير.');
    }
    await invoices.adopt(id, null);
    refresh();
  }

  /// The invoice settings of every phone (identity texts, expiry line, count at
  /// first sale).
  Future<void> saveSetting(String field, Json changes) async {
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    try {
      final out = await saveShared(writer: cloud, enabled: () => sellingOn, by: role!, field: field, changes: changes).timeout(const Duration(seconds: 17), onTimeout: () => throw RemoteError('timeout'));
      await engine.adoptSetting(field, out);
    } on RemoteError catch (e) {
      throw Refused(e.code == 'permission-denied' ? 'لا تملك صلاحية تغيير هذا الإعداد على السحابة.' : 'لم يُحفظ: تغيير الإعداد يحتاج اتصالاً بالإنترنت.');
    } on ArgumentError {
      throw Refused('لم يُحفظ: يغيّر الإعدادات المدير فقط، والنص 300 حرف على الأكثر.');
    }
  }

  Future<void> setNoRound(int pid, bool on) async {
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    try {
      await saveNoRound(writer: cloud, enabled: () => sellingOn, by: role!, pid: pid, on: on, now: outbox.serverNow).timeout(const Duration(seconds: 17), onTimeout: () => throw RemoteError('timeout'));
      final doc = await remote.getDoc('pharmacy_products', '$pid').timeout(const Duration(seconds: 12));
      await engine.adopt({'pharmacy_products/$pid': doc});
    } on RemoteError catch (e) {
      throw Refused(e.code == 'permission-denied' ? 'لا تملك صلاحية تغيير المادة على السحابة.' : 'لم يُحفظ: يحتاج اتصالاً بالإنترنت.');
    } on ArgumentError {
      throw Refused('يغيّرها المدير فقط.');
    }
    refresh();
  }

  Future<void> _keepInTrash(Json inv) async {
    final id = 'invoice_${str(inv['id'])}';
    var list = <Object?>[];
    try {
      list = jsonDecode(await db.getDevice('trash') ?? '[]') as List;
    } catch (_) {}
    final entry = {'id': id, 'kind': 'invoice', 'data': inv, 'deletedAt': outbox.serverNow.toUtc().toIso8601String(), 'deletedBy': actor().by};
    await db.setDevice('trash', jsonEncode([entry, for (final x in list) if (x is Map && x['id'] != id) x].take(1000).toList()));
  }

  /// The invoice settings of every phone (identity texts, expiry line, count at
  /// first sale).
  Future<void> saveSetting(String field, Json changes) async {
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    try {
      final out = await saveShared(writer: cloud, enabled: () => sellingOn, by: role!, field: field, changes: changes).timeout(const Duration(seconds: 17), onTimeout: () => throw RemoteError('timeout'));
      await engine.adoptSetting(field, out);
    } on RemoteError catch (e) {
      if (e.code == 'permission-denied') throw Refused('لا تملك صلاحية تغيير هذا الإعداد على السحابة.');
      throw Unconfirmed('لم يصل ردّ السحابة، وقد يكون الإعداد حُفظ أو لم يُحفظ. تأكد من الاتصال ثم راجعه.');
    } on ArgumentError {
      throw Refused('لم يُحفظ: يغيّر الإعدادات المدير فقط، والنص 300 حرف على الأكثر.');
    }
  }

  Future<void> setNoRound(int pid, bool on) async {
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    try {
      await saveNoRound(writer: cloud, enabled: () => sellingOn, by: role!, pid: pid, on: on, now: outbox.serverNow).timeout(const Duration(seconds: 17), onTimeout: () => throw RemoteError('timeout'));
      final doc = await remote.getDoc('pharmacy_products', '$pid').timeout(const Duration(seconds: 12));
      await engine.adopt({'pharmacy_products/$pid': doc});
    } on RemoteError catch (e) {
      if (e.code == 'permission-denied') throw Refused('لا تملك صلاحية تغيير المادة على السحابة.');
      throw Unconfirmed('لم يصل ردّ السحابة. تأكد من الاتصال ثم راجع القائمة.');
    } on ArgumentError {
      throw Refused('يغيّرها المدير فقط.');
    }
    refresh();
  }

  /// Why this invoice cannot be cancelled yet (null: nothing is waiting on it).
  String? cancelBlock(String invId) {
    if (!outbox.hasOpFor(invId)) return null;
    if (outbox.editPending(invId)) return editUnconfirmed;
    return outbox.ops.any((o) => o.isPayment && o.touches(invId)) ? 'على الفاتورة دفعة لم تُرسل أو رُفضت. عالجها أولاً.' : 'لهذه الفاتورة عملية لم تُرسل بعد. انتظر إرسالها أولاً.';
  }

  /// Whether this account may edit [inv] at all.
  bool mayEdit(Map inv) {
    final me = role;
    return me != null && sellingOn && inv['issued'] == true && inv['cancelled'] != true && inv['deleted'] != true && (me.owner || (canSell && inv['byUid'] == me.uid));
  }

  /// Why this invoice cannot be edited now (null: it can).
  String? editBlock(String invId, Set<int> items) {
    if (!sellingOn) return 'البيع غير مفعّل على هذا الهاتف';
    if (!ready) return 'لم تكتمل المزامنة بعد';
    final held = cancelBlock(invId);
    if (held != null) return held;
    return items.any(outbox.hasOpForItem) ? 'لمادة من هذه الفاتورة عملية لم تُرسل بعد. انتظر إرسالها أولاً.' : null;
  }

  Future<Json?> _server(String c, String id) => remote.getDoc(c, id).timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout'));

  /// The invoice as the server holds it, to edit: its items and their stock
  /// are read too. Needs a connection.
  Future<Json> openEdit(String invId) async {
    final cached = invoiceView.where((i) => i['id'] == invId).firstOrNull;
    final block = editBlock(invId, cached == null ? {} : editItemIds(cached));
    if (block != null) throw NotEdited(block);
    try {
      final fresh = await _server('pharmacy_invoices', invId);
      if (fresh == null || fresh['deleted'] == true) {
        await invoices.adopt(invId, null);
        throw NotEdited('هذه الفاتورة محذوفة');
      }
      final inv = <String, dynamic>{...fresh, 'id': invId}..remove('_su');
      await invoices.adopt(invId, inv);
      if (inv['cancelled'] == true) throw NotEdited('الفاتورة ملغاة');
      if (!mayEdit(inv)) throw NotEdited('لا تملك صلاحية تعديل هذه الفاتورة');
      final items = editItemIds(inv);
      final again = editBlock(invId, items);
      if (again != null) throw NotEdited(again);
      final docs = <String, Json?>{};
      for (final id in items) {
        docs['pharmacy_products/$id'] = await _server('pharmacy_products', '$id');
        docs['pharmacy_stock/$id'] = await _server('pharmacy_stock', '$id');
      }
      await engine.adopt(docs);
      refresh();
      return inv;
    } on RemoteError {
      throw NotEdited('التعديل يحتاج اتصالاً بالإنترنت');
    }
  }

  /// The fields an item edit would change, from what the phone holds: the
  /// refusals and the new total before asking. The transaction works it out
  /// again from the server.
  Json previewEdit(Json opened, Bill bill) {
    final base = writeBase();
    try {
      return buildItemEdit(invoice: opened, bill: bill, env: saleEnv(base.product), actor: actor(), rawStock: base.rawStock, now: outbox.serverNow).change;
    } on SaleBlocked catch (e) {
      throw NotEdited(e.message);
    }
  }

  /// The server's invoice must still be the one the screen opened on.
  Json _unchanged(Json opened, Json? server) {
    if (server == null) throw SaleBlocked('هذه الفاتورة محذوفة');
    if (!sameInvoice(opened, server)) throw SaleBlocked(invoiceChanged);
    if (!mayEdit(server)) throw SaleBlocked('لا تملك صلاحية تعديل هذه الفاتورة');
    return {...server, 'id': opened['id']};
  }

  /// «تعديل الفاتورة». True: saved. False: no answer came; it is looked up
  /// later and the user is told if it was not saved.
  Future<bool> saveItemEdit(Json opened, Bill bill) {
    final invId = str(opened['id']);
    final items = editItemIds(opened, bill);
    final now = outbox.serverNow;
    final who = actor();
    return _edit(opened, items, now, editKey(invId, now), [
      'pharmacy_invoices/$invId',
      for (final id in items) ...['pharmacy_products/$id', 'pharmacy_stock/$id'],
    ], (docs) {
      Json? product(int id) {
        final pub = docs['pharmacy_products/$id'];
        return pub == null ? null : mergeProduct(pub, docs['pharmacy_stock/$id'], engine.cost['$id']);
      }

      final invoice = _unchanged(opened, docs['pharmacy_invoices/$invId']);
      return buildItemEdit(invoice: invoice, bill: bill, env: saleEnv(product), actor: who, rawStock: (id) => docs['pharmacy_stock/$id'], now: now).writes;
    });
  }

  /// «تعديل بيانات الفاتورة»: the invoice alone, no stock.
  Future<bool> saveDataEdit(Json opened, DataForm form) async {
    final invId = str(opened['id']);
    final now = outbox.serverNow;
    try {
      buildDataEdit(invoice: opened, form: form, env: saleEnv(), now: now);
    } on SaleBlocked catch (e) {
      throw NotEdited(e.message);
    }
    return _edit(opened, editItemIds(opened), now, null, ['pharmacy_invoices/$invId'], (docs) {
      final invoice = _unchanged(opened, docs['pharmacy_invoices/$invId']);
      return [dataEditWrite(invId, buildDataEdit(invoice: invoice, form: form, env: saleEnv(), now: now))];
    });
  }

  Future<bool> _edit(Json opened, Set<int> items, DateTime now, String? move, List<String> reads, EditPlan plan) async {
    final invId = str(opened['id']);
    final block = editBlock(invId, items);
    if (block != null) throw NotEdited(block);
    if (!mayEdit(opened)) throw NotEdited('لا تملك صلاحية تعديل هذه الفاتورة');
    final stamp = editStamp(now);
    try {
      return await outbox.edit(
        user: role!.uid,
        invId: invId,
        no: str(opened['no']),
        move: move,
        editedAt: stamp,
        items: items,
        reads: reads,
        // an earlier attempt of the same transaction may have been applied
        plan: (docs) => docs['pharmacy_invoices/$invId']?['editedAt'] == stamp ? const [] : plan(docs),
      );
    } on SaleBlocked catch (e) {
      throw NotEdited(e.message);
    } on SellingDisabled catch (e) {
      throw NotEdited('$e');
    } on RemoteError catch (e) {
      throw NotEdited(e.isPermission ? 'رفض الخادم التعديل: لا تملك الصلاحية' : 'رفض الخادم التعديل، فلم يُحفظ. أعد فتح الفاتورة وحاول من جديد.');
    } on StateError {
      throw NotEdited(editBlock(invId, items) ?? 'لهذه الفاتورة عملية لم تُرسل بعد.');
    } finally {
      await invoices.reload();
      refresh();
    }
  }

  /// Why a payment on [invIds] is waiting behind its own sale (null: it is not).
  String? saleWait(Iterable<String> invIds) {
    for (final o in outbox.ops) {
      if (o.kind != 'sale' || !invIds.contains(o.inv)) continue;
      if (o.failed) return 'رفض الخادم فاتورة البيع ${o.no} نفسها، فالدفعة تنتظر معالجتها في «الصادرة».';
      if (o.uid != role?.uid) return 'فاتورة البيع ${o.no} لم تصل بعد وأصدرها مستخدم آخر: تُرسل الدفعة بعد دخوله على هذا الهاتف.';
      return 'تُرسل الدفعة بعد وصول فاتورة البيع ${o.no} نفسها إلى السحابة.';
    }
    return null;
  }
}

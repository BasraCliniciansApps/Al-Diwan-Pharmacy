// Selling, as the screens see it: the switch, issuing, cancelling.
import '../core/customers.dart';
import '../core/js.dart';
import '../core/merge.dart';
import '../core/sale/bill.dart';
import '../core/sale/cart.dart';
import '../core/sale/writes.dart';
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

/// The sale is stored but the server refused it: it waits in «الصادرة».
class SaleNotSynced extends Refused {
  SaleNotSynced() : super('رفض الخادم هذه الفاتورة، وهي محفوظة في «الصادرة» ضمن ما لم يتزامن. عالجها من هناك ولا تُدخلها من جديد.');
  @override
  String get title => 'لم تتزامن الفاتورة';
}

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

  /// Why this invoice cannot be cancelled yet (null: nothing is waiting on it).
  String? cancelBlock(String invId) {
    if (!outbox.hasOpFor(invId)) return null;
    return outbox.ops.any((o) => o.isPayment && o.touches(invId)) ? 'على الفاتورة دفعة لم تُرسل أو رُفضت. عالجها أولاً.' : 'لهذه الفاتورة عملية لم تُرسل بعد. انتظر إرسالها أولاً.';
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

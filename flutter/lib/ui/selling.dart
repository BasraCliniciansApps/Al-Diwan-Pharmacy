// Selling, as the screens see it: the switch, issuing, cancelling.
import '../core/js.dart';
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
  @override
  String toString() => message;
}

extension Selling on AppState {
  bool get canSell => role?.canSell ?? false;
  bool get sellingOn => outbox.sellingEnabled;

  SaleEnv saleEnv() => SaleEnv(
        product: (id) => product('$id'),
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
    final r = role!;
    try {
      final op = await outbox.enqueueSale(
        user: r.uid,
        userCode: Outbox.userCode(owner: r.owner, ord: r.ord, uid: r.uid),
        build: (invId, no) => buildSale(bill: bill, env: saleEnv(), actor: actor(), rawStock: rawStock, invId: invId, no: no, now: outbox.serverNow),
      );
      // the new quantities show at once, before the next sale can be started
      refresh();
      await outbox.settle(op);
      return op.invoice;
    } on SaleBlocked catch (e) {
      throw Refused(e.message);
    } on SellingDisabled catch (e) {
      throw Refused('$e');
    }
  }

  /// Cancels an issued invoice. Needs the server: the fresh invoice decides.
  Future<String> cancelInvoice(String invId) async {
    if (!sellingOn) throw Refused('البيع غير مفعّل على هذا الهاتف');
    if (outbox.hasOpFor(invId)) throw Refused('لهذه الفاتورة عملية لم تُرسل بعد. انتظر إرسالها أولاً.');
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
      await engine.adopt(docs);
      refresh();
    } on RemoteError {
      throw Refused('الإلغاء يحتاج اتصالاً بالإنترنت');
    }
    try {
      final op = await outbox.enqueueCancel(
        user: role!.uid,
        invId: invId,
        build: () => buildCancel(invoice: inv, product: (id) => product('$id'), actor: actor(), rawStock: rawStock, now: outbox.serverNow),
      );
      refresh();
      await outbox.settle(op, const Duration(seconds: 4));
      return op.failed ? 'تعذّر إرسال الإلغاء' : 'أُلغيت الفاتورة';
    } on SellingDisabled catch (e) {
      throw Refused('$e');
    }
  }
}

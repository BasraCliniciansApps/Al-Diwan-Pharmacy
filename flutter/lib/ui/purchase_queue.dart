// A new or edited purchase list saved with no connection: the plan is made again
// when it goes up, from what the server holds then.
import '../core/js.dart';
import '../core/purchase_entry.dart';
import '../core/purchases.dart';
import '../core/sale/writes.dart' show Actor;
import '../core/stock_edit.dart' show canonJson;
import '../data/outbox.dart' show PurchaseBuild;
import '../data/remote_source.dart';
import 'app_state.dart';

extension PurchaseQueue on AppState {
  Future<PurchaseBuild> purchasePlanOf(Json intent) async {
    await purchases.refresh(soon: true);
    final d = purchases.data;
    if (d == null || purchases.offline || purchases.failed) throw RemoteError('unavailable');
    final draft = (intent['draft'] as Map).cast<String, dynamic>();
    final id = purchaseId(draft), editId = str(draft['editId']);
    final editing = editId.isEmpty ? null : d.list(id);
    if (editId.isNotEmpty && (editing == null || canonJson(editing) != intent['basis'])) throw EntryBlocked('تغيّرت القائمة في السحابة قبل رفع تعديلك. راجعها ثم أعد التعديل.');
    final month = str(intent['month']);
    final closedOk = [for (final m in intent['closedOk'] as List) str(m)];
    for (final m in [month, if (editing != null) puMonthOf({...editing, 'useEntry': draft['useEntry']})]) {
      if (d.closed.contains(m) && !closedOk.contains(m)) throw EntryBlocked('أُغلق الشهر ${m.substring(5)}/${m.substring(0, 4)} قبل رفع القائمة.');
    }
    final supplier = str(draft['supplier']).trim();
    final supplierId = d.suppliers.any((x) => puKey(x['name']) == puKey(supplier)) ? null : str(intent['newSupplierId']);
    final seq = editing == null
        ? nextSeq(d, month)
        : d.purchases.where((r) => jsStr(r['id']) != id && !puIsBonusOnly(r) && !truthy(r['cash']) && puMonthOf(r) == month).fold(0, (a, r) => intOf(r['seq']) > a ? intOf(r['seq']) : a) + 1;
    final oldPids = [for (final x in intent['oldPids'] as List) intOf(x)];
    final a = (intent['actor'] as Map).cast<String, dynamic>();
    final actor = Actor(uid: str(a['uid']), owner: a['owner'] == true, name: str(a['name']), email: str(a['email']), perms: {for (final p in a['perms'] as List) str(p)});
    final f = forms;
    return (
      reads: entryReads(draft, supplierId: supplierId, oldPids: oldPids),
      plan: (Map<String, Json?> docs) => buildPurchase(
          draft: draft,
          docs: docs,
          keepOrReplace: {for (final e in (intent['prices'] as Map).entries) intOf(e.key): str(e.value)},
          seq: seq,
          supplierId: supplierId,
          createdTs: str(intent['createdTs']),
          mt: intOf(intent['mt']),
          actor: actor,
          dispName: (p) => f.dispName(p),
          dispPart: (p) => f.dispName(p, part: true),
          noExpiry: [for (final x in intent['noExpiry'] as List) intOf(x)],
          today: str(intent['today'])),
    );
  }
}

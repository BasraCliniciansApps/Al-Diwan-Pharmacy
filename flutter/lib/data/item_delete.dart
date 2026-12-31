// «حذف الصنف» (data.js deleteItem): the item goes to «سلة المحذوفات» (its whole
// record, as moveToTrash keeps it), one log line (logAction 'delete'), and its
// documents are deleted with the tombstone susync.js adds. Behind the write
// switch, and only with a connection.
import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';

/// The trash copy and the log line of [product] (the item as merged from its
/// documents), and the log line's id. [actor] is the account's email, as the
/// web's actorName.
({Json entry, Json log, String logId}) itemDeletePlan({required Json product, required DateTime now, required String actor}) {
  final pid = intOf(product['id']);
  final at = '${now.toUtc().toIso8601String().substring(0, 23)}Z';
  final name = str(product['name']);
  return (
    entry: {'id': pid, 'product': product, 'deletedAt': at, 'deletedBy': actor},
    log: {'at': at, 'by': actor, 'action': 'delete', 'productId': pid, 'name': name.length > 120 ? name.substring(0, 120) : name, 'changes': <Object>[]},
    logId: 'ld_${pid}_${now.millisecondsSinceEpoch}',
  );
}

Future<void> deleteItemForGood({required CloudWriter writer, required bool Function() enabled, required Role by, required Json product, required DateTime now, required String actor}) async {
  if (!enabled()) throw StateError('writing is off');
  final p = itemDeletePlan(product: product, now: now, actor: actor);
  final pid = intOf(product['id']);
  checkItemDelete(by, pid, p.entry, p.log, p.logId, cost: false);
  await writer.commitItemDelete(by, pid, p.entry, p.log, p.logId);
}

// «حذف نهائي» of a cancelled invoice (invoice.js deleteInvoicePermanently): a
// copy in the trash, then the mark that hides it on every device. Behind the
// write switch, and only with a connection.
import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';

Future<void> deleteCancelledInvoice({required CloudWriter writer, required bool Function() enabled, required Role by, required Json invoice, required DateTime now, required String actor}) async {
  if (!enabled()) throw StateError('writing is off');
  checkInvoiceDelete(by, invoice);
  final at = '${now.toUtc().toIso8601String().substring(0, 23)}Z';
  await writer.commitInvoiceDelete(by, str(invoice['id']), {'deleted': true, 'deletedAt': at, 'deletedBy': actor, '_u': at});
}

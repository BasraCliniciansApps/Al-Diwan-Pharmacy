// «المصروفات»: one record of pharmacy_expenses added, changed or marked
// deleted. Manager only, behind the write switch, and only with a connection:
// nothing is queued.
import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';

/// False: nothing was written (a new id already there, or a record that was
/// deleted on another device).
Future<bool> saveExpense({required CloudWriter writer, required bool Function() enabled, required Role by, required Json expense}) {
  if (!enabled()) throw StateError('writing is off');
  checkExpense(by, expense);
  return writer.commitExpense(by, expense);
}

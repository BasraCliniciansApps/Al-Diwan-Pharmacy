// The invoice settings shared by every phone, and the items left out of «تسوية
// السعر». Manager only, behind the write switch, and only with a connection:
// nothing is queued.
import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';

Future<Json> saveShared({required CloudWriter writer, required bool Function() enabled, required Role by, required String field, required Json changes}) {
  if (!enabled()) throw StateError('writing is off');
  checkShared(by, field, changes);
  return writer.commitShared(by, field, changes);
}

Future<void> saveNoRound({required CloudWriter writer, required bool Function() enabled, required Role by, required int pid, required bool on, required DateTime now}) {
  if (!enabled()) throw StateError('writing is off');
  checkNoRound(by, pid);
  return writer.commitNoRound(by, pid, on, now.millisecondsSinceEpoch);
}

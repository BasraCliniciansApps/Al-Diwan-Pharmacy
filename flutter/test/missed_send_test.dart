// A «لم تجد المادة؟» kept with no connection goes up by itself.
import 'package:diwan_next/core/missed.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/missed.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('kept with no connection, then sent once with no new request', () async {
    final server = FakeRemote();
    final writer = FakeWriter(server)..mode = Mode.offline;
    final db = await tempDb();
    final missed = MissedRequests(db: db, writer: writer, role: () => Role.owner('u'), enabled: () => true, retryDelay: const Duration(milliseconds: 50));
    final rec = buildMissed(id: 'fm12345678', pid: null, item: 'x', alt: 'none', reason: '', qty: 1, rx: false, doctor: '', customer: '', phone: '', date: '2027-01-01', now: DateTime.utc(2027), by: 'u');
    expect(await missed.put(rec), isFalse);
    expect(missed.waiting, hasLength(1));
    writer.mode = Mode.ok;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(missed.waiting, isEmpty);
    expect(server.col('pharmacy_missed').keys, ['fm12345678']);
    missed.close();
    await db.close();
  });
}

// The no-write guard itself: it must fail when a second writing route is planted.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// [before]: planted in the writer just above that text instead of at the end.
Future<int> guard(Map<String, String> plant, {({String marker, String text})? before}) async {
  final dir = await Directory.systemTemp.createTemp('guard');
  addTearDown(() => dir.delete(recursive: true));
  for (final sub in ['lib', 'test', 'tool', 'integration_test']) {
    final r = await Process.run('cp', ['-r', sub, '${dir.path}/$sub']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }
  for (final e in plant.entries) {
    final f = File('${dir.path}/${e.key}');
    f.writeAsStringSync('${f.existsSync() ? f.readAsStringSync() : ''}\n${e.value}\n');
  }
  if (before != null) {
    final f = File('${dir.path}/lib/data/firestore_writer.dart');
    final s = f.readAsStringSync();
    expect(s, contains(before.marker));
    f.writeAsStringSync(s.replaceFirst(before.marker, '${before.text}\n${before.marker}'));
  }
  return (await Process.run('bash', ['${dir.path}/tool/no_write_guard.sh'])).exitCode;
}

void main() {
  // spelled in two halves: the guard also reads the test folder
  const union = 'array' 'Union', transaction = 'run' 'Transaction';
  test('passes as the code is', () async => expect(await guard({}), 0));
  test('a planted $union fails', () async {
    expect(await guard({'lib/data/outbox.dart': '// FieldValue.$union([x])'}), isNot(0));
    expect(await guard({'lib/data/firestore_source.dart': '// $union'}), isNot(0));
  });
  test('a second $transaction or a payment sent elsewhere fails', () async {
    expect(await guard({'lib/ui/selling.dart': '// _db.$transaction'}), isNot(0));
    expect(await guard({'lib/data/firestore_writer.dart': '// $transaction'}), isNot(0));
    expect(await guard({'lib/ui/selling.dart': '// writer.commitPayment(a, b)'}), isNot(0));
  });

  // exactly one more transaction exists, for the invoice edit
  const edit = 'Future<void> commitEdit(', pay = 'Future<PayResult> commitPayment(';
  test('a $transaction anywhere but the edit and the payment fails', () async {
    expect(await guard({}, before: (marker: edit, text: '// _db.$transaction')), isNot(0));
    expect(await guard({}, before: (marker: pay, text: '// _db.$transaction')), isNot(0));
    expect(await guard({'lib/data/outbox.dart': '// _db.$transaction'}), isNot(0));
  });
  test('writes of a transaction outside one, or forbidden ones in the edit, fail', () async {
    expect(await guard({}, before: (marker: edit, text: '// t.set(ref, data)')), isNot(0));
    expect(await guard({}, before: (marker: edit, text: '// t.update(ref, data)')), isNot(0));
    for (final word in ['t.delete(ref)', 'FieldValue.$union([x])', '_db.batch()', "_db.collection('x')"]) {
      expect(await guard({}, before: (marker: pay, text: '// $word')), isNot(0), reason: word);
    }
  });
  // and one for the new supplier payment, which only creates
  const supplier = 'Future<bool> commitSupplierPay(';
  test('the supplier payment can only create one ledger document', () async {
    expect(await guard({}, before: (marker: supplier, text: '// _db.$transaction')), isNot(0));
    for (final word in ['t.set(ref, data)', 't.update(ref, data)', 't.delete(ref)', 'FieldValue.$union([x])', '_db.batch()', 'pharmacy_ledger']) {
      // planted before the next method: inside the supplier payment
      expect(await guard({}, before: (marker: 'Future<ListPayOutcome> commitListPay(', text: '// $word')), isNot(0), reason: word);
    }
  });
  test('a supplier payment sent elsewhere, or the writer used otherwise there, fails', () async {
    expect(await guard({'lib/ui/selling.dart': '// x.commitSupplierPay(a, b)'}), isNot(0));
    expect(await guard({'lib/data/supplier_pay.dart': '// writer.commit(writes)'}), isNot(0));
    expect(await guard({'lib/data/supplier_pay.dart': '// writer.commitPayment(a, b)'}), isNot(0));
  });

  // and one for payments on purchase lists: four fields, nothing else
  const lists = 'Future<ListPayOutcome> commitListPay(', purchase = 'Future<void> commitPurchase(';
  test('the list payment can only update its four fields', () async {
    expect(await guard({}, before: (marker: lists, text: '// _db.$transaction')), isNot(0));
    for (final word in ['t.set(ref, data)', 't.update(ref, data)', 't.delete(ref)', 'FieldValue.$union([x])', '_db.batch()', 'pharmacy_purchases']) {
      expect(await guard({}, before: (marker: purchase, text: '// $word')), isNot(0), reason: word);
    }
    expect(await guard({}, before: (marker: "'payments': FieldValue.$union([e.value.entry]),", text: "            'items': const [],")), isNot(0));
    expect(await guard({'lib/ui/selling.dart': '// x.commitListPay(a, b, c)'}), isNot(0));
    expect(await guard({'lib/data/list_pay.dart': '// writer.commit(writes)'}), isNot(0));
  });

  // and one for a new purchase list, whose writes are checked one by one
  test('a new list: nothing deleted, batched or slipped in, and sent by the outbox only', () async {
    // planted at the end of the file: inside the last method
    for (final word in ['_db.$transaction', 't.delete(ref)', 'FieldValue.$union([x])', '_db.batch()', "_db.collection('x')", 'Future<void> other() async {}']) {
      expect(await guard({'lib/data/firestore_writer.dart': '// $word'}), isNot(0), reason: word);
    }
    expect(await guard({'lib/ui/selling.dart': '// x.commitPurchase(a, b, c)'}), isNot(0));
  });

  test('a method slipped in between, or an edit sent elsewhere, fails', () async {
    expect(await guard({}, before: (marker: pay, text: 'Future<void> other() async {}')), isNot(0));
    expect(await guard({'lib/ui/selling.dart': '// writer.commitEdit(a, b)'}), isNot(0));
  });
}

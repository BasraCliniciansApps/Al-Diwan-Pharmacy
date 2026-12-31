// «التقارير» and the rule of «حذف نهائي».
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/reports.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/invoice_delete.dart';
import 'package:diwan_next/data/item_delete.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Json inv(String date, List<Map<String, Object>> items, [Json more = const {}]) => {'issued': true, 'date': date, 'items': items, 'discount': '', 'paid': '', ...more};

void main() {
  final now = DateTime(2026, 12, 26, 12);
  final list = [
    inv('2026-12-26', [{'name': 'A', 'qty': 2, 'price': 1000, 'cost': 600}, {'name': 'B', 'qty': 1, 'price': 500}], {'discount': 500}),
    inv('2026-12-20', [{'name': 'A', 'qty': 1, 'price': 1000}], {'paid': '0'}),
    inv('2026-11-01', [{'name': 'C', 'qty': 1, 'price': 9000}]),
    inv('2026-12-26', [{'name': 'A', 'qty': 9, 'price': 1000}], {'cancelled': true}),
  ];
  String none(Map _) => '';

  test('ranges leave out cancelled invoices', () {
    expect(report(list, ReportRange.today, now, label: none).count, 1);
    expect(report(list, ReportRange.week, now, label: none).count, 2);
    expect(report(list, ReportRange.month, now, label: none).count, 2);
    expect(report(list, ReportRange.all, now, label: none).count, 3);
  });

  test('net, discount, credit, profit on priced lines only, days and items', () {
    final r = report(list, ReportRange.month, now, label: none);
    expect((r.net, r.discounts, r.owed, r.noCost), (3000, 500, 1000, 2));
    // the discount takes its share of the priced line: 2000 × 2000/2500
    expect(r.profit, 1600 - 1200);
    expect(r.days, [('2026-12-26', 2000.0), ('2026-12-20', 1000.0)]);
    expect(r.top, [('A', 3.0, 3000.0), ('B', 1.0, 500.0)]);
  });

  test('a deletion: only cancelled, only the manager or its author with the right, never with writing off', () async {
    final server = FakeRemote()..put('pharmacy_invoices', 'a', {'id': 'a', 'cancelled': true, 'byUid': 's'});
    final writer = FakeWriter(server);
    final author = Role(uid: 's', name: 'بائع', perms: {'sell': true, 'deleteOwn': true});
    Future<void> wipe(Role by, {bool on = true, Json? copy}) => deleteCancelledInvoice(writer: writer, enabled: () => on, by: by, invoice: copy ?? {'id': 'a', 'cancelled': true, 'byUid': 's'}, now: now, actor: 'x');
    await expectLater(wipe(author, on: false), throwsStateError);
    await expectLater(wipe(Role(uid: 'other', name: 'x', perms: {'deleteOwn': true})), throwsStateError);
    await expectLater(wipe(author, copy: {'id': 'a', 'byUid': 's'}), throwsStateError);
    expect(writer.calls, 0);
    await wipe(author);
    expect(server.col('pharmacy_invoices')['a']!['deleted'], true);
    // no «stockEdit»: no copy in the trash, as the rules would refuse it
    expect(server.col('pharmacy_trash'), isEmpty);
    expect(() => checkInvoiceDelete(author, {'id': '_x', 'cancelled': true, 'byUid': 's'}), throwsArgumentError);
  });

  test('«حذف الصنف»: the plan is the web\'s; only the manager or «stockEdit», the cost only the manager\'s', () {
    final now = DateTime.utc(2026, 12, 31, 7, 1, 2, 345);
    final p = itemDeletePlan(product: {'id': 7, 'name': 'Item', 'qty': 3}, now: now, actor: 'سعد');
    expect(p.entry, {'id': 7, 'product': {'id': 7, 'name': 'Item', 'qty': 3}, 'deletedAt': '2026-12-31T07:01:02.345Z', 'deletedBy': 'سعد'});
    expect(p.log, {'at': '2026-12-31T07:01:02.345Z', 'by': 'سعد', 'action': 'delete', 'productId': 7, 'name': 'Item', 'changes': <Object>[]});
    expect(p.logId, 'ld_7_${now.millisecondsSinceEpoch}');
    final owner = Role.owner('o');
    const editor = Role(uid: 'e', perms: {'stockEdit': true});
    const seller = Role(uid: 's', perms: {'sell': true});
    checkItemDelete(owner, 7, p.entry, p.log, p.logId, cost: true);
    checkItemDelete(editor, 7, p.entry, p.log, p.logId, cost: false);
    expect(() => checkItemDelete(editor, 7, p.entry, p.log, p.logId, cost: true), throwsArgumentError);
    expect(() => checkItemDelete(seller, 7, p.entry, p.log, p.logId, cost: false), throwsArgumentError);
    expect(() => checkItemDelete(owner, 8, p.entry, p.log, p.logId, cost: false), throwsArgumentError);
    expect(() => checkItemDelete(owner, 7, {...p.entry, 'more': 1}, p.log, p.logId, cost: false), throwsArgumentError);
    expect(() => checkItemDelete(owner, 7, p.entry, {...p.log, 'changes': [1]}, p.logId, cost: false), throwsArgumentError);
    expect(() => checkItemDelete(owner, 7, p.entry, p.log, 'pharmacy_x', cost: false), throwsArgumentError);
  });
}

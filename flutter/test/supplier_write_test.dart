import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/suppliers.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = Role(uid: ownerUid, owner: true);
  const id = 's1700000000000';
  const path = 'pharmacy_suppliers/$id';
  Map<String, Map<String, dynamic>?> docs() => {
        path: {'id': id, 'name': 'Alpha', 'phone': '', 'closed': false, 'extra': 1},
        'pharmacy_purchases/pu1700000000001': {'id': 'pu1700000000001', 'supplier': 'alpha '},
        'pharmacy_purchases/pu1700000000002': {'id': 'pu1700000000002', 'supplier': 'Beta'},
      };
  final rename = planSupplierSave((id: id, name: 'Gamma', phone: '077', closed: false), old: 'Alpha', listIds: ['pu1700000000001', 'pu1700000000002'], at: 't');
  void refused(List<Map<String, dynamic>> w, [Role by = owner]) => expect(() => checkSupplierChange(by, w, docs()), throwsArgumentError);
  Map<String, dynamic> list(String p, Map<String, dynamic> data, [String m = 'update']) => {'m': m, 'path': p, 'data': data};

  test('the record keeps its other fields; the new name goes to its own lists only', () {
    final w = rename(docs());
    checkSupplierChange(owner, w, docs());
    expect(w.map((x) => x['path']), [path, 'pharmacy_purchases/pu1700000000001']);
    expect(w[0]['data'], {'id': id, 'name': 'Gamma', 'phone': '077', 'closed': false, 'extra': 1});
    expect(w[1]['data'], {'supplier': 'Gamma', '_u': 't'});
  });

  test('refused: another account, a delete, another field, another document', () {
    final ok = rename(docs());
    final rec = (ok[0]['data'] as Map<String, dynamic>);
    refused(ok, const Role(uid: 'x', owner: true));
    refused(const []);
    refused([list(path, {}, 'delete')]);
    refused([list(path, {...rec, 'extra': 2}, 'set')]);
    refused([list(path, {...rec}..remove('extra'), 'set')]);
    refused([list(path, {...rec, 'name': ' '}, 'set')]);
    refused([...ok, list('pharmacy_purchases/pu1700000000002', {'supplier': 'Gamma', '_u': 't'})]);
    refused([ok[0], list('pharmacy_purchases/pu1700000000001', {'supplier': 'Gamma', '_u': 't', 'paid': 9})]);
    refused([ok[0], list('pharmacy_ledger/lg1', {'supplier': 'Gamma', '_u': 't'})]);
    refused([ok[0], list('pharmacy_products/1', {'supplier': 'Gamma', '_u': 't'})]);
  });

  test('refused when the record was renamed elsewhere; its own record is not «taken»', () {
    final d = docs();
    d[path] = {...d[path]!, 'name': 'Delta'};
    expect(() => rename(d), throwsA(anything));
    final own = PurData(suppliers: [{'id': id, 'name': 'Alpha'}], purchases: const [], ledger: const []);
    expect(supplierNameRefused(own, '', 'Alpha', id: id), isNull);
    expect(supplierNameRefused(own, '', 'Alpha'), isNotNull);
  });

  test('a new name: empty, taken, or with payments under the old one', () {
    final d = PurData(suppliers: [
      {'id': id, 'name': 'Alpha'}
    ], purchases: [
      {'id': 'pu1700000000001', 'supplier': 'Beta', 'date': '2026-01-01'}
    ], ledger: [
      {'id': 'lg1', 'kind': 'pay', 'supplier': 'Alpha'}
    ]);
    expect(supplierNameRefused(d, '', '  '), 'اكتب اسم المذخر');
    expect(supplierNameRefused(d, '', 'beta'), 'هذا الاسم موجود لمذخر آخر.');
    expect(supplierNameRefused(d, 'Alpha', 'alpha'), isNull);
    expect(supplierNameRefused(d, 'Alpha', 'Gamma'), contains('تسديدات'));
    expect(supplierNameRefused(d, 'Beta', 'Gamma'), isNull);
    expect(supplierUses(d, 'Alpha'), 1);
    expect(supplierListIds(d, 'beta'), ['pu1700000000001']);
  });
}

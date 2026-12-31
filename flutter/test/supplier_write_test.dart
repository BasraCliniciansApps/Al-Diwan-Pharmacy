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

  // «استيراد فاتورة المذخر»: the supplier's memory (impui.js saveMap)
  group('import memory', () {
    Map<String, dynamic> e(int pid, {String n = 'Item', int c = 1, int ts = 1767000000000}) => {'pid': pid, 'n': n, 'c': c, 'ts': ts};
    Map<String, Map<String, dynamic>?> withMap(Map<String, dynamic> m) => {
          path: {'id': id, 'name': 'Alpha', 'phone': '', 'closed': false, 'impMap': m}
        };
    void no(List<Map<String, dynamic>> w, Map<String, Map<String, dynamic>?> d, [Role by = owner]) => expect(() => checkImpMapChange(by, w, d), throwsArgumentError);

    test('an update of the memory alone, on the server\'s copy: learned and forgotten keys', () {
      final d = withMap({'old one|1': e(4), 'gone|2': e(5)});
      final w = planImpMapSave(id, 'Alpha', {'new one|10': e(7, n: 'New One 10mg', c: 2), 'gone|2': null})(d);
      checkImpMapChange(owner, w, d);
      expect(w, [
        {
          'm': 'update',
          'path': path,
          'data': {
            'impMap': {'old one|1': e(4), 'new one|10': e(7, n: 'New One 10mg', c: 2)}
          }
        }
      ]);
    });

    test('a supplier not saved yet is made as puUpsertSupplier makes it, with its memory', () {
      final d = <String, Map<String, dynamic>?>{path: null};
      final w = planImpMapSave(id, ' Alpha ', {'a|1': e(1)})(d);
      checkImpMapChange(owner, w, d);
      expect(w.single['m'], 'set');
      expect(w.single['data'], {
        'id': id,
        'name': 'Alpha',
        'phone': '',
        'impMap': {'a|1': e(1)}
      });
    });

    test('the newest 3000 kept; what the web wrote with a missing name or count mended', () {
      final big = {for (var i = 0; i < 3005; i++) 'k$i': e(i + 1, ts: 1000 + i)};
      final d = withMap({...big, 'odd': {'pid': 3.0, 'ts': 5}});
      final w = planImpMapSave(id, 'Alpha', {'fresh': e(9, ts: 999999)})(d);
      checkImpMapChange(owner, w, d);
      final m = (w.single['data'] as Map)['impMap'] as Map;
      expect(m.length, impMapMax);
      expect(m.containsKey('fresh'), isTrue);
      expect(m.containsKey('k0'), isFalse);
      expect(m.containsKey('odd'), isFalse);
      final small = planImpMapSave(id, 'Alpha', const {})(withMap({'odd': {'pid': 3.0, 'ts': 5}}));
      expect(((small.single['data'] as Map)['impMap'] as Map)['odd'], {'pid': 3, 'n': '', 'c': 0, 'ts': 5});
    });

    test('refused: another account, another field, another document, two writes, a bad shape', () {
      final d = withMap({});
      Map<String, dynamic> up(Object? m) => {'m': 'update', 'path': path, 'data': {'impMap': m}};
      checkImpMapChange(owner, [up({'a': e(1)})], d);
      no([up({'a': e(1)})], d, const Role(uid: 'x', owner: true));
      no([up({'a': e(1)})], d, const Role(uid: 'u2', perms: {'purchases': true}));
      no(const [], d);
      no([up({'a': e(1)}), up({'b': e(2)})], d);
      no([{'m': 'update', 'path': path, 'data': {'impMap': {}, 'name': 'Beta'}}], d);
      no([{'m': 'update', 'path': path, 'data': {'name': 'Beta'}}], d);
      no([{'m': 'setMerge', 'path': path, 'data': {'impMap': {}}}], d);
      no([{'m': 'set', 'path': path, 'data': {'id': id, 'name': 'Alpha', 'phone': '', 'impMap': {}}}], d);
      no([{'m': 'delete', 'path': path, 'data': {}}], d);
      no([{'m': 'update', 'path': 'pharmacy_purchases/pu1700000000001', 'data': {'impMap': {}}}], {...d, 'pharmacy_purchases/pu1700000000001': {'id': 'x'}});
      no([{'m': 'update', 'path': 'pharmacy_suppliers/s1', 'data': {'impMap': {}}}], {'pharmacy_suppliers/s1': {'id': 's1'}});
      // a document not read in the transaction
      no([up({'a': e(1)})], const {});
      // the shape of the memory
      no([up(null)], d);
      no([up([])], d);
      no([up({'': e(1)})], d);
      no([up({'x' * 301: e(1)})], d);
      no([up({'a': {...e(1), 'extra': 1}})], d);
      no([up({'a': {'pid': 1, 'n': 'x', 'c': 1}})], d);
      no([up({'a': e(0)})], d);
      no([up({'a': {...e(1), 'pid': '1'}})], d);
      no([up({'a': {...e(1), 'pid': 1.5}})], d);
      no([up({'a': e(1, n: 'n' * 201)})], d);
      no([up({'a': {...e(1), 'c': -1}})], d);
      no([up({'a': {...e(1), 'ts': 0}})], d);
      no([up({'a': {...e(1), 'ts': '1'}})], d);
      no([up({for (var i = 0; i <= impMapMax; i++) 'k$i': e(1)})], d);
      // a new supplier: whole as puUpsertSupplier makes it, nothing else
      final none = <String, Map<String, dynamic>?>{path: null};
      Map<String, dynamic> made(Map<String, dynamic> data) => {'m': 'set', 'path': path, 'data': data};
      checkImpMapChange(owner, [made({'id': id, 'name': 'Alpha', 'phone': '', 'impMap': {}})], none);
      no([made({'id': id, 'name': 'Alpha', 'phone': '', 'impMap': {}, 'closed': false})], none);
      no([made({'id': 's1700000000001', 'name': 'Alpha', 'phone': '', 'impMap': {}})], none);
      no([made({'id': id, 'name': ' ', 'phone': '', 'impMap': {}})], none);
      no([made({'id': id, 'name': 'Alpha', 'phone': '077', 'impMap': {}})], none);
      no([made({'id': id, 'name': 'Alpha', 'phone': ''})], none);
      no([{'m': 'update', 'path': path, 'data': {'impMap': {}}}], none);
    });
  });
}

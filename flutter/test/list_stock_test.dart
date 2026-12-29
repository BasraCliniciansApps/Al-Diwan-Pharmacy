// Cancelling a list and adding its left-out lines: what is refused, what is
// written once, and what the cloud check lets through.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_edits.dart';
import 'package:diwan_next/core/list_stock.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final file = jsonDecode(File('test/golden/list_stock.json').readAsStringSync()) as Map;
  Map c(String name) => (file['cases'] as List).cast<Map>().firstWhere((x) => x['name'] == name);
  final actor = Actor(uid: ownerUid, owner: true, name: 'المدير', email: '');
  const owner = Role(uid: ownerUid, owner: true);

  Map<String, Json?> docsOf(Map k) {
    final rec = (k['rec'] as Map).cast<String, dynamic>();
    return {
      for (final l in (rec['items'] as List).cast<Map>())
        for (final c in const ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost']) '$c/${l['pid']}': null,
      listPath(rec['id'] as String): rec,
      'pharmacy_cost/_meta': {'on': k['split']},
      for (final Map x in (k['products'] as List).cast<Map>()) ...{
        'pharmacy_products/${x['pub']['id']}': (x['pub'] as Map).cast<String, dynamic>(),
        'pharmacy_stock/${x['pub']['id']}': (x['stock'] as Map).cast<String, dynamic>(),
        'pharmacy_cost/${x['pub']['id']}': (x['cost'] as Map?)?.cast<String, dynamic>(),
      },
    };
  }

  ListPlan cancel() => planListCancel('pugolden1', others: const [], today: '2026-12-26', ts: 't', mt: 1, actor: actor);
  ListPlan apply(List<int> idxs) => planListApply('pugolden1', idxs, ts: 't', mt: 1, actor: actor);

  test('cancel: refused when gone or cancelled; a second cancel leaves the stock alone', () {
    final docs = docsOf(c('cancel_all_back'));
    expect(() => cancel()({...docs, listPath('pugolden1'): null}), throwsA(isA<ListRefused>()));
    expect(() => cancel()({...docs, listPath('pugolden1'): {...docs[listPath('pugolden1')]!, 'cancelled': true}}), throwsA(isA<ListRefused>()));
    final again = cancel()({...docs, 'pharmacy_moves/${cancelMoveKey('pugolden1')}': {'key': 'x'}});
    expect(again.map((w) => w['path']), [listPath('pugolden1')]);
    expect((again.single['data'] as Map)['cancelled'], true);
  });

  test('apply: nothing to add, or added already from another phone, is refused', () {
    final docs = docsOf(c('apply_left_out'));
    expect(() => apply([5])(docs), throwsA(isA<ListRefused>()));
    expect(() => apply([0])({...docs, 'pharmacy_moves/${applyMoveKey('pugolden1', [0])}': {'key': 'x'}}), throwsA(isA<ListRefused>()));
    expect(applyMoveKey('pugolden1', [2, 0]), 'puapply:pugolden1:0,2');
  });

  test('a line whose item was not read: the copy was older, nothing is written', () {
    final docs = docsOf(c('cancel_all_back'))..remove('pharmacy_products/1');
    expect(() => cancel()(docs), throwsA(isA<ListRefused>()));
    expect(() => apply([0])(docsOf(c('apply_left_out'))..remove('pharmacy_products/1')), throwsA(isA<ListRefused>()));
  });

  test('a cancel of more than 15 items, already made: its first part is found', () {
    final again = cancel()({...docsOf(c('cancel_all_back')), 'pharmacy_moves/${cancelMoveKey('pugolden1')}#0': {'key': 'x'}});
    expect(again.map((w) => w['path']), [listPath('pugolden1')]);
  });

  test('apply: only applied or covered lines picked is refused', () {
    final done = docsOf(c('apply_skips_done_and_covered'));
    expect(() => apply([1, 2])(done), throwsA(isA<ListRefused>()));
  });

  test('the cloud check: cancel and apply writes pass, anything else does not', () {
    for (final name in ['cancel_all_back', 'cancel_two_items_unsplit', 'apply_left_out', 'apply_extra_batches_dates_only']) {
      final k = c(name);
      final plan = k['run'] == 'cancel' ? cancel() : apply([for (final i in k['idxs'] as List) i as int]);
      checkListChange(owner, 'pugolden1', plan(docsOf(k)));
    }
    Map<String, dynamic> w(String m, String path, Map data) => {'m': m, 'path': path, 'data': data};
    final list = w('update', listPath('pugolden1'), {'cancelled': true, 'cancelledAt': '2026-12-26'});
    for (final bad in [
      w('set', 'pharmacy_moves/pu:puother1:cancel', {'key': 'pu:puother1:cancel', 'kind': 'pucancel', 'inv': 'puother1'}),
      w('set', 'pharmacy_moves/pu:pugolden1:cancel', {'key': 'pu:pugolden1:cancel', 'kind': 'sale', 'inv': 'pugolden1'}),
      w('set', 'pharmacy_log/pu_x_1', {}),
      w('update', 'pharmacy_products/1', {'name': 'x'}),
      w('setMerge', 'pharmacy_stock/1', {'id': 1, 'counted': true}),
      w('set', 'pharmacy_invoices/x', {}),
    ]) {
      expect(() => checkListChange(owner, 'pugolden1', [list, bad]), throwsArgumentError, reason: '${bad['path']}');
    }
    expect(() => checkListChange(const Role(uid: 'b1', perms: {'purchases': true}), 'pugolden1', [list]), throwsArgumentError);
  });
}

// The phone's writes for a new item against the web form's, field by field.
// Cases recorded by tool/gen_new_item_golden.js.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/new_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final golden = jsonDecode(File('test/golden/new_item.json').readAsStringSync()) as Map;
  for (final c in (golden['cases'] as List).cast<Map>()) {
    test('new item as the web form: ${c['name']}', () {
      final web = {for (final w in (c['web'] as List).cast<Map>()) w['path'] as String: w['data'] as Map};
      final pubPath = web.keys.firstWhere((k) => k.startsWith('pharmacy_products/'));
      final id = int.parse(pubPath.split('/')[1]);
      final item = (c['item'] as Map).cast<String, dynamic>();
      // what the screen sends: the part size is filled in before saving
      final size = partSizeCalc(str(item['meta']), intOf(item['subCount']));
      final chunk = buildNewItem({
        'type': 'new',
        'pid': id,
        'ts': web['pharmacy_log']!['at'],
        'mt': web[pubPath]!['mt'],
        'by': 'المدير',
        'uid': 'u1',
        'email': web['pharmacy_log']!['by'],
        'item': {...item, 'subType': item['subType'] ?? size},
      });
      final ours = {for (final w in chunk.writes) w['path'] as String: Map<String, dynamic>.of((w['data'] as Map).cast<String, dynamic>())};
      expect(ours[pubPath]!.remove('_su'), isNotNull);
      expect(ours['pharmacy_stock/$id']!.remove('_su'), isNotNull);
      expect(ours[pubPath], web[pubPath]);
      expect(ours['pharmacy_stock/$id'], web['pharmacy_stock/$id']);
      expect(ours['pharmacy_log/n$id'], web['pharmacy_log'], reason: 'the same entry, at a fixed id');
      // listed differences: no cost document, and a count move
      expect(web.keys, contains('pharmacy_cost/$id'));
      expect(ours.keys.toSet(), {pubPath, 'pharmacy_stock/$id', 'pharmacy_moves/n$id', 'pharmacy_log/n$id'});
      for (final doc in ours.values) {
        expect(doc.keys, isNot(anyOf(contains('costPrice'), contains('markupPct'), contains('lastPurchase'), contains('dlim'))));
      }
      final move = ours['pharmacy_moves/n$id']!;
      final line = (move['lines'] as List).single as Map;
      expect([move['key'], move['kind'], line['dq'], line['dl'], line['systemQtyAtCount']], ['n$id', 'count', web['pharmacy_stock/$id']!['qty'], web['pharmacy_stock/$id']!['loose'], 0]);
    });
  }
}

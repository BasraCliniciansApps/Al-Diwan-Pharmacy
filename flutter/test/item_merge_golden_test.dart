// «ضم لمادة أخرى»: the app's plan against what the web's catMerge wrote
// (tool/gen_merge_golden.js, test/golden/item_merge.json).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/discount.dart' show scanCfg;
import 'package:diwan_next/core/item_merge.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart' show checkItemMerge;
import 'package:flutter_test/flutter_test.dart';

Object? _canon(Object? x) {
  if (x is Map) return {for (final k in [for (final k in x.keys) '$k']..sort()) if (k != '_su') k: _canon(x[k])};
  if (x is List) return [for (final y in x) _canon(y)];
  return x is num ? tidy(x) : x;
}

void main() {
  final g = jsonDecode(File('test/golden/item_merge.json').readAsStringSync()) as Map;
  final now = DateTime.parse(g['now'] as String);
  for (final c in (g['cases'] as List).cast<Map>()) {
    test('merge ${c['name']}', () {
      final items = (c['items'] as List).cast<Map>();
      Json itemOf(int id) {
        final it = items.firstWhere((i) => intOf((i['pub'] as Map)['id']) == id);
        return mergeProduct((it['pub'] as Map).cast<String, dynamic>(), (it['stock'] as Map).cast<String, dynamic>(), (it['cost'] as Map?)?.cast<String, dynamic>() ?? {'id': id});
      }

      final s = intOf(c['s']), d = intOf(c['d']);
      final dIt = items.firstWhere((i) => intOf((i['pub'] as Map)['id']) == d);
      final linked = [for (final i in items) if (intOf((i['pub'] as Map)['id']) != s && intOf((i['pub'] as Map)['id']) != d) itemOf(intOf((i['pub'] as Map)['id']))]
          .where((x) => (x['link'] is Map && intOf((x['link'] as Map)['pid']) == s) || (x['links'] is List && (x['links'] as List).any((l) => l is Map && intOf(l['pid']) == s)))
          .toList();
      final records = <String, Json>{
        for (final r in (c['pu'] as List? ?? const []).cast<Map>()) if (namesItem(r, s)) 'pharmacy_purchases/${r['id']}': r.cast<String, dynamic>(),
        for (final r in (c['lg'] as List? ?? const []).cast<Map>()) if (namesItem(r, s)) 'pharmacy_ledger/${r['id']}': r.cast<String, dynamic>(),
        for (final r in (c['bills'] as List? ?? const []).cast<Map>()) if (namesItem(r, s)) 'pharmacy_invoices/${r['id']}': r.cast<String, dynamic>(),
      };
      final plan = planItemMerge(
        src: itemOf(s),
        dst: itemOf(d),
        dstPub: (dIt['pub'] as Map).cast<String, dynamic>(),
        dstStock: (dIt['stock'] as Map).cast<String, dynamic>(),
        linked: linked,
        records: records,
        owner: true,
        costSplit: true,
        scan: scanCfg(null),
        now: now,
        moveKey: 'KEY',
        actor: 'المدير',
        email: 'owner@demo.invalid',
        uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2',
        logId: 'lm_${s}_1798275600000',
      );
      // the web's order of the record saves is the lists', then the ledger's, then the invoices'
      int rank(Map w) => switch ('${w['path']}'.split('/').first) { 'pharmacy_purchases' => 2, 'pharmacy_invoices' => 1, _ => 0 };
      Map norm(Map w) {
        final path = '${w['path']}';
        var data = w['data'];
        // the web adds the log lines with ids of the server's
        if (path.startsWith('pharmacy_log')) return {'m': 'set', 'path': 'pharmacy_log', 'data': _canon(data)};
        // the web's invoice saves fill in fields of a full invoice: its lines decide
        if (path.startsWith('pharmacy_invoices/')) data = {'items': (data as Map)['items']};
        return {'m': w['m'] == 'add' ? 'set' : w['m'], 'path': path, 'data': w['m'] == 'delete' ? null : _canon(data)};
      }

      final mine = [for (final w in plan.writes) if (!'${w['path']}'.startsWith('pharmacy_tomb/')) norm(w)];
      final web = [for (final w in (c['web'] as List).cast<Map>()) norm(w)];
      // the record saves: one each, in any order between the linked items and the alias
      final recM = mine.where((w) => RegExp(r'^pharmacy_(purchases|invoices)/|^pharmacy_ledger/(?!alias)').hasMatch('${w['path']}')).toList();
      final recW = web.where((w) => RegExp(r'^pharmacy_(purchases|invoices)/|^pharmacy_ledger/(?!alias)').hasMatch('${w['path']}')).toList();
      expect(jsonEncode(recM..sort((a, b) => '${a['path']}'.compareTo('${b['path']}'))), jsonEncode(recW..sort((a, b) => '${a['path']}'.compareTo('${b['path']}'))), reason: 'records');
      final restM = mine.where((w) => !recM.contains(w)).toList(), restW = web.where((w) => !recW.contains(w)).toList();
      expect(const JsonEncoder.withIndent(' ').convert(restM), const JsonEncoder.withIndent(' ').convert(restW));
      rank({});

      // the same plan passes the writer's check on the server copies it read
      final docs = <String, Map<String, dynamic>?>{
        for (final i in items) ...{
          'pharmacy_products/${(i['pub'] as Map)['id']}': (i['pub'] as Map).cast<String, dynamic>(),
          'pharmacy_stock/${(i['pub'] as Map)['id']}': (i['stock'] as Map).cast<String, dynamic>(),
          'pharmacy_cost/${(i['pub'] as Map)['id']}': (i['cost'] as Map?)?.cast<String, dynamic>(),
        },
        'pharmacy_moves/KEY': null,
        'pharmacy_log/lm_${s}_1798275600000_d': null,
        'pharmacy_log/lm_${s}_1798275600000_e': null,
        ...records,
      };
      final writes = [for (final w in plan.writes) w['path'] == 'pharmacy_log/lm_${s}_1798275600000_d' || w['path'] == 'pharmacy_log/lm_${s}_1798275600000_e' ? w : w];
      final owner = Role.owner('VrZUN6AMvTPMklvhlZcwKlqJciY2');
      checkItemMerge(owner, writes, docs);
      // a seller may not; nothing else of a record may change; no other item is deleted
      expect(() => checkItemMerge(const Role(uid: 'x', perms: {'sell': true}), writes, docs), throwsArgumentError);
      if (records.isNotEmpty) {
        final bad = [for (final w in writes) RegExp(r'^pharmacy_(purchases|invoices)/').hasMatch('${w['path']}') ? {...w, 'data': {...(w['data'] as Map), 'note': 'x'}} : w];
        expect(() => checkItemMerge(owner, bad, docs), throwsArgumentError);
      }
      expect(() => checkItemMerge(owner, [...writes, {'m': 'delete', 'path': 'pharmacy_products/$d', 'data': const <String, dynamic>{}}], docs), throwsArgumentError);
      final more = [for (final w in writes) w['path'] == 'pharmacy_stock/$d' ? {...w, 'data': {...(w['data'] as Map), 'qty': {r'$inc': 99}}} : w];
      expect(() => checkItemMerge(owner, more, docs), throwsArgumentError);
    });
  }
}

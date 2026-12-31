// A stock change must write what the web's item form writes
// (test/golden/stock_edit.json is recorded from the real web functions by
// tool/gen_stock_edit_golden.js). The deliberate differences are spelled out here:
//   the product gets only the changed public fields, `mt` and `_su`;
//   cost is never written; no purchase fields;
//   the log document has a fixed id (<key>_<pid>) and action qty/edit;
//   a minimum-quantity edit writes only that (the web rewrites the batches too);
//   a second barcode is logged (the web's form logs the first one only).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/stock.dart';
import 'package:diwan_next/core/stock_edit.dart';
import 'package:flutter_test/flutter_test.dart';

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return [for (final x in v) _canon(x)];
  return v;
}

String canon(Object? v) => jsonEncode(_canon(v));

const _labels = {'الكمية', 'السعر', 'حد التنبيه', 'الباركود', 'سعر الجزء', 'أجزاء مفتوحة', 'النفاذ', 'الكمية (شاشة البيع)'};

void main() {
  final file = jsonDecode(File('test/golden/stock_edit.json').readAsStringSync()) as Map;
  final mt = DateTime.parse(file['now'] as String).millisecondsSinceEpoch;

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    final name = c['name'] as String;
    test('stock: $name', () {
      final pub = (c['pub'] as Map).cast<String, dynamic>(), stock = (c['stock'] as Map).cast<String, dynamic>();
      final pid = pub['id'] as int;
      final chunk = buildStockChunk(pub: pub, stock: stock, intent: {
        'pid': pid,
        'key': 'cGOLDEN',
        'ts': file['now'],
        'mt': mt,
        'by': 'المدير',
        'uid': 'VrZUN6AMvTPMklvhlZcwKlqJciY2',
        'email': 'owner@demo.invalid',
        ...(c['op'] as Map).cast<String, dynamic>(),
        // the app stores a typed count as one row without a date
        if ((c['op'] as Map)['plain'] == true) 'rows': [{'e': '', 'q': (c['op'] as Map)['q'], 'l': 0}],
      });
      final web = (c['web'] as List).cast<Map>();
      Map<String, dynamic>? data(List<Map> from, String prefix) {
        final w = from.where((w) => (w['path'] as String).startsWith(prefix)).firstOrNull;
        return w == null ? null : (Map<String, dynamic>.from(w['data'] as Map)..remove('_su'));
      }

      final mine = chunk.writes.cast<Map>();
      expect(mine.where((w) => (w['path'] as String).startsWith('pharmacy_cost')), isEmpty);
      for (final w in mine) {
        for (final k in ['costPrice', 'markupPct', 'lastPurchase']) {
          expect((w['data'] as Map).containsKey(k), isFalse, reason: k);
        }
      }

      // the stock document
      final webStock = data(web, 'pharmacy_stock/'), myStock = data(mine, 'pharmacy_stock/');
      if (name.startsWith('min_qty')) {
        expect(canon(myStock), canon({'id': pid, 'minQty': webStock!['minQty']}));
      } else if (name == 'quick_qty') {
        expect(myStock!['qty'], webStock!['qty']);
        expect(myStock['counted'], webStock['counted']);
      } else if (name.startsWith('quick_') || name.startsWith('win_')) {
        // the batches the web writes; `counted` only when it changes
        expect(canon(myStock), canon({...webStock!}..remove(webStock['counted'] == stock['counted'] ? 'counted' : '')));
      } else {
        expect(canon(myStock), canon(webStock));
      }

      // the move
      final webMove = data(web, 'pharmacy_moves/'), myMove = data(mine, 'pharmacy_moves/');
      expect(myMove == null, webMove == null, reason: 'move');
      expect(chunk.move, webMove == null ? '' : 'pharmacy_moves/cGOLDEN');
      if (webMove != null) {
        expect(canon(myMove!['lines']), canon(webMove['lines']));
        for (final k in ['kind', 'inv', 'no', 'by', 'uid']) {
          expect(myMove[k], webMove[k], reason: k);
        }
      }

      // the product: only what changed, each value as the web writes it
      final webPub = data(web, 'pharmacy_products/')!, myPub = data(mine, 'pharmacy_products/')!;
      for (final k in myPub.keys) {
        expect(canon(myPub[k]), canon(k == 'mt' ? mt : webPub[k]), reason: 'product $k');
      }
      for (final k in ['price', 'barcode', 'barcodes', 'inStock', if (hasRetail(pub)) ...['subPrice', 'subManual']]) {
        if (!name.startsWith('quick_') && !name.startsWith('win_') && webPub.containsKey(k) && canon(webPub[k]) != canon(pub[k])) expect(myPub.containsKey(k), isTrue, reason: 'the web changes $k');
      }

      // the log: the same labels and values
      List<Object?> changes(Map log) => [
            for (final x in (log['changes'] as List).cast<Map>())
              // artefacts of the web form: an absent field saved as 0
              if (_labels.contains(x['f']) && !(x['from'] == '' && x['to'] == '0') && !(x['f'] == 'أجزاء مفتوحة' && !hasRetail(pub))) x
          ];
      final webLog = data(web, 'pharmacy_log')!, myLog = data(mine, 'pharmacy_log/')!;
      expect(mine.map((w) => w['path']), contains('pharmacy_log/cGOLDEN_$pid'));
      for (final k in ['by', 'productId', 'name']) {
        expect(myLog[k], webLog[k], reason: k);
      }
      expect(myLog['action'], myMove == null ? 'edit' : 'qty');
      final want = [...changes(webLog), if (name == 'barcode_second') {'f': 'باركود', 'from': '', 'to': str((c['op'] as Map)['edit']['barcode'])}];
      expect(canon(changes(myLog) + [for (final x in (myLog['changes'] as List)) if ((x as Map)['f'] == 'باركود') x]), canon(want));
    });
  }
}

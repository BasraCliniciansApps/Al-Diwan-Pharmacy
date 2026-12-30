// «سجل ربط البونص» (blink.js): the imported bonus (kind bimp) and the list it
// came with, linked by hand, or marked a representative's gift.
import 'js.dart';
import 'ledger.dart';
import 'purchases.dart';

/// blAll: the imported bonus not deleted.
List<Json> blinkAll(PurData d) => [for (final e in d.ledger) if (e['kind'] == 'bimp' && !truthy(e['del'])) e];

/// Linked to a list, or a representative's gift.
bool blinkDone(Json e) => truthy(e['linkRid']) || truthy(e['rep']);

/// «الحالة»: غير مربوط / مربوط / الكل.
const blinkStates = [('unlinked', 'غير مربوط'), ('linked', 'مربوط'), ('all', 'الكل')];

/// lgRenderBlink's rows: by the state, the supplier and the name typed; by date, then name.
List<Json> blinkRows(PurData d, {String st = 'unlinked', String sup = '', String q = ''}) {
  final s = q.trim().toLowerCase();
  final rows = [
    for (final e in blinkAll(d))
      if ((st == 'all' || (st == 'linked') == blinkDone(e)) && (sup.isEmpty || puKey(e['supplier']) == puKey(sup)) && (s.isEmpty || jsStr(e['name']).toLowerCase().contains(s))) e
  ];
  final at = List.generate(rows.length, (i) => i)
    ..sort((a, b) {
      final c = str(rows[a]['date']).compareTo(str(rows[b]['date']));
      if (c != 0) return c;
      final n = arCompare(jsStr(rows[a]['name']), jsStr(rows[b]['name']));
      return n != 0 ? n : a - b;
    });
  return [for (final i in at) rows[i]];
}

/// The summary: not linked, all, linked.
({int unlinked, int all}) blinkCount(PurData d) {
  final all = blinkAll(d);
  return (unlinked: all.where((e) => !blinkDone(e)).length, all: all.length);
}

int _ms(Object? d) => DateTime.tryParse(str(d))?.millisecondsSinceEpoch ?? 0;

/// blCands: the lists it may be linked to (not cancelled, not of bonus only),
/// the same supplier first, then the nearest in date; 400 at most.
List<({Json r, bool same})> blinkCands(PurData d, Json e) {
  final t = _ms(e['date']);
  final all = [
    for (final r in d.purchases)
      if (!truthy(r['cancelled']) && !puIsBonusOnly(r)) (r: r, same: puKey(r['supplier']) == puKey(e['supplier']), d: t != 0 ? (_ms(r['date']) - t).abs() : 0)
  ];
  final at = List.generate(all.length, (i) => i)
    ..sort((a, b) {
      final x = all[a], y = all[b];
      if (x.same != y.same) return x.same ? -1 : 1;
      final c = x.d.compareTo(y.d);
      return c != 0 ? c : a - b;
    });
  return [for (final i in at.take(400)) (r: all[i].r, same: all[i].same)];
}

/// The representatives named before (imported bonus and gifts), for the suggestions.
List<String> blinkReps(PurData d) {
  final out = <String>[];
  for (final e in d.ledger) {
    if ((e['kind'] == 'bimp' || e['kind'] == 'breq') && truthy(e['rep']) && !out.contains(jsStr(e['rep']))) out.add(jsStr(e['rep']));
  }
  return out;
}

Json _bimp(Map<String, Json?> docs, String id) {
  final e = docs[ledgerPath(id)];
  if (e == null || truthy(e['del']) || e['kind'] != 'bimp') throw StateError('gone');
  return e;
}

List<Map<String, dynamic>> Function(Map<String, Json?>) _set(String id, Json fields, String upd) => (docs) {
      _bimp(docs, id);
      return [
        {'m': 'setMerge', 'path': ledgerPath(id), 'data': {...fields, 'upd': upd, '_u': upd}}
      ];
    };

/// blLink with a list: its id, number and supplier; no representative.
List<Map<String, dynamic>> Function(Map<String, Json?>) planBlinkList(String id, Json r, String upd) =>
    _set(id, {'rep': '', 'linkRid': jsStr(r['id']), 'linkNo': r['no'] is num ? r['no'] : str(r['no']), 'linkSup': str(r['supplier'])}, upd);

/// blLink as a representative's gift (no invoice).
List<Map<String, dynamic>> Function(Map<String, Json?>) planBlinkRep(String id, String rep, String upd) =>
    _set(id, {'rep': rep, 'linkRid': '', 'linkNo': '', 'linkSup': ''}, upd);

/// blUnlink.
List<Map<String, dynamic>> Function(Map<String, Json?>) planBlinkUnlink(String id, String upd) => _set(id, {'rep': '', 'linkRid': '', 'linkNo': '', 'linkSup': ''}, upd);

/// blDel: marked deleted (the trash), the stock untouched as on the web.
List<Map<String, dynamic>> Function(Map<String, Json?>) planBlinkDelete(String id, {required String upd, required String by}) => _set(id, {'del': true, 'delAt': upd, 'delBy': by}, upd);

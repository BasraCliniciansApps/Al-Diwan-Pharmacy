/// A saved purchase list and the stock, from the incoming «الفواتير» tab:
/// cancelling it (purchase.js puCancel) and adding the lines it left out
/// (puApplyLines), each one transaction decided on the server's copies.
library;

import 'discount.dart';
import 'js.dart';
import 'list_edits.dart';
import 'merge.dart';
import 'pricing.dart';
import 'purchase_entry.dart';
import 'purchases.dart';
import 'sale/writes.dart';
import 'stock.dart';

/// What the transaction reads: the list, its items (public, stock and cost
/// documents), the cost switch, the scan limits, the move that guards it.
List<String> listStockReads(Json r, String moveKey) => [
      listPath(jsStr(r['id'])),
      'pharmacy/metadata',
      'pharmacy_cost/_meta',
      'pharmacy_moves/$moveKey',
      // a move of more than 15 items is kept in parts, the first «#0»
      'pharmacy_moves/$moveKey#0',
      for (final pid in {for (final l in puLines(r)) intOf(l['pid'])}.where((p) => p > 0)) ...[
        'pharmacy_products/$pid',
        'pharmacy_stock/$pid',
        'pharmacy_cost/$pid',
      ],
    ];

String cancelMoveKey(String id) => 'pu:$id:cancel';
String applyMoveKey(String id, List<int> idxs) => 'puapply:$id:${([...idxs]..sort()).join(',')}';

/// puLQ: what the line put in the stock.
int _lq(Json l) => l['applied'] == false ? 0 : intOf(l['qty']) + intOf(l['bonus']);

/// puBatchMap: the line's quantity by expiry date (none when it was left out).
Map<String, int> _batchMap(Json? l) {
  final m = <String, int>{};
  if (l == null || l['applied'] == false) return m;
  final xb = [for (final b in (l['xb'] is List ? l['xb'] as List : const [])) if (b is Map && intOf(b['q']) > 0) b];
  final tot = intOf(l['qty']) + intOf(l['bonus']), xs = xb.fold(0, (s, b) => s + intOf(b['q']));
  m.update(str(l['expiry']), (v) => v + (tot - xs > 0 ? tot - xs : 0), ifAbsent: () => tot - xs > 0 ? tot - xs : 0);
  for (final b in xb) {
    m.update(str(b['expiry']), (v) => v + intOf(b['q']), ifAbsent: () => intOf(b['q']));
  }
  return m;
}

/// puBatchHint: the difference between the new line and the old one.
void _hint(Map<String, int> hints, Json? newL, Json? oldL) {
  final a = _batchMap(newL), b = _batchMap(oldL);
  for (final e in {...a.keys, ...b.keys}) {
    final d = (a[e] ?? 0) - (b[e] ?? 0);
    if (d != 0) hints.update(e, (v) => v + d, ifAbsent: () => d);
  }
}

/// puStillStock: a date the list added stays while a batch is under it.
bool _stillStock(Json p, String e) => p['bt'] is Map && getBatches(p).any((b) => b['e'] == e);

/// puExpiryPush: true when the date was new.
bool _expiryPush(Json p, String e) {
  final dates = [...getProductExpiryDates(p)];
  if (dates.contains(e)) return false;
  dates
    ..add(e)
    ..sort();
  p['expiryDates'] = dates;
  p['expiryDate'] = dates.first;
  return true;
}

void _setDates(Json p, List<String> dates) {
  p['expiryDates'] = dates;
  p['expiryDate'] = dates.isEmpty ? '' : dates.first;
}

/// puLinesOf(pid)[0]: the newest line of the item in another live list.
Json? _lastOf(int pid, Iterable<Json> lists) {
  final out = <(Json, Json)>[
    for (final r in lists)
      if (!truthy(r['cancelled']) && !puIsBonusOnly(r))
        for (final l in puLines(r))
          if (intOf(l['pid']) == pid) (r, l)
  ];
  out.sort((a, b) {
    final d = str(b.$1['date']).compareTo(str(a.$1['date']));
    return d != 0 ? d : str(b.$1['createdTs']).compareTo(str(a.$1['createdTs']));
  });
  if (out.isEmpty) return null;
  final (r, l) = out.first;
  return {'supplier': r['supplier'], 'no': r['no'], 'date': r['date'], 'qty': l['qty'], 'cost': l['cost'], 'batch': str(l['batch']), 'expiry': str(l['expiry'])};
}

class _Item {
  _Item(this.old, this.pub, this.stock) : p = {...old};
  final Json old, pub, stock;
  final Json p;
  final hints = <String, int>{};
}

/// The server's lines name an item that was not read (the phone's copy of the
/// list is older): nothing is decided on it.
void _allRead(Map<String, Json?> docs, Iterable<int> pids) {
  for (final pid in pids) {
    if (pid > 0 && !docs.containsKey('pharmacy_products/$pid')) throw ListRefused('تغيّرت القائمة. حدّث الصفحة وأعد المحاولة.');
  }
}

bool _moved(Map<String, Json?> docs, String key) => docs['pharmacy_moves/$key'] != null || docs['pharmacy_moves/$key#0'] != null;

Map<int, _Item> _items(Map<String, Json?> docs, Iterable<int> pids, bool split) => {
      for (final pid in pids)
        if (docs['pharmacy_products/$pid'] != null && docs['pharmacy_stock/$pid'] != null)
          pid: _Item(mergeProduct(docs['pharmacy_products/$pid']!, docs['pharmacy_stock/$pid'], split ? docs['pharmacy_cost/$pid'] : null), docs['pharmacy_products/$pid']!, docs['pharmacy_stock/$pid']!),
    };

List<Write> _stockWrites(Map<String, Json?> docs, Map<int, _Item> items, bool split, int mt, String key, String kind, Json r, Actor actor, String ts) {
  final scan = scanCfg((docs['pharmacy/metadata'] ?? const <String, dynamic>{})['scan']);
  final writes = <Write>[], moves = <Json>[];
  for (final x in items.entries) {
    final out = puProductWrites(pid: x.key, old: x.value.old, p: x.value.p, pub: x.value.pub, stock: x.value.stock, hints: x.value.hints, split: split, scan: scan, mt: mt, mtSet: items.length <= 25);
    writes.addAll(out.writes);
    moves.add(out.move);
  }
  final chunks = (moves.length / 15).ceil();
  return [
    ...writes,
    for (var k = 0; k < chunks; k++)
      {
        'm': 'set',
        'path': 'pharmacy_moves/$key${chunks > 1 ? '#$k' : ''}',
        'data': tidyDeep({'key': key, 'kind': kind, 'inv': r['id'], 'no': r['no'], 'by': actor.by, 'uid': actor.uid, 'ts': ts, 'lines': moves.skip(k * 15).take(15).toList()}),
      },
  ];
}

/// puCancel: the stock back as it was before the list (its quantities, the
/// cost and price it set when nothing changed them since, the dates it
/// added), the items' last purchase from the other lists, then the list
/// marked cancelled. [others]: the other lists, for the last purchase.
ListPlan planListCancel(String id, {required List<Json> others, required String today, required String ts, required int mt, required Actor actor}) => (docs) {
      final r = docs[listPath(id)];
      if (r == null || truthy(r['deleted']) || truthy(r['del'])) throw ListRefused('القائمة غير موجودة. حدّث الصفحة.');
      if (truthy(r['cancelled'])) throw ListRefused('هذا الوارد ملغى أصلاً.');
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final lines = puLines(r);
      _allRead(docs, lines.map((l) => intOf(l['pid'])));
      final items = _items(docs, lines.map((l) => intOf(l['pid'])), split);
      for (final l in lines) {
        final it = items[intOf(l['pid'])];
        if (it == null) continue;
        final p = it.p;
        final q = intOf(p['qty']) - _lq(l);
        p['qty'] = q < 0 ? 0 : q;
        _hint(it.hints, null, l);
        final applied = l['applied'] != false, cost = floatOf(l['cost']);
        if (applied && cost > 0 && puNum(p['costPrice']) == cost) p['costPrice'] = truthy(l['prevCost']) ? l['prevCost'] : 0;
        final expiry = str(l['expiry']);
        if ((applied || truthy(l['expOnly'])) && truthy(l['expAdded']) && expiry.isNotEmpty) {
          _setDates(p, [for (final e in getProductExpiryDates(p)) if (e != expiry || _stillStock(p, e)) e]);
        }
        final addedX = [for (final e in (l['expAddedX'] is List ? l['expAddedX'] as List : const [])) str(e)];
        if ((applied || truthy(l['expOnly'])) && addedX.isNotEmpty) {
          _setDates(p, [for (final e in getProductExpiryDates(p)) if (!addedX.contains(e) || _stillStock(p, e)) e]);
        }
        // the price it set goes back, unless it was changed since
        if (applied && puNum(l['prevPrice']) > 0 && num0(p['price']) == num0(l['salePrice'])) {
          p['price'] = l['prevPrice'];
          if (hasRetail(p) && !entrySubManual(p) && subCountOf(p) > 1) p['subPrice'] = subPriceCalc(p['price'], subCountOf(p));
        }
      }
      final rest = [for (final o in others) if (jsStr(o['id']) != id) o];
      for (final x in items.entries) {
        x.value.p['lastPurchase'] = _lastOf(x.key, rest);
      }
      // the same cancel from two phones takes the stock once
      final done = _moved(docs, cancelMoveKey(id));
      return [
        if (!done && items.isNotEmpty) ..._stockWrites(docs, items, split, mt, cancelMoveKey(id), 'pucancel', r, actor, ts),
        {'m': 'update', 'path': listPath(id), 'data': {'cancelled': true, 'cancelledAt': today, '_u': ts}},
      ];
    };

/// puApplyLines: the lines at [idxs] that were left out of the stock (and
/// not covered by the count) go in now, the list keeps that they did.
ListPlan planListApply(String id, List<int> idxs, {required String ts, required int mt, required Actor actor}) => (docs) {
      final r = docs[listPath(id)];
      if (r == null || truthy(r['deleted']) || truthy(r['del'])) throw ListRefused('القائمة غير موجودة. حدّث الصفحة.');
      if (truthy(r['cancelled'])) throw ListRefused('هذا الوارد ملغى.');
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final lines = [for (final l in puLines(r)) {...l}];
      _allRead(docs, lines.map((l) => intOf(l['pid'])));
      final items = _items(docs, lines.map((l) => intOf(l['pid'])), split);
      final done = <({int i, int pid, int before, int n})>[];
      for (final i in idxs) {
        if (i < 0 || i >= lines.length) continue;
        final l = lines[i];
        if (l['applied'] != false || truthy(l['covered'])) continue;
        final pid = intOf(l['pid']), it = items[pid];
        if (it == null) continue;
        final p = it.p;
        final before = intOf(p['qty']), n = intOf(l['qty']) + intOf(l['bonus']), cost = puNum(l['cost']);
        l['prevQty'] = before;
        l['prevCost'] = truthy(p['costPrice']) ? p['costPrice'] : 0;
        p['qty'] = before + n;
        _hint(it.hints, {...l, 'applied': true}, null);
        if (cost > 0) p['costPrice'] = tidy(cost);
        final expiry = str(l['expiry']);
        if (expiry.isNotEmpty && (_expiryPush(p, expiry) || (truthy(l['expOnly']) && truthy(l['expAdded'])))) l['expAdded'] = true;
        final xb = l['xb'] is List ? (l['xb'] as List).whereType<Map>().toList() : const <Map>[];
        if (xb.isNotEmpty) {
          final wanted = {for (final b in xb) if (str(b['expiry']).isNotEmpty) str(b['expiry'])}.toList();
          final ox = truthy(l['expOnly']) && l['expAddedX'] is List ? [for (final e in l['expAddedX'] as List) str(e)] : const <String>[];
          l['expAddedX'] = [for (final e in wanted) if (_expiryPush(p, e) || ox.contains(e)) e];
        }
        final lp = p['lastPurchase'];
        if (lp is! Map || str(r['date']).compareTo(str(lp['date'])) >= 0) {
          p['lastPurchase'] = {'supplier': r['supplier'], 'no': r['no'], 'date': r['date'], 'qty': intOf(l['qty']), 'cost': cost, 'batch': str(l['batch']), 'expiry': expiry};
        }
        done.add((i: i, pid: pid, before: before, n: n));
      }
      if (done.isEmpty) throw ListRefused('لا توجد مادة تحتاج التحديث.');
      final key = applyMoveKey(id, [for (final d in done) d.i]);
      // the same lines from two phones go in once
      if (_moved(docs, key)) throw ListRefused('حُدِّث المخزن من هذه المواد من جهاز آخر.');
      final touched = {for (final d in done) d.pid: items[d.pid]!};
      for (final d in done) {
        lines[d.i]
          ..['applied'] = true
          ..remove('expOnly');
      }
      return [
        ..._stockWrites(docs, touched, split, mt, key, 'puapply', r, actor, ts),
        for (final d in done)
          {
            'm': 'set',
            'path': 'pharmacy_log/pa_${id}_${d.i}',
            'data': {
              'at': ts,
              'by': actor.email.isEmpty ? 'غير معروف' : actor.email,
              'action': 'qty',
              'productId': d.pid,
              'name': str(items[d.pid]!.p['name']).length > 120 ? str(items[d.pid]!.p['name']).substring(0, 120) : str(items[d.pid]!.p['name']),
              'changes': [
                {'f': 'الكمية (تحديث المخزن من وارد ${str(r['no'])} - ${str(r['supplier'])})', 'from': '${d.before}', 'to': '${d.before + d.n}'}
              ],
            },
          },
        {'m': 'update', 'path': listPath(id), 'data': {'items': tidyDeep(lines), '_u': ts}},
      ];
    };

// ---------------------------------------------------------------------------
// «المردود للمذاخر» (ledger.js lgDelRet with «إعادة الكميات إلى المخزن»)

String retDelMoveKey(String id) => 'lgdel:$id';

/// What deleting a return with its stock reads: the return, its items, the
/// cost switch, the setup mark, the scan limits and the move that guards it.
List<String> retStockReads(Json e, String moveKey) => [
      'pharmacy_ledger/${jsStr(e['id'])}',
      'pharmacy/metadata',
      'pharmacy_cost/_meta',
      'pharmacy_stock/_setup',
      'pharmacy_moves/$moveKey',
      'pharmacy_moves/$moveKey#0',
      for (final pid in {for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) intOf(l['pid'])}.where((p) => p > 0)) ...[
        'pharmacy_products/$pid',
        'pharmacy_stock/$pid',
        'pharmacy_cost/$pid',
      ],
    ];

/// lgDelRet: the quantities (and the bonus) back in the stock when [stock],
/// then the return marked deleted. Items not counted yet in the setup are left.
ListPlan planRetDeleteStock(String id, {required String upd, required int mt, required Actor actor}) => (docs) {
      final e = docs['pharmacy_ledger/$id'];
      if (e == null || truthy(e['del']) || e['kind'] != 'ret') throw ListRefused('المردود غير موجود. حدّث الصفحة.');
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final setup = truthy(docs['pharmacy_stock/_setup']?['on']);
      final lines = [for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) l.cast<String, dynamic>()];
      _allRead(docs, lines.map((l) => intOf(l['pid'])));
      final items = _items(docs, lines.map((l) => intOf(l['pid'])), split);
      final touched = <int, _Item>{};
      for (final l in lines) {
        final it = items[intOf(l['pid'])];
        if (it == null || (setup && it.p['counted'] != true)) continue;
        it.p['qty'] = (puNum(it.p['qty']) + puNum(l['qty']) + puNum(l['bq'])).floor();
        touched[intOf(l['pid'])] = it;
      }
      final key = retDelMoveKey(id);
      // the same delete from two phones gives the stock back once
      final done = _moved(docs, key);
      return [
        if (!done && touched.isNotEmpty) ..._stockWrites(docs, touched, split, mt, key, 'lgdel', {'id': id, 'no': str(e['supplier'])}, actor, upd),
        {'m': 'setMerge', 'path': 'pharmacy_ledger/$id', 'data': {'del': true, 'delAt': upd, 'delBy': actor.email.isEmpty ? 'غير معروف' : actor.email, 'upd': upd, '_u': upd}},
      ];
    };

// ---------------------------------------------------------------------------
// «تسجيل مردود» (ledger.js lgrSave_): the new return, its quantities out of
// the stock when asked, the supplier added when new, in one go

String retOutMoveKey(String evId) => 'lgret:$evId';

/// One line of the return: [bq] the bonus given back too.
typedef RetLine = ({int pid, String name, int qty, double cost, int bq});

List<String> retCreateReads(String evId, List<RetLine> lines, {String? supplierId}) => [
      'pharmacy_ledger/$evId',
      'pharmacy/metadata',
      'pharmacy_cost/_meta',
      'pharmacy_stock/_setup',
      'pharmacy_moves/${retOutMoveKey(evId)}',
      'pharmacy_moves/${retOutMoveKey(evId)}#0',
      if (supplierId != null) 'pharmacy_suppliers/$supplierId',
      for (final pid in {for (final l in lines) l.pid}.where((p) => p > 0)) ...[
        'pharmacy_products/$pid',
        'pharmacy_stock/$pid',
        'pharmacy_cost/$pid',
      ],
    ];

/// [ev]: the event as the web builds it (without upd); [deduct]: «إنقاص
/// الكميات من المخزن»; [supplierId]: a new supplier's id. The same event
/// twice (two taps) is refused, the stock taken once.
ListPlan planRetCreate(Json ev, List<RetLine> lines, {required bool deduct, String? supplierId, required String upd, required int mt, required Actor actor}) => (docs) {
      final id = jsStr(ev['id']);
      if (docs['pharmacy_ledger/$id'] != null) throw ListRefused('سُجّل هذا المردود من قبل.');
      if (supplierId != null && docs['pharmacy_suppliers/$supplierId'] != null) throw ListRefused('تعذّر إضافة المذخر. أعد المحاولة.');
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final setup = truthy(docs['pharmacy_stock/_setup']?['on']);
      final by = actor.email.isEmpty ? 'غير معروف' : actor.email;
      final out = <Write>[];
      if (deduct && lines.isNotEmpty) {
        _allRead(docs, lines.map((l) => l.pid));
        final items = _items(docs, lines.map((l) => l.pid), split);
        final touched = <int, _Item>{};
        final before = <int, int>{};
        for (final l in lines) {
          final it = items[l.pid];
          if (it == null || (setup && it.p['counted'] != true)) continue;
          before.putIfAbsent(l.pid, () => intOf(it.p['qty']));
          final q = intOf(it.p['qty']) - l.qty - l.bq;
          it.p['qty'] = q < 0 ? 0 : q;
          touched[l.pid] = it;
        }
        final key = retOutMoveKey(id);
        if (!_moved(docs, key) && touched.isNotEmpty) {
          out.addAll(_stockWrites(docs, touched, split, mt, key, 'lgret', {'id': id, 'no': str(ev['supplier'])}, actor, upd));
          // logAction('qty', …) for each line, as the web's journal
          for (final l in lines) {
            final it = touched[l.pid];
            if (it == null) continue;
            out.add({
              'm': 'set',
              'path': 'pharmacy_log/lr_${id}_${l.pid}',
              'data': {
                'at': upd, 'by': by, 'action': 'qty', 'productId': l.pid, 'name': str(it.p['name']).length > 120 ? str(it.p['name']).substring(0, 120) : str(it.p['name']),
                'changes': [{'f': 'الكمية (مردود إلى ${str(ev['supplier'])})', 'from': '${before[l.pid]}', 'to': '${it.p['qty']}'}],
              },
            });
          }
        }
      }
      return [
        ...out,
        {'m': 'set', 'path': 'pharmacy_ledger/$id', 'data': {...ev, 'upd': upd, '_u': upd}},
        if (supplierId != null) {'m': 'set', 'path': 'pharmacy_suppliers/$supplierId', 'data': {'id': supplierId, 'name': str(ev['supplier']), 'phone': ''}},
      ];
    };

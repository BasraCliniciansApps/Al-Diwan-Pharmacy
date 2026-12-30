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

// ---------------------------------------------------------------------------
// «البونص»: a gift of a representative or an offer (ledger5.js lgBreqAdd,
// lgBreqDel): its quantity in the stock at no cost, and its expiry added,
// unless the item is not counted yet in the setup or «سجل فقط» was chosen.
// An edit gives back what the gift had put in, then puts in the new one.

String breqAddKey(String id, int gen) => 'breq:$id:add:$gen';
String breqRevKey(String id, int gen) => 'breq:$id:rev:$gen';

/// What saving or deleting gift [id] reads: [pids] the item it had and the one it has now.
List<String> breqReads(String id, Iterable<int> pids, {required int gen}) => [
      'pharmacy_ledger/$id',
      'pharmacy/metadata',
      'pharmacy_cost/_meta',
      'pharmacy_stock/_setup',
      for (final k in [breqAddKey(id, gen + 1), breqRevKey(id, gen)]) ...['pharmacy_moves/$k', 'pharmacy_moves/$k#0'],
      for (final pid in {...pids}.where((p) => p > 0)) ...[
        'pharmacy_products/$pid',
        'pharmacy_stock/$pid',
        'pharmacy_cost/$pid',
      ],
    ];

/// lgbStockDelta(p, -qty, …, false): what an applied gift put in, taken out.
void _breqRevert(Json p, Json e) {
  final q = intOf(p['qty']) - intOf(e['qty']);
  p['qty'] = q < 0 ? 0 : q;
  final exp = str(e['expiry']);
  if (truthy(e['expAdded']) && exp.isNotEmpty) _setDates(p, [for (final x in getProductExpiryDates(p)) if (x != exp) x]);
}

/// lgBreqAdd, in two steps as the web's two saves: [back] gives back what the
/// gift [id] had put in (its fields saved, the gift no longer in the stock);
/// then, or for a gift not in the stock, the new quantity put in when asked.
/// [gen]: the gift's round as the phone read it; [fields] as [breqFields]
/// gives them; [pid] the stock item of its name (0 for none).
ListPlan planBreqSave(String id, Json fields, {required int pid, required bool editing, int gen = 0, bool back = false, required String upd, required int mt, required Actor actor}) => (docs) {
      final ed = docs['pharmacy_ledger/$id'];
      if (editing ? (ed == null || truthy(ed['del']) || !const {'breq', 'bimp'}.contains(ed['kind'])) : ed != null) throw ListRefused(editing ? 'البونص غير موجود. حدّث الصفحة.' : 'سُجّل هذا البونص من قبل.');
      if (ed != null && intOf(ed['gen']) != gen) throw ListRefused('تغيّر هذا البونص من جهاز آخر. حدّث الصفحة وأعد المحاولة.');
      final applied = ed != null && truthy(ed['applied']) && intOf(ed['pid']) > 0;
      if (back != applied) throw ListRefused('تغيّر هذا البونص من جهاز آخر. حدّث الصفحة وأعد المحاولة.');
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final setup = truthy(docs['pharmacy_stock/_setup']?['on']);
      final by = actor.email.isEmpty ? 'غير معروف' : actor.email;
      // lgSave: a gift brought back from the trash keeps del false, without its dates
      final rec = <String, dynamic>{...?ed, if (ed == null) ...{'id': id, 'kind': 'breq', 'createdTs': upd}, ...fields, 'received': ed == null ? '' : str(ed['received'])}
        ..remove('applied')
        ..remove('setupSkip')
        ..remove('pid')
        ..remove('expAdded')
        ..remove('delAt')
        ..remove('delBy');
      if (pid > 0) rec['pid'] = pid;
      final out = <Write>[];
      Write log(String key, int p, String f, int from, int to, String name) => {
            'm': 'set',
            'path': 'pharmacy_log/lb_${id}_${key.split(':').skip(2).join('')}_$p',
            'data': {
              'at': upd, 'by': by, 'action': 'qty', 'productId': p, 'name': name.length > 120 ? name.substring(0, 120) : name,
              'changes': [{'f': f, 'from': '$from', 'to': '$to'}],
            },
          };
      if (back) {
        // lgBreqStockRevert: under the move of this round, once
        final old = intOf(ed!['pid']);
        _allRead(docs, [old]);
        final it = _items(docs, [old], split)[old];
        final key = breqRevKey(id, gen);
        if (it != null && !_moved(docs, key)) {
          final was = intOf(it.p['qty']);
          _breqRevert(it.p, ed);
          out.addAll(_stockWrites(docs, {old: it}, split, mt, key, 'breq', {'id': id, 'no': str(ed['listNo'])}, actor, upd));
          out.add(log(key, old, 'الكمية (عكس بونص ${str(ed['supplier']).isNotEmpty ? str(ed['supplier']) : str(ed['rep'])})', was, intOf(it.p['qty']), str(it.p['name'])));
        }
      } else {
        _allRead(docs, [pid]);
        final p = _items(docs, [pid].where((x) => x > 0), split)[pid];
        if (fields['stockAdd'] == true && p != null && intOf(fields['qty']) > 0) {
          if (setup && p.p['counted'] != true) {
            rec['applied'] = false;
            rec['setupSkip'] = true;
          } else {
            final key = breqAddKey(id, gen + 1);
            final exp = str(fields['expiry']);
            var added = false;
            // put in already from another phone: the stock not twice
            if (!_moved(docs, key)) {
              final was = intOf(p.p['qty']);
              p.p['qty'] = was + intOf(fields['qty']);
              added = exp.isNotEmpty && _expiryPush(p.p, exp);
              out.addAll(_stockWrites(docs, {pid: p}, split, mt, key, 'breq', {'id': id, 'no': str(fields['listNo'])}, actor, upd));
              final from = str(fields['supplier']).isNotEmpty ? str(fields['supplier']) : (str(fields['rep']).isNotEmpty ? 'مندوب ${str(fields['rep'])}' : '');
              out.add(log(key, pid, 'الكمية (بونص $from)', was, intOf(p.p['qty']), str(p.p['name'])));
            }
            rec['gen'] = gen + 1;
            rec['applied'] = true;
            rec['expAdded'] = added;
          }
        }
      }
      return [
        ...out,
        {'m': 'set', 'path': 'pharmacy_ledger/$id', 'data': {...rec, 'upd': upd, '_u': upd}},
      ];
    };

/// lgBreqDel: what the gift put in taken out of the stock, then the gift marked deleted.
ListPlan planBreqDelete(String id, {required String upd, required int mt, required Actor actor}) => (docs) {
      final e = docs['pharmacy_ledger/$id'];
      if (e == null || truthy(e['del']) || !const {'breq', 'bimp'}.contains(e['kind'])) throw ListRefused('البونص غير موجود. حدّث الصفحة.');
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final pid = truthy(e['applied']) ? intOf(e['pid']) : 0;
      final by = actor.email.isEmpty ? 'غير معروف' : actor.email;
      _allRead(docs, [pid]);
      final items = _items(docs, [pid].where((p) => p > 0), split);
      final out = <Write>[];
      final it = items[pid];
      if (it != null) {
        final key = breqRevKey(id, intOf(e['gen']));
        final was = intOf(it.p['qty']);
        _breqRevert(it.p, e);
        if (!_moved(docs, key)) {
          out.addAll(_stockWrites(docs, {pid: it}, split, mt, key, 'breq', {'id': id, 'no': str(e['listNo'])}, actor, upd));
          out.add({
            'm': 'set',
            'path': 'pharmacy_log/lb_${id}_rev${intOf(e['gen'])}_$pid',
            'data': {
              'at': upd, 'by': by, 'action': 'qty', 'productId': pid, 'name': str(it.p['name']).length > 120 ? str(it.p['name']).substring(0, 120) : str(it.p['name']),
              'changes': [{'f': 'الكمية (عكس بونص ${str(e['supplier']).isNotEmpty ? str(e['supplier']) : str(e['rep'])})', 'from': '$was', 'to': '${it.p['qty']}'}],
            },
          });
        }
      }
      return [
        ...out,
        {'m': 'setMerge', 'path': 'pharmacy_ledger/$id', 'data': {'del': true, 'delAt': upd, 'delBy': by, 'upd': upd, '_u': upd}},
      ];
    };

/// lgBreqDelImported: the old requests imported from Excel deleted for good
/// (never one entered by hand); [ids] as read.
ListPlan planBreqDeleteImported(List<String> ids) => (docs) => [
      for (final id in ids)
        if (docs['pharmacy_ledger/$id'] case final e? when e['kind'] == 'breq' && truthy(e['imp'])) {'m': 'delete', 'path': 'pharmacy_ledger/$id', 'data': <String, dynamic>{}},
    ];

// ---------------------------------------------------------------------------
// «المناقلة بين الصيدليات» (ledger3.js lgxSave_ for 'xfer', lgDelEvent): a
// transfer with its quantities out of the stock (sent) or in (received), a
// payment; deleting one, its stock given back when asked

String xferMoveKey(String evId) => 'lgx:$evId';

/// The same transfer saved again (a save whose answer was lost): it is there.
const xferTwice = 'سُجّلت هذه المناقلة من قبل.';
String xferDelMoveKey(String id) => 'lgdel:$id';

/// One line of a transfer: [part] counts parts of the item, not packs.
typedef XLine = ({int pid, String name, int qty, double cost, String expiry, bool part});

/// What saving or deleting a transfer reads: the event, its items, the cost
/// switch, the setup mark, the scan limits and the move that guards it.
List<String> xferReads(String evId, Iterable<int> pids, {required String moveKey}) => [
      'pharmacy_ledger/$evId',
      'pharmacy/metadata',
      'pharmacy_cost/_meta',
      'pharmacy_stock/_setup',
      'pharmacy_moves/$moveKey',
      'pharmacy_moves/$moveKey#0',
      for (final pid in {...pids}.where((p) => p > 0)) ...[
        'pharmacy_products/$pid',
        'pharmacy_stock/$pid',
        'pharmacy_cost/$pid',
      ],
    ];

/// lgxApplyQty: [n] packs, or parts when [part] (the packs opened as needed);
/// never below nothing.
void xferApplyQty(Json p, int n, bool part, int sign) {
  final sc = subCountOf(p);
  if (part && sc > 0) {
    final u = intOf(p['qty']) * sc + intOf(p['loose']) + sign * n;
    final v = u < 0 ? 0 : u;
    p['qty'] = v ~/ sc;
    p['loose'] = v % sc;
  } else {
    final q = intOf(p['qty']) + sign * n;
    p['qty'] = q < 0 ? 0 : q;
  }
}

/// lgxSave_ for a transfer or an item written off ('exp'): [ev] as the web
/// builds it (without upd); [touch] «تعديل المخزن» / «إنقاص الكميات»: sent or
/// written off takes the quantities out (written off, its date too), received
/// puts them in with their dates. The same one twice (two taps) is refused,
/// the stock moved once.
ListPlan planXferCreate(Json ev, List<XLine> lines, {required bool touch, required String upd, required int mt, required Actor actor}) => (docs) {
      final id = jsStr(ev['id']);
      if (docs['pharmacy_ledger/$id'] != null) throw ListRefused(xferTwice);
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final setup = truthy(docs['pharmacy_stock/_setup']?['on']);
      final by = actor.email.isEmpty ? 'غير معروف' : actor.email;
      final out = <Write>[];
      final isX = ev['kind'] == 'xfer';
      final ph = str(ev['pharmacy']), dec = !isX || ev['dir'] == 'out';
      final what = isX ? ph : str(ev['reason']);
      if (touch && lines.isNotEmpty) {
        _allRead(docs, lines.map((l) => l.pid));
        final items = _items(docs, lines.map((l) => l.pid), split);
        final touched = <int, _Item>{};
        final before = <int, int>{};
        for (final l in lines) {
          final it = items[l.pid];
          if (it == null || (setup && it.p['counted'] != true)) continue;
          before.putIfAbsent(l.pid, () => intOf(it.p['qty']));
          xferApplyQty(it.p, l.qty, l.part, dec ? -1 : 1);
          if (!isX && l.expiry.isNotEmpty && getProductExpiryDates(it.p).contains(l.expiry)) _setDates(it.p, [for (final e in getProductExpiryDates(it.p)) if (e != l.expiry) e]);
          if (!dec && l.expiry.isNotEmpty) _expiryPush(it.p, l.expiry);
          touched[l.pid] = it;
        }
        final key = xferMoveKey(id);
        if (!_moved(docs, key) && touched.isNotEmpty) {
          out.addAll(_stockWrites(docs, touched, split, mt, key, 'lgx', {'id': id, 'no': what}, actor, upd));
          // logAction('qty', …) for each line, as the web's journal
          final label = isX ? 'الكمية (${dec ? 'مناقلة إلى ' : 'مناقلة من '}$ph)' : 'الكمية ($what)';
          for (final (i, l) in lines.indexed) {
            final it = touched[l.pid];
            if (it == null) continue;
            out.add({
              'm': 'set',
              'path': 'pharmacy_log/lx_${id}_${l.pid}${i > 0 ? '_$i' : ''}',
              'data': {
                'at': upd, 'by': by, 'action': 'qty', 'productId': l.pid, 'name': str(it.p['name']).length > 120 ? str(it.p['name']).substring(0, 120) : str(it.p['name']),
                'changes': [{'f': label, 'from': '${before[l.pid]}', 'to': '${it.p['qty']}'}],
              },
            });
          }
        }
      }
      return [
        ...out,
        {'m': 'set', 'path': 'pharmacy_ledger/$id', 'data': {...ev, 'upd': upd, '_u': upd}},
      ];
    };

/// lgxSave_ with editId: an item written off edited; its stock stays as it
/// was, its id, entry time, stock mark and first amount kept.
ListPlan planExpEdit(Json ev, {required String upd}) => (docs) {
      final id = jsStr(ev['id']);
      final old = docs['pharmacy_ledger/$id'];
      if (old == null || truthy(old['del']) || old['kind'] != 'exp') throw ListRefused('السجل غير موجود. حدّث الصفحة.');
      return [
        {
          'm': 'set',
          'path': 'pharmacy_ledger/$id',
          'data': {
            ...ev,
            'stockApplied': truthy(old['stockApplied']),
            'createdTs': str(old['createdTs']).isNotEmpty ? old['createdTs'] : upd,
            if (old.containsKey('oldAmount')) 'oldAmount': old['oldAmount'],
            'upd': upd,
            '_u': upd,
          },
        },
      ];
    };

/// lgDelEvent: a transfer or a payment marked deleted; with [reverse] the
/// stock it moved goes back (a sent one's quantities and dates back in, a
/// received one's out). Items not counted yet in the setup are left.
ListPlan planXferDelete(String id, {required bool reverse, required String upd, required int mt, required Actor actor}) => (docs) {
      final e = docs['pharmacy_ledger/$id'];
      if (e == null || truthy(e['del']) || !const {'xfer', 'xpay', 'exp'}.contains(e['kind'])) throw ListRefused('السجل غير موجود. حدّث الصفحة.');
      final out = <Write>[];
      final lines = [for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) l.cast<String, dynamic>()];
      if (reverse && (e['kind'] == 'xfer' || e['kind'] == 'exp') && truthy(e['stockApplied']) && lines.isNotEmpty) {
        final split = docs['pharmacy_cost/_meta']?['on'] == true;
        final setup = truthy(docs['pharmacy_stock/_setup']?['on']);
        _allRead(docs, lines.map((l) => intOf(l['pid'])));
        final items = _items(docs, lines.map((l) => intOf(l['pid'])), split);
        final wasDec = e['kind'] == 'exp' || e['dir'] == 'out';
        final touched = <int, _Item>{};
        for (final l in lines) {
          final it = items[intOf(l['pid'])];
          if (it == null || (setup && it.p['counted'] != true)) continue;
          xferApplyQty(it.p, intOf(l['qty']), l['unit'] == 'part', wasDec ? 1 : -1);
          if (wasDec && str(l['expiry']).isNotEmpty) _expiryPush(it.p, str(l['expiry']));
          touched[intOf(l['pid'])] = it;
        }
        final key = xferDelMoveKey(id);
        // the same delete from two phones moves the stock once
        if (!_moved(docs, key) && touched.isNotEmpty) out.addAll(_stockWrites(docs, touched, split, mt, key, 'lgdel', {'id': id, 'no': str(e['pharmacy']).isNotEmpty ? str(e['pharmacy']) : str(e['reason'])}, actor, upd));
      }
      return [
        ...out,
        {'m': 'setMerge', 'path': 'pharmacy_ledger/$id', 'data': {'del': true, 'delAt': upd, 'delBy': actor.email.isEmpty ? 'غير معروف' : actor.email, 'upd': upd, '_u': upd}},
      ];
    };

// A NEW purchase list: purchase.js puSave0 (new, not a gift; a line's «مردود»
// opens the return form after the save, as the web's) with what data.js saveProductsDelta writes for
// its items (btPrepare, splitProduct). Nothing is redesigned: the web edits and
// cancels such a list from the fields written here.
//
// The draft has the shape of the web's `pu`:
//   {uid, supplier, no, date, stmt, useEntry, cash, returnAmt, paid, notes,
//    items: [{pid, qty, q0?, bonus, cost, expiry, batch, xb: [{q, expiry, batch}],
//             pmode?, pmarkup?, pprice?, bc?, rsc?, rst?, rsp?, ret?}]}
// (with extra batches `q0` is the first batch and `qty` is not used).
import 'dart:convert';

import 'discount.dart';
import 'js.dart';
import 'merge.dart';
import 'new_item.dart' show partSizeCalc;
import 'pricing.dart';
import 'purchases.dart';
import 'sale/writes.dart';
import 'stock.dart';

/// Lines one list may have from the phone (one transaction).
const maxEntryLines = 100;

/// The list cannot be saved as it is.
class EntryBlocked extends SaleBlocked {
  EntryBlocked(super.message);
}

/// The server already has a list under this draft's id.
class EntryExists extends EntryBlocked {
  EntryExists() : super('هذه القائمة محفوظة سلفاً.');
}

String purchaseId(Json draft) => 'pu${draft['uid']}';
String purchaseMove(Json draft) => 'pu:pu${draft['uid']}:${draft['uid']}';

List<Json> draftItems(Json draft) => [for (final x in (draft['items'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
List<Json> _extra(Json it) => [for (final x in (it['xb'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];

/// puSyncQty: the line's quantity over all its batches.
int entryQty(Json it) {
  final xb = _extra(it);
  return xb.isEmpty ? intOf(it['qty']) : intOf(it['q0']) + xb.fold(0, (s, b) => s + intOf(b['q']));
}

/// A negative or unreadable cost, or a count that is not a whole number, in
/// any line: the message names the item ([name] by its id). Null: all can be read.
String? entryProblem(Json draft, String Function(int pid) name) {
  final whole = RegExp(r'^\d{1,8}$');
  bool count(Object? v) => str(v).isEmpty || whole.hasMatch(str(v));
  for (final it in draftItems(draft)) {
    final xb = _extra(it);
    final cost = str(it['cost']);
    final value = cost.isEmpty ? 0.0 : double.tryParse(cost);
    final wrong = value == null || !value.isFinite || value < 0
        ? 'سعر الشراء يجب أن يكون رقماً غير سالب'
        : !count(xb.isEmpty ? it['qty'] : it['q0'])
            ? 'العدد يجب أن يكون رقماً صحيحاً'
            : !count(it['bonus'])
                ? 'البونص يجب أن يكون رقماً صحيحاً'
                : xb.any((b) => !count(b['q']))
                    ? 'عدد الدفعة الإضافية يجب أن يكون رقماً صحيحاً'
                    : null;
    if (wrong != null) return '$wrong: ${name(intOf(it['pid']))}';
  }
  return null;
}

/// puEffCost: with the bonus counted into the cost («احتساب البونص من الكلفة»)
/// a piece costs (count × cost) ÷ (count + bonus); the list's total does not change.
double entryEffCost(Json it) {
  final q = entryQty(it), b = intOf(it['bonus']);
  final c = floatOf(it['cost']);
  return truthy(it['bc']) && b > 0 && q > 0 && c > 0 ? jsRound(c * q / (q + b) * 100) / 100 : c;
}

/// puRC / puRT / puRP: the parts, the part's size and its price on a line.
Object entryParts(Json it, Map p) => it['rsc'] ?? (subCountOf(p) > 0 ? subCountOf(p) : '');
String entryPartSize(Json it, Map p) {
  final typed = str(it['rst']);
  if (typed.isNotEmpty) return typed;
  final auto = partSizeCalc(str(p['meta']), intOf(entryParts(it, p)));
  return auto.isNotEmpty ? auto : str(p['subType']);
}

Object entryPartPrice(Json it, Map p) => it['rsp'] ?? (entrySubManual(p) ? p['subPrice'] : '');

/// puSubManual: the saved part price was typed by hand.
bool entrySubManual(Map p) => _subManual(Map<String, dynamic>.from(p));

/// puLooksBonus: every line only bonus (no count), no statement and no return.
bool entryLooksBonus(Json rec) {
  final lines = [for (final l in (rec['items'] as List? ?? const [])) (l as Map)];
  return !truthy(rec['gift']) && !truthy(rec['stmt']) && !(floatOf(rec['returnAmt']) > 0) && lines.isNotEmpty &&
      lines.every((l) => intOf(l['qty']) == 0 && intOf(l['bonus']) > 0 && !(floatOf(l['ret']) > 0));
}

double entryTotal(Json draft) => draftItems(draft).fold(0.0, (s, it) => s + entryQty(it) * floatOf(it['cost']));

/// puPM / puMk: the pricing of this line.
String entryMode(Json it, Map p) => truthy(it['pmode']) ? jsStr(it['pmode']) : (const ['syndicate', 'percent', 'free'].contains(p['pricing']) ? jsStr(p['pricing']) : 'manual');

Object entryMarkup(Json it, Map p) =>
    it['pmarkup'] != null && it['pmarkup'] != '' ? it['pmarkup'] as Object : (p['pricing'] == 'percent' && p['markupPct'] != null ? p['markupPct'] as Object : '');

/// puNewPriceOf: the sell price this line will set (0: no change).
num entryNewPrice(Json it, Map p, Json pricing) {
  final cost = entryEffCost(it);
  final mode = entryMode(it, p);
  if (mode == 'percent') return cost > 0 ? markupCalc(cost, floatOf(entryMarkup(it, p)), pricing) : 0;
  if (mode == 'syndicate') return cost > 0 ? ((syndCalc(cost, pricing)?['price'] as num?) ?? 0) : 0;
  return floatOf(it['pprice']) > 0 ? tidy(floatOf(it['pprice'])) : 0;
}

/// Setup mode leaves the quantity of an item that was never counted.
bool _setupSkip(Map p, bool setupMode) => setupMode && p['counted'] != true;

/// puPriceReview: items whose price changes while old, unpriced stock is there.
List<({int pid, Json product, num oldPrice, num newPrice})> priceCandidates(Json draft, Json? Function(int pid) product, Json pricing, bool setupMode) {
  final out = <({int pid, Json product, num oldPrice, num newPrice})>[];
  for (final it in draftItems(draft)) {
    final pid = intOf(it['pid']);
    final p = product(pid);
    if (p == null || _setupSkip(p, setupMode) || out.any((c) => c.pid == pid)) continue;
    final was = num0(p['price']), price = entryNewPrice(it, p, pricing);
    if (!(was > 0) || !(price > 0) || jsRound(was) == jsRound(price)) continue;
    if (!hasUnits(p)) continue;
    final batches = getBatches(p);
    if (batches.isEmpty || batches.any((b) => b['legacy'] != null) || !batches.any((b) => !(num0(b['pr']) > 0))) continue;
    out.add((pid: pid, product: p, oldPrice: tidy(was), newPrice: price));
  }
  return out;
}

/// puStampOld: the current price goes onto the batches that have none.
void _stampOld(Json p, num price) {
  if (!(price > 0)) return;
  final batches = getBatches(p);
  if (batches.isEmpty || batches.any((b) => b['legacy'] != null) || !batches.any((b) => !(num0(b['pr']) > 0))) return;
  final keep = dateRows(btDateOnly(p)).where((x) => !batches.any((a) => a['e'] == x['e']));
  _btApply(p, [for (final b in batches) num0(b['pr']) > 0 ? b : {...b, 'pr': jsRound(price)}, ...keep]);
}

void _btApply(Json p, Iterable<Map> rows) {
  final bt = btFromArr(rows);
  p['bt'] = bt;
  final ds = {for (final k in bt.keys) if (btDate(k).isNotEmpty) btDate(k)}.toList()..sort();
  p['expiryDates'] = ds;
  p['expiryDate'] = ds.isEmpty ? '' : ds.first;
}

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

/// puBatchMap: the line's quantity by expiry date.
Map<String, int> _batchMap(Json line) {
  final xb = [for (final b in _extra(line)) if (intOf(b['q']) > 0) b];
  final total = intOf(line['qty']) + intOf(line['bonus']);
  final extra = xb.fold(0, (s, b) => s + intOf(b['q']));
  final m = <String, int>{str(line['expiry']): total > extra ? total - extra : 0};
  for (final b in xb) {
    m.update(str(b['expiry']), (v) => v + intOf(b['q']), ifAbsent: () => intOf(b['q']));
  }
  return m..removeWhere((_, q) => q == 0);
}

/// puSubManual.
bool _subManual(Json p) {
  if (!hasRetail(p) || !(floatOf(p['subPrice']) > 0)) return false;
  final state = subManualState(p);
  if (state != null) return state;
  final sp = floatOf(p['subPrice']), count = subCountOf(p);
  return !(jsRound(floatOf(p['price']) / count) == sp || subPriceCalc(p['price'], count) == sp);
}

String _same(Object? v) {
  Object? canon(Object? x) {
    if (x is Map) return {for (final k in [for (final k in x.keys) '$k']..sort()) k: canon(x[k])};
    if (x is List) return [for (final y in x) canon(y)];
    return x is num ? tidy(x) : x;
  }

  return jsonEncode(canon(v));
}

Write _w(String m, String path, Map data) => {'m': m, 'path': path, 'data': tidyDeep(data)};

String _clip(String s, int n) => s.length > n ? s.substring(0, n) : s;

/// What the save reads inside its transaction.
List<String> entryReads(Json draft, {String? supplierId}) => [
      'pharmacy_purchases/${purchaseId(draft)}',
      if (supplierId != null) 'pharmacy_suppliers/$supplierId',
      ...entryItemPaths(draft),
      'pharmacy_stock/_setup',
      'pharmacy_cost/_meta',
      'pharmacy/metadata',
    ];

List<String> entryItemPaths(Json draft) => [
      for (final it in draftItems(draft))
        for (final c in const ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost']) '$c/${intOf(it['pid'])}',
    ];

/// Everything one new list writes, onto the server copies in [docs]. All of it
/// goes in one transaction.
///
/// [seq] is the list's number in its month (cash has none); [supplierId] is set
/// when the supplier is new; [keepOrReplace] is the price review.
List<Write> buildPurchase({
  required Json draft,
  required Map<String, Json?> docs,
  required Map<int, String> keepOrReplace,
  required int seq,
  required String? supplierId,
  required String createdTs,
  required int mt,
  required Actor actor,
  required String Function(Json product) dispName,
  List<int> noExpiry = const [],
}) {
  final id = purchaseId(draft), uid = str(draft['uid']);
  if (docs['pharmacy_purchases/$id'] != null) throw EntryExists();
  if (supplierId != null && docs['pharmacy_suppliers/$supplierId'] != null) throw EntryBlocked('تعذّر إضافة المذخر. أعد المحاولة.');
  final supplier = str(draft['supplier']).trim(), no = str(draft['no']).trim(), date = str(draft['date']);
  final items = draftItems(draft);
  if (supplier.isEmpty) throw EntryBlocked('اكتب اسم المذخر');
  if (no.isEmpty) throw EntryBlocked('اكتب رقم فاتورة المذخر');
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) throw EntryBlocked('اختر التاريخ');
  if (items.isEmpty) throw EntryBlocked('أضف مادة واحدة على الأقل');
  if (items.length > maxEntryLines) throw EntryBlocked('القائمة أطول من $maxEntryLines مادة. تُدخل من التطبيق الحالي.');
  if (items.map((it) => intOf(it['pid'])).toSet().length != items.length) throw EntryBlocked('المادة مكررة في القائمة');
  final unreadable = entryProblem(draft, (pid) => str(docs['pharmacy_products/$pid']?['name']));
  if (unreadable != null) throw EntryBlocked(unreadable);
  if (items.any((it) => !(entryQty(it) > 0 || intOf(it['bonus']) > 0))) throw EntryBlocked('اكتب عدد كل مادة');
  final total = entryTotal(draft);
  final cash = truthy(draft['cash']);
  final typed = floatOf(draft['paid']);
  // «مبلغ الاسترجاع»: the net is what is owed (puNetOf)
  final ret = floatOf(draft['returnAmt']);
  if (ret < 0 || !ret.isFinite) throw EntryBlocked('مبلغ الاسترجاع يجب أن يكون رقماً غير سالب');
  if (ret > total + 1e-6) throw EntryBlocked('مبلغ الاسترجاع أكبر من مجموع الفاتورة');
  final net = total - ret > 0 ? total - ret : 0.0;

  final meta = docs['pharmacy/metadata'] ?? const <String, dynamic>{};
  final pricing = normPricingCfg(meta['pricingCfg']);
  final scan = scanCfg(meta['scan']);
  final setupMode = docs['pharmacy_stock/_setup']?['on'] == true;
  final split = docs['pharmacy_cost/_meta']?['on'] == true;

  Json product(int pid) {
    final pub = docs['pharmacy_products/$pid'], stock = docs['pharmacy_stock/$pid'];
    if (pub == null || stock == null) throw EntryBlocked('مادة في القائمة لم تعد موجودة');
    final p = mergeProduct(pub, stock, docs['pharmacy_cost/$pid']);
    return p;
  }

  final merged = {for (final it in items) intOf(it['pid']): product(intOf(it['pid']))};
  for (final c in priceCandidates(draft, (pid) => merged[pid], pricing, setupMode)) {
    if (!keepOrReplace.containsKey(c.pid)) throw EntryBlocked('تغيّر سعر مادة أو مخزونها. أعد الحفظ.');
  }

  final lines = <Json>[];
  final writes = <Write>[];
  final moveLines = <Json>[];
  final logs = <Write>[];
  for (final it in items) {
    final pid = intOf(it['pid']);
    final old = merged[pid]!;
    final pub = docs['pharmacy_products/$pid']!, stock = docs['pharmacy_stock/$pid']!;
    final p = <String, dynamic>{...old};
    final n = entryQty(it), bonus = intOf(it['bonus']);
    final cost = floatOf(it['cost']), ecost = entryEffCost(it), isBc = truthy(it['bc']) && bonus > 0 && ecost != cost;
    final expiry = str(it['expiry']);
    final xb = [
      for (final b in _extra(it))
        if (intOf(b['q']) > 0) <String, dynamic>{'q': intOf(b['q']), 'expiry': str(b['expiry']), 'batch': str(b['batch']).trim()}
    ];
    final wasManual = _subManual(p);
    final line = <String, dynamic>{
      'pid': pid,
      'name': dispName(p),
      'qty': n,
      'bonus': bonus,
      'cost': cost,
      'expiry': expiry,
      'batch': str(it['batch']).trim(),
      'prevQty': intOf(p['qty']),
      'prevCost': truthy(p['costPrice']) ? p['costPrice'] : 0,
      'expAdded': false,
    };
    if (isBc) {
      // the bonus counted into the cost: not in the bonus record nor its profits
      line['bc'] = true;
      line['ecost'] = ecost;
    }
    final applied = !_setupSkip(p, setupMode);
    if (!applied) line['setupSkip'] = true;
    line['applied'] = applied;
    final wasPrice = num0(p['price']);
    final decision = applied ? keepOrReplace[pid] : null;
    if (decision == 'keep') _stampOld(p, wasPrice);
    if (xb.isNotEmpty) line['xb'] = xb;
    // cost and sell price are kept even when setup mode leaves the quantity
    if (ecost > 0) p['costPrice'] = tidy(ecost);
    final mode = entryMode(it, p);
    if (mode == 'percent') {
      final markup = floatOf(entryMarkup(it, p));
      p['pricing'] = 'percent';
      p['markupPct'] = tidy(markup);
      if (ecost > 0) p['price'] = markupCalc(ecost, markup, pricing);
    } else if (mode == 'syndicate') {
      p['markupPct'] = null;
      p['pricing'] = 'syndicate';
      if (ecost > 0) p['price'] = (syndCalc(ecost, pricing)!['price'] as num);
    } else {
      p['markupPct'] = null;
      p['pricing'] = mode == 'free' ? 'free' : 'manual';
      if (floatOf(it['pprice']) > 0) p['price'] = tidy(floatOf(it['pprice']));
    }
    final price = num0(p['price']);
    line['salePrice'] = tidy(price);
    if (applied && wasPrice > 0 && wasPrice != price) line['prevPrice'] = tidy(wasPrice);
    if (decision != null) line['prDec'] = decision;
    final wanted = {for (final b in xb) if (str(b['expiry']).isNotEmpty) str(b['expiry'])}.toList();
    var hints = const <String, int>{};
    if (!applied) {
      line['bonusSale'] = isBc ? 0 : tidy(bonus * price);
      // the date is real even when the quantity waits for the first count
      if (expiry.isNotEmpty && _expiryPush(p, expiry)) line['expAdded'] = true;
      final added = [for (final e in wanted) if (_expiryPush(p, e)) e];
      if (added.isNotEmpty) line['expAddedX'] = added;
      if (line['expAdded'] == true || added.isNotEmpty) line['expOnly'] = true;
    } else {
      final q = intOf(p['qty']) + n + bonus;
      p['qty'] = q < 0 ? 0 : q;
      hints = _batchMap(line);
      if (it.containsKey('rsc') || it.containsKey('rst') || it.containsKey('rsp')) {
        // the parts, edited on the card (puRC, puRT, puRP)
        final rc = jsRound(floatOf(entryParts(it, old)));
        if (rc > 1) {
          p['subCount'] = rc;
          p['subType'] = entryPartSize(it, old);
          final man = floatOf(entryPartPrice(it, old));
          p['subManual'] = man > 0 ? (floatOf(p['price']) > 0 ? p['price'] : true) : false;
          p['subPrice'] = man > 0 ? tidy(man) : subPriceCalc(p['price'], rc);
        } else {
          p['subCount'] = '';
          p['subPrice'] = '';
          p['subManual'] = false;
          p['loose'] = 0;
        }
      } else if (hasRetail(p) && !wasManual && subCountOf(p) > 1) {
        p['subPrice'] = subPriceCalc(p['price'], subCountOf(p));
      }
      line['bonusSale'] = isBc ? 0 : tidy(bonus * price);
      if (expiry.isNotEmpty && _expiryPush(p, expiry)) line['expAdded'] = true;
      if (xb.isNotEmpty) line['expAddedX'] = [for (final e in wanted) if (_expiryPush(p, e)) e];
      final last = p['lastPurchase'];
      if (last is! Map || date.compareTo(str(last['date'])) >= 0) {
        p['lastPurchase'] = {'supplier': supplier, 'no': no, 'date': date, 'qty': n, 'cost': cost, 'batch': line['batch'], 'expiry': expiry};
      }
    }
    lines.add(line);

    // «بلا تاريخ فعلاً» goes once a date is entered
    final noExpiryOver = truthy(p['noExp']) && expiry.trim().isNotEmpty;
    final mtSet = items.length <= 25;

    // data.js deltaFromSnap
    final dq = intOf(p['qty']) - intOf(old['qty']);
    final was = getProductExpiryDates(old);
    final added = [for (final d in getProductExpiryDates(p)) if (!was.contains(d)) d];
    final costChanged = _same(truthy(old['costPrice']) ? old['costPrice'] : 0) != _same(truthy(p['costPrice']) ? p['costPrice'] : 0);
    final lastChanged = _same(old['lastPurchase']) != _same(p['lastPurchase']);

    // data.js btPrepare
    var btOut = false;
    if (p['bt'] is Map || hints.isNotEmpty) {
      if (p['bt'] is! Map) {
        final cur = {'qty': stock['qty'], 'loose': stock['loose'], 'subCount': p['subCount'], 'expiryDates': stock['expiryDates'], 'expiryDate': stock['expiryDate']};
        final base = getBatches(cur);
        p['bt'] = btFromArr([...base, if (base.isEmpty) ...dateRows(getProductExpiryDates(cur))]);
      }
      final sc = btSc(p);
      final bt = <String, dynamic>{for (final x in (p['bt'] as Map).entries) '${x.key}': x.value is Map ? Map<String, dynamic>.from(x.value as Map) : <String, dynamic>{}};
      p['bt'] = bt;
      for (final h in hints.entries) {
        final b = (bt[btKey(h.key)] ??= <String, dynamic>{'q': 0, 'l': 0}) as Map<String, dynamic>;
        final units = intOf(b['q']) * sc + (sc > 1 ? intOf(b['l']) : 0) + h.value * sc;
        final u = units < 0 ? 0 : units;
        b['q'] = u ~/ sc;
        b['l'] = sc > 1 ? u % sc : 0;
        if (u > 0) b.remove('d');
      }
      final arr = getBatches(p, surplusTo: added.isEmpty ? null : added.first);
      final keep = dateRows([...btDateOnly(p), ...added]).where((x) => !arr.any((a) => a['e'] == x['e']));
      _btApply(p, [...arr, ...keep]);
      btOut = true;
    }

    // data.js partNorm, subManualNorm
    if (hasRetail(p) && !RegExp(r'^\d+(\.\d+)?$').hasMatch(str(p['subType']).trim())) {
      final v = partSizeCalc(str(p['meta']), subCountOf(p));
      if (v.isNotEmpty && str(p['subType']).trim() != v) p['subType'] = v;
    }
    final manual = p['subManual'];
    if (manual is num && manual > 0 && manual != floatOf(p['price'])) {
      p['subManual'] = false;
      if (hasRetail(p)) p['subPrice'] = subPriceCalc(p['price'], subCountOf(p));
    }

    // the product: only what changed
    final pubData = <String, dynamic>{};
    for (final k in const ['price', 'pricing', 'subCount', 'subPrice', 'subManual', 'subType']) {
      if (p.containsKey(k) && _same(p[k]) != _same(old[k])) pubData[k] = p[k];
    }
    if (noExpiryOver) pubData['noExp'] = deleteField;
    // «بلا تاريخ فعلاً», ticked when the list was saved without a date
    if (noExpiry.contains(pid) && !truthy(p['noExp'])) pubData['noExp'] = true;
    // puAddProduct: an archived item that comes in a new list is shown again
    if (truthy(p['arch'])) {
      pubData['arch'] = false;
      p['arch'] = false;
    }
    final inStock = intOf(p['qty']) > 0 || intOf(p['loose']) > 0;
    if (inStock != pub['inStock']) pubData['inStock'] = inStock;
    final limit = scLimitFor(p, scan);
    if (limit != null && (pub['dlim'] == null || num0(pub['dlim']) != limit)) pubData['dlim'] = limit;
    if (mtSet) pubData['mt'] = mt;
    // data.js stampMeta: newer item data must not lose to an older WhatsApp file
    if (pubData.keys.any((k) => k != 'inStock' && k != 'dlim')) pubData['metaUpdatedAt'] = mt;
    if (pubData.isNotEmpty) writes.add(_w('update', 'pharmacy_products/$pid', {...pubData, '_su': serverTs}));

    // the cost document, or the cost fields of the stock document
    if (split) {
      writes.add(_w('setMerge', 'pharmacy_cost/$pid', {
        'id': pid,
        for (final k in costFields)
          if (p.containsKey(k)) k: p[k],
        '_su': serverTs,
      }));
    }
    final u = <String, dynamic>{'id': pid};
    if (dq != 0) u['qty'] = increment(dq);
    if (intOf(p['loose']) != intOf(old['loose'])) u['loose'] = intOf(p['loose']);
    if (!split) {
      if (costChanged) {
        u['costPrice'] = p['costPrice'];
        if (p.containsKey('markupPct')) u['markupPct'] = p['markupPct'] ?? deleteField;
      }
      if (lastChanged) u['lastPurchase'] = p['lastPurchase'];
    }
    if (btOut) {
      final dates = getProductExpiryDates(p);
      u['expiryDates'] = dates;
      u['expiryDate'] = dates.isEmpty ? '' : dates.first;
      final bm = <String, dynamic>{
        for (final x in (p['bt'] as Map).entries)
          '${x.key}': {
            'q': (x.value as Map)['q'],
            'l': (x.value as Map)['l'],
            'd': truthy((x.value as Map)['d']) ? 1 : deleteField,
            'pr': num0((x.value as Map)['pr']) > 0 ? (x.value as Map)['pr'] : deleteField,
          }
      };
      final cur = stock['bt'];
      if (cur is Map) {
        for (final k in cur.keys) {
          if (!bm.containsKey(k)) bm['$k'] = deleteField;
        }
      }
      u['bt'] = bm;
    } else if (added.isNotEmpty) {
      final dates = getProductExpiryDates(p);
      u['expiryDates'] = dates;
      u['expiryDate'] = dates.first;
    }
    writes.add(_w('setMerge', 'pharmacy_stock/$pid', {...u, '_su': serverTs}));

    final q = intOf(p['qty']);
    moveLines.add({'p': pid, 'dq': dq, 'dl': 0, 'q': q, 'l': intOf(p['loose']), 'countedQty': q, 'systemQtyAtCount': q - dq});
    if (applied) {
      final before = intOf(line['prevQty']);
      logs.add(_w('set', 'pharmacy_log/pu_${uid}_$pid', {
        'at': createdTs,
        'by': actor.email.isEmpty ? 'غير معروف' : actor.email,
        'action': 'qty',
        'productId': pid,
        'name': _clip(str(p['name']), 120),
        'changes': [
          {'f': 'الكمية (وارد $no - $supplier)', 'from': '$before', 'to': '${before + n + bonus}'}
        ],
      }));
    }
  }

  final paid = cash ? net : (typed > 0 ? (typed < net ? typed : net) : 0.0);
  final looksBonus = entryLooksBonus({'stmt': draft['stmt'], 'returnAmt': ret, 'items': [for (var i = 0; i < lines.length; i++) {...lines[i], 'ret': items[i]['ret']}]});
  final rec = <String, dynamic>{
    'id': id,
    if (!cash && !looksBonus) 'seq': seq,
    'stmt': truthy(draft['stmt']),
    'useEntry': truthy(draft['useEntry']),
    'cash': cash,
    'supplier': supplier,
    'no': no,
    'date': date,
    'items': lines,
    'returnAmt': ret == 0 ? 0 : ret,
    'paid': paid,
    'payments': paid > 0 ? [{'at': date, 'amount': paid}] : <Object>[],
    'notes': str(draft['notes']).trim(),
    'cancelled': false,
    'createdTs': createdTs,
    // a list all of bonus: the bonus record only, not the purchases nor the orders
    if (looksBonus) ...{'bonusOnly': true, 'autoBonus': true},
    '_u': createdTs,
    '_su': serverTs,
  };

  final key = purchaseMove(draft);
  final chunks = (moveLines.length / 15).ceil();
  return [
    _w('set', 'pharmacy_purchases/$id', rec),
    if (supplierId != null) _w('set', 'pharmacy_suppliers/$supplierId', {'id': supplierId, 'name': supplier, 'phone': '', '_su': serverTs}),
    ...writes,
    for (var k = 0; k < chunks; k++)
      _w('set', 'pharmacy_moves/$key${chunks > 1 ? '#$k' : ''}', {
        'key': key,
        'kind': 'purchase',
        'inv': id,
        'no': no,
        'by': actor.by,
        'uid': actor.uid,
        'ts': createdTs,
        'lines': moveLines.skip(k * 15).take(15).toList(),
      }),
    ...logs,
  ];
}

/// The month number for a new list (puNextSeq).
int nextSeq(PurData d, String month) => d.purchases
    .where((r) => !puIsBonusOnly(r) && !truthy(r['cash']) && puMonthOf(r) == month)
    .fold(0, (a, r) => intOf(r['seq']) > a ? intOf(r['seq']) : a) + 1;

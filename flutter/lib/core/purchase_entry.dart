// A NEW purchase list: purchase.js puSave0 (a line's «مردود» opens the return
// form after the save, as the web's; `gift`: «قائمة بونص (إدخال كامل)», free
// items only, in the stock and the bonus record, not in the purchases) with what data.js saveProductsDelta writes for
// its items (btPrepare, splitProduct). Nothing is redesigned: the web edits and
// cancels such a list from the fields written here.
//
// The draft has the shape of the web's `pu`:
//   {uid, gift?, supplier, no, date, stmt, useEntry, cash, returnAmt, paid, notes,
//    items: [{pid, qty, q0?, bonus, cost, expiry, batch, xb: [{q, expiry, batch}],
//             pmode?, pmarkup?, pprice?, bc?, rsc?, rst?, rsp?, ret?}]}
// (with extra batches `q0` is the first batch and `qty` is not used).
import 'dart:convert';
import 'dart:math';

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

/// The list's id: a new one's from its draft, an edited one's its own.
String purchaseId(Json draft) => str(draft['editId']).isNotEmpty ? str(draft['editId']) : 'pu${draft['uid']}';
String purchaseMove(Json draft) => 'pu:${purchaseId(draft)}:${draft['uid']}';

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

/// puNewPriceOf: the sell price this line will set (0: no change). A gift has
/// no cost: only the price typed.
num entryNewPrice(Json it, Map p, Json pricing, {bool gift = false}) {
  if (gift) return floatOf(it['pprice']) > 0 ? tidy(floatOf(it['pprice'])) : 0;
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
  final gift = truthy(draft['gift']);
  final out = <({int pid, Json product, num oldPrice, num newPrice})>[];
  for (final it in draftItems(draft)) {
    final pid = intOf(it['pid']);
    final p = product(pid);
    if (p == null || _setupSkip(p, setupMode) || out.any((c) => c.pid == pid)) continue;
    final was = num0(p['price']), price = entryNewPrice(it, p, pricing, gift: gift);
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

/// puLQ: what a saved line put in the stock.
int _lq(Map l) => l['applied'] == false ? 0 : intOf(l['qty']) + intOf(l['bonus']);

List<String> _strs(Object? v) => [for (final e in (v is List ? v : const [])) str(e)];

/// puBatchHint: by date, the new line's quantities less the old one's.
Map<String, int> _hintsOf(Json? line, Map? was) {
  final a = line == null ? const <String, int>{} : _batchMap(line);
  final b = was == null || was['applied'] == false ? const <String, int>{} : _batchMap(Map<String, dynamic>.from(was));
  return {
    for (final e in {...a.keys, ...b.keys})
      if ((a[e] ?? 0) - (b[e] ?? 0) != 0) e: (a[e] ?? 0) - (b[e] ?? 0),
  };
}

/// A date the list had added goes, unless a batch is still under it (puStillStock).
void _dropDates(Json p, List<String> dates) {
  final still = p['bt'] is Map ? {for (final b in getBatches(p)) b['e']} : const <Object?>{};
  final keep = [for (final e in getProductExpiryDates(p)) if (!dates.contains(e) || still.contains(e)) e];
  p['expiryDates'] = keep;
  p['expiryDate'] = keep.isEmpty ? '' : keep.first;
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
List<String> entryReads(Json draft, {String? supplierId, Iterable<int> oldPids = const []}) => [
      'pharmacy_purchases/${purchaseId(draft)}',
      if (supplierId != null) 'pharmacy_suppliers/$supplierId',
      ...entryItemPaths(draft, oldPids),
      'pharmacy_stock/_setup',
      'pharmacy_cost/_meta',
      'pharmacy/metadata',
    ];

/// [oldPids]: an edited list's items as saved, those taken off it too.
List<String> entryItemPaths(Json draft, [Iterable<int> oldPids = const []]) => [
      for (final pid in {for (final it in draftItems(draft)) intOf(it['pid']), ...oldPids})
        for (final c in const ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost']) '$c/$pid',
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
  String Function(Json product)? dispPart,
  List<int> noExpiry = const [],
  String? today,
}) {
  final id = purchaseId(draft), uid = str(draft['uid']);
  // «تعديل الفاتورة» (puEdit): the list as the server has it, saved over
  final editing = str(draft['editId']).isEmpty ? null : docs['pharmacy_purchases/$id'];
  if (editing == null && str(draft['editId']).isNotEmpty) throw EntryBlocked('القائمة غير موجودة. حدّث الصفحة.');
  if (editing != null && (truthy(editing['cancelled']) || truthy(editing['deleted']) || truthy(editing['del']))) throw EntryBlocked('هذا الوارد ملغى. لا يُعدَّل.');
  if (editing == null && docs['pharmacy_purchases/$id'] != null) throw EntryExists();
  if (supplierId != null && docs['pharmacy_suppliers/$supplierId'] != null) throw EntryBlocked('تعذّر إضافة المذخر. أعد المحاولة.');
  final supplier = str(draft['supplier']).trim(), no = str(draft['no']).trim(), date = str(draft['date']);
  final items = draftItems(draft);
  final gift = truthy(draft['gift']);
  if (supplier.isEmpty) throw EntryBlocked(gift ? 'اكتب اسم المذخر أو المندوب' : 'اكتب اسم المذخر');
  if (no.isEmpty) throw EntryBlocked('اكتب رقم فاتورة المذخر');
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) throw EntryBlocked('اختر التاريخ');
  if (items.isEmpty) throw EntryBlocked('أضف مادة واحدة على الأقل');
  if (items.length > maxEntryLines) throw EntryBlocked('القائمة أطول من $maxEntryLines مادة. تُدخل من التطبيق الحالي.');
  if (items.map((it) => intOf(it['pid'])).toSet().length != items.length) throw EntryBlocked('المادة مكررة في القائمة');
  final unreadable = entryProblem(draft, (pid) => str(docs['pharmacy_products/$pid']?['name']));
  if (unreadable != null) throw EntryBlocked(unreadable);
  if (items.any((it) => gift ? !(intOf(it['bonus']) > 0) : !(entryQty(it) > 0 || intOf(it['bonus']) > 0))) throw EntryBlocked(gift ? 'اكتب عدد البونص لكل مادة' : 'اكتب عدد كل مادة');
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
  // an edit is not asked: the price set before stays
  if (editing == null) {
    for (final c in priceCandidates(draft, (pid) => merged[pid], pricing, setupMode)) {
      if (!keepOrReplace.containsKey(c.pid)) throw EntryBlocked('تغيّر سعر مادة أو مخزونها. أعد الحفظ.');
    }
  }
  final oldLines = editing == null ? const <Json>[] : puLines(editing);
  // the server's list has an item the phone did not read: its copy is older
  for (final l in oldLines) {
    if (intOf(l['pid']) > 0 && !docs.containsKey('pharmacy_products/${intOf(l['pid'])}')) throw EntryBlocked('تغيّرت القائمة. حدّث الصفحة وأعد المحاولة.');
  }
  final oldBy = {for (final l in oldLines) intOf(l['pid']): l};

  final lines = <Json>[];
  final writes = <Write>[];
  final moveLines = <Json>[];
  final logs = <Write>[];
  final gone = [for (final l in oldLines) if (!merged.containsKey(intOf(l['pid'])) && docs['pharmacy_products/${intOf(l['pid'])}'] != null && docs['pharmacy_stock/${intOf(l['pid'])}'] != null) intOf(l['pid'])];
  final mtSet = merged.length + gone.toSet().length <= 25;
  // 1) the items taken off the list: what they put in the stock comes out
  for (final l in oldLines) {
    final pid = intOf(l['pid']);
    if (merged.containsKey(pid) || docs['pharmacy_products/$pid'] == null || docs['pharmacy_stock/$pid'] == null) continue;
    final old = mergeProduct(docs['pharmacy_products/$pid']!, docs['pharmacy_stock/$pid'], docs['pharmacy_cost/$pid']);
    final p = <String, dynamic>{...old};
    final q = intOf(p['qty']) - _lq(l);
    p['qty'] = q < 0 ? 0 : q;
    final hints = _hintsOf(null, l);
    final appliedOld = l['applied'] != false;
    if (appliedOld && floatOf(l['cost']) > 0 && floatOf(p['costPrice']) == floatOf(l['cost'])) p['costPrice'] = truthy(l['prevCost']) ? l['prevCost'] : 0;
    if ((appliedOld || truthy(l['expOnly'])) && truthy(l['expAdded']) && str(l['expiry']).isNotEmpty) _dropDates(p, [str(l['expiry'])]);
    if ((appliedOld || truthy(l['expOnly'])) && _strs(l['expAddedX']).isNotEmpty) _dropDates(p, _strs(l['expAddedX']));
    final out = puProductWrites(pid: pid, old: old, p: p, pub: docs['pharmacy_products/$pid']!, stock: docs['pharmacy_stock/$pid']!, hints: hints, split: split, scan: scan, mt: mt, mtSet: mtSet);
    writes.addAll(out.writes);
    moveLines.add(out.move);
  }
  // 2) the items on it: the difference from what they put in before
  for (final it in items) {
    final pid = intOf(it['pid']);
    final old = merged[pid]!;
    final pub = docs['pharmacy_products/$pid']!, stock = docs['pharmacy_stock/$pid']!;
    final p = <String, dynamic>{...old};
    final n = entryQty(it), bonus = intOf(it['bonus']);
    final cost = floatOf(it['cost']), ecost = gift ? cost : entryEffCost(it), isBc = !gift && truthy(it['bc']) && bonus > 0 && ecost != cost;
    final expiry = str(it['expiry']);
    final xb = [
      for (final b in _extra(it))
        if (intOf(b['q']) > 0) <String, dynamic>{'q': intOf(b['q']), 'expiry': str(b['expiry']), 'batch': str(b['batch']).trim()}
    ];
    final wasManual = _subManual(p);
    final was = oldBy[pid], wasIn = was != null && was['applied'] != false;
    // puNameAuto: the item's name unless another was typed
    final typedName = str(it['name']).trim();
    final auto = typedName.isEmpty || typedName == str(p['name']) || typedName == dispName(p) || (dispPart != null && typedName == dispPart(p));
    final line = <String, dynamic>{
      'pid': pid,
      'name': auto || editing == null ? dispName(p) : str(it['name']),
      'qty': n,
      'bonus': bonus,
      'cost': cost,
      'expiry': expiry,
      'batch': str(it['batch']).trim(),
      'prevQty': wasIn ? was['prevQty'] : intOf(p['qty']),
      'prevCost': wasIn ? was['prevCost'] : (truthy(p['costPrice']) ? p['costPrice'] : 0),
      'expAdded': wasIn ? truthy(was['expAdded']) : false,
    };
    if (isBc) {
      // the bonus counted into the cost: not in the bonus record nor its profits
      line['bc'] = true;
      line['ecost'] = ecost;
    }
    // an old line stays as it was; a new one leaves an uncounted item (setup mode)
    final applied = was != null ? was['applied'] != false : !_setupSkip(p, setupMode);
    if (!applied && was == null) line['setupSkip'] = true;
    line['applied'] = applied;
    final wasPrice = num0(p['price']);
    final decision = applied ? keepOrReplace[pid] : null;
    if (decision == 'keep') _stampOld(p, wasPrice);
    if (was != null && truthy(was['covered']) && !applied) line['covered'] = true;
    // «مؤجَّل» is not lost when the list is edited
    if (was != null && truthy(was['setupSkip']) && !applied) line['setupSkip'] = true;
    if (xb.isNotEmpty) line['xb'] = xb;
    // cost and sell price are kept even when setup mode leaves the quantity
    if (ecost > 0) p['costPrice'] = tidy(ecost);
    final mode = entryMode(it, p);
    if (gift) {
      // a gift has no cost: the new price only when typed, else the item's stays
      if (floatOf(it['pprice']) > 0) {
        p['markupPct'] = null;
        p['pricing'] = 'manual';
        p['price'] = tidy(floatOf(it['pprice']));
      }
    } else if (mode == 'percent') {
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
    final pricedBefore = was != null && num0(was['prevPrice']) > 0 ? num0(was['prevPrice']) : wasPrice;
    if (applied && pricedBefore > 0 && pricedBefore != price) line['prevPrice'] = tidy(pricedBefore);
    if (decision != null) line['prDec'] = decision;
    final wanted = {for (final b in xb) if (str(b['expiry']).isNotEmpty) str(b['expiry'])}.toList();
    var hints = const <String, int>{};
    final wasOnly = was != null && truthy(was['expOnly']);
    if (!applied) {
      line['bonusSale'] = isBc ? 0 : tidy(bonus * price);
      // setup mode waits only for the quantity; the date is real (and taken off
      // again when the list is edited or cancelled)
      if (line['setupSkip'] == true) {
        if (wasOnly && truthy(was['expAdded']) && str(was['expiry']).isNotEmpty && str(was['expiry']) != expiry) _dropDates(p, [str(was['expiry'])]);
        if (expiry.isNotEmpty && (_expiryPush(p, expiry) || (wasOnly && truthy(was['expAdded']) && str(was['expiry']) == expiry))) line['expAdded'] = true;
        final oldX = wasOnly ? _strs(was['expAddedX']) : const <String>[];
        final goneX = [for (final e in oldX) if (!wanted.contains(e)) e];
        if (goneX.isNotEmpty) _dropDates(p, goneX);
        final added = [for (final e in wanted) if (_expiryPush(p, e) || oldX.contains(e)) e];
        if (added.isNotEmpty) line['expAddedX'] = added;
        if (line['expAdded'] == true || added.isNotEmpty) line['expOnly'] = true;
      }
    } else {
      final q = intOf(p['qty']) + n + bonus - (was != null ? _lq(was) : 0);
      p['qty'] = q < 0 ? 0 : q;
      hints = _hintsOf(line, was);
      if (was != null && str(was['expiry']) != expiry && truthy(was['expAdded']) && str(was['expiry']).isNotEmpty) {
        _dropDates(p, [str(was['expiry'])]);
        line['expAdded'] = false;
      }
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
      final oldX = was == null ? const <String>[] : _strs(was['expAddedX']);
      if (xb.isNotEmpty) {
        final goneX = [for (final e in oldX) if (!wanted.contains(e)) e];
        if (goneX.isNotEmpty) _dropDates(p, goneX);
        line['expAddedX'] = [for (final e in wanted) if (_expiryPush(p, e) || oldX.contains(e)) e];
      } else if (oldX.isNotEmpty) {
        _dropDates(p, oldX);
      }
      final last = p['lastPurchase'];
      if (!gift && (last is! Map || date.compareTo(str(last['date'])) >= 0)) {
        p['lastPurchase'] = {'supplier': supplier, 'no': no, 'date': date, 'qty': n, 'cost': cost, 'batch': line['batch'], 'expiry': expiry};
      }
    }
    lines.add(line);

    // «بلا تاريخ فعلاً» goes once a date is entered
    final noExpiryOver = truthy(p['noExp']) && expiry.trim().isNotEmpty;
    final extra = <String, dynamic>{
      if (noExpiryOver) 'noExp': deleteField,
      // «بلا تاريخ فعلاً», ticked when the list was saved without a date
      if (noExpiry.contains(pid) && !truthy(p['noExp'])) 'noExp': true,
      // puAddProduct: an archived item that comes in a new list is shown again
      if (editing == null && truthy(p['arch'])) 'arch': false,
    };
    if (editing == null && truthy(p['arch'])) p['arch'] = false;
    final out = puProductWrites(pid: pid, old: old, p: p, pub: pub, stock: stock, hints: hints, split: split, scan: scan, mt: mt, mtSet: mtSet, pubExtra: extra);
    writes.addAll(out.writes);
    moveLines.add(out.move);
    if (applied) {
      final from = was != null ? _lq(was) : intOf(line['prevQty']);
      final to = was != null ? _lq(line) : intOf(line['prevQty']) + _lq(line);
      logs.add(_w('set', 'pharmacy_log/pu_${uid}_$pid', {
        'at': createdTs,
        'by': actor.email.isEmpty ? 'غير معروف' : actor.email,
        'action': 'qty',
        'productId': pid,
        'name': _clip(str(p['name']), 120),
        'changes': [
          {'f': 'الكمية (${editing != null ? 'تعديل وارد ' : 'وارد '}$no - $supplier)', 'from': '$from', 'to': '$to'}
        ],
      }));
    }
  }

  // an edit takes only what was changed of the paid amount: a payment that came
  // from another phone meanwhile is kept
  final typedPaid = editing != null && draft['paidWas'] is num ? max(floatOf(editing['paid']) + typed - (draft['paidWas'] as num), 0.0) : typed;
  final paid = cash ? net : (typedPaid > 0 ? (typedPaid < net ? typedPaid : net) : 0.0);
  final looksBonus = !gift && entryLooksBonus({'stmt': draft['stmt'], 'returnAmt': ret, 'items': [for (var i = 0; i < lines.length; i++) {...lines[i], 'ret': items[i]['ret']}]});
  if (editing != null) {
    // puSave0 on an edited list: its own number while it stays in its month
    final month = puMonthOf({...editing, 'date': date, 'useEntry': truthy(draft['useEntry'])});
    final keepSeq = truthy(editing['seq']) && month == puMonthOf(editing);
    final diff = paid - floatOf(editing['paid']);
    final change = <String, dynamic>{
      'seq': keepSeq ? editing['seq'] : seq,
      'stmt': truthy(draft['stmt']),
      'useEntry': truthy(draft['useEntry']),
      'cash': cash,
      'supplier': supplier,
      'no': no,
      'date': date,
      'items': lines,
      'returnAmt': ret,
      'paid': paid,
      'notes': str(draft['notes']).trim(),
      'editedAt': createdTs,
      if (diff.abs() > 0.001) 'payments': [...(editing['payments'] is List ? editing['payments'] as List : const []), {'at': today ?? createdTs.substring(0, 10), 'amount': diff, 'adj': true}],
    };
    final noReturns = !items.any((it) => floatOf(it['ret']) > 0);
    if (gift) {
      change['gift'] = true;
      change['bonusOnly'] = true;
      change['seq'] = deleteField;
    } else if (cash) {
      change['seq'] = deleteField;
    } else if (looksBonus && noReturns) {
      change['bonusOnly'] = true;
      change['autoBonus'] = true;
      change['seq'] = deleteField;
    } else if (truthy(editing['autoBonus'])) {
      change['bonusOnly'] = false;
      change['autoBonus'] = false;
    }
    return _edited(id, change, writes, moveLines, logs, key: purchaseMove(draft), no: no, actor: actor, ts: createdTs);
  }
  final rec = <String, dynamic>{
    'id': id,
    if (!cash && !looksBonus && !gift) 'seq': seq,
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
    if (gift) ...{'gift': true, 'bonusOnly': true},
    '_u': createdTs,
    '_su': serverTs,
  };

  return [
    _w('set', 'pharmacy_purchases/$id', rec),
    if (supplierId != null) _w('set', 'pharmacy_suppliers/$supplierId', {'id': supplierId, 'name': supplier, 'phone': '', '_su': serverTs}),
    ...writes,
    ..._moves(purchaseMove(draft), id, no, actor, createdTs, moveLines),
    ...logs,
  ];
}

List<Write> _moves(String key, String id, String no, Actor actor, String ts, List<Json> moveLines) {
  final chunks = (moveLines.length / 15).ceil();
  return [
    for (var k = 0; k < chunks; k++)
      _w('set', 'pharmacy_moves/$key${chunks > 1 ? '#$k' : ''}', {
        'key': key,
        'kind': 'purchase',
        'inv': id,
        'no': no,
        'by': actor.by,
        'uid': actor.uid,
        'ts': ts,
        'lines': moveLines.skip(k * 15).take(15).toList(),
      }),
  ];
}

/// An edited list: what changed on it (not the whole list over itself, so a
/// field this app does not know is kept), the stock by the difference.
List<Write> _edited(String id, Json change, List<Write> writes, List<Json> moveLines, List<Write> logs, {required String key, required String no, required Actor actor, required String ts}) => [
      _w('update', 'pharmacy_purchases/$id', {...change, '_u': ts, '_su': serverTs}),
      ...writes,
      ..._moves(key, id, no, actor, ts, moveLines),
      ...logs,
    ];

/// data.js deltaFromSnap + saveProductsDelta for one product, written by the
/// owner: [old] as it was read, [p] as it is to be; [hints] the batch
/// quantities added (+) or taken (−) by date (p._badd).
({List<Write> writes, Json move}) puProductWrites({
  required int pid,
  required Json old,
  required Json p,
  required Json pub,
  required Json stock,
  Map<String, int> hints = const {},
  required bool split,
  required Json scan,
  required int mt,
  required bool mtSet,
  Json pubExtra = const {},
}) {
  final writes = <Write>[];
  // data.js deltaFromSnap
  final dq = intOf(p['qty']) - intOf(old['qty']);
  final was = getProductExpiryDates(old);
  final now = getProductExpiryDates(p);
  final added = [for (final d in now) if (!was.contains(d)) d];
  final removed = [for (final d in was) if (!now.contains(d)) d];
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
    // a date taken off takes all its batches
    for (final d in removed) {
      bt.removeWhere((k, _) => btDate(k) == d);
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
  pubData.addAll(pubExtra);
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
  } else if (added.isNotEmpty || removed.isNotEmpty) {
    // the web adds or takes off the dates (added or taken by name); here the whole list
    final dates = getProductExpiryDates(p);
    u['expiryDates'] = dates;
    u['expiryDate'] = dates.isEmpty ? '' : dates.first;
  }
  writes.add(_w('setMerge', 'pharmacy_stock/$pid', {...u, '_su': serverTs}));
  final q = intOf(p['qty']);
  return (writes: writes, move: {'p': pid, 'dq': dq, 'dl': intOf(p['loose']) - intOf(old['loose']), 'q': q, 'l': intOf(p['loose']), 'countedQty': q, 'systemQtyAtCount': q - dq});
}

/// The month number for a new list (puNextSeq).
int nextSeq(PurData d, String month) => d.purchases
    .where((r) => !puIsBonusOnly(r) && !truthy(r['cash']) && puMonthOf(r) == month)
    .fold(0, (a, r) => intOf(r['seq']) > a ? intOf(r['seq']) : a) + 1;

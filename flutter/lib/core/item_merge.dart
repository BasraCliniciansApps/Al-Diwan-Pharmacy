// «ضم لمادة أخرى» (catalog.js catMerge): the item kept takes the other's
// quantity, barcodes, dates, keywords and what it lacks; items linked to the
// one merged away point to the one kept; the purchase lists, ledger records
// and invoices this phone has name the one kept; an alias record covers the
// rest (the web's lgAliasAdd); the one merged away goes to the trash and its
// documents are deleted. What the web writes, as tool/gen_merge_golden.js
// recorded it (test/golden/item_merge.json), for one transaction.
import 'dart:convert';

import 'barcode.dart';
import 'discount.dart' show scLimitFor;
import 'js.dart';
import 'new_item.dart' show partSizeCalc;
import 'pricing.dart' show subPriceCalc;
import 'sale/writes.dart';
import 'stock.dart';

const _stockFields = {'qty', 'loose', 'counted', 'bt', 'expiryDates', 'expiryDate', 'minQty'};

/// What the merge reads and writes; [docs] are the server copies it was
/// planned on, by path.
class MergePlan {
  MergePlan(this.writes, this.reads);
  final List<Write> writes;
  final List<String> reads;
}

/// The records of [pid]: the lines that name it.
bool namesItem(Map rec, int pid) => (rec['items'] as List? ?? const []).any((l) => l is Map && intOf(l['pid']) == pid && l['pid'] is num);

/// [rec] with its lines of [from] naming [to] (catMerge's `re`).
Json repointed(Map rec, int from, int to) => {
      ...rec.cast<String, dynamic>(),
      'items': [
        for (final l in (rec['items'] as List? ?? const []))
          l is Map && l['pid'] is num && intOf(l['pid']) == from ? {...l.cast<String, dynamic>(), 'pid': to} : l
      ],
    };

String _same(Object? v) {
  Object? canon(Object? x) {
    if (x is Map) return {for (final k in [for (final k in x.keys) '$k']..sort()) k: canon(x[k])};
    if (x is List) return [for (final y in x) canon(y)];
    return x is num ? tidy(x) : x;
  }

  return jsonEncode(canon(v));
}

/// catMerge for the item [src] merged into [dst] (both as merged from their
/// documents, the cost too for the manager). [pubOf] gives an item's
/// catalogue document. [records]: path → the record as read (purchase lists,
/// ledger records, invoices) that name [src].
MergePlan planItemMerge({
  required Json src,
  required Json dst,
  required Json dstPub,
  required Json dstStock,
  required List<Json> linked,
  required Map<String, Json> records,
  required bool owner,
  required bool costSplit,
  required Json scan,
  required DateTime now,
  required String moveKey,
  required String actor,
  required String email,
  required String uid,
  required String logId,
}) {
  final sid = intOf(src['id']), did = intOf(dst['id']);
  final ts = '${now.toUtc().toIso8601String().substring(0, 23)}Z';
  final mt = now.millisecondsSinceEpoch;
  final today = ts.substring(0, 10);
  final old = <String, dynamic>{...dst};
  final d = <String, dynamic>{...dst};
  final dq = intOf(src['qty']), dl = intOf(src['loose']);
  final exp0 = getProductExpiryDates(d);
  final expAdd = [for (final e in getProductExpiryDates(src)) if (!exp0.contains(e)) e];

  // 1) the item kept takes what the other has
  d['qty'] = intOf(d['qty']) + dq;
  if (dl != 0 || d.containsKey('loose')) d['loose'] = intOf(d['loose']) + dl;
  final bc = barcodesOf(d);
  for (final b in barcodesOf(src)) {
    if (!bc.contains(b)) bc.add(b);
  }
  d['barcodes'] = bc;
  d['barcode'] = bc.isEmpty ? '' : bc.first;
  if (expAdd.isNotEmpty) {
    final ds = [...exp0, ...expAdd]..sort();
    d['expiryDates'] = ds;
    d['expiryDate'] = ds.first;
  }
  final kw = <String>{for (final x in str(d['keywords']).split(RegExp(r'[,،\s]+'))) if (x.isNotEmpty) x};
  for (final t in [src['name'], src['keywords']]) {
    for (final x in str(t).split(RegExp(r'[,،]+'))) {
      if (x.trim().isNotEmpty) kw.add(x.trim());
    }
  }
  d['keywords'] = kw.join(', ');
  for (final k in const ['img', 'activeIngredient', 'details', 'brand', 'meta', 'link', 'links', 'subGid']) {
    if (!truthy(d[k]) && truthy(src[k])) d[k] = src[k];
  }
  if (d['link'] is Map && intOf((d['link'] as Map)['pid']) == sid) d['link'] = null;
  if (d['links'] is List) {
    d['links'] = [for (final x in d['links'] as List) if (x is Map && intOf(x['pid']) != did && intOf(x['pid']) != sid) x];
    d['link'] = (d['links'] as List).isEmpty ? null : (d['links'] as List).first;
  }
  if (!(floatOf(d['price']) > 0) && floatOf(src['price']) > 0) d['price'] = src['price'];
  if (!(floatOf(d['costPrice']) > 0) && floatOf(src['costPrice']) > 0) d['costPrice'] = src['costPrice'];
  final sl = src['lastPurchase'], dlp = d['lastPurchase'];
  if (sl is Map && (dlp is! Map || str(sl['date']).compareTo(str(dlp['date'])) > 0)) d['lastPurchase'] = sl;
  d['mt'] = mt;

  // data.js btPrepare (no hints, the dates added)
  var btOut = false;
  if (d['bt'] is Map) {
    d['bt'] = {for (final x in (d['bt'] as Map).entries) '${x.key}': x.value is Map ? Map<String, dynamic>.from(x.value as Map) : <String, dynamic>{}};
    final arr = getBatches(d, surplusTo: expAdd.isEmpty ? null : expAdd.first);
    final keep = dateRows([...btDateOnly(d), ...expAdd]).where((x) => !arr.any((a) => a['e'] == x['e']));
    final out = btFromArr([...arr, ...keep]);
    d['bt'] = out;
    final ds = {for (final k in out.keys) if (btDate(k).isNotEmpty) btDate(k)}.toList()..sort();
    d['expiryDates'] = ds;
    d['expiryDate'] = ds.isEmpty ? '' : ds.first;
    btOut = true;
  }
  // data.js partNorm, subManualNorm
  if (hasRetail(d) && !RegExp(r'^\d+(\.\d+)?$').hasMatch(str(d['subType']).trim())) {
    final v = partSizeCalc(str(d['meta']), subCountOf(d));
    if (v.isNotEmpty && str(d['subType']).trim() != v) d['subType'] = v;
  }
  final manual = d['subManual'];
  if (manual is num && manual > 0 && manual != floatOf(d['price'])) {
    d['subManual'] = false;
    if (hasRetail(d)) d['subPrice'] = subPriceCalc(d['price'], subCountOf(d));
  }

  final writes = <Write>[];
  Write w(String m, String path, Map data) => {'m': m, 'path': path, 'data': tidyDeep(data)};
  // the catalogue: the fields that differ from the server's (pubDiff)
  final pubData = <String, dynamic>{};
  // only what the merge changes (the merged item also carries the app's
  // own tidying of the documents, such as a default department)
  const fills = {'img', 'activeIngredient', 'details', 'brand', 'meta', 'subGid', 'price'};
  for (final e in d.entries) {
    if (e.key == 'id' || _stockFields.contains(e.key) || costFields.contains(e.key) || e.key == 'mt') continue;
    final changes = const {'barcodes', 'barcode', 'keywords', 'link', 'links', 'subType', 'subManual', 'subPrice'}.contains(e.key) ||
        (fills.contains(e.key) && (e.key == 'price' ? !(floatOf(dstPub['price']) > 0) : !truthy(dstPub[e.key])));
    if (changes && _same(e.value) != _same(dstPub[e.key])) pubData[e.key] = e.value;
  }
  final inStock = intOf(d['qty']) > 0 || intOf(d['loose']) > 0;
  if (inStock != dstPub['inStock']) pubData['inStock'] = inStock;
  pubData['mt'] = mt;
  final limit = scLimitFor(d, scan);
  if (limit != null && (dstPub['dlim'] == null || num0(dstPub['dlim']) != limit)) pubData['dlim'] = limit;
  pubData.remove('dlimNone');
  writes.add(w('setMerge', 'pharmacy_products/$did', {...pubData, '_su': serverTs}));
  if (owner && costSplit) {
    writes.add(w('setMerge', 'pharmacy_cost/$did', {'id': did, for (final k in costFields) if (d.containsKey(k) && d[k] != null) k: d[k], '_su': serverTs}));
  }
  final u = <String, dynamic>{'id': did};
  if (dq != 0) u['qty'] = increment(dq);
  if (dl != 0) u['loose'] = increment(dl);
  if (!(owner && costSplit) && owner) {
    if (_same(old['costPrice']) != _same(d['costPrice'])) u['costPrice'] = d['costPrice'];
    if (_same(old['lastPurchase']) != _same(d['lastPurchase'])) u['lastPurchase'] = d['lastPurchase'];
  }
  if (btOut) {
    u['expiryDates'] = d['expiryDates'];
    u['expiryDate'] = d['expiryDate'];
    final bm = <String, dynamic>{
      for (final x in (d['bt'] as Map).entries)
        '${x.key}': {
          'q': (x.value as Map)['q'],
          'l': (x.value as Map)['l'],
          'd': truthy((x.value as Map)['d']) ? 1 : deleteField,
          'pr': num0((x.value as Map)['pr']) > 0 ? (x.value as Map)['pr'] : deleteField,
        }
    };
    final cur = dstStock['bt'];
    if (cur is Map) {
      for (final k in cur.keys) {
        if (!bm.containsKey(k)) bm['$k'] = deleteField;
      }
    }
    u['bt'] = bm;
  } else if (expAdd.isNotEmpty) {
    u['expiryDates'] = d['expiryDates'];
    u['expiryDate'] = d['expiryDate'];
  }
  writes.add(w('setMerge', 'pharmacy_stock/$did', {...u, '_su': serverTs}));
  if (dq != 0 || dl != 0) {
    final q = intOf(d['qty']), l = intOf(d['loose']);
    writes.add(w('set', 'pharmacy_moves/$moveKey', {
      'key': moveKey,
      'kind': 'count',
      'inv': '',
      'no': '',
      'by': actor,
      'uid': uid,
      'ts': ts,
      'lines': [
        {'p': did, 'dq': dq, 'dl': dl, 'q': q, 'l': l, 'countedQty': q, 'systemQtyAtCount': q - dq}
      ],
    }));
  }

  // items linked to the one merged away point to the one kept
  for (final x in linked) {
    final xid = intOf(x['id']);
    if (xid == did) continue;
    final links = x['links'];
    final Json change;
    if (links is List) {
      final seen = <int>{};
      final now = <Object?>[];
      for (final l in links) {
        final m = l is Map && intOf(l['pid']) == sid ? {'pid': did, 'qty': l['qty']} : l;
        if (m is Map && seen.add(intOf(m['pid']))) now.add(m);
      }
      change = {'link': now.isEmpty ? null : now.first, 'links': now};
    } else if (x['link'] is Map) {
      change = {'link': {'pid': did, 'qty': (x['link'] as Map)['qty']}};
    } else {
      continue;
    }
    writes.add(w('setMerge', 'pharmacy_products/$xid', {...change, 'mt': mt, 'metaUpdatedAt': mt, '_su': serverTs}));
    if (owner && costSplit) writes.add(w('setMerge', 'pharmacy_cost/$xid', {'id': xid, '_su': serverTs}));
    writes.add(w('setMerge', 'pharmacy_stock/$xid', {'id': xid, '_su': serverTs}));
  }

  // 2) the records name the item kept
  for (final e in records.entries) {
    final rec = repointed(e.value, sid, did)..remove('_su');
    if (e.key.startsWith('pharmacy_ledger/')) {
      writes.add(w('set', e.key, {...rec, 'upd': ts}));
    } else if (e.key.startsWith('pharmacy_purchases/')) {
      writes.add(w('set', e.key, {...rec, '_u': ts, '_su': serverTs}));
    } else {
      writes.add(w('set', e.key, {...rec, '_u': ts, '_su': serverTs}));
    }
  }
  if (owner) {
    writes.add(w('set', 'pharmacy_ledger/alias-$sid', {'id': 'alias-$sid', 'kind': 'alias', 'from': sid, 'to': did, 'date': today, 'createdTs': ts, 'upd': ts}));
  }

  // 3) the one merged away: to the trash, logged, deleted
  final srcCopy = Map<String, dynamic>.from(src)..remove('_su');
  writes.add(w('set', 'pharmacy_trash/$sid', {'id': sid, 'product': srcCopy, 'deletedAt': ts, 'deletedBy': email}));
  final sName = str(src['name']), dName = str(dst['name']);
  String clip(String s) => s.length > 120 ? s.substring(0, 120) : s;
  writes.add(w('set', 'pharmacy_log/${logId}_d', {'at': ts, 'by': email, 'action': 'delete', 'productId': sid, 'name': clip(sName), 'changes': [{'f': 'ضم إلى', 'from': sName, 'to': dName}]}));
  writes.add(w('delete', 'pharmacy_products/$sid', const {}));
  writes.add(w('delete', 'pharmacy_stock/$sid', const {}));
  if (owner && costSplit) writes.add(w('delete', 'pharmacy_cost/$sid', const {}));
  writes.add(w('set', 'pharmacy_tomb/$sid', {'id': '$sid', 'c': 'products', 'at': ts, '_su': serverTs}));
  writes.add(w('set', 'pharmacy_log/${logId}_e', {'at': ts, 'by': email, 'action': 'edit', 'productId': did, 'name': clip(dName), 'changes': [{'f': 'ضم مادة', 'from': sName, 'to': dName}]}));

  return MergePlan(writes, [
    'pharmacy_products/$sid', 'pharmacy_stock/$sid', 'pharmacy_products/$did', 'pharmacy_stock/$did',
    if (owner && costSplit) ...['pharmacy_cost/$sid', 'pharmacy_cost/$did'],
    for (final x in linked) 'pharmacy_products/${intOf(x['id'])}',
    ...records.keys,
  ]);
}

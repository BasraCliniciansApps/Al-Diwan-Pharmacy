// The stock changes the phone may make to an existing item: receive a
// quantity, correct the count by batch, and edit sell price / barcode /
// minimum quantity. Port of what the web's item form writes (data.js
// saveFormEdit + saveProductsDelta + btPrepare), with a narrower product write.
// Cost fields are never read: the merge gets no cost document.
//
// An intent, stored with the operation:
//   {type: 'receive'|'count'|'edit'|'card'|'quick', pid, key, ts, mt, by, uid, email,
//    card (the stock window of the sales card, pos.js posStockOpen): rows, price, dlim?
//    'form' (the item form): {fields?: {name, brand, …}, barcodes?: [], links?: [], price?, part?, minQty?, dlim?}
//    receive: {q, l, e, pr} | quick: dq (packs, + or −), dl (parts) | rows: [{e, q, l, pr}] | edit: {price?, part?, barcode?, minQty?, dlim?}}
import 'dart:convert';

import 'barcode.dart';
import 'discount.dart';
import 'form_save.dart';
import 'js.dart';
import 'merge.dart';
import 'new_item.dart' show partSizeCalc;
import 'pricing.dart';
import 'sale/writes.dart';
import 'stock.dart';

/// Nothing to write, or a change the phone may not make.
class StockBlocked extends SaleBlocked {
  StockBlocked(super.message);
}

const noChange = 'لا يوجد تغيير لحفظه';

/// The web's form saves 'manual' when nothing was chosen.
bool manualPricing(Map p) => str(p['pricing']).isEmpty || p['pricing'] == 'manual';

int _sc(Map p) => hasRetail(p) ? subCountOf(p) : 1;

/// Parts of a pack's worth or more become packs (data.js normCount).
({int q, int l}) normCount(Map p, int packs, int parts) {
  final q = packs < 0 ? 0 : packs, l = parts < 0 ? 0 : parts;
  if (!hasRetail(p)) return (q: q, l: 0);
  final sc = subCountOf(p), t = q * sc + l;
  return (q: t ~/ sc, l: t % sc);
}

/// The sellers' discount limit (`dlim`) that goes with a new sell price; null
/// leaves the stored one. The manager works it out from the cost, as the web
/// does (scanner.js scLimitFor). Without the cost, a lower price keeps the
/// lowest price the old limit allowed, and a higher one changes nothing.
num? limitForPrice(Map pub, num price, {required bool owner, num cost = 0, required Json scan}) {
  if (owner) return scLimitFor({'price': price, 'costPrice': cost}, scan);
  final old = num0(pub['price']);
  if (pub['dlim'] == null || pub['dlim'] == '' || old <= 0 || price <= 0 || price >= old) return null;
  final floor = old * (1 - num0(pub['dlim']) / 100);
  final v = ((1 - floor / price) * 100).floor();
  return v < 0 ? 0 : v;
}

/// The rows of the count screen (data.js fbtLoad): one per batch, then the
/// dates that have no count. An old item with several dates has its quantity
/// in one row without a date, so that nothing is lost by saving.
List<Json> formRows(Map p) {
  final rows = <Json>[
    for (final b in getBatches(p)) {'e': str(b['e']), 'q': intOf(b['q']), 'l': intOf(b['l']), if (num0(b['pr']) > 0) 'pr': tidy(num0(b['pr']))},
  ];
  for (final d in getProductExpiryDates(p)) {
    if (!rows.any((r) => r['e'] == d)) rows.add({'e': d, 'q': 0, 'l': 0});
  }
  return rows;
}

int rowUnits(Map p, Map row) => intOf(row['q']) * _sc(p) + (hasRetail(p) ? intOf(row['l']) : 0);

/// The quantity the rows add up to.
({int q, int l}) rowsTotal(Map p, Iterable<Map> rows) {
  final sc = _sc(p);
  final u = rows.fold<int>(0, (s, r) => s + rowUnits(p, r));
  return (q: u ~/ sc, l: u % sc);
}

/// What the screen showed, by meaning: a change on the server since then
/// means the count is not about that stock any more.
String stockMeaning(Map p) => jsonEncode([
      intOf(p['qty']),
      intOf(p['loose']),
      _batchKey(p),
      getProductExpiryDates(p),
    ]);

/// data.js saveFormEdit `bl`: batches compared by meaning, not by shape.
String _batchKey(Map p) {
  final rows = [for (final b in getBatches(p)) jsonEncode([str(b['e']), intOf(b['q']), intOf(b['l']), tidy(num0(b['pr']))])]..sort();
  return rows.join(';');
}

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = [for (final k in v.keys) '$k']..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return [for (final x in v) _canon(x)];
  return v is num ? tidy(v) : v;
}

/// The plain fields of the item form, with their names in the item's log.
const formFields = {
  'name': 'الاسم',
  'brand': 'الشركة',
  'meta': 'العيار والتعبئة',
  'activeIngredient': 'المادة الفعالة',
  'keywords': 'كلمات البحث',
  'details': 'التفاصيل',
  'form': 'الشكل الدوائي',
  'department': 'القسم',
  'category': 'التصنيف',
  'extraDepartments': 'أقسام إضافية',
  'extraCategories': 'تصنيفات إضافية',
};

/// What the item form saves, as it was when the form opened.
/// [owner] false: the buying fields are left out, a seller's phone never holds them.
String formMeaning(Map p, {bool owner = true}) => canonJson([
      editMeaning(p),
      for (final k in formFields.keys) p[k] ?? '',
      for (final k in ['pricing', if (owner) ...['costPrice', 'markupPct'], 'subCount', 'subType', 'sellPri', 'counted']) p[k] ?? '',
      stockMeaning(p),
    ]);

/// Values compared by meaning: keys in order, numbers tidied.
String canonJson(Object? v) => jsonEncode(_canon(v));

/// The server fields a count or an edit overwrites. It is committed only while
/// they are still what it was made from.
String basisOf(Map intent, Map pub, Map stock, [Map? cost]) {
  if (intent['type'] == 'form') return formBasis(intent, pub, stock, cost);
  final edit = intent['edit'] is Map ? intent['edit'] as Map : const {};
  if (intent['type'] == 'card') {
    return jsonEncode(_canon({'qty': intOf(stock['qty']), 'loose': intOf(stock['loose']), 'bt': stock['bt'], 'dates': getProductExpiryDates(stock), 'subCount': pub['subCount'], 'price': pub['price'], 'subPrice': pub['subPrice'], 'pricing': pub['pricing'], 'dlim': pub['dlim']}));
  }
  return jsonEncode(_canon(intent['type'] == 'edit'
      ? {
          if (edit.containsKey('price') || edit.containsKey('part')) ...{'price': pub['price'], 'subPrice': pub['subPrice'], 'subCount': pub['subCount'], 'pricing': pub['pricing'], 'dlim': pub['dlim']},
          if (edit.containsKey('barcode')) 'barcodes': barcodesOf(pub),
          if (edit.containsKey('minQty')) 'minQty': stock['minQty'],
          if (edit.containsKey('img')) 'img': pub['img'],
        }
      : {'qty': intOf(stock['qty']), 'loose': intOf(stock['loose']), 'bt': stock['bt'], 'dates': getProductExpiryDates(stock), 'subCount': pub['subCount']}));
}

String _clip(String s, int n) => s.length > n ? s.substring(0, n) : s;

/// data.js diffProduct for one value.
void _diff(List<Json> out, String label, Object? a, Object? b) {
  final x = a == null ? '' : jsStr(a), y = b == null ? '' : jsStr(b);
  if (x != y) out.add({'f': label, 'from': _clip(x, 60), 'to': _clip(y, 60)});
}

Write _w(String m, String path, Map data) => {'m': m, 'path': path, 'data': tidyDeep(data)};

/// Everything one stock operation writes, onto the server documents [pub] and
/// [stock]. The chunk's move is '' when no quantity changes.
Chunk buildStockChunk({required Json pub, required Json stock, required Map intent}) {
  if (intent['type'] == 'form') return buildFormChunk(pub: pub, stock: stock, intent: intent);
  final pid = intOf(intent['pid']);
  final type = str(intent['type']);
  final old = mergeProduct(pub, stock, null);
  if (truthy(old['arch'])) throw StockBlocked('المادة مؤرشفة. تُعدَّل من الموقع.');
  final p = <String, dynamic>{...old};
  final pubData = <String, dynamic>{};
  final stockData = <String, dynamic>{};
  final changes = <Json>[];
  var dq = 0, dl = 0;

  if (type == 'edit') {
    final edit = (intent['edit'] as Map).cast<String, dynamic>();
    if (edit.containsKey('price') || edit.containsKey('part')) {
      if (!manualPricing(old)) throw StockBlocked('سعر هذه المادة محسوب. يُعدَّل من الموقع.');
      final price = edit.containsKey('price') ? num0(edit['price']) : num0(old['price']);
      if (price <= 0) throw StockBlocked('اكتب سعر البيع');
      if (price != num0(old['price'])) p['price'] = tidy(price);
      if (hasRetail(old)) {
        final calc = subPriceCalc(price, subCountOf(old));
        final part = edit.containsKey('part') ? num0(edit['part']) : 0;
        if (part > 0) {
          p['subPrice'] = tidy(part);
          p['subManual'] = tidy(price);
        } else if (price != num0(old['price']) || edit.containsKey('part')) {
          // a new pack price: the part price is worked out again (web form)
          p['subPrice'] = calc;
          p['subManual'] = false;
        }
      }
      if (num0(p['price']) != num0(old['price'])) {
        pubData['price'] = p['price'];
        final limit = edit['dlim'];
        if (limit != null && (pub['dlim'] == null || num0(limit) != num0(pub['dlim']))) pubData['dlim'] = limit;
      }
      if (hasRetail(old)) {
        if (num0(p['subPrice']) != num0(old['subPrice'])) pubData['subPrice'] = p['subPrice'];
        // the flag means something only next to a changed price or part price
        if (pubData.isNotEmpty && jsStr(p['subManual']) != jsStr(old['subManual'])) pubData['subManual'] = p['subManual'];
      }
    }
    if (edit.containsKey('barcode')) {
      final code = cleanBarcode(edit['barcode']);
      if (code.isEmpty) throw StockBlocked('الباركود غير صالح');
      final list = barcodesOf(old);
      if (list.contains(code)) throw StockBlocked('هذا الباركود مسجَّل على المادة نفسها');
      list.add(code);
      p['barcodes'] = list;
      p['barcode'] = list.first;
      pubData['barcodes'] = list;
      if (list.first != old['barcode']) pubData['barcode'] = list.first;
    }
    if (edit.containsKey('minQty')) {
      final v = edit['minQty'];
      // data.js nz(): empty, null and 0 are the same to the change check
      if (num0(v) != num0(old['minQty'])) {
        p['minQty'] = v;
        stockData['minQty'] = v ?? deleteField;
      }
    }
    // the item's picture (catalog.js quickImgUpload, sheetImgDelete): its address, or '' to take it off
    if (edit.containsKey('img')) {
      final url = str(edit['img']).trim();
      if (url.isNotEmpty && !url.startsWith('https://')) throw StockBlocked('رابط الصورة غير صالح');
      if (url != str(old['img']).trim()) {
        p['img'] = url;
        pubData['img'] = url;
        changes.add({'f': 'الصورة', 'from': str(old['img']), 'to': url});
      }
    }
    if (pubData.isEmpty && stockData.isEmpty) throw StockBlocked(noChange);
  } else if (type == 'quick') {
    // data.js quickQty + flushQty: the card's −/+ change the packs by a
    // difference; the batches follow (btPrepare without a date), parts stay
    // the count window (catalog.js openCountDialog) changes the parts too
    final want = intOf(old['qty']) + intOf(intent['dq']);
    p['qty'] = want < 0 ? 0 : want;
    dq = intOf(p['qty']) - intOf(old['qty']);
    if (hasRetail(old) && intOf(intent['dl']) != 0) {
      final wl = intOf(old['loose']) + intOf(intent['dl']);
      p['loose'] = wl < 0 ? 0 : wl;
      dl = intOf(p['loose']) - intOf(old['loose']);
    }
    if (dq == 0 && dl == 0) throw StockBlocked(noChange);
    if (old['bt'] is Map) {
      final arr = getBatches(p);
      final keep = dateRows(btDateOnly(p)).where((x) => !arr.any((a) => a['e'] == x['e']));
      final out = btFromArr([...arr, ...keep]);
      p['bt'] = out;
      final ds = {for (final k in out.keys) if (btDate(k).isNotEmpty) btDate(k)}.toList()..sort();
      p['expiryDates'] = ds;
      p['expiryDate'] = ds.isEmpty ? '' : ds.first;
      stockData['expiryDates'] = ds;
      stockData['expiryDate'] = p['expiryDate'];
      stockData['bt'] = _btWrite(out, stock['bt']);
    }
    if (dq != 0) stockData['qty'] = increment(dq);
    if (dl != 0) stockData['loose'] = increment(dl);
    if (old['counted'] != true) stockData['counted'] = true;
    final inStock = intOf(p['qty']) > 0 || intOf(p['loose']) > 0;
    if (inStock != pub['inStock']) pubData['inStock'] = inStock;
  } else if (type == 'date') {
    // purchase.js puLastExpiry: the last receipt's expiry date onto the item
    // (puExpiryPush, then btPrepare keeps it as a date without a count)
    final e = str(intent['date']);
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(e)) throw StockBlocked('اختر الشهر');
    final was = getProductExpiryDates(old);
    if (was.contains(e)) throw StockBlocked('تاريخ النفاذ $e مضاف أصلاً');
    final ds = [...was, e]..sort();
    p['expiryDates'] = ds;
    p['expiryDate'] = ds.first;
    stockData['expiryDates'] = ds;
    stockData['expiryDate'] = ds.first;
    if (old['bt'] is Map) {
      final arr = getBatches(p, surplusTo: e);
      final keep = dateRows([...btDateOnly(p), e]).where((x) => !arr.any((a) => a['e'] == x['e']));
      final out = btFromArr([...arr, ...keep]);
      p['bt'] = out;
      stockData['bt'] = _btWrite(out, stock['bt']);
    }
    changes.add({'f': 'تاريخ النفاذ', 'from': '', 'to': e});
  } else {
    final List<Map> rows;
    if (type == 'receive') {
      final r = intent['receive'] as Map;
      final add = normCount(old, intOf(r['q']), intOf(r['l']));
      if (add.q == 0 && add.l == 0) throw StockBlocked('اكتب الكمية المستلمة');
      final have = getBatches(old);
      // everything already there stays, the old dates too; the new batch is added
      rows = [
        ...have,
        for (final d in getProductExpiryDates(old))
          if (!have.any((b) => b['e'] == d)) {'e': d, 'q': 0, 'l': 0},
        {'e': str(r['e']), 'q': add.q, 'l': add.l, if (num0(r['pr']) > 0) 'pr': num0(r['pr'])},
      ];
    } else {
      rows = [
        for (final r in intent['rows'] as List)
          () {
            final n = normCount(old, intOf((r as Map)['q']), intOf(r['l']));
            return {'e': str(r['e']), 'q': n.q, 'l': n.l, if (num0(r['pr']) > 0) 'pr': num0(r['pr'])};
          }()
      ];
    }
    // data.js fbtResult
    final total = rowsTotal(old, rows);
    // the card's window without batch rows: the count is typed, no batch is made
    final plain = intent['plain'] == true;
    final live = [for (final r in rows) if (!plain && rowUnits(old, r) > 0) r];
    final dates = plain ? (old['bt'] is Map ? btDateOnly(old) : getProductExpiryDates(old)) : ({for (final r in rows) if (str(r['e']).isNotEmpty) str(r['e'])}.toList()..sort());
    p['qty'] = total.q;
    p['loose'] = total.l;
    p['expiryDates'] = dates;
    p['expiryDate'] = dates.isEmpty ? '' : dates.first;
    if (live.isEmpty && !(plain && old['bt'] is Map)) {
      p.remove('bt');
    } else {
      p['bt'] = btFromArr([...live, ...dateRows(dates).where((x) => !live.any((b) => b['e'] == x['e']))]);
    }
    // A count must leave the server at the counted numbers, so its difference is
    // from the stored values, not from the tidied ones the screens show (more
    // parts than a pack holds, or a quantity below zero).
    final card = type == 'card';
    final from = type == 'count' || card ? stock : old;
    dq = total.q - intOf(from['qty']);
    dl = total.l - intOf(from['loose']);
    final was = getProductExpiryDates(old);
    final added = [for (final d in dates) if (!was.contains(d)) d];
    final removed = [for (final d in was) if (!dates.contains(d)) d];
    final btSet = _batchKey(p) != _batchKey(old);
    if (card) {
      // posStockOpen: a price that differs becomes a manual price
      final price = num0(intent['price']);
      if (price <= 0) throw StockBlocked('أدخل سعر المادة');
      if (intent['keepPrice'] != true && price != num0(old['price'])) {
        p['price'] = tidy(price);
        p['pricing'] = 'manual';
        pubData['price'] = p['price'];
        if (str(old['pricing']) != 'manual') pubData['pricing'] = 'manual';
        final limit = intent['dlim'];
        if (limit != null && (pub['dlim'] == null || num0(limit) != num0(pub['dlim']))) pubData['dlim'] = limit;
        // a part price typed by hand under the old pack price is worked out again
        final m = old['subManual'];
        if (hasRetail(old) && m != true && !(m is num && m > 0 && m == price)) {
          p['subPrice'] = subPriceCalc(price, subCountOf(old));
          if (num0(p['subPrice']) != num0(old['subPrice'])) pubData['subPrice'] = p['subPrice'];
          if (m is num && m > 0) {
            p['subManual'] = false;
            pubData['subManual'] = false;
          }
        }
      }
    } else if (dq == 0 && dl == 0 && !btSet && added.isEmpty && removed.isEmpty) {
      throw StockBlocked(noChange);
    }

    // data.js btPrepare
    var btOut = false;
    // a typed count on an item without batches stays without them
    if (p['bt'] is Map || (btSet && !(intent['plain'] == true && old['bt'] is! Map))) {
      if (p['bt'] is! Map) {
        final cur = {'qty': stock['qty'], 'loose': stock['loose'], 'subCount': p['subCount'], 'expiryDates': stock['expiryDates'], 'expiryDate': stock['expiryDate']};
        final base = getBatches(cur);
        p['bt'] = btFromArr([...base, if (base.isEmpty) ...dateRows(getProductExpiryDates(cur))]);
      }
      final bt = <String, dynamic>{...(p['bt'] as Map).cast<String, dynamic>()}..removeWhere((k, _) => removed.contains(btDate(k)));
      p['bt'] = bt;
      final arr = getBatches(p, surplusTo: added.isEmpty ? null : added.first);
      final keep = dateRows([...btDateOnly(p), ...added]).where((x) => !arr.any((a) => a['e'] == x['e']));
      final out = btFromArr([...arr, ...keep]);
      p['bt'] = out;
      final ds = {for (final k in out.keys) if (btDate(k).isNotEmpty) btDate(k)}.toList()..sort();
      p['expiryDates'] = ds;
      p['expiryDate'] = ds.isEmpty ? '' : ds.first;
      btOut = true;
    }

    if (dq != 0) stockData['qty'] = increment(dq);
    if (dl != 0) stockData['loose'] = increment(dl);
    // the window of the card counts the item whether a number changed or not
    if (card || ((dq != 0 || dl != 0) && old['counted'] != true)) stockData['counted'] = true;
    if (btOut || added.isNotEmpty || removed.isNotEmpty) {
      stockData['expiryDates'] = p['expiryDates'];
      stockData['expiryDate'] = p['expiryDate'];
    }
    if (btOut) stockData['bt'] = _btWrite(p['bt'] as Map, stock['bt']);
    final inStock = !truthy(old['arch']) && (total.q > 0 || total.l > 0);
    if (inStock != pub['inStock']) pubData['inStock'] = inStock;
  }

  // the web's LOG_FIELDS order (flushQty logs the quantity alone)
  if (type == 'quick' && intent['win'] == true) {
    // the count window logs the labels (openCountDialog), even when equal
    // the web names the parts after its partNorm (a size typed as a number reads «جزء»)
    final cur = str(p['subType']).trim(), size = partSizeCalc(str(p['meta']), subCountOf(p));
    final named = hasRetail(p) && size.isNotEmpty && !RegExp(r'^\d+(\.\d+)?$').hasMatch(cur) ? {...p, 'subType': size} : p;
    changes.add({'f': 'الكمية', 'from': stockLabel(old), 'to': stockLabel(named)});
  } else {
    _diff(changes, 'الكمية', old['qty'], p['qty']);
  }
  if (type != 'quick' && type != 'date') {
  _diff(changes, 'السعر', old['price'], p['price']);
  _diff(changes, 'حد التنبيه', old['minQty'], p['minQty']);
  _diff(changes, 'الباركود', old['barcode'], p['barcode']);
  _diff(changes, 'سعر الجزء', old['subPrice'], p['subPrice']);
  if (hasRetail(old)) _diff(changes, 'أجزاء مفتوحة', intOf(old['loose']), intOf(p['loose']));
  _diff(changes, 'النفاذ', getProductExpiryDates(old).join(', '), getProductExpiryDates(p).join(', '));
  if (pubData.containsKey('barcodes') && !pubData.containsKey('barcode')) changes.add({'f': 'باركود', 'from': '', 'to': (pubData['barcodes'] as List).last});
  }

  final key = str(intent['key']), nowIso = str(intent['ts']), email = str(intent['email']);
  final writes = <Write>[
    _w('update', 'pharmacy_products/$pid', {...pubData, 'mt': intent['mt'], '_su': serverTs}),
    if (stockData.isNotEmpty) _w('setMerge', 'pharmacy_stock/$pid', {'id': pid, ...stockData, '_su': serverTs}),
    _w('set', 'pharmacy_log/${key}_$pid', {
      'at': nowIso,
      'by': email.isEmpty ? 'غير معروف' : email,
      'action': type == 'card' || dq != 0 || dl != 0 ? 'qty' : 'edit',
      'productId': pid,
      'name': _clip(str(p['name']), 120),
      // the window of the card logs one line: the count before and after
      'changes': type == 'card' ? [{'f': 'الكمية (شاشة البيع)', 'from': _stockTxt(old, old), 'to': _stockTxt(old, p)}] : changes.take(12).toList(),
    }),
  ];
  var move = '';
  // as the web, the window of the card always records when the item was counted
  if (type == 'card' || dq != 0 || dl != 0) {
    move = 'pharmacy_moves/$key';
    final q = intOf(p['qty']), l = intOf(p['loose']);
    writes.add(_w('set', move, {
      'key': key,
      'kind': 'count',
      'inv': '',
      'no': '',
      'by': str(intent['by']),
      'uid': str(intent['uid']),
      'ts': nowIso,
      'lines': [
        {'p': pid, 'dq': dq, 'dl': dl, 'q': q, 'l': l, 'countedQty': q, 'systemQtyAtCount': q - dq}
      ],
    }));
  }
  return Chunk(move, writes);
}

/// The batches as written: each one whole, the ones gone deleted.
Json _btWrite(Map bt, Object? cur) {
  final bm = <String, dynamic>{
    for (final x in bt.entries)
      '${x.key}': {
        'q': (x.value as Map)['q'],
        'l': (x.value as Map)['l'],
        'd': truthy((x.value as Map)['d']) ? 1 : deleteField,
        'pr': num0((x.value as Map)['pr']) > 0 ? (x.value as Map)['pr'] : deleteField,
      }
  };
  if (cur is Map) {
    for (final k in cur.keys) {
      if (!bm.containsKey(k)) bm['$k'] = deleteField;
    }
  }
  return bm;
}

/// invoice.js stockTxt.
String _stockTxt(Map item, Map s) {
  final q = intOf(s['qty']), l = intOf(s['loose']);
  return hasRetail(item) && l != 0 ? '$q+$l' : '$q';
}

/// A whole number as typed: Arabic digits too, no sign, no fraction.
/// Empty is null; anything else that is not a number is -1.
int? wholeNumber(String text) {
  final t = String.fromCharCodes([
    for (final c in text.trim().runes) c >= 0x660 && c <= 0x669 ? 48 + c - 0x660 : (c >= 0x6F0 && c <= 0x6F9 ? 48 + c - 0x6F0 : c),
  ]);
  if (t.isEmpty) return null;
  return RegExp(r'^\d{1,8}$').hasMatch(t) ? int.parse(t) : -1;
}

/// The fields of the edit screen, as they were when it opened.
String editMeaning(Map p) => jsonEncode(_canon([p['price'], p['subPrice'], barcodesOf(p), p['minQty']]));

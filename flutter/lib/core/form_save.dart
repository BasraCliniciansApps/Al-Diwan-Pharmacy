// «تعديل الصنف»: everything one save of the item form writes. Port of the web's
// saveFormProduct: the item as it is to be, then the same delta writes a
// purchase list uses (puProductWrites): quantities as differences, the cost in
// its own document once split. Only what the form changed is taken from it.
//
//   intent {type: 'form', pid, …, edit: {fields?, barcodes?, price?, part?,
//     minQty?, mode?, markup?, cost?, subCount?, subType?, sellPri?, qty?,
//     loose?, rows?, counted?}, ctx: {split, cost, scan, pricing}}
import 'js.dart';
import 'merge.dart';
import 'pricing.dart';
import 'purchase_entry.dart' show puProductWrites;
import 'sale/writes.dart';
import 'stock.dart';
import 'stock_edit.dart';

/// Whether the edit changes how many there are.
bool formCounts(Map edit) => const ['qty', 'loose', 'rows', 'subCount'].any(edit.containsKey);

/// Whether it changes the buying side (the manager's alone).
bool formCost(Map edit) => const ['cost', 'markup', 'mode'].any(edit.containsKey);

Chunk buildFormChunk({required Json pub, required Json stock, required Map intent}) {
  final pid = intOf(intent['pid']);
  final edit = (intent['edit'] as Map).cast<String, dynamic>();
  final ctx = (intent['ctx'] as Map).cast<String, dynamic>();
  final split = ctx['split'] == true, owner = ctx['owner'] == true;
  final costDoc = ctx['cost'] is Map ? (ctx['cost'] as Map).cast<String, dynamic>() : null;
  final old = mergeProduct(pub, stock, costDoc);
  // an archived item takes nothing but being brought back (catArchiveOne)
  if (truthy(old['arch']) && !(edit.length == 1 && edit['arch'] == false)) throw StockBlocked('المادة مؤرشفة. استرجعها أولاً من «سجل الأدوية».');
  if (formCost(edit) && !owner) throw StockBlocked('سعر الشراء وطريقة التسعير للمدير فقط');
  final p = <String, dynamic>{...old};
  final extra = <String, dynamic>{};
  final changes = <Json>[];

  if (edit['fields'] is Map) {
    for (final e in (edit['fields'] as Map).entries) {
      final k = '${e.key}';
      if (!formFields.containsKey(k)) throw StockBlocked('حقل لا يُعدَّل من الهاتف');
      if (k == 'name' && str(e.value).trim().isEmpty) throw StockBlocked('يرجى إدخال اسم الصنف أولاً');
      p[k] = e.value;
      extra[k] = e.value;
    }
  }
  if (edit.containsKey('barcodes')) {
    final list = [for (final c in edit['barcodes'] as List) str(c)];
    p['barcodes'] = extra['barcodes'] = list;
    p['barcode'] = extra['barcode'] = list.isEmpty ? '' : list.first;
  }

  if (edit.containsKey('arch')) p['arch'] = extra['arch'] = edit['arch'] == true;

  // the items offered with this one; «link» is the first, for older copies
  if (edit.containsKey('links')) {
    final list = [for (final x in edit['links'] as List) <String, dynamic>{'pid': intOf((x as Map)['pid']), 'qty': intOf(x['qty']) < 1 ? 1 : intOf(x['qty'])}];
    p['links'] = extra['links'] = list;
    p['link'] = extra['link'] = list.isEmpty ? null : list.first;
  }

  // «البدائل»: this item's own group here, the others' after its writes
  final groups = edit['alts'] is Map ? {for (final e in (edit['alts'] as Map).entries) intOf(e.key): e.value == null ? null : str(e.value)} : const <int, String?>{};
  if (groups.containsKey(pid)) {
    final g = groups[pid];
    if (g == null) {
      p.remove('subGid');
    } else {
      p['subGid'] = g;
    }
    extra['subGid'] = g ?? deleteField;
  }

  // the parts of a pack
  final count = edit.containsKey('subCount') ? intOf(edit['subCount']) : subCountOf(old);
  final retail = count > 1;
  if (edit.containsKey('subCount')) p['subCount'] = retail ? count : 0;
  if (edit.containsKey('subType')) p['subType'] = str(edit['subType']).trim();
  if (edit.containsKey('sellPri')) p['sellPri'] = extra['sellPri'] = retail ? str(edit['sellPri']) : '';

  // the price: typed, or worked out from the cost
  if (edit.containsKey('cost')) p['costPrice'] = tidy(num0(edit['cost']));
  if (edit.containsKey('price')) {
    if (num0(edit['price']) <= 0) throw StockBlocked('اكتب سعر البيع');
    p['price'] = tidy(num0(edit['price']));
  }
  if (formCost(edit)) {
    final mode = edit.containsKey('mode') ? str(edit['mode']) : (str(old['pricing']).isEmpty ? 'manual' : str(old['pricing']));
    final cost = num0(p['costPrice']);
    final pricing = (ctx['pricing'] as Map).cast<String, dynamic>();
    p['pricing'] = mode;
    if (mode == 'percent') {
      final m = edit.containsKey('markup') ? edit['markup'] : old['markupPct'];
      if (cost <= 0 || m == null || str(m).isEmpty || num0(m) < 0) throw StockBlocked('التسعير بنسبة مئوية يحتاج سعر الشراء ونسبة الإضافة (%)');
      p['markupPct'] = tidy(num0(m));
      p['price'] = markupCalc(cost, num0(m), pricing);
    } else {
      if (truthy(old['markupPct'])) p['markupPct'] = null;
      if (mode == 'syndicate') {
        final r = syndCalc(cost, pricing);
        if (cost <= 0 || r == null) throw StockBlocked('التسعير حسب كتاب النقابة يحتاج سعر الشراء');
        p['price'] = tidy(num0(r['price']));
      }
    }
  }

  // the part price (data.js readRetailForm, subManualNorm)
  if (edit.containsKey('subCount') && !retail) {
    p['subType'] = '';
    p['subPrice'] = 0;
    p['subManual'] = false;
    p['sellPri'] = extra['sellPri'] = '';
  } else if (retail) {
    final typed = edit.containsKey('part') ? num0(edit['part']) : 0;
    if (typed > 0) {
      p['subPrice'] = tidy(typed);
      p['subManual'] = tidy(num0(p['price']));
    } else if (edit.containsKey('part') || edit.containsKey('subCount') || num0(p['price']) != num0(old['price'])) {
      p['subPrice'] = subPriceCalc(p['price'], count);
      p['subManual'] = false;
    }
    if (edit.containsKey('subCount') && !edit.containsKey('sellPri') && str(old['sellPri']).isEmpty) p['sellPri'] = extra['sellPri'] = 'pack';
  }

  // the count: the batches when they have numbers, else what was typed
  var clearBt = false;
  if (formCounts(edit)) {
    final rows = [
      for (final r in (edit['rows'] as List? ?? const []))
        {'e': str((r as Map)['e']), 'q': intOf(r['q']), 'l': retail ? intOf(r['l']) : 0, if (num0(r['pr']) > 0) 'pr': tidy(num0(r['pr']))}
    ];
    final sc = retail ? count : 1;
    int units(Map r) => intOf(r['q']) * sc + (retail ? intOf(r['l']) : 0);
    final typed = (edit.containsKey('qty') ? intOf(edit['qty']) : intOf(old['qty'])) * sc + (retail ? (edit.containsKey('loose') ? intOf(edit['loose']) : intOf(old['loose'])) : 0);
    var total = rows.fold<int>(0, (s, r) => s + units(r));
    final dated = [for (final r in rows) if (str(r['e']).isNotEmpty) r];
    if (total == 0) {
      // batches that had numbers and were all set to nothing: none are left
      final emptied = edit.containsKey('rows') && !edit.containsKey('qty') && !edit.containsKey('loose') && getBatches(old).any((b) => intOf(b['q']) > 0 || intOf(b['l']) > 0);
      total = emptied || typed < 0 ? 0 : typed;
      // one date without a count: the whole quantity is its
      if (total > 0 && dated.length == 1) {
        dated.first['q'] = total ~/ sc;
        dated.first['l'] = total % sc;
      }
    } else if ((edit.containsKey('qty') || edit.containsKey('loose')) && typed != total) {
      throw StockBlocked('العدد يتبع مجموع الوجبات. عدّل أعداد الوجبات نفسها.');
    }
    p['qty'] = total ~/ sc;
    p['loose'] = retail ? total % sc : 0;
    if (edit.containsKey('rows')) {
      final live = [for (final r in rows) if (units(r) > 0) r];
      final dates = {for (final r in dated) str(r['e'])}.toList()..sort();
      p['expiryDates'] = dates;
      p['expiryDate'] = dates.isEmpty ? '' : dates.first;
      if (live.isEmpty) {
        p.remove('bt');
        clearBt = stock['bt'] is Map;
      } else {
        p['bt'] = btFromArr([...live, ...dateRows(dates).where((x) => !live.any((b) => b['e'] == x['e']))]);
      }
    }
  }

  final mt = intOf(intent['mt']);
  final out = puProductWrites(pid: pid, old: old, p: p, pub: pub, stock: stock, split: split, scan: (ctx['scan'] as Map).cast<String, dynamic>(), mt: mt, mtSet: true, pubExtra: extra);

  final writes = <Write>[];
  final counts = formCounts(edit), money = formCost(edit);
  for (final w in out.writes) {
    final path = w['path'] as String;
    final data = (w['data'] as Map).cast<String, dynamic>();
    if (path.startsWith('pharmacy_products/')) {
      // the sellers' limit comes from the cost: only the manager's phone knows it
      if (!owner) data.remove('dlim');
      // an archived item counts as not there
      if (edit.containsKey('arch')) data['inStock'] = edit['arch'] != true && (intOf(p['qty']) > 0 || intOf(p['loose']) > 0);
      writes.add(w);
    } else if (path.startsWith('pharmacy_cost/')) {
      if (money) writes.add(w);
    } else {
      final u = <String, dynamic>{'id': pid};
      if (counts) {
        for (final k in const ['qty', 'loose', 'bt', 'expiryDates', 'expiryDate']) {
          if (data.containsKey(k)) u[k] = data[k];
        }
        if (clearBt) u['bt'] = {for (final k in (stock['bt'] as Map).keys) '$k': deleteField};
        if (old['counted'] != true) u['counted'] = true;
      }
      if (money && !split) {
        for (final k in const ['costPrice', 'markupPct', 'lastPurchase']) {
          if (data.containsKey(k)) u[k] = data[k];
        }
      }
      // a new percentage with the same cost is still written
      if (money && !split && p.containsKey('markupPct') && p['markupPct'] != old['markupPct']) u['markupPct'] = p['markupPct'] ?? deleteField;
      if (edit.containsKey('minQty')) u['minQty'] = edit['minQty'] ?? deleteField;
      if (edit.containsKey('counted')) u['counted'] = edit['counted'] == true;
      if (u.length > 1) writes.add({'m': 'setMerge', 'path': path, 'data': {...u, '_su': serverTs}});
    }
  }

  for (final e in groups.entries) {
    if (e.key == pid) continue;
    writes.add({'m': 'update', 'path': 'pharmacy_products/${e.key}', 'data': {'subGid': e.value ?? deleteField, 'mt': mt, 'metaUpdatedAt': mt, '_su': serverTs}});
  }

  void diff(String label, Object? a, Object? b) {
    final x = a == null ? '' : (a is List ? a.join('، ') : jsStr(a)), y = b == null ? '' : (b is List ? b.join('، ') : jsStr(b));
    if (x != y) changes.add({'f': label, 'from': x.length > 60 ? x.substring(0, 60) : x, 'to': y.length > 60 ? y.substring(0, 60) : y});
  }

  for (final e in formFields.entries) {
    if (extra.containsKey(e.key)) diff(e.value, old[e.key], p[e.key]);
  }
  diff('السعر', old['price'], p['price']);
  diff('الباركود', old['barcode'], p['barcode']);
  if (edit.containsKey('arch')) diff('الأرشفة', truthy(old['arch']) ? 'مؤرشفة' : 'ظاهرة', truthy(p['arch']) ? 'مؤرشفة' : 'ظاهرة');
  if (groups.isNotEmpty) changes.add({'f': 'سجل البدائل', 'from': str(old['subGid']), 'to': str(p['subGid'])});
  if (edit.containsKey('links')) {
    String ids(Object? v) => v is List ? [for (final x in v) if (x is Map) jsStr(x['pid'])].join('، ') : '';
    diff('المواد المرافقة', ids(old['links']), ids(p['links']));
  }
  if (edit.containsKey('minQty')) diff('حد التنبيه', old['minQty'], edit['minQty']);
  diff('الكمية', old['qty'], p['qty']);
  diff('أجزاء مفتوحة', intOf(old['loose']), intOf(p['loose']));
  diff('سعر الجزء', old['subPrice'], p['subPrice']);
  diff('النفاذ', getProductExpiryDates(old), getProductExpiryDates(p));

  final key = str(intent['key']), email = str(intent['email']);
  final dq = intOf(p['qty']) - intOf(old['qty']), dl = intOf(p['loose']) - intOf(old['loose']);
  writes.add({
    'm': 'set',
    'path': 'pharmacy_log/${key}_$pid',
    'data': {
      'at': str(intent['ts']),
      'by': email.isEmpty ? 'غير معروف' : email,
      'action': dq != 0 || dl != 0 ? 'qty' : 'edit',
      'productId': pid,
      'name': str(p['name']).length > 120 ? str(p['name']).substring(0, 120) : str(p['name']),
      'changes': changes.take(12).toList(),
    },
  });
  var move = '';
  if (dq != 0 || dl != 0) {
    move = 'pharmacy_moves/$key';
    writes.add({'m': 'set', 'path': move, 'data': {'key': key, 'kind': 'count', 'inv': '', 'no': '', 'by': str(intent['by']), 'uid': str(intent['uid']), 'ts': str(intent['ts']), 'lines': [out.move]}});
  }
  return Chunk(move, writes);
}

/// What the form's save was made from: a change of any of these on the server
/// since then refuses it.
String formBasis(Map intent, Map pub, Map stock, Map? cost) {
  final edit = intent['edit'] as Map;
  final retail = const ['subCount', 'part', 'price', 'subType', 'sellPri'].any(edit.containsKey) || formCost(edit);
  return canonJson({
    if (edit['fields'] is Map)
      for (final k in (edit['fields'] as Map).keys) '$k': pub['$k'],
    if (edit.containsKey('barcodes')) 'barcodes': [pub['barcode'], pub['barcodes']],
    if (edit.containsKey('arch')) 'arch': pub['arch'],
    if (edit.containsKey('links')) 'links': [pub['link'], pub['links']],
    if (edit.containsKey('alts')) 'alts': pub['subGid'],
    if (retail) 'retail': [pub['price'], pub['pricing'], pub['subPrice'], pub['subCount'], pub['subType'], pub['sellPri'], pub['subManual']],
    if (formCounts(edit)) 'count': [intOf(stock['qty']), intOf(stock['loose']), stock['bt'], stock['expiryDates']],
    if (edit.containsKey('minQty')) 'minQty': stock['minQty'],
    if (edit.containsKey('counted')) 'counted': stock['counted'],
    if (formCost(edit)) 'cost': [for (final k in const ['costPrice', 'markupPct']) (cost?[k] ?? stock[k])],
  });
}

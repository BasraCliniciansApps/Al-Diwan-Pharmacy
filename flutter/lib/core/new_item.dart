// Adding an item from the phone. Port of what the web's item form writes for a
// new item (data.js saveFormProduct -> writeProductBatch / splitProduct), with
// a count move beside it. No cost field is ever written, so no `dlim` either.
//
// The intent, stored with the operation (its pid is the item's id):
//   {type: 'new', pid, ts, mt, by, uid, email,
//    item: {name, brand, department, category, form, formOther, active, meta,
//           price, pricing, subCount, subType, subPrice (0: automatic), sellPri,
//           barcodes, minQty, rows: [{e, q, l, pr}]}}
import 'barcode.dart';
import 'display.dart';
import 'js.dart';
import 'pricing.dart';
import 'sale/writes.dart';
import 'stock_edit.dart';

const genericBrand = 'GENERIC';

String newItemMove(int id) => 'pharmacy_moves/n$id';

/// data.js partSizeCalc: pieces per pack divided by the parts, or ''.
String partSizeCalc(String meta, int parts) {
  String latin(String x) => String.fromCharCodes([
        for (final c in x.runes) c >= 0x660 && c <= 0x669 ? 48 + c - 0x660 : (c >= 0x6F0 && c <= 0x6F9 ? 48 + c - 0x6F0 : c),
      ]);
  if (parts < 2) return '';
  final t = latin(meta).trim();
  if (t.isEmpty || RegExp(r'(?:\d\s*(?:mg|mcg|µg|ml|g|iu|%|cm|mm|l|kg)\b|[\/%+×*])', caseSensitive: false).hasMatch(t) || RegExp(r'\d\s*x\s*\d', caseSensitive: false).hasMatch(t)) return '';
  final nums = RegExp(r'\d+').allMatches(t).toList();
  if (nums.length != 1) return '';
  final n = int.tryParse(nums.single.group(0)!) ?? 0;
  return n >= parts && n % parts == 0 ? '${n ~/ parts}' : '';
}

List<String> _strings(Object? v) => v is List ? [for (final x in v) if (x is String && x.isNotEmpty) x] : [];

/// data.js deptList: an old department with no item left is hidden.
List<String> deptList(Json settings, Iterable<Json> products) {
  final all = _strings(settings['departments']);
  final legacy = settings['taxLegacy'] is Map ? _strings((settings['taxLegacy'] as Map)['d']) : const <String>[];
  final used = {
    for (final p in products) ...[if (truthy(p['department'])) jsStr(p['department']), ..._strings(p['extraDepartments'])]
  };
  final list = [for (final d in all) if (!legacy.contains(d) || used.contains(d)) d];
  return list.isEmpty ? all : list;
}

/// data.js subsFor: the categories of the chosen department, and those that
/// belong to none.
List<String> subsFor(Json settings, String department) {
  final all = _strings(settings['subCategories']);
  final links = settings['deptSubs'] is Map ? settings['deptSubs'] as Map : const {};
  final legacy = settings['taxLegacy'] is Map ? _strings((settings['taxLegacy'] as Map)['c']) : const <String>[];
  final assigned = {for (final a in links.values) ..._strings(a)};
  final own = [for (final c in _strings(links[department])) if (all.contains(c)) c];
  final list = own.isNotEmpty
      ? [...own, for (final c in all) if (!assigned.contains(c) && !legacy.contains(c)) c]
      : [for (final c in all) if (!assigned.contains(c)) c];
  return list.isEmpty ? all : list;
}

String _plain(Object? s) => str(s).toLowerCase().replaceAll(RegExp('[^a-z0-9\u0600-\u06FF]'), '');

int _lev(String a, String b) {
  var prev = [for (var i = 0; i <= b.length; i++) i];
  for (var i = 1; i <= a.length; i++) {
    final cur = [i];
    for (var j = 1; j <= b.length; j++) {
      final x = prev[j] + 1, y = cur[j - 1] + 1, z = prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      cur.add(x < y ? (x < z ? x : z) : (y < z ? y : z));
    }
    prev = cur;
  }
  return prev[b.length];
}

/// formsec.js fsDupes, the name part: items that may be the same medicine.
List<Json> similarNames(String name, Iterable<Json> products) {
  final n = _plain(name);
  final out = <Json>[];
  if (n.length < 4) return out;
  for (final p in products) {
    final o = _plain(p['name']);
    if (o.isEmpty) continue;
    final shorter = o.length < n.length ? o.length : n.length;
    if (o == n || (shorter >= 6 && (o.contains(n) || n.contains(o))) || (n.length >= 6 && (o.length - n.length).abs() <= 2 && _lev(o, n) <= 2)) {
      out.add(p);
      if (out.length == 3) break;
    }
  }
  return out;
}

/// The barcodes of the intent, as stored.
List<String> newItemCodes(Map intent) {
  final out = <String>[];
  for (final b in ((intent['item'] as Map)['barcodes'] as List? ?? const [])) {
    final c = cleanBarcode(b);
    if (c.isNotEmpty && !out.contains(c)) out.add(c);
  }
  return out;
}

Write _set(String path, Map data) => {'m': 'set', 'path': path, 'data': tidyDeep(data)};

/// Everything one new item writes: product, stock, its count move and the log,
/// in one batch.
Chunk buildNewItem(Map intent) {
  final id = intOf(intent['pid']);
  final item = (intent['item'] as Map).cast<String, dynamic>();
  String text(String k) => str(item[k]).trim();
  final name = text('name'), department = text('department'), category = text('category');
  final price = num0(item['price']);
  final pricing = text('pricing').isEmpty ? 'manual' : text('pricing');
  if (name.isEmpty) throw StockBlocked('اكتب اسم المادة');
  if (department.isEmpty) throw StockBlocked('اختر القسم');
  if (category.isEmpty) throw StockBlocked('اختر التصنيف');
  // purchase2.js ptCommit: an item made from the purchase list's table is
  // «incomplete»: its name and company, no price yet (its cost comes with the
  // list, where the cost is kept as every list keeps it)
  final incomplete = truthy(item['incomplete']);
  if (price <= 0 && !incomplete) throw StockBlocked('اكتب سعر البيع');
  if (pricing != 'manual' && pricing != 'free') throw StockBlocked('هذا النوع من التسعير يُضاف من الموقع');
  final count = intOf(item['subCount']);
  final parts = count > 1 ? count : 0;
  if (parts > 0 && text('subType').isEmpty) throw StockBlocked('اكتب حجم الجزء');
  final typed = num0(item['subPrice']);
  final retail = <String, dynamic>{'subCount': parts};

  // data.js fbtResult
  final shape = <String, dynamic>{'subCount': parts};
  final rows = <Json>[
    for (final r in (item['rows'] as List? ?? const []))
      () {
        final n = normCount(shape, intOf((r as Map)['q']), intOf(r['l']));
        return <String, dynamic>{'e': str(r['e']), 'q': n.q, 'l': n.l, if (num0(r['pr']) > 0) 'pr': num0(r['pr'])};
      }()
  ];
  final total = rowsTotal(shape, rows);
  final live = [for (final r in rows) if (rowUnits(shape, r) > 0) r];
  final dates = {for (final r in rows) if (str(r['e']).isNotEmpty) str(r['e'])}.toList()..sort();
  final codes = newItemCodes(intent);
  final has = total.q > 0 || total.l > 0;

  final pub = <String, dynamic>{
    'id': id,
    'name': name,
    'brand': text('brand').isEmpty ? genericBrand : text('brand'),
    'department': department,
    'category': category,
    'extraDepartments': <String>[],
    'extraCategories': <String>[],
    'form': text('form'),
    'formOther': text('formOther'),
    'activeIngredient': text('active'),
    'details': '',
    'meta': fixMetaOrder(text('meta')),
    'keywords': '',
    'price': price,
    'pricing': pricing,
    ...retail,
    'subType': parts > 0 ? text('subType') : '',
    'subPrice': parts == 0 ? 0 : (typed > 0 ? typed : subPriceCalc(price, parts)),
    'subManual': parts > 0 && typed > 0 ? price : false,
    'sellPri': parts > 0 ? (text('sellPri').isEmpty ? 'pack' : text('sellPri')) : '',
    'links': <Object>[],
    'link': null,
    'barcode': codes.isEmpty ? '' : codes.first,
    'barcodes': codes,
    'img': '',
    'inStock': has,
    if (incomplete) 'incomplete': true,
    'mt': intent['mt'],
    '_su': serverTs,
  };
  final stock = <String, dynamic>{
    'id': id,
    'qty': total.q,
    'loose': total.l,
    if (has) 'counted': true,
    'minQty': item['minQty'],
    if (live.isNotEmpty) 'bt': btFromArr([...live, ...dateRows(dates).where((x) => !live.any((b) => b['e'] == x['e']))]),
    'expiryDates': dates,
    'expiryDate': dates.isEmpty ? '' : dates.first,
    '_su': serverTs,
  };
  final key = 'n$id', at = str(intent['ts']), email = str(intent['email']);
  return Chunk(newItemMove(id), [
    _set('pharmacy_products/$id', pub),
    _set('pharmacy_stock/$id', stock),
    _set(newItemMove(id), {
      'key': key,
      'kind': 'count',
      'inv': '',
      'no': '',
      'by': str(intent['by']),
      'uid': str(intent['uid']),
      'ts': at,
      'lines': [
        {'p': id, 'dq': total.q, 'dl': total.l, 'q': total.q, 'l': total.l, 'countedQty': total.q, 'systemQtyAtCount': 0}
      ],
    }),
    _set('pharmacy_log/$key', {
      'at': at,
      'by': email.isEmpty ? 'غير معروف' : email,
      'action': 'add',
      'productId': id,
      'name': name.length > 120 ? name.substring(0, 120) : name,
      'changes': <Object>[],
    }),
  ]);
}

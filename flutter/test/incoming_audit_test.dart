// Saad's audit of «وارد جديد» (31/12/2026): what a list puts in the stock, by
// count and by expiry date, from saving to editing, cancelling and «تحديث المخزن».
// Synthetic items only, in memory: nothing is read or written anywhere else.
// Each case runs the real writes one after another on one copy of the documents.
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_stock.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/pricing.dart';
import 'package:diwan_next/core/purchase_entry.dart';
import 'package:diwan_next/core/sale/apply.dart';
import 'package:diwan_next/core/sale/cart.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/core/stock.dart';
import 'package:flutter_test/flutter_test.dart';

final _actor = Actor(uid: 'owner', owner: true, name: 'المدير', email: 'owner@demo.invalid');

class _Shop {
  _Shop({bool setup = false}) {
    docs['pharmacy_stock/_setup'] = {'on': setup};
    docs['pharmacy_cost/_meta'] = {'on': true};
  }
  final docs = <String, Json?>{};
  var _n = 0;

  void item(int id, Json stock) {
    docs['pharmacy_products/$id'] = {'id': id, 'name': 'Item $id', 'meta': '30 | Tablet', 'price': 5000, 'pricing': 'manual', 'inStock': intOf(stock['qty']) > 0};
    docs['pharmacy_stock/$id'] = {'id': id, 'counted': true, ...stock};
    docs['pharmacy_cost/$id'] = {'id': id, 'costPrice': 2500};
  }

  void _apply(List<Write> writes) {
    for (final w in writes) {
      final path = w['path'] as String;
      docs[path] = applyWrite(docs[path], w);
    }
  }

  /// «حفظ» of a new list, or of [editId] edited; the list's id.
  String save(List<Json> lines, {String? editId, String date = '2026-12-20'}) {
    final uid = 'u${++_n}';
    final draft = {'uid': uid, if (editId != null) 'editId': editId, 'supplier': 'Sample Store', 'no': '$_n', 'date': date, 'cash': false, 'paid': '', 'items': lines};
    Json? product(int id) => docs['pharmacy_products/$id'] == null ? null : mergeProduct(docs['pharmacy_products/$id']!, docs['pharmacy_stock/$id'], docs['pharmacy_cost/$id']);
    final review = priceCandidates(draft, product, defaultPricing(), docs['pharmacy_stock/_setup']?['on'] == true);
    _apply(buildPurchase(
      draft: draft,
      docs: docs,
      keepOrReplace: {for (final r in review) r.pid: 'keep'},
      seq: _n,
      supplierId: null,
      createdTs: '2026-12-26T09:00:0$_n.000Z',
      mt: _n,
      actor: _actor,
      dispName: (p) => str(p['name']),
    ));
    return editId ?? purchaseId(draft);
  }

  Json list(String id) => docs['pharmacy_purchases/$id']!;
  List<Json> get lists => [for (final e in docs.entries) if (e.key.startsWith('pharmacy_purchases/') && e.value != null) e.value!];

  void cancel(String id) => _apply(planListCancel(id, others: lists, today: '2026-12-26', ts: '2026-12-26T10:00:00.000Z', mt: 99, actor: _actor)(docs));
  void apply(String id, List<int> idxs) => _apply(planListApply(id, idxs, ts: '2026-12-26T10:00:00.000Z', mt: 98, actor: _actor)(docs));

  /// A sale of [n] (the stock's count goes down; the batches follow it, the
  /// oldest date first, as getBatches reads them).
  void sell(int id, int n) => docs['pharmacy_stock/$id'] = {...docs['pharmacy_stock/$id']!, 'qty': intOf(docs['pharmacy_stock/$id']!['qty']) - n};

  int qty(int id) => intOf(docs['pharmacy_stock/$id']!['qty']);

  /// The item's batches as the app shows them: date ('' = no date) to count.
  Map<String, int> batches(int id) => {for (final b in getBatches(docs['pharmacy_stock/$id']!)) str(b['e']): intOf(b['q'])};

  List<String> dates(int id) => getProductExpiryDates(docs['pharmacy_stock/$id']!);

  /// The stored batches add up to the stored count: nothing doubled or dropped.
  void whole(int id) {
    final s = docs['pharmacy_stock/$id']!;
    final bt = s['bt'];
    if (bt is! Map) return;
    final sum = bt.values.fold<int>(0, (t, b) => t + intOf((b as Map)['q']));
    expect(sum, intOf(s['qty']), reason: 'the batches of $id add up to its count');
  }
}

Json _line(int pid, int qty, {int bonus = 0, String expiry = '2028-01', List<Json>? xb, int? q0}) => {
      'pid': pid,
      'qty': '$qty',
      'bonus': bonus == 0 ? '' : '$bonus',
      'cost': '3000',
      'expiry': expiry,
      'batch': '',
      if (xb != null) 'xb': xb,
      if (q0 != null) 'q0': '$q0',
    };

/// Records holding maps: compared as they read (the batches come sorted by date).
void _see(Object actual, Object expected) => expect('$actual', '$expected');

void main() {
  test('a new item (none in the stock): the count and the bonus under the date typed', () {
    final s = _Shop()..item(1, {'qty': 0});
    s.save([_line(1, 10, bonus: 2)]);
    _see((s.qty(1), s.batches(1), s.dates(1)), (12, {'2028-01': 12}, ['2028-01']));
    s.whole(1);
  });

  test('an item in the stock with no date: its old count stays undated, the new under its date', () {
    final s = _Shop()..item(1, {'qty': 5});
    s.save([_line(1, 4)]);
    _see((s.qty(1), s.batches(1), s.dates(1)), (9, {'2028-01': 4, '': 5}, ['2028-01']));
    s.whole(1);
  });

  test('an item with an older date: both dates, each its own count', () {
    final s = _Shop()..item(1, {'qty': 5, 'bt': {'2027_03': {'q': 5, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'});
    s.save([_line(1, 6, expiry: '2028-06')]);
    _see((s.qty(1), s.batches(1), s.dates(1)), (11, {'2027-03': 5, '2028-06': 6}, ['2027-03', '2028-06']));
    s.whole(1);
  });

  test('the same date as one in the stock: added to it, not a second one', () {
    final s = _Shop()..item(1, {'qty': 5, 'bt': {'2027_03': {'q': 5, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'});
    s.save([_line(1, 3, expiry: '2027-03')]);
    _see((s.qty(1), s.batches(1)), (8, {'2027-03': 8}));
    s.whole(1);
  });

  test('one line over several dates, with bonus: each date its own count, the bonus on the first', () {
    final s = _Shop()..item(1, {'qty': 2, 'bt': {'2027_03': {'q': 2, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'});
    // 5 under 2028-01 (+2 bonus), 4 under 2029-02, 3 more under 2027-03
    s.save([_line(1, 12, bonus: 2, q0: 5, xb: [{'q': '4', 'expiry': '2029-02', 'batch': ''}, {'q': '3', 'expiry': '2027-03', 'batch': ''}])]);
    _see((s.qty(1), s.batches(1)), (2 + 14, {'2027-03': 5, '2028-01': 7, '2029-02': 4}));
    s.whole(1);
  });

  test('a list saved without a date: the count goes in undated, the item\'s dates stay', () {
    final s = _Shop()..item(1, {'qty': 3, 'bt': {'2027_03': {'q': 3, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'});
    s.save([_line(1, 4, expiry: '')]);
    _see((s.qty(1), s.batches(1), s.dates(1)), (7, {'2027-03': 3, '': 4}, ['2027-03']));
    s.whole(1);
  });

  test('saved twice (a retry): refused the second time, nothing counted twice', () {
    final s = _Shop()..item(1, {'qty': 0});
    final draft = {'uid': 'same', 'supplier': 'Sample Store', 'no': '1', 'date': '2026-12-20', 'cash': false, 'paid': '', 'items': [_line(1, 4)]};
    List<Write> once() => buildPurchase(draft: draft, docs: s.docs, keepOrReplace: const {}, seq: 1, supplierId: null, createdTs: '2026-12-26T09:00:00.000Z', mt: 1, actor: _actor, dispName: (p) => str(p['name']));
    s._apply(once());
    expect(once, throwsA(isA<EntryExists>()));
    expect(s.qty(1), 4);
  });

  test('the same item twice in one list: refused', () {
    final s = _Shop()..item(1, {'qty': 0});
    expect(() => s.save([_line(1, 2), _line(1, 3)]), throwsA(isA<EntryBlocked>()));
    expect(s.qty(1), 0);
  });

  test('edited: more, less, another date, a line taken off: only the difference moves', () {
    final s = _Shop()
      ..item(1, {'qty': 3, 'bt': {'2027_03': {'q': 3, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'})
      ..item(2, {'qty': 0});
    final id = s.save([_line(1, 4), _line(2, 5, expiry: '2029-01')]);
    _see((s.qty(1), s.batches(1)), (7, {'2027-03': 3, '2028-01': 4}));
    s.save([_line(1, 6), _line(2, 5, expiry: '2029-01')], editId: id);
    _see((s.qty(1), s.batches(1)), (9, {'2027-03': 3, '2028-01': 6}));
    s.save([_line(1, 2), _line(2, 5, expiry: '2029-01')], editId: id);
    _see((s.qty(1), s.batches(1)), (5, {'2027-03': 3, '2028-01': 2}));
    s.save([_line(1, 2, expiry: '2028-06'), _line(2, 5, expiry: '2029-01')], editId: id);
    _see((s.qty(1), s.batches(1), s.dates(1)), (5, {'2027-03': 3, '2028-06': 2}, ['2027-03', '2028-06']));
    s.save([_line(1, 2, expiry: '2028-06')], editId: id);
    _see((s.qty(2), s.batches(2), s.dates(2)), (0, <String, int>{}, <String>[]));
    _see((s.qty(1), s.batches(1)), (5, {'2027-03': 3, '2028-06': 2}));
    s.whole(1);
    s.whole(2);
  });

  test('edited when another list since added to the same date: that list\'s count stays', () {
    final s = _Shop()..item(1, {'qty': 0});
    final a = s.save([_line(1, 4)]);
    s.save([_line(1, 6)]);
    expect(s.batches(1), {'2028-01': 10});
    s.save([_line(1, 4, expiry: '2028-09')], editId: a);
    _see((s.qty(1), s.batches(1)), (10, {'2028-01': 6, '2028-09': 4}));
    s.whole(1);
  });

  test('cancelled: what it put in comes out of its dates; after a sale no less than nothing', () {
    final s = _Shop()..item(1, {'qty': 3, 'bt': {'2027_03': {'q': 3, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'});
    final id = s.save([_line(1, 6, bonus: 1, q0: 3, xb: [{'q': '3', 'expiry': '2029-02', 'batch': ''}])]);
    _see((s.qty(1), s.batches(1)), (10, {'2027-03': 3, '2028-01': 4, '2029-02': 3}));
    s.cancel(id);
    _see((s.qty(1), s.batches(1), s.dates(1)), (3, {'2027-03': 3}, ['2027-03']));
    s.whole(1);

    final t = _Shop()..item(1, {'qty': 0});
    final b = t.save([_line(1, 4)]);
    t.sell(1, 3);
    t.cancel(b);
    _see((t.qty(1), t.batches(1)), (0, <String, int>{}));
  });

  test('«لا تحدّث المخزن» (setup mode) then «تحديث المخزن»: in once, at the right dates', () {
    final s = _Shop(setup: true)..item(1, {'qty': 2, 'counted': false, 'bt': {'2027_03': {'q': 2, 'l': 0}}, 'expiryDates': ['2027-03'], 'expiryDate': '2027-03'});
    final id = s.save([_line(1, 5, bonus: 1, q0: 3, xb: [{'q': '2', 'expiry': '2029-02', 'batch': ''}])]);
    // left out of the stock: the count stays, the dates are kept as dates
    _see((s.qty(1), s.list(id)['items'][0]['applied']), (2, false));
    s.apply(id, [0]);
    _see((s.qty(1), s.batches(1), s.list(id)['items'][0]['applied']), (8, {'2027-03': 2, '2028-01': 4, '2029-02': 2}, true));
    // pressed again: refused («لا توجد مادة تحتاج التحديث»), nothing more
    expect(() => s.apply(id, [0]), throwsA(anything));
    expect(s.qty(1), 8);
    s.whole(1);
  });

  test('an old item with two dates and no batches: its dates stay, its old count undated (app only)', () {
    // the web drops the two dates (test/golden/entry.json, legacy_dates); Saad
    // chose to keep them in the app (31/12/2026)
    final s = _Shop()..item(1, {'qty': 5, 'expiryDates': ['2027-02', '2027-11'], 'expiryDate': '2027-02'});
    s.save([_line(1, 4)]);
    _see((s.qty(1), s.batches(1), s.dates(1)), (9, {'2028-01': 4, '': 5}, ['2027-02', '2027-11', '2028-01']));
    s.whole(1);
  });

  test('a new ministry price: «إبقاء القديم» keeps the old boxes at their price, the same date or another', () {
    // old: 5 at 2028-01, sold at the item's price (5000); a list at 6000
    for (final exp in ['2028-01', '2029-03']) {
      final s = _Shop()..item(1, {'qty': 5, 'bt': {'2028_01': {'q': 5, 'l': 0}}, 'expiryDates': ['2028-01'], 'expiryDate': '2028-01'});
      s.save([{..._line(1, 4, expiry: exp), 'pprice': '6000'}]);
      final bt = (s.docs['pharmacy_stock/1']!['bt'] as Map).map((k, v) => MapEntry('$k', '${(v as Map)['q']}@${v['pr'] ?? 'item'}'));
      // the old 5 carry 5000; the new 4 the item's price, now 6000
      _see((s.qty(1), intOf(s.docs['pharmacy_products/1']!['price']), bt['2028_01~5000'] ?? bt['2028_01'], bt[exp.replaceAll('-', '_')]), (9, 6000, '5@5000', exp == '2028-01' ? '4@item' : '4@item'));
      s.whole(1);
    }
  });

  test('a new ministry price, «استبدال بالجديد»: every box at the new price', () {
    final s = _Shop()..item(1, {'qty': 5, 'bt': {'2028_01': {'q': 5, 'l': 0}}, 'expiryDates': ['2028-01'], 'expiryDate': '2028-01'});
    final draft = {'uid': 'r1', 'supplier': 'Sample Store', 'no': '1', 'date': '2026-12-20', 'cash': false, 'paid': '', 'items': [{..._line(1, 4, expiry: '2029-03'), 'pprice': '6000'}]};
    s._apply(buildPurchase(draft: draft, docs: s.docs, keepOrReplace: const {1: 'replace'}, seq: 1, supplierId: null, createdTs: '2026-12-26T09:00:00.000Z', mt: 1, actor: _actor, dispName: (p) => str(p['name'])));
    final bt = s.docs['pharmacy_stock/1']!['bt'] as Map;
    expect(bt.values.any((b) => num0((b as Map)['pr']) > 0), isFalse);
    _see((s.qty(1), s.batches(1)), (9, {'2028-01': 5, '2029-03': 4}));
  });

  test('selling from one date at two prices: the old price first, then the new (app only)', () {
    // 5 old boxes at 5000 and 4 new at the item's price, all 2028-01; another date later
    List<UnitBatch> bat() => [UnitBatch('2028-01', 0, 4), UnitBatch('2028-01', 5000, 5), UnitBatch('2029-03', 0, 3)];
    final p = {'subCount': 1};
    String take(num n) => billAllocate(bat(), p, 'box', n, DateTime(2026, 12, 31)).map((a) => '${a.n}@${a.e}/${a.pr}').join(' ');
    expect(take(3), '3@2028-01/5000');
    expect(take(7), '5@2028-01/5000 2@2028-01/0');
    // the nearest date still goes first, whatever its price
    expect(take(10), '5@2028-01/5000 4@2028-01/0 1@2029-03/0');
  });
}

// What «سجل الطلبيات» writes, against the web's lgToggleStmt, lgSeqMove and
// lgToggleClose (ledger.js, ledger5.js), and the guard that lets only that through.
import 'package:diwan_next/core/ledger.dart';
import 'package:diwan_next/core/ledger_blink.dart';
import 'package:diwan_next/core/ledger_bonus.dart';
import 'package:diwan_next/core/ledger_unify.dart';
import 'package:diwan_next/core/ledger_xfer.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/ledger_pay.dart';
import 'package:diwan_next/core/ledger_sum.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_edits.dart';
import 'package:diwan_next/core/list_stock.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = Role(uid: ownerUid, owner: true);
  const at = '2026-12-29T10:00:00.123Z';

  test('a statement mark: stmt and its time only, merged', () {
    final w = planEventStmt('lg1735', true, at)({ledgerPath('lg1735'): {'id': 'lg1735', 'kind': 'ret'}});
    expect(w, [
      {'m': 'setMerge', 'path': 'pharmacy_ledger/lg1735', 'data': {'stmt': true, 'upd': at, '_u': at}}
    ]);
    checkLedgerChange(owner, w);
  });

  test('a line moved: every line that changes place, the lists by update, the events merged', () {
    final items = [('pu', 'puaaaaaa1'), ('lg', 'lg1'), ('pu', 'pubbbbbb2')];
    final docs = {
      'pharmacy_purchases/puaaaaaa1': {'id': 'puaaaaaa1', 'ord_stmt': 1},
      'pharmacy_ledger/lg1': {'id': 'lg1'},
      'pharmacy_purchases/pubbbbbb2': {'id': 'pubbbbbb2', 'ord_stmt': 9},
    };
    final w = planSeqMove('stmt', items, 3, 1, at: at, upd: at)(docs);
    expect(w, [
      {'m': 'update', 'path': 'pharmacy_purchases/pubbbbbb2', 'data': {'ord_stmt': 1, '_u': at}},
      {'m': 'update', 'path': 'pharmacy_purchases/puaaaaaa1', 'data': {'ord_stmt': 2, '_u': at}},
      {'m': 'setMerge', 'path': 'pharmacy_ledger/lg1', 'data': {'ord_stmt': 3, 'upd': at, '_u': at}},
    ]);
    checkLedgerChange(owner, w);
  });

  test('a month closed, then opened again from the server copy', () {
    final shut = planMonthClose('2026-12', today: '2026-12-29', now: at, by: 'owner@example.com')({});
    expect(shut.single['m'], 'set');
    expect(shut.single['data'], {'id': 'close-2026-12', 'kind': 'close', 'month': '2026-12', 'date': '2026-12-29', 'del': false, 'createdTs': at, 'upd': at, '_u': at});
    checkLedgerChange(owner, shut);
    final open = planMonthClose('2026-12', today: '2026-12-29', now: at, by: 'owner@example.com')({ledgerPath('close-2026-12'): shut.single['data'] as Map<String, dynamic>});
    expect((open.single['data'] as Map)['del'], true);
    expect((open.single['data'] as Map)['delBy'], 'owner@example.com');
    checkLedgerChange(owner, open);
  });

  test('the guard refuses anything else', () {
    Map<String, dynamic> w(String m, String path, Map<String, dynamic> data) => {'m': m, 'path': path, 'data': data};
    final close = {'id': 'close-2026-12', 'kind': 'close', 'month': '2026-12', 'date': '2026-12-29', 'del': false, 'createdTs': at, 'upd': at, '_u': at};
    for (final bad in [
      w('setMerge', 'pharmacy_ledger/lg1', {'amount': '5', 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/lg1', {'stmt': 'yes', 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/lg1', {'stmt': true}),
      w('setMerge', 'pharmacy_ledger/_meta', {'stmt': true, 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/lg1', {'ord_stmt': '1', 'upd': at, '_u': at}),
      w('set', 'pharmacy_ledger/lg1', {'stmt': true, 'upd': at, '_u': at}),
      w('set', 'pharmacy_ledger/close-2026-12', {'id': 'close-2026-12', 'kind': 'close', 'month': '2026-12'}),
      w('set', 'pharmacy_ledger/close-2026-12', {...close, 'del': 'no'}),
      w('set', 'pharmacy_ledger/close-2026-12', {...close, 'del': true}),
      w('set', 'pharmacy_ledger/close-2026-11', close),
      w('set', 'pharmacy_ledger/close-2026-12', {...close, 'amount': 1}),
      w('update', 'pharmacy_purchases/puaaaaaa1', {'paid': 5, '_u': at}),
      w('update', 'pharmacy_purchases/old1', {'stmt': true, '_u': at}),
      w('delete', 'pharmacy_purchases/puaaaaaa1', {}),
      w('setMerge', 'pharmacy_stock/99', {'stmt': true, 'upd': at, '_u': at}),
    ]) {
      expect(() => checkLedgerChange(owner, [bad]), throwsArgumentError, reason: '$bad');
    }
    expect(() => checkLedgerChange(const Role(uid: 'b1', perms: {'purchases': true}), [w('set', 'pharmacy_ledger/close-2026-12', close)]), throwsArgumentError);
  });

  test('«المردود للمذاخر»: the credit note, its month, the edit, the deletion: those fields only, merged', () {
    final docs = {ledgerPath('r1'): {'id': 'r1', 'kind': 'ret', 'amount': 1500, 'items': []}, ledgerPath('r3'): {'id': 'r3', 'kind': 'ret', 'amount': 4000, 'items': [{'pid': 2, 'qty': 1}]}};
    final cn = planRetCn('r1', 'CN-9', '2026-12-26', at)(docs);
    expect(cn.single['data'], {'cnNo': 'CN-9', 'cnDate': '2026-12-26', 'upd': at, '_u': at});
    expect(planRetCn('r1', '', '2026-12-26', at)(docs).single['data'], {'cnNo': '', 'cnDate': '', 'upd': at, '_u': at});
    final ded = planRetDeduct('r1', '2027-01', at)(docs);
    expect(ded.single['data'], {'deductMonth': '2027-01', 'upd': at, '_u': at});
    final ed = planRetEdit('r1', date: '2026-12-20', reason: 'تالف', note: 'x', mode: 'net', amount: 2000, upd: at)(docs);
    expect(ed.single['data'], {'date': '2026-12-20', 'reason': 'تالف', 'note': 'x', 'amount': 2000, 'mode': 'net', 'deductMonth': '', 'upd': at, '_u': at});
    // a return with items keeps its amount
    final ed3 = planRetEdit('r3', date: '', reason: 'تالف', note: '', mode: 'unrec', amount: 9, upd: at)(docs);
    expect(ed3.single['data'], {'date': '', 'reason': 'تالف', 'note': '', 'mode': 'unrec', 'upd': at, '_u': at});
    final del = planRetDelete('r1', upd: at, by: 'owner@example.com')(docs);
    expect(del.single['data'], {'del': true, 'delAt': at, 'delBy': 'owner@example.com', 'upd': at, '_u': at});
    for (final w in [cn, ded, ed, del]) {
      checkLedgerChange(owner, w);
    }
    expect(() => planRetCn('gone', 'x', '', at)(docs), throwsStateError);
  });

  test('the guard: a return\'s fields typed, the stock only with one return deleted', () {
    Map<String, dynamic> w(String m, String path, Map<String, dynamic> data) => {'m': m, 'path': path, 'data': data};
    for (final bad in [
      w('setMerge', 'pharmacy_ledger/r1', {'amount': -5, 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/r1', {'mode': 'cash', 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/r1', {'del': false, 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/r1', {'del': true, 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/r1', {'cnNo': 7, 'upd': at, '_u': at}),
      w('setMerge', 'pharmacy_ledger/r1', {'supplier': 'x', 'upd': at, '_u': at}),
    ]) {
      expect(() => checkLedgerChange(owner, [bad]), throwsArgumentError, reason: '$bad');
    }
    final stock = w('update', 'pharmacy_products/2', {'mt': 5, '_su': 1});
    expect(() => checkLedgerChange(owner, [stock]), throwsArgumentError, reason: 'the stock alone');
    final del = w('setMerge', 'pharmacy_ledger/r3', {'del': true, 'delAt': at, 'delBy': 'a', 'upd': at, '_u': at});
    final read = {'pharmacy_ledger/r3': <String, dynamic>{'id': 'r3', 'kind': 'ret'}};
    checkLedgerChange(owner, [stock, w('set', 'pharmacy_moves/lgdel:r3', {'key': 'lgdel:r3', 'kind': 'lgdel', 'inv': 'r3'}), del], read);
    expect(() => checkLedgerChange(owner, [stock, w('set', 'pharmacy_moves/lgdel:r9', {'key': 'lgdel:r9', 'kind': 'lgdel', 'inv': 'r9'}), del], read), throwsArgumentError, reason: 'another return\'s move');
    // without what was read, the stock is not given back
    expect(() => checkLedgerChange(owner, [stock, w('set', 'pharmacy_moves/lgdel:r3', {'key': 'lgdel:r3', 'kind': 'lgdel', 'inv': 'r3'}), del]), throwsArgumentError);
  });

  test('«＋ تسجيل مردود»: the return whole, the stock taken once, a new supplier, the journal; the guard lets only that through', () {
    const id = 'lg1766750000123456';
    final ev = {
      'id': id, 'kind': 'ret', 'date': '2026-12-26', 'supplier': 'مذخر جديد', 'listId': '', 'listNo': '', 'items': [{'pid': 2, 'name': 'X', 'qty': 3, 'cost': 1000, 'bq': 1}],
      'amount': 3000, 'reason': 'تالف', 'note': '', 'mode': 'net', 'cnNo': '', 'cnDate': '', 'stmt': false, 'stockOut': true, 'deductMonth': '', 'createdTs': at,
    };
    final lines = <RetLine>[(pid: 2, name: 'X', qty: 3, cost: 1000.0, bq: 1)];
    final reads = retCreateReads(id, lines, supplierId: 's1766750000123');
    expect(reads, containsAll(['pharmacy_ledger/$id', 'pharmacy_products/2', 'pharmacy_stock/2', 'pharmacy_suppliers/s1766750000123', 'pharmacy_moves/lgret:$id']));
    final docs = <String, Json?>{for (final r in reads) r: null};
    docs['pharmacy/metadata'] = {};
    docs['pharmacy_products/2'] = {'id': 2, 'name': 'X', 'mt': 1};
    docs['pharmacy_stock/2'] = {'id': 2, 'qty': 10, 'expiryDates': ['2027-05']};
    docs['pharmacy_cost/2'] = {'id': 2, 'costPrice': 1000};
    final actor = Actor(uid: ownerUid, owner: true, name: '', email: 'owner@example.com');
    final plan = planRetCreate(ev, lines, deduct: true, supplierId: 's1766750000123', upd: at, mt: 5, actor: actor);
    final w = plan(docs);
    checkLedgerChange(owner, w, docs);
    // without what it read, a new return is refused
    expect(() => checkLedgerChange(owner, w), throwsArgumentError);
    final byPath = {for (final x in w) '${x['path']}': x};
    expect(byPath['pharmacy_ledger/$id']!['data'], {...ev, 'upd': at, '_u': at});
    // 3 and 1 of bonus out of 10, as a change of -4
    expect((byPath['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': -4});
    expect(byPath.keys.where((p) => p.startsWith('pharmacy_moves/lgret:$id')), isNotEmpty);
    expect(byPath['pharmacy_suppliers/s1766750000123']!['data'], {'id': 's1766750000123', 'name': 'مذخر جديد', 'phone': ''});
    expect((byPath['pharmacy_log/lr_${id}_2']!['data'] as Map)['changes'], [{'f': 'الكمية (مردود إلى مذخر جديد)', 'from': '10', 'to': '6'}]);
    // twice: refused, so the stock is not taken again
    expect(() => planRetCreate(ev, lines, deduct: true, upd: at, mt: 5, actor: actor)({...docs, 'pharmacy_ledger/$id': {...ev}}), throwsA(isA<ListRefused>()));
    // without «إنقاص الكميات»: the return alone
    final only = planRetCreate({...ev, 'stockOut': false}, lines, deduct: false, upd: at, mt: 5, actor: actor)(docs);
    expect(only.map((x) => x['path']), ['pharmacy_ledger/$id']);
    checkLedgerChange(owner, only, docs);
    // the guard
    Map<String, dynamic> led(Map<String, dynamic> data, [String path = 'pharmacy_ledger/$id']) => {'m': 'set', 'path': path, 'data': data};
    for (final bad in [
      [led({...ev, 'upd': at, '_u': at, 'extra': 1})],
      [led({...ev, 'upd': at, '_u': at}..remove('stmt'))],
      [led({...ev, 'upd': at, '_u': at}, 'pharmacy_ledger/r1')],
      [led({...ev, 'upd': at, '_u': at, 'mode': 'cash'})],
      [led({...ev, 'upd': at, '_u': 'x'})],
      [{'m': 'set', 'path': 'pharmacy_suppliers/s1766750000123', 'data': {'id': 's1766750000123', 'name': 'x', 'phone': ''}}],
      [led({...ev, 'upd': at, '_u': at}), {'m': 'set', 'path': 'pharmacy_suppliers/s1766750000123', 'data': {'id': 's1766750000123', 'name': 'x', 'phone': '', 'debt': 5}}],
      [
        led({...ev, 'upd': at, '_u': at}),
        for (final s in ['s1766750000123', 's1766750000124']) {'m': 'set', 'path': 'pharmacy_suppliers/$s', 'data': {'id': s, 'name': 'x', 'phone': ''}},
      ],
      [led({...ev, 'upd': at, '_u': at}), {'m': 'set', 'path': 'pharmacy_log/lr_other_2', 'data': {'action': 'qty', 'at': at}}],
      [led({...ev, 'upd': at, '_u': at}), led({...ev, 'id': 'lg1766750000999', 'upd': at, '_u': at}, 'pharmacy_ledger/lg1766750000999')],
      [byPath['pharmacy_stock/2']!, led({...ev, 'upd': at, '_u': at})],
      // the stock of an item not in it; with «إنقاص الكميات» off; a price
      [...w.where((x) => x['path'] != 'pharmacy_stock/2'), {'m': 'setMerge', 'path': 'pharmacy_stock/7', 'data': {'id': 7, 'qty': {r'$inc': -1}}}],
      [for (final x in w) x['path'] == 'pharmacy_ledger/$id' ? led({...ev, 'stockOut': false, 'upd': at, '_u': at}) : x],
      [for (final x in w) x['path'] == 'pharmacy_stock/2' ? {...x, 'data': {...(x['data'] as Map), 'costPrice': 1}} : x],
      // with another event's change, or a list's
      [...w, {'m': 'setMerge', 'path': 'pharmacy_ledger/r1', 'data': {'amount': 9, 'upd': at, '_u': at}}],
      [...w, {'m': 'update', 'path': 'pharmacy_purchases/pu000001', 'data': {'stmt': true, '_u': at}}],
    ]) {
      expect(() => checkLedgerChange(owner, bad, docs), throwsArgumentError, reason: '$bad');
    }
    // over a return already there, or a supplier already there
    expect(() => checkLedgerChange(owner, w, {...docs, 'pharmacy_ledger/$id': {'id': id}}), throwsArgumentError);
    expect(() => checkLedgerChange(owner, w, {...docs, 'pharmacy_suppliers/s1766750000123': {'id': 's1766750000123', 'name': 'old', 'phone': '07'}}), throwsArgumentError);
  });

  test('«التسديد والحسابات»: the arithmetic, a receipt and a payment written whole, edited, marked, deleted; the guard', () {
    // lgPayCalc: the discount from the net and the percent, whole dinars down
    expect(payDiscOf('98000', '2'), '2000');
    expect(payDiscOf('100000', '2'), '2040');
    expect(payDiscOf('100000', ''), '');
    expect(payDiscOf('100000', '100'), '');
    // preConfirm
    expect(payFields(supplier: ' ', date: '', net: '5', pct: '', disc: '', manual: false, by: 'me', no: '', note: '', stmt: false).$1, 'اكتب اسم المذخر');
    expect(payFields(supplier: 'X', date: '', net: '0', pct: '', disc: '', manual: false, by: 'me', no: '', note: '', stmt: false).$1, 'أدخل المبلغ المسدَّد');
    expect(payFields(supplier: 'X', date: '2026-12-01', net: '98000', pct: '2', disc: '2000', manual: false, by: 'accounts', no: ' Q-1 ', note: '', stmt: true).$2,
        {'supplier': 'X', 'date': '2026-12-01', 'gross': 100000, 'pct': 2, 'disc': 2000, 'by': 'accounts', 'no': 'Q-1', 'note': '', 'stmt': true});
    // a discount typed by hand: its own percent
    expect(payFields(supplier: 'X', date: '', net: '97000', pct: '2', disc: '3000', manual: true, by: 'me', no: '', note: '', stmt: false).$2!['pct'], 3);
    expect(payFields(supplier: 'X', date: '', net: '97000', pct: '', disc: '', manual: false, by: 'me', no: '', note: '', stmt: false).$2!['pct'], '');
    expect(recvFields(date: '', no: '', amount: '', note: '').$1, 'أدخل مبلغ الوصل');
    const now = '2026-12-29T10:00:00.123Z';
    const id = 'lg1766750000123456';
    final docs = <String, Json?>{ledgerPath(id): null, 'pharmacy_suppliers/s1766750000123': null};
    final p = planPayNew('pay', id, payFields(supplier: 'مذخر جديد', date: '', net: '98000', pct: '2', disc: '2000', manual: false, by: 'me', no: '', note: '', stmt: false).$2!, now: now, today: '2026-12-29', supplierId: 's1766750000123')(docs);
    expect(p.first['data'], {
      'id': id, 'kind': 'pay', 'createdTs': now, 'supplier': 'مذخر جديد', 'date': '2026-12-29', 'gross': 100000, 'pct': 2, 'disc': 2000, 'by': 'me', 'no': '', 'note': '', 'stmt': false, 'net': 98000, 'upd': now, '_u': now,
    });
    expect(p.last['data'], {'id': 's1766750000123', 'name': 'مذخر جديد', 'phone': ''});
    checkLedgerChange(owner, p, docs);
    final r = planPayNew('recv', id, recvFields(date: '2026-12-05', no: 'R-1', amount: '500000', note: 'x').$2!, now: now, today: '2026-12-29')(docs);
    expect(r.single['data'], {'id': id, 'kind': 'recv', 'createdTs': now, 'date': '2026-12-05', 'no': 'R-1', 'amount': 500000, 'note': 'x', 'upd': now, '_u': now});
    checkLedgerChange(owner, r, docs);
    // twice: refused
    expect(() => planPayNew('recv', id, {'amount': 1}, now: now, today: '')({ledgerPath(id): {'id': id}}), throwsStateError);
    // edit, mark, delete over a payment there
    final there = <String, Json?>{ledgerPath('y2'): {'id': 'y2', 'kind': 'pay', 'supplier': 'S', 'gross': 102040, 'disc': 2040, 'net': 100000}, 'pharmacy_suppliers/s1766750000124': null};
    final ed = planPayEdit('y2', {'supplier': 'S', 'date': '2026-12-12', 'gross': 100000, 'pct': '', 'disc': 0, 'by': 'accounts', 'no': '', 'note': '', 'stmt': true}, now: now, today: '')(there);
    expect(ed.single['data']['net'], 100000);
    checkLedgerChange(owner, ed, there);
    checkLedgerChange(owner, planEventStmt('y2', false, now)(there), there);
    final del = planPayDelete('y2', now: now, by: 'owner@example.com')(there);
    expect(del.single['data'], {'del': true, 'delAt': now, 'delBy': 'owner@example.com', 'upd': now, '_u': now});
    checkLedgerChange(owner, del, there);
    expect(() => planPayDelete('r9', now: now, by: '')({ledgerPath('r9'): {'id': 'r9', 'kind': 'ret'}}), throwsStateError);
    // the guard
    Map<String, dynamic> set(Map<String, dynamic> d) => {'m': 'set', 'path': ledgerPath(id), 'data': d};
    final good = Map<String, dynamic>.of(p.first['data']);
    for (final bad in [
      [set({...good, 'net': 1})],
      [set({...good, 'gross': -5, 'net': -7005})],
      [set({...good, 'by': 'boss'})],
      [set({...good, 'extra': 1})],
      [set({...good, 'amount': 5})],
      [set({...good, 'supplier': ''})],
      [set({...good}..remove('gross'))],
      [set({...good}), {'m': 'setMerge', 'path': ledgerPath('r1'), 'data': {'stmt': true, 'upd': now, '_u': now}}],
      [set({...good}), {'m': 'set', 'path': 'pharmacy_suppliers/s1766750000123', 'data': {'id': 's1766750000123', 'name': 'another', 'phone': ''}}],
      [set({...r.single['data'] as Map<String, dynamic>, 'amount': 0})],
    ]) {
      expect(() => checkLedgerChange(owner, bad, docs), throwsArgumentError, reason: '$bad');
    }
    // a receipt carries none of a payment's fields, nor names a supplier
    expect(() => checkLedgerChange(owner, [set({...r.single['data'] as Map<String, dynamic>, 'supplier': 'x'})], docs), throwsArgumentError);
    expect(() => checkLedgerChange(owner, [set({...r.single['data'] as Map<String, dynamic>, 'stmt': 'yes'})], docs), throwsArgumentError);
    expect(() => checkLedgerChange(owner, [{'m': 'setMerge', 'path': ledgerPath('y2'), 'data': {'ord_pay': 'a', 'upd': now, '_u': now}}], there), throwsArgumentError);
    // a payment deleted takes no move either
    expect(() => checkLedgerChange(owner, [...del, {'m': 'set', 'path': 'pharmacy_moves/lgdel:y2', 'data': {'key': 'lgdel:y2', 'kind': 'lgdel', 'inv': 'y2'}}], there), throwsArgumentError);
    // over a record already there, or without what was read
    expect(() => checkLedgerChange(owner, p, {...docs, ledgerPath(id): {'id': id}}), throwsArgumentError);
    expect(() => checkLedgerChange(owner, r), throwsArgumentError);
    // an edit may not change the kind, nor give a return a payment's fields
    expect(() => checkLedgerChange(owner, [{'m': 'setMerge', 'path': ledgerPath('y2'), 'data': {'kind': 'recv', 'upd': now, '_u': now}}], there), throwsArgumentError);
    expect(() => checkLedgerChange(owner, [{'m': 'setMerge', 'path': ledgerPath('r1'), 'data': {'gross': 5, 'disc': 0, 'net': 5, 'upd': now, '_u': now}}], {ledgerPath('r1'): {'id': 'r1', 'kind': 'ret'}}), throwsArgumentError);
    // the stock never goes with a payment deleted
    expect(
        () => checkLedgerChange(owner, [
              ...del,
              {'m': 'set', 'path': 'pharmacy_moves/lgdel:y2', 'data': {'key': 'lgdel:y2', 'kind': 'lgdel', 'inv': 'y2'}},
              {'m': 'update', 'path': 'pharmacy_products/2', 'data': {'mt': 5}},
            ], there),
        throwsArgumentError);
  });

  test('«البونص»: a gift into the stock once, edited (given back, then in again), deleted (given back); a line priced or taken out; the guard', () {
    // lgBreqAdd's fields
    expect(breqFields(name: ' ', company: '', qty: '', sale: '', expiry: '', supplier: '', listNo: '', date: '', rep: '', stockAdd: true, price: 0).$1, 'اكتب اسم المادة');
    final f = breqFields(name: ' X ', company: 'Co', qty: '3', sale: '', expiry: '2028-06', supplier: 'S', listNo: 'L-1', date: '2026-12-14', rep: 'أحمد', stockAdd: true, price: 6000).$2!;
    expect(f, {'name': 'X', 'company': 'Co', 'qty': 3, 'expiry': '2028-06', 'supplier': 'S', 'listNo': 'L-1', 'date': '2026-12-14', 'rep': 'أحمد', 'received': '', 'sale': 18000, 'stockAdd': true});
    expect(breqFields(name: 'X', company: '', qty: '2', sale: '500', expiry: '', supplier: '', listNo: '', date: '', rep: '', stockAdd: false, price: 6000).$2!['sale'], 500);
    expect(breqSaleAuto('3', 6000), 18000);
    const id = 'lg1766750000123456';
    final actor = Actor(uid: ownerUid, owner: true, name: '', email: 'owner@example.com');
    final reads = breqReads(id, [2], gen: 0);
    expect(reads, containsAll(['pharmacy_ledger/$id', 'pharmacy_products/2', 'pharmacy_stock/2', 'pharmacy_moves/breq:$id:add:1', 'pharmacy_moves/breq:$id:rev:0']));
    final docs = <String, Json?>{for (final r in reads) r: null};
    docs['pharmacy/metadata'] = {};
    docs['pharmacy_products/2'] = {'id': 2, 'name': 'X', 'mt': 1};
    docs['pharmacy_stock/2'] = {'id': 2, 'qty': 10, 'expiryDates': ['2027-05'], 'expiryDate': '2027-05'};
    docs['pharmacy_cost/2'] = {'id': 2, 'costPrice': 1000};
    final w = planBreqSave(id, f, pid: 2, editing: false, upd: at, mt: 5, actor: actor)(docs);
    checkBonusChange(owner, w, docs);
    final by = {for (final x in w) '${x['path']}': x};
    final rec = by['pharmacy_ledger/$id']!['data'] as Map;
    expect([rec['kind'], rec['pid'], rec['applied'], rec['expAdded'], rec['gen'], rec['createdTs'], rec['_u']], ['breq', 2, true, true, 1, at, at]);
    expect((by['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': 3});
    expect((by['pharmacy_stock/2']!['data'] as Map)['expiryDates'], ['2027-05', '2028-06']);
    expect(by.keys, contains('pharmacy_moves/breq:$id:add:1'));
    // twice: refused; edited before the first was written: refused
    expect(() => planBreqSave(id, f, pid: 2, editing: false, upd: at, mt: 5, actor: actor)({...docs, 'pharmacy_ledger/$id': {...rec}}), throwsA(isA<ListRefused>()));
    expect(() => planBreqSave(id, f, pid: 2, editing: true, upd: at, mt: 5, actor: actor)(docs), throwsA(isA<ListRefused>()));
    // not counted in the setup: kept for later, the stock untouched
    final later = planBreqSave(id, f, pid: 2, editing: false, upd: at, mt: 5, actor: actor)({...docs, 'pharmacy_stock/_setup': {'on': true}});
    expect(later.map((x) => x['path']), ['pharmacy_ledger/$id']);
    expect([(later.single['data'] as Map)['applied'], (later.single['data'] as Map)['setupSkip']], [false, true]);
    checkBonusChange(owner, later, docs);
    // «سجل فقط»: the gift alone
    final only = planBreqSave(id, {...f, 'stockAdd': false}, pid: 2, editing: false, upd: at, mt: 5, actor: actor)(docs);
    expect(only.map((x) => x['path']), ['pharmacy_ledger/$id']);
    // edited: 3 given back (one save, its own move), then 5 put in (another)
    final was = Map<String, dynamic>.of(rec.cast<String, dynamic>());
    final eReads = breqReads(id, [2], gen: 1);
    final eDocs = <String, Json?>{for (final r in eReads) r: null, ...docs, 'pharmacy_ledger/$id': was, 'pharmacy_stock/2': {'id': 2, 'qty': 13, 'expiryDates': ['2027-05', '2028-06'], 'expiryDate': '2027-05'}};
    final nf = {...f, 'qty': 5, 'expiry': ''};
    // the round read on the phone must be the server's; the give-back comes first
    expect(() => planBreqSave(id, nf, pid: 2, editing: true, gen: 0, back: true, upd: at, mt: 5, actor: actor)(eDocs), throwsA(isA<ListRefused>()));
    expect(() => planBreqSave(id, nf, pid: 2, editing: true, gen: 1, upd: at, mt: 5, actor: actor)(eDocs), throwsA(isA<ListRefused>()));
    final e1 = planBreqSave(id, nf, pid: 2, editing: true, gen: 1, back: true, upd: at, mt: 5, actor: actor)(eDocs);
    checkBonusChange(owner, e1, eDocs);
    final e1b = {for (final x in e1) '${x['path']}': x};
    expect((e1b['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': -3});
    expect((e1b['pharmacy_stock/2']!['data'] as Map)['expiryDates'], ['2027-05']);
    expect(e1b.keys.where((k) => k.startsWith('pharmacy_moves/')), ['pharmacy_moves/breq:$id:rev:1']);
    final mid = Map<String, dynamic>.of((e1b['pharmacy_ledger/$id']!['data'] as Map).cast<String, dynamic>());
    expect([mid['applied'], mid['gen'], mid['qty']], [null, 1, 5]);
    // a give-back with an add in the same writes is refused
    expect(() => checkBonusChange(owner, [...e1, {'m': 'set', 'path': 'pharmacy_moves/breq:$id:add:2', 'data': {'key': 'breq:$id:add:2', 'kind': 'breq', 'inv': id}}], eDocs), throwsArgumentError);
    final e2Docs = <String, Json?>{...eDocs, 'pharmacy_ledger/$id': mid, 'pharmacy_stock/2': {'id': 2, 'qty': 10, 'expiryDates': ['2027-05'], 'expiryDate': '2027-05'}};
    final e = planBreqSave(id, nf, pid: 2, editing: true, gen: 1, upd: at, mt: 5, actor: actor)(e2Docs);
    checkBonusChange(owner, e, e2Docs);
    final eb = {for (final x in e) '${x['path']}': x};
    expect((eb['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': 5});
    expect(eb.keys.where((k) => k.startsWith('pharmacy_moves/')), ['pharmacy_moves/breq:$id:add:2']);
    expect([(eb['pharmacy_ledger/$id']!['data'] as Map)['gen'], (eb['pharmacy_ledger/$id']!['data'] as Map)['createdTs'], (eb['pharmacy_ledger/$id']!['data'] as Map)['applied']], [2, at, true]);
    // put in already from another phone: the record only
    final again = planBreqSave(id, nf, pid: 2, editing: true, gen: 1, upd: at, mt: 5, actor: actor)({...e2Docs, 'pharmacy_moves/breq:$id:add:2': {'key': 'x'}});
    expect(again.map((x) => x['path']), ['pharmacy_ledger/$id']);
    // a gift back from the trash (del false) can be edited
    final restored = {...mid, 'del': false, 'delAt': 'x', 'delBy': 'y'};
    final r3 = planBreqSave(id, nf, pid: 2, editing: true, gen: 1, upd: at, mt: 5, actor: actor)({...e2Docs, 'pharmacy_ledger/$id': restored});
    expect((r3.last['data'] as Map).containsKey('delAt'), isFalse);
    checkBonusChange(owner, r3, {...e2Docs, 'pharmacy_ledger/$id': restored});
    final eDocs2 = <String, Json?>{...e2Docs, 'pharmacy_ledger/$id': Map<String, dynamic>.of((eb['pharmacy_ledger/$id']!['data'] as Map).cast<String, dynamic>()), 'pharmacy_stock/2': {'id': 2, 'qty': 15, 'expiryDates': ['2027-05'], 'expiryDate': '2027-05'}};
    // deleted: given back under the move of its round
    final dDocs = <String, Json?>{...eDocs2, for (final r in breqReads(id, [2], gen: 2)) r: eDocs2[r]};
    final d = planBreqDelete(id, upd: at, mt: 5, actor: actor)(dDocs);
    checkBonusChange(owner, d, dDocs);
    final db = {for (final x in d) '${x['path']}': x};
    expect((db['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': -5});
    expect(db.keys, contains('pharmacy_moves/breq:$id:rev:2'));
    expect(db['pharmacy_ledger/$id']!['data'], {'del': true, 'delAt': at, 'delBy': 'owner@example.com', 'upd': at, '_u': at});
    // the same delete again from another phone: the stock not given back twice
    final d2 = planBreqDelete(id, upd: at, mt: 5, actor: actor)({...dDocs, 'pharmacy_moves/breq:$id:rev:2': {'key': 'x'}});
    expect(d2.map((x) => x['path']), ['pharmacy_ledger/$id']);
    // the imported requests: only those
    final imp = planBreqDeleteImported(['q2', 'q1'])({'pharmacy_ledger/q2': {'id': 'q2', 'kind': 'breq', 'imp': true}, 'pharmacy_ledger/q1': {'id': 'q1', 'kind': 'breq'}});
    expect(imp, [{'m': 'delete', 'path': 'pharmacy_ledger/q2', 'data': <String, dynamic>{}}]);
    checkBonusChange(owner, imp, {'pharmacy_ledger/q2': {'id': 'q2', 'kind': 'breq', 'imp': true}});
    // the guard
    final good = Map<String, dynamic>.of(rec.cast<String, dynamic>());
    Map<String, dynamic> set(Map<String, dynamic> x) => {'m': 'set', 'path': 'pharmacy_ledger/$id', 'data': x};
    for (final bad in [
      [set({...good, 'extra': 1})],
      [set({...good, 'kind': 'ret'})],
      [set({...good, 'qty': '3'})],
      [set({...good, 'name': ''})],
      [set({...good, 'sale': -1})],
      [set({...good, 'pid': '2'})],
      [set({...good}), set({...good})],
      // the stock of another item, a price, a move of another round
      [set({...good}), {'m': 'update', 'path': 'pharmacy_products/3', 'data': {'mt': 5}}],
      [set({...good}), {'m': 'setMerge', 'path': 'pharmacy_stock/2', 'data': {'id': 2, 'costPrice': 1}}, {'m': 'set', 'path': 'pharmacy_moves/breq:$id:add:1', 'data': {'key': 'breq:$id:add:1', 'kind': 'breq', 'inv': id}}],
      [set({...good}), {'m': 'setMerge', 'path': 'pharmacy_stock/2', 'data': {'id': 2, 'qty': 5}}],
      [set({...good}), {'m': 'set', 'path': 'pharmacy_moves/breq:$id:add:7', 'data': {'key': 'breq:$id:add:7', 'kind': 'breq', 'inv': id}}],
      [set({...good}), {'m': 'set', 'path': 'pharmacy_purchases/pu000001', 'data': {'id': 'pu000001'}}],
      [{'m': 'delete', 'path': 'pharmacy_ledger/$id', 'data': <String, dynamic>{}}],
    ]) {
      expect(() => checkBonusChange(owner, bad, docs), throwsArgumentError, reason: '$bad');
    }
    // over another kind of event, or a deleted gift; a delete of one not imported
    expect(() => checkBonusChange(owner, w, {...docs, 'pharmacy_ledger/$id': {'id': id, 'kind': 'ret'}}), throwsArgumentError);
    expect(() => checkBonusChange(owner, imp, {'pharmacy_ledger/q2': {'id': 'q2', 'kind': 'breq'}}), throwsArgumentError);
    expect(() => checkBonusChange(owner, w), throwsArgumentError);
    // a line of a list: its sale value, or taken out
    final r = {'id': 'pu000007', 'no': 'BONUS-1', 'bonusOnly': true, 'items': [{'pid': 3, 'bonus': 3, 'qty': 0}]};
    expect(bonusOnlyImported(r), isTrue);
    expect(bonusOnlyImported({...r, 'gift': true}), isFalse);
    expect(bonusLineChange(r, 0, sale: 13500)!.items.single['bonusSale'], 13500);
    expect(bonusLineChange(r, 0)!.empty, isTrue);
    expect(bonusLineChange(r, 3), isNull);
    final rp = 'pharmacy_purchases/pimp-1';
    final rd = {rp: <String, dynamic>{'id': 'pimp-1', ...r, 'items': [{'pid': 3, 'bonus': 3, 'qty': 0}, {'pid': 4, 'bonus': 1, 'qty': 0}]}};
    checkBonusChange(owner, [{'m': 'update', 'path': rp, 'data': {'items': [{'pid': 3, 'bonus': 3, 'qty': 0, 'bonusSale': 900}, {'pid': 4, 'bonus': 1, 'qty': 0}], '_u': at}}], rd);
    checkBonusChange(owner, [{'m': 'update', 'path': rp, 'data': {'items': [{'pid': 4, 'bonus': 1, 'qty': 0}], '_u': at}}], rd);
    for (final bad in [
      [{'m': 'update', 'path': rp, 'data': {'items': [{'pid': 3, 'bonus': 9, 'qty': 0}, {'pid': 4, 'bonus': 1, 'qty': 0}], '_u': at}}],
      [{'m': 'update', 'path': rp, 'data': {'items': [], '_u': at}}],
      [{'m': 'update', 'path': rp, 'data': {'items': [{'pid': 4, 'bonus': 1, 'qty': 0}], '_u': at, 'paid': 5}}],
      [{'m': 'delete', 'path': rp, 'data': <String, dynamic>{}}],
    ]) {
      expect(() => checkBonusChange(owner, bad, rd), throwsArgumentError, reason: '$bad');
    }
    // a line of a list that is not bonus only: its price only, never taken out
    final normal = {rp: <String, dynamic>{'id': 'pu1', 'no': 'A-1', 'items': [{'pid': 3, 'bonus': 3, 'qty': 2}, {'pid': 4, 'bonus': 1, 'qty': 1}]}};
    expect(() => checkBonusChange(owner, [{'m': 'update', 'path': rp, 'data': {'items': [{'pid': 4, 'bonus': 1, 'qty': 1}], '_u': at}}], normal), throwsArgumentError);

  });
  test('«سجل ربط البونص»: rows by state, supplier and name; the lists offered; linked, a representative, unlinked, deleted; the guard', () {
    Json ev(String id, Json x) => {'id': id, 'kind': 'bimp', 'imp': true, 'qty': 1, 'sale': 0, 'supplier': '', 'rep': '', 'linkRid': '', 'linkNo': '', 'date': '', ...x};
    final d = PurData(purchases: [
      {'id': 'pu000001', 'supplier': 'Sample Store', 'no': 'A-101', 'date': '2026-12-20', 'createdTs': 'b', 'items': [{'qty': 2, 'cost': 1000}]},
      {'id': 'pu000002', 'supplier': 'Sample Store', 'no': 'A-102', 'date': '2026-12-02', 'createdTs': 'a', 'items': const []},
      {'id': 'pu000003', 'supplier': 'Other', 'no': 'A-103', 'date': '2026-12-18', 'createdTs': 'c', 'items': const []},
      {'id': 'pu000004', 'supplier': 'Sample Store', 'no': 'A-104', 'date': '2026-12-19', 'cancelled': true, 'items': const []},
      {'id': 'pu000005', 'supplier': 'Sample Store', 'no': 'BONUS-1', 'bonusOnly': true, 'date': '2026-12-18', 'items': const []},
    ], suppliers: const [], ledger: [
      ev('m1', {'name': 'Zed', 'supplier': 'Sample Store', 'date': '2026-12-18'}),
      ev('m2', {'name': 'Alpha', 'supplier': 'Other', 'rep': 'سامر', 'date': '2026-12-03'}),
      ev('m3', {'name': 'Old', 'linkRid': 'pu000001', 'linkNo': 'A-101'}),
      ev('m4', {'name': 'Gone', 'del': true}),
      {'id': 'q1', 'kind': 'breq', 'name': 'Gift', 'rep': 'أحمد'},
    ]);
    List<String> ids(List<Json> r) => [for (final e in r) jsStr(e['id'])];
    expect(ids(blinkRows(d)), ['m1']);
    expect(ids(blinkRows(d, st: 'linked')), ['m3', 'm2']);
    expect(ids(blinkRows(d, st: 'all')), ['m3', 'm2', 'm1']);
    expect(ids(blinkRows(d, st: 'all', sup: 'sample store')), ['m1']);
    expect(ids(blinkRows(d, st: 'all', q: 'AL')), ['m2']);
    expect(blinkCount(d), (unlinked: 1, all: 3));
    // the same supplier first, then the nearest date; not cancelled, not of bonus only
    final m1 = d.ledger.first;
    expect([for (final c in blinkCands(d, m1)) '${c.r['no']}${c.same ? '✓' : ''}'], ['A-101✓', 'A-102✓', 'A-103']);
    expect(blinkReps(d), ['سامر', 'أحمد']);
    final docs = {ledgerPath('m1'): m1};
    final link = planBlinkList('m1', d.purchases.first, at)(docs);
    expect(link.single['data'], {'rep': '', 'linkRid': 'pu000001', 'linkNo': 'A-101', 'linkSup': 'Sample Store', 'upd': at, '_u': at});
    final rep = planBlinkRep('m1', 'علي', at)(docs);
    expect(rep.single['data'], {'rep': 'علي', 'linkRid': '', 'linkNo': '', 'linkSup': '', 'upd': at, '_u': at});
    final un = planBlinkUnlink('m1', at)(docs);
    final del = planBlinkDelete('m1', upd: at, by: 'owner@demo.invalid')(docs);
    expect(del.single['data'], {'del': true, 'delAt': at, 'delBy': 'owner@demo.invalid', 'upd': at, '_u': at});
    for (final w in [link, rep, un, del]) {
      checkLedgerChange(owner, w, docs);
    }
    // only an imported bonus still there, and only these fields
    expect(() => planBlinkRep('q1', 'x', at)({ledgerPath('q1'): d.ledger.last}), throwsStateError);
    expect(() => planBlinkRep('m4', 'x', at)({ledgerPath('m4'): d.ledger[3]}), throwsStateError);
    Map<String, dynamic> w(Json data) => {'m': 'setMerge', 'path': ledgerPath('m1'), 'data': {...data, 'upd': at, '_u': at}};
    for (final bad in [
      {'qty': 9},
      {'rep': 5},
      {'linkRid': 'x/y'},
      {'del': true},
      {'sale': 100},
      {'rep': 'a', 'linkRid': 'pu000001'},
      {'del': true, 'delAt': at, 'delBy': 'x', 'rep': ''},
      {'del': true, 'delAt': '', 'delBy': 'x'},
    ]) {
      expect(() => checkLedgerChange(owner, [w(bad)], docs), throwsArgumentError, reason: '$bad');
    }
    expect(() => checkLedgerChange(owner, [w({'rep': 'a'})], {ledgerPath('m1'): {...m1, 'del': true}}), throwsArgumentError);
  });

  test('«سجل توحيد الوارد»: names by name and company, their state; made one under an item: the lines, returns and imported bonus; a line in another item kept; the guard', () {
    final products = <Json>[
      {'id': 1, 'name': 'Item One', 'brand': 'B1'},
      {'id': 2, 'name': 'Item Two', 'brand': ''},
    ];
    Json list(String id, String date, List<Json> items, [Json x = const {}]) => {'id': id, 'supplier': 'S', 'no': id, 'date': date, 'items': items, ...x};
    final d = PurData(purchases: [
      list('pu000001', '2026-12-01', [
        {'name': 'Pan Extra', 'company': 'GSK', 'qty': 1, 'cost': 1000},
        {'pid': 1, 'name': 'Item One', 'qty': 1, 'cost': 500},
        {'name': 'مواد القائمة', 'qty': 1},
      ]),
      list('pu000002', '2026-12-05', [
        {'name': 'PAN extra', 'company': 'gsk', 'qty': 1, 'cost': 1200},
        {'pid': 2, 'name': 'Pan Extra', 'company': 'GSK', 'qty': 1, 'cost': 0, 'applied': true},
      ]),
      list('pu000003', '2026-12-06', [{'name': 'Zap', 'qty': 1}], {'cancelled': true}),
      list('pu000004', '2026-12-02', [
        {'pid': 1, 'name': 'Item One', 'qty': 1, 'cost': 600},
        {'pid': 2, 'name': 'Item One', 'qty': 1, 'cost': 700, 'applied': false},
      ]),
    ], suppliers: const [], ledger: [
      {'id': 'r1', 'kind': 'ret', 'stockOut': true, 'items': [{'pid': 2, 'name': 'Pan Extra', 'qty': 1}]},
      {'id': 'r2', 'kind': 'ret', 'stockOut': false, 'items': [{'pid': 2, 'name': 'item one', 'qty': 1}, {'pid': 9, 'name': 'Other', 'qty': 1}]},
      {'id': 'b1', 'kind': 'bimp', 'name': 'PAN EXTRA', 'qty': 2},
      {'id': 'b2', 'kind': 'bimp', 'name': 'Else', 'qty': 2},
    ]);
    final all = unifyRows(d, products);
    expect([for (final g in all) (g.name, g.state, g.n, g.lastCost)], [('Item One', 'multi', 3, 700.0), ('Pan Extra', 'part', 3, 1200.0)]);
    expect([for (final g in unifyShown(all)) g.name], ['Item One', 'Pan Extra']);
    expect(unifyShown(all, st: 'done'), isEmpty);
    expect([for (final g in unifyShown(all, st: 'all', q: 'gsk')) g.name], ['Pan Extra']);
    // the lists, the returns and the bonus of these names, and the item
    final reads = unifyReads(d, all, 1);
    // the item, the item the lines are in now, then the lists and events
    expect(reads.items, ['pharmacy_products/1', 'pharmacy_products/2']);
    expect(reads.docs.toSet(), {listPath('pu000001'), listPath('pu000004'), listPath('pu000002'), ledgerPath('r1'), ledgerPath('r2'), ledgerPath('b1')});
    final docs = <String, Json?>{
      'pharmacy_products/1': products.first,
      'pharmacy_products/2': products.last,
      for (final r in d.purchases) listPath(jsStr(r['id'])): r,
      for (final e in d.ledger) ledgerPath(jsStr(e['id'])): e,
    };
    UnOutcome run(Map<String, Json?> docs) => planUnify(docs, keys: {for (final g in all) g.key}, names: {for (final g in all) for (final n in g.names.keys) unNorm(n)}, pid: 1, isItem: (pid) => false, upd: at);
    final out = run(docs);
    expect((out.lists, out.skipped), (3, 2));
    Json data(String path) => (out.writes.firstWhere((w) => w['path'] == path)['data'] as Map).cast<String, dynamic>();
    expect(data(listPath('pu000001'))['items'], [
      {'name': 'Item One', 'company': 'GSK', 'qty': 1, 'cost': 1000, 'pid': 1, 'uni': 1},
      {'pid': 1, 'name': 'Item One', 'qty': 1, 'cost': 500, 'company': 'B1', 'uni': 1},
      {'name': 'مواد القائمة', 'qty': 1},
    ]);
    // the line already put in the stock of another item stays
    expect((data(listPath('pu000002'))['items'] as List)[1], {'pid': 2, 'name': 'Pan Extra', 'company': 'GSK', 'qty': 1, 'cost': 0, 'applied': true});
    expect((data(listPath('pu000004'))['items'] as List)[1], {'pid': 1, 'name': 'Item One', 'qty': 1, 'cost': 700, 'applied': false, 'company': 'B1', 'uni': 1});
    expect(out.writes.any((w) => w['path'] == listPath('pu000003') || w['path'] == ledgerPath('r1')), isFalse);
    expect(data(ledgerPath('r2'))['items'], [{'pid': 1, 'name': 'Item One', 'qty': 1}, {'pid': 9, 'name': 'Other', 'qty': 1}]);
    expect(data(ledgerPath('b1')), {'name': 'Item One', 'pid': 1, 'upd': at, '_u': at});
    checkUnifyChange(owner, out.writes, docs);
    expect(() => checkUnifyChange(Role(uid: 'u1', name: 'x', perms: const {}), out.writes, docs), throwsArgumentError);
    // the item gone: nothing
    expect(() => run({...docs, 'pharmacy_products/1': null}), throwsStateError);
    // the other item gone from the stock: its lines may follow
    final gone = run({...docs, 'pharmacy_products/2': null});
    expect((gone.lists, gone.skipped), (3, 0));
    checkUnifyChange(owner, gone.writes, {...docs, 'pharmacy_products/2': null});
    expect(() => checkUnifyChange(owner, gone.writes, docs), throwsArgumentError);
    // anything else refused
    Map<String, dynamic> lw(List<Json> items) => {'m': 'update', 'path': listPath('pu000001'), 'data': {'items': items, '_u': at}};
    final l1 = (d.purchases.firstWhere((r) => r['id'] == 'pu000001')['items'] as List).cast<Json>();
    for (final bad in [
      [lw([{...l1[0], 'name': 'Item One', 'pid': 1, 'uni': 1, 'qty': 5}, l1[1], l1[2]])],
      [lw([{...l1[0], 'name': 'Item X', 'pid': 2, 'uni': 1}, l1[1], l1[2]])],
      // a line in the stock of another item still there
      [{'m': 'update', 'path': listPath('pu000002'), 'data': {'items': [for (final l in d.purchases.firstWhere((r) => r['id'] == 'pu000002')['items'] as List) {...(l as Map).cast<String, dynamic>(), 'name': 'Item One', 'pid': 1, 'uni': 1}], '_u': at}}],
      // two items at once
      [lw([{...l1[0], 'name': 'Item Two', 'pid': 2, 'uni': 1}, l1[1], l1[2]]), {'m': 'setMerge', 'path': ledgerPath('b2'), 'data': {'name': 'Item One', 'pid': 1, 'upd': at, '_u': at}}],
      [lw([{...l1[0], 'name': 'Item One', 'pid': 1, 'uni': 1, 'company': 'X'}, l1[1], l1[2]])],
      [lw([l1[0], l1[1]])],
      [{'m': 'update', 'path': listPath('pu000003'), 'data': {'items': [{'name': 'Item One', 'pid': 1, 'qty': 1, 'uni': 1}], '_u': at}}],
      [{'m': 'setMerge', 'path': ledgerPath('b2'), 'data': {'name': 'Item One', 'pid': 1, 'qty': 9, 'upd': at, '_u': at}}],
      [{'m': 'setMerge', 'path': ledgerPath('b2'), 'data': {'name': 'Item Two', 'pid': 1, 'upd': at, '_u': at}}],
      [{'m': 'set', 'path': 'pharmacy_stock/1', 'data': {'id': 1, 'qty': 0}}],
    ]) {
      expect(() => checkUnifyChange(owner, bad, docs), throwsArgumentError, reason: '$bad');
    }
    expect(() => checkUnifyChange(owner, out.writes, {...docs, 'pharmacy_products/1': null}), throwsArgumentError);
  });

  test('«المناقلة بين الصيدليات»: pharmacies, the net, labels; a pharmacy, a payment, a transfer with its stock once, deleted with it given back; the guard', () {
    final d = PurData(purchases: const [], suppliers: const [], ledger: [
      {'id': 'f1', 'kind': 'pharm', 'name': 'صيدلية النور'},
      {'id': 'x1', 'kind': 'xfer', 'pharmacy': 'صيدلية النور', 'dir': 'out', 'mode': 'credit', 'date': '2026-12-10', 'amount': 8000, 'items': [{'pid': 2, 'qty': 2}]},
      {'id': 'x2', 'kind': 'xfer', 'pharmacy': 'صيدلية الشفاء', 'dir': 'in', 'mode': 'consign', 'date': '2026-12-15', 'amount': 7000},
      {'id': 'p1', 'kind': 'xpay', 'pharmacy': 'صيدلية النور', 'dir': 'recv', 'date': '2026-12-18', 'amount': 5000},
      {'id': 'x3', 'kind': 'xfer', 'pharmacy': 'صيدلية النور', 'dir': 'out', 'mode': 'cash', 'date': '2026-11-20', 'amount': 6000},
      {'id': 'x4', 'kind': 'xfer', 'pharmacy': 'صيدلية النور', 'dir': 'out', 'date': '2026-12-11', 'amount': 99, 'del': true},
    ]);
    expect(xferPharmacies(d), ['صيدلية الشفاء', 'صيدلية النور']);
    const dec = (from: '2026-12', to: '2026-12', label: '', year: false);
    final all = xferData(d, dec);
    expect([for (final e in all.all) e['id']], ['x1', 'x2', 'p1']);
    expect((all.out, all.inn, all.recv, all.paid, all.bal), (8000.0, 7000.0, 5000.0, 0.0, -4000.0));
    final nour = xferData(d, dec, ph: 'صيدلية النور');
    expect([for (final e in nour.all) e['id']], ['x1', 'p1']);
    expect(nour.bal, 3000.0);
    expect(xferLabel(d.ledger[1]), 'إرسال (بالآجل)');
    expect(xferLabel(d.ledger[2]), 'استلام (على التصريف)');
    expect(xferLabel(d.ledger[3]), 'دفعة مستلمة');

    // a pharmacy, a payment
    const ph = 'lg1766750000111222';
    final pw = planPharmAdd(ph, 'صيدلية الأمل', now: at)({'pharmacy_ledger/$ph': null});
    checkXferChange(owner, pw, {'pharmacy_ledger/$ph': null});
    expect(pw.single['data'], {'id': ph, 'kind': 'pharm', 'name': 'صيدلية الأمل', 'createdTs': at, 'upd': at, '_u': at});
    final xp = planXpayNew(ph, {'pharmacy': 'صيدلية الأمل', 'dir': 'paid', 'amount': 2500, 'date': '2026-12-20', 'note': ''}, now: at)({'pharmacy_ledger/$ph': null});
    checkXferChange(owner, xp, {'pharmacy_ledger/$ph': null});
    expect(() => checkXferChange(owner, xp, {'pharmacy_ledger/$ph': {'id': ph}}), throwsArgumentError);
    expect(() => checkXferChange(owner, xp), throwsArgumentError);

    // a transfer sent: its quantities out once, the journal
    const id = 'lg1766750000123999';
    final ev = {
      'id': id, 'kind': 'xfer', 'date': '2026-12-26', 'items': [{'pid': 2, 'name': 'X', 'qty': 3, 'cost': 1000, 'expiry': ''}], 'amount': 3000, 'note': '',
      'stockApplied': true, 'createdTs': at, 'pharmacy': 'صيدلية النور', 'dir': 'out', 'mode': 'credit',
    };
    final lines = <XLine>[(pid: 2, name: 'X', qty: 3, cost: 1000.0, expiry: '', part: false)];
    final reads = xferReads(id, [2], moveKey: xferMoveKey(id));
    final docs = <String, Json?>{for (final r in reads) r: null};
    docs['pharmacy/metadata'] = {};
    docs['pharmacy_products/2'] = {'id': 2, 'name': 'X', 'mt': 1};
    docs['pharmacy_stock/2'] = {'id': 2, 'qty': 10, 'expiryDates': ['2027-05']};
    docs['pharmacy_cost/2'] = {'id': 2, 'costPrice': 1000};
    final actor = Actor(uid: ownerUid, owner: true, name: '', email: 'owner@example.com');
    final w = planXferCreate(ev, lines, touch: true, upd: at, mt: 5, actor: actor)(docs);
    checkXferChange(owner, w, docs);
    final byPath = {for (final x in w) '${x['path']}': x};
    expect(byPath['pharmacy_ledger/$id']!['data'], {...ev, 'upd': at, '_u': at});
    expect((byPath['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': -3});
    expect(byPath.keys.where((p) => p.startsWith('pharmacy_moves/lgx:$id')), isNotEmpty);
    expect((byPath['pharmacy_log/lx_${id}_2']!['data'] as Map)['changes'], [{'f': 'الكمية (مناقلة إلى صيدلية النور)', 'from': '10', 'to': '7'}]);
    expect(() => planXferCreate(ev, lines, touch: true, upd: at, mt: 5, actor: actor)({...docs, 'pharmacy_ledger/$id': {...ev}}), throwsA(isA<ListRefused>()));
    // received with its date: in, the date added
    final inEv = {...ev, 'dir': 'in', 'items': [{'pid': 2, 'name': 'X', 'qty': 2, 'cost': 1000, 'expiry': '2028-01'}], 'amount': 2000};
    final win = planXferCreate(inEv, [(pid: 2, name: 'X', qty: 2, cost: 1000.0, expiry: '2028-01', part: false)], touch: true, upd: at, mt: 5, actor: actor)(docs);
    checkXferChange(owner, win, docs);
    final st = {for (final x in win) '${x['path']}': x}['pharmacy_stock/2']!['data'] as Map;
    expect(st['qty'], {r'$inc': 2});
    expect(st['expiryDates'], contains('2028-01'));
    // without «تعديل المخزن»: the event alone
    final only = planXferCreate({...ev, 'stockApplied': false}, lines, touch: false, upd: at, mt: 5, actor: actor)(docs);
    expect(only.map((x) => x['path']), ['pharmacy_ledger/$id']);
    checkXferChange(owner, only, docs);

    // deleted, the stock given back once
    final saved = {...ev, 'upd': at, '_u': at};
    final dreads = xferReads(id, [2], moveKey: xferDelMoveKey(id));
    final ddocs = <String, Json?>{for (final r in dreads) r: null, ...{for (final e in docs.entries) if (e.key.startsWith('pharmacy_') && !e.key.startsWith('pharmacy_moves')) e.key: e.value}, 'pharmacy/metadata': {}, 'pharmacy_ledger/$id': saved};
    final dw = planXferDelete(id, reverse: true, upd: at, mt: 5, actor: actor)(ddocs);
    checkXferChange(owner, dw, ddocs);
    final dby = {for (final x in dw) '${x['path']}': x};
    expect((dby['pharmacy_stock/2']!['data'] as Map)['qty'], {r'$inc': 3});
    expect(dby['pharmacy_ledger/$id']!['data'], {'del': true, 'delAt': at, 'delBy': 'owner@example.com', 'upd': at, '_u': at});
    // not given back: the mark alone
    final dk = planXferDelete(id, reverse: false, upd: at, mt: 5, actor: actor)(ddocs);
    expect(dk.map((x) => x['path']), ['pharmacy_ledger/$id']);
    checkXferChange(owner, dk, ddocs);
    // a payment deleted
    checkXferChange(owner, planXferDelete('p9', reverse: false, upd: at, mt: 5, actor: actor)({'pharmacy_ledger/p9': {'id': 'p9', 'kind': 'xpay'}}), {'pharmacy_ledger/p9': {'id': 'p9', 'kind': 'xpay'}});
    expect(() => planXferDelete(id, reverse: true, upd: at, mt: 5, actor: actor)({...ddocs, 'pharmacy_ledger/$id': {...saved, 'del': true}}), throwsA(isA<ListRefused>()));

    // parts of a retail item with batches, an item with only its old date, one not counted yet in the setup
    const id2 = 'lg1766750000124000';
    final ev2 = {
      ...ev, 'id': id2,
      'items': [
        {'pid': 5, 'name': 'P', 'qty': 6, 'cost': 100, 'expiry': '', 'unit': 'part'},
        {'pid': 7, 'name': 'Q', 'qty': 1, 'cost': 500, 'expiry': ''},
        {'pid': 8, 'name': 'R', 'qty': 1, 'cost': 500, 'expiry': ''},
      ],
      'amount': 1600,
    };
    final lines2 = <XLine>[(pid: 5, name: 'P', qty: 6, cost: 100.0, expiry: '', part: true), (pid: 7, name: 'Q', qty: 1, cost: 500.0, expiry: '', part: false), (pid: 8, name: 'R', qty: 1, cost: 500.0, expiry: '', part: false)];
    final docs2 = <String, Json?>{for (final r in xferReads(id2, [5, 7, 8], moveKey: xferMoveKey(id2))) r: null};
    docs2['pharmacy/metadata'] = {};
    docs2['pharmacy_stock/_setup'] = {'on': true};
    docs2['pharmacy_products/5'] = {'id': 5, 'name': 'P', 'meta': '30 | Tablet', 'subCount': 10, 'price': 5000, 'mt': 1, 'counted': true};
    docs2['pharmacy_stock/5'] = {'id': 5, 'qty': 3, 'loose': 4, 'bt': {'2027_02': {'q': 2, 'l': 4, 'pr': 900}, '2029_03': {'q': 1, 'l': 0}}, 'expiryDates': ['2027-02', '2029-03']};
    docs2['pharmacy_products/7'] = {'id': 7, 'name': 'Q', 'mt': 1, 'counted': true};
    docs2['pharmacy_stock/7'] = {'id': 7, 'qty': 4, 'expiryDate': '2027-05'};
    docs2['pharmacy_products/8'] = {'id': 8, 'name': 'R', 'mt': 1};
    docs2['pharmacy_stock/8'] = {'id': 8, 'qty': 4};
    final w2 = planXferCreate(ev2, lines2, touch: true, upd: at, mt: 5, actor: actor)(docs2);
    checkXferChange(owner, w2, docs2);
    final by2 = {for (final x in w2) '${x['path']}': x};
    expect((by2['pharmacy_stock/5']!['data'] as Map)['qty'], {r'$inc': -1});
    expect((by2['pharmacy_stock/5']!['data'] as Map)['loose'], 8);
    expect((by2['pharmacy_stock/7']!['data'] as Map)['qty'], {r'$inc': -1});
    expect(by2.keys.where((k) => k.endsWith('/8')), isEmpty);
    // the batch's purchase price never changes; a sent transfer never adds stock
    expect(() => checkXferChange(owner, [for (final x in w2) x['path'] == 'pharmacy_stock/5' ? {...x, 'data': {...(x['data'] as Map), 'bt': {'2027_02~1': {'q': 1, 'l': 0, 'pr': 1}}}} : x], docs2), throwsArgumentError);
    expect(() => checkXferChange(owner, [for (final x in w2) x['path'] == 'pharmacy_stock/7' ? {...x, 'data': {...(x['data'] as Map), 'qty': {r'$inc': 5}}} : x], docs2), throwsArgumentError);

    // the guard
    Map<String, dynamic> led(Map<String, dynamic> data, [String path = 'pharmacy_ledger/$id']) => {'m': 'set', 'path': path, 'data': data};
    for (final bad in [
      [led({...saved, 'extra': 1})],
      [led({...saved}..remove('note'))],
      [led({...saved, 'mode': 'gift'})],
      [led({...saved, 'amount': 1})],
      [led({...saved, '_u': 'x'})],
      [led({...saved, 'items': []})],
      [led({...saved}), led({...saved}, 'pharmacy_ledger/lg1766750000999')],
      [byPath['pharmacy_stock/2']!],
      // the stock of an item not in it; without the move; a price
      [...w, {'m': 'setMerge', 'path': 'pharmacy_stock/7', 'data': {'id': 7, 'qty': {r'$inc': -1}}}],
      [for (final x in w) if (!'${x['path']}'.startsWith('pharmacy_moves/')) x],
      [for (final x in w) x['path'] == 'pharmacy_stock/2' ? {...x, 'data': {...(x['data'] as Map), 'costPrice': 1}} : x],
      [for (final x in w) x['path'] == 'pharmacy_ledger/$id' ? led({...saved, 'stockApplied': false}) : x],
      [...w, {'m': 'update', 'path': 'pharmacy_purchases/pu000001', 'data': {'stmt': true, '_u': at}}],
      // a deletion that changes more than the mark
      [{'m': 'setMerge', 'path': 'pharmacy_ledger/$id', 'data': {'del': true, 'delAt': at, 'delBy': 'x', 'upd': at, '_u': at, 'amount': 1}}],
    ]) {
      expect(() => checkXferChange(owner, bad, bad.first['m'] == 'setMerge' ? ddocs : docs), throwsArgumentError, reason: '$bad');
    }
    // a pharmacy over another event; another account
    expect(() => checkXferChange(owner, pw, {'pharmacy_ledger/$ph': {'id': ph}}), throwsArgumentError);
    expect(() => checkXferChange(const Role(uid: 'x', owner: false), pw, {'pharmacy_ledger/$ph': null}), throwsArgumentError);
  });

  test('«المنتهي والتالف»: the loss and packs by reason; written off with its date, edited, deleted with it given back; the guard', () {
    final d = PurData(purchases: const [], suppliers: const [], ledger: [
      {'id': 'e1', 'kind': 'exp', 'reason': 'منتهي الصلاحية', 'date': '2026-12-12', 'items': [{'pid': 4, 'name': 'C', 'qty': 2, 'cost': 1500}], 'amount': 3000},
      {'id': 'e2', 'kind': 'exp', 'reason': 'كسر', 'date': '2026-12-20', 'items': [{'pid': 3, 'name': 'A', 'qty': 1}, {'pid': 2, 'name': 'B', 'qty': 3, 'unit': 'part'}, {'pid': 1, 'name': 'D', 'qty': 1}], 'amount': 6200},
      {'id': 'e3', 'kind': 'exp', 'reason': 'تالف', 'date': '2026-11-08', 'items': [], 'amount': 5000},
      {'id': 'e4', 'kind': 'exp', 'reason': 'تالف', 'date': '2026-12-01', 'items': [], 'amount': 9, 'del': true},
    ]);
    const dec = (from: '2026-12', to: '2026-12', label: '', year: false);
    final x = expData(d, dec);
    expect([for (final e in x.arr) e['id']], ['e1', 'e2']);
    expect((x.total, x.packs), (9200.0, 4.0));
    expect([for (final e in expData(d, dec, why: 'كسر').arr) e['id']], ['e2']);
    expect(expTitle(d.ledger[1]), 'A، B (أجزاء)…');

    final actor = Actor(uid: ownerUid, owner: true, name: '', email: 'owner@example.com');
    const id = 'lg1766750000555000';
    final ev = {
      'id': id, 'kind': 'exp', 'date': '2026-12-26', 'items': [{'pid': 4, 'name': 'C', 'qty': 2, 'cost': 1500, 'expiry': '2026-03'}], 'amount': 3000, 'note': '',
      'stockApplied': true, 'createdTs': at, 'reason': 'منتهي الصلاحية',
    };
    final docs = <String, Json?>{for (final r in xferReads(id, [4], moveKey: xferMoveKey(id))) r: null};
    docs['pharmacy/metadata'] = {};
    docs['pharmacy_products/4'] = {'id': 4, 'name': 'C', 'mt': 1};
    docs['pharmacy_stock/4'] = {'id': 4, 'qty': 3, 'expiryDates': ['2026-03', '2028-01']};
    final w = planXferCreate(ev, [(pid: 4, name: 'C', qty: 2, cost: 1500.0, expiry: '2026-03', part: false)], touch: true, upd: at, mt: 5, actor: actor)(docs);
    checkXferChange(owner, w, docs);
    final by = {for (final x in w) '${x['path']}': x};
    final st = by['pharmacy_stock/4']!['data'] as Map;
    expect(st['qty'], {r'$inc': -2});
    expect(st['expiryDates'], ['2028-01']);
    expect((by['pharmacy_log/lx_${id}_4']!['data'] as Map)['changes'], [{'f': 'الكمية (منتهي الصلاحية)', 'from': '3', 'to': '1'}]);
    // written off never adds stock
    expect(() => checkXferChange(owner, [for (final x in w) x['path'] == 'pharmacy_stock/4' ? {...x, 'data': {...st, 'qty': {r'$inc': 2}}} : x], docs), throwsArgumentError);

    // edited: its stock left, its mark, entry time and first amount kept
    final saved = {...ev, 'upd': at, '_u': at, 'oldAmount': 2500};
    final edocs = <String, Json?>{'pharmacy_ledger/$id': saved};
    final edit = {...ev, 'stockApplied': false, 'createdTs': 'x', 'reason': 'تالف', 'amount': 1500, 'items': [{'pid': 4, 'name': 'C', 'qty': 1, 'cost': 1500, 'expiry': ''}]};
    final ew = planExpEdit(edit, upd: at)(edocs);
    checkXferChange(owner, ew, edocs);
    final ed = ew.single['data'] as Map;
    expect([ed['stockApplied'], ed['createdTs'], ed['oldAmount'], ed['reason'], ed['amount']], [true, at, 2500, 'تالف', 1500]);
    expect(() => checkXferChange(owner, [{...ew.single, 'data': {...ed, 'stockApplied': false}}], edocs), throwsArgumentError);
    expect(() => checkXferChange(owner, [{...ew.single, 'data': {...ed, 'createdTs': 'y'}}], edocs), throwsArgumentError);
    expect(() => checkXferChange(owner, [ew.single, by['pharmacy_stock/4']!], edocs), throwsArgumentError);
    expect(() => planExpEdit(edit, upd: at)({'pharmacy_ledger/$id': {...saved, 'del': true}}), throwsA(isA<ListRefused>()));

    // deleted, the quantities and the date back
    final ddocs = <String, Json?>{for (final r in xferReads(id, [4], moveKey: xferDelMoveKey(id))) r: null, 'pharmacy/metadata': {}, 'pharmacy_products/4': docs['pharmacy_products/4'], 'pharmacy_stock/4': {'id': 4, 'qty': 1, 'expiryDates': ['2028-01']}, 'pharmacy_ledger/$id': saved};
    final dw = planXferDelete(id, reverse: true, upd: at, mt: 5, actor: actor)(ddocs);
    checkXferChange(owner, dw, ddocs);
    final ds = {for (final x in dw) '${x['path']}': x}['pharmacy_stock/4']!['data'] as Map;
    expect(ds['qty'], {r'$inc': 2});
    expect(ds['expiryDates'], containsAll(['2026-03', '2028-01']));
  });

  test('«الملخص المالي»: the year by month, the stocktake method, the profit from the invoices; the settings written whole; the guard', () {
    final d = PurData(purchases: [
      {'id': 'pu1', 'supplier': 'S', 'no': '1', 'date': '2026-11-10', 'items': [{'pid': 1, 'name': 'A', 'qty': 2, 'cost': 5000, 'bonus': 2, 'bonusSale': 4000}]},
      {'id': 'pu2', 'supplier': 'S', 'no': '2', 'date': '2026-11-11', 'cancelled': true, 'items': [{'pid': 1, 'name': 'A', 'qty': 9, 'cost': 5000}]},
    ], suppliers: const [], ledger: [
      {'id': 'r1', 'kind': 'ret', 'mode': 'net', 'listId': 'pu1', 'supplier': 'S', 'amount': 1000, 'date': '2026-11-12', 'items': [{'pid': 1, 'bq': 1}]},
      {'id': 'r2', 'kind': 'ret', 'mode': 'unrec', 'supplier': 'S', 'amount': 2500, 'date': '2026-11-13', 'items': []},
      {'id': 'c1', 'kind': 'recv', 'amount': 300000, 'date': '2026-11-20'},
      {'id': 'c2', 'kind': 'recv', 'amount': 7, 'date': '2026-11-21', 'del': true},
      {'id': 'x1', 'kind': 'xfer', 'dir': 'out', 'amount': 6000, 'date': '2026-12-01'},
      {'id': 'x2', 'kind': 'xfer', 'dir': 'in', 'amount': 1000, 'date': '2026-12-02'},
      {'id': 'e1', 'kind': 'exp', 'amount': 5000, 'date': '2026-12-03'},
      {'id': 'p1', 'kind': 'pay', 'supplier': 'S', 'gross': 100000, 'disc': 2000, 'net': 98000, 'date': '2026-12-04'},
      {'id': 'b1', 'kind': 'breq', 'sale': 700, 'date': '2026-12-05'},
    ]);
    final invoices = [
      {'id': 'i1', 'issued': true, 'date': '2026-12-05', 'discount': 350, 'items': [{'qty': 2, 'price': 1500, 'cost': 1000}, {'qty': 1, 'price': 500}]},
      {'id': 'i2', 'issued': true, 'cancelled': true, 'date': '2026-12-06', 'items': [{'qty': 1, 'price': 900, 'cost': 100}]},
      {'id': 'i3', 'issued': false, 'date': '2026-12-06', 'items': [{'qty': 1, 'price': 900, 'cost': 100}]},
      {'id': 'i4', 'issued': true, 'date': '2025-12-06', 'items': [{'qty': 1, 'price': 900, 'cost': 100}]},
    ];
    final x = sumData(d, 2026, invoices, now: DateTime(2026, 12, 26));
    final nov = x.months[10], dec = x.months[11];
    expect((nov.m, nov.ord, nov.unrec, nov.recv, nov.bonus), ('2026-11', 9000.0, 2500.0, 300000.0, 2000.0));
    expect((dec.xfer, dec.exp, dec.disc, dec.paid, dec.bonus, dec.profitB), (5000.0, 5000.0, 2000.0, 100000.0, 700.0, 700.0));
    expect((x.sales.cnt, x.sales.miss, x.sales.by['2026-12']!.rev), (1, 1, 3150.0));
    expect(sumTotal(x, 'ord'), 9000);
    final fin = {'id': 'finset', 'kind': 'finset', 'margin': 25, 'byYear': {'2025': {'closing': 50000}, '2026': {'incDisc': true, 'incUnrec': true}}};
    final c = sumCalc(2026, x, fin, 125000);
    expect((c.opening, c.openCost, c.closing, c.closeCost), (50000.0, 40000.0, 125000.0, 100000.0));
    expect((c.cogs, c.profit, c.growth, c.growthPct), (-53500.0, 355500.0, 60000.0, 1.5));
    expect(c.pct, closeTo(1.185, 1e-9));
    // the year's own stocktake first; with nothing kept the default margin
    final c2 = sumCalc(2026, x, finWith(finOf(PurData(purchases: const [], suppliers: const [], ledger: const [])), 2026, 'closing', 13000), 125000);
    expect((c2.m, c2.opening, c2.closing, c2.profit), (.3, 0.0, 13000.0, 300000.0 - (9000 - 10000)));
    expect(stockSaleValue([{'qty': 3, 'price': 1000}, {'qty': -2, 'price': 50}, {'qty': '4', 'price': '2.5'}]), 3010);

    // one field changed on the settings as read: the rest kept
    const at = '2026-12-26T09:00:00.000Z';
    final docs = <String, Json?>{'pharmacy_ledger/finset': fin};
    final w = planFinField(2026, 'closing', 90000, now: at)(docs);
    expect(w.single['data'], {'id': 'finset', 'kind': 'finset', 'margin': 25, 'byYear': {'2025': {'closing': 50000}, '2026': {'incDisc': true, 'incUnrec': true, 'closing': 90000}}, 'upd': at, '_u': at});
    checkLedgerChange(owner, w, docs);
    final first = planFinField(2027, 'incXfer', true, now: at)({'pharmacy_ledger/finset': null});
    expect(first.single['data']['margin'], 30);
    checkLedgerChange(owner, first, {'pharmacy_ledger/finset': null});
    final m = planFinField(2026, 'margin', 12.5, now: at)(docs);
    expect(m.single['data']['margin'], 25, reason: 'the old margin for all years stays');
    expect(m.single['data']['byYear']['2026']['margin'], 12.5);
    checkLedgerChange(owner, m, docs);
    // an odd value already there may stay as it was
    final odd = {...fin, 'byYear': {'2024': {'opening': 'x'}}};
    checkLedgerChange(owner, planFinField(2026, 'incDisc', true, now: at)({'pharmacy_ledger/finset': odd}), {'pharmacy_ledger/finset': odd});
    // a year the web wrote while its box was being typed in does not block later saves
    final typed = {...fin, 'byYear': {'202': {'incDisc': true}, '2026': {'incDisc': true}}};
    checkLedgerChange(owner, planFinField(2026, 'closing', 5, now: at)({'pharmacy_ledger/finset': typed}), {'pharmacy_ledger/finset': typed});
    Map<String, dynamic> withData(Map<String, dynamic> data) => {'m': 'set', 'path': 'pharmacy_ledger/finset', 'data': data};
    final good = (w.single['data'] as Map).cast<String, dynamic>();
    for (final bad in [
      {...good, 'margin': '30'},
      {...good, 'evil': 1},
      {...good, 'kind': 'pay'},
      {...good, '_u': 'other'},
      {...good, 'byYear': {'20x6': {'closing': 1}}},
      {...good, 'margin': double.nan},
      {...good, 'byYear': {'2026': {'closing': double.infinity}}},
      {...good, 'byYear': {'2026': {'incDisc': 'yes'}}},
      {...good, 'byYear': {'2026': {'opening': 'x'}}},
      {...good, 'byYear': {'2026': {'other': 1}}},
    ]) {
      expect(() => checkLedgerChange(owner, [withData(bad)], docs), throwsArgumentError, reason: '$bad');
    }
    expect(() => checkLedgerChange(owner, [...w, {'m': 'setMerge', 'path': 'pharmacy_ledger/r1', 'data': {'stmt': true, 'upd': at, '_u': at}}], docs), throwsArgumentError);
    expect(() => checkLedgerChange(owner, [{'m': 'setMerge', 'path': 'pharmacy_ledger/finset', 'data': {'margin': 5, 'upd': at, '_u': at}}], docs), throwsArgumentError);
  });

  test('«الملخص المالي» v1280 (tools/test-fin-commit.js): the margin per year: its own, the nearest earlier year, the old one for all years, 30, a saved 0', () {
    // the web test's own case: [35, 40, 40, 25, 30, 0]
    final f = {'margin': 25, 'byYear': {'2025': {'margin': 40}, '2027': {'margin': 35}}};
    expect([for (final y in [2027, 2026, 2025, 2024]) marginOf(f, y).v], [35, 40, 40, 25]);
    expect(marginOf({'byYear': {}}, 2026).v, 30);
    expect(marginOf({'margin': 0, 'byYear': {}}, 2026).v, 0);
    // where it comes from: the year itself, an earlier year, none (0)
    expect([for (final y in [2027, 2026, 2024]) marginOf(f, y).from], [2027, 2025, 0]);
    // a saved 0 for the year is its own; an empty one is not; 30 years back at most
    expect(marginOf({'margin': 25, 'byYear': {'2026': {'margin': 0}}}, 2026), (v: 0.0, from: 2026));
    expect(marginOf({'margin': 25, 'byYear': {'2026': {'margin': ''}, '2020': {'margin': 15}}}, 2026), (v: 15.0, from: 2020));
    expect(marginOf({'margin': 25, 'byYear': {'1995': {'margin': 15}}}, 2026).v, 25);
    expect(marginOf({'margin': -1, 'byYear': {}}, 2026).v, 30);
    // the old settings (one margin for all years) give the same numbers after the update
    final old = {'id': 'finset', 'kind': 'finset', 'margin': 20, 'byYear': {'2025': {'closing': 50000}}};
    final d = PurData(purchases: const [], suppliers: const [], ledger: [{'id': 'c1', 'kind': 'recv', 'amount': 1000, 'date': '2026-03-01'}]);
    final x = sumData(d, 2026, const [], now: DateTime(2026, 12, 26));
    final c = sumCalc(2026, x, old, 60000);
    expect((c.m, c.openCost, c.closeCost), (.2, 50000 / 1.2, 50000.0));
    // the margin field saves for the year alone; the old one stays
    const at = '2026-12-26T09:00:00.000Z';
    final docs = <String, Json?>{'pharmacy_ledger/finset': old};
    final w = planFinField(2026, 'margin', 35, now: at)(docs);
    expect(w.single['data'], {'id': 'finset', 'kind': 'finset', 'margin': 20, 'byYear': {'2025': {'closing': 50000}, '2026': {'margin': 35}}, 'upd': at, '_u': at});
    checkLedgerChange(owner, w, docs);
    expect(marginOf(w.single['data'] as Json, 2025).v, 20, reason: 'an earlier year keeps the old margin');
    expect(marginOf(w.single['data'] as Json, 2027).v, 35, reason: 'a later year takes the nearest earlier one');
    // the guard: the old margin is never changed, a year's margin a number
    final good = (w.single['data'] as Map).cast<String, dynamic>();
    for (final bad in [
      {...good, 'margin': 21},
      {for (final e in good.entries) if (e.key != 'margin') e.key: e.value},
      {...good, 'byYear': {'2025': {'closing': 50000}, '2026': {'margin': '35'}}},
      {...good, 'byYear': {'2025': {'closing': 50000}, '2026': {'margin': double.nan}}},
    ]) {
      expect(() => checkLedgerChange(owner, [{'m': 'set', 'path': 'pharmacy_ledger/finset', 'data': bad}], docs), throwsArgumentError, reason: '$bad');
    }
    // stock value with its loose parts (tools/test-stock-value-loose.js): 20000
    expect(stockSaleValue([
      {'qty': 3, 'price': 1000},
      {'qty': 2, 'loose': 5, 'subCount': 10, 'price': 5000, 'subPrice': 600},
      {'qty': 1, 'loose': 4, 'subCount': 4, 'price': 2000},
      {'qty': -2, 'loose': 3, 'subCount': 0, 'price': 500},
    ]), 20000);
  });
}

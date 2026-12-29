// What «سجل الطلبيات» writes, against the web's lgToggleStmt, lgSeqMove and
// lgToggleClose (ledger.js, ledger5.js), and the guard that lets only that through.
import 'package:diwan_next/core/ledger.dart';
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
    checkLedgerChange(owner, [stock, w('set', 'pharmacy_moves/lgdel:r3', {'key': 'lgdel:r3', 'kind': 'lgdel', 'inv': 'r3'}), del]);
    expect(() => checkLedgerChange(owner, [stock, w('set', 'pharmacy_moves/lgdel:r9', {'key': 'lgdel:r9', 'kind': 'lgdel', 'inv': 'r9'}), del]), throwsArgumentError, reason: 'another return\'s move');
  });
}

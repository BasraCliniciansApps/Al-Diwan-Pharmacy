/// «تسديد» on purchase lists: purchase.js puPay / puPaySupplier, and the
/// decision taken on the server's copies before anything is written.
library;

import 'dart:math';

import 'js.dart';
import 'purchases.dart';

const _slack = 1e-6;

/// Lists one payment may touch (one transaction).
const maxPayLists = 100;

/// One list's share of a payment.
typedef ListShare = ({String id, String no, double amount});

/// Lists of one supplier that still owe, oldest first (same date: the order the
/// web keeps them in).
List<Json> owingLists(PurData d, String supplier) {
  final list = [for (final r in d.purchases) if (puKey(r['supplier']) == supplier && d.remaining(r) > 0) r];
  final at = List.generate(list.length, (i) => i)
    ..sort((a, b) {
      final c = tpl(list[a], 'date').compareTo(tpl(list[b], 'date'));
      return c != 0 ? c : a.compareTo(b);
    });
  return [for (final i in at) list[i]];
}

/// [input] spread over [lists], never more than each still owes.
List<ListShare> spreadPayment(PurData d, List<Json> lists, double input) {
  var left = min(input, lists.fold(0.0, (s, r) => s + d.remaining(r)));
  final out = <ListShare>[];
  for (final r in lists) {
    if (!(left > _slack)) break;
    final take = min(left, d.remaining(r));
    if (!(take > 0)) continue;
    left -= take;
    out.add((id: jsStr(r['id']), no: str(r['no']), amount: take));
  }
  return out;
}

/// Fixed when the form opens: a second try is the same payment.
String newPayPid(DateTime now, [Random? random]) {
  final r = random ?? Random.secure();
  const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
  return 'm-${now.millisecondsSinceEpoch}-${[for (var i = 0; i < 8; i++) abc[r.nextInt(36)]].join()}';
}

/// What is kept and sent: who, which lists, how much.
Json buildListPay({required String pid, required DateTime today, required String supplier, required List<ListShare> shares}) => {
      'pid': pid,
      'at': '${today.year}-${'${today.month}'.padLeft(2, '0')}-${'${today.day}'.padLeft(2, '0')}',
      'supplier': supplier,
      'parts': [for (final s in shares) {'id': s.id, 'no': s.no, 'amount': tidy(s.amount)}],
    };

List<Json> listPayParts(Json pay) => [for (final p in pay['parts'] as List) (p as Map).cast<String, dynamic>()];

bool hasPayment(Json? list, Object? pid) => list != null && puPayments(list).any((p) => p['pid'] == pid);

enum ListPayOutcome { applied, duplicate, missing, cancelled, tooMuch }

/// The new `paid` and the entry to append, per list.
typedef ListUpdates = Map<String, ({num paid, Json entry})>;

/// On the server's copies ([docs] by list id, null: gone) and the returns
/// linked to each list ([linked]). All lists or none.
({ListPayOutcome outcome, ListUpdates updates}) listPayDecision(Map<String, Json?> docs, Json pay, Map<String, double> linked) {
  ({ListPayOutcome outcome, ListUpdates updates}) no(ListPayOutcome o) => (outcome: o, updates: const {});
  final parts = listPayParts(pay);
  // one transaction wrote them all: any of them proves it was done
  if (parts.any((p) => hasPayment(docs[p['id']], pay['pid']))) return no(ListPayOutcome.duplicate);
  final updates = <String, ({num paid, Json entry})>{};
  for (final p in parts) {
    final id = p['id'] as String;
    final r = docs[id];
    if (r == null || truthy(r['deleted']) || truthy(r['del'])) return no(ListPayOutcome.missing);
    if (truthy(r['cancelled'])) return no(ListPayOutcome.cancelled);
    final net = max(puTotalOf(r) - puNum(r['returnAmt']) - (linked[id] ?? 0), 0.0);
    final rem = max(net - puNum(r['paid']), 0.0);
    final amount = puNum(p['amount']);
    if (amount > rem + _slack) return no(ListPayOutcome.tooMuch);
    updates[id] = (paid: tidy(puNum(r['paid']) + amount), entry: {'at': pay['at'], 'amount': tidy(amount), 'pid': pay['pid'], 'src': 'm'});
  }
  return (outcome: ListPayOutcome.applied, updates: updates);
}

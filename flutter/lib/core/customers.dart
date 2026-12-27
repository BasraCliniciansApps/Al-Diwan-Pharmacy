// customers.js, invoice.js (invTotalOf, invRemaining, payDebt) and invsync.js
// (invNewPay, invMergePay), ported exactly. Pure: no storage, no cloud.
import 'dart:math';

import 'js.dart';
import 'search.dart';

List _items(Json b) => b['items'] is List ? b['items'] as List : const [];
List<Map> paymentsOf(Json b) => [for (final p in (b['payments'] is List ? b['payments'] as List : const [])) if (p is Map) p];

double _sub(Json b) => _items(b).fold<double>(0, (s, it) => it is Map ? s + floatOf(it['qty']) * floatOf(it['price']) : s);

double invTotalOf(Json b) {
  final sub = _sub(b);
  return sub - min(max(floatOf(b['discount']), 0), sub);
}

bool _fullyPaid(Object? paid) => paid == null || paid == '';

double invRemaining(Json b) {
  if (!truthy(b['issued']) || truthy(b['cancelled']) || _fullyPaid(b['paid'])) return 0;
  return max(invTotalOf(b) - floatOf(b['paid']), 0).toDouble();
}

/// Money received beyond the invoice's value (two devices collected the same debt).
double invExcess(Json b) {
  if (!truthy(b['issued']) || truthy(b['cancelled']) || _fullyPaid(b['paid'])) return 0;
  final over = cuR2(floatOf(b['paid']) - invTotalOf(b));
  return over > 0.004 ? over : 0;
}

double cuR2(num n) => n.isFinite ? jsRound(n * 100) / 100 : 0;

final _space = RegExp(r'\s+');
String cuNorm(Object? s) => str(s).replaceAll(_space, ' ').trim();
String _rawName(Json b) => cuNorm(truthy(b['customer']) ? b['customer'] : b['to']);
String cuKeyOf(Json b) => _rawName(b).toLowerCase();
String cuNameOf(Json b) {
  final n = _rawName(b);
  return n.isEmpty ? 'بدون اسم' : n;
}

class CustomerGroup {
  CustomerGroup(this.key, this.name);
  final String key, name;

  /// Oldest first.
  final List<Json> invs = [];
  double owed = 0, total = 0;
  String last = '';
}

String _ts(Json b) => truthy(b['issuedTs']) ? str(b['issuedTs']) : str(b['issuedAt']);

/// A stable sort: the web's order among equals is the input order.
List<T> _sorted<T>(Iterable<T> list, int Function(T a, T b) cmp) {
  final l = list.toList();
  final order = [for (var i = 0; i < l.length; i++) i]
    ..sort((a, b) {
      final c = cmp(l[a], l[b]);
      return c != 0 ? c : a - b;
    });
  return [for (final i in order) l[i]];
}

Map<String, CustomerGroup> cuGroups(Iterable<Json> invoices) {
  final m = <String, CustomerGroup>{};
  // the web keeps its list newest first: the first spelling seen names a group
  for (final b in _sorted<Json>(invoices, (a, b) => _ts(b).compareTo(_ts(a)))) {
    if (!truthy(b['issued']) || truthy(b['cancelled']) || b['deleted'] == true) continue;
    final k = cuKeyOf(b);
    final g = m[k] ??= CustomerGroup(k, cuNameOf(b));
    g.invs.add(b);
    g.owed += invRemaining(b);
    g.total += invTotalOf(b);
    if (jsStr(b['date']).compareTo(g.last) > 0) g.last = jsStr(b['date']);
  }
  for (final g in m.values) {
    final sorted = _sorted<Json>(g.invs, (a, b) {
      final c = jsStr(a['date']).compareTo(jsStr(b['date']));
      return c != 0 ? c : _ts(a).compareTo(_ts(b));
    });
    g.invs
      ..clear()
      ..addAll(sorted);
    g.owed = cuR2(g.owed);
  }
  return m;
}

/// The list page: by owed, then by name (Arabic collation approximated).
List<CustomerGroup> cuList(Map<String, CustomerGroup> groups, {bool all = false, String query = ''}) {
  final q = cuNorm(query).toLowerCase();
  return _sorted<CustomerGroup>(groups.values.where((g) => (all || g.owed > 0) && (q.isEmpty || g.name.toLowerCase().contains(q))), (a, b) {
    final c = b.owed.compareTo(a.owed);
    if (c != 0) return c;
    final n = normSearch(a.name).compareTo(normSearch(b.name));
    return n != 0 ? n : a.name.compareTo(b.name);
  });
}

double cuOwedAll(Map<String, CustomerGroup> groups) => groups.values.fold<double>(0, (s, g) => g.owed > 0 ? s + g.owed : s);

typedef StmtRow = ({String date, String kind, String no, double debit, double credit, double bal});

List<StmtRow> cuStmt(CustomerGroup g) {
  final ev = <({String date, int o, String kind, String no, double debit, double credit})>[];
  for (final b in g.invs) {
    final tot = invTotalOf(b);
    final pays = paymentsOf(b).where((p) => numberOf(p['amount']) > 0).toList();
    final paySum = pays.fold<double>(0, (s, p) => s + numberOf(p['amount']));
    final first = _fullyPaid(b['paid']) ? tot : max(0, floatOf(b['paid']) - paySum).toDouble();
    ev.add((date: jsStr(b['date']), o: 0, kind: 'inv', no: str(b['no']), debit: tot, credit: first));
    for (final p in pays) {
      ev.add((date: jsStr(truthy(p['at']) ? p['at'] : b['date']), o: 1, kind: 'pay', no: str(b['no']), debit: 0, credit: numberOf(p['amount'])));
    }
  }
  var bal = 0.0;
  return [
    for (final x in _sorted(ev, (a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.o - b.o;
    }))
      (date: x.date, kind: x.kind, no: x.no, debit: x.debit, credit: x.credit, bal: cuR2(bal += x.debit - x.credit))
  ];
}

typedef PaymentRow = ({String at, double amount, String no, String by, String pid});

/// Recorded payments, newest first.
List<PaymentRow> cuPayments(Iterable<Json> invs) => _sorted<PaymentRow>([
      for (final b in invs)
        for (final p in paymentsOf(b))
          (at: str(truthy(p['at']) ? p['at'] : b['date']), amount: _number(p['amount']), no: str(b['no']), by: str(p['by']), pid: str(p['pid']))
    ], (a, b) => b.at.compareTo(a.at));

double _number(Object? v) {
  final n = numberOf(v);
  return n.isNaN ? 0 : n;
}

typedef PayPart = ({Json invoice, double take});

/// cuPay: the amount that will be recorded, spread over the oldest debts.
({double amount, List<PayPart> parts}) cuAllocate(CustomerGroup g, double input) {
  final amount = cuR2(min(input.isNaN ? 0 : input, g.owed));
  final parts = <PayPart>[];
  var left = amount;
  if (amount > 0) {
    for (final b in g.invs.where((b) => invRemaining(b) > 0)) {
      if (left <= 0.004) break;
      final take = cuR2(min(left, invRemaining(b)));
      if (take > 0) {
        parts.add((invoice: b, take: take));
        left = cuR2(left - take);
      }
    }
  }
  return (amount: amount, parts: parts);
}

/// payDebt: one invoice; no rounding, as on the web. 0: nothing to record.
double singlePay(Json invoice, double input) {
  if (!(input > 0)) return 0;
  return min(input, invRemaining(invoice)).toDouble();
}

/// What a person typed: Arabic-Indic digits and separators are accepted.
double parseAmount(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    if (c >= 0x660 && c <= 0x669) {
      b.writeCharCode(0x30 + c - 0x660);
    } else if (c >= 0x6F0 && c <= 0x6F9) {
      b.writeCharCode(0x30 + c - 0x6F0);
    } else if (c == 0x66B) {
      b.write('.');
    } else if (c != 0x66C && c != 0x2C && c != 0x60C) {
      b.writeCharCode(c);
    }
  }
  final v = double.tryParse(b.toString().trim()) ?? double.nan;
  return v.isFinite ? v : double.nan;
}

String newPid([Random? random]) {
  final r = random ?? Random.secure();
  final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = (b[6] & 0x0F) | 0x40;
  b[8] = (b[8] & 0x3F) | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// invNewPay.
Json newPay({required String pid, required DateTime now, required num amount, required String by, required String byUid}) => {
      'pid': pid,
      'at': '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}',
      'amount': tidy(amount.toDouble()),
      'by': by,
      'byUid': byUid,
    };

bool hasPid(Json? invoice, Object? pid) => invoice != null && paymentsOf(invoice).any((p) => p['pid'] == pid);

/// `paid` after [amount] more was received. Always a number: the web stores a
/// string at issue time, and its own `increment` then drops the down payment.
num paidAfter(Json invoice, num amount) {
  final base = _fullyPaid(invoice['paid']) ? invTotalOf(invoice) : floatOf(invoice['paid']);
  return tidy(cuR2(base + amount));
}

/// invMergePay: payments still on the phone are shown, never counted twice.
Json mergePays(Json invoice, Iterable<Json> pending) {
  final miss = [for (final p in pending) if (!hasPid(invoice, p['pid'])) p];
  if (miss.isEmpty) return invoice;
  return {
    ...invoice,
    'payments': [...paymentsOf(invoice), ...miss],
    'paid': paidAfter(invoice, miss.fold<double>(0, (s, p) => s + _number(p['amount']))),
  };
}

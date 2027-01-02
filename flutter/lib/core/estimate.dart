// «تقدير الاحتياج» and «الصلاحية والمناقلة»'s numbers (expenses.js ndmAuto,
// ndZeroSnap, ndxExpiry, ndmCalc, ndwCalc, xfCalc). Left out: the hand-typed
// stock of uncounted items, which the web keeps on its device alone.
import 'dart:math' as math;

import 'js.dart';
import 'needs.dart' show isoDay;
import 'purchases.dart';
import 'stock.dart';
import 'wanted.dart';

const _z = {'A': 2.05, 'B': 1.65, 'C': 1.28};

/// NDW_ST's names.
const estStates = {'order': 'اطلب الآن', 'ok': 'كافٍ', 'over': 'زائد', 'still': 'راكد', 'rare': 'حسب الطلب', 'wait': 'بانتظار الجرد', 'low': 'بيانات غير كافية'};

class Batch {
  Batch(this.e, this.d, this.boxes, this.waste);
  final String e;
  final int d;
  final double boxes, waste;
}

class ExpiryRisk {
  double expired = 0, near = 0, risk = 0, riskY = 0;
  int? nearDays, riskDays;
  final batches = <Batch>[];
  bool get flag => expired > 0 || near > 0 || risk > 0.5;
}

class Supplier {
  Supplier(this.name);
  final String name;
  int n = 0;
  String last = '';
  double cost = 0;
}

class Est {
  Est(this.p, {required this.status, required this.rate, required this.stock, required this.pos, this.cover, this.sug = 0, required this.counted, this.fromSales = false, this.conf = '', required this.ex, this.fromPurchases = false, this.sdw = 0, this.nz = 0, this.n = 0, this.ord = 0});
  final Json p;
  final String status, conf;
  final double rate, stock, pos, sdw;
  final double? cover;
  final int sug, nz, n, ord;
  final bool counted, fromSales, fromPurchases;
  final ExpiryRisk ex;
  String supplier = '';
  List<Supplier> suppliers = const [];

  /// What the estimate was worked from, for the item's own page.
  double ss = 0, rop = 0, tgt = 0, used = 0;
  String cls = '', method = 'none', start = '';
  int span = 0, missed = 0, zeroDays = 0, lead = 0, rev = 0;
  List<double> daily = const []; // packs sold each day from [start]
  List<({String day, double units})> events = const []; // what came in
}

class EstData {
  EstData({required this.products, required this.invoices, this.purchases = const [], this.ledger = const [], this.requests = const [], this.orders = const [], this.onOrder = const {}, required this.alertMonths, required this.today, this.canon, this.zero = const {}, this.target = 7, this.urgent = 3, this.overDays = 90});
  final List<Json> products, purchases, ledger, requests, orders;
  final Iterable<Json> invoices;
  final Map<int, int> onOrder;
  final List<int> alertMonths;
  final DateTime today;

  /// The manager's cover settings in days (ndwSet, ndOverDays).
  final int target, urgent, overDays;

  /// The days each item was seen out of stock ([zeroSnap]).
  final Map<int, Set<String>> zero;

  /// The stock item a customer's request names.
  final int? Function(Json request)? canon;

  late final Map<int, Json> byId = {for (final p in products) intOf(p['id']): p};
}

String _day(Object? v) {
  final s = str(v);
  return s.length > 10 ? s.substring(0, 10) : s;
}

DateTime _noon(String iso) => DateTime.parse('${iso}T12:00:00');
int _between(String a, String b) => (_noon(b).difference(_noon(a)).inHours / 24).round();
String _add(String iso, int days) => _noon(iso).add(Duration(days: days)).toIso8601String().substring(0, 10);

int _median(List<int> a) {
  final b = [...a]..sort();
  final m = b.length >> 1;
  return b.length.isOdd ? b[m] : ((b[m - 1] + b[m]) / 2).round();
}

/// ndmAuto: the days a delivery takes and between orders, from the records.
({int lead, int rev}) estCycle(EstData d) {
  final recs = [for (final r in d.purchases) if (!truthy(r['cancelled']) && !truthy(r['gift']) && !truthy(r['stmt']) && puLines(r).isNotEmpty) r];
  String dayOf(Json r) => _day(truthy(r['createdTs']) ? r['createdTs'] : r['date']);
  final days = ({for (final r in recs) if (dayOf(r).length == 10) dayOf(r)}.toList()..sort());
  final gaps = [for (var i = 1; i < days.length; i++) if (_between(days[i - 1], days[i]) > 0) _between(days[i - 1], days[i])];
  final lead = <int>[];
  for (final o in d.orders) {
    final od = _day(o['date']);
    if (od.length != 10 || o['items'] is! List) continue;
    final ids = {for (final x in o['items'] as List) if (x is Map) intOf(x['pid'])};
    String? best;
    for (final r in recs) {
      final day = dayOf(r);
      if (day.length != 10 || day.compareTo(od) < 0 || _between(od, day) > 30) continue;
      if (puLines(r).any((l) => ids.contains(intOf(l['pid']))) && (best == null || day.compareTo(best) < 0)) best = day;
    }
    if (best != null) lead.add(_between(od, best));
  }
  return (
    lead: lead.length >= 3 ? _median(lead).clamp(0, 30) : 3,
    rev: gaps.length >= 4 ? _median(gaps).clamp(1, 30) : 7,
  );
}

double _stockOf(Json p) => intOf(p['qty']) + (hasRetail(p) ? intOf(p['loose']) / subCountOf(p) : 0);

/// ndxExpiry: what of the stock is out of date, close, or will not sell in time.
ExpiryRisk expiryRisk(Json p, double rate, List<int> months, DateTime today) {
  final out = ExpiryRisk();
  if (p['bt'] is! Map) return out; // no batches: how many carry a date is unknown
  final sc = hasRetail(p) ? subCountOf(p) : 1, nearD = months[0] * 30, riskD = months[2] * 30;
  var cum = 0.0;
  for (final b in getBatches(p)) {
    final e = str(b['e']);
    if (e.isEmpty) continue;
    final boxes = intOf(b['q']) + (sc > 1 ? intOf(b['l']) / sc : 0.0), days = expiryDaysOf(e, today);
    if (days == null || !(boxes > 0)) continue;
    if (days <= 0) {
      out.expired += boxes;
      continue;
    }
    if (days <= nearD) {
      out.near += boxes;
      out.nearDays = math.min(out.nearDays ?? days, days);
    }
    final w = math.max(0.0, boxes - math.max(0.0, rate * days - cum));
    if (days <= riskD) out.risk += w;
    out.riskY += w;
    if (w > 0.5) out.riskDays = math.min(out.riskDays ?? days, days);
    out.batches.add(Batch(e, days, boxes, w));
    cum += boxes;
  }
  return out;
}

({bool need, int sug}) _orderCore(EstData d, double rate, double rop, double tgt, double pos, bool hasMin, int mq) {
  final thr = math.max(rop, rate * d.urgent), goal = math.max(math.max(tgt, rate * d.target), hasMin ? mq.toDouble() : 0.0);
  return (need: (hasMin && pos <= mq) || (rate > 0 && pos <= thr), sug: math.max(0, (goal - pos - 1e-9).ceil()));
}

/// Packs sold and money taken per item and day, from [from] to today.
({Map<int, Map<String, double>> packs, Map<int, double> money, String first}) _sales(EstData d, String from) {
  final today = isoDay(d.today), packs = <int, Map<String, double>>{}, money = <int, double>{};
  var first = today;
  for (final b in d.invoices) {
    if (!truthy(b['issued']) || truthy(b['cancelled']) || b['items'] is! List) continue;
    final day = str(b['date']);
    if (day.length != 10 || day.compareTo(from) < 0 || day.compareTo(today) > 0) continue;
    if (day.compareTo(first) < 0) first = day;
    for (final it in b['items'] as List) {
      if (it is! Map) continue;
      final id = intOf(it['pid']), q = puNum(it['qty']).toDouble();
      if (id == 0 || !(q > 0)) continue;
      final p = d.byId[id];
      final boxes = it['unit'] == 'part' && p != null && hasRetail(p) ? q / subCountOf(p) : q;
      final m = packs.putIfAbsent(id, () => {});
      m[day] = (m[day] ?? 0) + boxes;
      money[id] = (money[id] ?? 0) + q * puNum(it['price']);
    }
  }
  return (packs: packs, money: money, first: first);
}

/// A while of 80% of the takings, B to 95%.
Map<int, String> _abc(Map<int, double> money) {
  final list = [for (final e in money.entries) if (e.value > 0) e]..sort((a, b) => b.value.compareTo(a.value));
  final total = list.fold(0.0, (s, e) => s + e.value);
  var cum = 0.0;
  final out = <int, String>{};
  for (final e in list) {
    final before = cum / (total > 0 ? total : 1);
    cum += e.value;
    out[e.key] = before < 0.8 ? 'A' : (before < 0.95 ? 'B' : 'C');
  }
  return out;
}

void _suppliers(EstData d, List<Est> rows) {
  final m = <int, Map<String, Supplier>>{};
  for (final r in d.purchases) {
    final name = str(r['supplier']).trim();
    if (truthy(r['cancelled']) || truthy(r['gift']) || name.isEmpty) continue;
    final day = _day(r['date']);
    for (final l in puLines(r)) {
      final id = intOf(l['pid']);
      if (id == 0) continue;
      final e = m.putIfAbsent(id, () => {}).putIfAbsent(name.toLowerCase(), () => Supplier(name));
      e.n++;
      // puEffCost: the bonus comes off the price only where the line says so
      final q = intOf(l['qty']), b = intOf(l['bonus']), c = puNum(l['cost']);
      final eff = truthy(l['bc']) && b > 0 && q > 0 && c > 0 ? (c * q / (q + b) * 100).round() / 100 : c;
      if (day.compareTo(e.last) >= 0) {
        e.last = day;
        if (eff > 0) e.cost = eff;
      }
    }
  }
  for (final r in rows) {
    final list = (m[intOf(r.p['id'])]?.values.toList() ?? <Supplier>[])..sort((a, b) => a.n != b.n ? b.n - a.n : b.last.compareTo(a.last));
    r.suppliers = list;
    if (list.isEmpty) continue;
    final priced = [for (final s in list) if (s.cost > 0) s]..sort((a, b) => a.cost != b.cost ? a.cost.compareTo(b.cost) : b.n - a.n);
    r.supplier = priced.length >= 2 ? priced.first.name : list.first.name;
  }
}

String _pattern(int overDays, bool counted, bool hasMin, num pos, int mq, bool rare, bool need, double? cover) =>
    !counted ? 'wait' : (hasMin && pos <= mq) ? 'order' : rare ? 'rare' : need ? 'order' : (cover != null && cover > overDays) ? 'over' : 'ok';

/// ndmCalc: from the sales of the last 12 weeks.
List<Est> estFromSales(EstData d) {
  final cfg = estCycle(d), today = isoDay(d.today), from = _add(today, -83);
  final sales = _sales(d, from), abc = _abc(sales.money);
  final missed = <int, Map<String, double>>{};
  for (final r in d.requests) {
    final day = str(r['date']), id = d.canon?.call(r) ?? intOf(r['pid']);
    if (id == 0 || day.length != 10 || day.compareTo(from) < 0 || day.compareTo(today) > 0) continue;
    final m = missed.putIfAbsent(id, () => {});
    m[day] = (m[day] ?? 0) + math.max(1, wantedQty(r));
  }
  final rows = <Est>[];
  for (final id in {...sales.packs.keys, ...missed.keys}) {
    final p = d.byId[id];
    if (p == null || truthy(p['arch'])) continue;
    final sm = sales.packs[id] ?? const <String, double>{}, mm = missed[id] ?? const <String, double>{};
    final days = [...sm.keys, ...mm.keys]..sort();
    final first = days.first, last = days.last, stock = _stockOf(p);
    var st = sales.first.compareTo(from) < 0 ? from : sales.first;
    if (st.compareTo(_add(today, -13)) > 0) st = _add(today, -13);
    if (first.compareTo(st) < 0) st = first;
    var en = stock <= 0 && last.compareTo(today) < 0 ? last : today;
    if (en.compareTo(_add(st, 6)) < 0) en = _add(st, 6).compareTo(today) > 0 ? today : _add(st, 6);
    final n = math.max(7, _between(st, en) + 1), x = List<double>.filled(n, 0);
    for (final m in [sm, mm]) {
      for (final e in m.entries) {
        x[_between(st, e.key).clamp(0, n - 1)] += e.value;
      }
    }
    final nz = [for (final v in x) if (v > 0) v];
    if (nz.isEmpty) continue;
    // days seen out of stock with nothing sold say nothing about the demand
    var xc = x;
    final zs = d.zero[id] ?? const <String>{};
    if (zs.isNotEmpty) {
      final f = [for (var i = 0; i < n; i++) if (x[i] > 0 || !zs.contains(_add(st, i))) x[i]];
      if (f.length >= 7) xc = f;
    }
    final nc = xc.length, adi = nc / nz.length;
    double rate;
    if (adi < 1.32) {
      var sw = 0.0, sv = 0.0;
      for (var i = 0; i < nc; i++) {
        final w = math.pow(0.5, (nc - 1 - i) / 21).toDouble();
        sw += w;
        sv += w * xc[i];
      }
      rate = sv / sw;
    } else {
      const al = 0.1;
      var z = 0.0, pp = 0.0, q = 1, init = false;
      for (final v in xc) {
        if (v > 0) {
          if (!init) {
            z = v;
            pp = math.max(1, nc / nz.length);
            init = true;
          } else {
            z = al * v + (1 - al) * z;
            pp = al * q + (1 - al) * pp;
          }
          q = 1;
        } else {
          q++;
        }
      }
      rate = (1 - al / 2) * z / pp;
    }
    final weeks = [for (var e = nc; e - 7 >= 0; e -= 7) xc.sublist(e - 7, e).fold(0.0, (a, b) => a + b)];
    double sdw;
    if (weeks.length >= 3) {
      final mean = weeks.fold(0.0, (a, b) => a + b) / weeks.length;
      sdw = math.sqrt(weeks.fold(0.0, (a, b) => a + (b - mean) * (b - mean)) / (weeks.length - 1));
    } else {
      sdw = math.sqrt(math.max(rate * 7, 0));
    }
    final t = cfg.lead + cfg.rev;
    final sdc = math.min(sdw, math.sqrt(math.max(rate * 7, 0) * 3)), ss = _z[abc[id] ?? 'C']! * sdc * math.sqrt(t / 7);
    final rop = rate * cfg.lead + ss, tgt = rate * t + ss, ex = expiryRisk(p, rate, d.alertMonths, d.today), pos = stock - ex.expired + (d.onOrder[id] ?? 0);
    final mq = intOf(p['minQty']), hasMin = mq > 0, cover = rate > 0 ? pos / rate : null;
    final rare = (rate * 30 < 1 || nz.length < 3) && !hasMin, oc = _orderCore(d, rate, rop, tgt, pos, hasMin, mq), counted = p['counted'] == true;
    final row = Est(p,
        status: _pattern(d.overDays, counted, hasMin, pos, mq, rare, oc.need, cover),
        rate: rate,
        stock: stock,
        pos: pos,
        cover: cover,
        sug: counted ? oc.sug : 0,
        counted: counted,
        conf: nz.length >= 8 ? 'جيدة' : (nz.length >= 4 ? 'متوسطة' : 'منخفضة'),
        ex: ex,
        sdw: sdc,
        nz: nz.length,
        n: n,
        ord: d.onOrder[id] ?? 0);
    rows.add(row
      ..ss = ss
      ..rop = rop
      ..tgt = tgt
      ..cls = abc[id] ?? 'C'
      ..method = 'sales'
      ..start = st
      ..daily = x
      ..used = x.fold(0.0, (a, b) => a + b)
      ..span = n
      ..missed = mm.values.fold(0.0, (a, b) => a + b).round()
      ..zeroDays = n - nc
      ..lead = cfg.lead
      ..rev = cfg.rev);
  }
  const order = {'order': 0, 'ok': 1, 'over': 2, 'rare': 3, 'wait': 4};
  rows.sort((a, b) => order[a.status] != order[b.status] ? order[a.status]! - order[b.status]! : (a.cover ?? 1e9).compareTo(b.cover ?? 1e9));
  _suppliers(d, rows);
  return rows;
}

/// ndwCalc: from the incoming lists, for when the sales are not all recorded.
List<Est> estFromPurchases(EstData d, [List<Est>? fromSales]) {
  final cfg = estCycle(d), today = isoDay(d.today), t = cfg.lead + cfg.rev;
  final ev = <int, Map<String, double>>{}, expired = <int, List<(String, double)>>{}, sent = <int, List<(String, double)>>{};
  void take(int id, String day, double q) {
    final m = ev.putIfAbsent(id, () => {});
    m[day] = (m[day] ?? 0) + q;
  }

  final dayOfList = <String, String>{};
  for (final r in d.purchases) {
    final day = _day(r['date']);
    dayOfList[jsStr(r['id'])] = day;
    if (truthy(r['cancelled']) || day.length != 10) continue;
    for (final l in puLines(r)) {
      final id = intOf(l['pid']), u = intOf(l['qty']) + intOf(l['bonus']) - puNum(l['ret']).toDouble();
      if (id != 0 && u > 0) take(id, day, u.toDouble());
    }
  }
  // thrown away or sent out is not demand; received in a transfer counts as bought
  for (final e in d.ledger) {
    if (truthy(e['del']) || (e['kind'] != 'exp' && e['kind'] != 'xfer') || !truthy(e['stockApplied']) || e['items'] is! List) continue;
    final day = _day(e['date']);
    for (final l in e['items'] as List) {
      if (l is! Map) continue;
      final id = intOf(l['pid']);
      final sc = l['unit'] == 'part' && d.byId[id] != null && hasRetail(d.byId[id]!) ? subCountOf(d.byId[id]!) : 1;
      final q = puNum(l['qty']).toDouble() / (e['kind'] == 'exp' ? sc : 1);
      if (!(q > 0) || day.length != 10) continue;
      if (e['kind'] == 'exp') {
        expired.putIfAbsent(id, () => []).add((day, q));
      } else if (e['dir'] == 'in') {
        take(id, day, q);
      } else {
        sent.putIfAbsent(id, () => []).add((day, q));
      }
    }
  }
  // what went back to the warehouse, off the list it came on
  for (final e in d.ledger) {
    if (truthy(e['del']) || e['kind'] != 'ret' || e['items'] is! List) continue;
    for (final l in e['items'] as List) {
      if (l is! Map) continue;
      final m = ev[intOf(l['pid'])], day = dayOfList[jsStr(e['listId'])] ?? _day(e['date']), q = puNum(l['qty']) + puNum(l['bq']);
      if (m != null && day.length == 10 && q > 0) m[day] = (m[day] ?? 0) - q;
    }
  }
  for (final m in ev.values) {
    m.removeWhere((_, v) => !(v > 0));
  }
  ev.removeWhere((_, m) => m.isEmpty);

  final abc = _abc(_sales(d, _add(today, -83)).money);
  final sm = {for (final r in fromSales ?? estFromSales(d)) intOf(r.p['id']): r};
  final rows = <Est>[];
  for (final entry in ev.entries) {
    final id = entry.key, m = entry.value, p = d.byId[id];
    if (p == null || truthy(p['arch'])) continue;
    final days = m.keys.toList()..sort();
    final first = days.first, span = _between(first, days.last), counted = p['counted'] == true, stock = _stockOf(p);
    final total = m.values.fold(0.0, (a, b) => a + b), since = _between(first, today);
    final okA = days.length >= 3 && span >= 14, okB = counted && since >= 14, ord = d.onOrder[id] ?? 0;
    if (!okA && !okB) {
      rows.add(Est(p, status: 'low', rate: 0, stock: stock, pos: stock, counted: counted, ex: expiryRisk(p, 0, d.alertMonths, d.today), fromPurchases: true, ord: ord));
      continue;
    }
    var usedA = 0.0;
    for (var k = 0; k < days.length - 1; k++) {
      usedA += m[days[k]]!;
    }
    // lists long ago: the last 120 days rather than the whole time
    var recent = false, usedR = 0.0, spanR = 0;
    if (okB && since > 180) {
      final rc = [for (final x in days) if (_between(x, today) <= 120) x];
      if (rc.length >= 3) {
        spanR = _between(rc.first, rc.last);
        if (spanR >= 21) {
          for (var k = 0; k < rc.length - 1; k++) {
            usedR += m[rc[k]]!;
          }
          recent = true;
        }
      }
    }
    final balance = okB && !recent;
    final out = balance ? (d.zero[id] ?? const <String>{}).where((z) => z.compareTo(first) >= 0).length : 0;
    double since0(Map<int, List<(String, double)>> x) => (x[id] ?? const []).where((e) => e.$1.compareTo(first) >= 0).fold(0.0, (a, e) => a + e.$2);
    var rate = recent
        ? usedR / spanR
        : balance
            ? math.max(0.0, math.max(0.0, total - stock) - since0(expired) - since0(sent)) / math.max(14, since - out)
            : (okA ? usedA / span : 0.0);
    final s = sm[id];
    final fromS = s != null && s.counted && s.nz >= 8 && s.n >= 28; // the real sales are the better measure
    if (fromS) rate = s.rate;
    var phi = 2.0;
    final iv = [for (var k = 0; k < days.length - 1; k++) if (_between(days[k], days[k + 1]) > 0) (u: m[days[k]]!, g: _between(days[k], days[k + 1]))];
    if (iv.length >= 3) {
      final lm = iv.fold(0.0, (a, x) => a + x.u) / iv.fold(0, (a, x) => a + x.g);
      if (lm > 0) phi = (iv.fold(0.0, (a, x) => a + math.pow(x.u - lm * x.g, 2) / (lm * x.g)) / (iv.length - 1)).clamp(1.0, 3.0);
    }
    final sdw = fromS ? s.sdw : math.sqrt(math.max(rate * 7, 0) * phi);
    final ex = expiryRisk(p, rate, d.alertMonths, d.today), pos = stock - ex.expired + ord;
    final ss = _z[abc[id] ?? 'B']! * sdw * math.sqrt(t / 7), rop = rate * cfg.lead + ss, tgt = rate * t + ss;
    final mq = intOf(p['minQty']), hasMin = mq > 0, cover = rate > 0 ? pos / rate : null, rare = rate * 30 < 1 && !hasMin;
    final oc = _orderCore(d, rate, rop, tgt, pos, hasMin, mq);
    final status = !counted
        ? 'wait'
        : (hasMin && pos <= mq)
            ? 'order'
            : (rate == 0 && pos > 0 && since >= 90 && !hasMin)
                ? 'still'
                : _pattern(d.overDays, true, false, pos, mq, rare, oc.need, cover);
    final row = Est(p,
        status: status,
        rate: rate,
        stock: stock,
        pos: pos,
        cover: cover,
        sug: counted ? oc.sug : 0,
        counted: counted,
        fromSales: fromS,
        conf: fromS
            ? s.conf
            : balance
                ? (since >= 90 && days.length >= 2 ? 'جيدة' : (since >= 45 ? 'متوسطة' : 'منخفضة'))
                : (days.length >= 8 ? 'جيدة' : (days.length >= 5 ? 'متوسطة' : 'منخفضة')),
        ex: ex,
        fromPurchases: true,
        sdw: sdw,
        ord: ord);
    rows.add(row
      ..ss = ss
      ..rop = rop
      ..tgt = tgt
      ..cls = abc[id] ?? 'B'
      ..method = balance ? 'bal' : 'int'
      ..start = first
      ..used = recent ? usedR : (balance ? math.max(0.0, math.max(0.0, total - stock) - since0(expired) - since0(sent)) : usedA)
      ..span = recent ? spanR : (balance ? since : span)
      ..zeroDays = out
      ..lead = cfg.lead
      ..rev = cfg.rev
      ..events = [for (final x in days) (day: x, units: m[x]!)]);
  }
  const order = {'order': 0, 'ok': 1, 'over': 2, 'still': 3, 'rare': 4, 'wait': 5, 'low': 6};
  rows.sort((a, b) => order[a.status] != order[b.status] ? order[a.status]! - order[b.status]! : (a.rate > 0 ? a.stock / a.rate : 1e9).compareTo(b.rate > 0 ? b.stock / b.rate : 1e9));
  _suppliers(d, rows);
  return rows;
}

/// A batch part of which will not sell before its date.
class TransferRow {
  TransferRow(this.p, {required this.ex, required this.waste, this.days, this.expiry = '', required this.known, this.conf = ''});
  final Json p;
  final ExpiryRisk ex;
  final double waste;
  final int? days;
  final String expiry, conf;
  final bool known;
  int get qty => (waste - 1e-9).ceil();
}

/// xfCalc: what to move to another pharmacy, the nearest date first.
List<TransferRow> transferRows(EstData d) {
  final sales = estFromSales(d), lists = estFromPurchases(d, sales);
  final rate = <int, Est>{
    for (final r in lists)
      if (r.status != 'low') intOf(r.p['id']): r,
    for (final r in sales) intOf(r.p['id']): r, // sales before lists
  };
  final rows = <TransferRow>[];
  for (final p in d.products) {
    if (truthy(p['arch'])) continue;
    final t = rate[intOf(p['id'])], ex = expiryRisk(p, t?.rate ?? 0, d.alertMonths, d.today);
    final waste = t != null ? ex.riskY : ex.near;
    if (!(waste > 0.5)) continue;
    rows.add(TransferRow(p,
        ex: ex,
        waste: waste,
        days: t != null ? (ex.riskDays ?? ex.nearDays) : ex.nearDays,
        expiry: ex.batches.where((b) => b.waste > 0.5).firstOrNull?.e ?? '',
        known: t != null,
        conf: t?.conf ?? ''));
  }
  rows.sort((a, b) => (a.days ?? 1e9).compareTo(b.days ?? 1e9));
  return rows;
}

/// ndZeroSnap: once a day, the counted items with nothing left, kept 120 days.
/// Null when today's is already taken.
Json? zeroSnap(Json old, List<Json> products, String today) {
  if (products.isEmpty || old['__d'] == today) return null;
  final cut = _add(today, -120), out = <String, dynamic>{};
  for (final e in old.entries) {
    if (e.key == '__d' || e.value is! List) continue;
    final days = [for (final x in e.value as List) if (str(x).compareTo(cut) >= 0) str(x)];
    if (days.isNotEmpty) out[e.key] = days;
  }
  for (final p in products) {
    if (truthy(p['arch']) || p['counted'] != true || _stockOf(p) > 0) continue;
    final days = out.putIfAbsent(jsStr(p['id']), () => <String>[]) as List;
    if (!days.contains(today)) days.add(today);
  }
  return out..['__d'] = today;
}

Map<int, Set<String>> zeroDays(Json snap) => {
      for (final e in snap.entries)
        if (e.key != '__d' && e.value is List) intOf(e.key): {for (final x in e.value as List) str(x)}
    };

/// ndcSynthRow: an estimate from a use that is not in the records.
Est useRow(EstData d, Json p, double monthly) {
  final cfg = estCycle(d), t = cfg.lead + cfg.rev, rate = monthly / 30;
  final ex = expiryRisk(p, rate, d.alertMonths, d.today), stock = _stockOf(p), pos = stock - ex.expired;
  final sdw = math.sqrt(rate * 7 * 2), ss = 1.65 * sdw * math.sqrt(t / 7);
  final row = Est(p, status: 'ok', rate: rate, stock: stock, pos: pos, cover: rate > 0 ? pos / rate : null, counted: p['counted'] == true, conf: 'منخفضة', ex: ex, sdw: sdw)
    ..ss = ss
    ..rop = rate * cfg.lead + ss
    ..tgt = rate * t + ss
    ..cls = 'B'
    ..method = 'sales'
    ..used = rate * 90
    ..span = 90
    ..lead = cfg.lead
    ..rev = cfg.rev;
  _suppliers(d, [row]);
  return row;
}

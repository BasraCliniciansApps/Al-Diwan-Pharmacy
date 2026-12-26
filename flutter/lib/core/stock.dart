// Port of data.js: quantities, retail parts, batches and expiry.
import 'js.dart';

const stockFields = ['qty', 'loose', 'counted', 'bt', 'minQty', 'expiryDate', 'expiryDates', 'costPrice', 'lastPurchase', 'markupPct'];
const costFields = ['costPrice', 'lastPurchase', 'markupPct'];

int subCountOf(Map p) {
  final n = intOf(p['subCount']);
  return n > 1 ? n : 0;
}

bool hasRetail(Map p) => subCountOf(p) > 1;

String subSizeOf(Map p) => truthy(p['subType']) ? jsStr(p['subType']) : 'جزء';

String subTypeOf(Map p) {
  final v = subSizeOf(p);
  return RegExp(r'^\d+(\.\d+)?$').hasMatch(v.trim()) ? 'جزء' : v;
}

Json normalizeStockFields(Json o) {
  if (!o.containsKey('qty')) return o;
  var q = intOf(o['qty']);
  var l = intOf(o['loose']);
  final sc = intOf(o['subCount']);
  if (sc >= 2) {
    var tot = q * sc + l;
    if (tot < 0) tot = 0;
    q = tot ~/ sc;
    l = tot % sc;
  } else {
    if (q < 0) q = 0;
    l = 0;
  }
  o['qty'] = q;
  if (sc >= 2 || o.containsKey('loose')) o['loose'] = l;
  return o;
}

bool isInStock(Map p) {
  if (truthy(p['arch'])) return false;
  if (p['qty'] != null) return intOf(p['qty']) > 0 || intOf(p['loose']) > 0;
  return p['inStock'] == true;
}

int getMinQty(Map p, int lowStockThreshold) => parseIntJs(p['minQty']) ?? lowStockThreshold;

bool isLowStock(Map p, int lowStockThreshold) {
  if (truthy(p['arch'])) return false;
  final q = intOf(p['qty']);
  return q > 0 && q <= getMinQty(p, lowStockThreshold);
}

bool hasUnits(Map p) => intOf(p['qty']) > 0 || intOf(p['loose']) > 0;

String stockLabel(Map p) {
  final q = intOf(p['qty']);
  final l = intOf(p['loose']);
  if (hasRetail(p) && l > 0) return '$q عبوة + $l ${subTypeOf(p)}';
  return '$q';
}

String qtyShort(Map p) {
  final q = intOf(p['qty']);
  final l = intOf(p['loose']);
  return hasRetail(p) && l > 0 ? '$q+$l' : '$q';
}

List<String> getProductExpiryDates(Map p) {
  final many = p['expiryDates'];
  final List<dynamic> arr = many is List && many.isNotEmpty
      ? many
      : (truthy(p['expiryDate']) ? [p['expiryDate']] : const []);
  final out = <String>{for (final d in arr) if (truthy(d)) jsStr(d)}.toList()..sort();
  return out;
}

// ---- batches: {"YYYY_MM" | "none" | "YYYY_MM~price": {q, l, pr?, d?}} ----
String btKey(Object? e, [Object? pr]) {
  final b = truthy(e) ? jsStr(e).replaceAll('-', '_') : 'none';
  final n = jsRound(num0(pr));
  return n > 0 ? '$b~$n' : b;
}

String btDate(String k) {
  final b = k.split('~')[0];
  return b == 'none' ? '' : b.replaceAll('_', '-');
}

int btPr(String k, [Object? ent]) {
  final m = RegExp(r'~(\d+)$').firstMatch(k);
  if (m != null) return int.parse(m.group(1)!);
  return jsRound(num0(ent is Map ? ent['pr'] : null));
}

int btSc(Map p) {
  final s = intOf(p['subCount']);
  return s >= 2 ? s : 1;
}

class _B {
  _B(this.e, this.u, this.pr);
  final String e;
  int u;
  final int pr;
}

int _cmpBatch(_B a, _B b) {
  var c = (a.e.isNotEmpty ? 0 : 1) - (b.e.isNotEmpty ? 0 : 1);
  if (c != 0) return c;
  c = a.e.compareTo(b.e);
  return c != 0 ? c : a.pr - b.pr;
}

/// Batches reconciled with the total quantity (which is always authoritative).
List<Json> getBatches(Map p, {String? surplusTo}) {
  final sc = btSc(p);
  int unitsOf(Object? q, Object? l) => intOf(q) * sc + (sc > 1 ? intOf(l) : 0);
  final target = unitsOf(p['qty'], p['loose']);
  final bt = p['bt'];
  if (bt is! Map) {
    final ds = getProductExpiryDates(p);
    if (target <= 0) return [];
    return [
      {
        'e': ds.length == 1 ? ds[0] : '',
        'q': intOf(p['qty']),
        'l': sc > 1 ? intOf(p['loose']) : 0,
        'legacy': ds.length > 1 ? ds : null,
      }
    ];
  }
  var list = <_B>[];
  for (final key in bt.keys) {
    final k = key.toString();
    final b = bt[key] is Map ? bt[key] as Map : const {};
    final u = unitsOf(b['q'], b['l']);
    if (u > 0) list.add(_B(btDate(k), u, btPr(k, bt[key])));
  }
  list = stableSorted(list, _cmpBatch);
  final tot = list.fold<int>(0, (s, b) => s + b.u);
  if (tot > target) {
    var ex = tot - target;
    for (final b in list) {
      final t = b.u < ex ? b.u : ex;
      b.u -= t;
      ex -= t;
      if (ex == 0) break;
    }
  } else if (tot < target) {
    final sur = target - tot;
    _B? b;
    if (truthy(surplusTo)) b = list.where((x) => x.e == surplusTo).firstOrNull;
    b ??= list.where((x) => x.e.isEmpty).firstOrNull;
    if (b == null && !truthy(surplusTo)) {
      final dated = list.where((x) => x.e.isNotEmpty).toList();
      if (dated.length == 1) b = dated[0];
    }
    if (b == null) {
      b = _B(surplusTo ?? '', 0, 0);
      list.add(b);
      list = stableSorted(list, _cmpBatch);
    }
    b.u += sur;
  }
  return [
    for (final b in list)
      if (b.u > 0) {'e': b.e, 'q': (b.u / sc).floor(), 'l': b.u % sc, if (b.pr > 0) 'pr': b.pr}
  ];
}

/// Dates recorded without any count (marked d).
List<String> btDateOnly(Map p) {
  final bt = p['bt'];
  if (bt is! Map) return [];
  return [
    for (final key in bt.keys)
      if (key != 'none' &&
          bt[key] is Map &&
          truthy((bt[key] as Map)['d']) &&
          !(intOf((bt[key] as Map)['q']) > 0 || intOf((bt[key] as Map)['l']) > 0))
        btDate(key.toString())
  ];
}

String btFmt(Map b, Map p) {
  final q = intOf(b['q']);
  final l = intOf(b['l']);
  final s = '${q != 0 ? '$q علبة' : ''}${q != 0 && l != 0 ? ' + ' : ''}${l != 0 ? '$l ${truthy(p['subType']) ? jsStr(p['subType']) : 'جزء'}' : ''}';
  return s.isEmpty ? '0' : s;
}

// ---- expiry ----
DateTime dayOf(DateTime now) => DateTime.utc(now.year, now.month, now.day);

DateTime _monthStart(int y, int m) => DateTime.utc(y >= 0 && y <= 99 ? y + 1900 : y, m, 1);

/// {level, days, label, bg, color, border} or null (more than 6 months away).
Json? getExpiryStatus(Object? expiry, DateTime today) {
  if (!truthy(expiry)) return null;
  final parts = jsStr(expiry).split('-');
  if (parts.length < 2 || parts[0].isEmpty || parts[1].isEmpty) return null;
  final y = parseIntJs(parts[0]);
  final m = parseIntJs(parts[1]);
  if (y == null || m == null || y.abs() > 200000 || m.abs() > 100000) return null;
  final diff = _monthStart(y, m).difference(dayOf(today)).inDays;
  if (diff <= 0) {
    return {'level': 'expired', 'days': diff, 'label': 'منتهي الصلاحية!', 'bg': '#fee2e2', 'color': '#991b1b', 'border': '#f87171'};
  } else if (diff <= 90) {
    return {'level': '3m', 'days': diff, 'label': 'أقل من 3 أشهر', 'bg': '#ffedd5', 'color': '#c2410c', 'border': '#fb923c'};
  } else if (diff <= 180) {
    return {'level': '6m', 'days': diff, 'label': 'أقل من 6 أشهر', 'bg': '#fef9c3', 'color': '#854d0e', 'border': '#facc15'};
  }
  return null;
}

/// admin.js expiryDaysOf.
int? expiryDaysOf(Object? date, DateTime today) {
  final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(str(date));
  if (m == null) return null;
  return _monthStart(int.parse(m.group(1)!), int.parse(m.group(2)!)).difference(dayOf(today)).inDays;
}

List<String> _expiryList(Map p) => p['bt'] is Map
    ? <String>{for (final b in getBatches(p)) if (truthy(b['e'])) b['e'] as String}.toList()
    : getProductExpiryDates(p);

/// One entry per (product, date) within six months, nearest first.
List<({Map product, Json status, String date})> getExpiringProducts(Iterable<Map> products, DateTime today) {
  final list = <({Map product, Json status, String date})>[];
  for (final p in products) {
    if (truthy(p['arch']) || !hasUnits(p)) continue;
    for (final date in _expiryList(p)) {
      final status = getExpiryStatus(date, today);
      if (status != null) list.add((product: p, status: status, date: date));
    }
  }
  return stableSorted(list, (a, b) => (a.status['days'] as int) - (b.status['days'] as int));
}

/// admin.js alertKinds (without the dead-stock flag, which needs invoices).
Json alertKinds(Map p, List<int> alertMonths, int lowStockThreshold, DateTime today) {
  if (truthy(p['arch'])) {
    return {'days': null, 'date': '', 'bq': null, 'expired': false, 'm1': false, 'm3': false, 'm6': false, 'low': false, 'dead': false, 'any': false};
  }
  int? days;
  var date = '';
  Json? bq;
  final bts = p['bt'] is Map ? getBatches(p).where((b) => truthy(b['e'])).toList() : null;
  final dates = bts != null
      ? [for (final b in bts) b['e'] as String]
      : (hasUnits(p) ? getProductExpiryDates(p) : const <String>[]);
  for (final d in dates) {
    final n = expiryDaysOf(d, today);
    if (n != null && (days == null || n < days)) {
      days = n;
      date = d;
    }
  }
  if (bts != null && date.isNotEmpty) {
    final same = bts.where((b) => b['e'] == date).toList();
    bq = same.length > 1
        ? {'e': date, 'q': same.fold<int>(0, (s, b) => s + intOf(b['q'])), 'l': same.fold<int>(0, (s, b) => s + intOf(b['l']))}
        : same.firstOrNull;
  }
  final k = <String, dynamic>{
    'days': days,
    'date': date,
    'bq': bq,
    'expired': days != null && days <= 0,
    'm1': days != null && days <= alertMonths[0] * 30,
    'm3': days != null && days <= alertMonths[1] * 30,
    'm6': days != null && days <= alertMonths[2] * 30,
    'low': isLowStock(p, lowStockThreshold),
  };
  k['any'] = (k['m6'] as bool) || (k['low'] as bool);
  k['dead'] = false;
  return k;
}

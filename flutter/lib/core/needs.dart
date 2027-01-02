// «النواقص والطلبية»'s rules: needs.js (the list and the orders) and smartpo.js
// (what sells and how much to ask for). Its state stays on this phone, as the
// web's stays on its device.
import 'alternatives.dart';
import 'js.dart';
import 'purchases.dart';
import 'stock.dart';

/// diwanNeedState: quantities typed, items removed or added by hand.
class NeedState {
  NeedState({Map<String, dynamic>? json})
      : qty = _ints(json?['qty']),
        off = _ids(json?['off']),
        extra = [for (final x in _list(json?['extra'])) intOf(x)],
        keep = _ids(json?['keep']),
        custom = [for (final x in _list(json?['custom'])) (id: intOf((x as Map)['id']), name: str(x['name']))],
        cseq = intOf(json?['cseq']);

  final Map<int, int> qty;
  final Set<int> off, keep;
  final List<int> extra;

  /// Items not in the stock; their ids are negative.
  final List<({int id, String name})> custom;
  int cseq;

  static List _list(Object? v) => v is List ? v : const [];
  static Map<int, int> _ints(Object? v) => {if (v is Map) for (final e in v.entries) intOf(e.key): intOf(e.value)};
  static Set<int> _ids(Object? v) => {if (v is Map) for (final e in v.entries) intOf(e.key)};

  Json toJson() => {
        'qty': {for (final e in qty.entries) '${e.key}': e.value},
        'off': {for (final id in off) '$id': 1},
        'extra': extra,
        'keep': {for (final id in keep) '$id': 1},
        'custom': [for (final c in custom) {'id': c.id, 'name': c.name}],
        'cseq': cseq,
      };

  /// ndAddPick and the alerts' «للنواقص».
  void add(int id) {
    off.remove(id);
    if (!extra.contains(id)) extra.add(id);
  }

  void drop(int id) {
    extra.remove(id);
    custom.removeWhere((c) => c.id == id);
    qty.remove(id);
  }
}

/// spoCfg, with the web's choices and defaults.
class NeedCfg {
  NeedCfg({Map<String, dynamic>? json})
      : countedOnly = json?['counted'] != false,
        weeks = _pick(json?['weeks'], const [2, 4, 8, 12], 12),
        cover = _pick(json?['cover'], const [7, 14, 21, 30], 14),
        lead = _pick(json?['lead'], const [1, 2, 3, 5, 7, 10, 14], 2),
        safe = _pick(json?['safe'], const [0, 2, 3, 5, 7], 3),
        review = _pick(json?['review'], const [3, 7], 3),
        dead = _pick(json?['dead'], const [60, 90, 120, 180], 90),
        deadOn = json?['deadOn'] != false;

  bool countedOnly, deadOn;
  int weeks, cover, lead, safe, review, dead;

  static int _pick(Object? v, List<int> of, int d) => v is int && of.contains(v) ? v : d;
  Json toJson() => {'counted': countedOnly, 'weeks': weeks, 'cover': cover, 'lead': lead, 'safe': safe, 'review': review, 'dead': dead, 'deadOn': deadOn};

  /// spoFromAll: the oldest day whose invoices are needed.
  int get historyDays => [weeks * 7, dead, 30].reduce((a, b) => a > b ? a : b);
}

String isoDay(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// Whole days from [iso] to [today], never below zero.
int daysAgo(String iso, DateTime today) {
  final d = DateTime.tryParse(iso.length >= 10 ? iso.substring(0, 10) : iso);
  if (d == null) return 0;
  final n = (DateTime(today.year, today.month, today.day).difference(d).inHours / 24).round();
  return n < 0 ? 0 : n;
}

/// spoSoldD: packs sold per item in the last [days], a part as its share.
Map<int, double> soldPacks(Iterable<Json> invoices, Map<int, Json> items, int days, DateTime today) {
  final from = isoDay(today.subtract(Duration(days: days)));
  final m = <int, double>{};
  for (final b in invoices) {
    if (!truthy(b['issued']) || truthy(b['cancelled']) || str(b['date']).compareTo(from) < 0 || b['items'] is! List) continue;
    for (final it in b['items'] as List) {
      if (it is! Map) continue;
      final id = intOf(it['pid']), q = floatOf(it['qty']).toDouble();
      if (id == 0 || !(q > 0)) continue;
      final p = items[id];
      m[id] = (m[id] ?? 0) + (it['unit'] == 'part' && p != null && hasRetail(p) ? q / subCountOf(p) : q);
    }
  }
  return m;
}

/// ndOrders older than this do not count as «on order».
const needStaleDays = 30;

/// ndOnOrder: what open orders still owe, per item.
Map<int, int> onOrder(List<Json> orders, DateTime today) {
  final m = <int, int>{};
  for (final o in orders) {
    if (o['status'] == 'received' || daysAgo(str(o['date']), today) > needStaleDays) continue;
    for (final x in (o['items'] is List ? o['items'] as List : const [])) {
      if (x is! Map) continue;
      final r = intOf(x['qty']) - intOf(x['rcv']), id = intOf(x['pid']);
      if (r > 0 && id != 0) m[id] = (m[id] ?? 0) + r;
    }
  }
  return m;
}

/// What the sales say of one item (spoRop).
typedef NeedRate = ({double rate, double near, int onOrder, double avail, double rop, int sug, bool short, double? left, bool dead});

class NeedSales {
  NeedSales(Iterable<Json> invoices, Map<int, Json> items, this.cfg, this.today, {this.ready = false, this.asked = const {}})
      : window = soldPacks(invoices, items, cfg.weeks * 7, today),
        month = soldPacks(invoices, items, 30, today),
        idle = soldPacks(invoices, items, cfg.dead, today);
  final NeedCfg cfg;
  final DateTime today;
  final Map<int, double> window, month, idle;

  /// The period's invoices are all on the phone: «راكدة» can be trusted.
  final bool ready;

  /// How much of each item customers asked for and did not find, in 30 days.
  final Map<int, int> asked;

  NeedRate of(Json p, int owed) {
    final id = intOf(p['id']), sc = subCountOf(p);
    final rW = (window[id] ?? 0) / (cfg.weeks * 7), r30 = (month[id] ?? 0) / 30;
    // a rising item is counted by its last 30 days
    // what was asked for and not found is demand too (spoRop)
    final req = asked[id] ?? 0;
    final rate = (r30 > rW * 1.5 ? r30 : rW) + req / 30;
    var usable = 0.0, near = 0.0;
    // of each batch only what sells before it expires
    for (final b in getBatches(p)) {
      final u = intOf(b['q']) + (sc > 1 ? intOf(b['l']) / sc : 0);
      if (!(u > 0)) continue;
      final e = str(b['e']);
      final d = e.isNotEmpty && !truthy(b['legacy']) ? expiryDaysOf(e, today) : null;
      if (d == null) {
        usable += u;
        continue;
      }
      if (d <= 0) {
        near += u;
        continue;
      }
      final take = rate > 0 && rate * d < u ? rate * d : u.toDouble();
      usable += take;
      near += u - take;
    }
    final avail = usable + owed, rop = rate * (cfg.lead + cfg.safe + cfg.review), max = rate * (cfg.lead + cfg.safe + cfg.cover);
    final short = rate > 0 && avail < rop - 1e-9;
    final sug = short ? (max - avail - 1e-9).ceil() : 0;
    return (
      rate: rate,
      near: near,
      onOrder: owed,
      avail: avail,
      rop: rop,
      sug: short && sug < 1 ? 1 : sug,
      short: short,
      left: rate > 0 ? usable / rate : null,
      dead: ready && !((idle[id] ?? 0) > 0) && req == 0,
    );
  }
}

/// A row of the list.
typedef NeedRow = ({Json p, NeedRate i, int qty, bool manual, bool mine, bool auto, bool out});

typedef NeedList = ({List<NeedRow> rows, List<({Json p, bool out})> dead, int hidden});

const _noRate = (rate: 0.0, near: 0.0, onOrder: 0, avail: 0.0, rop: 0.0, sug: 0, short: false, left: null, dead: false);

/// ndList.
NeedList needList({required List<Json> products, required NeedState st, required NeedSales sales, required List<Json> orders, required int lowThreshold}) {
  final owed = onOrder(orders, sales.today);
  final rows = <NeedRow>[], dead = <({Json p, bool out})>[];
  var hidden = 0;
  for (final p in products) {
    final id = intOf(p['id']);
    if (truthy(p['arch']) || st.off.contains(id)) continue;
    final onO = owed[id] ?? 0, manual = st.extra.contains(id), keep = st.keep.contains(id);
    final i = sales.of(p, onO);
    final q0 = intOf(p['qty']), l0 = intOf(p['loose']);
    final out = q0 == 0 && l0 == 0;
    final low = out || isLowStock(p, lowThreshold) || (q0 == 0 && l0 > 0);
    final fast = i.short;
    if (!low && !fast && !manual) continue;
    // what is on order covers the need
    if (!manual && onO > 0 && (i.rate > 0 ? i.avail >= i.rop : true)) continue;
    final hasMin = p['minQty'] != null && p['minQty'] != '';
    if (!manual && !keep && sales.cfg.deadOn && i.dead && !hasMin) {
      dead.add((p: p, out: out));
      continue;
    }
    if (!manual && sales.cfg.countedOnly && p['counted'] != true) {
      hidden++;
      continue;
    }
    var dflt = i.sug > 0 ? i.sug : getMinQty(p, lowThreshold) * 2 - q0;
    if (dflt < 1) dflt = 1;
    final typed = st.qty[id] ?? 0;
    rows.add((p: p, i: i, qty: typed > 0 ? typed : dflt, manual: manual && !low && !fast, mine: manual, auto: (low || fast) && (!sales.cfg.countedOnly || p['counted'] == true), out: out));
  }
  for (final c in st.custom) {
    if (st.off.contains(c.id)) continue;
    final typed = st.qty[c.id] ?? 0;
    rows.add((p: {'id': c.id, 'custom': true, 'name': c.name, 'brand': ''}, i: _noRate, qty: typed > 0 ? typed : 1, manual: true, mine: true, auto: false, out: false));
  }
  rows.sort((a, b) {
    if (a.out != b.out) return a.out ? -1 : 1;
    final l = (a.i.left ?? 1e9).compareTo(b.i.left ?? 1e9);
    return l != 0 ? l : intOf(a.p['qty']).compareTo(intOf(b.p['qty']));
  });
  return (rows: rows, dead: dead, hidden: hidden);
}

/// ndSupOf: the warehouse of its last receipt.
String needSupplier(Map p) => p['lastPurchase'] is Map ? str((p['lastPurchase'] as Map)['supplier']) : '';

/// ndSupPrices: each warehouse's real price of a pack (bonus counted) in the
/// last 180 days.
Map<int, Map<String, double>> supplierPrices(Iterable<Json> purchases, DateTime today) {
  final from = isoDay(today.subtract(const Duration(days: 180)));
  final list = [for (final r in purchases) if (!truthy(r['cancelled']) && !truthy(r['gift']) && !truthy(r['bonusOnly']) && str(r['supplier']).isNotEmpty && str(r['date']).compareTo(from) >= 0) r]
    ..sort((a, b) => str(a['date']).compareTo(str(b['date'])));
  final m = <int, Map<String, double>>{};
  for (final r in list) {
    for (final l in puLines(r)) {
      final q = intOf(l['qty']), b = intOf(l['bonus']), c = puNum(l['cost']), id = intOf(l['pid']);
      if (id == 0 || !(q > 0) || !(c > 0) || l['applied'] == false) continue;
      (m[id] ??= {})[str(r['supplier'])] = c * q / (q + b);
    }
  }
  return m;
}

/// The items kept as this one's alternatives that are in stock.
List<Json> needAlternatives(Map p, List<Json> products) {
  if (p['custom'] == true) return const [];
  final ids = altMembers(intOf(p['id']), products).toSet();
  return [for (final x in products) if (ids.contains(intOf(x['id'])) && isInStock(x)) x];
}

/// ndStatTxt and ndLate.
String orderState(Json o, int lead, DateTime today) {
  if (o['status'] == 'received') return 'مستلم';
  if (o['status'] == 'partial') return 'استُلم جزئياً';
  return daysAgo(str(o['date']), today) > lead + 2 ? 'متأخر' : 'بانتظار الاستلام';
}

/// ndText: the order as a message.
String orderText(Json o, String date, String phone) {
  final items = [for (final x in (o['items'] as List)) x as Map];
  return 'طلب شراء — صيدلية الديوان\nرقم الطلب: ${o['no']}\nالتاريخ: $date'
      '${str(o['supplier']).isEmpty ? '' : '\nإلى: ${o['supplier']}'}\n\n'
      '${[for (var i = 0; i < items.length; i++) '${i + 1}) ${items[i]['name']} × ${items[i]['qty']}'].join('\n')}'
      '${str(o['note']).isEmpty ? '' : '\n\nملاحظة: ${o['note']}'}'
      '${phone.isEmpty ? '' : '\n\nهاتف الصيدلية: $phone'}';
}

/// ndSupPhone: a local number written the way wa.me takes it.
String waPhone(String phone) {
  var d = phone.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) return d.substring(2);
  if (d.startsWith('0')) d = '964${d.substring(1)}';
  return d;
}

/// ndAfterPurchase: what arrived since an order was made, given to the oldest
/// open orders first. The phone derives it from the receipts (the web does it as
/// each one is saved), so a receipt entered on another device counts too.
List<Json> receiveOrders(List<Json> orders, Iterable<Json> purchases) {
  final out = [for (final o in orders) {...o, 'items': [for (final x in (o['items'] as List)) {...(x as Map).cast<String, dynamic>()}]}];
  final recs = [for (final r in purchases) if (!truthy(r['cancelled'])) r]..sort((a, b) => intOf(a['ts']).compareTo(intOf(b['ts'])));
  for (final r in recs) {
    final got = <int, int>{};
    for (final l in puLines(r)) {
      final id = intOf(l['pid']), q = intOf(l['qty']) + intOf(l['bonus']);
      if (id != 0 && l['applied'] != false && q > 0) got[id] = (got[id] ?? 0) + q;
    }
    // oldest order first: the list is kept newest first
    for (final o in out.reversed) {
      if (o['closed'] == true || intOf(r['ts']) <= intOf(o['ts'])) continue;
      for (final x in o['items'] as List) {
        final m = x as Map, id = intOf(m['pid']), left = intOf(m['qty']) - intOf(m['rcv']);
        final have = got[id] ?? 0;
        if (have <= 0 || left <= 0) continue;
        final take = have < left ? have : left;
        m['rcv'] = intOf(m['rcv']) + take;
        got[id] = have - take;
      }
    }
  }
  for (final o in out) {
    if (o['status'] == 'received') continue;
    final items = o['items'] as List;
    if (items.every((x) => intOf((x as Map)['rcv']) >= intOf(x['qty']))) {
      o['status'] = 'received';
    } else if (items.any((x) => intOf((x as Map)['rcv']) > 0)) {
      o['status'] = 'partial';
    }
  }
  return out;
}

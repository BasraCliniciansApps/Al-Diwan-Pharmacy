// The sale screen's logic: pos.js, sellpop.js, stockguard.js, linkpick.js,
// the discount/settlement parts of pos2.js and quickinv.js.
import 'dart:math';

import '../discount.dart';
import '../js.dart';
import '../pricing.dart';
import '../stock.dart';
import 'bill.dart';

/// Who sells and what is on the shelf right now (server cache + unsent sales).
class SaleEnv {
  SaleEnv({
    required this.product,
    required this.today,
    required this.dispName,
    this.owner = false,
    this.perms = const {},
    this.setupMode = false,
    this.lowAt = 2,
    this.sgOn = true,
    this.ownOver = false,
    this.restore = const [],
  });

  /// Editing an issued invoice: what it had deducted counts as available again.
  final List<Map> restore;

  SaleEnv copyWith({Json? Function(int id)? product, List<Map>? restore}) => SaleEnv(
        product: product ?? this.product,
        today: today,
        dispName: dispName,
        owner: owner,
        perms: perms,
        setupMode: setupMode,
        lowAt: lowAt,
        sgOn: sgOn,
        ownOver: ownOver,
        restore: restore ?? this.restore,
      );

  /// Merged, normalised product by id, or null.
  final Json? Function(int id) product;
  final DateTime today;
  final String Function(Json p, bool part) dispName;
  final bool owner, setupMode;
  final Set<String> perms;
  /// The settings of this phone (stockguard.js keeps them per device): warn
  /// at this many packs left, the guard itself, and whether the owner may
  /// sell beyond the shelf after confirming.
  final int lowAt;
  final bool sgOn, ownOver;

  bool can(String p) => owner || perms.contains(p);

  /// sgCanOver: the owner is blocked too unless this phone allows it.
  bool get canOverSell => owner ? ownOver : perms.contains('overSell');
}

bool billExpired(Object? e, DateTime today) {
  if (!truthy(e)) return false;
  final d = expiryDaysOf(e, today);
  return d != null && d <= 0;
}

String sellMode(Map p) {
  final m = hasRetail(p) ? (truthy(p['sellPri']) ? jsStr(p['sellPri']) : 'pack') : 'pack';
  return const ['pack', 'part', 'packOnly', 'partOnly'].contains(m) ? m : 'pack';
}

bool sellAutoPart(Map p) => hasRetail(p) && sellMode(p) == 'pack' && intOf(p['qty']) <= 0 && intOf(p['loose']) > 0;
String sellDefUnit(Map p) {
  final m = sellMode(p);
  return m == 'part' || m == 'partOnly' || sellAutoPart(p) ? 'part' : 'pack';
}

bool sellLocked(Map p) => const ['packOnly', 'partOnly'].contains(sellMode(p));

/// setup mode: an item that was never counted is sold without touching stock.
bool setupSkip(Map p, SaleEnv env) => env.setupMode && p['counted'] != true;

bool sgGuarded(Map p, SaleEnv env) => env.sgOn && p['counted'] == true;
bool sgBlock(Map p, SaleEnv env) => sgGuarded(p, env) && !env.canOverSell;

bool _hasStock(Json b) => intOf(b['q']) > 0 || intOf(b['l']) > 0;

/// Everything on the shelf is expired: not addable.
bool sgExpOnly(Map p, DateTime today) {
  final bs = getBatches(p).where(_hasStock).toList();
  return bs.isNotEmpty && bs.every((b) => truthy(b['e']) && billExpired(b['e'], today));
}

/// sellpop.js spEarly: the nearest sellable batch on the shelf.
String? earliestExpiry(Map p, DateTime today) {
  String? best;
  for (final b in getBatches(p)) {
    final e = str(b['e']);
    if (e.isEmpty || !_hasStock(b) || billExpired(e, today)) continue;
    if (best == null || e.compareTo(best) < 0) best = e;
  }
  return best;
}

/// sellpop.js spEarlierAlts: an item of the same substitute group, in stock,
/// whose nearest batch ends at least a day earlier.
({Json p, String mine, String theirs})? earlierAlt(Json p, Iterable<Json> all, DateTime today) {
  if (!truthy(p['subGid'])) return null;
  final mine = earliestExpiry(p, today);
  final dm = mine == null ? null : expiryDaysOf(mine, today);
  if (mine == null || dm == null) return null;
  ({Json p, String mine, String theirs})? best;
  for (final a in all) {
    if (a['id'] == p['id'] || truthy(a['arch']) || a['subGid'] != p['subGid'] || !isInStock(a)) continue;
    final theirs = earliestExpiry(a, today);
    final d = theirs == null ? null : expiryDaysOf(theirs, today);
    if (theirs == null || d == null || dm - d < 1) continue;
    if (best == null || theirs.compareTo(best.theirs) < 0) best = (p: a, mine: mine, theirs: theirs);
  }
  return best;
}

/// Expired batches still on the shelf (for the warning).
List<Json> expiredBatches(Map p, DateTime today) => [for (final b in getBatches(p)) if (truthy(b['e']) && billExpired(b['e'], today) && _hasStock(b)) b];

/// A batch in units (parts, or packs when the item is not split).
class UnitBatch {
  UnitBatch(this.e, this.pr, this.u);
  final String e;
  final num pr;
  int u;
}

List<UnitBatch> unitBatches(Map p) {
  final sc = btSc(p);
  return [for (final b in getBatches(p)) UnitBatch(str(b['e']), num0(b['pr']), intOf(b['q']) * sc + intOf(b['l']))];
}

class Alloc {
  Alloc(this.e, this.n, this.pr, {this.over = false});
  final String e;
  final num n, pr;
  final bool over;
}

/// Two batches of one expiry date: the one at its own (older ministry) price
/// first, then the one at the item's current price (pr 0). App only (Saad,
/// 31/12/2026; flutter/parity/web-differences.md): the web sells the current
/// price first. The old boxes reached the shelf first and carry the old price.
int oldPriceFirst(num a, num b) {
  final c = (a > 0 ? 0 : 1) - (b > 0 ? 0 : 1);
  return c != 0 ? c : a.compareTo(b);
}

/// The preferred batch first, then nearest expiry; expired is never sold.
List<Alloc> billAllocate(List<UnitBatch> bat, Map p, String unit, num n, DateTime today, {String prefer = '', num preferPr = 0}) {
  final per = unit == 'part' ? 1 : btSc(p);
  int rank(UnitBatch b) => (prefer.isNotEmpty && b.e == prefer && b.pr == preferPr ? 0 : 1) * 10 + (billExpired(b.e, today) ? 3 : (b.e.isNotEmpty ? 0 : 1));
  final order = stableSorted(bat, (a, b) {
    var c = rank(a) - rank(b);
    if (c != 0) return c;
    c = a.e.compareTo(b.e);
    return c != 0 ? c : oldPriceFirst(a.pr, b.pr);
  });
  final out = <Alloc>[];
  var need = n;
  for (final b in order) {
    if (need <= 0) break;
    if (billExpired(b.e, today)) continue;
    final avail = b.u ~/ per;
    final take = min<num>(need, avail);
    if (take > 0) {
      b.u -= (take * per).toInt();
      need -= take;
      out.add(Alloc(b.e, tidy(take), b.pr));
    }
  }
  if (need > 0) out.add(Alloc('', tidy(need), 0, over: true));
  return out;
}

({int qty, int loose}) stockAfterSale(Map p, int qty, int loose, num n, String unit) {
  final sc = subCountOf(p);
  final m = max<num>(0, n);
  if (unit == 'part' && sc > 0) {
    final left = max<num>(0, qty * sc + loose - m).toInt();
    return (qty: left ~/ sc, loose: left % sc);
  }
  return (qty: max<num>(0, qty - m).toInt(), loose: loose);
}

String unitOf(BillLine it, SaleEnv env) {
  final p = env.product(it.pid);
  return it.unit == 'part' && p != null && hasRetail(p) ? 'part' : 'pack';
}

/// What is left after the lines already on the bill (web spSim).
List<UnitBatch> saleSim(Bill bill, SaleEnv env, Json p, String unit, {bool editing = false}) {
  final bat = unitBatches(p);
  final pid = intOf(p['id']);
  // sellpop.js spSim in edit mode
  for (final l in env.restore) {
    if (intOf(l['pid']) != pid || truthy(l['over']) || !(num0(l['n']) > 0)) continue;
    final per = l['unit'] == 'part' && hasRetail(p) ? 1 : btSc(p);
    final e = str(l['exp']);
    final pr = num0(l['pr']);
    var b = bat.where((x) => x.e == e && x.pr == pr).firstOrNull;
    if (b == null) bat.add(b = UnitBatch(e, pr, 0));
    b.u += (num0(l['n']) * per).toInt();
  }
  for (final it in bill.items) {
    if (it.pid != pid) continue;
    if (editing && it.unit == unit) continue;
    final u = it.unit == 'part' && hasRetail(p) ? 'part' : 'pack';
    if (it.qty > 0) billAllocate(bat, p, u, it.qty, env.today, prefer: it.exp, preferPr: it.bpr);
  }
  return bat;
}

/// What makes two lines of one item the same line.
String lineKey(int pid, String unit, String exp, num bpr) => '$pid|$unit|$exp|${tidy(bpr)}';

class Group {
  Group(this.pid, this.unit, this.lines);
  final int pid;
  final String unit;
  final List<BillLine> lines;
  num get qty => tidy(lines.fold<num>(0, (s, l) => s + l.qty));
  num get total => tidy(lines.fold<num>(0, (s, l) => s + l.qty * l.price));
}

List<Group> groupsOf(Bill bill, SaleEnv env) {
  final g = <String, Group>{};
  for (final it in bill.items) {
    final unit = unitOf(it, env);
    g.putIfAbsent('${it.pid}|$unit', () => Group(it.pid, unit, [])).lines.add(it);
  }
  return g.values.toList();
}

class AddResult {
  bool ok = false;

  /// The item has no price: ask for one and add again with [price].
  bool needPrice = false;
  bool expiredOnly = false;
  num blocked = 0, over = 0, added = 0;

  /// Companions that were added / could not be added (no price).
  final List<String> companions = [], companionsFailed = [];

  /// The companions' own results, in the order added: each is a posAdd of the
  /// web with its own sound.
  final List<({int pid, AddResult result})> linked = [];
}

class Cart {
  Cart(this.bill, this.env);
  final Bill bill;
  SaleEnv env;

  bool _linking = false;
  int _tag = 0;

  Group? group(int pid, String unit) => groupsOf(bill, env).where((g) => g.pid == pid && g.unit == unit).firstOrNull;

  /// pos.js posAdd.
  AddResult add(int pid, String wanted, [num n = 1, num? price]) {
    final r = AddResult();
    final p = env.product(pid);
    if (p == null) return r;
    if (sgExpOnly(p, env.today)) {
      r.expiredOnly = true;
      return r;
    }
    final unit = sellLocked(p) ? sellDefUnit(p) : (wanted == 'part' && hasRetail(p) ? 'part' : 'pack');
    final defPrice = price ?? (unit == 'part' ? subPriceOf(p) : tidy(floatOf(p['price'])));
    final mine = bill.items.where((it) => it.pid == pid && unitOf(it, env) == unit).toList();
    final last = mine.isEmpty ? null : mine.last;
    final out = billAllocate(saleSim(bill, env, p, unit), p, unit, n, env.today, prefer: last?.exp ?? '', preferPr: last?.bpr ?? 0);
    if (out.any((a) => !(a.pr > 0)) && !(defPrice > 0)) {
      r.needPrice = true;
      return r;
    }
    for (final a in out) {
      if (a.over && sgBlock(p, env)) {
        r.blocked += a.n;
        continue;
      }
      r.added += a.n;
      if (a.over) r.over += a.n;
      final linePrice = a.pr > 0 ? (unit == 'part' ? btPartPrice(p, a.pr) : tidy(a.pr)) : defPrice;
      final ex = bill.items.where((it) => it.pid == pid && unitOf(it, env) == unit && it.exp == a.e && it.bpr == a.pr).firstOrNull;
      if (ex != null) {
        ex.qty = tidy(ex.qty + a.n);
        if (!bill.frozen.containsKey(lineKey(pid, unit, a.e, a.pr))) ex.price = linePrice;
        if (_tag != 0) (ex.lk ??= {})[_tag] = tidy((ex.lk![_tag] ?? 0) + a.n);
      } else {
        bill.items.add(BillLine(
          pid: pid,
          name: env.dispName(p, unit == 'part'),
          qty: a.n,
          price: bill.frozen[lineKey(pid, unit, a.e, a.pr)] ?? linePrice,
          unit: unit,
          partType: unit == 'part' ? subTypeOf(p) : '',
          exp: a.e,
          bpr: tidy(a.pr),
          lk: _tag != 0 ? {_tag: a.n} : null,
        ));
      }
    }
    if (r.added > 0) _offer(pid, r.added, unit, r);
    r.ok = r.added > 0 || r.blocked == 0;
    return r;
  }

  List<({Json p, int qty})> companionsOf(Json p) {
    final links = p['links'];
    final link = p['link'];
    final raw = links is List ? links : (link is Map && truthy(link['pid']) ? [link] : const []);
    final seen = <Object?>{};
    final out = <({Json p, int qty})>[];
    for (final x in raw) {
      if (x is! Map || !truthy(x['pid']) || x['pid'] is! num || seen.contains(x['pid'])) continue;
      final lp = env.product((x['pid'] as num).toInt());
      if (lp == null || truthy(lp['arch']) || lp['id'] == p['id']) continue;
      seen.add(x['pid']);
      out.add((p: lp, qty: max(1, parseIntJs(x['qty']) ?? 1)));
    }
    return out;
  }

  void _addLinked(Json lp, num n, int parent, AddResult? r) {
    _linking = true;
    _tag = parent;
    try {
      final unit = hasRetail(lp) && sellMode(lp) != 'packOnly' ? 'part' : sellDefUnit(lp);
      final res = add(intOf(lp['id']), unit, n);
      r?.linked.add((pid: intOf(lp['id']), result: res));
      (res.added > 0 ? r?.companions : r?.companionsFailed)?.add('${str(lp['name'])} ×${tidy(n)}');
    } finally {
      _linking = false;
      _tag = 0;
    }
  }

  /// linkpick.js lkOffer: companions are added directly, per piece sold.
  void _offer(int pid, num units, String unit, AddResult r) {
    if (_linking) return;
    final p = env.product(pid)!;
    final ls = companionsOf(p);
    if (ls.isEmpty) return;
    final pieces = max(1, jsRound(units == 0 ? 1 : units)) * (unit == 'part' || !hasRetail(p) ? 1 : btSc(p));
    for (final l in ls) {
      _addLinked(l.p, l.qty * pieces, pid, r);
    }
  }

  /// linkpick.js lkResync.
  void _resync(int pid, num qty, String unit) {
    final p = env.product(pid);
    if (p == null) return;
    final pieces = (unit == 'part' || !hasRetail(p) ? 1 : btSc(p)) * max<num>(1, qty);
    for (final l in companionsOf(p)) {
      final lpid = intOf(l.p['id']);
      final lines = bill.items.where((it) => it.pid == lpid && (it.lk?[pid] ?? 0) != 0).toList();
      if (lines.isEmpty) continue;
      final want = l.qty * pieces;
      final cur = lines.fold<num>(0, (s, it) => s + it.lk![pid]!);
      if (want < cur) {
        var ex = cur - want;
        for (var i = lines.length - 1; i >= 0 && ex > 0; i--) {
          final it = lines[i];
          final t = min<num>(ex, it.lk![pid]!);
          it.lk![pid] = tidy(it.lk![pid]! - t);
          it.qty = tidy(max<num>(0, it.qty - t));
          ex -= t;
          if (it.lk![pid]! <= 0) it.lk!.remove(pid);
          if (it.lk!.isEmpty) it.lk = null;
          if (it.qty <= 0) bill.items.remove(it);
        }
      } else if (want > cur) {
        _addLinked(l.p, want - cur, pid, null);
      }
    }
  }

  void _reduce(Group g, num by) {
    for (var i = g.lines.length - 1; i >= 0 && by > 0; i--) {
      final it = g.lines[i];
      final t = min<num>(it.qty, by);
      it.qty = tidy(it.qty - t);
      by -= t;
      if (it.qty <= 0) bill.items.remove(it);
    }
  }

  /// The − and + buttons.
  AddResult? step(int pid, String unit, int d) {
    final g = group(pid, unit);
    if (g == null) return null;
    if (d > 0) return add(pid, unit, d);
    if (g.qty > 1) _reduce(g, 1);
    return null;
  }

  AddResult? setQty(int pid, String unit, Object? value) {
    final g = group(pid, unit);
    if (g == null) return null;
    final t = max(1, parseIntJs(value) ?? 1);
    final tot = g.qty;
    if (t > tot) return add(pid, unit, tidy(t - tot));
    if (t < tot) _reduce(g, tot - t);
    return null;
  }

  /// pos.js posStockOpen, after saving: the item's lines are spread over its
  /// batches again, nearest first. Companions already on the bill stay.
  List<AddResult> reallocate(int pid) {
    final out = <AddResult>[];
    for (final g in groupsOf(bill, env).where((g) => g.pid == pid).toList()) {
      final total = g.qty, idx = max(0, bill.items.indexOf(g.lines.first));
      bill.items.removeWhere(g.lines.contains);
      final n0 = bill.items.length;
      final was = _linking;
      _linking = true;
      try {
        final r = add(pid, g.unit, total);
        out.add(r);
        if (r.added == 0) {
          bill.items.insertAll(min(idx, bill.items.length), g.lines);
        } else {
          final fresh = bill.items.sublist(n0);
          bill.items.removeRange(n0, bill.items.length);
          bill.items.insertAll(min(idx, bill.items.length), fresh);
        }
      } finally {
        _linking = was;
      }
    }
    return out;
  }

  /// linkpick.js lkRemoveFor: what [parent] added to its companions' lines.
  void _removeLinked(int parent) {
    for (final it in [...bill.items]) {
      final n = it.lk?[parent];
      if (n == null) continue;
      it.qty = tidy(max<num>(0, it.qty - n));
      it.lk!.remove(parent);
      if (it.lk!.isEmpty) it.lk = null;
      if (it.qty <= 0) bill.items.remove(it);
    }
  }

  /// pos.js posSwap: [alt] takes the item's place with the same count. Null:
  /// it could not be added, and the bill is as it was.
  AddResult? swap(int pid, String unit, int alt) {
    final g = group(pid, unit);
    if (g == null) return null;
    final idx = max(0, bill.items.indexOf(g.lines.first));
    final before = [...bill.items];
    final kept = [for (final it in bill.items) if (it.lk != null) (it: it, qty: it.qty, lk: Map.of(it.lk!))];
    bill.items.removeWhere(g.lines.contains);
    _removeLinked(pid);
    final n0 = bill.items.length;
    final r = add(alt, unit, g.qty);
    if (!r.ok || !bill.items.any((it) => it.pid == alt)) {
      bill.items
        ..clear()
        ..addAll(before);
      for (final k in kept) {
        k.it
          ..qty = k.qty
          ..lk = k.lk;
      }
      return null;
    }
    final fresh = bill.items.sublist(n0);
    bill.items.removeRange(n0, bill.items.length);
    bill.items.insertAll(min(idx, bill.items.length), fresh);
    return r;
  }

  /// sellpop.js spCommit when adding: the batch window's counts join the bill.
  num addRows(int pid, String unit, List<({String e, num pr, num n})> rows, num price) {
    final p = env.product(pid);
    if (p == null) return 0;
    num added = 0;
    for (final r in rows) {
      if (!(r.n > 0) || billExpired(r.e, env.today)) continue;
      final cost = r.pr > 0 ? (unit == 'part' ? btPartPrice(p, r.pr) : tidy(r.pr)) : price;
      final ex = bill.items.where((it) => it.pid == pid && unitOf(it, env) == unit && it.exp == r.e && it.bpr == r.pr).firstOrNull;
      added += r.n;
      if (ex != null) {
        ex.qty = tidy(ex.qty + r.n);
        if (!bill.frozen.containsKey(lineKey(pid, unit, r.e, r.pr))) ex.price = cost;
      } else {
        bill.items.add(BillLine(pid: pid, name: env.dispName(p, unit == 'part'), qty: tidy(r.n), price: bill.frozen[lineKey(pid, unit, r.e, r.pr)] ?? cost, unit: unit, partType: unit == 'part' ? subTypeOf(p) : '', exp: r.e, bpr: tidy(r.pr)));
      }
    }
    return tidy(added);
  }

  /// The companions of an item added through the batch window.
  AddResult offerLinked(int pid, num n, String unit) {
    final r = AddResult()..added = n..ok = true;
    if (n > 0) _offer(pid, n, unit, r);
    return r;
  }

  void remove(int pid, String unit) {
    final g = group(pid, unit);
    if (g != null) bill.items.removeWhere(g.lines.contains);
  }

  /// Pack/part switch: the item keeps its place on the bill.
  AddResult? setUnit(int pid, String from, String to) {
    final g = group(pid, from);
    final p = env.product(pid);
    if (g == null || p == null || from == to || sellLocked(p)) return null;
    final idx = max(0, bill.items.indexOf(g.lines.first));
    bill.items.removeWhere(g.lines.contains);
    final n0 = bill.items.length;
    final was = _linking;
    _linking = true;
    AddResult r;
    try {
      r = add(pid, to, 1);
    } finally {
      _linking = was;
    }
    if (!r.ok || r.added == 0) {
      bill.items.insertAll(min(idx, bill.items.length), g.lines);
    } else {
      final fresh = bill.items.sublist(n0);
      bill.items.removeRange(n0, bill.items.length);
      bill.items.insertAll(min(idx, bill.items.length), fresh);
      _resync(pid, 1, to);
    }
    return r;
  }

  /// Sellable batches of a group, nearest first, with what each still holds.
  List<({String e, num pr, int av})> batchesFor(Json p, String unit) {
    final sc = btSc(p);
    final list = [
      for (final b in saleSim(bill, env, p, unit, editing: true))
        if (!billExpired(b.e, env.today)) (e: b.e, pr: b.pr, av: unit == 'part' ? b.u : b.u ~/ sc)
    ].where((b) => b.av > 0).toList();
    return stableSorted(list, (a, b) {
      var c = (a.e.isNotEmpty ? 0 : 1) - (b.e.isNotEmpty ? 0 : 1);
      if (c != 0) return c;
      c = a.e.compareTo(b.e);
      return c != 0 ? c : oldPriceFirst(a.pr, b.pr);
    });
  }

  void _toBatch(BillLine o, Json p, String unit, ({String e, num pr, int av}) nx) {
    final hadPrice = o.bpr > 0;
    o.exp = nx.e;
    o.bpr = tidy(nx.pr);
    if (nx.pr > 0) {
      o.price = unit == 'part' ? btPartPrice(p, nx.pr) : tidy(nx.pr);
    } else if (hadPrice) {
      o.price = unit == 'part' ? subPriceOf(p) : tidy(floatOf(p['price']));
    }
    final kept = bill.frozen[lineKey(o.pid, unit, o.exp, o.bpr)];
    if (kept != null) o.price = kept;
  }

  /// The arrows next to a batch chip (pos2.js p2BatchStep). False: nothing left there.
  bool batchStep(int pid, String unit, int index, int d) {
    final g = group(pid, unit);
    final p = env.product(pid);
    if (g == null || p == null || index >= g.lines.length) return false;
    final it = g.lines[index];
    final bats = batchesFor(p, unit);
    final cur = bats.indexWhere((b) => b.e == it.exp && b.pr == it.bpr);
    if (cur < 0 || cur + d < 0 || cur + d >= bats.length) return false;
    final nx = bats[cur + d];
    final q = it.qty;
    final twin = g.lines.where((o) => o != it && o.exp == nx.e && o.bpr == nx.pr).firstOrNull;
    final cap = nx.av - (twin?.qty ?? 0);
    if (cap <= 0) return false;
    final take = min<num>(q, cap);
    if (take >= q) {
      _toBatch(it, p, unit, nx);
      if (twin != null) {
        it.qty = tidy(q + twin.qty);
        bill.items.remove(twin);
      }
    } else {
      it.qty = tidy(q - take);
      if (twin != null) {
        twin.qty = tidy(twin.qty + take);
      } else {
        final n = it.copy()..qty = tidy(take);
        _toBatch(n, p, unit, nx);
        bill.items.insert(bill.items.indexOf(it) + 1, n);
      }
    }
    return true;
  }

  /// Manual split (sellpop.js, edit mode): replace the lines of a group with
  /// the chosen batch counts.
  /// [price]: the one typed in the batch window, for lines whose batch has none.
  void split(int pid, String unit, List<({String e, num pr, num n})> rows, {num? price}) {
    final p = env.product(pid);
    if (p == null) return;
    final g = group(pid, unit);
    // another unit chosen in the window: its lines are added beside the first
    if (g == null && price == null) return;
    final base = price ?? g?.lines.where((l) => !(l.bpr > 0)).firstOrNull?.price ?? (unit == 'part' ? subPriceOf(p) : tidy(floatOf(p['price'])));
    final keep = rows.where((r) => r.n > 0 && !billExpired(r.e, env.today)).toList();
    if (keep.isEmpty) return;
    final idx = g == null ? bill.items.length : bill.items.indexOf(g.lines.first);
    if (g != null) bill.items.removeWhere(g.lines.contains);
    final fresh = <BillLine>[];
    for (final r in keep) {
      final cost = r.pr > 0 ? (unit == 'part' ? btPartPrice(p, r.pr) : tidy(r.pr)) : base;
      final kept = bill.frozen[lineKey(pid, unit, r.e, r.pr)];
      // a price of an issued invoice stays, unless another one was typed
      final sold = kept != null && (price == null || r.pr > 0 || price == (g?.lines.first.price)) ? kept : cost;
      final ex = fresh.where((l) => l.exp == r.e && l.bpr == r.pr).firstOrNull;
      if (ex != null) {
        ex.qty = tidy(ex.qty + r.n);
      } else {
        fresh.add(BillLine(pid: pid, name: env.dispName(p, unit == 'part'), qty: tidy(r.n), price: sold, unit: unit, partType: unit == 'part' ? subTypeOf(p) : '', exp: r.e, bpr: tidy(r.pr)));
      }
    }
    bill.items.insertAll(min(idx, bill.items.length), fresh);
  }

  // ---- discount (pos.js) ----
  num? _limit(Json p) {
    if (env.owner) {
      final ex = scExact(p);
      return ex == null ? null : (ex * 10).floor() / 10;
    }
    final d = p['dlim'];
    if (d == null || d == '') return null;
    final n = numberOf(d);
    return n.isNaN ? null : n;
  }

  ({int allow, bool unknown}) limits() {
    var allow = 0.0;
    var unknown = env.owner && bill.extra > 0;
    for (final it in bill.items) {
      final p = env.product(it.pid);
      final lim = p == null ? null : _limit(p);
      if (lim == null) {
        if (env.owner) unknown = true;
      } else {
        allow += it.qty * it.price * lim / 100;
      }
    }
    return (allow: allow.floor(), unknown: unknown);
  }

  double _costRaw() {
    var cost = bill.extra;
    for (final it in bill.items) {
      final p = env.product(it.pid);
      final lim = p == null ? null : (env.owner ? scExact(p) : _limit(p));
      final lt = it.qty * it.price;
      cost += lim == null ? lt : lt * (1 - lim / 100);
    }
    return cost;
  }

  static int stepFor(num s) => s >= 5000 ? 1000 : 250;

  int discForPct(num s, num pc) {
    if (!(pc > 0)) return 0;
    final st = stepFor(s);
    final cost = _costRaw();
    var net = jsRound(s * (1 - pc / 100) / st) * st;
    if (cost < s && net < cost) net = (cost / st - 1e-9).ceil() * st;
    return max(0, min(s.floor(), (s - net).floor()));
  }

  int discForMax(num s, num allow) {
    final st = stepFor(s);
    final net = ((s - allow) / st - 1e-9).ceil() * st;
    return max(0, min(allow.floor(), (s - net).floor()));
  }

  int discForCost(num s) => max(0, (s - (_costRaw() / 1000 - 1e-9).ceil() * 1000).floor());

  bool get costChip => env.owner || env.can('posCost');
  bool get discountShown => env.owner || env.can('scanDisc');

  void setDiscount(num v) => bill.discount = v != 0 ? jsStr(tidy(v)) : '';

  // ---- «تسوية السعر» (quickinv.js qiEligible, pos2.js p2RoundNow) ----
  List<int> roundEligible() => [
        for (var i = 0; i < bill.items.length; i++)
          if (_eligible(bill.items[i])) i
      ];

  bool _eligible(BillLine it) {
    final p = env.product(it.pid);
    if (p == null || it.qty == 0 || !const ['syndicate', 'percent', 'free'].contains(p['pricing'])) return false;
    if (truthy(p['noRound'])) return false;
    final x = 250 / it.qty;
    return x == x.truncateToDouble();
  }

  bool _roundAdd(num u) {
    final el = roundEligible();
    final nn = u / 250;
    if (el.isEmpty || nn != nn.truncateToDouble() || nn < 1) return false;
    final n = nn.toInt();
    final lines = [for (final i in el) bill.items[i]].where((l) => l.qty == l.qty.truncate() && l.qty >= 1 && l.qty <= n && l.price == l.price.truncate()).toList();
    List<({BillLine x, int k})>? best;
    final pick = <({BillLine x, int k})>[];
    void go(int idx, int left) {
      if (left == 0) {
        if (best == null || pick.length < best!.length) best = List.of(pick);
        return;
      }
      if (idx >= lines.length) return;
      final x = lines[idx];
      for (var k = left ~/ x.qty; k >= 0; k--) {
        if (k > 0) pick.add((x: x, k: k));
        go(idx + 1, left - k * x.qty.toInt());
        if (k > 0) pick.removeLast();
      }
    }

    go(0, n);
    if (best == null) return false;
    for (final r in best!) {
      r.x.price = tidy(r.x.price + 250 * r.k);
    }
    return true;
  }

  ({String discount, Map<BillLine, num> prices})? _undo;
  bool get roundActive => _undo != null && bill.items.isNotEmpty;

  /// One tap: settle the total, or undo it.
  void roundToggle() {
    if (roundActive) {
      final u = _undo!;
      _undo = null;
      for (final e in u.prices.entries) {
        if (bill.items.contains(e.key)) e.key.price = e.value;
      }
      bill.discount = u.discount;
      return;
    }
    _undo = null;
    if (roundEligible().isEmpty) return;
    final r = bill.total % 1000;
    if (r == 0) return;
    final d = r % 250, r2 = r - d;
    final snap = (discount: bill.discount, prices: {for (final it in bill.items) it: it.price});
    final added = r2 > 0 && _roundAdd(1000 - r2);
    if (d != 0) bill.discount = jsStr(tidy(floatOf(bill.discount) + d));
    if (!added && d == 0) return;
    _undo = snap;
  }

  // ---- payment (pos2.js p2CrSync); kept here so leaving the screen keeps it ----
  /// «بيع آجل» and «حاسبة الباقي» switches, «لم يُدفع شيء», and the two fields.
  bool credit = false, zero = false, calc = false;
  String paidNow = '', received = '';

  /// Why this sale is on credit: 'zero', 'paid', 'calc' or '' (paid in full).
  /// Money received below the total in the calculator is a credit sale even
  /// when «بيع آجل» is off.
  ({String src, num paid}) creditState() {
    final total = bill.total;
    if (credit && zero) return (src: 'zero', paid: 0);
    if (credit && paidNow.trim().isNotEmpty) {
      final v = parseFloatJs(paidNow);
      if (v >= 0 && v < total) return (src: 'paid', paid: tidy(v));
    }
    if (calc && received.trim().isNotEmpty) {
      final v = parseFloatJs(received);
      if (v >= 0 && v < total) return (src: 'calc', paid: tidy(v));
    }
    return (src: '', paid: 0);
  }

  /// «بيع آجل» is on but nothing says what was paid.
  bool get paymentMissing => credit && !zero && paidNow.trim().isEmpty && !(calc && received.trim().isNotEmpty);

  void clear() {
    credit = zero = calc = false;
    paidNow = received = '';
    bill.items.clear();
    bill.frozen.clear();
    bill.extra = 0;
    bill
      ..discount = ''
      ..paid = ''
      ..customer = ''
      ..doctor = ''
      ..notes = ''
      ..to = ''
      ..date = '';
    _undo = null;
  }

  /// Lines of an expired batch must never be issued.
  List<BillLine> expiredLines() => [for (final it in bill.items) if (it.exp.isNotEmpty && billExpired(it.exp, env.today)) it];
}

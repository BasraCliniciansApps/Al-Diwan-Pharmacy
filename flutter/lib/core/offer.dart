// A representative's offer weighed (expenses.js ndwOfEval): what is saved on
// what sells, less what expires, less the money tied up.
import 'dart:math' as math;

import 'estimate.dart';
import 'js.dart';
import 'sim.dart';
import 'stock.dart';

class Offer {
  String supplier = '', expiry = '';
  double qty = 0, price = 0, bonus = 0;
  int credit = 0;
}

typedef Take = ({double q, Plan plan, bool dead, double waste, double sold, double saving, double loss, double hold, double net, int paid});

class OfferResult {
  OfferResult(this.total, this.unit, this.usual, this.full, this.best, this.verdict, this.ok, this.hasDate);
  final double total, unit, usual;
  final Take full, best;

  /// 'take', 'less' or 'reject'; null without a price.
  final String? verdict;
  final bool ok, hasDate;
}

/// The price a pack usually costs: the cheapest last price, else the item's cost.
double usualPrice(Est r) {
  final priced = [for (final x in r.suppliers) if (x.cost > 0) x.cost]..sort();
  return priced.isNotEmpty ? priced.first : puNumOf(r.p['costPrice']);
}

double puNumOf(Object? v) => double.tryParse(jsStr(v)) ?? 0;

/// [capital]: what the money costs a month, in percent. [usual] 0: [usualPrice].
OfferResult? weighOffer(Est r, DemandModel model, Offer o, DateTime today, {double usual = 0, double capital = 2}) {
  final q0 = math.max(0.0, o.qty);
  if (!(q0 > 0)) return null;
  final b = math.max(0.0, o.bonus), q = math.max(1.0, (q0 * (1 + b / 100) + .5).floorToDouble());
  final unit = o.price > 0 ? o.price * q0 / q : 0.0, c0 = usual > 0 ? usual : usualPrice(r);
  final dated = o.expiry.isNotEmpty, ok = unit > 0 && c0 > 0;
  final days = dated ? expiryDaysOf('${o.expiry}-01', today) : null;
  var ahead = 0.0;
  if (dated) {
    final sc = hasRetail(r.p) ? subCountOf(r.p) : 1;
    for (final x in getBatches(r.p)) {
      final e = str(x['e']);
      if (e.isEmpty) continue;
      final d = expiryDaysOf(e, today);
      if (d != null && d > 0 && e.compareTo('${o.expiry}-31') <= 0) ahead += intOf(x['q']) + (sc > 1 ? intOf(x['l']) / sc : 0);
    }
  }
  final s0 = math.max(0.0, r.stock - r.ex.expired), id = intOf(r.p['id']);
  Take one(double qc) {
    final p = Plan(model: model, id: id, s0: s0, q: qc, expiryMonth: o.expiry, expiryDays: days, ahead: ahead);
    final dead = days != null && days <= 0;
    final waste = dead ? qc : (days != null && days > 0 ? p.meanWaste : 0.0), sold = math.max(0.0, qc - waste);
    final rate = model.mean, avg = rate > 0 ? math.min(3650.0, (s0 + sold / 2) / rate) : 3650.0, u = unit > 0 ? unit : c0;
    final saving = ok ? sold * (c0 - unit) : 0.0, loss = waste * u, hold = u * sold * capital / 100 / 30 * math.max(0.0, avg - math.max(0, o.credit));
    return (q: qc, plan: p, dead: dead, waste: waste, sold: sold, saving: saving, loss: loss, hold: hold, net: saving - loss - hold, paid: math.max(1, (qc / (1 + b / 100) + .5).floor()));
  }

  final full = one(q), cands = [full];
  if (dated && full.plan.safeQty > 0 && full.plan.safeQty < q) cands.add(one(full.plan.safeQty.toDouble()));
  if (q >= 4) cands.add(one((q / 2 + .5).floorToDouble()));
  final best = cands.reduce((a, x) => x.net > a.net ? x : a);
  final verdict = !ok ? null : (best.net <= 0 ? 'reject' : (best.q == q || full.net >= best.net * .95 ? 'take' : 'less'));
  return OfferResult(q, unit, c0, full, best, verdict, ok, dated);
}

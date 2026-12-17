/* M2 — selling bridge. Runs the web's own sale logic (invoice.js billTotals/billPlan/billSnapCosts, pos.js discount limits,
   data.js btPrepare) on the products set by __m1Set. No UI. Written for the desktop app; web files stay untouched. */
function __m2Item(pid, unit) {
  var p = products.find(function (x) { return String(x.id) === String(pid); });
  if (!p) return 'null';
  var part = unit === 'part' && hasRetail(p);
  return JSON.stringify({ pid: p.id, name: dispName(p, part), qty: 1, price: part ? subPriceOf(p) : (p.price || ''), unit: part ? 'part' : 'pack', partType: part ? subTypeOf(p) : '' });
}
function __m2DefUnit(pid) {
  var p = products.find(function (x) { return String(x.id) === String(pid); });
  return p ? sellDefUnit(p) : 'pack';
}
function __m2Eval(billJson) {
  bill = JSON.parse(billJson);
  var t = billTotals(), S = Math.floor(t.sub), lim = posLimits(), out = { totals: t, words: numberToArabicWords(t.total) };
  out.limits = { allow: lim.allow, unknown: lim.unknown, own: lim.own };
  out.chips = {};
  if (S > 0) {
    [5, 10, 15, 20].forEach(function (pc) { out.chips[pc] = posDiscForPct(S, pc); });
    out.maxSafe = posDiscForMax(S, lim.allow);
    out.step = posStepFor(S);
    try { out.costNet = posCostNet(); out.costDisc = posDiscForCost(S); } catch (e) { /* ignore */ }
  }
  var plan = billPlan();
  out.plan = plan.map(function (e) { return { pid: e.p.id, name: e.p.name, from: e.from, to: e.to, short: e.short, lines: e.lines }; });
  out.expired = bill.items.filter(function (it) { return it.exp && billExpired(it.exp); }).map(function (it) { return it.name; });
  return JSON.stringify(out);
}
/* Final step before writing: applies the plan to the in-memory products exactly as issueInvoice does, runs btPrepare
   (the batch map after the sale) and returns the invoice record + per-product stock deltas. */
function __m2Issue(billJson) {
  bill = JSON.parse(billJson);
  var plan = billPlan(), lines = [];
  billSnapCosts();
  var ents = plan.map(function (e) {
    e.p.qty = e.to.qty; e.p.loose = e.to.loose; e.p._badd = (e.p._badd || []).concat(e.hints);
    e.lines.forEach(function (l) { lines.push(l); });
    var ent = { p: e.p, dq: e.to.qty - e.from.qty, dl: e.to.loose - e.from.loose };
    btPrepare(ent);
    var bt = null;
    if (ent.btOut) { bt = {}; Object.keys(e.p.bt || {}).forEach(function (k) { var x = e.p.bt[k]; bt[k] = { q: x.q, l: x.l, d: x.d ? 1 : 0, pr: x.pr > 0 ? x.pr : 0 }; }); }
    var dts = ent.btOut ? getProductExpiryDates(e.p) : null;
    return { pid: e.p.id, dq: ent.dq, dl: ent.dl, tq: e.to.qty, tl: e.to.loose, short: e.short, bt: bt, expiryDates: dts, expiryDate: dts ? (dts[0] || '') : null };
  });
  bill.issued = true; bill.deducted = lines.length > 0; bill.deductedLines = lines;
  return JSON.stringify({ bill: bill, total: invTotalOf(bill), entries: ents, hasEntries: ents.length > 0 });
}
/* discount helpers exactly as the finish sheet uses them: kind = pct (v = percent) | max | cost */
function __m2Disc(billJson, kind, v) {
  bill = JSON.parse(billJson);
  var S = Math.floor(billTotals().sub);
  if (!(S > 0)) return '0';
  if (kind === 'pct') return String(posDiscForPct(S, +v));
  if (kind === 'max') return String(posDiscForMax(S, posLimits().allow));
  if (kind === 'cost') return String(posDiscForCost(S));
  return '0';
}

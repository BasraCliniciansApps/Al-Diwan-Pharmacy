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
/* receipt text exactly as rcHtml builds it (numbers, part labels, totals, amount in words). Layout/drawing is Dart. */
function __m2Receipt(billJson, metaJson) {
  bill = JSON.parse(billJson);
  var t = billTotals(), m = getInvMeta();
  if (metaJson) { try { var o = JSON.parse(metaJson); m = Object.assign({}, defaultInvMeta(), o); delete m.reg; } catch (e) { /* keep defaults */ } }
  var items = bill.items.map(function (it) {
    var q = parseFloat(it.qty) || 0, p = parseFloat(it.price) || 0, pl = billPartLbl(it);
    return { name: it.name || '', exp: it.exp || '', ql: fmtNum(q) + (it.unit === 'part' && pl ? ' ' + pl : ''), p: fmtNum(p), sum: fmtNum(q * p) };
  });
  var nItems = bill.items.reduce(function (s, it) { return s + (parseFloat(it.qty) || 0); }, 0);
  return JSON.stringify({
    no: bill.no || '', date: fmtDateDMY(bill.date), to: bill.to || '', customer: bill.customer || '', doctor: bill.doctor || '', notes: bill.notes || '', cancelled: !!bill.cancelled,
    items: items, count: fmtNum(bill.items.length) + ' (' + fmtNum(nItems) + ' قطعة)', sub: fmtNum(t.sub), disc: t.disc ? fmtNum(t.disc) : '', total: fmtNum(t.total),
    paid: t.paid === null ? '' : fmtNum(t.paid), rem: t.paid === null ? '' : fmtNum(t.rem || 0), words: (t.total > 0 && numberToArabicWords(t.total)) ? numberToArabicWords(t.total) : '',
    meta: { addr: m.addr || '', phone: m.phone || '', lic: m.lic || '', exp: m.exp, ret: m.ret || '', foot: m.foot || '' }
  });
}
/* Cancel: returns the deducted lines to stock exactly as cancelInvoiceRun does (same batch hints), then btPrepare for the batch map. */
function __m2Cancel(billJson) {
  bill = JSON.parse(billJson);
  var touched = new Map();
  (bill.deductedLines || []).forEach(function (l) {
    var p = products.find(function (x) { return x.id === l.pid; }); if (!p) return;
    if (!touched.has(p.id)) touched.set(p.id, { p: p, qty: parseInt(p.qty) || 0, loose: parseInt(p.loose) || 0 });
    if (l.unit === 'part' && hasRetail(p)) { var tot = totalParts(p) + l.n, sc = subCountOf(p); p.qty = Math.floor(tot / sc); p.loose = tot % sc; }
    else p.qty = (parseInt(p.qty) || 0) + l.n;
    if (l.exp !== undefined && !l.over && (p.bt || !getBatches(p).some(function (x) { return x.legacy; }))) p._badd = (p._badd || []).concat([{ e: l.exp, pr: l.pr, q: l.unit === 'part' ? 0 : l.n, l: l.unit === 'part' ? l.n : 0 }]);
  });
  var ents = [];
  touched.forEach(function (t) {
    var ent = { p: t.p, dq: (parseInt(t.p.qty) || 0) - t.qty, dl: (parseInt(t.p.loose) || 0) - t.loose };
    btPrepare(ent);
    var bt = null;
    if (ent.btOut) { bt = {}; Object.keys(t.p.bt || {}).forEach(function (k) { var x = t.p.bt[k]; bt[k] = { q: x.q, l: x.l, d: x.d ? 1 : 0, pr: x.pr > 0 ? x.pr : 0 }; }); }
    var dts = ent.btOut ? getProductExpiryDates(t.p) : null;
    ents.push({ pid: t.p.id, dq: ent.dq, dl: ent.dl, tq: t.p.qty, tl: t.p.loose, bt: bt, expiryDates: dts, expiryDate: dts ? (dts[0] || '') : null });
  });
  return JSON.stringify({ entries: ents });
}
/* Same body as qiEligible() in quickinv.js (kept verbatim): items whose price may be adjusted to reach a whole thousand. */
function __m2Eligible(billJson) {
  bill = JSON.parse(billJson);
  var out = [];
  bill.items.forEach(function (it, i) {
    var p = it.pid && products.find(function (x) { return x.id === it.pid; });
    var qty = parseFloat(it.qty) || 0;
    if (!p || !qty || !['syndicate', 'percent', 'free'].includes(p.pricing)) return;
    if (p.noRound) return;
    if (!Number.isInteger(250 / qty)) return;
    out.push(i);
  });
  return JSON.stringify(out);
}
/* Edit an issued invoice exactly as the web's save-edit does: give back what the old bill deducted (restoreDeducted), plan the new bill,
   keep old cost snapshots, and return the net per-product deltas + the updated record. */
function __m2Edit(oldJson, newJson) {
  var old = JSON.parse(oldJson), snaps = new Map();
  var snap = function (p) { if (!snaps.has(p.id)) snaps.set(p.id, { p: p, qty: parseInt(p.qty) || 0, loose: parseInt(p.loose) || 0 }); };
  bill = JSON.parse(newJson);
  var plan = [], lines = [], hadDeduct = !!old.deducted;
  if (hadDeduct) {
    restoreDeducted(old.deductedLines, snap);
    plan = billPlan();
    plan.forEach(function (e) { snap(e.p); });
    plan.forEach(function (e) { e.p.qty = e.to.qty; e.p.loose = e.to.loose; e.lines.forEach(function (l) { lines.push(l); }); e.p._badd = (e.p._badd || []).concat(e.hints); });
  }
  billSnapCosts(old.items);
  var ents = [];
  snaps.forEach(function (s) {
    var ent = { p: s.p, dq: (parseInt(s.p.qty) || 0) - s.qty, dl: (parseInt(s.p.loose) || 0) - s.loose };
    btPrepare(ent);
    var bt = null;
    if (ent.btOut) { bt = {}; Object.keys(s.p.bt || {}).forEach(function (k) { var x = s.p.bt[k]; bt[k] = { q: x.q, l: x.l, d: x.d ? 1 : 0, pr: x.pr > 0 ? x.pr : 0 }; }); }
    var dts = ent.btOut ? getProductExpiryDates(s.p) : null;
    ents.push({ pid: s.p.id, dq: ent.dq, dl: ent.dl, tq: s.p.qty, tl: s.p.loose, bt: bt, expiryDates: dts, expiryDate: dts ? (dts[0] || '') : null });
  });
  bill.deducted = lines.length > 0; bill.deductedLines = lines; bill.editing = false; bill.editedAt = new Date().toISOString();
  return JSON.stringify({ bill: bill, total: invTotalOf(bill), entries: ents, short: plan.filter(function (e) { return e.short; }).map(function (e) { return e.p.name; }) });
}

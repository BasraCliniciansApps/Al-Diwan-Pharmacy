/* M5a — expenses & profit (expenses.js) and customers (customers.js). The web's own functions run unchanged.
   Data is loaded once with __m11Data; reads return JSON; writes (exEdit/exDel/cuPay) run through the web code with the
   dialog answers supplied, and the documents the web would have saved are captured in `docs`. */
var __m11 = { on: false, d: {}, docs: [], form: null };
var __m11Ls = ['diwanExpenses', 'diwanExpCats', 'diwanYrCalc', 'diwanYrAdj', 'diwanMkCfg', 'diwanBillList'];
var __m11Cr0 = cloudReady; cloudReady = function () { return __m11.on ? true : __m11Cr0(); };
var __m11Fs0 = fsSet; fsSet = function (ref, data, opts) { if (!__m11.on) return __m11Fs0(ref, data, opts); __m11.docs.push({ op: 'set', coll: ref.coll, id: ref.id, data: JSON.parse(JSON.stringify(data)), gone: [] }); return Promise.resolve(); };
var __m11Save0 = saveInvoiceRecord; saveInvoiceRecord = function (b) { if (!__m11.on) return __m11Save0(b); __m11.docs.push({ op: 'pay', coll: 'pharmacy_invoices', id: b.id, data: JSON.parse(JSON.stringify({ paid: b.paid, payments: b.payments })) }); return Promise.resolve(); };
var __m11Fire0 = Swal.fire;
Swal.fire = function (o) {
  var f = __m11.on ? __m11.form : null; if (!f) return __m11Fire0.apply(this, arguments);
  var html = String((o && o.html) || ''), title = String((o && o.title) || '');
  if (f.kind === 'save' && html.indexOf('id="exD"') >= 0) { var v = o.preConfirm(); return Promise.resolve(v ? { isConfirmed: true, value: v } : { isConfirmed: false }); }
  if (f.kind === 'save' && title === 'اسم التصنيف الجديد') return Promise.resolve({ isConfirmed: true, value: f.newCat });
  if (f.kind === 'del') return Promise.resolve({ isConfirmed: true });
  if (f.kind === 'pay' && o.input === 'number') return Promise.resolve({ isConfirmed: true, value: f.amount });
  if (f.kind === 'pay') return Promise.resolve({ isConfirmed: true });
  return __m11Fire0.apply(this, arguments);
};
var __m11Res0 = __m4Result;
__m4Result = function () { var r = JSON.parse(__m11Res0()); if (__m11.on) { r.docs = __m11.docs; r.ls = __m11LsOut(); } return JSON.stringify(r); };
function __m11LsOut() { var o = {}; __m11Ls.forEach(function (k) { var v = localStorage.getItem(k); if (v != null && k !== 'diwanBillList' && k !== 'diwanExpenses') o[k] = v; }); return o; }

/* data = { expenses, bills, ledger, purchases, suppliers, role, perms, uname, uid } */
function __m11Data(json) {
  var d = JSON.parse(json);
  d.expenses = (d.expenses || []).filter(function (x) { return x && x.id; }).sort(function (a, b) { return String(b.date).localeCompare(String(a.date)) || String(b.ts || '').localeCompare(String(a.ts || '')); });
  __m11.d = d; return 'ok';
}
function __m11Setup(q) {
  var d = __m11.d;
  __m4Setup(JSON.stringify({ ledger: d.ledger || [], puAll: d.purchases || [], suppliers: d.suppliers || [] }));
  __m11.on = true; __m11.docs = []; __m11.form = null;
  Prog = { start: function () { return { ok: function () {}, fail: function () {}, tick: function () {}, set: function () {} }; } };
  userRole = d.role || 'owner'; userPerms = d.perms || {}; userName = d.uname || ''; currentUser = { uid: d.uid || 'u' };
  __m11Ls.forEach(function (k) { localStorage.removeItem(k); });
  var ls = (q && q.ls) || {}; Object.keys(ls).forEach(function (k) { localStorage.setItem(k, ls[k]); });
  billAll = d.bills || []; exAll = d.expenses || [];   // القراءة على البيانات نفسها؛ الكتابة على نسخة (__m11Op)
  exOpenFlag = false; cuOpenFlag = false;
}
function __m11Period(q) { exMode = q.mode || 'month'; exVal = q.val || ''; return exRange(); }
function __m11Text(s) { return String(s).replace(/<br\s*\/?>/g, '\n').replace(/<[^>]*>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&').trim(); }
/* the web's report HTML -> blocks: verdict, card, h, table, diag, hint. Texts stay exactly the web's. */
function __m11Blocks(html) {
  var out = [], m, T = __m11Text;
  var re = /<div class="hl-v hl-(\w)"><b>([\s\S]*?)<\/b><span>([\s\S]*?)<\/span><\/div>|<div class="hl-c hl-(\w)"><span>([\s\S]*?)<\/span><b>([\s\S]*?)<\/b><small>([\s\S]*?)<\/small><i>([\s\S]*?)<\/i><\/div>|<div class="cu-h">([\s\S]*?)<\/div>|<table[^>]*>([\s\S]*?)<\/table>|<div class="hl-d(?: hl-ok)?"><b>([\s\S]*?)<\/b><span>([\s\S]*?)<\/span><\/div>|<div class="bill-set-hint">([\s\S]*?)<\/div>|<div class="cu-none">([\s\S]*?)<\/div>/g;
  while ((m = re.exec(html))) {
    if (m[1] !== undefined) out.push({ t: 'verdict', c: m[1], title: T(m[2]), sub: T(m[3]) });
    else if (m[4] !== undefined) out.push({ t: 'card', c: m[4], k: T(m[5]), v: T(m[6]), s: T(m[7]), l: T(m[8]) });
    else if (m[9] !== undefined) out.push({ t: 'h', text: T(m[9]) });
    else if (m[10] !== undefined) {
      var head = [], rows = [], tr, trRe = /<tr([^>]*)>([\s\S]*?)<\/tr>/g;
      while ((tr = trRe.exec(m[10]))) {
        var cells = [], c, cRe = /<(td|th)[^>]*>([\s\S]*?)<\/\1>/g, isHead = false;
        while ((c = cRe.exec(tr[2]))) { cells.push(T(c[2])); if (c[1] === 'th') isHead = true; }
        if (isHead) head = cells; else rows.push({ c: cells, b: tr[1].indexOf('ex-b') >= 0 });
      }
      out.push({ t: 'table', head: head, rows: rows });
    }
    else if (m[11] !== undefined) out.push({ t: 'diag', title: T(m[11]), text: T(m[12]) });
    else if (m[13] !== undefined) out.push({ t: 'hint', text: T(m[13]) });
    else out.push({ t: 'hint', text: T(m[14]) });
  }
  return out;
}

/* ---------- reads ---------- */
function __m11Rep(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); var r = __m11Period(q), c = exCalc(r);
  return JSON.stringify({ label: r.label, val: exVal, n: c.n, sales: c.sales, cost: c.cost, gross: c.gross, expTot: c.expTot, loss: Math.round(c.loss), net: c.net, own: c.own, cover: c.cover, noCost: c.noCost, cats: c.cats,
    days: exMode === 'day' ? [] : c.days.map(function (x) { return [fmtDateDMY(x[0]), x[1].sales, x[1].profit, x[1].exp]; }),
    exps: c.exps.map(function (e) { return { id: e.id, cat: e.cat || '', date: e.date, dmy: fmtDateDMY(e.date), note: e.note || '', amount: e.amount, type: e.type || '' }; }), allCats: exCats() });
}
function __m11Health(qJson) { var q = JSON.parse(qJson); __m11Setup(q); var r = __m11Period(q); return JSON.stringify({ label: r.label, val: exVal, blocks: __m11Blocks(exHealthHtml(exCalc(r), r)) }); }
function __m11Mk(qJson) { var q = JSON.parse(qJson); __m11Setup(q); return JSON.stringify({ cfg: exMkCfg(), blocks: __m11Blocks(exMkHtml()) }); }
function __m11Yr(qJson) { var q = JSON.parse(qJson); __m11Setup(q); exYr = q.year || new Date().getFullYear(); var Y = exYrCalc(exYr); return JSON.stringify({ year: exYr, cfg: Y.cfg, autoM: Math.round(Y.am.m * 1000) / 10, blocks: __m11Blocks(exYrHtml()) }); }
function __m11Adj(qJson) { var q = JSON.parse(qJson); __m11Setup(q); exYr = q.year || new Date().getFullYear(); var Y = exAdjCalc(exYr); return JSON.stringify({ year: exYr, cfg: Y.cfg, autoMin: Math.round(Y.mg.min.m * 1000) / 10, autoFree: Math.round(Y.mg.free.m * 1000) / 10, blocks: __m11Blocks(exAdjHtml()) }); }
/* report settings (kept on this device, same keys as the web) */
function __m11Set(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); exRender = function () {};
  if (q.which === 'yr') exYrSet(q.k, q.v); else if (q.which === 'adj') exAdjSet(q.k, q.v); else exMkSet(q.k, q.v);
  return JSON.stringify(__m11LsOut());
}
function __m11CatOp(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); var cats = exCats();
  if (q.add) { var v = String(q.add).trim(); if (v && cats.indexOf(v) < 0) { cats.push(v); exCatsSave(cats); } }
  if (q.del) { var left = cats.filter(function (x) { return x !== q.del; }); exCatsSave(left.length ? left : EX_DEF_CATS.slice()); }
  return JSON.stringify({ cats: exCats(), used: q.check ? exAll.filter(function (e) { return !e.del && e.cat === q.check; }).length : 0, ls: __m11LsOut() });
}
/* dashboard: sdCalc plus the same derived lists sdHtml draws */
function __m11Dash(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); sdN = q.n || 30;
  var c = sdCalc(), A = c.cur, P = c.prev, days = [], i;
  for (i = 0; i < sdN; i++) { var d = sdAdd(c.today, -(sdN - 1 - i)); days.push([fmtDateDMY(d), (A.days.get(d) || { s: 0 }).s, (A.days.get(d) || { p: 0 }).p, (P.days.get(sdAdd(d, -sdN)) || { s: 0 }).s]); }
  var items = Array.from(A.items.values());
  var topProfit = items.filter(function (e) { return e.costed; }).sort(function (a, b) { return b.profit - a.profit; }).slice(0, 8);
  var low = items.filter(function (e) { return e.costed && e.costRev > 0 && e.profit / e.costRev < 0.1 && e.rev > 0; }).sort(function (a, b) { return a.profit / a.costRev - b.profit / b.costRev; }).slice(0, 6);
  var dead = products.filter(function (p) { return !p.arch && (parseInt(p.qty) || 0) > 0 && !A.sold.has(p.id); }).map(function (p) { return { p: p, v: (parseInt(p.qty) || 0) * (parseFloat(p.costPrice) || 0) }; }).filter(function (x) { return x.v > 0; }).sort(function (a, b) { return b.v - a.v; }).slice(0, 8);
  var nWd = new Array(7).fill(0); for (i = 0; i < sdN; i++) nWd[(new Date(sdAdd(c.today, -i) + 'T12:00:00').getDay() + 1) % 7]++;
  var avg = A.n ? A.sales / A.n : 0, avgP = P.n ? P.sales / P.n : 0;
  var dl = function (a, b) { return __m11Text(sdDelta(a, b)); };
  return JSON.stringify({ n: sdN, sales: A.sales, profit: A.costRev > 0 ? A.profit : null, margin: A.costRev > 0 ? Math.round(A.profit / A.costRev * 1000) / 10 : null, count: A.n, avg: Math.round(avg), noCost: A.noCost,
    dSales: dl(A.sales, P.sales), dProfit: A.costRev > 0 ? dl(A.profit, P.profit) : '', dCount: dl(A.n, P.n), dAvg: dl(avg, avgP),
    owed: A.owed, cash: Math.max(0, A.sales - A.owed), days: days, hours: A.hours, wd: A.wd.map(function (v, k) { return nWd[k] ? Math.round(v / nWd[k]) : 0; }), wdNames: SD_DAYS,
    emps: Array.from(A.emp.values()).sort(function (a, b) { return b.sales - a.sales; }).map(function (e) { return [e.name, e.sales, fmtNum(e.n) + ' فاتورة • متوسط ' + fmtNum(Math.round(e.sales / e.n))]; }),
    depts: Array.from(A.dept.values()).filter(function (x) { return x.rev > 0; }).sort(function (a, b) { return b.rev - a.rev; }).slice(0, 8).map(function (x) { return [x.name, Math.round(x.rev), (A.sales > 0 ? fmtNum(Math.round(x.rev / A.sales * 100)) + '% من المبيعات' : '') + (x.costRev > 0 ? ' • ربح ' + fmtNum(Math.round(x.profit)) : '')]; }),
    disc: A.disc > 0.5 ? [Math.round(A.disc), dl(A.disc, P.disc), Math.round(A.disc / A.gross * 1000) / 10, A.discN] : null,
    top: topProfit.map(function (e) { return [e.name, '× ' + fmtNum(Math.round(e.q * 10) / 10), Math.round(e.profit)]; }),
    low: low.map(function (e) { return [e.name, fmtNum(Math.round(e.profit / e.costRev * 1000) / 10) + '%', Math.round(e.profit)]; }),
    dead: dead.map(function (x) { return [dispName(x.p), 'المتوفر: ' + stockLabel(x.p), Math.round(x.v)]; }) });
}
/* customers */
function __m11Cus(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); var g = cuGroups(), owed = 0, cnt = 0; g.forEach(function (x) { if (x.owed > 0) { owed += x.owed; cnt++; } });
  var s = cuNorm(q.q).toLowerCase(), arr = Array.from(g.values()).filter(function (x) { return (q.all || x.owed > 0) && (!s || x.name.toLowerCase().indexOf(s) >= 0); });
  arr.sort(function (a, b) { return b.owed - a.owed || a.name.localeCompare(b.name, 'ar'); });
  return JSON.stringify({ owed: owed, count: cnt, rows: arr.map(function (x) { return { key: x.key, name: x.name, n: x.invs.length, last: fmtDateDMY(x.last), owed: x.owed }; }) });
}
function __m11CusOne(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); var g = cuGroups().get(q.key); if (!g) return 'null';
  var pays = []; g.invs.forEach(function (b) { (b.payments || []).forEach(function (p) { if (p) pays.push({ at: p.at || b.date, amount: Number(p.amount) || 0, no: b.no, by: p.by || '' }); }); });
  pays.sort(function (a, b) { return String(b.at).localeCompare(String(a.at)); });
  return JSON.stringify({ name: g.name, owed: g.owed, total: g.total, debts: g.invs.filter(function (b) { return invRemaining(b) > 0; }).map(function (b) { return b.id; }),
    invs: g.invs.slice().reverse().map(function (b) { return { id: b.id, no: b.no || '', date: fmtDateDMY(b.date), items: (b.items || []).length, total: invTotalOf(b), rem: invRemaining(b) }; }),
    pays: pays.map(function (p) { p.date = fmtDateDMY(p.at); return p; }),
    stmt: cuStmt(g).map(function (x) { return [fmtDateDMY(x.date), (x.kind === 'inv' ? 'فاتورة ' : 'دفعة ') + (x.no || ''), x.debit, x.credit, x.bal]; }) });
}
/* how a payment would be split, without saving */
function __m11CusPlan(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); var g = cuGroups().get(q.key); if (!g) return 'null';
  var amt = cuR2(Math.min(parseFloat(q.amount) || 0, g.owed)), left = amt, plan = [];
  g.invs.filter(function (b) { return invRemaining(b) > 0; }).forEach(function (b) { if (left <= 0.004) return; var take = cuR2(Math.min(left, invRemaining(b))); if (take > 0) { plan.push({ id: b.id, no: b.no || '', take: take }); left = cuR2(left - take); } });
  return JSON.stringify({ amount: amt, plan: plan });
}

/* ---------- writes ---------- */
function __m11Op(qJson) {
  var q = JSON.parse(qJson); __m11Setup(q); exRender = function () {}; cuDetailRender = function () {}; cuBadge = function () {};
  billAll = JSON.parse(JSON.stringify(billAll)); exAll = JSON.parse(JSON.stringify(exAll));
  if (q.kind === 'save') {
    var e = q.e; __m11.form = { kind: 'save', newCat: e.cat };
    var cats = exCats();
    __m4El('exD').value = e.date; __m4El('exC').value = cats.indexOf(e.cat) >= 0 ? e.cat : '__new'; __m4El('exT').value = e.type || ''; __m4El('exA').value = String(e.amount); __m4El('exN').value = e.note || '';
    return __m4Fin(exEdit(e.id || ''));
  }
  if (q.kind === 'del') { __m11.form = { kind: 'del' }; return __m4Fin(exDel(q.id)); }
  __m11.form = { kind: 'pay', amount: q.amount }; cuCur = q.key;
  return __m4Fin(cuPay());
}

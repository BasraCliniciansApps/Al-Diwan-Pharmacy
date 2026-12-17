/* M3 batch 2 — ledger bridge (returns to suppliers, payments/receipts, balances, monthly statement).
   Runs the web's own functions from ledger.js / ledger2.js unchanged. Only the I/O edges are replaced:
   document.getElementById (a plain object per element id), Swal (form dialogs answer from the DOM values the Dart form set),
   lgSave / puSaveRecord / saveProductsDelta (capture what the web would have written). No business rule lives here. */
var __m4 = { on: false, dom: {}, evs: [], asks: [], answers: {}, input: null, deny: false, form: true, val: '', done: false, err: '', warn: '' };
var __m4DocOrig = document;
document = new Proxy(__m4DocOrig, { get: function (t, k) { if (k === 'getElementById') return function (id) { return __m4.on ? __m4El(id) : t.getElementById(id); }; return t[k]; } });
function __m4El(id) {
  var e = __m4.dom[id];
  if (!e) e = __m4.dom[id] = { value: '', checked: false, innerHTML: '', textContent: '', placeholder: '', style: {}, dataset: {}, disabled: false, selectedIndex: 0, classList: { add: function () {}, remove: function () {}, toggle: function () {} }, querySelector: function () { return null; }, focus: function () {}, appendChild: function () {} };
  return e;
}
var __m4Fire = Swal.fire;
Swal.fire = function (o) {
  if (!__m4.on) return __m4Fire(o);
  o = o || {}; var t = String(o.title || '');
  if (o.preConfirm) {
    if (__m4.form === false) return Promise.resolve({ isConfirmed: false, isDenied: false });
    __m4.val = '';
    if (__m4.deny && o.showDenyButton) return Promise.resolve({ isConfirmed: false, isDenied: true });
    var v = o.preConfirm();
    if (v === false || v === undefined && __m4.val) return Promise.resolve({ isConfirmed: false, isDenied: false });
    return Promise.resolve({ isConfirmed: true, value: v });
  }
  if (o.showCancelButton) {
    __m4.asks.push({ title: t, text: String(o.text || '') });
    var a = !!__m4.answers[t];
    return Promise.resolve({ isConfirmed: a, value: o.input ? (__m4.input != null ? __m4.input : 1) : undefined });
  }
  if (o.icon === 'warning' || o.icon === 'error') __m4.warn = t;
  return Promise.resolve({ isConfirmed: true });
};
Swal.showValidationMessage = function (m) { __m4.val = String(m || ''); };
Swal.close = function () {};
lgSave = async function (ev) {
  ev.upd = new Date().toISOString();
  if (ev.del && !ev.delAt) { ev.delAt = ev.upd; ev.delBy = actorName(); } else if (!ev.del && ev.delAt) { delete ev.delAt; delete ev.delBy; }
  lgAll = lgAll.filter(function (x) { return x.id !== ev.id; }); lgAll.push(ev);
  __m4.evs.push(JSON.parse(JSON.stringify(ev)));
};
lgRenderRet = function () {}; lgPayRender = function () {}; puRefreshCurrent = function () {}; lgTabBadge = function () {}; lgrClose = function () {}; lgrRender = function () {}; renderPuMonth = function () {}; lgRenderBalances = function () {}; lgRenderCloseBar = function () {};
function __m4Setup(ctxJson) {
  __m3Reset();
  var c = JSON.parse(ctxJson || '{}');
  puAll = c.puAll || []; puSuppliers = c.suppliers || []; lgAll = c.ledger || [];
  __m4.on = true; __m4.dom = {}; __m4.evs = []; __m4.asks = []; __m4.answers = c.answers || {}; __m4.input = c.input != null ? c.input : null; __m4.deny = !!c.deny; __m4.form = c.form !== false; __m4.val = ''; __m4.done = false; __m4.err = ''; __m4.warn = '';
  __m3.answers = {}; __m3.input = null;
  try { localStorage.setItem(LG_LS.days, String(c.days > 0 ? c.days : 30)); } catch (e) { /* ignore */ }
  var d = c.dom || {};
  Object.keys(d).forEach(function (k) { var e = __m4El(k), v = d[k]; if (v && typeof v === 'object') { Object.keys(v).forEach(function (f) { if (f === 'dataset') e.dataset = v.dataset; else e[f] = v[f]; }); } else e.value = v; });
}
function __m4Result() {
  return JSON.stringify({ done: __m4.done, err: __m4.err, warn: __m4.warn, asks: __m4.asks, evs: __m4.evs, recs: __m3.recs, sup: __m3.sup, entries: __m3.entries, op: __m3.op || null });
}
function __m4Fin(p) { p.then(function () { __m4.done = true; }, function (e) { __m4.done = true; __m4.err = String(e && e.stack || e); }); return 'started'; }
/* save a new return: draft = { sup, date, listId, lines, reason, amount, note, cn, cnDate, mode, deduct, stmt, evId } */
function __m4Ret(draftJson, ctxJson) {
  __m4Setup(ctxJson);
  var d = JSON.parse(draftJson);
  lgr = { listId: d.listId || '', lines: d.lines || [], modeAuto: false, evId: d.evId, closed: false, refMonth: '' };
  var set = function (k, v) { __m4El(k).value = v == null ? '' : v; };
  set('lgrSup', d.sup); set('lgrDate', d.date); set('lgrList', d.listId || ''); set('lgrAmount', d.amount); set('lgrNote', d.note); set('lgrCn', d.cn); set('lgrCnDate', d.cnDate); set('lgrReason', d.reason); set('lgrMode', d.mode || 'net');
  __m4El('lgrDeduct').checked = !!d.deduct; __m4El('lgrStmt').checked = !!d.stmt;
  return __m4Fin(lgrSave_());
}
/* a new-return form helper: the lines of a purchase list (what is still returnable) */
function __m4Lines(listId, ctxJson) {
  __m4Setup(ctxJson);
  lgr = { listId: listId, lines: [], modeAuto: true };
  var r = puAll.find(function (x) { return x.id === listId; });
  if (r) lgrLoadListLines(r);
  return JSON.stringify(lgr.lines);
}
function __m4Auto(listId, date, ctxJson) {
  __m4Setup(ctxJson);
  lgr = { listId: listId, lines: [], modeAuto: true };
  __m4El('lgrDate').value = date; __m4El('lgrMode').value = 'net';
  lgrAutoMode();
  return JSON.stringify({ mode: __m4El('lgrMode').value, closed: !!lgr.closed, refMonth: lgr.refMonth });
}
/* an existing web function with args: lgSetCn(id), lgSetDeduct(id), lgEditRet(id), lgDelRet(id), lgToggleStmt(kind,id), lgToggleClose(m), lgPayForm(kind,ev), lgPayToggle(id), lgPayDel(id) */
function __m4Go(fn, argsJson, ctxJson) {
  __m4Setup(ctxJson);
  var a = JSON.parse(argsJson || '[]');
  return __m4Fin(window[fn].apply(null, a));
}
function __m4PayCalc(net, pct, ctxJson) {
  __m4Setup(ctxJson);
  __m4El('swPG').value = net; __m4El('swPP').value = pct; __m4El('swPD').value = ''; __m4El('swPN').textContent = '';
  lgPayCalc();
  return JSON.stringify({ disc: __m4El('swPD').value, gross: __m4El('swPN').textContent });
}
function __m4Stmt(ctxJson, qJson) {
  __m4Setup(ctxJson);
  var q = JSON.parse(qJson), from = q.from, to = q.to, sup = q.sup || '', group = !!q.group;
  __m4El('puOrd').value = q.ord || 'manual';
  var d = lgStmtData(from, to, sup, group), closed = Array.from(lgClosedSet());
  var rows = d.rows.map(function (x) {
    if (x.t === 'inv') return { t: 'inv', id: x.r.id, m: x.m, date: x.date, sup: x.sup, no: x.no, total: x.total, ret: x.ret, net: x.net, stmt: !!x.r.stmt, useEntry: !!x.r.useEntry, subs: x.subs.map(function (e) { return { id: e.id, reason: e.reason || '', cnNo: e.cnNo || '', amount: puNum(e.amount) }; }) };
    return { t: x.t, id: x.ev.id, m: x.m, date: x.date, sup: x.sup, no: x.no, total: 0, ret: x.ret, net: x.net, stmt: !!x.ev.stmt, label: lgRowLabel(x) };
  });
  var months = [], bySup = [];
  if (q.year) {
    for (var k = 1; k <= 12; k++) { var m = q.from.slice(0, 4) + '-' + lgPad(k), l = d.rows.filter(function (x) { return x.m === m; }), t = d.sumOf(l); months.push({ m: m, n: t.n, total: t.total, ret: t.ret, net: t.net, closed: closed.indexOf(m) >= 0 }); }
    var by = new Map(); d.rows.forEach(function (x) { var kk = puKey(x.sup); if (!by.has(kk)) by.set(kk, { name: x.sup, rows: [] }); by.get(kk).rows.push(x); });
    Array.from(by.values()).sort(function (a, b) { return d.sumOf(b.rows).net - d.sumOf(a.rows).net; }).forEach(function (g) { var t = d.sumOf(g.rows); bySup.push({ name: g.name, n: t.n, total: t.total, ret: t.ret, net: t.net }); });
  }
  var unrec = 0;
  if (!q.year) unrec = lgRets().filter(function (e) { return e.mode === 'unrec' && ((e.listId && (puAll.find(function (r) { return r.id === e.listId; }) ? puMonthOf(puAll.find(function (r) { return r.id === e.listId; })) : lgMonthOfDate(e.date)) === from) || (!e.listId && lgMonthOfDate(e.date) === from)); }).reduce(function (s, e) { return s + puNum(e.amount); }, 0);
  return JSON.stringify({ rows: rows, sum: d.sum, months: months, bySup: bySup, closed: closed, monthClosed: closed.indexOf(from) >= 0, unrec: unrec });
}
function __m4Rets(ctxJson, qJson) {
  __m4Setup(ctxJson);
  var q = JSON.parse(qJson), kind = q.kind;
  __m4El('lg' + kind + '-sup').value = q.sup || ''; __m4El('lg' + kind + '-q').value = q.q || '';
  __m4El('lgret-st').value = q.st || ''; __m4El('lgret-m').value = q.m || ''; __m4El('lgunrec-y').value = q.y || '';
  var arr = lgRetFiltered(kind), th = lgDays();
  var items = arr.map(function (e) { var st = lgStatus(e); return { e: e, status: st, age: lgDaysSince(e.date), late: st === 'pending' && lgDaysSince(e.date) > th }; });
  var total = arr.reduce(function (s, e) { return s + puNum(e.amount); }, 0);
  var pend = items.filter(function (x) { return x.status === 'pending'; }), late = pend.filter(function (x) { return x.late; });
  var open = arr.filter(function (e) { return !e.deductMonth; }), ded = arr.filter(function (e) { return e.deductMonth; });
  return JSON.stringify({ items: items, total: total, pending: pend.length, late: late.length, days: th, openAmt: open.reduce(function (s, e) { return s + puNum(e.amount); }, 0), dedAmt: ded.reduce(function (s, e) { return s + puNum(e.amount); }, 0), reasons: LG_REASONS });
}
function __m4Pay(ctxJson, qJson) {
  __m4Setup(ctxJson);
  var q = JSON.parse(qJson);
  lgPaySeg = q.seg === 'pay' ? 'pay' : 'recv';
  __m4El('lgpType').value = q.type || 'month'; __m4El('lgpYear').value = q.year || ''; __m4El('lgpMonth').value = q.month || ''; __m4El('lgpSup').value = q.sup || '';
  var r = lgPayFilter(), arr = r.arr;
  var out = { label: r.rg.label, items: arr };
  if (q.seg === 'pay') { var g = arr.reduce(function (s, e) { return s + puNum(e.gross); }, 0), dd = arr.reduce(function (s, e) { return s + puNum(e.disc); }, 0); out.gross = g; out.disc = dd; out.net = g - dd; }
  else out.total = arr.reduce(function (s, e) { return s + puNum(e.amount); }, 0);
  return JSON.stringify(out);
}
function __m4Bal(ctxJson) { __m4Setup(ctxJson); return JSON.stringify(lgBalances()); }
function __m4Names(ctxJson) { __m4Setup(ctxJson); return JSON.stringify(puSupplierNames()); }
/* the purchase bridge (_m3.js) shares Swal / document with this one: entering it switches the ledger-mode stubs off */
var __m3Start0 = __m3Start, __m3Go0 = __m3Go, __m3Calc0 = __m3Calc, __m3Cand0 = __m3Cand, __m3Rows0 = __m3Rows;
__m3Start = function (a, b) { __m4.on = false; return __m3Start0(a, b); };
__m3Go = function (a, b, c) { __m4.on = false; return __m3Go0(a, b, c); };
__m3Calc = function (a) { __m4.on = false; return __m3Calc0(a); };
__m3Cand = function (a) { __m4.on = false; return __m3Cand0(a); };
__m3Rows = function (a) { __m4.on = false; return __m3Rows0(a); };

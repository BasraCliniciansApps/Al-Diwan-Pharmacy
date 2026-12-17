/* M3 batch 3 — bonus register, bonus requests, bonus linking, unify, pharmacy transfers.
   Same approach as _m4.js: the web's own functions (ledger3.js, ledger5.js, blink.js, unify.js) run unchanged on the shared stubs;
   only a few write wrappers replicate the tail of web handlers that read the browser DOM directly (radio pickers). */
var __m5 = { calls: [], info: null };
var __m5Setup0 = __m4Setup;
__m4Setup = function (c) { __m5.calls = []; __m5.info = null; return __m5Setup0(c); };
var __m5SPD = saveProductsDelta;
saveProductsDelta = async function (entries, op) { var r = await __m5SPD(entries, op); __m5.calls.push({ entries: __m3.entries, op: __m3.op }); return r; };
var __m5Res0 = __m4Result;
__m4Result = function () { var r = JSON.parse(__m5Res0()); if (__m5.calls.length > 1) r.pre = __m5.calls.slice(0, -1); if (__m5.info) r.info = __m5.info; return JSON.stringify(r); };
lgRenderXfer = function () {}; lgRenderExp = function () {}; lgRenderBonus = function () {}; lgRenderBlink = function () {}; lgRenderUnify = function () {}; lgBreqRefresh = function () {}; lgxRender = function () {}; unBar = function () {};
function __m5Set(m) { Object.keys(m).forEach(function (k) { __m4El(k).value = m[k] == null ? '' : m[k]; }); }
/* bonus register: q = { type: month|year|all, month, year, sup } */
function __m5Bonus(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson);
  __m5Set({ lgbType: q.type || 'month', lgbMonth: q.month || '', lgbYear: q.year || '', lgbSup: q.sup || '' });
  var d = lgBonusRows(), rows = d.rows, t = function (k) { return rows.reduce(function (s, x) { return s + x[k]; }, 0); };
  var months = [];
  if (d.rg.year || d.rg.all) months = Array.from(new Set(rows.map(function (x) { return lgMonthOfDate(x.date); }))).sort().map(function (m) { var l = rows.filter(function (x) { return lgMonthOfDate(x.date) === m; }), s = function (k) { return l.reduce(function (a, x) { return a + x[k]; }, 0); }; return { m: m, n: s('qty'), cost: s('vCost'), sale: s('vSale') }; });
  return JSON.stringify({ label: d.rg.label, year: !!d.rg.year, all: !!d.rg.all, rows: rows, qty: t('qty'), cost: t('vCost'), sale: t('vSale'), months: months });
}
/* pharmacy transfers: q = { type, month, year, ph } */
function __m5Xfer(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson);
  __m5Set({ lgfType: q.type || 'month', lgfMonth: q.month || '', lgfYear: q.year || '', lgxfSel: q.ph || '' });
  var d = lgXferData();
  return JSON.stringify({ label: d.rg.label, ph: d.ph, out: d.out, inn: d.inn, recv: d.recv, paid: d.paid, bal: d.bal, all: d.all.map(function (e) { return Object.assign({}, e, { label: lgXLabel(e) }); }), pharmacies: lgPharmacies() });
}
/* new transfer: draft = { evId, pharmacy, dir, mode, date, note, stock, lines:[{pid,name,qty,cost,expiry,unit}] } */
function __m5Xsave(draftJson, ctxJson) {
  __m4Setup(ctxJson); var d = JSON.parse(draftJson);
  lgx = { kind: 'xfer', lines: d.lines || [], editId: '', evId: d.evId, busy: false };
  __m5Set({ lgxDate: d.date, lgxPh: d.pharmacy, lgxDir: d.dir, lgxMode: d.mode, lgxNote: d.note, lgxReason: '' });
  __m4El('lgxStock').checked = d.stock !== false;
  return __m4Fin(lgxSave_());
}
function __m5AddPharm(name, ctxJson) {
  __m4Setup(ctxJson);
  var n = String(name || '').trim();
  if (!n) return __m4Fin(Promise.resolve());
  return __m4Fin(lgSave({ id: lgId(), kind: 'pharm', name: n, createdTs: new Date().toISOString() }));
}
/* bonus-link register: q = { st: all|linked|unlinked, sup, q } */
function __m5Blink(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson), st = q.st || 'unlinked', sup = q.sup || '', qq = String(q.q || '').trim().toLowerCase();
  var all = blAll(), isDone = function (e) { return !!(e.linkRid || e.rep); }, unl = all.filter(function (e) { return !isDone(e); }).length;
  var rows = all.filter(function (e) { return (st === 'all' || (st === 'linked') === isDone(e)) && (!sup || puKey(e.supplier) === puKey(sup)) && (!qq || String(e.name).toLowerCase().indexOf(qq) >= 0); })
    .sort(function (a, b) { return String(a.date || '').localeCompare(String(b.date || '')) || String(a.name).localeCompare(String(b.name)); });
  return JSON.stringify({ rows: rows, total: all.length, unlinked: unl, reps: Array.from(new Set(lgAll.filter(function (x) { return (x.kind === 'bimp' || x.kind === 'breq') && x.rep; }).map(function (x) { return x.rep; }))) });
}
function __m5BlCands(id, ctxJson) {
  __m4Setup(ctxJson); var e = lgAll.find(function (x) { return x.id === id; }); if (!e) return '[]';
  return JSON.stringify(blCands(e).slice(0, 400).map(function (x) { return { id: x.r.id, no: x.r.no, supplier: x.r.supplier, date: x.r.date, same: !!x.same }; }));
}
/* link a bonus line to a purchase list (rid) or to a representative (rep) — the tail of web blLink */
function __m5BlSet(id, rid, rep, ctxJson) {
  __m4Setup(ctxJson);
  var e = lgAll.find(function (x) { return x.id === id; }); if (!e) { __m4.err = 'missing'; __m4.done = true; return 'started'; }
  if (rep) { e.rep = rep; e.linkRid = ''; e.linkNo = ''; e.linkSup = ''; }
  else { var rec = puAll.find(function (x) { return x.id === rid; }); if (!rec) { __m4.err = 'missing'; __m4.done = true; return 'started'; } e.rep = ''; e.linkRid = rec.id; e.linkNo = rec.no; e.linkSup = rec.supplier; }
  e.upd = new Date().toISOString();
  return __m4Fin(lgSave(e));
}
function __m5BlUnlink(id, ctxJson) {
  __m4Setup(ctxJson);
  var e = lgAll.find(function (x) { return x.id === id; }); if (!e) { __m4.err = 'missing'; __m4.done = true; return 'started'; }
  e.rep = ''; e.linkRid = ''; e.linkNo = ''; e.linkSup = ''; e.upd = new Date().toISOString();
  return __m4Fin(lgSave(e));
}
/* unify register: q = { st: all|todo|ok, q } */
function __m5UnRows(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson), st = q.st || 'todo', qq = String(q.q || '').trim().toLowerCase();
  var all = unRows(), pend = all.filter(function (g) { return g.state !== 'ok'; }).length;
  var rows = all.filter(function (g) { return (st === 'all' || (st === 'todo' ? g.state !== 'ok' : g.state === 'ok')) && (!qq || g.name.toLowerCase().indexOf(qq) >= 0 || String(g.company).toLowerCase().indexOf(qq) >= 0); });
  return JSON.stringify({ pending: pend, total: all.length, rows: rows.slice(0, q.limit || 200).map(function (g) { return { key: g.key, name: g.name, company: g.company, n: g.n, state: g.state, lastCost: g.lastCost, prod: g.prod ? g.prod.name : '', refs: g.refs.length }; }), shown: rows.length });
}
/* unify the selected rows onto an existing stock item (the web's "from stock" mode of unApply, same loop) */
function __m5UnApply(keysJson, pid, ctxJson) {
  __m4Setup(ctxJson);
  var keys = new Set(JSON.parse(keysJson)), sel = unRows().filter(function (g) { return keys.has(g.key); });
  var p = products.find(function (x) { return String(x.id) === String(pid); });
  if (!sel.length || !p) { __m4.err = 'missing'; __m4.done = true; return 'started'; }
  var names = new Set(sel.flatMap(function (g) { return Object.keys(g.names).map(unNorm); })), recs = new Map();
  var other = function (x) { return x != null && x !== '' && String(x) !== String(p.id) && products.some(function (y) { return String(y.id) === String(x); }); };
  var skipped = 0;
  sel.forEach(function (g) { g.refs.forEach(function (rr) { var rec = rr[0], i = rr[1], l = rec.items[i]; if (other(l.pid) && l.applied !== false) { skipped++; return; } l.name = p.name; l.pid = p.id; if (!l.company && p.brand) l.company = p.brand; l.uni = 1; recs.set(rec.id, rec); }); });
  var led = [];
  lgAll.forEach(function (e) {
    var ch = false;
    if (e.kind === 'ret') (e.items || []).forEach(function (it) { if (names.has(unNorm(it.name))) { if (e.stockOut && other(it.pid)) { skipped++; return; } it.name = p.name; it.pid = p.id; ch = true; } });
    else if (e.kind === 'bimp' && names.has(unNorm(e.name))) { e.name = p.name; e.pid = p.id; ch = true; }
    if (ch) { e.upd = new Date().toISOString(); led.push(e); }
  });
  __m3.recs = Array.from(recs.values()).map(function (r) { return JSON.parse(JSON.stringify(r)); });
  __m4.evs = led.map(function (e) { return JSON.parse(JSON.stringify(e)); });
  __m5.info = { skipped: skipped, nRecs: recs.size, nSel: sel.length, name: p.name };
  __m4.done = true; return 'started';
}

/* M3 batch 5b — follow-ups (promises / loans / missed requests). The web's own functions from followups.js run unchanged;
   only the I/O edges are replaced: Firestore (db/fsSet/fsWrite/cloudReady) capture the documents the web would have written
   (`docs`), stock moves are captured by the _m3 saveProductsDelta stub, Swal answers come from ctx.answers, local storage is seeded from Dart. */
var __m8 = { on: false, docs: [], deny: {}, old: {} };
if (typeof Prog === 'undefined') { Prog = { start: function () { return { ok: function () {}, fail: function () {} }; } }; }
var __m8Cr0 = cloudReady; cloudReady = function () { return __m8.on ? true : __m8Cr0(); };
var __m8Fs0 = fsSet; fsSet = function (ref, data, opts) { if (!__m8.on) return __m8Fs0(ref, data, opts); var d = JSON.parse(JSON.stringify(data)), o = __m8.old[ref.coll + '/' + ref.id], gone = [];
  if (o) Object.keys(o).forEach(function (k) { if (k !== '_su' && k !== '_u' && k !== 'sy' && !(k in d)) gone.push(k); });
  __m8.docs.push({ op: 'set', coll: ref.coll, id: ref.id, data: d, gone: gone }); return Promise.resolve(); };
var __m8Fw0 = fsWrite; fsWrite = function (p) { if (!__m8.on) return __m8Fw0(p); if (p && p.op === 'del') __m8.docs.push(p); return Promise.resolve(); };
db = { collection: function (c) { return { doc: function (id) { return { coll: c, id: id, delete: function () { return { op: 'del', coll: c, id: id }; } }; } }; } };
fuListRender = function () {}; fuListRows = function () {}; fuFormRender = function () {}; fmRefresh = function () {}; fuBadge = function () {};
var __m8Fire = Swal.fire;
Swal.fire = function (o) {
  if (__m8.on && o && o.showDenyButton && !o.preConfirm && __m8.deny[String(o.title || '')]) { __m4.asks.push({ title: String(o.title || ''), text: '' }); return Promise.resolve({ isConfirmed: false, isDenied: true }); }
  return __m8Fire(o);
};
var __m8Setup0 = __m4Setup;
__m4Setup = function (c) {
  __m8Setup0(c);
  var o = JSON.parse(c || '{}'); __m8.on = !!o.m8; if (!o.m8) return;
  __m8.docs = []; __m8.deny = o.denyAns || {}; __m8.old = {};
  (o.fu || []).forEach(function (x) { __m8.old['pharmacy_followups/' + x.id] = x; }); (o.fm || []).forEach(function (x) { __m8.old['pharmacy_missed/' + x.id] = x; });
  if (o.role) userRole = o.role; if (o.perms) userPerms = o.perms; if (o.uname != null) userName = o.uname;
  var lx = o.lsx || {};
  ['diwanFuDays', 'diwanMissedAlias', 'diwanMissedTrials', 'diwanFuDelQ', 'diwanFmDelQ'].forEach(function (k) { if (lx[k] != null) localStorage.setItem(k, lx[k]); else localStorage.removeItem(k); });
  var sy = function (x) { return Object.assign({}, x, { sy: 1 }); };
  localStorage.setItem('diwanFollowups', JSON.stringify((o.fu || []).map(sy))); localStorage.setItem('diwanMissed', JSON.stringify((o.fm || []).map(sy)));
  fuAll = (o.fu || []).map(function (x) { return Object.assign({}, x, { sy: 1 }); }); fmAll = (o.fm || []).map(function (x) { return Object.assign({}, x, { sy: 1 }); });
  fmPer = o.per != null ? o.per : 30; fuOpenFlag = false; _fmIdx = null; _fmIdxN = -1;
};
var __m8Res0 = __m4Result;
__m4Result = function () {
  var r = JSON.parse(__m8Res0());
  if (__m8.on) { r.docs = __m8.docs; var lx = {}; ['diwanFuDays', 'diwanMissedAlias', 'diwanMissedTrials', 'diwanFuDelQ', 'diwanFmDelQ'].forEach(function (k) { var v = localStorage.getItem(k); if (v != null) lx[k] = v; }); r.lsx = lx; }
  return JSON.stringify(r);
};
function __m8Rec(r) { return { id: r.id, type: r.type, status: r.status, open: fuIsOpen(r), late: !!fuOverdue(r), ago: fuAgo(fuSince(r)), since: fuSince(r), rec: r }; }
/* q = { tab: promise|loan, seg: open|late|done|all, q } */
function __m8Rows(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson);
  fuTab = q.tab || 'promise'; fuSeg = q.seg || 'open'; fuRepQ = q.q || '';
  return JSON.stringify({ rows: fuRows().map(__m8Rec), late: fuAll.filter(fuOverdue).length, days: fuDays(),
    pst: FU_PST, lst: FU_LST, nPromise: fuAll.filter(function (r) { return r.type === 'promise' && fuIsOpen(r); }).length, nLoan: fuAll.filter(function (r) { return r.type === 'loan' && fuIsOpen(r); }).length });
}
function __m8Reps(ctxJson) { __m4Setup(ctxJson); return JSON.stringify({ reps: fuReps(), names: fuRepNames() }); }
function __m8RepInfo(name, ctxJson) { __m4Setup(ctxJson); return JSON.stringify(fuRepInfo(name)); }
function __m8Grp(g) {
  var p = g.pid ? products.find(function (x) { return x.id === g.pid; }) : null;
  return { key: g.key, pid: g.pid, name: g.name, n: g.n, d: g.d, cust: g.cust.size, acc: g.acc, last: g.last, recent: g.recent, older: g.older, qty: g.qty, lost: g.lost, rx: g.rx, why: g.why, wk: g.wk, verdict: g.verdict,
    st: !p ? 'none' : (isInStock(p) ? 'in' : 'out'), wait: g.rows.filter(function (r) { return r.phone && r.status === 'open'; }).length, rows: g.rows.slice().sort(function (a, b) { return String(b.ts || b.date).localeCompare(String(a.ts || a.date)); }).slice(0, 15), allN: fmAll.filter(function (r) { return fmKey(r) === g.key; }).length };
}
/* q = { view: all|call|done|stats, per } */
function __m8Miss(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson), out = { alt: FM_ALT, why: FM_WHY };
  var nOpen = fmCalls('open').length; out.nOpen = nOpen;
  if (q.view === 'all') { var sv = fmPer; fmPer = 0; try { out.groups = fmGroups().map(__m8Grp); } finally { fmPer = sv; } }
  else if (q.view === 'call' || q.view === 'done') {
    out.calls = fmCalls(q.view === 'call' ? 'open' : 'done').map(function (r) { var p = fmProd(r), inS = !!(p && isInStock(p)); return { rec: r, inStock: inS, ago: fuAgo(r.date) }; });
  } else {
    var gs = fmGroups(); out.groups = gs.map(__m8Grp); out.tot = gs.reduce(function (a, g) { return a + g.n; }, 0); out.lost = gs.reduce(function (a, g) { return a + g.lost; }, 0);
    out.trials = fmTrials().map(function (t) { var s = fmTrialStat(t); return { id: t.id, name: t.name, start: t.start, days: s.days, sold: s.sold, need: s.need, v: s.v }; });
    var cand = gs.slice(0, 60), pairs = []; for (var i = 0; i < cand.length && pairs.length < 4; i++) for (var j = i + 1; j < cand.length && pairs.length < 4; j++) if (fmSim(cand[i].name, cand[j].name) >= 0.72) pairs.push([cand[i].key, cand[i].name, cand[j].key, cand[j].name]);
    out.pairs = pairs;
  }
  return JSON.stringify(out);
}
function __m8Go(fn, argsJson, ctxJson) { __m4Setup(ctxJson); var a = JSON.parse(argsJson || '[]'); return __m4Fin(Promise.resolve(window[fn].apply(null, a))); }
/* save a promise/loan form (new or edit): the web's fuSave0 with fuForm filled from the Dart form */
function __m8Save(draftJson, editId, ctxJson) {
  __m4Setup(ctxJson); var d = JSON.parse(draftJson), old = editId ? fuAll.find(function (x) { return x.id === editId; }) : null;
  fuForm = { d: d, dirty: true, editId: editId || null, old: old || undefined };
  return __m4Fin(fuSave0());
}
/* quick missed-request record: preConfirm + tail of the web's fmQuick (the dialog itself is DOM only) */
function __m8MissSave(draftJson, ctxJson) {
  __m4Setup(ctxJson); var v = JSON.parse(draftJson);
  return __m4Fin((async function () {
    var p = v.pid ? products.find(function (x) { return x.id === v.pid; }) : null, it = String(p ? dispName(p) : (v.item || '')).trim();
    if (!it) { __m4.warn = 'اكتب اسم المادة'; return; }
    var dt = String(v.date || todayLocalISO());
    if (!/^\d{4}-\d{2}-\d{2}$/.test(dt)) { __m4.warn = 'اختر تاريخ الطلب'; return; }
    if (dt > todayLocalISO()) { __m4.warn = 'لا يمكن أن يكون تاريخ الطلب في المستقبل'; return; }
    var id = p ? p.id : null, prod = id ? products.find(function (z) { return z.id === id; }) : null;
    var phone = String(v.phone || '').replace(/[^0-9+]/g, '');
    var rec = { id: fmId(), type: 'miss', pid: id, item: it, alt: v.alt || 'none', reason: v.why || (prod ? (isInStock(prod) ? '' : 'out') : 'never'), qty: Math.max(1, parseInt(v.qty) || 1), rx: !!v.rx, customer: String(v.cust || '').trim(), phone: phone, status: phone ? 'open' : '', date: dt, ts: new Date().toISOString(), by: (typeof userName !== 'undefined' && userName) || 'المدير' };
    await fmPut(rec);
  })());
}
var __m8AfterFn = fuAfterPurchase; fuAfterPurchase = undefined;   // _m3 keeps purchase flows pure

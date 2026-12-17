/* M3 — purchases bridge. Runs the web's own puSave0 (purchase.js) unchanged on the products set by __m1Set.
   Only the I/O edges are replaced (Swal, saveProductsDelta, puSaveRecord, ...): they capture what the web would have written,
   and the Dart side performs those writes. No business rule lives here. */
var __m3 = { recs: [], input: null, entries: [], rec: null, sup: null, warn: '', asks: [], answers: {}, dec: {}, done: false, ok: null, err: '' };
var Swal = { fire: function (o) {
  o = o || {};
  if (o.input) return Promise.resolve({ isConfirmed: __m3.input != null, value: __m3.input });
  if (o.showCancelButton) { var t = String(o.title || ''); if (t === 'مراجعة أسعار الوارد') return Promise.resolve({ isConfirmed: true }); __m3.asks.push({ title: t, text: String(o.text || '') }); return Promise.resolve({ isConfirmed: __m3.answers[t] === true }); }
  if (o.input) return Promise.resolve({ isConfirmed: __m3.input != null, value: __m3.input });
  if (o.icon === 'warning' || o.icon === 'error') __m3.warn = String(o.title || '');
  return Promise.resolve({ isConfirmed: true });
} };
function qkCfg() { return { prrev: true, form: true, dept: true, like: true }; }
writesAllowed = function () { return true; };
puReadFields = function () {};
puLoad = async function () { return puAll; };
renderAll = function () {}; docOnArrive = function () {}; logAction = function () {}; puInitNew = function () {}; puTab = function () {};
var fuAfterPurchase = undefined, ndAfterPurchase = undefined, ptOpenReturnFor = undefined;
puSaveRecord = async function (r) { puAll = puAll.filter(function (x) { return x.id !== r.id; }); puAll.unshift(r); __m3.rec = JSON.parse(JSON.stringify(r)); __m3.recs.push(__m3.rec); };
puSaveSupplierRec = async function (s) { puSuppliers = puSuppliers.filter(function (x) { return x.id !== s.id; }); puSuppliers.push(s); __m3.sup = JSON.parse(JSON.stringify(s)); };
var __m3OrigPR = puPriceReview;
puPriceReview = async function (items, gift, upd) {
  var dec = await __m3OrigPR(items, gift, upd);
  if (dec) Object.keys(__m3.dec).forEach(function (k) { var id = isNaN(+k) ? k : +k; if (dec.has(id)) dec.set(id, __m3.dec[k]); });
  return dec;
};
saveProductsDelta = async function (entries, op) {
  var F = { delete: function () { return '__DEL__'; } };
  entries = (entries || []).filter(Boolean);
  if ((userRole === 'owner' || can('stockEdit')) && entries.length <= 25) { var t = Date.now(); entries.forEach(function (e) { if (e && e.p) e.p.mt = t; }); }
  entries.forEach(function (e) { if (!e.pubOnly) btPrepare(e); });
  try { entries.forEach(function (e) { partNorm(e.p); subManualNorm(e.p); }); } catch (e) { /* ignore */ }
  var cpm = {}; (cloudPub || []).forEach(function (d) { cpm[String(d.id)] = d; });
  __m3.entries = entries.map(function (e) {
    var sp = splitProduct(e.p), base = cpm[String(e.p.id)], diff = base ? pubDiff(sp.pub, base, F) : null, pubSet = null, pubDel = [];
    if (!base) pubSet = JSON.parse(JSON.stringify(sp.pub));
    else if (diff) { pubSet = {}; diff.fields.forEach(function (k) { if (diff.data[k] === '__DEL__') pubDel.push(k); else pubSet[k] = JSON.parse(JSON.stringify(diff.data[k])); }); }
    var bt = null;
    if (e.btOut) { bt = {}; Object.keys(e.p.bt || {}).forEach(function (k) { var x = e.p.bt[k]; bt[k] = { q: x.q, l: x.l, d: x.d ? 1 : 0, pr: x.pr > 0 ? x.pr : 0 }; }); }
    var dts = getProductExpiryDates(e.p);
    return { pid: e.p.id, dq: e.dq || 0, dl: e.dl || 0, tq: parseInt(e.p.qty) || 0, tl: parseInt(e.p.loose) || 0, pubSet: pubSet, pubDel: pubDel, cost: sp.cost || null, stock: JSON.parse(JSON.stringify(sp.stock || {})),
      bt: bt, btOut: !!e.btOut, expChanged: !!e.expChanged, expiryDates: dts, expiryDate: dts[0] || '' };
  });
  __m3.op = { key: op && op.key, kind: op && op.kind, inv: op && op.inv, no: op && op.no };
  return true;
};
function __m3Reset() { __m3.recs = []; __m3.entries = []; __m3.rec = null; __m3.sup = null; __m3.warn = ''; __m3.asks = []; __m3.done = false; __m3.ok = null; __m3.err = ''; __m3.op = null; }
/* ctx: { puAll:[...], suppliers:[...], answers:{title:true}, dec:{pid:'keep'|'replace'} } */
function __m3Start(draftJson, ctxJson) {
  __m3Reset();
  var c = JSON.parse(ctxJson || '{}');
  puAll = c.puAll || []; puSuppliers = c.suppliers || []; lgAll = c.ledger || []; __m3.input = c.input != null ? c.input : null; __m3.answers = c.answers || {}; __m3.dec = c.dec || {};
  pu = JSON.parse(draftJson);
  puSave0().then(function () { __m3.done = true; }, function (e) { __m3.done = true; __m3.err = String(e && e.stack || e); });
  return 'started';
}
function __m3Result() {
  return JSON.stringify({ done: __m3.done, err: __m3.err, warn: __m3.warn, asks: __m3.asks, entries: __m3.entries, rec: __m3.rec, recs: __m3.recs, sup: __m3.sup, op: __m3.op || null });
}
/* an empty/new item exactly as puAddProduct builds it */
function __m3NewItem(pid, gift) {
  var p = products.find(function (x) { return String(x.id) === String(pid); });
  if (!p) return 'null';
  var it = gift ? { pid: p.id, name: dispName(p), qty: 0, bonus: 1, cost: '', expiry: '', batch: '', open: true, ropen: hasRetail(p) }
    : { pid: p.id, name: dispName(p), qty: 1, bonus: '', cost: p.costPrice || '', expiry: '', batch: '', open: true, ropen: hasRetail(p) };
  return JSON.stringify(it);
}
/* live numbers for the form (same helpers puRecalc uses) */
function __m3Calc(draftJson) {
  pu = JSON.parse(draftJson);
  var out = { total: puTotalOf(pu), net: puNetOf(pu), items: [] };
  out.rem = Math.max(out.net - puNum(pu.paid), 0);
  pu.items.forEach(function (it) {
    var p = products.find(function (x) { return x.id === it.pid; }), co = puEffCost(it), pr = puSellPrice(it, co);
    out.items.push({ line: puNum(it.qty) * puNum(it.cost), ecost: co, sell: pr, pm: puPM(it), mk: puMk(it), rc: p ? puRC(it) : '', rt: p ? puRT(it) : '', rp: p ? puRP(it) : '', cur: p ? (Number(p.price) || 0) : 0, hasRetail: p ? !!hasRetail(p) : false });
  });
  return JSON.stringify(out);
}
/* items whose price changes while old stock remains (what puPriceReview asks about) */
function __m3Cand(draftJson) {
  pu = JSON.parse(draftJson);
  var gift = !!pu.gift, res = [], seen = {};
  if (pu.updStock === false) return '[]';
  pu.items.filter(function (it) { return gift ? parseInt(it.bonus) > 0 : (parseInt(it.qty) > 0 || parseInt(it.bonus) > 0); }).forEach(function (it) {
    var p = products.find(function (x) { return x.id === it.pid; }); if (!p || setupSkip(p) || seen[p.id]) return;
    var oldP = Number(p.price) || 0, newP = puNewPriceOf(it, p, gift);
    if (!(oldP > 0) || !(newP > 0) || Math.round(oldP) === Math.round(newP)) return;
    if (!((parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0)) return;
    var arr = getBatches(p); if (!arr.length || arr.some(function (b) { return b.legacy; }) || !arr.some(function (b) { return !(b.pr > 0); })) return;
    seen[p.id] = 1; res.push({ pid: p.id, name: dispName(p), oldP: oldP, newP: newP, stock: btFmt({ q: parseInt(p.qty) || 0, l: parseInt(p.loose) || 0 }, p) });
  });
  return JSON.stringify(res);
}

function __m3Go(fn, arg, ctxJson) {
  __m3Reset();
  var c = JSON.parse(ctxJson || '{}');
  puAll = c.puAll || []; puSuppliers = c.suppliers || []; lgAll = c.ledger || []; __m3.answers = c.answers || {}; __m3.input = c.input != null ? c.input : null; __m3.dec = {};
  window[fn](arg).then(function () { __m3.done = true; }, function (e) { __m3.done = true; __m3.err = String(e && e.stack || e); });
  return 'started';
}
/* per-record totals exactly as the web lists use them (puTotalOf / puNetOf incl. linked returns / puRemaining) */
function __m3Rows(ctxJson) {
  var c = JSON.parse(ctxJson || '{}');
  puAll = c.puAll || []; lgAll = c.ledger || [];
  return JSON.stringify(puAll.map(function (r) { return { id: r.id, total: puTotalOf(r), net: puNetOf(r), rem: puRemaining(r), bonusOnly: !!puIsBonusOnly(r) }; }));
}

/* M3 batch 5a — shortages (needs.js) and purchase orders. The web keeps this state on the device only (localStorage);
   the desktop does the same: Dart seeds ctx.ls (a few keys) before each call and stores the returned keys afterwards.
   The web's own functions (ndList, ndFiltered, ndState/ndSave, ndQty, ndRemove, ndUnmine, ndKeep, ndAddPick, ndAddCustom,
   ndReceive, ndReopen, ndDelOrder, ndText, ndAfterPurchase, spoCfg...) run unchanged; only the order issue tail is replicated. */
var __m7Keys = ['diwanNeedState', 'diwanNeedOrders', 'diwanNeedNo', 'diwanNdCounted', 'diwanPoSmart'];
var __m7On = false, __m7Setup0 = __m4Setup;
__m4Setup = function (c) {
  __m7Setup0(c);
  var o = JSON.parse(c || '{}'), ls = o.ls || {}; __m7On = !!o.ls;
  __m7Keys.forEach(function (k) { if (ls[k] != null) localStorage.setItem(k, ls[k]); else localStorage.removeItem(k); });
  if (o.bills) { billAll = o.bills; spoLoadedKey = o.billsReady ? spoFromAll(spoCfg()) + '|' + todayLocalISO() : ''; } else { billAll = []; spoLoadedKey = ''; }
  ndSupC = null; ndSel = new Set(); ndRender = function () {}; ndBadge = function () {};
};
var __m7Res0 = __m4Result;
__m4Result = function () { var r = JSON.parse(__m7Res0()); if (__m7On) r.ls = __m7Ls(); return JSON.stringify(r); };
function __m7Ls() { var o = {}; __m7Keys.forEach(function (k) { var v = localStorage.getItem(k); if (v != null) o[k] = v; }); return o; }
function __m7Extras(p, i) {
  var t = [];
  if (i.onOrder > 0) t.push('قيد الطلب ' + fmtNum(i.onOrder));
  if (i.near > 0.5) t.push('قريب الانتهاء ' + fmtNum(Math.round(i.near)));
  if (i.req > 0) t.push('مطلوب ' + fmtNum(i.req) + ' مرة');
  if (!p.custom) {
    var lp = p.lastPurchase && parseFloat(p.lastPurchase.cost) > 0 ? parseFloat(p.lastPurchase.cost) : 0; if (lp) t.push('آخر كلفة ' + fmtNum(lp));
    if (!ndList.sp) ndList.sp = ndSupPrices(); var sp = ndList.sp.get(p.id), cur = ndSupOf(p);
    if (sp) { var e = Object.entries(sp).sort(function (a, b) { return a[1] - b[1]; }); if (e.length > 1 && e[0][0] !== cur && (!cur || !sp[cur] || e[0][1] < sp[cur] * 0.97)) t.push('الأرخص: ' + e[0][0]); }
  }
  return t;
}
/* q = { tab: list|mine|dead|orders, q, supF, noAlt } */
function __m7List(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson);
  ndTab = q.tab || 'list'; ndQ = q.q || ''; ndSupF = q.supF || ''; ndFlt = { noAlt: !!q.noAlt };
  var all = ndList(), c = spoCfg();
  var sups = Array.from(new Set(all.map(function (x) { return ndSupOf(x.p); }).filter(Boolean))).sort(function (a, b) { return a.localeCompare(b, 'ar'); });
  var noSup = all.some(function (x) { return !ndSupOf(x.p); });
  var orders = ndOrders(), openOrd = orders.filter(function (o) { return o.status !== 'received'; }).length;
  var out = { cfg: c, counted: ndCountedOnly(), low: lowStockThreshold, ready: !!ndList.ready, hid: ndList.hid, sups: sups, noSup: noSup,
    nAuto: all.filter(function (x) { return x.auto; }).length, nMine: all.filter(function (x) { return x.mine; }).length, nDead: ndList.dead.length, openOrd: openOrd, supNames: puSupplierNames(true) };
  if (ndTab === 'orders') {
    out.orders = orders.map(function (o) { return Object.assign({}, o, { statTxt: ndStatTxt(o), late: !!ndLate(o) }); });
  } else if (ndTab === 'dead') {
    out.rows = ndList.dead.map(function (x) { return { id: x.p.id, name: dispName(x.p), stock: stockLabel(x.p), dead: c.dead }; });
  } else {
    out.rows = ndFiltered().map(function (x) {
      var p = x.p, i = x.i, info = i.rate > 0 ? 'يُباع ' + Math.round(i.rate * 10) / 10 + ' علبة/يوم • يكفي ' + (i.left < 1 ? 'أقل من يوم' : Math.floor(i.left) + ' يوماً') : (x.out ? 'نافدة' : 'كمية قليلة');
      var alts = p.custom ? [] : ndAlts(p).slice(0, 2).map(function (a) { return { id: a.id, name: dispName(a), stock: stockLabel(a) }; });
      return { id: p.id, custom: !!p.custom, name: p.custom ? p.name : dispName(p), stock: p.custom ? '' : stockLabel(p), info: info, sup: p.custom ? '' : ndSupOf(p), qty: x.qty, out: !!x.out, manual: !!x.manual, mine: !!x.mine, auto: !!x.auto,
        extras: __m7Extras(p, i), alts: alts, brand: p.brand || '' };
    });
  }
  return JSON.stringify(out);
}
/* search products to add by hand */
function __m7Search(ctxJson, q) {
  __m4Setup(ctxJson); var n = normSearch(q || ''); if (!n) return '[]'; var toks = n.split(' ');
  return JSON.stringify(products.filter(function (p) { return !p.arch; }).map(function (p) { return [p, searchScore(p, n, toks)]; }).filter(function (x) { return x[1] > 0; })
    .sort(function (a, b) { return b[1] - a[1]; }).slice(0, 15).map(function (x) { return { id: x[0].id, name: dispName(x[0]), stock: stockLabel(x[0]) }; }));
}
/* state mutators via the web's own functions; ndSel is held by Dart */
function __m7Qty(id, v, ctxJson) { __m4Setup(ctxJson); ndQty(id, v); __m4.done = true; return 'started'; }
function __m7AddPick(id, ctxJson) { __m4Setup(ctxJson); ndAddPick(id); __m4.done = true; return 'started'; }
function __m7Counted(on, ctxJson) { __m4Setup(ctxJson); localStorage.setItem(ND_CNT, on ? '1' : '0'); __m4.done = true; return 'started'; }
function __m7Spo(k, v, ctxJson) { __m4Setup(ctxJson); var c = spoCfg(); c[k] = v; spoSave(c); __m4.done = true; return 'started'; }
function __m7SupSet(id, sup, ctxJson) { __m4Setup(ctxJson); var s = ndState(); if (sup) s.sup[id] = sup; else delete s.sup[id]; ndSave(s); __m4.done = true; return 'started'; }
/* issue orders: ids = selected product ids; sup/note = the dialog inputs. Tail of web ndIssue (groups by supplier). */
function __m7Issue(idsJson, sup, note, ctxJson) {
  __m4Setup(ctxJson);
  var ids = new Set(JSON.parse(idsJson)), items = ndList().filter(function (x) { return ids.has(x.p.id); });
  if (!items.length) { __m4.err = 'empty'; __m4.done = true; return 'started'; }
  var groups = new Map(); items.forEach(function (x) { var s = ndSupOf(x.p) || ''; if (!groups.has(s)) groups.set(s, []); groups.get(s).push(x); });
  var made = [];
  groups.forEach(function (arr, s) {
    var no = (parseInt(lsGet(ND_NO)) || 0) + 1; lsSet(ND_NO, String(no));
    var o = { id: 'nd' + Date.now().toString(36) + made.length, no: 'ط-' + String(no).padStart(4, '0'), date: todayLocalISO(), at: new Date().toISOString(), supplier: s || sup, note: note, status: 'sent',
      items: arr.map(function (x) { return { pid: x.p.id, name: x.p.custom ? x.p.name : dispName(x.p), brand: x.p.brand || '', qty: x.qty }; }) };
    made.push(o);
  });
  var all = ndOrders(); made.slice().reverse().forEach(function (o) { all.unshift(o); }); ndOrdersSave(all);
  var s = ndState(); items.forEach(function (x) { s.extra = s.extra.filter(function (e) { return e !== x.p.id; }); s.custom = s.custom.filter(function (e) { return e.id !== x.p.id; }); delete s.qty[x.p.id]; }); ndSave(s);
  __m5.info = { made: made.map(function (o) { return o.id; }) };
  __m4.done = true; return 'started';
}
function __m7Text(id, ctxJson) { __m4Setup(ctxJson); var o = ndOrders().find(function (x) { return x.id === id; }); return o ? ndText(o) : ''; }
function __m7Phone(sup, ctxJson) { __m4Setup(ctxJson); return ndSupPhone(sup); }
function __m7After(recJson, ctxJson) { __m4Setup(ctxJson); __m7AfterFn(JSON.parse(recJson)); __m4.done = true; return 'started'; }
/* run any (sync or async) web function by name */
function __m7Go(fn, argsJson, ctxJson) { __m4Setup(ctxJson); var a = JSON.parse(argsJson || '[]'); return __m4Fin(Promise.resolve(window[fn].apply(null, a))); }
/* typed-argument dispatcher for the __m7* entry points (ctx is appended as the last argument) */
function __m7D(fn, argsJson, ctxJson) { var a = JSON.parse(argsJson || '[]'); a.push(ctxJson); return window[fn].apply(null, a); }
/* _m3.js stubs ndAfterPurchase so purchase flows stay pure; keep the real one for __m7After only */
var __m7AfterFn = ndAfterPurchase; ndAfterPurchase = undefined;

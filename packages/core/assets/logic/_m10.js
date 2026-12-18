/* M4b — count lists (count.js) and barcode labels (labels.js). The web's own functions run unchanged; product writes are
   captured by the _m9 capture and the list document by cnPush/cnTouch below. Dart passes the freshest cloud copy of the lists. */
var __m10 = { on: false, doc: null, del: null, dirty: false };
function __m10On() { return __m10.on && __m4.on; }
var __m10Touch = cnTouch; cnTouch = function () { if (!__m10On()) return __m10Touch(); if (cnCur) { cnCur.upd = new Date().toISOString(); __m10.dirty = true; } };
var __m10Push = cnPush; cnPush = async function (list) { if (!__m10On()) return __m10Push(list); var l = list || cnCur; if (l) __m10.doc = l; };
cnStoreLocal = function () {};
cnListRender = function () {}; cnRefreshTotals = function () {}; cnRedraw = function () {}; cnPendRender = function () {}; cnIndexRender = function () {}; cnResults = function () {}; cnHubRender = function () {};
var __m10Gid = document.getElementById;
document.getElementById = function (id) { if (__m10On() && String(id).indexOf('cnr-') === 0) return null; return __m10Gid.call(document, id); };

var __m10Setup0 = __m4Setup;
__m4Setup = function (c) {
  __m10Setup0(c);
  var o = JSON.parse(c || '{}'); __m10.on = !!o.lists; if (!o.lists) return;
  __m10.doc = null; __m10.del = null; __m10.dirty = false;
  cnLists = o.lists; cnCur = o.lid ? cnLists.find(function (x) { return x.id === o.lid; }) || null : null;
  cnSel = new Set(); cnTarget = o.gid || ''; cnQueue = Promise.resolve();
};
var __m10Res0 = __m4Result;
__m4Result = function () {
  var r = JSON.parse(__m10Res0());
  if (__m10On()) { r.list = __m10.doc || (__m10.dirty ? cnCur : null); r.delList = __m10.del; }
  return JSON.stringify(r);
};

/* ---------- reads ---------- */
function __m10Lists(ctxJson) {
  __m4Setup(ctxJson);
  var ls = cnLists.slice().sort(function (a, b) { return String(b.date || '').localeCompare(String(a.date || '')) || String(b.createdTs || '').localeCompare(String(a.createdTs || '')); });
  return JSON.stringify(ls.map(function (l) { var s = cnStatus(l); return { id: l.id, name: l.name, date: l.date, groups: (l.groups || []).length, rows: (l.rows || []).length, total: s.total, counted: s.counted, cur: s.cur, parts: s.parts, prio: s.prio, apply: l.apply !== false }; }));
}
function __m10Norm() { cnCur.groups = cnCur.groups || []; cnCur.rows = cnCur.rows || []; cnWithMaps(function () { cnNormalize(cnCur); cnSyncParts(cnCur); }); }
function __m10Row(r, n) {
  var p = cnP(r.pid);
  return { id: r.id, pid: r.pid, gid: r.gid || '', unit: r.unit, n: n, cnt: r.cnt == null ? '' : String(r.cnt), price: r.price == null ? '' : String(r.price), total: cnRowTotal(r), sys: p ? cnSysOf(r) : null,
    name: p ? dispName(p, r.unit === 'part') : (r.nm || ('#' + r.pid)), unitLabel: p ? (r.unit === 'part' ? (subTypeOf(p) || 'جزء') : 'قطعة كاملة') : '', missing: !p, bc: p ? barcodesOf(p).length : 0, applied: !!r.applied };
}
function __m10View(ctxJson) {
  __m4Setup(ctxJson); if (!cnCur) return 'null';
  __m10Norm();
  var ord = new Map(), n = 0;
  cnCur.rows.forEach(function (r) { if (!ord.has(r.pid)) ord.set(r.pid, ++n); });
  var st = cnStatus(cnCur);
  return JSON.stringify({ id: cnCur.id, name: cnCur.name, date: cnCur.date, apply: cnCur.apply !== false, groups: cnCur.groups, trash: (cnCur.trash || []).length, status: st, rows: cnCur.rows.map(function (r) { return __m10Row(r, ord.get(r.pid)); }) });
}
/* print/CSV: sections of the chosen group with the web's valuation (mode cur|parts|prio) */
function __m10Sections(optJson, ctxJson) {
  __m4Setup(ctxJson); var o = JSON.parse(optJson); if (!cnCur) return 'null';
  __m10Norm();
  var grand = 0;
  var secs = cnSections(cnCur, o.g || 'all', o).map(function (s) {
    var ord = []; s.rows.forEach(function (r) { if (ord.indexOf(r.pid) < 0) ord.push(r.pid); });
    var rows = cnView(s.rows, o.mode || 'cur', o.blank).map(function (x) {
      var r = x.r, v = x.v, p = cnP(r.pid), u = v ? v.unit : r.unit, price = v ? v.price : cnNum(r.price);
      return [ord.indexOf(r.pid) + 1, dispName(p, u === 'part'), u === 'part' ? (subTypeOf(p) || 'جزء') : 'قطعة', v && !o.blank ? v.cnt : '', price, v && !o.blank ? v.total : ''];
    });
    var sum = o.blank ? '' : cnValSum(s.rows, o.mode || 'cur'); if (sum !== '') grand += sum;
    return { name: s.name, rows: rows, sum: sum };
  });
  return JSON.stringify({ name: cnCur.name, date: cnCur.date, sections: secs, total: o.blank ? '' : grand });
}
/* materials that are in no list */
function __m10Pending(qJson, ctxJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson); cnPendQ = q.q || ''; cnPendF = q.f || 'all';
  var base = cnPendItems(true), arr = cnPendF === 'cnt' ? base.filter(function (p) { return p.counted === true; }) : cnPendF === 'unc' ? base.filter(function (p) { return p.counted !== true; }) : base;   // = cnPendItems() بلا فرز ثانٍ
  return JSON.stringify({ all: base.length, counted: base.filter(function (p) { return p.counted === true; }).length, total: arr.length, rows: arr.slice(0, 100).map(function (p) { return { id: p.id, name: dispName(p), stock: stockLabel(p), counted: p.counted === true }; }) });
}

/* ---------- writes ---------- */
/* a = { kind, ... } ; the list is ctx.lid */
function __m10Op(aJson, ctxJson) {
  __m4Setup(ctxJson); var a = JSON.parse(aJson), run = Promise.resolve();
  if (a.kind === 'new') {   // same shape as cnNewList
    var l = { id: cnId(), name: a.name, date: a.date || todayLocalISO(), groups: [], rows: [], apply: true, createdTs: new Date().toISOString(), by: typeof actorName === 'function' ? actorName() : '' };
    cnLists.unshift(l); cnCur = l; cnTouch(); run = cnPush(l);
  } else if (!cnCur) throw new Error('no list');
  else {
    __m10Norm();
    if (a.kind === 'add') { cnSel = new Set(); cnTarget = a.gid || ''; cnAddProduct(a.pid); }
    else if (a.kind === 'cnt' || a.kind === 'price') { (a.kind === 'cnt' ? cnSetCnt : cnSetPrice)(a.row, a.value); cnCommit(a.row, a.kind); run = cnQueue; }
    else if (a.kind === 'delRow') run = cnDelRow(a.row);
    else if (a.kind === 'restore') run = cnRestoreRows();
    else if (a.kind === 'groupAdd') { var g = { id: cnId(), name: String(a.name).trim() }; cnCur.groups.push(g); cnTouch(); }
    else if (a.kind === 'groupRename') { var gr = cnCur.groups.find(function (x) { return x.id === a.gid; }); gr.name = String(a.name).trim(); cnTouch(); }
    else if (a.kind === 'groupDel') run = cnGroupDel(a.gid);
    else if (a.kind === 'move') { cnCur.rows.forEach(function (x) { if (x.pid === a.pid) x.gid = a.gid || ''; }); cnTouch(); }
    else if (a.kind === 'settings') { cnCur.name = a.name || cnCur.name; cnCur.date = a.date || cnCur.date; cnCur.apply = !!a.apply; cnTouch(); }
    else if (a.kind === 'delete') { __m10.del = cnCur.id; cnCur = null; }
    else throw new Error('unknown ' + a.kind);
  }
  return __m4Fin(Promise.resolve(run));
}
/* after a merge in the drug registry: re-point count lists to the surviving product (web cnRepoint) */
function __m10Repoint(from, to, ctxJson) {
  __m4Setup(ctxJson); var changed = [];
  var op = cnPush; cnPush = async function (l) { changed.push(l); };
  try { cnCur = null; cnRepoint(+from, +to); } finally { cnPush = op; }
  return JSON.stringify(changed);
}

/* ---------- labels ---------- */
function __m10LblMeta() { return JSON.stringify({ sheets: LBL_SHEETS.map(function (s) { return { n: s[0], cols: s[1], rows: s[2], w: s[3], h: s[4] }; }), def: LBL_DEF }); }
function __m10LblItems(idsJson, ctxJson) {
  __m4Setup(ctxJson); var ids = JSON.parse(idsJson);
  return JSON.stringify(lblItemsOf(ids.map(function (i) { return products.find(function (p) { return p.id === i; }); }).filter(Boolean)));
}
/* items need a barcode: the web's lblNextCode for each product without one */
function __m10LblGen(idsJson, ctxJson) {
  __m4Setup(ctxJson); var ids = JSON.parse(idsJson), list = [];
  ids.forEach(function (i) { var p = products.find(function (x) { return x.id === i; }); if (!p || barcodesOf(p).length) return; var code = lblNextCode(); if (!code) return; p.barcodes = [code]; p.barcode = code; list.push({ p: p, dq: 0, dl: 0 }); });
  return __m4Fin(list.length ? saveProductsDelta(list) : Promise.resolve());
}
/* page geometry and bar patterns */
function __m10LblLayout(cfgJson, itemsJson) {
  var c = Object.assign({}, LBL_DEF, JSON.parse(cfgJson)), items = JSON.parse(itemsJson), g = lblGeom(c);
  return JSON.stringify({ g: g, fs: Math.min(g.h > 60 ? 15 : 10, Math.max(4.5, g.h * 0.26)), items: items.map(function (it) { var b = it.bc ? lblBits(it.bc) : null; return Object.assign({}, it, { bits: b ? b.bits : '', quiet: b ? b.quiet : 0, priceText: parseFloat(it.price) > 0 ? fmtNum(it.price) + ' د.ع' : '' }); }) });
}

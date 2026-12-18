/* M4a — drug registry, product form, taxonomy. The web's own functions run unchanged (saveFormProduct, catArchiveOne,
   catAddCode, openCountDialog, catMerge, moveToTrash, renameDepartment, renameSubCategory, moveSubCategory, taxSeed ...).
   Only the I/O edges are replaced: saveProductsDelta / saveSingleProductToCloud / fsSet / db.batch capture what the web
   would have written; Dart performs the writes. */
var __m9 = { on: false, batches: [], input: {}, val: null, name: null };
if (typeof Prog === 'undefined') { var Prog = {}; }
var __m9H = function () { return { ok: function () {}, fail: function () {}, tick: function () {} }; };
if (!Prog.start) Prog.start = __m9H; if (!Prog.open) Prog.open = function () { return null; }; if (!Prog.end) Prog.end = function () {};
/* a purchase entry point (_m3) turns __m4.on off: our capture must step aside then */
function __m9On() { return __m9.on && __m4.on; }
var __m9c = function (x) { return JSON.parse(JSON.stringify(x)); };

/* --- products: each saveProductsDelta call = one batch {entries, op} --- */
var __m9Cap = saveProductsDelta;   // the _m3 capture
saveProductsDelta = async function (entries, op) {
  if (!__m9On()) return __m9Cap(entries, op);
  entries = (entries || []).filter(Boolean);
  if (!entries.length) return true;
  if ((!op || !op.key) && entries.some(function (e) { return e.dq || e.dl || e.mark || e.unmark; })) op = { key: 'c' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7), kind: (op && op.kind) || 'count' };
  entries.forEach(function (e) { if (e.mark) e.p.counted = true; if (e.unmark) e.p.counted = false; });
  await __m9Cap(entries, op);
  var out = __m3.entries.map(function (w, i) {
    var e = entries[i], set = {}, del = [];
    if (e.mark) set.counted = true;
    if (e.unmark) set.counted = false;
    if (e.set) Object.keys(e.set).forEach(function (k) { var v = e.set[k]; if (v === undefined || v === null) del.push(k); else set[k] = v; });
    w.stockSet = set; w.stockDel = del; w.isNew = false; w.priceFields = !!e.priceFields;
    if (e.pubOnly) { w.cost = null; w.stock = null; }
    return w;
  });
  __m9.batches.push({ entries: out, op: __m3.op && __m3.op.key ? __m3.op : null });
  return true;
};
var __m9Single = saveSingleProductToCloud;
saveSingleProductToCloud = async function (p) {
  if (!__m9On()) return __m9Single(p);
  try { partNorm(p); } catch (e) { /* ignore */ }
  var sp = splitProduct(p);
  __m9.batches.push({ entries: [{ pid: p.id, dq: 0, dl: 0, tq: parseInt(p.qty) || 0, tl: parseInt(p.loose) || 0, pubSet: __m9c(sp.pub), pubDel: [], cost: sp.cost ? __m9c(sp.cost) : null, stock: __m9c(sp.stock), bt: null, btOut: false, expChanged: false, stockSet: {}, stockDel: [], isNew: true }], op: null });
  return true;
};
var __m9Docs = function (d) { __m9.batches.push({ docs: [d] }); };
/* a real product deletion also leaves a tombstone (susync.js) so other devices drop it */
var __m9Tomb = function (d) { if (d.op === 'del' && d.coll === 'pharmacy_products') __m9Docs({ op: 'set', coll: 'pharmacy_tomb', id: d.id, data: { id: d.id, c: 'products', at: new Date().toISOString() }, gone: [] }); };
/* documents (trash, metadata, records, deletions) go through the same capture as the follow-ups bridge */
var __m9Fs = fsSet;
fsSet = function (ref, data, opts) {
  if (!__m9On()) return __m9Fs(ref, data, opts);
  var d = __m9c(data);
  if (ref.coll === 'pharmacy' && ref.id === 'metadata') { var k = {}; ['departments', 'subCategories', 'deptSubs', 'taxLegacy'].forEach(function (f) { if (d[f] !== undefined) k[f] = d[f]; }); d = k; }   // taxonomy fields only: never rewrite pricing/settings
  __m9Docs({ op: 'set', coll: ref.coll, id: ref.id, data: d, gone: [] }); return Promise.resolve();
};
var __m9Ready = cloudReady; cloudReady = function () { return __m9On() ? true : __m9Ready(); };
var __m9Db = db;
var __m9FakeDb = { collection: function (c) { return { doc: function (id) { return { coll: c, id: String(id) }; } }; },
  batch: function () { var ops = []; return { delete: function (r) { ops.push({ op: 'del', coll: r.coll, id: r.id }); }, set: function () {}, commit: function () { ops.forEach(function (d) { __m9Docs(d); __m9Tomb(d); }); return Promise.resolve(); } }; } };
var __m9Fc = typeof fsCommit === 'function' ? fsCommit : null;
fsCommit = function (b) { if (__m9On()) return b.commit(); return __m9Fc(b); };
pushToCloud = (function (orig) { return async function (only, strict) {
  if (!__m9On()) return orig(only, strict);
  await fsSet({ coll: 'pharmacy', id: 'metadata' }, { departments: departments, subCategories: subCategories, deptSubs: deptSubs, taxLegacy: taxLegacy });
}; })(pushToCloud);

/* --- dialogs --- */
askText = async function (title, label, value) { return __m9.name != null ? __m9.name : null; };
var __m9Sure = askSure; askSure = async function (t, x, b) { if (!__m9On()) return __m9Sure(t, x, b); if (__m4.answers[t]) return true; __m4.asks.push({ title: t, text: x }); return false; };
var __m9Fire = Swal.fire;
Swal.fire = function (o) {
  if (__m9On() && o) {
    var t = String(o.title || '');
    if (t === 'تعديل العدد') return Promise.resolve({ isConfirmed: true, value: __m9.val });
    if (o.input === 'select') return Promise.resolve({ isConfirmed: true, value: __m9.val });
  }
  return __m9Fire(o);
};
var __m9Noop = function () {};
renderCatalog = __m9Noop; renderManagerLists = __m9Noop; closeFormModal = __m9Noop; closeSheet = __m9Noop; openSheet = __m9Noop; setSyncText = __m9Noop; syncStockLocal = __m9Noop; logAction = __m9Noop;
var onProductSaved = __m9Noop, altFormApply = async function () {}, cnFormStatus = function () { return __m9.cnSt == null ? null : __m9.cnSt; };
if (typeof invDbLoad !== 'function') { var invDbLoad = async function () {}; }
saveInvoiceRecord = async function () {};   // bills are re-pointed through the alias table (lgAliasAdd)

var __m9Setup0 = __m4Setup;
__m4Setup = function (c) {
  __m9Setup0(c);
  var o = JSON.parse(c || '{}'); __m9.on = !!o.m9; if (!o.m9) { db = __m9Db; return; }
  __m9.batches = []; __m9.val = o.val === undefined ? null : o.val; __m9.name = o.name === undefined ? null : o.name;
  if (o.role) userRole = o.role; if (o.perms) userPerms = o.perms; if (o.uname != null) userName = o.uname;
  billAll = []; isFirebaseReady = true; currentUser = currentUser || { uid: 'desktop' };
  db = __m9FakeDb;
};
var __m9Res0 = __m4Result;
__m4Result = function () {
  var r = JSON.parse(__m9Res0());
  if (__m9On()) { r.batches = __m9.batches; r.tax = { departments: departments, subCategories: subCategories, deptSubs: deptSubs }; }
  return JSON.stringify(r);
};
var __m9Prod = function (id) { return products.find(function (x) { return x.id === id; }); };

/* ---------- reads ---------- */
/* q = { q, filters:[..], arch, limit } ; filter predicates are the ones of renderCatalog */
function __m9List(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson), rank = catRankMap(), qn = normSearch(q.q || ''), f = {};
  (q.filters || []).forEach(function (x) { f[x] = 1; });
  var act = products.filter(function (p) { return !p.arch; }), pool = f.arch ? products.filter(function (p) { return p.arch; }) : act;
  var sim = new Map(), pm = new Map();
  pool.forEach(function (p) { var k = typeof dhNormKey === 'function' ? dhNormKey(p.name) : ''; if (k.length >= 4) (pm.get(k) || pm.set(k, []).get(k)).push(p.id); });
  pm.forEach(function (ids) { if (ids.length > 1) ids.forEach(function (id) { sim.set(id, ids.length); }); });
  var priced = function (p) { return parseFloat(p.price) > 0; }, bc = function (p) { return barcodesOf(p).length > 0; };
  var pred = { nobc: function (p) { return !bc(p); }, bc: bc, npr: function (p) { return !priced(p); }, pr: priced, nocost: function (p) { return !(parseFloat(p.costPrice) > 0); },
    sim: function (p) { return sim.has(p.id); }, todo: function (p) { return !(priced(p) && bc(p)); }, inc: function (p) { return !!p.incomplete; } };
  var counts = { all: act.length, arch: products.length - act.length };
  Object.keys(pred).forEach(function (k) { if (k !== 'nocost' || userRole === 'owner') counts[k] = (k === 'sim' ? pool : act).filter(pred[k]).length; });
  var arr = pool.slice().sort(function (a, b) { return rank.get(a.id) - rank.get(b.id); });
  if (qn) { var toks = qn.split(' '); arr = arr.filter(function (p) { return searchScore(p, qn, toks) > 0; }); }
  Object.keys(pred).forEach(function (k) { if (f[k]) arr = arr.filter(pred[k]); });
  var lim = q.limit || 200;
  return JSON.stringify({ counts: counts, total: arr.length, rows: arr.slice(0, lim).map(function (p) { return { id: p.id, n: rank.get(p.id), name: dispName(p), qty: parseInt(p.qty) || 0, loose: parseInt(p.loose) || 0, stock: stockLabel(p), price: parseFloat(p.price) || 0, bc: barcodesOf(p), arch: !!p.arch, inc: !!p.incomplete, sim: sim.get(p.id) || 0, dept: p.department || '', cat: p.category || '', sub: hasRetail(p) ? subCountOf(p) : 0, subType: hasRetail(p) ? (subTypeOf(p) || 'جزء') : '' }; }) });
}
/* everything the product form needs */
function __m9Form(pid) {
  var p = +pid ? __m9Prod(+pid) : null;
  return JSON.stringify({ p: p || null, departments: departments, subCategories: subCategories, deptSubs: deptSubs, subTypes: subTypes,
    forms: FORMS.map(function (x) { return { id: x.id, t: x.txt, oth: !!x.oth }; }), barcodes: p ? barcodesOf(p) : [],
    batches: p ? getBatches(p).reduce(function (a, b) { if (b.legacy) b.legacy.forEach(function (d) { a.push({ e: d, q: 0, l: 0 }); }); else a.push({ e: b.e, q: b.q, l: b.l, pr: b.pr || 0 }); return a; }, []) : [] });
}
/* live price preview for syndicate / percent + part price */
function __m9Price(mode, cost, markup, sc, price) {
  cost = +cost || 0; markup = +markup; sc = +sc || 0; price = +price || 0;
  var out = { price: null, hint: '', subPrice: 0 };
  if (mode === 'syndicate') { if (cost > 0) { var r = syndCalc(cost); if (r) { out.price = r.price; out.hint = 'سعر المذخر ' + fmtNum(cost) + ' ≈ $' + r.usd.toFixed(2) + ' ← نسبة ' + r.pct + '% ← ' + fmtNum(r.price) + ' د.ع · ' + syndBookText() + ' · الصرف ' + fmtNum(pricingCfg.rate); } } else out.hint = 'أدخل سعر الشراء (سعر المذخر) ليُحسب السعر تلقائياً.'; }
  if (mode === 'percent' && cost > 0 && markup >= 0) out.price = markupCalc(cost, markup);
  var pr = out.price != null ? out.price : price;
  if (sc > 1 && pr > 0) out.subPrice = subPriceCalc(pr, sc);
  return JSON.stringify(out);
}
function __m9Part(meta, sc) { return String(partSizeCalc(meta, +sc) || ''); }
function __m9ByBarcode(code) { var p = findByBarcode(cleanBarcode(code)); return JSON.stringify(p ? { id: p.id, name: p.name } : null); }

/* ---------- writes ---------- */
/* d = { id|0, name, brand, activeIngredient, department, category, extraDepartments, extraCategories, form, formOther, details, meta, keywords,
         qty, loose, minQty, pricing, costPrice, price, markupPct, subCount, subType, subPrice, sellPri, batches:[{e,q,l,pr}], barcodes, img } */
function __m9Save(draftJson, ctxJson) {
  __m4Setup(ctxJson); var d = JSON.parse(draftJson), old = d.id ? __m9Prod(d.id) : null;
  __m9.cnSt = d.cnStatus == null ? null : !!d.cnStatus;
  var set = function (id, v) { var e = __m4El(id); e.value = v == null ? '' : String(v); return e; };
  set('editId', old ? old.id : ''); set('fName', d.name); set('fBrand', d.brand); set('fActive', d.activeIngredient); set('fDepartment', d.department); set('fCategory', d.category);
  if (d.form === 'other') { set('fForm', d.formOther ? 'cf:' + d.formOther : 'other'); } else set('fForm', d.form);
  set('fFormOther', d.formOther); set('fDetails', d.details); set('fMeta', d.meta); set('fKeywords', d.keywords); set('fImg', d.img || '');
  set('fQty', d.qty); set('fLoose', d.loose); set('fMinQty', d.minQty); set('fPrice', d.price); set('fCost', d.costPrice); set('fPriceMode', d.pricing || 'manual'); set('fMarkup', d.markupPct);
  set('fSubCount', d.subCount); set('fSubType', d.subType); set('fSellPri', d.sellPri || 'pack'); set('fBarcode', '');
  var sp = set('fSubPrice', d.subPrice || ''); sp.dataset = sp.dataset || {}; if (old && old.subManual) sp.dataset.manual = '1'; else delete sp.dataset.manual;
  if (d.pricing === 'syndicate') { var r = syndCalc(parseFloat(d.costPrice) || 0); if (r) set('fPrice', r.price); }
  formBarcodes = (d.barcodes || []).slice();
  formBt = (d.batches || []).map(function (b) { var x = { e: b.e || '', q: b.q || 0, l: b.l || 0 }; if (b.pr > 0) x.pr = b.pr; return x; });
  if (typeof lkForm !== 'undefined') lkForm = old ? (old.links || (old.link ? [old.link] : [])).slice() : [];
  getExtraSelection = function (kind) { return (kind === 'dept' ? d.extraDepartments : d.extraCategories) || []; };
  if (typeof lkFormRead !== 'function') { lkFormRead = function () { return old && (old.link || old.links) ? { link: old.link || null, links: old.links || [] } : {}; }; }
  return __m4Fin(saveFormProduct());
}
function __m9Del(id) { var p = __m9Prod(id); products = products.filter(function (x) { return x.id !== id; }); return moveToTrash(p).then(function () {
  ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost'].forEach(function (c) { var d = { op: 'del', coll: c, id: String(id) }; __m9Docs(d); __m9Tomb(d); }); }); }
/* a = { kind: arch|unarch|addcode|clearcode|qty|delete|merge|bulkArch|bulkUnarch, id, ids, code, dst, val } */
function __m9Act(aJson, ctxJson) {
  __m4Setup(ctxJson); var a = JSON.parse(aJson), p = a.id ? __m9Prod(a.id) : null, run;
  if (a.kind === 'arch' || a.kind === 'unarch') run = catArchiveOne(a.id, a.kind === 'arch');
  else if (a.kind === 'addcode') run = catAddCode(p, a.code);
  else if (a.kind === 'clearcode') { p.barcodes = []; p.barcode = ''; run = saveProductsDelta([{ p: p, dq: 0, dl: 0 }]); }
  else if (a.kind === 'qty') run = openCountDialog(a.id);
  else if (a.kind === 'delete') run = __m9Del(a.id);
  else if (a.kind === 'merge') run = catMerge(p, __m9Prod(a.dst), true);
  else if (a.kind === 'bulkArch' || a.kind === 'bulkUnarch') { catSel.clear(); (a.ids || []).forEach(function (i) { catSel.add(i); }); run = catBulkArchive(a.kind === 'bulkArch'); }
  else throw new Error('unknown ' + a.kind);
  return __m4Fin(Promise.resolve(run));
}
/* a = { kind: addDept|addCat|renameDept|renameCat|moveCat|seed, name, index, dept } */
function __m9Tax(aJson, ctxJson) {
  __m4Setup(ctxJson); var a = JSON.parse(aJson), run;
  if (a.kind === 'addDept') { __m4El('newDeptInput').value = a.name; run = addDepartment(); }
  else if (a.kind === 'addCat') { __m4El('newSubCatInput').value = a.name; __m4El('newSubCatDept').value = a.dept || ''; run = addSubCategory(); }
  else if (a.kind === 'renameDept') run = renameDepartment(departments.indexOf(a.old));
  else if (a.kind === 'renameCat') run = renameSubCategory(subCategories.indexOf(a.old));
  else if (a.kind === 'moveCat') { __m9.val = a.dept || ''; run = moveSubCategory(subCategories.indexOf(a.old)); }
  else if (a.kind === 'seed') run = taxSeed();
  else throw new Error('unknown ' + a.kind);
  return __m4Fin(Promise.resolve(run));
}

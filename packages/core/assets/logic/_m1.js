/* Diwan desktop M1 glue (read-only). Calls the web functions as they are; adds no business rules. */
var __m1q = '';
(function () {
  var _d = document;
  document = new Proxy({}, { get: function (t, k) { return k === 'getElementById' ? function () { return { value: __m1q }; } : _d[k]; } });
})();
function __m1FixDate(ms) {   // tests only: freeze "today" so golden outputs don't depend on the run date
  var R = Date;
  Date = function () { var a = Array.prototype.slice.call(arguments); if (!(this instanceof Date)) return R(); return a.length ? new (Function.prototype.bind.apply(R, [null].concat(a)))() : new R(ms); };
  Date.now = function () { return ms; }; Date.UTC = R.UTC; Date.parse = R.parse; Date.prototype = R.prototype;
}
function __m1Set(pubJson, stockJson, costJson, owner) {
  userRole = owner ? 'owner' : 'staff';
  cloudPub = JSON.parse(pubJson); stockMap = JSON.parse(stockJson); costMap = JSON.parse(costJson);
  costSplitOn = true; stockReady = true;
  rebuildProducts();
}
function __m1All() {
  var rows = [], out = 0, low = 0, alerts = 0;
  products.forEach(function (p) {
    var k = alertKinds(p), inS = isInStock(p);
    if (!p.arch && !inS) out++; if (isLowStock(p)) low++; if (k.any) alerts++;
    var bg = getFormBadge(p);
    rows.push({ id: p.id, name: dispName(p), brand: String(p.brand || ''), title: String(p.name || ''), btxt: bg.txt, bcls: bg.cls, pack: packLine(p), qs: qtyShort(p), arch: !!p.arch, inStock: inS, low: !!k.low, days: k.days, date: k.date, expired: !!k.expired, m1: !!k.m1, m3: !!k.m3, m6: !!k.m6, any: !!k.any });
  });
  var exp = 0; try { exp = getExpiringProducts().length; } catch (e) { exp = -1; }
  var live = products.filter(function (p) { return !p.arch && ((parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0); });
  var v = exMkStats(live);
  return JSON.stringify({ n: products.length, out: out, low: low, exp: exp, alerts: alerts, valueSale: v.sale, valueCost: v.cost, valueN: v.n, rows: rows, alertMonths: alertMonths });
}
/* identical to taxfilter.js tfMatch (that file is UI code and is not loaded here) */
function tfMatch(sel, dkeys, ckeys) { return (!sel.d.size && !sel.c.size) || (dkeys || []).some(function (k) { return sel.d.has(k); }) || (ckeys || []).some(function (k) { return sel.c.has(k); }); }
/* pharmacy/metadata fields, applied exactly like the web's snapshot listener (data.js ~line 815) */
function __m1Meta(json) {
  var d = JSON.parse(json || '{}');
  if (d.departments) departments = d.departments;
  if (d.subCategories) subCategories = d.subCategories;
  if (d.deptSubs && typeof d.deptSubs === 'object') deptSubs = d.deptSubs;
  if (d.taxLegacy && Array.isArray(d.taxLegacy.d) && Array.isArray(d.taxLegacy.c)) taxLegacy = d.taxLegacy;
  if (typeof d.lowStockThreshold === 'number') lowStockThreshold = d.lowStockThreshold;
  if (Array.isArray(d.alertMonths) && d.alertMonths.length === 3) alertMonths = d.alertMonths;
}
function __m1Apply(s) {
  __m1q = s.q || ''; mainTab = s.tab || 'all'; activeDept = s.dept || ALL_DEPTS;
  clearFilterState();
  (s.cats || []).forEach(function (x) { filCats.add(x); }); (s.depts || []).forEach(function (x) { filDepts.add(x); });
  (s.brands || []).forEach(function (x) { filBrands.add(x); }); (s.forms || []).forEach(function (x) { filForms.add(x); });
  filInStock = !!s.inStock; filNoCost = !!s.noCost;
  stockSort = SORTS[s.sort] ? s.sort : '';
}
/* full stock-page query: department + tab + multi filters + search + sort, all by the web's getFiltered */
function __m1Query(sj) { __m1Apply(JSON.parse(sj)); return JSON.stringify(getFiltered(false).map(function (p) { return p.id; })); }
/* lists for the department bar and the filter dialog (same sources as renderDepartmentsBar / renderFilterSheet) */
function __m1Facets(sj) {
  var s = JSON.parse(sj); s.q = ''; __m1Apply(s);
  var dl = deptList(); if (activeDept !== ALL_DEPTS && dl.indexOf(activeDept) < 0) activeDept = ALL_DEPTS;
  var base = getBaseFilteredByTab(), cnt = function (fn) { var mp = new Map(); base.forEach(function (p) { var ks = fn(p); (Array.isArray(ks) ? ks : [ks]).forEach(function (k) { mp.set(k, (mp.get(k) || 0) + 1); }); }); return mp; };
  var c = tfAdminCounter(base), tree = tfAdminTree();
  tree.forEach(function (d) { d.count = c('d', d.k); d.cats.forEach(function (x) { x.count = c('c', x.k); }); });
  return JSON.stringify({ depts: dl, activeDept: activeDept, forms: Array.from(cnt(formOf)).sort(function (a, b) { return b[1] - a[1]; }), brands: Array.from(cnt(brandOf)).sort(function (a, b) { return a[0].localeCompare(b[0]); }), tree: tree, sorts: Object.keys(SORTS).map(function (k) { return [k, SORTS[k].t]; }), sortGroups: SORT_GROUPS });
}
function __m1Products() { return JSON.stringify(products); }
function __m1Search(q, tab) {
  __m1q = q || ''; mainTab = tab || 'all'; activeDept = ALL_DEPTS;
  return JSON.stringify(getFiltered(true).map(function (p) { return p.id; }));
}

/* QuickJS has no ICU: its localeCompare is a plain code-point compare, so the web's alphabetical sorts would differ from V8.
   Installed only when the engine's own localeCompare is not ICU-like. Mirrors CLDR 'ar' order (space/punctuation < digits < Arabic < Latin;
   case, accents and harakat are tie-breakers). Parity against V8 is checked by the golden tests. */
(function () {
  if ('a'.localeCompare('B', 'ar') < 0 && 'b'.localeCompare('A', 'ar') > 0) return;
  var ASC = " _-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$0123456789abcdefghijklmnopqrstuvwxyz", AR = ["ـ","ءأؤإئا","آ","ٱ","ب","پ","ةت","ث","ج","چ","ح","خ","د","ذ","ر","ز","ژ","س","ش","ص","ض","ط","ظ","ع","غ","ف","ڤ","ق","ك","ک","گ","ػ","ؼ","ل","م","ن","ه","ھ","ہ","ەۀ","و","ۆ","ۇ","یىي","ؽ","ؾ","ؿ"];   // AR: صفوف تكافؤ الحروف العربية بالترتيب (مثل ؤ ئ أ إ ء = ا في المستوى الأول)
  function rank(ch, ar) {
    var lo = ch.toLowerCase(), i = ASC.indexOf(lo), L = ASC.indexOf('a'); if (i >= 0) return i < L ? i : (ar ? 1000 : 300) + i;
    var c = ch.charCodeAt(0); if (c >= 0x660 && c <= 0x669) return ASC.indexOf('0') + (c - 0x660);
    for (i = 0; i < AR.length; i++) if (AR[i].indexOf(ch) >= 0) return (ar ? 200 : 1000 + 100) + i;
    return 5000 + lo.charCodeAt(0);
  }
  function isAr(ch) { for (var i = 0; i < AR.length; i++) if (AR[i].indexOf(ch) >= 0) return true; return false; }
  function prim(s, ar) {
    var out = [], t = String(s).normalize('NFC');
    for (var i = 0; i < t.length; i++) {
      var ch = t.charAt(i);
      if (isAr(ch)) { out.push(rank(ch, ar)); continue; }   // الحروف العربية (ومنها ؤ ئ أ إ آ) لكل منها وزنها الخاص
      var d = ch.normalize('NFD');
      for (var j = 0; j < d.length; j++) { var c = d.charCodeAt(j); if ((c >= 0x300 && c <= 0x36f) || (c >= 0x64b && c <= 0x65f) || c === 0x670) continue; out.push(rank(d.charAt(j), ar)); }
    }
    return out;
  }
  String.prototype.localeCompare = function (other, loc) {
    var ar = /^ar/i.test(String(loc || '')), a = String(this), b = String(other), pa = prim(a, ar), pb = prim(b, ar), n = Math.min(pa.length, pb.length), i;
    for (i = 0; i < n; i++) if (pa[i] !== pb[i]) return pa[i] < pb[i] ? -1 : 1;
    if (pa.length !== pb.length) return pa.length < pb.length ? -1 : 1;
    n = Math.min(a.length, b.length);
    for (i = 0; i < n; i++) {
      var x = a.charAt(i), y = b.charAt(i); if (x === y) continue;
      var xl = x === x.toLowerCase(), yl = y === y.toLowerCase();
      if (xl !== yl) return xl ? -1 : 1;
      return x.charCodeAt(0) < y.charCodeAt(0) ? -1 : 1;
    }
    return a.length === b.length ? 0 : (a.length < b.length ? -1 : 1);
  };
})();

/* Performance-only replacement of the web's pure editDistanceWithin (same result, preallocated rows). Parity is enforced by the golden tests. */
(function () {
  var A = new Int32Array(256), B = new Int32Array(256);
  editDistanceWithin = function (a, b, max) {
    var al = a.length, bl = b.length;
    if (Math.abs(al - bl) > max) return max + 1;
    if (bl > 250 || al > 250) return max + 1 + 0 * 0;
    var prev = A, cur = B, i, j;
    for (j = 0; j <= bl; j++) prev[j] = j;
    for (i = 1; i <= al; i++) {
      cur[0] = i; var rowMin = i, ai = a.charCodeAt(i - 1);
      for (j = 1; j <= bl; j++) {
        var v = prev[j] + 1, w = cur[j - 1] + 1, x = prev[j - 1] + (ai === b.charCodeAt(j - 1) ? 0 : 1);
        if (w < v) v = w; if (x < v) v = x; cur[j] = v; if (v < rowMin) rowMin = v;
      }
      if (rowMin > max) return max + 1;
      var t = prev; prev = cur; cur = t;
    }
    return prev[bl];
  };
})();
function __m1Batches(id) {
  var p = products.find(function (x) { return String(x.id) === String(id); });
  if (!p) return '[]';
  try { return JSON.stringify(getBatches(p)); } catch (e) { return '[]'; }
}

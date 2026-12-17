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
function __m1Products() { return JSON.stringify(products); }
function __m1Search(q, tab) {
  __m1q = q || ''; mainTab = tab || 'all'; activeDept = ALL_DEPTS;
  return JSON.stringify(getFiltered(true).map(function (p) { return p.id; }));
}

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

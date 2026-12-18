/* M3 batch 4 — expired/damaged register, annual financial summary, material withdrawals report.
   The web's own functions (ledger3.js lgExpData/lgxSave_/lgDelEvent, ledger4.js lgSumData/lgSumCalc/lgFinSaveField, pullrep.js pullRows)
   run unchanged; only DOM inputs are fed through the shared proxy. */
lgRenderSum = function () {};
/* expired list: q = { type, month, year, why } */
function __m6Exp(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson);
  __m5Set({ lgeType: q.type || 'month', lgeMonth: q.month || '', lgeYear: q.year || '', lgeWhy: q.why || '' });
  var d = lgExpData(), arr = d.arr;
  var tot = arr.reduce(function (s, e) { return s + puNum(e.amount); }, 0);
  var qty = arr.reduce(function (s, e) { return s + (e.items || []).reduce(function (a, l) { return a + (l.unit === 'part' ? 0 : puNum(l.qty)); }, 0); }, 0);
  var months = [];
  if (d.rg.year || d.rg.all) months = Array.from(new Set(arr.map(function (e) { return lgMonthOfDate(e.date); }))).sort().map(function (m) { var l = arr.filter(function (e) { return lgMonthOfDate(e.date) === m; }); return { m: m, label: lgMonthLabel(m), n: l.length, amount: l.reduce(function (s, e) { return s + puNum(e.amount); }, 0) }; });
  return JSON.stringify({ label: d.rg.label, year: !!d.rg.year, all: !!d.rg.all, total: tot, qty: qty, count: arr.length, months: months,
    rows: arr.map(function (e) { return Object.assign({}, e, { names: (e.items || []).map(lgxItemName) }); }) });
}
/* new expired/damaged record: draft = { evId, reason, date, note, stock, lines:[{pid,name,qty,cost,expiry,unit}] } */
function __m6Esave(draftJson, ctxJson) {
  __m4Setup(ctxJson); var d = JSON.parse(draftJson);
  lgx = { kind: 'exp', lines: d.lines || [], editId: '', evId: d.evId, busy: false };
  __m5Set({ lgxDate: d.date, lgxNote: d.note, lgxReason: d.reason, lgxPh: '', lgxDir: '', lgxMode: '' });
  __m4El('lgxStock').checked = d.stock !== false;
  return __m4Fin(lgxSave_());
}
/* annual summary: q = { year, bills:[invoices of the year] } */
function __m6Sum(ctxJson, qJson) {
  __m4Setup(ctxJson); var q = JSON.parse(qJson), year = q.year;
  billAll = q.bills || [];
  var D = lgSumData(year), C = lgSumCalc(year, D), f = lgFin(), sb = D.sales;
  var T = {}; ['ord', 'recv', 'unrec', 'xfer', 'exp', 'bonus', 'paid', 'disc', 'profitB'].forEach(function (k) { T[k] = D.T(k); });
  var revB = 0; sb.by.forEach(function (e) { revB += e.rev; });
  return JSON.stringify({ year: year, months: D.months.map(function (x) { return Object.assign({}, x, { label: lgMonthLabel(x.m) }); }), T: T, C: C, margin: f.margin, miss: sb.miss, cnt: sb.cnt, revB: revB });
}
/* material withdrawals report */
function __m6PullInit(ctxJson) {
  __m4Setup(ctxJson);
  return JSON.stringify({ brands: pullBrands(), years: pullYears() });
}
function __m6PullItems(brand, ctxJson) {
  __m4Setup(ctxJson);
  return JSON.stringify(pullItemsOf(brand));
}
function __m6PullRows(brand, pidsJson, year, ctxJson) {
  __m4Setup(ctxJson);
  PULL.brand = brand; PULL.sel = new Set(JSON.parse(pidsJson));
  __m5Set({ pullYear: year || '' });
  return JSON.stringify(pullRows());
}

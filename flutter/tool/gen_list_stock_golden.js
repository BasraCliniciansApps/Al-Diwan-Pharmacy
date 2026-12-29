// Golden cases for cancelling a saved list and adding its left-out lines to
// the stock: the REAL web puCancel and puApplyLines (with saveProductsDelta),
// run in headless Chrome against a recording fake database.
// Synthetic data only, no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_list_stock_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

const P = (id, pub, stock, cost) => ({
  pub: { id, name: 'Item ' + id, brand: 'SAMPLE', department: 'Sample', category: 'Sample', meta: '30 | Tablet', details: '', price: 6000, pricing: 'manual', inStock: true, barcode: '', barcodes: [], ...pub },
  stock: { id, counted: true, loose: 0, ...stock },
  cost: cost ? { id, ...cost } : null,
});
const last = (date, cost, no) => ({ supplier: 'Sample Store', no: no || '15', date, qty: 4, cost, batch: 'B1', expiry: '2028-01' });
// a list as puSave0 leaves it
const line = (pid, x) => ({ pid, name: 'Item ' + pid, qty: 4, bonus: 0, cost: 3000, expiry: '2028-01', batch: 'B1', prevQty: 3, prevCost: 2500, expAdded: true, salePrice: 6000, prevPrice: 5000, bonusSale: 0, applied: true, ...x });
const list = (items, x) => ({ id: 'pugolden1', seq: 3, stmt: false, useEntry: false, cash: false, supplier: 'Sample Store', no: '15', date: '2026-12-20', items, returnAmt: 0, paid: 0, payments: [], notes: '', cancelled: false, createdTs: '2026-12-20T08:00:00.000Z', ...x });
const other = (pid, date, cost, x) => ({ id: 'puother' + pid + date.slice(8), seq: 1, supplier: 'Old store', no: '7', date, cancelled: false, createdTs: date + 'T07:00:00.000Z', items: [{ pid, name: 'Item ' + pid, qty: 2, cost, expiry: '2027-03', batch: 'X', applied: true }], ...x });
// the item after the list came in: 3 old + 4 new
const after = { qty: 7, bt: { '2027_03': { q: 3, l: 0 }, '2028_01': { q: 4, l: 0 } }, expiryDates: ['2027-03', '2028-01'], expiryDate: '2027-03' };
const costAfter = { costPrice: 3000, lastPurchase: last('2026-12-20', 3000), markupPct: null };
const C = (name, products, rec, more) => ({ name, run: 'cancel', split: true, products, rec, others: [], ...more });
const A = (name, products, rec, idxs, more) => ({ name, run: 'apply', split: true, products, rec, idxs, others: [], ...more });
const cases = [
  C('cancel_all_back', [P(1, {}, after, costAfter)], list([line(1)]), { others: [other(1, '2026-11-01', 2500)] }),
  C('cancel_changed_since', [P(1, { price: 6500 }, after, { ...costAfter, costPrice: 3200 })], list([line(1)]), { others: [other(1, '2026-11-01', 2500)] }),
  C('cancel_no_other_list', [P(1, {}, after, costAfter)], list([line(1)])),
  C('cancel_date_still_held', [P(1, {}, { ...after, qty: 9, bt: { '2027_03': { q: 3, l: 0 }, '2028_01': { q: 6, l: 0 } } }, costAfter)], list([line(1)])),
  C('cancel_extra_batches', [P(1, {}, { qty: 10, bt: { '2027_03': { q: 3, l: 0 }, '2028_01': { q: 3, l: 0 }, '2029_02': { q: 4, l: 0 } }, expiryDates: ['2027-03', '2028-01', '2029-02'], expiryDate: '2027-03' }, costAfter)],
    list([line(1, { qty: 6, bonus: 1, xb: [{ q: 4, expiry: '2029-02', batch: 'X2' }], expAddedX: ['2029-02'] })])),
  C('cancel_more_than_stock', [P(1, {}, { ...after, qty: 2, bt: { '2028_01': { q: 2, l: 0 } }, expiryDates: ['2028-01'], expiryDate: '2028-01' }, costAfter)], list([line(1)])),
  C('cancel_setup_left_out', [P(1, {}, { qty: 2, expiryDates: ['2027-03', '2028-01'], expiryDate: '2027-03', counted: false }, costAfter)],
    list([line(1, { applied: false, setupSkip: true, expOnly: true, prevPrice: undefined })])),
  C('cancel_retail_price_back', [P(1, { subCount: 10, subType: 'Strip', subPrice: 600, subManual: false }, after, costAfter)], list([line(1)])),
  C('cancel_two_items_unsplit', [P(1, {}, { ...after, costPrice: 3000, lastPurchase: last('2026-12-20', 3000) }), P(2, {}, { qty: 1, bt: { '2028_01': { q: 1, l: 0 } }, expiryDates: ['2028-01'], expiryDate: '2028-01', costPrice: 1500, lastPurchase: last('2026-12-20', 1500) })],
    list([line(1), line(2, { qty: 1, cost: 1500, prevCost: 1200, prevQty: 0, prevPrice: undefined })]), { split: false, others: [other(2, '2026-12-01', 1200)] }),
  C('cancel_item_gone', [P(1, {}, after, costAfter)], list([line(1), line(9, { qty: 2 })])),
  A('apply_left_out', [P(1, {}, { qty: 2, bt: { '2027_03': { q: 2, l: 0 } }, expiryDates: ['2027-03'], expiryDate: '2027-03', counted: true }, { costPrice: 2500, lastPurchase: last('2026-11-01', 2500, '7') })],
    list([line(1, { applied: false, setupSkip: true, expAdded: false, prevPrice: undefined })]), [0]),
  A('apply_skips_done_and_covered', [P(1, {}, { qty: 2, counted: true }, { costPrice: 2500 }), P(2, {}, { qty: 5, counted: true }, { costPrice: 900 }), P(3, {}, { qty: 1, counted: true }, { costPrice: 700 })],
    list([line(1, { applied: false, expAdded: false, prevPrice: undefined }), line(2), line(3, { applied: false, covered: true })]), [0, 1, 2]),
  A('apply_extra_batches_dates_only', [P(1, {}, { qty: 0, expiryDates: ['2028-01', '2029-02'], expiryDate: '2028-01', counted: true }, { costPrice: 2500 })],
    list([line(1, { applied: false, expOnly: true, expAdded: true, qty: 5, bonus: 2, xb: [{ q: 3, expiry: '2029-02', batch: '' }], expAddedX: ['2029-02'], prevPrice: undefined })]), [0]),
  A('apply_older_than_last', [P(1, {}, { qty: 2, counted: true }, { costPrice: 2500, lastPurchase: last('2026-12-24', 2500, '9') })],
    list([line(1, { applied: false, expAdded: false, cost: 0, prevPrice: undefined })]), [0]),
  A('apply_unsplit', [P(1, {}, { qty: 2, costPrice: 2500, counted: true })], list([line(1, { applied: false, expAdded: false, prevPrice: undefined })]), [0], { split: false }),
];

(async () => {
  const types = { '.js': 'text/javascript', '.html': 'text/html', '.css': 'text/css', '.json': 'application/json' };
  const server = http.createServer((q, r) => {
    const f = path.join(ROOT, decodeURIComponent(q.url.split('?')[0]));
    if (!f.startsWith(ROOT + path.sep) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  await new Promise(res => server.listen(0, '127.0.0.1', res));
  const base = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const out = [];
  for (const sc of cases) {
    const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block' });
    await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
    const page = await ctx.newPage();
    await page.clock.setFixedTime(new Date(NOW));
    await page.goto(base + '/admin.html', { waitUntil: 'load' });
    await page.waitForTimeout(1200);
    const web = await page.evaluate(async sc => {
      const copy = o => JSON.parse(JSON.stringify(o));
      const wait = ms => new Promise(r => setTimeout(r, ms));
      const writes = [], logs = [];
      let rec = null;
      const ref = (c, id) => ({ id, path: c + '/' + id, get: async () => ({ exists: false, data: () => null, metadata: {} }), set: async (data, o) => writes.push({ m: o ? 'setMerge' : 'set', path: c + '/' + id, data: copy(data) }) });
      const fake = {
        collection: c => ({ doc: id => ref(c, String(id)), add: async () => {} }),
        batch: () => { const q = []; return {
          set: (r, data, o) => q.push({ m: o && (o.merge || o.mergeFields) ? 'setMerge' : 'set', path: r.path, data: copy(data) }),
          update: (r, data) => q.push({ m: 'update', path: r.path, data: copy(data) }),
          commit: async () => { writes.push(...q); },
        }; },
      };
      const FV = { increment: n => ({ $inc: n }), delete: () => ({ $del: 1 }), serverTimestamp: () => ({ $serverTs: 1 }), arrayUnion: (...a) => ({ $union: a }), arrayRemove: (...a) => ({ $remove: a }) };
      fv = () => FV;
      Swal = { fire: async () => ({ isConfirmed: true }), isVisible: () => false, close: () => {}, showValidationMessage: () => {} };
      db = fake; isFirebaseReady = true; currentUser = { uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2', email: 'owner@demo.invalid' };
      userRole = 'owner'; userPerms = {}; userName = 'المدير'; costSplitOn = sc.split; setupMode = false;
      cloudPub = sc.products.map(x => copy(x.pub));
      stockMap = Object.fromEntries(sc.products.map(x => [x.pub.id, copy(x.stock)]));
      costMap = Object.fromEntries(sc.products.filter(x => x.cost && sc.split).map(x => [x.pub.id, copy(x.cost)]));
      rebuildProducts();
      saveLocal();
      puSaveRecord = async r => { rec = copy(r); };
      logAction = (action, p, changes) => logs.push(copy({ action, productId: p.id, name: p.name, changes }));
      docOnRevert = () => {};
      lgGuardClosed = async () => true;
      puOpen = renderAll = puRefreshCurrent = renderPuLog = () => {};
      lgAll = [];
      const r = copy(sc.rec);
      puAll = [r, ...copy(sc.others)];
      if (sc.run === 'cancel') await puCancel(r.id);
      else await puApplyLines(r, sc.idxs);
      await wait(600);
      return { writes, logs, rec };
    }, sc);
    out.push({ ...sc, web });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'list_stock.json'), JSON.stringify({ now: NOW, cases: out }) + '\n');
  console.log('list stock golden cases:', out.length, out.filter(c => !c.web.rec).map(c => c.name));
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

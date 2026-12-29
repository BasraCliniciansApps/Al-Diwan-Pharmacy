// Golden cases for editing a saved purchase list («تعديل الفاتورة»): the REAL
// web puEdit then puSave0 (with saveProductsDelta), run in headless Chrome
// against a recording fake database. Synthetic data only, no network outside
// this machine, no Firebase.
// Usage: node flutter/tool/gen_list_edit_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

const P = (id, pub, stock, cost) => ({
  pub: { id, name: 'Item ' + id, brand: 'SAMPLE', department: 'Sample', category: 'Sample', meta: '30 | Tablet', details: '', price: 6000, pricing: 'manual', inStock: true, barcode: '', barcodes: [], ...pub },
  stock: { id, counted: true, loose: 0, ...stock },
  cost: cost ? { id, ...cost } : null,
});
const last = (date, cost) => ({ supplier: 'Sample Store', no: '15', date, qty: 4, cost, batch: 'B1', expiry: '2028-01' });
// lines as puSave0 left them: the item's name is its display name
const line = (pid, x) => ({ pid, name: 'Item ' + pid + ' | 30 Tablet | SAMPLE', qty: 4, bonus: 0, cost: 3000, expiry: '2028-01', batch: 'B1', prevQty: 3, prevCost: 2500, expAdded: true, salePrice: 6000, prevPrice: 5000, bonusSale: 0, applied: true, ...x });
const list = (items, x) => ({ id: 'pugolden1', seq: 3, stmt: false, useEntry: false, cash: false, supplier: 'Sample Store', no: '15', date: '2026-12-20', items, returnAmt: 0, paid: 0, payments: [], notes: '', cancelled: false, createdTs: '2026-12-20T08:00:00.000Z', ...x });
const other = { id: 'puother1', seq: 5, supplier: 'Old store', no: '7', date: '2026-12-02', cancelled: false, createdTs: '2026-12-02T07:00:00.000Z', items: [{ pid: 9, qty: 1, cost: 1, applied: true }] };
const otherJan = { id: 'puother2', seq: 2, supplier: 'Old store', no: '8', date: '2027-01-03', cancelled: false, createdTs: '2027-01-03T07:00:00.000Z', items: [{ pid: 9, qty: 1, cost: 1, applied: true }] };
const after = { qty: 7, bt: { '2027_03': { q: 3, l: 0 }, '2028_01': { q: 4, l: 0 } }, expiryDates: ['2027-03', '2028-01'], expiryDate: '2027-03' };
const after2 = { qty: 1, bt: { '2028_01': { q: 1, l: 0 } }, expiryDates: ['2028-01'], expiryDate: '2028-01' };
const costAfter = { costPrice: 3000, lastPurchase: last('2026-12-20', 3000), markupPct: null };
// CHANGE runs on the web's pu after puEdit (as the screen's fields would)
const E = (name, products, rec, change, more) => ({ name, split: true, products, rec, change, others: [other, otherJan], ...more });
const cases = [
  E('edit_nothing', [P(1, {}, after, costAfter)], list([line(1)]), ''),
  E('edit_qty_up', [P(1, {}, after, costAfter)], list([line(1)]), "pu.items[0].qty = 6"),
  E('edit_qty_down_new_cost', [P(1, {}, after, costAfter)], list([line(1)]), "pu.items[0].qty = 2; pu.items[0].cost = 3200; pu.items[0].pprice = 6500"),
  E('edit_remove_item', [P(1, {}, after, costAfter), P(2, {}, after2, { costPrice: 1500, lastPurchase: last('2026-12-20', 1500) })],
    list([line(1), line(2, { qty: 1, cost: 1500, prevCost: 1200, prevQty: 0, prevPrice: undefined })]), "pu.items.splice(1, 1)"),
  E('edit_add_item', [P(1, {}, after, costAfter), P(2, {}, { qty: 2, counted: true }, { costPrice: 900 })], list([line(1)]),
    "pu.items.push({ pid: 2, name: '', qty: 3, bonus: '', cost: 1000, expiry: '2028-05', batch: '' })"),
  E('edit_expiry_changed', [P(1, {}, after, costAfter)], list([line(1)]), "pu.items[0].expiry = '2028-06'"),
  E('edit_extra_batches', [P(1, {}, { qty: 10, bt: { '2027_03': { q: 3, l: 0 }, '2028_01': { q: 3, l: 0 }, '2029_02': { q: 4, l: 0 } }, expiryDates: ['2027-03', '2028-01', '2029-02'], expiryDate: '2027-03' }, costAfter)],
    list([line(1, { qty: 7, xb: [{ q: 4, expiry: '2029-02', batch: 'X2' }], expAddedX: ['2029-02'] })]), "pu.items[0].xb = [{ q: 4, expiry: '2029-05', batch: 'X3' }]"),
  E('edit_paid', [P(1, {}, after, costAfter)], list([line(1)], { paid: 2000, payments: [{ at: '2026-12-21', amount: 2000 }] }), "pu.paid = 5000"),
  E('edit_paid_from_elsewhere', [P(1, {}, after, costAfter)], list([line(1)], { paid: 2000, payments: [{ at: '2026-12-21', amount: 2000 }] }), "pu.paidWas = 0; pu.paid = 1000"),
  E('edit_new_month', [P(1, {}, after, costAfter)], list([line(1)]), "pu.date = '2027-01-05'"),
  E('edit_to_cash', [P(1, {}, after, costAfter)], list([line(1)]), "pu.cash = true"),
  E('edit_setup_line', [P(1, {}, { qty: 2, expiryDates: ['2027-03', '2028-01'], expiryDate: '2027-03', counted: false }, costAfter)],
    list([line(1, { applied: false, setupSkip: true, expOnly: true, prevPrice: undefined })]), "pu.items[0].expiry = '2028-09'"),
  E('edit_covered_line', [P(1, {}, after, costAfter)], list([line(1, { applied: false, covered: true, expAdded: false, prevPrice: undefined })]), "pu.items[0].qty = 5"),
  E('edit_unsplit', [P(1, {}, { ...after, costPrice: 3000, lastPurchase: last('2026-12-20', 3000) })], list([line(1)]), "pu.items[0].qty = 5; pu.items[0].cost = 2800", { split: false }),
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
      let rec = null, supplier = null, draft = null;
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
      puSaveSupplierRec = async s => { supplier = copy(s); };
      logAction = (action, p, changes) => logs.push(copy({ action, productId: p.id, name: p.name, changes }));
      docOnArrive = fuAfterPurchase = ndAfterPurchase = ptOpenReturnFor = () => {};
      lgGuardClosed = async () => true;
      puSuppliers = [{ id: 's1', name: 'Sample Store', phone: '' }, { id: 's2', name: 'Old store', phone: '' }]; lgAll = [];
      puAll = [copy(sc.rec), ...copy(sc.others)];
      puEdit(sc.rec.id);
      if (sc.change) new Function('pu', sc.change)(pu);
      pu.uid = 'uedit1';
      puWriteFields();
      draft = copy(pu);
      await puSave0();
      await wait(600);
      return { writes, logs, rec, supplier, draft };
    }, sc);
    out.push({ ...sc, web });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'list_edit.json'), JSON.stringify({ now: NOW, cases: out }) + '\n');
  console.log('list edit golden cases:', out.length, out.filter(c => !c.web.rec).map(c => c.name));
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

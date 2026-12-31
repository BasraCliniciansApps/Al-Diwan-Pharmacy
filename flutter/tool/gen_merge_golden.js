// Golden cases for «ضم لمادة أخرى»: the REAL web merge (catalog.js catMerge),
// run in headless Chrome against a recording fake database, with purchase
// lists, ledger records and invoices that name the item merged away. Synthetic
// data only, no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_merge_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

const item = (id, pub, stock, cost) => ({
  pub: { id, name: 'Item ' + id, brand: 'SAMPLE', department: 'Sample', category: 'Sample', meta: '30 | Tablet', details: '', price: 5000, pricing: 'manual', inStock: true, barcode: '', barcodes: [], ...pub },
  stock: { id, qty: 0, loose: 0, counted: true, ...stock },
  cost: cost ? { id, ...cost } : null,
});
const retail = { subCount: 10, subType: 'Strip', subPrice: 500, subManual: false, sellPri: 'pack' };
const bt = (o) => ({ bt: o, expiryDates: Object.keys(o).filter(k => k !== 'none').map(k => k.replace('_', '-')).sort(), expiryDate: Object.keys(o).filter(k => k !== 'none').map(k => k.replace('_', '-')).sort()[0] || '' });

const cases = [
  { name: 'plain', items: [item(1, { barcode: '111', barcodes: ['111'] }, { qty: 3, ...bt({ '2027_03': { q: 3, l: 0 } }) }, { costPrice: 3000 }), item(2, { barcode: '222', barcodes: ['222'] }, { qty: 2, ...bt({ '2028_01': { q: 2, l: 0 } }) }, { costPrice: 3200 })], s: 1, d: 2 },
  { name: 'same_date_and_code', items: [item(1, { barcode: '111', barcodes: ['111'], keywords: 'panadol' }, { qty: 1, ...bt({ '2027_03': { q: 1, l: 0 } }) }), item(2, { barcode: '111', barcodes: ['111', '333'] }, { qty: 4, ...bt({ '2027_03': { q: 4, l: 0 } }) })], s: 1, d: 2 },
  { name: 'retail_parts', items: [item(1, retail, { qty: 1, loose: 4, ...bt({ '2027_03': { q: 1, l: 4 } }) }), item(2, retail, { qty: 2, loose: 3, ...bt({ '2027_09': { q: 2, l: 3 } }) })], s: 1, d: 2 },
  { name: 'fills_missing', items: [item(1, { price: 6000, activeIngredient: 'Paracetamol', details: 'Pain', img: 'https://example.invalid/a.jpg' }, { qty: 2, lastPurchase: { date: '2026-12-01', supplier: 'S', cost: 2500 } }, { costPrice: 2500 }), item(2, { price: 0, activeIngredient: '', details: '' }, { qty: 0, lastPurchase: { date: '2026-11-01', supplier: 'T', cost: 2000 } })], s: 1, d: 2 },
  { name: 'records', items: [item(1, {}, { qty: 2 }), item(2, {}, { qty: 1 }), item(3, { link: { pid: 1, qty: 1 }, links: [{ pid: 1, qty: 1 }] }, { qty: 5 })], s: 1, d: 2,
    pu: [{ id: 'p1', no: '7', supplier: 'S', date: '2026-12-01', items: [{ pid: 1, name: 'Item 1', qty: 2, cost: 2500 }, { pid: 9, name: 'Other', qty: 1, cost: 100 }] }],
    lg: [{ id: 'r1', kind: 'ret', date: '2026-12-02', supplier: 'S', items: [{ pid: 1, name: 'Item 1', qty: 1, cost: 2500 }] }, { id: 'x1', kind: 'xfer', date: '2026-12-03', items: [{ pid: 2, name: 'Item 2', qty: 1 }] }],
    bills: [{ id: 'INV-1', date: '2026-12-04', items: [{ pid: 1, name: 'Item 1', qty: 1, price: 5000 }] }] },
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
      const writes = [];
      const ref = (c, id) => ({ id, path: c + '/' + id, get: async () => ({ exists: false, data: () => null, metadata: {} }),
        set: async (data, o) => writes.push({ m: o ? 'setMerge' : 'set', path: c + '/' + id, data: copy(data) }),
        update: async data => writes.push({ m: 'update', path: c + '/' + id, data: copy(data) }),
        delete: async () => writes.push({ m: 'delete', path: c + '/' + id }) });
      const fake = {
        collection: c => ({ doc: id => ref(c, String(id)), add: async data => { writes.push({ m: 'add', path: c, data: copy(data) }); },
          where: () => ({ get: async () => ({ forEach: () => {}, docs: [] }), limit: () => ({ get: async () => ({ forEach: () => {}, docs: [] }) }) }) }),
        batch: () => { const q = []; return {
          set: (r, data, o) => q.push({ m: o && (o.merge || o.mergeFields) ? 'setMerge' : 'set', path: r.path, data: copy(data) }),
          update: (r, data) => q.push({ m: 'update', path: r.path, data: copy(data) }),
          delete: r => q.push({ m: 'delete', path: r.path }),
          commit: async () => { writes.push(...q); },
        }; },
        runTransaction: async fn => fn({ get: async r => r.get(), set: (r, d, o) => r.set(d, o), update: (r, d) => r.update(d), delete: r => r.delete() }),
      };
      const FV = { increment: n => ({ $inc: n }), delete: () => ({ $del: 1 }), serverTimestamp: () => ({ $serverTs: 1 }), arrayUnion: (...a) => ({ $union: a }), arrayRemove: (...a) => ({ $remove: a }) };
      fv = () => FV;
      window.firebase = { firestore: Object.assign(() => db, { FieldValue: FV }) };
      Swal = { fire: async () => ({ isConfirmed: true }), isVisible: () => false, close: () => {} };
      db = fake; isFirebaseReady = true; currentUser = { uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2', email: 'owner@demo.invalid' };
      userRole = 'owner'; userPerms = {}; userName = 'المدير'; costSplitOn = true;
      cloudPub = sc.items.map(i => copy(i.pub));
      stockMap = Object.fromEntries(sc.items.map(i => [i.pub.id, copy(i.stock)]));
      costMap = Object.fromEntries(sc.items.filter(i => i.cost).map(i => [i.pub.id, copy(i.cost)]));
      rebuildProducts();
      puAll = copy(sc.pu || []); lgAll = copy(sc.lg || []); billAll = copy(sc.bills || []);
      const s = products.find(x => x.id === sc.s), d = products.find(x => x.id === sc.d);
      const ok = await catMerge(s, d, true);
      await wait(800);
      return { ok, writes };
    }, sc);
    web.writes.forEach(w => { if (w.path.startsWith('pharmacy_moves/')) { w.path = 'pharmacy_moves/KEY'; w.data.key = 'KEY'; } });
    out.push({ ...sc, web: web.writes, ok: web.ok });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'item_merge.json'), JSON.stringify({ now: NOW, cases: out }, null, 1) + '\n');
  console.log('merge golden cases:', out.length);
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

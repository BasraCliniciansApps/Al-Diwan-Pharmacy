// Golden cases for adding an item: the REAL web item form (openFormModal() +
// saveFormProduct), run in headless Chrome against a recording fake database.
// Synthetic data only, no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_new_item_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

const row = (e, q, l, pr) => ({ e, q, l: l || 0, ...(pr ? { pr } : {}) });
const base = { name: 'Sample New', department: 'Sample', category: 'Sample cat', price: 5000 };
const S = (name, item) => ({ name, item: { ...base, ...item } });
const cases = [
  S('plain', { rows: [row('', 3)] }),
  S('full_fields', { brand: 'SAMPLE CO', active: 'Paracetamol', meta: 'Tablets | Sample 30', form: 'none', minQty: 4, rows: [row('2027-05', 2)] }),
  S('two_batches_with_price', { rows: [row('2027-03', 2), row('2027-08', 3, 0, 5750)] }),
  S('same_month_two_prices', { rows: [row('2027-03', 2), row('2027-03', 3, 0, 5750)] }),
  S('same_month_same_price', { rows: [row('2027-03', 2, 0, 5750), row('2027-03', 3, 0, 5750)] }),
  S('no_quantity', {}),
  S('date_without_count', { rows: [row('2027-09', 0)] }),
  S('barcodes', { barcodes: ['6291041500213', '6291041500220'], rows: [row('', 1)] }),
  S('free_pricing', { pricing: 'free', price: 7250, rows: [row('2028-01', 1)] }),
  S('retail_auto_part', { meta: '30', subCount: 3, rows: [row('2027-03', 2, 1), row('2027-08', 1)] }),
  S('retail_manual_part', { meta: '20 | Capsule', subCount: 2, subType: '10', subPrice: 3000, sellPri: 'part', rows: [row('2027-03', 0, 1)] }),
  S('retail_no_quantity', { meta: '24', subCount: 2 }),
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
      const ref = (c, id) => ({ id, path: c + '/' + id, get: async () => ({ exists: false, data: () => null, metadata: {} }), set: async (data, o) => writes.push({ m: o ? 'setMerge' : 'set', path: c + '/' + id, data: copy(data) }) });
      const fake = {
        collection: c => ({ doc: id => ref(c, String(id)), add: async data => { writes.push({ m: 'add', path: c, data: copy(data) }); } }),
        batch: () => { const q = []; return {
          set: (r, data, o) => q.push({ m: o && (o.merge || o.mergeFields) ? 'setMerge' : 'set', path: r.path, data: copy(data) }),
          update: (r, data) => q.push({ m: 'update', path: r.path, data: copy(data) }),
          commit: async () => { writes.push(...q); },
        }; },
      };
      const FV = { increment: n => ({ $inc: n }), delete: () => ({ $del: 1 }), serverTimestamp: () => ({ $serverTs: 1 }), arrayUnion: (...a) => ({ $union: a }), arrayRemove: (...a) => ({ $remove: a }) };
      fv = () => FV;
      Swal = { fire: async () => ({ isConfirmed: true }), isVisible: () => false, close: () => {} };
      db = fake; isFirebaseReady = true; currentUser = { uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2', email: 'owner@demo.invalid' };
      userRole = 'owner'; userPerms = {}; userName = 'المدير'; costSplitOn = true;
      cloudPub = [];
      stockMap = {};
      costMap = {};
      rebuildProducts();
      departments = ['Sample'];
      subCategories = ['Sample cat'];
      deptSubs = {}; taxLegacy = { d: [], c: [] };
      openFormModal();
      const $ = x => document.getElementById(x), it = sc.item;
      const put = (id, v) => { if (v !== undefined) $(id).value = v; };
      put('fDepartment', it.department); refreshCatSelect(it.category); put('fCategory', it.category);
      put('fName', it.name); put('fBrand', it.brand); put('fActive', it.active); put('fMeta', it.meta);
      put('fForm', it.form); put('fMinQty', it.minQty);
      put('fPriceMode', it.pricing); put('fPrice', it.price);
      if (it.subCount) {
        put('fSubCount', it.subCount); $('fSubCount').dispatchEvent(new Event('input', { bubbles: true }));
        retailAutoPrice(true);
        put('fSubType', it.subType);
        if (it.subPrice) { $('fSubPrice').value = it.subPrice; $('fSubPrice').dataset.manual = '1'; }
        put('fSellPri', it.sellPri);
      }
      (it.barcodes || []).forEach(b => formBarcodes.push(b));
      if (it.rows) { formBt = copy(it.rows); fbtRender(); }
      await saveFormProduct();
      await wait(600);
      return writes;
    }, sc);
    out.push({ name: sc.name, item: sc.item, web });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'new_item.json'), JSON.stringify({ now: NOW, cases: out }) + '\n');
  console.log('new item golden cases:', out.length);
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

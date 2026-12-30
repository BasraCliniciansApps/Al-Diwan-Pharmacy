// Golden cases for a new purchase list: the REAL web puSave0 (with
// saveProductsDelta), run in headless Chrome against a recording fake database.
// Synthetic data only, no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_entry_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

const P = (id, pub, stock, cost) => ({
  pub: { id, name: 'Item ' + id, brand: 'SAMPLE', department: 'Sample', category: 'Sample', meta: '30 | Tablet', details: '', price: 5000, pricing: 'manual', inStock: true, barcode: '', barcodes: [], ...pub },
  stock: { id, ...stock },
  cost: cost ? { id, ...cost } : null,
});
const have = { qty: 3, loose: 0, counted: true, bt: { '2027_03': { q: 1, l: 0 }, '2027_08': { q: 2, l: 0 } }, expiryDates: ['2027-03', '2027-08'], expiryDate: '2027-03' };
const empty = { qty: 0, loose: 0, counted: true };
const retail = { subCount: 10, subType: 'Strip', subPrice: 500, subManual: false, sellPri: 'pack' };
const last = (date, cost) => ({ supplier: 'Old store', no: '7', date, qty: 2, cost, batch: '', expiry: '2027-03' });
const L = (pid, x) => ({ pid, qty: '4', bonus: '', cost: '3000', expiry: '2028-01', batch: 'B1', ...x });
const D = (items, x) => ({ uid: 'ugolden', supplier: 'Sample Store', no: '15', date: '2026-12-20', cash: false, paid: '', notes: '', items, ...x });
const S = (name, products, draft, more) => ({ name, split: true, setup: false, products, draft, ...more });
const cost = { costPrice: 2500, lastPurchase: last('2026-11-01', 2500), markupPct: null };
const plain = { ...have, costPrice: 2500, lastPurchase: last('2026-11-01', 2500) };
const many = n => Array.from({ length: n }, (_, i) => P(i + 1, { price: 4000 }, empty, {}));
const cases = [
  S('manual_new_price', [P(1, {}, have, cost)], D([L(1, { pprice: '6000' })]), { replace: false }),
  S('price_keep_old', [P(1, {}, have, cost)], D([L(1, { pprice: '6500' })])),
  S('price_replace', [P(1, {}, have, cost)], D([L(1, { pprice: '6500' })]), { replace: true }),
  S('price_unchanged', [P(1, {}, have, cost)], D([L(1, {})])),
  S('unsplit_cost', [P(1, {}, plain)], D([L(1, { pprice: '6000' })]), { split: false }),
  S('unsplit_no_cost', [P(1, {}, plain)], D([L(1, { cost: '' })]), { split: false }),
  S('percent', [P(1, {}, have, cost)], D([L(1, { pmode: 'percent', pmarkup: '25' })])),
  S('percent_of_item', [P(1, { pricing: 'percent' }, have, { ...cost, markupPct: 40 })], D([L(1, { cost: '3100' })])),
  S('percent_unsplit', [P(1, {}, plain)], D([L(1, { pmode: 'percent', pmarkup: '30' })]), { split: false }),
  S('syndicate', [P(1, {}, have, cost)], D([L(1, { pmode: 'syndicate', cost: '9000' })])),
  S('syndicate_of_item', [P(1, { pricing: 'syndicate' }, have, cost)], D([L(1, { cost: '30000' })])),
  S('free', [P(1, {}, have, cost)], D([L(1, { pmode: 'free', pprice: '5750' })])),
  S('retail_auto_part', [P(1, retail, { ...have, loose: 3 }, cost)], D([L(1, { pprice: '8000' })]), { replace: true }),
  S('retail_manual_part', [P(1, { ...retail, subPrice: 750, subManual: 5000 }, have, cost)], D([L(1, { pprice: '8000' })])),
  S('retail_manual_kept', [P(1, { ...retail, subPrice: 750, subManual: true }, have, cost)], D([L(1, { pprice: '8000' })])),
  S('setup_mode_uncounted', [P(1, {}, { ...have, counted: false }, cost)], D([L(1, { pprice: '6000', bonus: '1', xb: [{ q: '1', expiry: '2029-05', batch: '' }], q0: '4', qty: '5' })]), { setup: true }),
  S('setup_mode_counted', [P(1, {}, have, cost)], D([L(1, {})]), { setup: true }),
  S('setup_uncounted_no_bt', [P(1, {}, { qty: 2, counted: false }, cost)], D([L(1, {})]), { setup: true }),
  S('extra_batches_and_bonus', [P(1, {}, have, cost)], D([L(1, { q0: '2', qty: '7', bonus: '2', xb: [{ q: '3', expiry: '2029-02', batch: 'X2' }, { q: '2', expiry: '2027-08', batch: '' }] })])),
  S('bonus_beyond_batches', [P(1, {}, have, cost)], D([L(1, { q0: '0', qty: '6', bonus: '1', xb: [{ q: '6', expiry: '2029-02', batch: '' }] })])),
  S('no_expiry', [P(1, {}, have, cost)], D([L(1, { expiry: '', batch: '' })])),
  S('noexp_cleared', [P(1, { noExp: true }, have, cost)], D([L(1, {})])),
  S('empty_item_no_bt', [P(1, { inStock: false }, empty, {})], D([L(1, {})])),
  S('legacy_dates', [P(1, {}, { qty: 5, counted: true, expiryDates: ['2027-02', '2027-11'], expiryDate: '2027-02' }, cost)], D([L(1, { pprice: '7000' })])),
  S('older_than_last', [P(1, {}, have, { ...cost, lastPurchase: last('2026-12-22', 2500) })], D([L(1, {})])),
  S('cash', [P(1, {}, have, cost)], D([L(1, {})], { cash: true })),
  S('part_paid', [P(1, {}, have, cost), P(2, {}, empty, {})], D([L(1, {}), L(2, { qty: '1', cost: '1500' })], { paid: '5000', notes: ' sample note ' })),
  S('sixteen_lines', many(16), D(many(16).map(p => L(p.pub.id, {})))),
  S('twenty_six_lines', many(26), D(many(26).map(p => L(p.pub.id, {})))),
  // «قائمة بونص (إدخال كامل)» (pu.gift): free items only, no cost, the price only when typed
  S('gift_new_price', [P(1, {}, have, cost)], D([L(1, { qty: 0, bonus: '3', cost: '', pprice: '6000' })], { gift: true, no: 'BONUS-2026-12-20-1234' })),
  S('gift_price_replace', [P(1, {}, have, cost)], D([L(1, { qty: 0, bonus: '3', cost: '', pprice: '6500' })], { gift: true, no: 'BONUS-2026-12-20-1234' }), { replace: true }),
  S('gift_no_price_percent_item', [P(1, { pricing: 'percent' }, have, { ...cost, markupPct: 40 })], D([L(1, { qty: 0, bonus: '2', cost: '', expiry: '2029-04' })], { gift: true, no: 'R-9' })),
  S('gift_two_retail', [P(1, retail, have, cost), P(2, {}, empty, {})], D([L(1, { qty: 0, bonus: '1', cost: '', pprice: '8000' }), L(2, { qty: 0, bonus: '5', cost: '', expiry: '', batch: '' })], { gift: true, no: 'BONUS-2026-12-20-0001' })),
  S('gift_setup_uncounted', [P(1, {}, { ...have, counted: false }, cost)], D([L(1, { qty: 0, bonus: '4', cost: '' })], { gift: true, no: 'BONUS-2026-12-20-0002' }), { setup: true }),
  S('gift_unsplit', [P(1, {}, plain)], D([L(1, { qty: 0, bonus: '2', cost: '', pprice: '5500' })], { gift: true, no: 'BONUS-2026-12-20-0003' }), { split: false }),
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
      let rec = null, supplier = null;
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
      Swal = { fire: async o => {
        // the price review: its buttons are pressed as the case asks
        if (o && o.title === 'مراجعة أسعار الوارد' && sc.replace) { const d = document.createElement('div'); d.innerHTML = o.html; o.didOpen(d); d.querySelectorAll('[data-m="replace"]').forEach(b => b.click()); }
        return { isConfirmed: true };
      }, isVisible: () => false, close: () => {}, showValidationMessage: () => {} };
      db = fake; isFirebaseReady = true; currentUser = { uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2', email: 'owner@demo.invalid' };
      userRole = 'owner'; userPerms = {}; userName = 'المدير'; costSplitOn = sc.split; setupMode = sc.setup;
      cloudPub = sc.products.map(x => copy(x.pub));
      stockMap = Object.fromEntries(sc.products.map(x => [x.pub.id, copy(x.stock)]));
      costMap = Object.fromEntries(sc.products.filter(x => x.cost && sc.split).map(x => [x.pub.id, copy(x.cost)]));
      rebuildProducts();
      saveLocal();   // as after loading: the web stamps what changes from here on
      puSaveRecord = async r => { rec = copy(r); };
      puSaveSupplierRec = async s => { supplier = copy(s); };
      logAction = (action, p, changes) => logs.push(copy({ action, productId: p.id, name: p.name, changes }));
      docOnArrive = fuAfterPurchase = ndAfterPurchase = () => {};
      puAll = [{ id: 'other', seq: 4, date: '2026-12-02', supplier: 'Other', no: '1', items: [{ qty: 1, cost: 1 }] }];
      puSuppliers = []; lgAll = [];
      pu = Object.assign(emptyPurchase(), copy(sc.draft));
      puInitNew();
      await puSave0();
      await wait(600);
      return { writes, logs, rec, supplier };
    }, sc);
    out.push({ ...sc, web });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'entry.json'), JSON.stringify({ now: NOW, cases: out }) + '\n');
  console.log('entry golden cases:', out.length, out.filter(c => !c.web.rec).map(c => c.name));
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

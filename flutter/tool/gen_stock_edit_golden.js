// Golden cases for stock changes: the REAL web item form (openFormModal +
// saveFormProduct -> saveFormEdit -> saveProductsDelta) and the card's quick
// quantity buttons (quickQty), run in headless Chrome against a recording fake
// database. Synthetic data only, no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_stock_edit_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

const P = (id, pub, stock) => ({
  pub: { id, name: 'Stock ' + id, brand: 'SAMPLE', department: 'Sample', category: 'Sample', meta: '30 | Tablet', details: '', price: 5000, pricing: 'manual', inStock: true, barcode: '', barcodes: [], ...pub },
  stock: { id, ...stock },
});
const retail = { subCount: 10, subType: 'Strip', subPrice: 500, subManual: false, sellPri: 'pack' };
const two = { qty: 3, loose: 0, counted: true, bt: { '2027_03': { q: 1, l: 0 }, '2027_08': { q: 2, l: 0 } }, expiryDates: ['2027-03', '2027-08'], expiryDate: '2027-03' };
const split = { qty: 2, loose: 3, counted: true, bt: { '2027_03': { q: 1, l: 3 }, '2027_08': { q: 1, l: 0 } }, expiryDates: ['2027-03', '2027-08'], expiryDate: '2027-03' };

const row = (e, q, l, pr) => ({ e, q, l: l || 0, ...(pr ? { pr } : {}) });
const receive = (q, e, l, pr) => ({ type: 'receive', receive: { q, l: l || 0, e, pr: pr || 0 } });
const count = rows => ({ type: 'count', rows });
const edit = e => ({ type: 'edit', edit: e });
const card = (rows, price) => ({ type: 'card', rows, price });
const S = (name, product, op, more) => ({ name, product, op, ...more });
const cases = [
  S('add_new_month', P(1, {}, two), receive(4, '2028-01')),
  S('add_existing_month', P(1, {}, two), receive(4, '2027-03')),
  S('add_without_date', P(1, {}, two), receive(2, '')),
  S('add_batch_price', P(1, {}, two), receive(2, '2027-03', 0, 5750)),
  S('add_parts_roll_into_pack', P(2, retail, split), receive(1, '2027-03', 9)),
  S('add_to_empty', P(1, { inStock: false }, { qty: 0, loose: 0, counted: true }), receive(5, '2027-05')),
  S('add_legacy_dates', P(1, {}, { qty: 5, counted: true, expiryDates: ['2027-02', '2027-11'], expiryDate: '2027-02' }), receive(2, '2028-04')),
  S('add_no_bt_one_date', P(1, {}, { qty: 5, counted: true, expiryDate: '2027-09', expiryDates: ['2027-09'] }), receive(2, '2028-04')),
  S('add_no_bt_no_date', P(1, {}, { qty: 5, counted: true }), receive(2, '2028-04')),
  S('add_counted_first_time', P(1, {}, { qty: 2, counted: false }), receive(3, '2027-06')),
  S('add_keeps_zero_date', P(1, {}, { qty: 1, counted: true, bt: { '2027_03': { q: 1, l: 0 }, '2027_09': { q: 0, l: 0, d: 1 } }, expiryDates: ['2027-03', '2027-09'], expiryDate: '2027-03' }), receive(1, '2028-01')),
  S('lower', P(1, {}, two), count([row('2027-03', 1), row('2027-08', 1)])),
  S('remove_batch', P(1, {}, two), count([row('2027-08', 2)])),
  S('raise_and_new_batch', P(1, {}, two), count([row('2027-03', 2), row('2027-08', 2), row('2028-02', 1)])),
  S('batch_price_only', P(1, {}, two), count([row('2027-03', 1, 0, 6000), row('2027-08', 2)])),
  S('move_between_months', P(1, {}, two), count([row('2027-03', 2), row('2027-08', 1)])),
  S('count_parts', P(2, retail, split), count([row('2027-03', 0, 7), row('2027-08', 1)])),
  S('count_all_zero', P(1, {}, two), count([row('2027-03', 0), row('2027-08', 0)])),
  S('count_legacy_dates', P(1, {}, { qty: 5, counted: true, expiryDates: ['2027-02', '2027-11'], expiryDate: '2027-02' }), count([row('', 0), row('2027-02', 3), row('2027-11', 1)])),
  S('count_no_bt', P(1, {}, { qty: 5, counted: true }), count([row('2027-07', 4)])),
  S('count_first_time', P(1, {}, { qty: 2, counted: false }), count([row('2027-07', 4)])),
  S('price_only', P(1, {}, two), edit({ price: 6000 })),
  S('price_retail', P(2, retail, split), edit({ price: 7000 })),
  S('price_resets_manual_part', P(2, { ...retail, subPrice: 750, subManual: 5000 }, split), edit({ price: 7000 })),
  S('part_price', P(2, retail, split), edit({ part: 750 })),
  S('price_and_part', P(2, retail, split), edit({ price: 7000, part: 1000 })),
  S('barcode_first', P(1, {}, two), edit({ barcode: '6291041500213' })),
  S('barcode_second', P(1, { barcode: '6291041500213', barcodes: ['6291041500213'] }, two), edit({ barcode: '6291041500220' })),
  S('min_qty', P(1, {}, two), edit({ minQty: 4 })),
  S('min_qty_cleared', P(1, {}, { ...two, minQty: 4 }), edit({ minQty: null })),
  // the stock window of the sales card (pos.js posStockOpen): rows and price
  S('card_counts', P(1, {}, two), card([row('2027-03', 4), row('2027-08', 2)], 5000)),
  S('card_price', P(1, {}, two), card([row('2027-03', 1), row('2027-08', 2)], 6000)),
  S('card_nothing_changed', P(1, {}, two), card([row('2027-03', 1), row('2027-08', 2)], 5000)),
  S('card_first_count', P(1, {}, { ...two, counted: false }), card([row('2027-03', 1), row('2027-08', 2)], 5000)),
  S('card_remove_and_add', P(1, {}, two), card([row('2027-08', 2), row('2028-02', 3)], 5000)),
  S('card_retail_price', P(2, retail, split), card([row('2027-03', 1, 3), row('2027-08', 1)], 7000)),
  S('card_retail_manual_part', P(2, { ...retail, subPrice: 750, subManual: 5000 }, split), card([row('2027-03', 1, 5), row('2027-08', 1)], 7000)),
  S('card_typed_no_rows', P(1, {}, { qty: 5, counted: false }), { type: 'card', rows: [], price: 5000, plain: true, q: 7 }),
  S('card_all_rows_removed', P(1, {}, two), { type: 'card', rows: [], price: 5000, plain: true, q: 4 }),
  S('card_computed_price', P(1, { pricing: 'syndicate' }, two), card([row('2027-03', 1), row('2027-08', 2)], 5250)),
  // the card's +/− buttons: the same quantity added as an undated receive
  S('quick_qty', P(1, {}, { qty: 5, counted: false }), { type: 'quick', dq: 3 }, { quick: 3 }),
  // with batches (the stock list, 31/12/2026): the batches follow the new count
  S('quick_down_batches', P(1, {}, two), { type: 'quick', dq: -2 }, { quick: -2 }),
  S('quick_up_batches', P(1, {}, two), { type: 'quick', dq: 2 }, { quick: 2 }),
  S('quick_to_zero', P(1, {}, two), { type: 'quick', dq: -5 }, { quick: -5 }),
  S('quick_retail', P(2, retail, split), { type: 'quick', dq: -1 }, { quick: -1 }),
  // the item sheet's count window (catalog.js openCountDialog): packs and parts
  S('win_parts', P(2, { ...retail, subType: 'شريط' }, split), { type: 'quick', dq: 1, dl: 4, win: true }, { win: { q: 3, l: 7 } }),
  S('win_parts_carry', P(2, { ...retail, subType: 'شريط' }, split), { type: 'quick', dq: -1, dl: 6, win: true }, { win: { q: 1, l: 9 } }),
  S('win_parts_down', P(2, { ...retail, subType: 'شريط' }, split), { type: 'quick', dq: -2, dl: -3, win: true }, { win: { q: 0, l: 0 } }),
  S('win_plain', P(1, {}, two), { type: 'quick', dq: 4, dl: 0, win: true }, { win: { q: 7, l: 0 } }),
  S('win_first_count', P(1, {}, { ...two, counted: false }), { type: 'quick', dq: 1, dl: 0, win: true }, { win: { q: 4, l: 0 } }),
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
      cloudPub = [copy(sc.product.pub)];
      stockMap = { [sc.product.pub.id]: copy(sc.product.stock) };
      costMap = {};
      rebuildProducts();
      const id = sc.product.pub.id;
      if (sc.op.type === 'card') {
        // the window itself: its page is put in the document, filled, and confirmed
        Swal = { fire: async o => {
          if (!o.preConfirm) return { isConfirmed: true };
          const box = document.createElement('div'); box.innerHTML = o.html; document.body.appendChild(box);
          posStk.rows = copy(sc.op.rows);
          if (sc.op.plain) posStk.q = sc.op.q;
          document.getElementById('psP').value = sc.op.price;
          const value = o.preConfirm(); box.remove();
          return { isConfirmed: !!value, value };
        }, isVisible: () => false, close: () => {}, showValidationMessage: m => { throw new Error(m); } };
        bill = emptyInvoice();   // the window re-allocates the lines of the open bill afterwards
        await posStockOpen(id);
      } else if (sc.win) {
        // the window's own preConfirm is skipped: its value is the boxes and parts typed
        let first = true;
        Swal = { fire: async o => { if (first) { first = false; return { isConfirmed: true, value: sc.win }; } return {}; }, isVisible: () => false, close: () => {} };
        await openCountDialog(id);
      } else if (sc.quick) {
        quickQty(id, sc.quick); clearTimeout(qtyTimers[id]); await flushQty(id);
      } else {
        openFormModal(id);
        const $ = x => document.getElementById(x);
        const op = sc.op;
        if (op.type === 'receive') {
          const r = op.receive, sc0 = fbtSc();
          // an old item with several dates shows them without counts: keep the
          // quantity in a row without a date, as the phone does
          const qty = parseInt($('fQty').value) || 0;
          if (qty > 0 && !formBt.some(b => fbtUnits(b, sc0) > 0)) formBt.unshift({ e: '', q: qty, l: 0 });
          let b = formBt.find(x => (x.e || '') === r.e && (x.pr || 0) === (r.pr || 0));
          if (!b) { b = { e: r.e, q: 0, l: 0, ...(r.pr ? { pr: r.pr } : {}) }; formBt.push(b); }
          const u = (b.q || 0) * sc0 + (sc0 > 1 ? (b.l || 0) : 0) + r.q * sc0 + (sc0 > 1 ? r.l : 0);
          b.q = Math.floor(u / sc0); b.l = sc0 > 1 ? u % sc0 : 0;
          fbtRender();
        } else if (op.type === 'count') {
          formBt = copy(op.rows);
          if (!formBt.some(b => fbtUnits(b, fbtSc()) > 0)) { $('fQty').value = 0; }
          fbtRender();
        } else {
          const e = op.edit;
          if (e.price !== undefined) { $('fPrice').value = e.price; retailAutoPrice(true); }
          if (e.part !== undefined) { const sp = $('fSubPrice'); sp.value = e.part; sp.dataset.manual = '1'; }
          if ('minQty' in e) $('fMinQty').value = e.minQty === null ? '' : e.minQty;
          if (e.barcode) formBarcodes.push(e.barcode);
        }
        await saveFormProduct();
      }
      await wait(600);
      return writes;
    }, sc);
    // the move key is random
    web.forEach(w => { if (w.path.startsWith('pharmacy_moves/')) { w.path = 'pharmacy_moves/KEY'; w.data.key = 'KEY'; } });
    out.push({ name: sc.name, pub: sc.product.pub, stock: sc.product.stock, op: sc.op, web });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'stock_edit.json'), JSON.stringify({ now: NOW, cases: out }) + '\n');
  console.log('stock golden cases:', out.length);
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

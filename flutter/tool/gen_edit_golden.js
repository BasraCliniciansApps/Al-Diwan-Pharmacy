// Golden cases for editing an issued invoice: the REAL web issueInvoice /
// editIssuedInvoice / saveInvoiceEdit / quickEditInvoice_ run in headless Chrome against a recording fake database. Synthetic data only,
// no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_edit_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';
const copy = o => JSON.parse(JSON.stringify(o));

// ---------- synthetic products: {pub, stock, cost} ----------
const P = (id, pub, stock, cost) => ({ pub: { id, name: 'Sale ' + id, price: 1000, ...pub }, stock: { id, ...stock }, cost: cost ? { id, costPrice: cost } : null });
const products = [
  P(1, { price: 1500 }, { qty: 10, counted: true }, 1000),
  P(2, { price: 5000, subCount: 10, subType: 'Strip' }, { qty: 3, loose: 2, counted: true, bt: { '2027_03': { q: 1, l: 2 }, '2027_08': { q: 2, l: 0 } }, expiryDates: ['2027-03', '2027-08'], expiryDate: '2027-03' }, 3500),
  P(3, { price: 12000 }, { qty: 6, counted: true, bt: { '2027_03': { q: 2, l: 0 }, '2027_06~13750': { q: 3, l: 0 }, '2026_10': { q: 1, l: 0 } }, expiryDates: ['2026-10', '2027-03', '2027-06'], expiryDate: '2026-10' }, 9000),
  P(4, { price: 8000, subCount: 8, subType: '8' }, { qty: 4, loose: 0, counted: true, bt: { '2027_05~9600': { q: 1, l: 0 }, '2028_01': { q: 3, l: 0 } }, expiryDates: ['2027-05', '2028-01'], expiryDate: '2027-05' }, 6000),
  P(5, { price: 2500 }, { qty: 2, counted: false, expiryDate: '2027-09' }, 2000),
  P(6, { price: 3000 }, { qty: 5, expiryDates: ['2027-02', '2027-11'], expiryDate: '2027-02' }, 2200),
  P(7, { price: 4000, links: [{ pid: 8, qty: 2 }] }, { qty: 9, counted: true }, 3000),
  P(8, { price: 25000, subCount: 100, subType: 'حبة', name: 'Syringe 100' }, { qty: 2, loose: 40, counted: true }, 15000),
  P(9, { price: 6300, pricing: 'syndicate' }, { qty: 30, counted: true }, 4000),
  P(10, { price: 3100, pricing: 'percent', dlim: 10 }, { qty: 30, counted: true }, 2000),
  P(11, { price: 700, dlim: 5 }, { qty: 1 }, 400),
  P(12, { price: 900, subCount: 4, subType: 'Strip' }, { qty: 0, loose: 3 }, 500),
];
for (let i = 0; i < 17; i++) products.push(P(100 + i, { price: 250 * (i + 1) }, { qty: 5 + i, counted: true }, 100 * (i + 1)));

// ---------- scenarios ----------
const add = (pid, unit, n) => ['add', pid, unit || 'pack', n || 1];
const ROLES = {
  owner: { role: 'owner', perms: {}, name: 'المدير', uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2' },
  seller: { role: 'staff', perms: { sell: true }, name: 'بائع', uid: 'qwSeller01' },
  editor: { role: 'staff', perms: { sell: true, stockEdit: true }, name: 'محرر', uid: 'edUser0001' },
};
// sale: what is sold first; ops: what is done in edit mode; fields: typed before saving
const S = (name, who, sale, ops, extra) => ({ name, who, sale, ops, ...extra });
const E = [];
for (const who of ['owner', 'seller']) {
  E.push(
    S('qty_up_' + who, who, [add(1, 'pack', 2), add(2, 'pack', 1)], [['setQty', 1, 'pack', 5]]),
    S('qty_down_' + who, who, [add(1, 'pack', 4), add(3, 'pack', 3)], [['setQty', 1, 'pack', 1], ['setQty', 3, 'pack', 1]]),
    S('remove_add_' + who, who, [add(1, 'pack', 2), add(9, 'pack', 2)], [['del', 9], add(10, 'pack', 3)]),
    S('batch_change_' + who, who, [add(3, 'pack', 2)], [['batchStep', 3, 'pack', 0, 1]]),
    S('unit_change_' + who, who, [add(2, 'pack', 2), add(1)], [['setUnit', 2, 'pack', 'part']]),
    S('part_more_' + who, who, [add(2, 'part', 5)], [['setQty', 2, 'part', 13]]),
    S('no_change_' + who, who, [add(1, 'pack', 2), add(4, 'part', 11)], []),
    S('not_deducted_' + who, who, [add(1, 'pack', 2)], [['setQty', 1, 'pack', 4]], { noDeduct: true }),
    S('takes_all_back_' + who, who, [add(1, 'pack', 10)], [['setQty', 1, 'pack', 9], add(5)]),
    S('customer_' + who, who, [add(9, 'pack', 2)], [['setQty', 9, 'pack', 3]], { saleFields: { customer: 'زبون', paid: '5000' }, fields: { doctor: 'دكتور  سامي', notes: 'بعد التعديل' } }),
  );
}
E.push(
  S('old_cost_kept', 'owner', [add(1, 'pack', 2), add(2, 'part', 4)], [['setQty', 1, 'pack', 3], add(9)], { newCosts: { 1: 1900, 2: 9000, 9: 4100 } }),
  S('many_17', 'seller', Array.from({ length: 17 }, (_, i) => add(100 + i)), [['setQty', 100, 'pack', 3], ['del', 101]]),
  S('many_16_owner', 'owner', Array.from({ length: 16 }, (_, i) => add(100 + i)), [['setQty', 115, 'pack', 2]]),
  S('editor_bt', 'editor', [add(2, 'pack', 2), add(3, 'pack', 2)], [['setQty', 2, 'pack', 1], ['setQty', 3, 'pack', 4]]),
  S('setup_item', 'owner', [add(1, 'pack', 2)], [add(5, 'pack', 4), ['setQty', 1, 'pack', 3]], { setupMode: true }),
  S('discount_edit', 'owner', [add(1, 'pack', 4), ['discount', 500]], [['setQty', 1, 'pack', 3], ['discount', 250]]),
);
// data edit: what is typed into the form
const data = (name, who, form, extra) => S(name, who, [add(1, 'pack', 2), add(9, 'pack', 2)], [], { form, ...extra });
E.push(
  data('data_names', 'owner', { qeTo: 'شركة', qeCu: ' زبون ', qeDo: 'دكتور  علي', qeNo: 'ملاحظة' }),
  data('data_credit', 'seller', { qeCu: 'زبون', qeDi: '600', qePa: '4000' }, { sale: [add(10, 'pack', 4)] }),
  data('data_paid_up', 'owner', { qePa: '9000' }, { saleFields: { customer: 'زبون', paid: '5000' } }),
  data('data_paid_down', 'seller', { qePa: '2000' }, { saleFields: { customer: 'زبون', paid: '5000' } }),
  data('data_paid_full', 'owner', { qePa: '99999' }, { saleFields: { customer: 'زبون', paid: '5000' } }),
  data('data_date', 'owner', { qeDt: '2026-12-01' }),
);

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
  for (const sc of E) {
    const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block' });
    await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
    const page = await ctx.newPage();
    await page.clock.setFixedTime(new Date(NOW));
    await page.goto(base + '/admin.html', { waitUntil: 'load' });
    await page.waitForTimeout(1200);
    const who = ROLES[sc.who];
    const res = await page.evaluate(async ({ sc, who, seed }) => {
      const copy = o => JSON.parse(JSON.stringify(o));
      const wait = () => new Promise(r => setTimeout(r, 400));
      // ----- recording fake database -----
      const store = new Map(), writes = [];
      const ref = (c, id) => ({ id, path: c + '/' + id, parent: { id: c },
        get: async () => ({ exists: store.has(c + '/' + id), data: () => copy(store.get(c + '/' + id)), metadata: { hasPendingWrites: false } }),
        set: async (data, opts) => { writes.push({ m: opts && (opts.merge || opts.mergeFields) ? 'setMerge' : 'set', path: c + '/' + id, data: copy(data) }); },
        update: async data => { writes.push({ m: 'update', path: c + '/' + id, data: copy(data) }); },
      });
      const fake = {
        collection: c => ({ doc: id => ref(c, String(id)), add: async data => { writes.push({ m: 'add', path: c, data: copy(data) }); } }),
        batch: () => { const q = []; return {
          set: (r, data, opts) => q.push({ m: opts && (opts.merge || opts.mergeFields) ? 'setMerge' : 'set', path: r.path, data: copy(data) }),
          update: (r, data) => q.push({ m: 'update', path: r.path, data: copy(data) }),
          commit: async () => { writes.push(...q); },
        }; },
      };
      const FV = { increment: n => ({ $inc: n }), delete: () => ({ $del: 1 }), serverTimestamp: () => ({ $serverTs: 1 }), arrayUnion: (...a) => ({ $union: a }), arrayRemove: (...a) => ({ $remove: a }) };
      fv = () => FV;
      Swal = { fire: async () => ({ isConfirmed: true }), isVisible: () => false, close: () => {} };
      posBeep = () => {};
      spAltAsk = async () => null;
      const owner = who.role === 'owner';
      db = fake; isFirebaseReady = true; currentUser = { uid: who.uid, email: sc.who + '@demo.invalid' };
      userRole = who.role; userPerms = who.perms; userName = who.name; window.userOrd = owner ? 0 : 3;
      setupMode = !!sc.setupMode; costSplitOn = true;
      localStorage.setItem('diwanDevTag', 'ABC');
      const stocks = {};
      seed.forEach(p => { stocks[p.pub.id] = copy(p.stock); });
      const load = () => {
        cloudPub = seed.map(p => copy(p.pub));
        stockMap = copy(stocks);
        costMap = {}; if (owner) seed.forEach(p => { if (p.cost) costMap[p.pub.id] = copy(p.cost); });
        rebuildProducts();
      };
      load();
      bill = emptyInvoice();
      writeInvoiceFields();
      const run = list => {
        for (const op of list) {
          const [k, ...a] = op;
          if (k === 'add') posAdd(a[0], a[1], a[2]);
          else if (k === 'setQty') posQtySet(a[0] + '|' + a[1], a[2]);
          else if (k === 'setUnit') posSetUnit(a[0] + '|' + a[1], a[2]);
          else if (k === 'batchStep') p2BatchStep(a[0] + '|' + a[1], a[2], a[3]);
          else if (k === 'del') bill.items = bill.items.filter(it => !(it.pid === a[0]));
          else if (k === 'discount') p2SetDisc(a[0]);
        }
      };
      // the form of quickEditInvoice_ is filled as a user would
      Swal = { fire: async o => {
        if (o && o.html && String(o.html).includes('qeTo')) {
          const box = document.createElement('div'); box.innerHTML = o.html; document.body.appendChild(box);
          Object.entries(sc.form || {}).forEach(([id, v]) => { document.getElementById(id).value = v; });
          Swal.showValidationMessage = m => { throw new Error('refused: ' + m); };
          const value = o.preConfirm(); box.remove();
          return { isConfirmed: true, value };
        }
        return { isConfirmed: true };
      }, isVisible: () => false, close: () => {} };
      const applyStock = () => writes.filter(w => w.path.startsWith('pharmacy_stock/')).forEach(w => {
        const id = w.path.split('/')[1];
        const merge = (into, from) => Object.entries(from).forEach(([k, v]) => {
          if (v && v.$del) delete into[k];
          else if (v && v.$inc !== undefined) into[k] = (Number(into[k]) || 0) + v.$inc;
          else if (v && typeof v === 'object' && !Array.isArray(v) && k !== '_su') { if (!into[k] || typeof into[k] !== 'object') into[k] = {}; merge(into[k], v); }
          else into[k] = v;
        });
        merge(stocks[id], w.data); delete stocks[id]._su;
      });
      const stored = id => { const r = copy(writes.filter(w => w.path === 'pharmacy_invoices/' + id).pop().data); delete r._su; return r; };
      // ----- the sale -----
      run(sc.sale);
      Object.assign(bill, sc.saleFields || {});
      if (sc.noDeduct) bill.deduct = false;
      writeInvoiceFields();
      writes.length = 0;
      await issueInvoice(false, true); await wait();
      if (!bill.issued) throw new Error(sc.name + ': the sale was refused');
      applyStock();
      const invoice = stored(bill.id);
      store.set('pharmacy_invoices/' + invoice.id, invoice);
      const stockBefore = copy(stocks);
      // the manager changed costs since
      seed.forEach(p => { const c = (sc.newCosts || {})[p.pub.id]; if (c) p.cost = { id: p.pub.id, costPrice: c }; });
      load();
      bill = copy(invoice);
      writeInvoiceFields();
      writes.length = 0;
      // ----- the edit -----
      if (sc.form) await quickEditInvoice_();
      else {
        editIssuedInvoice();
        if (!bill.editing) throw new Error(sc.name + ': edit mode refused');
        run(sc.ops);
        Object.assign(bill, sc.fields || {});
        writeInvoiceFields();
        await saveInvoiceEdit(false);
      }
      await wait();
      if (!writes.some(w => w.path === 'pharmacy_invoices/' + invoice.id)) throw new Error(sc.name + ': nothing saved');
      const record = stored(invoice.id);
      const moves = writes.filter(w => w.path.startsWith('pharmacy_moves/'));
      const inStock = [...new Set(moves.flatMap(w => w.data.lines.map(l => l.p)))].map(pid => ({ m: 'update', path: 'pharmacy_products/' + pid, data: { inStock: splitProduct(products.find(x => x.id === pid)).pub.inStock } }));
      const rest = writes.filter(w => !/^pharmacy_(products|cost|invoices)\//.test(w.path)).map(copy);
      applyStock();
      return { id: invoice.id, ms: Date.now(), invoice, record, stockBefore, stockAfter: copy(stocks), writes: rest.concat(inStock) };
    }, { sc, who, seed: copy(products) });
    out.push({ name: sc.name, who: { key: sc.who, ...who }, setupMode: !!sc.setupMode, ops: sc.ops, fields: sc.fields || {}, newCosts: sc.newCosts || {}, form: sc.form || null, ...normalize(res) });
    await ctx.close();
  }
  fs.writeFileSync(path.join(OUT, 'edit.json'), JSON.stringify({ now: NOW, products, cases: out }, null, 0) + '\n');
  console.log('edit golden cases:', out.length);
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

// As in gen_sale_golden.js: ids are the run's; products carry only {inStock};
// no cost writes; stock without `id`; logs get the phone's ids.
function normalize(res) {
  const id = res.id, ms = res.ms;
  const scrub = v => {
    if (typeof v === 'string') return /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z$/.test(v) ? '<t>' : v.split(id).join('<inv>');
    if (Array.isArray(v)) return v.map(scrub);
    if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [scrub(k), scrub(x)]));
    return v;
  };
  res.writes = res.writes.map(w => {
    const data = { ...w.data };
    delete data._su;
    if (w.path.startsWith('pharmacy_stock/')) { delete data.id; if (!Object.keys(data).length) return null; }
    if (w.m === 'add') return scrub({ m: 'set', path: w.path + '/e' + ms + '_' + id + '_' + data.productId, data });
    return scrub({ m: w.m, path: w.path, data });
  }).filter(Boolean);
  res.invoice = scrub(res.invoice);
  res.record = scrub(res.record);
  delete res.id;
  return res;
}

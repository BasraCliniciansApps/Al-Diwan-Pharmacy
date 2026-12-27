// Golden cases for «تسديد» on lists: the REAL web puPay and puPaySupplier run in
// headless Chrome; what they would save is recorded. Synthetic data only, no
// network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_list_pay_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00.000Z';

const P = (id, supplier, date, amount, more) => ({ id, supplier, no: 'N-' + id, date, createdTs: date + 'T09:00:00.000Z', items: [{ name: 'x', qty: 1, cost: amount }], returnAmt: '', paid: '', cancelled: false, ...more });
const lists = [
  P('a', 'Sample Store', '2026-10-05', 1000),
  P('b', 'sample store ', '2026-10-01', 5000, { paid: '1000', payments: [{ at: '2026-10-02', amount: 1000 }] }),
  P('c', 'Sample Store', '2026-10-05', 700, { createdTs: '2026-10-05T12:00:00.000Z' }),
  P('d', 'Sample Store', '2026-09-01', 900, { paid: 900 }),
  P('e', 'Sample Store', '2026-09-02', 800, { cancelled: true }),
  P('f', 'Sample Store', '2026-10-07', 2000.5, { returnAmt: 300 }),
  P('g', 'Other', '2026-08-01', 400),
];
const ledger = [{ id: 'r1', kind: 'ret', listId: 'a', supplier: 'Sample Store', amount: 250, date: '2026-10-06' }];
const E = [
  { name: 'supplier_part', supplier: 'Sample Store', input: 4200 },
  { name: 'supplier_exact_first', supplier: 'Sample Store', input: 4000 },
  { name: 'supplier_all', supplier: 'sample store', input: 7150.5 },
  { name: 'supplier_more_than_owed', supplier: 'Sample Store', input: 999999 },
  { name: 'list_part', list: 'b', input: 1500 },
  { name: 'list_with_return', list: 'a', input: 9999 },
  { name: 'list_fraction', list: 'f', input: 0.5 },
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
  for (const sc of E) {
    const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block' });
    await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
    const page = await ctx.newPage();
    await page.clock.setFixedTime(new Date(NOW));
    await page.goto(base + '/admin.html', { waitUntil: 'load' });
    await page.waitForTimeout(1200);
    const saved = await page.evaluate(async ({ sc, lists, ledger }) => {
      localStorage.setItem('diwanPurchasesLocal', JSON.stringify(lists));
      localStorage.setItem('diwanSuppliers', '[]');
      localStorage.setItem('diwanLedgerLocal', JSON.stringify(ledger));
      puAll = []; puSuppliers = []; lgAll = [];
      await puLoad(); await lgLoad();
      const saved = [];
      puSaveRecord = async r => { saved.push({ id: r.id, paid: r.paid, payment: r.payments[r.payments.length - 1] }); };
      puRefreshCurrent = () => {};
      Swal = { fire: async () => ({ isConfirmed: true, value: String(sc.input) }), close: () => {}, isVisible: () => false };
      if (sc.list) await puPay(sc.list); else await puPaySupplier(sc.supplier);
      return saved;
    }, { sc, lists, ledger });
    if (!saved.length) throw new Error(sc.name + ': nothing saved');
    out.push({ ...sc, lists, ledger, saved });
    await ctx.close();
  }
  await browser.close();
  server.close();
  fs.writeFileSync(path.join(OUT, 'list_pay.json'), JSON.stringify(out));
  console.log('wrote', out.length, 'cases');
  for (const c of out) console.log(c.name, c.saved.map(s => s.id + ':' + s.payment.amount + ':' + s.paid).join(' '));
})().catch(e => { console.error(e); process.exit(1); });

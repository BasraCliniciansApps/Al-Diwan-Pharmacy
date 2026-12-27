// Golden cases for «الوارد»: the REAL web puLoad / lgLoad order, puTotalOf,
// puNetOf, puRemaining, puIsBonusOnly, puMonthOf, puSupplierNames, lgBalances
// and renderPuDebt run in headless Chrome. Synthetic data only, no network
// outside this machine, no Firebase.
// Usage: node flutter/tool/gen_purchases_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');

const L = (name, qty, cost, more) => ({ pid: 9000, name, qty, cost, bonus: 0, expiry: '2027-05', batch: '', ...more });
const P = (id, supplier, date, items, more) => ({ id, supplier, no: 'N-' + id, date, createdTs: date + 'T09:00:00.000Z', items, returnAmt: '', paid: '', cancelled: false, ...more });
const R = (id, more) => ({ id, kind: 'ret', date: '2026-11-03', mode: 'rec', ...more });
const Y = (id, supplier, gross, more) => ({ id, kind: 'pay', supplier, gross, date: '2026-11-04', ...more });
const S = (id, name, more) => ({ id, name, phone: '', ...more });

const base = {
  suppliers: [S('s1', 'Sample Store', { phone: '0000 111' }), S('s2', 'مذخر تجريبي'), S('s3', 'Paid Only'), S('s4', 'Nothing Yet', { closed: true })],
  lists: [
    P('p01', 'Sample Store', '2026-10-01', [L('Item A', 10, 1000), L('Item B', 3, 2500)]),
    P('p02', 'sample store ', '2026-10-05', [L('Item A', 5, 1000, { bonus: 2 })], { paid: 2000, payments: [{ at: '2026-10-05', amount: 2000 }] }),
    P('p03', 'مذخر تجريبي', '2026-10-07', [L('Item C', 4, 3000)], { returnAmt: 1500 }),
    P('p04', 'مذخر تجريبي', '2026-10-08', [L('Item C', 2, 3000)], { cash: true, paid: 6000 }),
    P('p05', 'مذخر تجريبي', '2026-10-09', [L('Item C', 9, 3000)], { cancelled: true, paid: 500 }),
    P('p06', 'Sample Store', '2026-10-10', [L('Gift', 0, 0, { bonus: 5 })]),
    P('p07', 'Sample Store', '2026-10-11', [L('Item A', 1, 1000)], { paid: 5000 }),
    P('p08', 'Strings', '2026-10-12', [L('Item D', '3', '1250.5'), L('Item E', '2 boxes', 'x')], { returnAmt: '100', paid: '50.25' }),
    P('p09', 'Strings', '2026-09-30', [L('Item D', 2, 500)], { useEntry: true, createdTs: '2026-11-15T12:00:00.000Z' }),
    P('p10', 'Only Lists', '2026-10-13', [L('Item F', 1, 750)], { no: 'BONUS-1' }),
    P('p11', 'Only Lists', '2026-10-14', [L('Gift', 0, 100, { bonus: 1 })], { stmt: true }),
    P('p12', 'Only Lists', '2026-10-15', [L('Gift', 0, 100, { bonus: 1, ret: 1 })]),
    P('p13', '', '2026-10-16', [L('Item G', 2, 400)]),
    P('p14', 'Sample Store', '2026-10-10', [L('Item A', 2, 1000)], { createdTs: '2026-10-10T11:00:00.000Z', returnAmt: 9999 }),
  ],
  ledger: [
    R('r1', { listId: 'p01', supplier: 'Sample Store', amount: 1200 }),
    R('r2', { listId: 'p01', supplier: 'Sample Store', amount: '300', mode: 'unrec' }),
    R('r3', { listId: 'p03', supplier: 'مذخر تجريبي', amount: 700, del: true }),
    R('r4', { supplier: 'SAMPLE STORE', amount: 450 }),
    R('r5', { listId: '', supplier: 'مذخر تجريبي', amount: 100 }),
    R('r6', { listId: 'p05', supplier: 'مذخر تجريبي', amount: 40 }),
    R('r7', { listId: 'gone', supplier: 'Sample Store', amount: 60 }),
    Y('y1', 'sample store', 4000, { disc: 100 }),
    Y('y2', 'Paid Only', 2500),
    Y('y3', 'مذخر تجريبي', '1000', { del: true }),
    Y('y4', 'Unknown Name', 800),
    { id: 'c1', kind: 'close', month: '2026-09' },
    { id: 'v1', kind: 'recv', supplier: 'Sample Store', amount: 999 },
  ],
};
const E = [
  { name: 'all', ...base },
  { name: 'payments_beyond_lists', suppliers: [S('s1', 'A')], lists: [P('a', 'A', '2026-10-01', [L('x', 1, 100)])], ledger: [Y('y', 'A', 900)] },
  { name: 'records_only', suppliers: [S('s1', 'A', { closed: true })], lists: [], ledger: [] },
  { name: 'empty', suppliers: [], lists: [], ledger: [] },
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
    await page.goto(base + '/admin.html', { waitUntil: 'load' });
    await page.waitForTimeout(1200);
    const res = await page.evaluate(async sc => {
      localStorage.setItem('diwanPurchasesLocal', JSON.stringify(sc.lists));
      localStorage.setItem('diwanSuppliers', JSON.stringify(sc.suppliers));
      localStorage.setItem('diwanLedgerLocal', JSON.stringify(sc.ledger));
      puAll = []; puSuppliers = []; lgAll = [];
      await puLoad(); await lgLoad();
      renderPuDebt();
      const debt = [...document.querySelectorAll('#puDebtList .pu-group')].map(g => ({ name: g.querySelector('.pu-group-h b').textContent, owed: g.querySelector('.pu-group-h span').textContent }));
      const b = lgBalances();
      return {
        order: puAll.map(r => r.id),
        results: puAll.map(r => ({ id: r.id, total: puTotalOf(r), net: puNetOf(r), remaining: puRemaining(r), bonusOnly: !!puIsBonusOnly(r), month: puMonthOf(r), returns: puNum(r.returnAmt) + lgLinkedRet(r.id, 'all') })),
        names: puSupplierNames().slice().sort(),
        debt, owedTotal: document.querySelector('#puDebtSummary b').textContent,
        balances: b.map(x => ({ name: x.name, buy: x.buy, ret: x.ret, paid: x.paid, disc: x.disc, bal: x.bal })),
      };
    }, sc);
    if (res.order.length !== sc.lists.length) throw new Error(sc.name + ': the web did not load the lists');
    out.push({ name: sc.name, suppliers: sc.suppliers, lists: sc.lists, ledger: sc.ledger, ...res });
    await ctx.close();
  }
  await browser.close();
  server.close();
  fs.writeFileSync(path.join(OUT, 'purchases.json'), JSON.stringify(out));
  console.log('wrote', out.length, 'cases');
  const a = out[0];
  console.log(JSON.stringify({ debt: a.debt, total: a.owedTotal, balances: a.balances, lists: a.results.map(l => [l.id, l.total, l.net, l.remaining, l.bonusOnly, l.month]) }));
})().catch(e => { console.error(e); process.exit(1); });

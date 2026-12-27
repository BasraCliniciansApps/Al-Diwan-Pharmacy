// Golden cases for «الزبائن والتسديد»: the REAL web customers.js, invoice.js
// (invTotalOf, invRemaining, payDebt) and invsync.js (invNewPay, invMergePay)
// run in headless Chrome. Synthetic data only, nothing leaves this machine.
// Usage: node flutter/tool/gen_customers_golden.js   (needs `playwright`)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');

let seed = 11;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const pick = a => a[Math.floor(rnd() * a.length)];

const NAMES = ['أحمد', '  أحمد  ', 'بشرى   علي', 'بشرى علي', 'جمال', 'زينب', 'Sample Person', 'sample  person', '', null];
function invoices(n) {
  const out = [];
  for (let i = 0; i < n; i++) {
    const items = Array.from({ length: 1 + Math.floor(rnd() * 3) }, () => ({ qty: pick([1, 2, 3, '2', 0.5]), price: pick([250, 1000, 1500, '3000', 999.5, 12750]) }));
    const b = { id: 'g' + i, no: 'INV-' + i, issued: rnd() > .05, items, date: pick(['2026-10-01', '2026-11-05', '2026-11-05', '2026-12-20']), issuedTs: `2026-12-${String(1 + (i % 28)).padStart(2, '0')}T0${i % 10}:00:00.000Z` };
    const name = pick(NAMES); if (name !== null) b.customer = name; else if (rnd() < .5) b.to = pick(['جمال', 'زينب']);
    if (rnd() < .3) b.discount = pick([0, 100, '250', 999999, -5, '']);
    const paid = pick(['', null, '0', '500', 1000, '1500', 999.5, 4000, 100000]); if (rnd() < .9) b.paid = paid;
    if (rnd() < .1) b.cancelled = true;
    if (typeof b.paid === 'number' && b.paid > 0 && rnd() < .7) b.payments = [{ pid: 'p' + i, at: pick(['2026-10-01', '2026-11-05', '2026-12-25']), amount: pick([250, 500, 0]), by: pick(['', 'المدير', 'بائع']) }];
    out.push(b);
  }
  return out;
}
const sets = [invoices(12), invoices(30), invoices(60), [
  { id: 'a', no: 'A', issued: true, customer: 'جمال', date: '2026-10-01', issuedTs: '1', items: [{ qty: 3, price: 0.1 }], paid: '0' },
  { id: 'b', no: 'B', issued: true, customer: 'جمال', date: '2026-10-02', issuedTs: '2', items: [{ qty: 1, price: 1000.55 }], paid: '0.4' },
  { id: 'c', no: 'C', issued: true, customer: 'جمال', date: '2026-10-03', issuedTs: '3', items: [{ qty: 2, price: 5000 }], paid: '5000' },
]];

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
  const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block' });
  await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
  const page = await ctx.newPage();
  await page.clock.setFixedTime(new Date('2026-12-26T09:00:00Z'));
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForTimeout(2000);
  const out = await page.evaluate(async sets => {
    const copy = o => JSON.parse(JSON.stringify(o));
    const saved = [];
    saveInvoiceRecord = async (b, opt) => { saved.push({ id: b.id, paid: b.paid, pay: opt.pay.amount }); };
    renderDebt = () => {}; cuDetailRender = () => {}; cuBadge = () => {};
    Prog.start = () => ({ tick() {}, ok() {}, fail(a, b) { throw new Error(b); } });
    const answers = [];
    Swal.fire = async () => answers.shift() || { isConfirmed: false };
    const load = set => { billAll = copy(set).sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt))); };
    const res = [];
    for (const set of sets) {
      load(set);
      const c = { invoices: set, rows: set.map(b => ({ total: invTotalOf(b), remaining: invRemaining(b) })), lists: [], groups: [] };
      cuEnsureDom();
      for (const [seg, q] of [['owe', ''], ['all', ''], ['all', 'ja'], ['all', ' SAMPLE   per'], ['owe', 'أح']]) {
        cuSeg = seg; cuQ = q; cuListRender(true);
        c.lists.push({ all: seg === 'all', q, keys: cuKeys.slice() });
      }
      for (const [key, g] of cuGroups()) {
        const gr = { key, name: g.name, ids: g.invs.map(b => b.id), owed: g.owed, total: g.total, last: g.last, stmt: cuStmt(g).map(x => ({ date: x.date, kind: x.kind, no: x.no, debit: x.debit, credit: x.credit, bal: x.bal })), pay: [] };
        for (const input of [String(g.owed), '100', '750.555', String(g.owed + 5000), String(cuR2(g.owed / 3)), '0', '-4']) {
          if (!(g.owed > 0)) break;
          load(set); cuCur = key; saved.length = 0;
          answers.push({ isConfirmed: true, value: input }, { isConfirmed: true });
          await cuPay(); answers.length = 0;
          gr.pay.push({ input, parts: saved.map(x => ({ id: x.id, take: x.pay, paid: x.paid })) });
        }
        load(set);
        c.groups.push(gr);
      }
      c.single = [];
      for (const b of set.filter(x => invRemaining(x) > 0).slice(0, 8)) {
        for (const input of ['1', '250.25', String(invRemaining(b) + 10)]) {
          load(set); saved.length = 0;
          answers.push({ isConfirmed: true, value: input });
          await payDebt(b.id); answers.length = 0;
          c.single.push({ id: b.id, input, take: saved.length ? saved[0].pay : 0 });
        }
      }
      res.push(c);
    }
    userName = 'بائع'; userRole = 'staff'; currentUser = { uid: 'sellerUid0001' };
    const rec = invNewPay(1500); rec.pid = '<pid>';
    const merge = [];
    for (const paid of ['5000', 5000, '0', '250.5']) {
      const inv = { id: 'm', paid, payments: [{ pid: 'x', amount: 100 }] };
      const pend = [{ pay: { pid: 'x', amount: 100 } }, { pay: { pid: 'y', amount: 2000 } }, { pay: { pid: 'z', amount: 0.5 } }];
      merge.push({ invoice: inv, pending: pend.map(p => p.pay), paid: invMergePay(inv, pend).paid, count: invMergePay(inv, pend).payments.length });
    }
    return { sets: res, record: rec, merge };
  }, sets);
  fs.writeFileSync(path.join(OUT, 'customers.json'), JSON.stringify(out) + '\n');
  await browser.close(); server.close();
  console.log('customers golden:', out.sets.length, 'sets,', out.sets.reduce((s, c) => s + c.groups.length, 0), 'groups');
})().catch(e => { console.error(e); process.exit(1); });

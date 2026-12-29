// Golden cases for «سجل الطلبيات» and the hub of «السجلات»: the REAL web
// lgStmtData, lgRowLabel, lgRenderCloseBar's sum and lgRenderHub's badges,
// run in headless Chrome. Nothing is written.
// Synthetic data only, no network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_stmt_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';


const at = d => d + 'T09:00:00.000Z';
const L = (n, supplier, date, x, items) => ({ id: 'pu' + n, supplier, no: 'A-' + n, date, createdTs: at(date), items: items || [{ pid: 1, name: 'Item 1', qty: 2, cost: 1000 }], ...x });
const R = (id, x) => ({ id, kind: 'ret', mode: 'net', supplier: 'Sample Store', amount: 500, date: '2026-12-05', createdTs: at('2026-12-05'), items: [], ...x });
const LISTS = [
  L(1, 'Sample Store', '2026-12-20', { seq: 2 }), L(2, 'مذخر تجريبي', '2026-12-02', { seq: 1, returnAmt: 300 }), L(3, 'Sample Store', '2026-12-02', { seq: 3, createdTs: at('2026-12-01') }),
  L(4, 'Beta', '2026-11-15'), L(5, 'Sample Store', '2026-12-10', { cancelled: true }), L(6, 'Sample Store', '2026-12-11', { cash: true }),
  L(7, 'Alpha', '2026-12-12', {}, [{ pid: 2, name: 'Item 2', qty: 0, bonus: 3, cost: 1000 }]), L(8, 'Alpha', '2026-12-31', { useEntry: true, createdTs: '2027-01-02T08:00:00.000Z' }),
  L(9, 'alpha', '2026-12-08', { ord_stmt: 1 }), L(10, 'Sample Store', '2026-10-03', { stmt: true }),
];
const rets = [
  R('r1', { listId: 'pu1', amount: 700, cnNo: 'CN-1' }), R('r2', { reason: 'تالف' }), R('r3', { mode: 'unrec', deductMonth: '2026-12', listId: 'pu4', listNo: 'A-4', amount: 900 }),
  R('r4', { mode: 'unrec', date: '2026-11-03', amount: 400 }), R('r5', { date: '2026-11-25', del: true }), R('r6', { supplier: 'Beta', date: '2026-12-02', ord_stmt: 2, cnNo: 'CN-9', reason: '' }),
  { id: 'close-2026-11', kind: 'close', month: '2026-11' }, { id: 'b1', kind: 'bimp' }, { id: 'b2', kind: 'bimp', linkRid: 'x' },
];
const cases = [];
for (const ord of ['manual', 'date', 'seq']) for (const group of [false, true]) {
  cases.push({ name: `dec_${ord}_${group ? 'grouped' : 'flat'}`, from: '2026-12', to: '2026-12', sup: '', group, ord });
}
cases.push({ name: 'dec_one_supplier', from: '2026-12', to: '2026-12', sup: 'sample store', group: false, ord: 'manual' });
cases.push({ name: 'year', from: '2026-01', to: '2026-12', sup: '', group: false, ord: 'manual' });
cases.push({ name: 'year_grouped_seq', from: '2026-01', to: '2026-12', sup: '', group: true, ord: 'seq' });
cases.push({ name: 'nov', from: '2026-11', to: '2026-11', sup: '', group: false, ord: 'date' });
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
  const ctx = await browser.newContext({ timezoneId: 'Asia/Baghdad', locale: 'en-US', serviceWorkers: 'block' });
  await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
  const page = await ctx.newPage();
  await page.clock.setFixedTime(new Date(NOW));
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForTimeout(1200);
  const web = await page.evaluate(({ cases, lists, ledger }) => {
    const copy = o => JSON.parse(JSON.stringify(o));
    puAll = copy(lists).sort((a, b) => String(b.date).localeCompare(String(a.date)) || String(b.createdTs).localeCompare(String(a.createdTs)));
    lgAll = copy(ledger);
    puSuppliers = [{ name: 'Sample Store' }, { name: 'zeta' }];
    products = [{ id: 1, name: 'Item 1' }];
    const out = cases.map(c => {
      $b('puOrd').value = c.ord;
      const d = lgStmtData(c.from, c.to, c.sup, c.group);
      return { ...c, rows: d.rows.map(x => ({ t: x.t, m: x.m, id: (x.r || x.ev).id, sup: x.sup, no: x.no, total: x.total, ret: x.ret, net: x.net, label: lgRowLabel(x), subs: (x.subs || []).map(e => e.id) })), sum: d.sum };
    });
    const unrec = ['2026-10', '2026-11', '2026-12'].map(m => [m, lgRets().filter(e => e.mode === 'unrec' && ((e.listId && (puAll.find(r => r.id === e.listId) ? puMonthOf(puAll.find(r => r.id === e.listId)) : lgMonthOfDate(e.date)) === m) || (!e.listId && lgMonthOfDate(e.date) === m))).reduce((s, e) => s + puNum(e.amount), 0)]);
    lsSet(LG_LS.days, '20');
    const pend = lgRets().filter(e => lgStatus(e) === 'pending').length, late = lgRets().filter(e => lgStatus(e) === 'pending' && lgDaysSince(e.date) > lgDays()).length;
    const badges = { pending: pend, late, unrec: lgRets().filter(e => e.mode === 'unrec').reduce((s, e) => s + puNum(e.amount), 0), blink: blAll().filter(e => !(e.linkRid || e.rep)).length, unify: unRows().filter(g => g.state !== 'ok').length };
    return { cases: out, unrec, badges, names: puSupplierNames() };
  }, { cases, lists: LISTS, ledger: rets });
  fs.writeFileSync(path.join(OUT, 'stmt.json'), JSON.stringify({ now: NOW, days: 20, lists: LISTS, ledger: rets, ...web }) + '\n');
  console.log('statement golden cases:', web.cases.length, web.cases.map(c => c.rows.length).join(' '), JSON.stringify(web.badges), web.names.join('|'));
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

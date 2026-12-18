// Expenses/profit and customers golden (M5a): the web functions run in Node (V8).
// Usage: node tools/desktop/m11_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), out = process.argv[4] || path.join(__dirname, '../../build/m11');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
const FILES = eval(fs.readFileSync(path.join(__dirname, 'm10_golden.js'), 'utf8').match(/const FILES = (\[.*?\])\.filter/)[1]).concat(['customers.js', '_m11.js']).filter(f => fs.existsSync(L + f));
const mk = () => {
  const ctx = { console, Promise, JSON, Math, Date }; vm.createContext(ctx);
  for (const f of FILES) vm.runInContext(fs.readFileSync(L + f, 'utf8'), ctx, { filename: f });
  vm.runInContext(`__m1FixDate(${fx.fixMs})`, ctx);
  ctx.__a = JSON.stringify(fx.pub); ctx.__b = JSON.stringify(fx.stock); ctx.__c = JSON.stringify(fx.cost); ctx.__m = JSON.stringify(fx.meta);
  vm.runInContext('__m1Set(__a,__b,__c,true)', ctx); vm.runInContext('__m1Meta(__m)', ctx);
  return ctx;
};
let seed = 99; const rnd = n => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed % n; };
const today = new Date(fx.fixMs), iso = back => { const d = new Date(today.getTime() - back * 864e5); return d.toISOString().slice(0, 10); };
const names = ['زبون أ', 'زبون ب', ''];
const bills = [];
for (let i = 0; i < 160; i++) {
  const items = []; for (let k = 0; k <= rnd(3); k++) { const p = fx.pub[rnd(300)], price = (rnd(40) + 1) * 250; items.push({ pid: p.id, name: p.name, qty: rnd(3) + 1, price, cost: rnd(5) === 0 ? 0 : Math.round(price * (60 + rnd(55)) / 100) }); }
  const sub = items.reduce((s, x) => s + x.qty * x.price, 0), discount = rnd(6) === 0 ? 250 : 0, total = sub - discount, date = iso(rnd(120));
  const b = { id: 'b' + i, no: 'INV-' + (1000 + i), date, issued: true, issuedTs: Date.parse(date + 'T00:00:00Z') + rnd(80000) * 1000, items, discount, total, customer: names[rnd(names.length)], by: rnd(2) ? 'المدير' : 'موظف', paid: '' };
  if (b.customer && rnd(3) === 0) { b.paid = Math.floor(total / 2 / 250) * 250; if (rnd(3) === 0) b.payments = [{ at: date, amount: Math.min(250, b.paid), by: 'المدير' }]; }
  if (rnd(20) === 0) b.cancelled = true;
  bills.push(b);
}
const cats = ['إيجار', 'رواتب', 'كهرباء وماء', 'أخرى', 'سحوبات المالك'];
const expenses = []; for (let i = 0; i < 30; i++) expenses.push({ id: 'ex' + i, date: iso(rnd(100)), cat: cats[rnd(cats.length)], amount: (rnd(200) + 1) * 500, note: i % 3 ? '' : 'ملاحظة', type: i % 7 === 0 ? 'fixed' : '', ts: iso(rnd(100)) + 'T10:00:00.000Z', upd: '2026-01-01T00:00:00.000Z', by: 'المدير', ...(i === 5 ? { del: true } : {}) });
const data = { role: 'owner', uname: 'المدير', uid: 'owner', expenses, bills, ledger: [], purchases: [], suppliers: [] };
const J = JSON.stringify, cases = [], res = [];
const month = iso(0).slice(0, 7), day = bills[0].date, year = +iso(0).slice(0, 4);
const run = async (c) => {
  const ctx = mk(); ctx.__d = J(data); vm.runInContext('__m11Data(__d)', ctx); ctx.__a = J(c.args);
  const v = vm.runInContext(`${c.fn}(...JSON.parse(__a))`, ctx);
  if (!c.wait) return String(v);
  await new Promise(r => setTimeout(r, 5));
  return vm.runInContext('__m4Result()', ctx);
};
const step = async (fn, q, wait) => { const c = { fn, args: [J(q)], wait: !!wait }; cases.push(c); const o = await run(c); res.push(o); return JSON.parse(o); };
(async () => {
  for (const q of [{ mode: 'month', val: month }, { mode: 'day', val: day }, { mode: 'year', val: String(year) }, { mode: 'month', val: '2001-01' }]) { await step('__m11Rep', q); await step('__m11Health', q); }
  await step('__m11Mk', {}); await step('__m11Mk', { ls: { diwanMkCfg: '{"ex":true,"th":20}' } });
  for (const q of [{ year }, { year: year - 1 }, { year, ls: { diwanYrCalc: '{"margin":25,"monthly":500000,"close":"cost"}' } }]) await step('__m11Yr', q);
  for (const q of [{ year }, { year, ls: { diwanYrAdj: '{"mMin":12,"mFree":30,"close":"est"}' } }]) await step('__m11Adj', q);
  for (const n of [7, 30, 90]) await step('__m11Dash', { n });
  await step('__m11Set', { which: 'yr', k: 'monthly', v: 100 }); await step('__m11CatOp', { add: 'تصنيف جديد' }); await step('__m11CatOp', { del: 'أخرى', check: 'رواتب' });
  const list = await step('__m11Cus', {}); await step('__m11Cus', { all: true }); await step('__m11Cus', { all: true, q: 'أ' });
  for (const r of list.rows.slice(0, 3)) await step('__m11CusOne', { key: r.key });
  const k = list.rows[0];
  for (const amount of [250, k.owed, k.owed + 999999]) { await step('__m11CusPlan', { key: k.key, amount }); await step('__m11Op', { kind: 'pay', key: k.key, amount }, true); }
  await step('__m11Op', { kind: 'save', e: { date: iso(1), cat: 'إيجار', amount: 75000, note: 'x', type: '' } }, true);
  await step('__m11Op', { kind: 'save', e: { id: 'ex2', date: iso(2), cat: 'تصنيف مستحدث', amount: 1000, note: '', type: 'var' } }, true);
  await step('__m11Op', { kind: 'del', id: 'ex3' }, true);
  fs.writeFileSync(path.join(out, 'data.json'), J(data));
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rs = res.map(x => { try { return JSON.parse(x) || {}; } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rs.filter(r => r.err).length);
  rs.forEach((r, i) => { const q = JSON.parse(cases[i].args[0]); if (r.err) console.log(i, cases[i].fn, String(r.err).slice(0, 400)); else if (cases[i].fn === '__m11Op') console.log(i, q.kind, (r.docs || []).map(d => d.op + ':' + d.id).join()); });
  cases.forEach((c, i) => {
    if (c.fn !== '__m11CusPlan') return;
    const want = rs[i].plan.map(x => x.id).join(), got = (rs[i + 1].docs || []).map(d => d.id).join();
    if (want !== got) { console.log('FAIL pay plan', want, 'saved', got); process.exitCode = 1; }
  });
  if (!rs.some(r => (r.docs || []).filter(d => d.op === 'pay').length > 1)) { console.log('FAIL no multi-invoice payment case'); process.exitCode = 1; }
  const at = (fn) => rs[cases.findIndex(c => c.fn === fn)];
  console.log('rep', J({ n: at('__m11Rep').n, sales: at('__m11Rep').sales, net: at('__m11Rep').net, exps: at('__m11Rep').exps.length }));
  for (const fn of ['__m11Health', '__m11Mk', '__m11Yr', '__m11Adj']) console.log(fn, at(fn).blocks.map(b => b.t + (b.rows ? b.rows.length : '')).join());
  console.log('cus', list.count, list.owed);
})();

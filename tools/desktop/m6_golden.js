// Ledger golden (M3 batch 3): bonus / bonus requests / bonus linking / unify / pharmacy transfers run by the web's own functions in Node (V8).
// Usage: node tools/desktop/m6_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), m3 = process.argv[3] || path.join(__dirname, '../../build/m3'), out = process.argv[4] || path.join(__dirname, '../../build/m6');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
const g3 = JSON.parse(fs.readFileSync(path.join(m3, 'golden.json'), 'utf8')).map(x => JSON.parse(x));
const seen = new Set(), recs = [];
for (const x of g3) if (x.rec && !x.rec.cancelled && !seen.has(x.rec.id)) { seen.add(x.rec.id); recs.push(x.rec); if (recs.length >= 14) break; }
let seed = 4242; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const FILES = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', 'blink.js', 'unify.js', '_cases.js', '_m1.js', '_m2.js', '_m3.js', '_m4.js', 'pullrep.js','_m5.js','_m6.js'].filter(f => fs.existsSync(L + f));
const mk = () => {
  const ctx = { console, Promise, JSON, Math, Date }; vm.createContext(ctx);
  for (const f of FILES) vm.runInContext(fs.readFileSync(L + f, 'utf8'), ctx, { filename: f });
  vm.runInContext(`__m1FixDate(${fx.fixMs})`, ctx);
  ctx.__a = JSON.stringify(fx.pub); ctx.__b = JSON.stringify(fx.stock); ctx.__c = JSON.stringify(fx.cost); ctx.__m = JSON.stringify(fx.meta);
  vm.runInContext('__m1Set(__a,__b,__c,true)', ctx); vm.runInContext('__m1Meta(__m)', ctx);
  return ctx;
};
const run = async (c) => {
  const ctx = mk(); ctx.__a = JSON.stringify(c.args);
  const v = vm.runInContext(`${c.fn}(...JSON.parse(__a))`, ctx);
  if (!c.wait) return String(v);
  await new Promise(r => setTimeout(r, 5));
  return vm.runInContext('__m4Result()', ctx);
};
const J = JSON.stringify;
const ctxL = (ledger, extra) => ({ puAll: recs, suppliers: [], ledger: ledger || [], answers: { 'الكمية أكبر من الموجود في المخزن': true }, days: 30, ...(extra || {}) });
const P = i => fx.pub[i % fx.pub.length];
const cases = [], res = [];
const add = (fn, args, wait) => cases.push({ fn, args, wait: !!wait });
(async () => {
  const reasons = ['منتهي الصلاحية', 'تالف', 'كسر', 'تلف تخزين', 'أخرى'];
  const eevs = [];
  for (let i = 0; i < 12; i++) {
    const lines = [];
    for (let k = 0; k < 1 + (i % 3); k++) { const p = P(i * 3 + k); lines.push({ pid: p.id, name: p.name, qty: 1 + Math.floor(rnd() * 4), cost: 500 * (1 + Math.floor(rnd() * 20)), expiry: rnd() < 0.4 ? '2026-0' + (1 + (i % 9)) : '', ...(rnd() < 0.15 ? { unit: 'part' } : {}) }); }
    if (i === 10) lines.length = 0;
    const d = { evId: 'lgxev' + i, reason: reasons[i % 5], date: i < 8 ? '2026-12-1' + (i % 9) : '2026-1' + (i % 3) + '-05', note: i % 4 === 0 ? 'ملاحظة' : '', stock: i % 5 !== 4, lines };
    add('__m6Esave', [J(d), J(ctxL([]))], true);
  }
  for (const c of cases) { const o = await run(c); res.push(o); const r = JSON.parse(o); (r.evs || []).forEach(e => { if (e.kind === 'exp') eevs.push(e); }); }
  const n0 = cases.length;
  const lg = eevs.slice(); const cx = ctxL(lg);
  for (const q of [{ type: 'month', month: '2026-12' }, { type: 'month', month: '2026-12', why: 'تالف' }, { type: 'year', year: '2026' }, { type: 'all' }, { type: 'month', month: '2026-01' }, { type: 'year', year: '2026', why: 'كسر' }]) add('__m6Exp', [J(cx), J(q)], false);
  eevs.slice(0, 7).forEach((e, i) => add('__m4Go', ['lgDelEvent', J([e.id]), J({ ...cx, answers: { 'حذف هذا السجل؟': true }, input: i % 2 })], true));
  add('__m4Go', ['lgDelEvent', J(['nope']), J({ ...cx })], true);
  // financial summary
  const bills = [];
  for (let i = 0; i < 40; i++) { const its = []; for (let k = 0; k < 1 + (i % 3); k++) { const p = P(i + k); its.push({ pid: p.id, name: p.name, qty: 1 + (i % 4), price: 1000 * (2 + k + (i % 5)), cost: (i % 7 === 3) ? 0 : 600 * (2 + k) }); } bills.push({ id: 'b' + i, no: i + 1, issued: i % 11 !== 5, cancelled: i % 13 === 7, date: '2026-' + String(1 + (i % 12)).padStart(2, '0') + '-1' + (i % 9), discount: i % 6 === 0 ? 500 : 0, items: its }); }
  const fin = { id: 'finset', kind: 'finset', margin: 25, byYear: { 2025: { closing: 90000000 }, 2026: { opening: 80000000, closing: 100000000, incUnrec: true, incXfer: false, incDisc: true } } };
  const cs = ctxL(lg.concat([fin]));
  for (const y of [2026, 2025, 2024]) add('__m6Sum', [J(cs), J({ year: y, bills })], false);
  add('__m6Sum', [J(ctxL(lg)), J({ year: 2026, bills: [] })], false);
  [['margin', 30], ['opening', 70000000], ['closing', ''], ['incUnrec', false], ['incXfer', true], ['incDisc', false]].forEach(([k, v]) => add('__m4Go', ['lgFinSaveField', J([2026, k, v]), J({ ...cs })], true));
  add('__m4Go', ['lgFinSaveField', J([2027, 'opening', 5000]), J({ ...ctxL(lg) })], true);
  // withdrawals report
  const pi = JSON.parse(await run({ fn: '__m6PullInit', args: [J(cx)] }));
  add('__m6PullInit', [J(cx)], false);
  for (const b of pi.brands.slice(0, 4)) {
    add('__m6PullItems', [b, J(cx)], false);
    const its = JSON.parse(await run({ fn: '__m6PullItems', args: [b, J(cx)] }));
    add('__m6PullRows', [b, J(its.map(x => x.pid)), '', J(cx)], false);
    add('__m6PullRows', [b, J(its.slice(0, 2).map(x => x.pid)), pi.years[0] || '2026', J(cx)], false);
  }
  add('__m6PullRows', ['', J([]), '', J(cx)], false);
  for (let i = n0; i < cases.length; i++) res.push(await run(cases[i]));
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rr = res.map(x => { try { return JSON.parse(x); } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rr.filter(x => x.err).length, 'warn', rr.filter(x => x.warn).length, 'evs', rr.filter(x => (x.evs || []).length).length, 'entries>0', rr.filter(x => (x.entries || []).length).length, 'brands', pi.brands.length, 'years', pi.years.join());
  rr.forEach((x, i) => { if (x.err) console.log(i, cases[i].fn, String(x.err).slice(0, 300)); });
})();

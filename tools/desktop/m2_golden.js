// Sale-math golden: deterministic bills over the M1 fixture, evaluated by the web logic in Node (V8).
// Usage: node tools/desktop/m2_golden.js <m1Dir> <outDir>   (m1Dir has fixture.json from m1_golden.js)
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), out = process.argv[3] || path.join(__dirname, '../../build/m2');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
let seed = 777; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const mk = owner => {
  const ctx = { console, Promise, JSON, Math, Date }; vm.createContext(ctx);
  for (const f of ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', '_m1.js', '_m2.js']) vm.runInContext(fs.readFileSync(L + f, 'utf8'), ctx, { filename: f });
  vm.runInContext(`__m1FixDate(${fx.fixMs})`, ctx);
  ctx.__a = JSON.stringify(fx.pub); ctx.__b = JSON.stringify(fx.stock); ctx.__c = JSON.stringify(fx.cost); ctx.__m = JSON.stringify(fx.meta);
  vm.runInContext(`__m1Set(__a, __b, __c, ${owner})`, ctx); vm.runInContext('__m1Meta(__m)', ctx);
  return ctx;
};
const cases = [];
for (let n = 0; n < 150; n++) {
  const owner = n % 5 !== 4, items = [], k = 1 + Math.floor(rnd() * 5);
  for (let i = 0; i < k; i++) {
    const p = fx.pub[Math.floor(rnd() * fx.pub.length)], part = p.subCount > 1 && rnd() < 0.5;
    items.push({ pid: p.id, unit: part ? 'part' : 'pack', qty: 1 + Math.floor(rnd() * (part ? 14 : 6)), priceMul: rnd() < 0.15 ? 0.9 : 1 });
  }
  const disc = rnd() < 0.5 ? '' : String(Math.floor(rnd() * 20) * 250), paid = rnd() < 0.3 ? String(Math.floor(rnd() * 30) * 500) : '';
  cases.push({ owner, items, discount: disc, paid });
}
const ctxs = { true: mk(true), false: mk(false) };
const buildBill = (ctx, c) => {
  ctx.__raws = [];
  const items = c.items.map(s => { ctx.__p = s.pid; ctx.__u = s.unit; const raw = vm.runInContext('__m2Item(__p,__u)', ctx); const it = JSON.parse(raw); ctx.__raws.push(raw); it.qty = s.qty; if (s.priceMul !== 1) it.price = Math.round((parseFloat(it.price) || 0) * s.priceMul); return it; });
  return { id: 'T', no: 'INV-1AAA-0001', items, discount: c.discount, paid: c.paid, deduct: true, issued: false, date: '2026-12-17' };
};
const res = cases.map(c => {
  const ctx = ctxs[c.owner]; const bill = buildBill(ctx, c);
  ctx.__j = JSON.stringify(bill);
  const ev = vm.runInContext('__m2Eval(__j)', ctx);
  // issue on a fresh context so stock mutations don't leak between cases
  const fresh = mk(c.owner); fresh.__j = ctx.__j;
  const iss = vm.runInContext('__m2Issue(__j)', fresh);
  fresh.__k = JSON.stringify(JSON.parse(iss).bill);
  const can = vm.runInContext('__m2Cancel(__k)', fresh);
  const elig = vm.runInContext('__m2Eligible(__j)', fresh);
  // edit: issue, then change first line qty +1 and clear discount
  const f3 = mk(c.owner); f3.__j = ctx.__j;
  const iss3 = JSON.parse(vm.runInContext('__m2Issue(__j)', f3));
  const nb = JSON.parse(JSON.stringify(iss3.bill)); nb.items[0].qty = (parseFloat(nb.items[0].qty) || 0) + 1; nb.discount = '';
  f3.__old = JSON.stringify(iss3.bill); f3.__new = JSON.stringify(nb);
  const ed = JSON.parse(vm.runInContext('__m2Edit(__old,__new)', f3)); delete ed.bill.editedAt;
  const edit = JSON.stringify(ed); const editNew = JSON.stringify(nb);
  const rc = vm.runInContext('__m2Receipt(__j)', ctx);
  return { eval: ev, issue: iss, bill: ctx.__j, raws: ctx.__raws, rc, can, elig, edit, editNew };
});
fs.writeFileSync(path.join(out, 'cases.json'), JSON.stringify(cases));
fs.writeFileSync(path.join(out, 'golden.json'), JSON.stringify(res));
const s = res.map(r => JSON.parse(r.eval)); console.log('cases', cases.length, 'short', s.filter(x => x.plan.some(p => p.short)).length, 'withDisc', s.filter(x => x.totals.disc > 0).length, 'chips>0', s.filter(x => x.chips[10] > 0).length);

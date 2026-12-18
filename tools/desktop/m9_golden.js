// Drug registry / product form / taxonomy golden (M4a): the web functions run in Node (V8).
// Usage: node tools/desktop/m9_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), m3 = process.argv[3] || path.join(__dirname, '../../build/m3'), out = process.argv[4] || path.join(__dirname, '../../build/m9');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
const g3 = JSON.parse(fs.readFileSync(path.join(m3, 'golden.json'), 'utf8')).map(x => JSON.parse(x));
const seen = new Set(), recs = [];
for (const x of g3) if (x.rec && !x.rec.cancelled && !seen.has(x.rec.id)) { seen.add(x.rec.id); recs.push(x.rec); if (recs.length >= 14) break; }
let seed = 4242; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const FILES = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', 'blink.js', 'unify.js', '_cases.js', '_m1.js', '_m2.js', '_m3.js', 'catalog.js', 'taxonomy.js', 'count.js', 'labels.js', 'purchase-xlsx.js', '_m4.js', 'pullrep.js','_m5.js','smartpo.js','needs.js','followups.js','_m6.js','_m7.js','_m8.js', '_m9.js', '_m10.js'].filter(f => fs.existsSync(L + f));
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
const cases = [], res = [];
const cx = (extra) => ({ m9: 1, role: 'owner', uname: 'المدير', puAll: recs, suppliers: [], ledger: [], answers: {}, ...(extra || {}) });
const step = async (fn, args, wait) => { const c = { fn, args, wait: !!wait }; cases.push(c); const o = await run(c); res.push(o); return o; };
const P = i => fx.pub[i % fx.pub.length];
const base = (x) => ({ id: 0, name: 'Test Drug', brand: 'ACME', activeIngredient: 'Paracetamol', department: fx.meta.departments ? fx.meta.departments[0] : 'قسم', category: '', extraDepartments: [], extraCategories: [], form: '', formOther: '', details: '', meta: '', keywords: '', qty: 5, loose: 0, minQty: '', pricing: 'manual', costPrice: 1000, price: 1500, markupPct: '', subCount: 0, subType: '', subPrice: '', batches: [], barcodes: [], ...x });
(async () => {
  const save = d => step('__m9Save', [J(d), J(cx())], true);
  await save(base({}));
  await save(base({ name: 'Syndicate Drug', pricing: 'syndicate', costPrice: 7500, price: 0 }));
  await save(base({ name: 'Percent Drug', pricing: 'percent', costPrice: 4000, markupPct: 25 }));
  await save(base({ name: 'Strip Drug', subCount: 3, subType: 'شريط', qty: 4, loose: 5 }));
  await save(base({ name: 'Batch Drug', qty: 7, batches: [{ e: '2027-05', q: 3, l: 0 }, { e: '2028-01', q: 4, l: 0 }], barcodes: ['6291000000011'] }));
  await save(base({ name: '' }));
  await save(base({ name: 'NoCost', pricing: 'syndicate', costPrice: 0 }));
  await save(base({ name: 'NoPct', pricing: 'percent', costPrice: 0 }));
  for (let i = 1; i <= 8; i++) {
    const p = P(i * 7), st = (Array.isArray(fx.stock) ? fx.stock.find(x => String(x.id) === String(p.id)) : fx.stock[p.id]) || {}, c = (Array.isArray(fx.cost) ? fx.cost.find(x => String(x.id) === String(p.id)) : fx.cost[p.id]) || {};
    const d = base({ id: p.id, name: p.name, brand: p.brand || '', activeIngredient: p.activeIngredient || '', department: p.department, category: p.category, meta: p.meta || '', details: p.details || '', qty: st.qty || 0, loose: st.loose || 0, price: p.price || 0, costPrice: c.costPrice || 0, pricing: p.pricing || 'manual', subCount: p.subCount || 0, subType: p.subType || '', subPrice: p.subPrice || '', barcodes: p.barcodes || (p.barcode ? [p.barcode] : []) });
    if (i % 4 === 0) d.name = p.name + ' X';
    if (i % 4 === 1) d.qty = (st.qty || 0) + 3;
    if (i % 4 === 2) { d.price = (p.price || 0) + 250; d.minQty = 4; }
    if (i % 4 === 3) { d.costPrice = 2222; d.form = 'other'; d.formOther = 'Special'; }
    await save(d);
  }
  const act = (a, extra) => step('__m9Act', [J(a), J(cx(extra))], true);
  const id = P(3).id;
  await act({ kind: 'arch', id }); await act({ kind: 'arch', id }, { answers: { 'أرشفة المادة؟': true } }); await act({ kind: 'unarch', id });
  await act({ kind: 'addcode', id, code: '6291000000028' }); await act({ kind: 'clearcode', id });
  await act({ kind: 'qty', id }, { val: { q: 12, l: 0 } });
  await act({ kind: 'delete', id: P(5).id });
  await act({ kind: 'merge', id: P(9).id, dst: P(10).id });
  await act({ kind: 'bulkArch', ids: [P(11).id, P(12).id] }, { answers: { 'أرشفة 2 مادة؟': true } });
  const tax = (a, extra) => step('__m9Tax', [J(a), J(cx(extra))], true);
  await tax({ kind: 'addDept' , name: 'قسم تجريبي' });
  await tax({ kind: 'addCat', name: 'تصنيف تجريبي', dept: 'قسم تجريبي' });
  await tax({ kind: 'renameDept', old: P(1).department }, { name: 'اسم جديد للقسم' });
  await tax({ kind: 'renameCat', old: P(2).category }, { name: 'اسم جديد للتصنيف' });
  await tax({ kind: 'moveCat', old: 'تصنيف تجريبي', dept: (fx.meta.departments || [''])[1] });
  await tax({ kind: 'seed' }, { answers: { 'تحميل الأقسام الجاهزة؟': true } });
  for (const q of [{}, { filters: ['npr'] }, { filters: ['nobc'] }, { filters: ['sim'] }, { q: 'pan' }, { filters: ['arch'] }]) await step('__m9List', [J(cx()), J(q)], false);
  await step('__m9Form', ['0'], false); await step('__m9Form', [String(P(4).id)], false); await step('__m9Part', ['Tablets 24', '3'], false);
  for (const a of [['syndicate', '7500', '0', '0', '0'], ['percent', '4000', '25', '3', '0'], ['manual', '0', '0', '3', '3000']]) await step('__m9Price', a, false);
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rs = res.map(x => { try { return JSON.parse(x); } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rs.filter(r => r.err).length, 'warn', rs.filter(r => r.warn).length, 'batches', rs.reduce((a, r) => a + ((r.batches || []).length), 0));
  rs.forEach((r, i) => { if (r.err) console.log(i, cases[i].fn, String(r.err).slice(0, 300)); else if (cases[i].wait) console.log(i, cases[i].fn, (r.batches || []).map(b => b.docs ? b.docs.map(d => d.op + ':' + d.coll) .join() : 'E' + b.entries.length + (b.op ? '+op' : '')).join(' '), r.warn || '', (r.asks || []).map(a => a.title).join()); });
})();

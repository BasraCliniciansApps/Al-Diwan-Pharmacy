// Purchase golden: puSave0 / puCancel / puPay / puPaySupplier run by the web logic in Node (V8) over the M1 fixture.
// Usage: node tools/desktop/m3_golden.js <m1Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), out = process.argv[3] || path.join(__dirname, '../../build/m3');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
let seed = 4242; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const FILES = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', '_m1.js', '_m2.js', '_m3.js'];
const mk = () => {
  const ctx = { console, Promise, JSON, Math, Date }; vm.createContext(ctx);
  for (const f of FILES) vm.runInContext(fs.readFileSync(L + f, 'utf8'), ctx, { filename: f });
  vm.runInContext(`__m1FixDate(${fx.fixMs})`, ctx);
  ctx.__a = JSON.stringify(fx.pub); ctx.__b = JSON.stringify(fx.stock); ctx.__c = JSON.stringify(fx.cost); ctx.__m = JSON.stringify(fx.meta);
  vm.runInContext('__m1Set(__a,__b,__c,true)', ctx); vm.runInContext('__m1Meta(__m)', ctx);
  return ctx;
};
const run = async (c) => {
  const ctx = mk(); ctx.__x = JSON.stringify(c.ctx || {});
  if (c.fn === 'save') { ctx.__d = JSON.stringify(c.draft); vm.runInContext('__m3Start(__d,__x)', ctx); }
  else { ctx.__f = c.fn; ctx.__g = c.arg; vm.runInContext('__m3Go(__f,__g,__x)', ctx); }
  await new Promise(r => setTimeout(r, 5));
  return vm.runInContext('__m3Result()', ctx);
};
const base = mk();
const newItem = (pid, gift) => { base.__p = pid; base.__q = !!gift; return JSON.parse(vm.runInContext('__m3NewItem(__p,__q)', base)); };
const mkDraft = (i) => {
  const gift = rnd() < 0.1, k = 1 + Math.floor(rnd() * 4), items = [];
  for (let j = 0; j < k; j++) {
    const p = fx.pub[Math.floor(rnd() * fx.pub.length)]; if (items.some(x => x.pid === p.id)) continue;
    const it = newItem(p.id, gift);
    if (!gift) { it.qty = 1 + Math.floor(rnd() * 12); it.cost = 500 * (1 + Math.floor(rnd() * 40)); }
    if (rnd() < 0.4) it.bonus = 1 + Math.floor(rnd() * 3);
    if (rnd() < 0.15 && !gift) it.bc = true;
    if (rnd() < 0.7) it.expiry = ['2027-06', '2028-01', '2028-09', '2029-03'][Math.floor(rnd() * 4)];
    if (rnd() < 0.4) it.batch = 'B' + Math.floor(rnd() * 99);
    const r = rnd(); if (!gift && r < 0.25) { it.pmode = 'percent'; it.pmarkup = [10, 15, 20, 25][Math.floor(rnd() * 4)]; } else if (!gift && r < 0.4) it.pmode = 'syndicate'; else if (r < 0.55) { it.pmode = 'free'; it.pprice = 250 * (4 + Math.floor(rnd() * 80)); }
    items.push(it);
  }
  const tot = items.reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.cost) || 0), 0);
  return { supplier: ['مذخر الشرق', 'مذخر النور', 'مذخر دجلة'][i % 3], no: gift ? '' : 'F-' + (100 + i), date: '2026-12-1' + (i % 8), items, returnAmt: rnd() < 0.2 ? Math.floor(tot / 10) : '', paid: rnd() < 0.5 ? Math.floor(tot / 2 / 250) * 250 : '', notes: '', stmt: rnd() < 0.2, useEntry: false, cash: rnd() < 0.15, updStock: rnd() < 0.9, gift, uid: 'u' + i };
};
(async () => {
  const cases = [], res = [];
  for (let i = 0; i < 70; i++) cases.push({ fn: 'save', draft: mkDraft(i), ctx: { answers: { 'بعض المواد بلا سعر شراء': true, 'رقم الفاتورة مسجّل سابقاً لهذا المذخر': true }, dec: {} } });
  // derived cases need saved records: take the record produced by save cases
  const recs = [];
  for (const c of cases) { const r = JSON.parse(await run(c)); res.push(JSON.stringify(r)); if (r.rec) recs.push(r.rec); }
  const n0 = cases.length;
  for (let i = 0; i < Math.min(recs.length, 40); i++) {
    const r = recs[i];
    const kind = i % 4;
    if (kind === 0) cases.push({ fn: 'puCancel', arg: r.id, ctx: { puAll: [r], answers: { 'إلغاء الوارد؟': true } } });
    else if (kind === 1) cases.push({ fn: 'puPay', arg: r.id, ctx: { puAll: [r], input: '1000' } });
    else if (kind === 2) cases.push({ fn: 'puPaySupplier', arg: r.supplier, ctx: { puAll: recs.slice(0, 12), input: '5000' } });
    else { const d = JSON.parse(JSON.stringify(cases[i].draft)); d.editId = r.id; d.items = d.items.map(it => ({ ...it, qty: (parseFloat(it.qty) || 0) + 1 })); d.no = r.no; cases.push({ fn: 'save', draft: d, ctx: { puAll: [r], answers: {} } }); }
  }
  for (let i = n0; i < cases.length; i++) res.push(await run(cases[i]));
  fs.writeFileSync(path.join(out, 'cases.json'), JSON.stringify(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), JSON.stringify(res));
  const rr = res.map(x => JSON.parse(x));
  console.log('cases', cases.length, 'err', rr.filter(x => x.err).length, 'warn', rr.filter(x => x.warn).length, 'asks', rr.filter(x => x.asks.length).length, 'recs', rr.filter(x => x.rec).length, 'entries>0', rr.filter(x => x.entries.length).length);
  rr.filter(x => x.err).slice(0, 3).forEach(x => console.log(x.err.slice(0, 300)));
})();

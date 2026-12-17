// Ledger golden (M3 batch 3): bonus / bonus requests / bonus linking / unify / pharmacy transfers run by the web's own functions in Node (V8).
// Usage: node tools/desktop/m5_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), m3 = process.argv[3] || path.join(__dirname, '../../build/m3'), out = process.argv[4] || path.join(__dirname, '../../build/m5');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
const g3 = JSON.parse(fs.readFileSync(path.join(m3, 'golden.json'), 'utf8')).map(x => JSON.parse(x));
const seen = new Set(), recs = [];
for (const x of g3) if (x.rec && !x.rec.cancelled && !seen.has(x.rec.id)) { seen.add(x.rec.id); recs.push(x.rec); if (recs.length >= 14) break; }
let seed = 4242; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const FILES = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', 'blink.js', 'unify.js', '_cases.js', '_m1.js', '_m2.js', '_m3.js', '_m4.js', '_m5.js'].filter(f => fs.existsSync(L + f));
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
  // 1) pharmacy transfers (new)
  const phs = ['صيدلية الشفاء', 'صيدلية الرحمة', 'صيدلية النور'];
  const xevs = [];
  for (let i = 0; i < 14; i++) {
    const out = i % 3 !== 1, lines = [];
    for (let k = 0; k < 1 + (i % 3); k++) { const p = P(i * 3 + k); lines.push({ pid: p.id, name: p.name, qty: 1 + Math.floor(rnd() * 4), cost: 500 * (1 + Math.floor(rnd() * 20)), expiry: rnd() < 0.3 ? '2027-0' + (1 + (i % 9)) : '', ...(rnd() < 0.15 ? { unit: 'part' } : {}) }); }
    if (i === 12) lines.length = 0;
    const d = { evId: 'lgxev' + i, pharmacy: i === 13 ? '' : phs[i % 3], dir: out ? 'out' : 'in', mode: ['credit', 'consign', 'cash'][i % 3], date: '2026-12-1' + (i % 9), note: i % 4 === 0 ? 'ملاحظة' : '', stock: i % 5 !== 4, lines };
    add('__m5Xsave', [J(d), J(ctxL([]))], true);
  }
  for (const c of cases) { const o = await run(c); res.push(o); const r = JSON.parse(o); (r.evs || []).forEach(e => { if (e.kind === 'xfer') xevs.push(e); }); }
  const n0 = cases.length;
  // 2) payments between pharmacies, deletes, xfer views
  const xpays = [{ id: 'xp1', kind: 'xpay', pharmacy: phs[0], dir: 'recv', amount: 60000, date: '2026-12-08', note: '', createdTs: '2026-12-08T00:00:00.000Z' }, { id: 'xp2', kind: 'xpay', pharmacy: phs[1], dir: 'paid', amount: 25000, date: '2026-12-09', note: 'x', createdTs: '2026-12-09T00:00:00.000Z' }];
  const phE = phs.map((n, i) => ({ id: 'ph' + i, kind: 'pharm', name: n, createdTs: '2026-12-01T00:00:00.000Z' }));
  const led = phE.concat(xevs, xpays);
  const cx = ctxL(led);
  [0, 1, 2].forEach(i => add('__m4Go', ['lgXpayForm', J([]), J({ ...cx, dom: { lgxfSel: phs[i], swXP: phs[i], swXD: i === 1 ? 'paid' : 'recv', swXA: String(10000 * (i + 1)), swXT: '2026-12-1' + i, swXN: 'دفعة' } })], true));
  add('__m4Go', ['lgXpayForm', J([]), J({ ...cx, dom: { lgxfSel: phs[0], swXP: phs[0], swXD: 'recv', swXA: '0', swXT: '' } })], true);
  xevs.slice(0, 8).forEach((e, i) => add('__m4Go', ['lgDelEvent', J([e.id]), J({ ...cx, answers: { 'حذف هذا السجل؟': true }, input: i % 2 })], true));
  add('__m4Go', ['lgDelEvent', J(['xp1']), J({ ...cx, answers: { 'حذف هذا السجل؟': true } })], true);
  add('__m5AddPharm', ['صيدلية جديدة', J(cx)], true); add('__m5AddPharm', ['  ', J(cx)], true);
  for (const q of [{ type: 'month', month: '2026-12' }, { type: 'month', month: '2026-12', ph: phs[0] }, { type: 'year', year: '2026' }, { type: 'all', ph: phs[1] }, { type: 'month', month: '2026-01' }]) add('__m5Xfer', [J(cx), J(q)], false);
  // 3) bonus requests (breq) and register
  const bnames = fx.pub.slice(0, 6);
  const breqs = [];
  for (let i = 0; i < 10; i++) {
    const p = bnames[i % 6], c = ctxL([]);
    add('__m4Go', ['lgBreqAdd', J([null]), J({ ...c, dom: { swQN: i === 9 ? 'مادة غير موجودة' : p.name, swQC: 'Co', swQQ: String(2 + i), swQX: i % 3 === 0 ? '2027-05' : '', swQS: ['مذخر الشرق', 'مذخر النور', ''][i % 3], swQL: 'L' + i, swQD: '2026-12-0' + (1 + (i % 8)), swQR: i % 3 === 2 ? 'احمد' : '', swQV: i % 4 === 0 ? '4500' : '', swQK: { checked: i % 2 === 0 } } })], true);
  }
  for (let i = n0; i < cases.length; i++) {}
  for (let i = cases.length - 10; i < cases.length; i++) { const o = await run(cases[i]); res.push(o); const r = JSON.parse(o); (r.evs || []).forEach(e => { if (e.kind === 'breq') breqs.push(e); }); }
  // earlier cases (xpay forms etc.) still need results in order: fill by running remaining ones in order
  // (res currently has the first 14 + the last 10; rebuild in order below)
  res.length = n0;
  for (let i = n0; i < cases.length; i++) res.push(await run(cases[i]));
  // 4) edit / delete breq, bonus line edit, bonus register
  const b0 = res.slice(cases.length - 10).map(x => JSON.parse(x)); const bev = []; b0.forEach(r => (r.evs || []).forEach(e => { if (e.kind === 'breq') bev.push(e); }));
  const bimps = [];
  for (let i = 0; i < 8; i++) { const p = P(i + 2); bimps.push({ id: 'bi' + i, kind: 'bimp', name: p.name, qty: 2 + i, sale: i % 2 ? 3000 : 0, supplier: ['مذخر الشرق', 'مذخر النور', ''][i % 3], date: '2026-12-0' + (1 + i % 8), expiry: '', rep: i === 5 ? 'سعد' : '', linkRid: i === 6 ? recs[0].id : '', linkNo: i === 6 ? recs[0].no : '', createdTs: '2026-12-0' + (1 + i % 8) + 'T00:00:00.000Z' }); }
  const lb = ctxL(bev.concat(bimps));
  bev.slice(0, 4).forEach((e, i) => add('__m4Go', ['lgBreqAdd', J([e.id]), J({ ...lb, dom: { swQN: e.name, swQC: 'Co', swQQ: String(e.qty + 1), swQX: e.expiry || '', swQS: e.supplier || '', swQL: e.listNo || '', swQD: e.date, swQR: e.rep || '', swQV: '', swQK: { checked: i % 2 === 0 } } })], true));
  bev.slice(4, 7).forEach((e, i) => add('__m4Go', ['lgBreqAdd', J([e.id]), J({ ...lb, deny: true })], true));
  bev.slice(7, 9).forEach(e => add('__m4Go', ['lgBreqDel', J([e.id]), J({ ...lb, answers: { 'حذف هذا البونص؟': true } })], true));
  [0, 1, 2].forEach(i => add('__m4Go', ['lgBonusLine', J([recs[i % recs.length].id, 0]), J({ ...lb, dom: { swBP: String(7000 * (i + 1)) } })], true));
  for (const q of [{ type: 'month', month: '2026-12' }, { type: 'month', month: '2026-12', sup: 'مذخر الشرق' }, { type: 'year', year: '2026' }, { type: 'all' }, { type: 'month', month: '2026-11' }]) add('__m5Bonus', [J(lb), J(q)], false);
  // 5) bonus linking
  for (const q of [{ st: 'unlinked' }, { st: 'linked' }, { st: 'all' }, { st: 'all', sup: 'مذخر الشرق' }, { st: 'all', q: 'a' }]) add('__m5Blink', [J(lb), J(q)], false);
  bimps.slice(0, 3).forEach(e => add('__m5BlCands', [e.id, J(lb)], false));
  add('__m5BlSet', ['bi0', recs[1].id, '', J(lb)], true); add('__m5BlSet', ['bi1', '', 'مندوب س', J(lb)], true); add('__m5BlSet', ['biX', recs[1].id, '', J(lb)], true);
  add('__m5BlUnlink', ['bi6', J(lb)], true); add('__m4Go', ['blDel', J(['bi2']), J({ ...lb, answers: { 'حذف هذا البونص؟': true } })], true);
  // 6) unify
  const recsU = recs.map((r, i) => ({ ...r, items: (r.items || []).map((l, k) => (k % 2 === 0 ? { ...l, pid: null, name: l.name + (i % 2 ? " x" : "") } : l)) }));
  const ctxU = ctxL(bimps.map((b, i) => (i % 2 ? { ...b, pid: null } : b)), { puAll: recsU });
  for (const q of [{ st: 'todo' }, { st: 'all' }, { st: 'ok' }, { st: 'all', q: 'a', limit: 5 }]) add('__m5UnRows', [J(ctxU), J(q)], false);
  const rowsU = JSON.parse(await run({ fn: '__m5UnRows', args: [J(ctxU), J({ st: 'all', limit: 40 })] }));
  for (let i = 0; i < 4; i++) { const ks = rowsU.rows.slice(i * 2, i * 2 + 2 + (i % 2)).map(r => r.key); add('__m5UnApply', [J(ks), String(P(i + 1).id), J(ctxU)], true); }
  add('__m5UnApply', [J([]), String(P(1).id), J(ctxU)], true);
  for (let i = res.length; i < cases.length; i++) res.push(await run(cases[i]));
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rr = res.map(x => { try { return JSON.parse(x); } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rr.filter(x => x.err).length, 'warn', rr.filter(x => x.warn).length, 'evs', rr.filter(x => (x.evs || []).length).length, 'entries>0', rr.filter(x => (x.entries || []).length).length, 'pre', rr.filter(x => (x.pre || []).length).length, 'asks', rr.filter(x => (x.asks || []).length).length, 'recs', rr.filter(x => (x.recs || []).length).length);
  rr.forEach((x, i) => { if (x.err) console.log(i, cases[i].fn, x.err.slice(0, 300)); });
})();

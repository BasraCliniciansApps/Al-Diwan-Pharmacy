// Ledger golden (M3 batch 2): returns / payments / statements run by the web's own ledger.js / ledger2.js in Node (V8).
// Usage: node tools/desktop/m4_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), m3 = process.argv[3] || path.join(__dirname, '../../build/m3'), out = process.argv[4] || path.join(__dirname, '../../build/m4');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
const g3 = JSON.parse(fs.readFileSync(path.join(m3, 'golden.json'), 'utf8')).map(x => JSON.parse(x));
const seen = new Set(), recs = [];
for (const x of g3) if (x.rec && !x.rec.cancelled && !seen.has(x.rec.id)) { seen.add(x.rec.id); recs.push(x.rec); if (recs.length >= 14) break; }
let seed = 777; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const FILES = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', '_cases.js', '_m1.js', '_m2.js', '_m3.js', '_m4.js'].filter(f => fs.existsSync(L + f));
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
const mkLine = (it) => ({ pid: it.pid, name: it.name, qty: 0, cost: it.cost, max: Math.max((+it.qty || 0), 0), bmax: Math.max((+it.bonus || 0), 0), bon: false, bq: 0, fromList: true });
const base = (ledger) => ({ puAll: recs, suppliers: [], ledger: ledger || [], answers: { 'الكمية أكبر من الموجود في المخزن': true } });
const closeEv = m => ({ id: 'close-' + m, kind: 'close', month: m, date: '2026-12-01', createdTs: '2026-12-01T00:00:00.000Z' });
const cases = [];
const days = ['2026-12-10', '2026-12-12', '2026-11-20', '2026-12-15'];
for (let i = 0; i < 36; i++) {
  const r = recs[i % recs.length], general = i % 6 === 5;
  let lines = [];
  if (!general) { lines = (r.items || []).map(mkLine); lines.forEach(l => { if (rnd() < 0.8) l.qty = Math.min(l.max, 1 + Math.floor(rnd() * 3)); if (l.bmax > 0 && rnd() < 0.5) { l.bon = true; l.bq = Math.min(l.bmax, 1 + Math.floor(rnd() * 2)); } }); }
  else { const p = fx.pub[Math.floor(rnd() * fx.pub.length)]; lines = [{ pid: p.id, name: p.name, qty: 1 + Math.floor(rnd() * 3), cost: 1000 * (1 + Math.floor(rnd() * 9)), max: 5, fromList: false }]; }
  const d = { sup: r.supplier, date: days[i % 4], listId: general ? '' : r.id, lines, reason: ['تالف', 'قريب الانتهاء', 'خطأ في الطلبية'][i % 3], amount: rnd() < 0.3 ? 1000 * (1 + Math.floor(rnd() * 20)) : '', note: rnd() < 0.3 ? 'ملاحظة' : '', cn: rnd() < 0.3 ? 'CN' + i : '', cnDate: '2026-12-11', mode: rnd() < 0.3 ? 'unrec' : 'net', deduct: rnd() < 0.6, stmt: rnd() < 0.2, evId: 'lgtest' + i };
  cases.push({ fn: '__m4Ret', args: [J(d), J(base(i % 5 === 0 ? [closeEv('2026-12')] : []))], wait: true });
}
const res = [];
const evs = [];

const await0 = async (c) => { const o = await run(c); res.push(o); const r = JSON.parse(o); (r.evs || []).forEach(e => { if (e.kind === "ret") evs.push(e); }); return o; };
(async () => {
  res.length = 0; evs.length = 0;
  for (const c of cases) await await0(c);
  const n0 = cases.length;
  const ml = m => m.slice(5) + '/' + m.slice(0, 4);
  const ctxL = (extra) => ({ puAll: recs, suppliers: [], ledger: evs.concat(extra || []), answers: {}, days: 30 });
  const add = (fn, args, wait) => cases.push({ fn, args, wait: !!wait });
  evs.slice(0, 30).forEach((e, i) => {
    const k = i % 8, c = ctxL();
    if (k === 0) add('__m4Go', ['lgSetCn', J([e.id]), J({ ...c, dom: { swCnNo: 'X' + i, swCnDate: '2026-12-14' } })], true);
    else if (k === 1) add('__m4Go', ['lgSetCn', J([e.id]), J({ ...c, dom: { swCnNo: '', swCnDate: '2026-12-14' } })], true);
    else if (k === 2) add('__m4Go', ['lgSetDeduct', J([e.id]), J({ ...c, deny: i % 3 === 0, dom: { swDedM: '2027-01' } })], true);
    else if (k === 3) add('__m4Go', ['lgEditRet', J([e.id]), J({ ...c, dom: { swRDate: '2026-12-20', swRReason: 'تالف', swRAmt: '7000', swRMode: 'unrec', swRNote: 'تعديل' } })], true);
    else if (k === 4) add('__m4Go', ['lgDelRet', J([e.id]), J({ ...c, answers: { 'حذف المردود؟': true }, input: i % 2 })], true);
    else if (k === 5) add('__m4Go', ['lgToggleStmt', J(['ev', e.id]), J(c)], true);
    else if (k === 6) add('__m4Go', ['lgToggleStmt', J(['inv', recs[i % recs.length].id]), J(c)], true);
    else add('__m4Go', ['lgToggleClose', J(['2026-12']), J({ ...c, answers: { 'إغلاق شهر 12/2026؟': true, 'إعادة فتح شهر 12/2026؟': true }, ledger: i % 2 ? c.ledger.concat([closeEv('2026-12')]) : c.ledger })], true);
  });
  const pays = [];
  for (let i = 0; i < 12; i++) {
    const recv = i % 3 === 0, c = ctxL(pays);
    const dom = recv ? { swPDt: '2026-12-1' + (i % 8), swPNo: 'W' + i, swPA: String(100000 * (i + 1)), swPNote: 'وصل' }
      : { swPS: ['مذخر الشرق', 'مذخر النور'][i % 2], swPDt: '2026-12-1' + (i % 8), swPG: String(50000 * (i + 1)), swPP: String(5 + i), swPD: i % 4 === 1 ? { value: '1234', dataset: { manual: '1' } } : '', swPBy: i % 2 ? 'me' : 'accounts', swPNo: '', swPNote: '', swPSt: { checked: i % 2 === 0 } };
    add('__m4Go', ['lgPayForm', J([recv ? 'recv' : 'pay', null]), J({ ...c, dom })], true);
  }
  const pe = [{ id: 'lgp1', kind: 'pay', supplier: 'مذخر الشرق', date: '2026-12-05', gross: 105000, pct: 5, disc: 5000, net: 100000, by: 'me', createdTs: '2026-12-05T00:00:00.000Z' }, { id: 'lgp2', kind: 'recv', no: 'W1', date: '2026-12-06', amount: 250000, createdTs: '2026-12-06T00:00:00.000Z' }];
  add('__m4Go', ['lgPayToggle', J(['lgp1']), J(ctxL(pe))], true); add('__m4Go', ['lgPayDel', J(['lgp2']), J({ ...ctxL(pe), answers: { 'حذف هذا السجل؟': true } })], true);
  add('__m4Go', ['lgPayForm', J(['pay', pe[0]]), J({ ...ctxL(pe), dom: { swPS: 'مذخر الشرق', swPDt: '2026-12-07', swPG: '90000', swPP: '10', swPD: '', swPBy: 'accounts', swPNo: 'N', swPNote: '', swPSt: { checked: true } } })], true);
  add('__m4Go', ['lgPayForm', J(['pay', null]), J({ ...ctxL(pe), dom: { swPS: '', swPG: '0' } })], true);
  const full = ctxL(pe.concat([closeEv('2026-11')]));
  for (const q of [{ from: '2026-12', to: '2026-12', sup: '', group: false }, { from: '2026-12', to: '2026-12', sup: recs[0].supplier, group: true, ord: 'date' }, { from: '2026-01', to: '2026-12', sup: '', group: true, year: true, ord: 'seq' }, { from: '2026-11', to: '2026-11', sup: '', group: false }]) add('__m4Stmt', [J(full), J(q)], false);
  for (const q of [{ kind: 'ret' }, { kind: 'ret', st: 'pending' }, { kind: 'ret', st: 'done' }, { kind: 'ret', st: 'nostmt', m: '2026-12' }, { kind: 'ret', q: 'تالف' }, { kind: 'unrec' }, { kind: 'unrec', y: '2026' }, { kind: 'ret', sup: recs[1].supplier }]) add('__m4Rets', [J(full), J(q)], false);
  for (const q of [{ seg: 'pay', type: 'month', month: '2026-12' }, { seg: 'recv', type: 'month', month: '2026-12' }, { seg: 'pay', type: 'year', year: '2026', sup: 'مذخر الشرق' }, { seg: 'recv', type: 'all' }]) add('__m4Pay', [J(full), J(q)], false);
  add('__m4Bal', [J(full)], false); add('__m4Names', [J(full)], false);
  for (const r of recs.slice(0, 6)) { add('__m4Lines', [r.id, J(full)], false); add('__m4Auto', [r.id, '2026-12-10', J(full)], false); add('__m4Auto', ['', '2026-11-10', J(full)], false); }
  add('__m4PayCalc', ['50000', '5', J(full)], false); add('__m4PayCalc', ['123457', '7.5', J(full)], false); add('__m4PayCalc', ['0', '5', J(full)], false);
  for (let i = n0; i < cases.length; i++) res.push(await run(cases[i]));
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rr = res.map(x => { try { return JSON.parse(x); } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rr.filter(x => x.err).length, 'warn', rr.filter(x => x.warn).length, 'evs', rr.filter(x => (x.evs || []).length).length, 'entries>0', rr.filter(x => (x.entries || []).length).length, 'asks', rr.filter(x => (x.asks || []).length).length);
  rr.filter(x => x.err).slice(0, 4).forEach(x => console.log(x.err.slice(0, 400)));
})();

// Ledger golden (M3 batch 3): bonus / bonus requests / bonus linking / unify / pharmacy transfers run by the web's own functions in Node (V8).
// Usage: node tools/desktop/m8_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), m3 = process.argv[3] || path.join(__dirname, '../../build/m3'), out = process.argv[4] || path.join(__dirname, '../../build/m8');
fs.mkdirSync(out, { recursive: true });
const fx = JSON.parse(fs.readFileSync(path.join(m1, 'fixture.json'), 'utf8'));
const g3 = JSON.parse(fs.readFileSync(path.join(m3, 'golden.json'), 'utf8')).map(x => JSON.parse(x));
const seen = new Set(), recs = [];
for (const x of g3) if (x.rec && !x.rec.cancelled && !seen.has(x.rec.id)) { seen.add(x.rec.id); recs.push(x.rec); if (recs.length >= 14) break; }
let seed = 4242; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const FILES = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', 'blink.js', 'unify.js', '_cases.js', '_m1.js', '_m2.js', '_m3.js', '_m4.js', 'pullrep.js','_m5.js','smartpo.js','needs.js','followups.js','_m6.js','_m7.js','_m8.js'].filter(f => fs.existsSync(L + f));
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
const iso = d => new Date(fx.fixMs - d * 864e5).toISOString().slice(0, 10);
let fu = [], fm = [], lsx = {}, ls = {};
const bills = [];
for (let i = 0; i < 60; i++) bills.push({ id: 'b' + i, issued: true, cancelled: false, date: iso(i % 40), items: [{ pid: P(3).id, qty: 1 + (i % 3), price: 1000 }, { pid: P(9).id, qty: 1, price: 500 }] });
const cx = (extra) => ({ m8: 1, role: 'owner', uname: 'المدير', fu, fm, lsx, ls, per: 30, puAll: recs, suppliers: [], ledger: [], answers: {}, bills, billsReady: true, ...(extra || {}) });
const norm = o => o;
const apply = r => {
  (r.docs || []).forEach(d => {
    const arr = d.coll === 'pharmacy_followups' ? fu : fm;
    const i = arr.findIndex(x => x.id === d.id);
    if (d.op === 'del') { if (i >= 0) arr.splice(i, 1); } else { const x = { ...d.data }; delete x._su; if (i >= 0) arr[i] = x; else arr.unshift(x); }
  });
  if (r.lsx) lsx = r.lsx; if (r.ls) ls = r.ls;
};
const step = async (fn, args, wait) => { const c = { fn, args, wait: !!wait }; cases.push(c); const o = await run(c); res.push(o); if (wait) { try { apply(JSON.parse(o)); } catch (e) {} } return o; };
const save = (d, edit, extra) => step('__m8Save', [J(d), edit || '', J(cx(extra))], true);
const act = (id, a, extra) => step('__m8Go', ['fuAct', J([id, a]), J(cx(extra))], true);
const prom = (rep, pid, name, date, extra) => ({ type: 'promise', rep, company: 'شركة ' + rep, phone: '0770000', pid, item: name, qty: '5', supplier: 'مذخر الشرق', bonus: '2 علبة', date, pulled: false, note: '', ...(extra || {}) });
(async () => {
  const p1 = P(5), p2 = P(11), p3 = P(17), p4 = P(23);
  await save(prom('أحمد', p1.id, p1.name, iso(1)), '');
  await save(prom('أحمد', p2.id, p2.name, iso(10), { pulled: true }), '');
  await save(prom('سعد', p3.id, p3.name, iso(20)), '');
  await save(prom('', p3.id, p3.name, iso(2)), '');                       // rep required warn
  await save(prom('سعد', null, '', iso(2)), '');                          // item required warn
  await save(prom('علي', null, 'مادة حرة', iso(3)), '');
  const loan = (person, pid, name, extra) => ({ type: 'loan', person, rep: 'أحمد', company: '', phone: '', pid, item: name, mode: 'item', qty: '2', loose: '', amount: '', date: iso(4), note: '', deduct: true, ...(extra || {}) });
  await save(loan('صيدلية الشفاء', p1.id, p1.name), '');                  // stock out capture
  await save(loan('صيدلية النور', p2.id, p2.name, { deduct: false }), '');
  await save(loan('فلان', null, '', { mode: 'amount', amount: '15000' }), '');
  await save(loan('', p1.id, p1.name), '');                               // warn
  await save(loan('كثير', p3.id, p3.name, { qty: '9999' }), '', { answers: { 'الكمية أكبر من المتوفر': true } });
  for (const [t, seg] of [['promise', 'open'], ['promise', 'late'], ['promise', 'done'], ['promise', 'all'], ['loan', 'open'], ['loan', 'all']]) await step('__m8Rows', [J(cx()), J({ tab: t, seg, q: '' })], false);
  await step('__m8Rows', [J(cx()), J({ tab: 'promise', seg: 'all', q: 'احمد' })], false);
  await step('__m8Reps', [J(cx())], false); await step('__m8RepInfo', ['أحمد', J(cx())], false);
  const ids = fu.map(x => x.id);
  for (let i = 0; i < ids.length; i++) {
    const r = fu.find(x => x.id === ids[i]); if (!r) continue;
    if (r.type === 'promise' && r.status === 'wait_pull') await act(r.id, 'pulled');
    else if (r.type === 'promise' && r.status === 'wait_bonus') await act(r.id, 'received');
  }
  const open = () => fu.filter(x => x.type === 'promise' && (x.status === 'wait_pull' || x.status === 'wait_bonus'));
  if (open()[0]) await act(open()[0].id, 'failed', { answers: { 'تسجيل أنه لم يُوفِ؟': true } });
  const done = fu.find(x => x.type === 'promise' && (x.status === 'failed' || x.status === 'received'));
  if (done) await act(done.id, 'reopen');
  const lo = fu.filter(x => x.type === 'loan');
  for (const r of lo) { await act(r.id, 'returned'); await act(r.id, 'returned', { answers: { 'تأكيد إعادة المادة؟': true } }); }
  for (const r of lo) { await act(r.id, 'reopen', { answers: { 'إعادة فتح المادة؟': true } }); }
  if (lo[0]) await act(lo[0].id, 'settled', { answers: { 'كيف تمت التسوية؟': true }, input: '20000 د.ع' });
  if (lo[1]) await act(lo[1].id, 'del'); if (lo[1]) await act(lo[1].id, 'del', { answers: { 'حذف هذا السجل؟': true } });
  if (lo[0]) await act(lo[0].id, 'del', { answers: { 'حذف هذا السجل؟': true } });
  const pr = fu.find(x => x.type === 'promise'); if (pr) await act(pr.id, 'del', { answers: { 'حذف هذا السجل؟': true } });
  await step('__m8Go', ['fuDaysSet', J([3]), J(cx())], true);
  await step('__m8Rows', [J(cx()), J({ tab: 'promise', seg: 'late', q: '' })], false);
  // staff without followups permission: rules only; logic still runs for allowed staff
  await save(prom('موظف', p4.id, p4.name, iso(1)), '', { role: 'staff', perms: { followups: true } });
  // missed requests
  const miss = (pid, item, d, extra) => ({ pid, item, date: iso(d), alt: 'none', why: '', qty: '1', rx: false, cust: '', phone: '', ...(extra || {}) });
  for (let i = 0; i < 14; i++) await step('__m8MissSave', [J(miss(i % 3 === 0 ? p1.id : (i % 3 === 1 ? p2.id : null), i % 3 === 2 ? 'دواء غير مسجل ' + (i % 2) : '', i * 2, { alt: i % 4 === 0 ? 'accepted' : 'none', qty: String(1 + i % 3), cust: i % 2 ? 'زبون ' + i : '', phone: i % 5 === 0 ? '0770 123' + i : '' })), J(cx())], true);
  await step('__m8MissSave', [J(miss(null, '', 1)), J(cx())], true);
  await step('__m8MissSave', [J(miss(p1.id, '', -3)), J(cx())], true);
  await step('__m8MissSave', [J(miss(null, 'x', 1, { date: 'bad' })), J(cx())], true);
  for (const v of ['all', 'call', 'done', 'stats']) await step('__m8Miss', [J(cx()), J({ view: v })], false);
  await step('__m8Miss', [J(cx({ per: 0 })), J({ view: 'stats' })], false); await step('__m8Miss', [J(cx({ per: 90 })), J({ view: 'stats' })], false);
  const calls = fm.filter(x => x.phone && x.status === 'open');
  if (calls[0]) await step('__m8Go', ['fmCallAct', J([calls[0].id, 'called']), J(cx())], true);
  if (calls[1]) await step('__m8Go', ['fmCallAct', J([calls[1].id, 'dropped']), J(cx({ answers: { 'إنهاء هذا الطلب؟': true } }))], true);
  if (calls[2]) await step('__m8Go', ['fmCallAct', J([calls[2].id, 'del']), J(cx({ answers: { 'حذف هذا الطلب؟': true } }))], true);
  await step('__m8Miss', [J(cx()), J({ view: 'done' })], false);
  const gs = JSON.parse(await step('__m8Miss', [J(cx()), J({ view: 'stats' })], false)).groups;
  const gu = gs.find(g => !g.pid), gp = gs.find(g => g.pid);
  if (gp) await step('__m8Go', ['fmToOrder', J([gp.key]), J(cx())], true);
  if (gp) await step('__m8Go', ['fmTrialStart', J([gp.key]), J(cx({ answers: { 'بدء تجربة توفير 30 يوماً؟': true } }))], true);
  await step('__m8Miss', [J(cx()), J({ view: 'stats' })], false);
  const tr = JSON.parse(lsx.diwanMissedTrials || '[]'); if (tr[0]) await step('__m8Go', ['fmTrialDel', J([tr[0].id]), J(cx({ answers: { 'حذف هذه التجربة؟': true } }))], true);
  if (gu && gp) await step('__m8Go', ['fmApplyMerge', J([gu.key, gp.pid, gp.name]), J(cx())], true);
  if (gs.length > 2) await step('__m8Go', ['fmDelGroup', J([gs[gs.length - 1].key]), J(cx({ answers: { 'حذف سجلات هذه المادة؟': true } }))], true);
  await step('__m8Miss', [J(cx()), J({ view: 'all' })], false);
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rr = res.map(x => { try { return JSON.parse(x); } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rr.filter(x => x.err).length, 'warn', rr.filter(x => x.warn).length, 'docs', rr.reduce((a, x) => a + (x.docs || []).length, 0), 'entries', rr.filter(x => (x.entries || []).length).length, 'fu', fu.length, 'fm', fm.length);
  rr.forEach((x, i) => { if (x.err) console.log(i, cases[i].fn, String(x.err).slice(0, 300)); });
})();

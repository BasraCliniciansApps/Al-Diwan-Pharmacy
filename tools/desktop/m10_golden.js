// Drug registry / product form / taxonomy golden (M4a): the web functions run in Node (V8).
// Usage: node tools/desktop/m9_golden.js <m1Dir> <m3Dir> <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const m1 = process.argv[2] || path.join(__dirname, '../../build/m1'), m3 = process.argv[3] || path.join(__dirname, '../../build/m3'), out = process.argv[4] || path.join(__dirname, '../../build/m10');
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
let lists = [], lid = '';
const cx = (extra) => ({ m9: 1, lists, lid, role: 'owner', uname: 'المدير', puAll: recs, suppliers: [], ledger: [], answers: {}, ...(extra || {}) });
const step = async (fn, args, wait) => { const c = { fn, args, wait: !!wait }; cases.push(c); const o = await run(c); res.push(o); return o; };
const P = i => fx.pub[i % fx.pub.length];
const apply = r => { if (r.list) { lists = lists.filter(x => x.id !== r.list.id); lists.unshift(r.list); } if (r.delList) lists = lists.filter(x => x.id !== r.delList); };
const op = async (a, extra) => { const r = JSON.parse(await step('__m10Op', [J(a), J(cx(extra))], true)); apply(r); return r; };
(async () => {
  lid = (await op({ kind: 'new', name: 'جرد تجريبي', date: '2026-12-18' })).list.id;
  await op({ kind: 'groupAdd', name: 'رف A' }); const gid = lists[0].groups[0].id;
  for (const i of [3, 7, 9, 12, 20]) await op({ kind: 'add', pid: P(i).id, gid: i < 10 ? gid : '' });
  await op({ kind: 'add', pid: P(3).id });
  const rows = () => lists[0].rows;
  await op({ kind: 'cnt', row: rows()[0].id, value: '4' });
  await op({ kind: 'cnt', row: rows()[1].id, value: '2' });
  await op({ kind: 'price', row: rows()[0].id, value: '9000' });
  await op({ kind: 'cnt', row: rows()[2].id, value: '' });
  await op({ kind: 'groupRename', gid, name: 'رف B' });
  await op({ kind: 'move', pid: P(20).id, gid });
  await op({ kind: 'delRow', row: rows()[3].id }, { answers: { 'حذف هذا السطر من القائمة؟': true, 'حذف المادة من القائمة (سطر العلبة وسطر الجزء)؟': true } });
  await op({ kind: 'restore' }, { answers: { 'استرجاع 1 سطر محذوف؟': true, 'استرجاع 2 سطر محذوف؟': true } });
  await op({ kind: 'settings', name: 'جرد معدّل', date: '2026-12-19', apply: false });
  await op({ kind: 'cnt', row: rows()[0].id, value: '50' });
  await step('__m10Lists', [J(cx())], false);
  await step('__m10View', [J(cx())], false);
  for (const o of [{ mode: 'cur' }, { mode: 'parts' }, { mode: 'prio', hz: true }, { blank: true }]) await step('__m10Sections', [J(o), J(cx())], false);
  await step('__m10Pending', [J({}), J(cx())], false); await step('__m10Pending', [J({ q: 'pan', f: 'unc' }), J(cx())], false);
  await step('__m10Repoint', [String(P(7).id), String(P(9).id), J(cx())], false);
  await op({ kind: 'up', pid: P(9).id }); await op({ kind: 'down', pid: P(9).id }); await op({ kind: 'to', pid: P(9).id, pos: 1 });
  await op({ kind: 'moveAll', from: gid, to: '' }); await op({ kind: 'moveAll', from: '', to: gid });
  await op({ kind: 'settings', name: 'جرد معدّل', date: '2026-12-19', apply: true });
  await step('__m10Hub', [J(cx())], false);
  for (const o of [{ mode: 'cur' }, { mode: 'prio', blank: true }]) await step('__m10Xlsx', [J(o), J(cx())], false);
  for (const id of [0, P(9).id, P(30).id]) await step('__m10Form', [String(id), J(cx())], false);
  for (const fm of [{ pid: P(30).id, list: lid, group: gid, counted: true, cp: '11' }, { pid: P(9).id, list: lid, group: '', counted: true, cp: '3', cp0: '' }]) { const r = JSON.parse(await step('__m10FormSave', [J(fm), J(cx())], true)); apply(r); console.log('form', r.err || '', r.list ? 'rows' + r.list.rows.length : '-', (r.batches || []).length); }
  await op({ kind: 'add', pid: P(31).id, seed: true });
  await op({ kind: 'groupDel', gid }, { answers: { 'حذف المجموعة «رف B»؟': true } });
  await op({ kind: 'delete' });
  await step('__m10LblMeta', [], false);
  const ids = [P(1).id, P(2).id];
  await step('__m10LblItems', [J(ids), J(cx())], false);
  await step('__m10LblGen', [J(ids), J(cx())], true);
  const items = JSON.parse(await step('__m10LblItems', [J(ids), J(cx())], false));
  items.push({ name: 'x', bc: '6291000000011', price: 100 }, { name: 'y', bc: 'ABC-12', price: 0 }, { name: 'z', bc: '12345670', price: 5 });
  for (const sheet of ['24', '65', 'custom']) await step('__m10LblLayout', [J({ sheet }), J(items)], false);
  fs.writeFileSync(path.join(out, 'cases.json'), J(cases));
  fs.writeFileSync(path.join(out, 'golden.json'), J(res));
  const rs = res.map(x => { try { return JSON.parse(x) || {}; } catch (e) { return {}; } });
  console.log('cases', cases.length, 'err', rs.filter(r => r.err).length);
  rs.forEach((r, i) => { if (r.err) console.log(i, cases[i].fn, String(r.err).slice(0, 300)); else if (cases[i].fn === '__m10Op') console.log(i, J(JSON.parse(cases[i].args[0]).kind), r.list ? 'rows' + r.list.rows.length : (r.delList ? 'del' : '-'), (r.batches || []).map(b => 'E' + (b.entries || []).length).join(), r.warn || '', (r.asks || []).map(a => a.title).join()); });
})();

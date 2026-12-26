// الجرد: مادة جديدة بالوارد تُضاف لقائمة الجرد (مجرودة، عدد صفر)، ثم يدخل الوارد فيتبع عددها المخزن بسعرها ومجموعتها
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    window.writesAllowed = () => true; window.saveProductsDelta = async () => true; window.logAction = () => { };
    const P = { id: 96001, name: 'NEWP', price: 1750, qty: 0, loose: 0, counted: true }; products.push(P);
    const l = { id: 'LL', name: 'x', date: '2026-12-01', apply: true, groups: [{ id: 'g1', name: 'G' }], rows: [], trash: [] };
    cnLists = [l]; cnStoreLocal();
    cnFm = { pid: null, list: 'LL', group: 'g1', ref: null, below: true, dirty: true, had: false, counted: true, isNew: true, cp: '', cu: '' };
    await cnFormApply(96001);
    const row0 = l.rows[0] ? { cnt: l.rows[0].cnt, price: l.rows[0].price, gid: l.rows[0].gid, ov: l.rows[0].ov } : null;
    P.qty = 7;   // الوارد
    cnFollowLocal(l);
    const row1 = l.rows[0];
    const st = cnStatus(l);
    return { row0, cnt: row1 && row1.cnt, price: row1 && row1.price, cur: st.cur }; });
  console.log(JSON.stringify(r), errs.join('|'));
  const ok = r.row0 && r.row0.cnt === '0' && r.row0.gid === 'g1' && String(r.row0.price) === '1750' && !r.row0.ov && r.cnt === '7' && r.cur === 7 * 1750 && !errs.length;
  console.log(ok ? 'PASS new product via invoice follows stock' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1); })();

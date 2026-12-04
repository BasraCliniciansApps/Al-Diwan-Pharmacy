// الجرد: دمج نسختي قائمة من جهازين لا يُضيّع أسطراً؛ فشل الحفظ يرجّع الكمية والسعر
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    products.push({ id: 97001, name: 'CM1', price: 1000, qty: 5, loose: 0 }, { id: 97002, name: 'CM2', price: 2000, qty: 3, loose: 0 }, { id: 97003, name: 'CM3', price: 500, qty: 2, loose: 0 });
    const row = (id, pid) => ({ id, gid: '', pid, unit: 'pack', cnt: '1', price: '1', ts: 1 });
    const loc = { id: 'L', upd: '2026-12-01T10:00:00Z', rows: [row('a', 97001), row('b', 97002)], trash: [] };
    const cl = { id: 'L', upd: '2026-12-01T11:00:00Z', rows: [row('a', 97001), row('c', 97003)], trash: [{ id: 'b' }] };
    const g = cnMergeList(loc, cl);
    const ids = g.list.rows.map(x => x.id).sort();
    // b محذوف في الأحدث (سلة) فلا يعود؛ c موجود
    const loc2 = { id: 'L', upd: '2026-12-01T12:00:00Z', rows: [row('a', 97001), row('d', 97002)], trash: [] };
    const g2 = cnMergeList(loc2, cl); const ids2 = g2.list.rows.map(x => x.id).sort();
    // فشل الحفظ
    window.writesAllowed = () => true; window.saveProductsDelta = async () => false; window.logAction = () => { };
    cnCur = { id: 'X', name: 'x', apply: true, rows: [], groups: [] };
    const P = products.find(x => x.id === 97001), rr = { id: 'r1', pid: 97001, unit: 'pack', cnt: '9', price: '1500' };
    await cnApplyRow(rr, 'cnt'); const q1 = P.qty; await cnApplyRow(rr, 'price');
    return { ids, ch: g.changed, ids2, q1, price: P.price, pricing: P.pricing }; });
  console.log(JSON.stringify(r));
  const ok = JSON.stringify(r.ids) === '["a","c"]' && !r.ch && JSON.stringify(r.ids2) === '["a","c","d"]' && r.q1 === 5 && r.price === 1000 && !errs.length;
  console.log(ok ? 'PASS count merge + rollback' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

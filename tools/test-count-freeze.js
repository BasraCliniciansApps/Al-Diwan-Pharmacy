// الجرد: تثبيت القائمة يوقف متابعة المخزن ويحفظ عدد النظام؛ الافتراضي غير مثبّت
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(() => {
    products.push({ id: 99001, name: 'FZ1', price: 1000, qty: 5, loose: 0 });
    const mk = () => ({ id: 'F', name: 'x', apply: true, rows: [{ id: 'a', gid: '', pid: 99001, unit: 'pack', cnt: '5', price: '1000', sq: 5 }], trash: [] });
    const P = products.find(x => x.id === 99001);
    const l1 = mk(); cnCur = null; P.qty = 3; cnWithMaps(() => cnFollow(l1)); const follows = l1.rows[0].cnt === '3', dflt = !l1.frozen;
    const l2 = mk(); P.qty = 5; l2.frozen = true; P.qty = 2; const ch = cnWithMaps(() => cnFollow(l2));
    P.price = 1200; P.qty = 5; const l3 = mk(); l3.rows[0].sq = 5; cnFollowLocal(l3); const priceFollows = l3.rows[0].price === String(cnWithMaps(() => cnDefPrice(P, 'pack')));
    const l4 = mk(); l4.rows[0].sq = 5; l4.rows[0].pe = true; cnFollowLocal(l4); const peKeeps = l4.rows[0].price === String(cnWithMaps(() => cnDefPrice(P, 'pack'))); const l4b = mk(); l4b.apply = false; l4b.rows[0].sq = 5; l4b.rows[0].pe = true; cnFollowLocal(l4b); const peKeepsOff = l4b.rows[0].price === '1000';
    const l5 = mk(); l5.rows[0].sq = 5; l5.frozen = true; cnFollowLocal(l5); const frozenPrice = l5.rows[0].price === '1000';
    return { follows, dflt, frozenStays: l2.rows[0].cnt === '5' && !ch.length, priceFollows, peKeeps, peKeepsOff, frozenPrice }; });
  console.log(JSON.stringify(r));
  const ok = r.follows && r.dflt && r.frozenStays && r.priceFollows && r.peKeeps && r.peKeepsOff && r.frozenPrice && !errs.length;
  console.log(ok ? 'PASS count freeze' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

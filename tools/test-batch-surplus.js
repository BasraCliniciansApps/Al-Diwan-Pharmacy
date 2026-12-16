const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage(); let fail = 0;
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4000);
  const r = await pg.evaluate(() => { document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    const run = (p, dq, dl) => { const d = btDateOnly(p), e = { p, dq, dl }; if (d.length) e.expAdd = [d[0]]; p.qty += dq; p.loose += dl; btPrepare(e); return e; };
    const out = {};
    let p = { id: 1, name: 'A', price: 1000, subCount: 20, qty: 0, loose: 0, bt: { '2030-01': { q: 0, l: 0, d: 1 } } };
    run(p, 10, 0); const e2 = run(p, 0, 1); out.one = [JSON.stringify(p.bt), !!e2.btNoDate];
    p = { id: 2, name: 'B', price: 1000, subCount: 20, qty: 6, loose: 0, bt: { '2030-01': { q: 3, l: 0 }, '2031-05': { q: 3, l: 0 } } };
    const e3 = run(p, 0, 1); out.two = [Object.keys(p.bt).sort().join(','), !!e3.btNoDate];
    p = { id: 3, name: 'C', price: 1000, subCount: 20, qty: 5, loose: 0, bt: { '2030-01': { q: 5, l: 0 } } };
    const e4 = run(p, 0, 1); out.single = [JSON.stringify(p.bt), !!e4.btNoDate];
    p = { id: 4, name: 'D', price: 1000, subCount: 20, qty: 4, loose: 0, bt: { none: { q: 1, l: 0 }, '2030-01': { q: 3, l: 0 } } };
    const e5 = run(p, 2, 0); out.none = [JSON.stringify(p.bt), !!e5.btNoDate];
    return out; });
  const exp = { one: ['{"2030_01":{"q":10,"l":1}}', false], two: ['2030_01,2031_05,none', true], single: ['{"2030_01":{"q":5,"l":1}}', false], none: ['{"2030_01":{"q":3,"l":0},"none":{"q":3,"l":0}}', true] };
  for (const k in exp) { const ok = JSON.stringify(r[k]) === JSON.stringify(exp[k]); if (!ok) fail++; console.log((ok ? 'ok ' : 'FAIL ') + k + ' = ' + JSON.stringify(r[k])); }
  console.log('fail=' + fail); await b.close(); process.exit(fail ? 1 : 0); })();

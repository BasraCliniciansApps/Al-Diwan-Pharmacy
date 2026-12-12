const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(() => { const o = {}; userRole = 'owner';
    products.length = 0; products.push(
      { id: 1, name: 'A', qty: 10, price: 1300, costPrice: 1000, counted: true, pricing: 'manual' },
      { id: 2, name: 'B', qty: 10, price: 1500, costPrice: 1000, counted: true, pricing: 'free' },
      { id: 3, name: 'C', qty: 10, price: 2000, costPrice: 1000, counted: false },
      { id: 4, name: 'D', qty: 5, price: 900, costPrice: 0, counted: true });
    lsSet('diwanMkCfg', JSON.stringify({ ex: false, th: 30 })); const K = exMkCalc(); o.hi = [K.high.n, K.high.nMin, K.high.all];
    lsSet('diwanMkCfg', JSON.stringify({ ex: true, th: 30 })); const X = exMkCalc(); o.exN = X.c.n; o.exW = Math.round(X.c.w * 1000) / 1000; lsSet('diwanMkCfg', JSON.stringify({ ex: false, th: 30 })); o.n = K.c.n; o.w = Math.round(K.c.w * 1000) / 1000; o.avg = Math.round(K.c.avg * 1000) / 1000; o.noCost = K.noCost; o.all = Math.round(K.all.w * 1000) / 1000; o.min = Math.round(K.cMin.w * 100) / 100;
    exTab = 'mk'; exOpenFlag = true; try { exEnsureDom(); exRender(); } catch (e) { o.err = String(e); }
    const t = document.getElementById('exBox').innerHTML; o.tab = t.includes('نسبة الإضافة على الكلفة:') && t.includes('هامش الربح على سعر البيع:') && t.includes('>هامش الربح</button>'); return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('weighted = (13000+15000)/20000-1 = 40%', r.w === 0.4); ok('simple avg 40%', r.avg === 0.4);
  ok('counted without cost excluded and reported', r.noCost === 1); ok('all stock markup for comparison', r.all === 0.6); ok('ministry group 30%', r.min === 0.3);
  ok('count of items above 30% (B 50% and... only B counted, C uncounted)', r.hi.join() === '1,0,2');
  ok('exclusion toggle recomputes without them (A only: 30%)', r.exN === 1 && r.exW === 0.3);
  ok('tab renders', r.tab && !r.err); ok('no page errors', !errs.length); await b.close(); })();

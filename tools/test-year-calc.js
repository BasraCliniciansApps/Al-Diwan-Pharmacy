const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(() => { const o = {}; userRole = 'owner';
    // أرقام من شاشة الملخص السنوي الحقيقية
    const C = { m: 0.3, opening: 33269038 * 1.3, closing: 19623269 * 1.3, openCost: 33269038, P: 137523130, closeCost: 19623269, cogs: 151168899, R: 178635000, profit: 27466101, growth: -13645769, growthPct: -0.41, disc: 0, y: {} };
    window.lgSumData = () => ({ T: () => 0 }); window.lgSumCalc = () => C; window.lgStockSaleValue = () => 33269038 * 1.3; window.lgStockCostValue = () => 33269038; window.lgExps = () => [];
    const yr = new Date().getFullYear() - 1; exYr = yr; lsSet('diwanYrCalc', JSON.stringify({ monthly: 3000000, close: 'entered' }));
    products.length = 0; products.push({ id: 1, name: 'A', qty: 5, counted: true, price: 1, costPrice: 1 }, { id: 2, name: 'B', qty: 5, counted: false, price: 1, costPrice: 1 });
    let Y = exYrCalc(yr); o.entered = { g: Math.round(Y.g), net: Math.round(Y.net), exp: Y.exp, counted: Y.counted };
    lsSet('diwanYrCalc', JSON.stringify({ monthly: 3000000, close: 'cost' })); Y = exYrCalc(yr); o.cost = { g: Math.round(Y.g), net: Math.round(Y.net) };
    lsSet('diwanYrCalc', JSON.stringify({ monthly: 1000000, close: 'entered' })); o.edit = Math.round(exYrCalc(yr).net);
    C.disc = 1000000; o.disc = Math.round(exYrCalc(yr).g); C.y = { incDisc: true }; o.discOnce = Math.round(exYrCalc(yr).g); C.disc = 0; C.y = {};
    window.lgSalesByMonth = () => ({ by: new Map([['m', { cost: 1000, costRev: 1250 }]]), cnt: 7 }); const ya = exYrCalc(yr); o.auto = { m: Math.round(ya.m * 1000) / 1000, g: Math.round(ya.g) };
    lsSet('diwanYrCalc', JSON.stringify({ monthly: 3000000, close: 'entered', margin: 40 })); o.manual = Math.round(exYrCalc(yr).m * 100) / 100; lsSet('diwanYrCalc', JSON.stringify({ monthly: 3000000, close: 'entered' })); window.lgSalesByMonth = () => ({ by: new Map(), cnt: 0 });
    lsSet('diwanYrCalc', JSON.stringify({ monthly: 1000000, close: 'entered' })); const html = exYrHtml(); o.html = html.includes('خاسرة بعد المصروفات') === false && html.length > 500; o.hasUnchangedNote = html.includes('لا يعدّل عليه شيئاً');
    lsSet('diwanYrCalc', JSON.stringify({ monthly: 3000000, close: 'entered' })); o.verdict = exYrHtml().includes('خاسرة بعد المصروفات') && exYrHtml().includes('الجرد غير مكتمل');
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('entered closing: gross 27,466,101 and net = gross - 36M', r.entered.g === 27466101 && r.entered.net === 27466101 - 36000000 && r.entered.exp === 36000000);
  ok('cost option (stock = opening): gross 41.1M, net +5.1M', r.cost.g === 41111870 && r.cost.net === 41111870 - 36000000);
  ok('monthly expenses editable and recalculated', r.edit === 27466101 - 12000000);
  ok('verdict by net + incomplete-count warning', r.verdict);
  ok('counted share 50%', r.entered.counted === 0.5);
  ok('supplier payment discount always added once, whatever the summary flag', r.disc === 27466101 + 1000000 && r.discOnce === 27466101 + 1000000);
  { const m = 0.25, g = 178635000 - (33269038 * 1.3 / (1 + m) + 137523130 - 19623269 * 1.3 / (1 + m)) + 0; ok('margin auto from our sales (25% markup) recomputes stock cost', r.auto.m === 0.25 && Math.abs(r.auto.g - Math.round(g)) <= 1); }
  ok('manual margin overrides', r.manual === 0.4);
  ok('no page errors', !errs.length); await b.close(); })();

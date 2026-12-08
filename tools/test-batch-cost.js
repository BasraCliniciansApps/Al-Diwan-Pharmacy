const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(() => { const o = {}; userRole = 'owner';
    const P = { id: 960001, name: 'CostT', price: 18000, costPrice: 12000, qty: 15, loose: 0, subCount: 10, subType: 'قرص', subPrice: 1800, bt: { '2027_03': { q: 10 }, '2027_09': { q: 5 } }, expiryDates: ['2027-03', '2027-09'], barcodes: [] };
    products.push(P);
    puAll = [{ id: 'r1', date: '2026-01-01', createdTs: '1', items: [{ pid: 960001, qty: 10, cost: 15000, expiry: '2027-03', applied: true }] }, { id: 'r2', date: '2026-06-01', createdTs: '2', items: [{ pid: 960001, qty: 5, cost: 12000, expiry: '2027-09', applied: true }] }];
    const mk = (extra) => Object.assign({ pid: 960001, name: 'CostT', qty: 1, price: 18000, unit: 'pack' }, extra);
    initBillEditor(); bill = emptyInvoice();
    bill.items = [mk({ qty: 12 })]; billPlan(); billSnapCosts(); o.auto = bill.items[0].cost;   // تُسحب تلقائياً: 10 من 2027-03 و2 من 2027-09
    bill.items = [mk({ qty: 2, exp: '2027-03' })]; billPlan(); billSnapCosts(); o.b03 = bill.items[0].cost;
    bill.items = [mk({ qty: 1, exp: '2027-09' })]; billPlan(); billSnapCosts(); o.b09 = bill.items[0].cost;
    // قطعة من دفعة 2027-03 (10 قطع بالعبوة): 15000/10
    bill.items = [mk({ qty: 3, unit: 'part', exp: '2027-03' })]; billPlan(); billSnapCosts(); o.part = bill.items[0].cost;
    // سطر بدفعة بلا وارد مسجّل بتاريخها: كلفة المادة الأخيرة
    bill.items = [mk({ qty: 1, exp: '2030-01' })]; billSnapCosts(); o.fallback = bill.items[0].cost;
    // تعديل فاتورة: السطر بلا تغيير يحتفظ بكلفته القديمة 15000 رغم أن كلفة المادة الآن 12000
    const prev = [mk({ qty: 2, exp: '2027-03', cost: 15000 })]; bill.items = [mk({ qty: 3, exp: '2027-03' })]; billSnapCosts(prev); o.editKeep = bill.items[0].cost;
    // غير المالك: لا كلفة للدفعة (تبقى كلفة المادة إن وُجدت)
    userRole = 'seller'; bill.items = [mk({ qty: 1, exp: '2027-03' })]; billSnapCosts(); o.seller = bill.items[0].cost; userRole = 'owner';
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('auto-allocated 12 boxes = weighted (10@15000 + 2@12000)/12 = 14500', Math.round(r.auto) === 14500);
  ok('batch 2027-03 cost 15000', r.b03 === 15000);
  ok('batch 2027-09 cost 12000', r.b09 === 12000);
  ok('part from 2027-03 = 15000/10', r.part === 1500);
  ok('unknown batch date falls back to product cost', r.fallback === 12000);
  ok('edited unchanged line keeps its old cost 15000', r.editKeep === 15000);
  ok('non-owner uses product cost only', r.seller === 12000);
  ok('no page errors', !errs.length); await b.close(); })();

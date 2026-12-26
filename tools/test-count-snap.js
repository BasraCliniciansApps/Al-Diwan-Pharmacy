// الجرد: لقطات المخزن (حساب القيمة، الحفظ المحلي، الحذف)
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(() => {
    products.length = 0; products.push({ id: 1, name: 'A', price: 1000, costPrice: 800, qty: 10, loose: 0 }, { id: 2, name: 'B', price: 500, costPrice: 0, qty: 4, loose: 0 }, { id: 3, name: 'C', price: 300, costPrice: 200, qty: 0, loose: 0 });
    const c = cnSnapCalc();
    userRole = 'owner'; document.body.insertAdjacentHTML('beforeend', '<div id="cnBox"></div>');
    cnSnaps = [{ id: 's1', date: '2026-11-30', label: 'x', ts: '2026-11-30T10:00:00Z', n: 1, counted: 0, noCost: 0, cost: 5000, saleAll: 6000, saleCosted: 6000 }, { id: 's0', date: '2026-10-31', label: 'y', ts: '2026-10-31T10:00:00Z', n: 1, counted: 0, noCost: 0, cost: 4000, saleAll: 5000, saleCosted: 5000 }];
    cnSnapRender(); const html = document.getElementById('cnBox').innerHTML;
    return { c, diff: html.includes('+1,000'), btn: html.includes('cnSnapTake') }; });
  console.log(JSON.stringify(r));
  const ok = r.c.n === 2 && r.c.noCost === 1 && r.c.cost === 8000 && r.c.saleCosted === 10000 && r.c.saleAll === 12000 && r.diff && r.btn && !errs.length;
  console.log(ok ? 'PASS stock snapshots' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

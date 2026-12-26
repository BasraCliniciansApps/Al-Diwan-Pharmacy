// الجرد: تفاصيل الفرق بين قائمة الجرد والمخزن الحالي
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(() => {
    products.length = 0; products.push({ id: 1, name: 'A', price: 1000, qty: 10, loose: 0 }, { id: 2, name: 'B', price: 500, qty: 4, loose: 0 }, { id: 3, name: 'C', price: 300, qty: 2, loose: 0 }, { id: 4, name: 'D', price: 100, qty: 5, loose: 0, arch: true });
    const l = { id: 'L', name: 'x', date: '2026-12-01', frozen: true, rows: [
      { id: 'a', pid: 1, unit: 'pack', cnt: '10', price: '1000' },   // مطابق
      { id: 'b', pid: 2, unit: 'pack', cnt: '4', price: '600' },     // سعر يختلف: +400
      { id: 'd', pid: 4, unit: 'pack', cnt: '3', price: '100' },     // مؤرشفة: +300
      { id: 'e', pid: 3, unit: 'pack', cnt: '', price: '300' }       // C بالقائمة بلا عدد: -600
    ], trash: [] };                                                    // C غير مضافة: -600
    const D = cnDiffCalc(l); userRole = 'owner'; document.body.insertAdjacentHTML('beforeend', '<div id="cnBox"></div>'); cnDiffRender(l);
    return { tl: D.tl, ts: D.ts, n: D.rows.length, why: D.rows.map(x => x.why).sort(), html: document.getElementById('cnBox').innerHTML.includes('تفاصيل الفرق') }; });
  console.log(JSON.stringify(r));
  const ok = r.tl === 10000 + 2400 + 300 && r.ts === 10000 + 2000 + 0 + 600 && r.n === 3 && r.html && r.why.includes('السعر يختلف') && r.why.includes('مادة مؤرشفة') && r.why.includes('في القائمة بلا عدد (لم يُجرد)') && !errs.length;
  console.log(ok ? 'PASS count diff' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

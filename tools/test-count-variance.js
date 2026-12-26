// الجرد: تقرير الفروقات (المجرود مقابل النظام وقت التثبيت) مع سبب لكل مادة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(() => {
    products.length = 0; products.push({ id: 1, name: 'A', price: 1000, qty: 10 }, { id: 2, name: 'B', price: 500, qty: 4 }, { id: 3, name: 'C', price: 300, qty: 2 });
    const l = { id: 'V', name: 'x', date: '2026-12-01', frozen: true, frozenAt: '2026-12-20T10:00:00Z', apply: true, groups: [], trash: [], rows: [
      { id: 'a', pid: 1, unit: 'pack', cnt: '8', price: '1000', fz: 10 },   // نقص 2 = -2000
      { id: 'b', pid: 2, unit: 'pack', cnt: '5', price: '500', fz: 4 },    // زيادة 1 = +500
      { id: 'c', pid: 3, unit: 'pack', cnt: '2', price: '300', fz: 2 },    // مطابق
      { id: 'd', pid: 3, unit: 'part', cnt: '1', price: '100' } ] };       // بلا عدد نظام
    cnLists = [l]; cnStoreLocal(); userRole = 'owner'; document.body.insertAdjacentHTML('beforeend', '<div id="cnBox"></div>');
    const V = cnVarCalc(l); cnVarRender('V'); cnVarReason('V', 'a', 'تالفة');
    const html = document.getElementById('cnBox').innerHTML, saved = cnLocal().find(x => x.id === 'V').rows.find(x => x.id === 'a').rs;
    return { shV: V.shV, suV: V.suV, net: V.net, same: V.same, noBase: V.noBase, n: V.rows.length, saved, html: html.includes('تالفة') && html.includes('تقرير الفروقات') }; });
  console.log(JSON.stringify(r), errs.join('|'));
  const ok = r.shV === -2000 && r.suV === 500 && r.net === -1500 && r.same === 1 && r.noBase === 1 && r.n === 2 && r.saved === 'تالفة' && r.html && !errs.length;
  console.log(ok ? 'PASS count variance report' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1); })();

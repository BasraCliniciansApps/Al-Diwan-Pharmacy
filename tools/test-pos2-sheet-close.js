// الورقة السفلية (خصم/آجل...) تُغلق بالضغط خارجها أو على زر الماسح، ولا تُغلق بالضغط داخلها أو على أزرار فتحها
const { chromium } = require('playwright');
let fails = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 780 } }); const errs = []; pg.on('pageerror', e => errs.push(e.message));
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(2500);
  await pg.evaluate(() => { products.length = 0; products.push({ id: 1, name: 'A', price: 1000, qty: 9 }); bill = emptyInvoice(); posOpen(); });
  await pg.waitForTimeout(500);
  const open = async k => { await pg.evaluate(k => { p2.acc = null; p2Acc(k); }, k); await pg.waitForTimeout(200); };
  const isOpen = () => pg.evaluate(() => !!p2.acc && !!document.querySelector('.p2-acc-b.open'));
  await open('cr'); ok(await isOpen(), 'القسم مفتوح');
  await pg.click('.p2-acc-b.open .p2-sec'); await pg.waitForTimeout(250); ok(await isOpen(), 'الضغط داخل القسم لا يغلقه');
  await pg.click('#p2Q'); await pg.waitForTimeout(300); ok(!(await isOpen()), 'الضغط على خانة البحث (خارجه) يغلقه');
  await open('disc'); await pg.click('.p2-empty, .p2-list, #p2Main', { position: { x: 20, y: 20 }, force: true }).catch(() => {}); await pg.waitForTimeout(300); ok(!(await isOpen()), 'الضغط على المنطقة الفارغة يغلقه');
  await open('cr'); const sc = await pg.$('.p2-top button, #p2Scan, .p2-scan'); const sels = await pg.evaluate(() => [...document.querySelectorAll('#p2Ov button')].slice(0, 6).map(x => x.className + '|' + x.id + '|' + (x.getAttribute('onclick') || '').slice(0, 40)));
  console.log(JSON.stringify(sels));
  await pg.evaluate(() => { const bt = [...document.querySelectorAll('#p2Ov button')].find(x => /p2Scan|p2Cam/.test(x.getAttribute('onclick') || '')); if (bt) { window.__scanBtn = true; bt.click(); } });
  await pg.waitForTimeout(400); const st = await pg.evaluate(() => ({ b: window.__scanBtn, acc: p2.acc, op: !!document.querySelector('.p2-acc-b.open') })); console.log(JSON.stringify(st)); ok(st.b && !st.acc && !st.op, 'الضغط على زر الماسح/الكاميرا يغلقه');
  await pg.evaluate(() => { try { document.getElementById('barcodeModal').style.display = 'none'; if (typeof bcClose === 'function') bcClose(); } catch (e) { /* */ } });
  await open('cr'); await pg.click('.p2-pills .p2-pill:first-child'); await pg.waitForTimeout(250); ok(await isOpen() && await pg.evaluate(() => p2.acc === 'disc'), 'أزرار الفتح تبدّل القسم ولا تغلقه');
  ok(errs.length === 0, 'لا أخطاء صفحة ' + errs.join('|'));
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

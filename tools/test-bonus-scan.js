// قارئ الباركود داخل نافذة البونص: النافذة تُخفى أثناء المسح، الكاميرا تقرأ رغم وجود Swal، وتعود النافذة بعد القراءة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    products.push({ id: 'T-P1', name: 'Zzbonus Test', barcode: '6291234567894', qty: 5, price: 1000, costPrice: 500 });
    lgBreqAdd(); await w(600);
    o.open = !!document.getElementById('swQN');
    startBarcodeCamera = () => { }; // لا كاميرا في الاختبار
    lgbScan(); await w(300);
    o.hidden = getComputedStyle(document.querySelector('.swal2-container')).visibility === 'hidden' && document.getElementById('barcodeModal').style.display === 'flex';
    // القراءة يجب ألا تُمنع بسبب Swal المفتوح
    try { barcodeFound('6291234567894'); } catch (e) { o.err = String(e); } await w(500);
    o.read = document.getElementById('swQN') && document.getElementById('swQN').value === 'Zzbonus Test';
    o.back = getComputedStyle(document.querySelector('.swal2-container')).visibility !== 'hidden' && !document.body.classList.contains('bc-over');
    return o; });
  console.log(JSON.stringify(r));
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) process.exitCode = 1; };
  ok('bonus dialog opens', r.open); ok('dialog hidden and scanner shown while scanning', r.hidden);
  ok('scan inside the open dialog reads the product (not blocked by Swal)', r.read); ok('dialog is back after the scan', r.back);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

// معاينة قبل الطباعة: الإعداد، نافذة المعاينة، حفظ PDF، وربطها بملصقات A4 والفاتورة والملصقات الحرارية
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 780 } }), pg = await ctx.newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}, wait = ms => new Promise(r => setTimeout(r, ms));
    localStorage.removeItem('diwanPreview');
    // 1) الإعداد
    shDeviceRows(); const sw = document.getElementById('pvOnSw'); o.swExists = !!sw; o.offByDefault = !pvOn() && !sw.checked;
    sw.checked = true; sw.dispatchEvent(new Event('change')); o.turnedOn = pvOn();
    // 2) ملصقات A4: المعاينة ثم الرجوع لا تطبع
    let printed = 0; lblPrintNow = () => { printed++; };
    const items = [{ id: 1, name: 'Test Item', price: 1000, bc: '2000000000015' }]; const c = lblCfg();
    const pr = lblPrint(c, items); for (let k = 0; k < 20 && !document.querySelector('#pvOv img'); k++) await wait(500);
    o.ov = !!document.getElementById('pvOv'); o.imgs = document.querySelectorAll('#pvOv img').length;
    o.imgOk = document.querySelector('#pvOv img') && document.querySelector('#pvOv img').naturalWidth > 100;
    // حفظ PDF
    let saved = null; window.dlTry = async (blob, name) => { const u = new Uint8Array(await blob.arrayBuffer()); saved = { name, head: String.fromCharCode(...u.slice(0, 5)), size: u.length }; return 'downloaded'; };
    document.querySelector('#pvOv .pv-b.pdf').click(); await wait(2500);
    o.pdf = saved; o.stillOpen = !!document.getElementById('pvOv');
    document.querySelector('#pvOv .pv-b.no').click(); await pr; o.printedAfterBack = printed;
    // طباعة من المعاينة
    const pr2 = lblPrint(c, items); for (let k = 0; k < 20 && !document.querySelector('#pvOv .pv-b.go'); k++) await wait(500); document.querySelector('#pvOv .pv-b.go').click(); await pr2; o.printedAfterGo = printed;
    // 3) المعاينة معطلة: طباعة مباشرة
    pvSet(false); await lblPrint(c, items); o.directWhenOff = printed === 2 && !document.getElementById('pvOv');
    // 4) فاتورة A4: عنصر billSheet تجريبي
    pvSet(true); const d = { remove() {} };   // نستعمل #billSheet الحقيقي (مخفي في الصفحة، فيُصوَّر خارج الشاشة)
    let invPrinted = 0; const pr3 = pvInvoice(() => { invPrinted++; }); for (let k = 0; k < 20 && !document.querySelector('#pvOv .pv-b.go'); k++) await wait(500);
    o.invOv = !!document.querySelector('#pvOv .pv-pg.flow img'); document.querySelector('#pvOv .pv-b.go').click(); await pr3; o.invPrinted = invPrinted; d.remove();
    // 5) ملصقات حرارية: canvases
    const cvs = lblThCanvases(c, [items[0]], true); const pr4 = pvThermalCanvases(cvs, 'l'); await wait(300);
    o.thFix = !!document.querySelector('#pvOv .pv-pg.fix img'); document.querySelector('#pvOv .pv-x').click(); o.thBack = (await pr4) === false;
    // 6) إيصال حراري: مفتاح عرض الورق 58/80 يعيد رسم الصورة ويُرجع العرض المختار عند الطباعة
    const cv = document.createElement('canvas'); cv.width = 600; cv.height = 900; const g = cv.getContext('2d'); g.fillStyle = 'white'; g.fillRect(0, 0, 600, 900); g.fillStyle = 'black'; g.fillRect(50, 50, 500, 60);
    const pr5 = pvThermalReceipt(cv.toDataURL('image/png'), 576, 'r'); await wait(600);
    o.segBtns = document.querySelectorAll('#pvOv .pv-seg button[data-w]').length; const w0 = document.querySelector('#pvOv img').naturalWidth;
    document.querySelector('#pvOv .pv-seg button[data-w="384"]').click(); await wait(900);
    o.w58 = document.querySelector('#pvOv img').naturalWidth; o.w80 = w0; document.querySelector('#pvOv .pv-b.go').click(); o.chosen = await pr5;
    const pr6 = pvThermalReceipt(cv.toDataURL('image/png'), 576, 'r'); await wait(600); document.querySelector('#pvOv .pv-b.no').click(); o.backIsZero = !(await pr6);
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('setting row: off by default, toggle turns on', r.swExists && r.offByDefault && r.turnedOn);
  ok('A4 labels preview shows page image', r.ov && r.imgs >= 1 && r.imgOk);
  ok('PDF saves a real PDF and keeps preview open', r.pdf && r.pdf.head === '%PDF-' && r.pdf.size > 1000 && r.stillOpen);
  ok('back does not print; print button does', r.printedAfterBack === 0 && r.printedAfterGo === 1);
  ok('preview off = direct print, no overlay', r.directWhenOff);
  ok('invoice preview + print callback', r.invOv && r.invPrinted === 1);
  ok('thermal canvases preview fixed-size, back returns false', r.thFix && r.thBack);
  ok('receipt preview: 58/80 toggle redraws and print returns chosen width', r.segBtns === 2 && r.w58 === 460 && r.w80 === 636 && r.chosen === 384 && r.backIsZero);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

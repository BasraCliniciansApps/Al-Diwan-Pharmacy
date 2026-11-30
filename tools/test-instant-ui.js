const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner';
    const P = { id: 888001, name: 'TestMed 10mg', price: 1000, qty: 2, loose: 0, barcodes: [], barcode: '' }; products.push(P);
    let rendered = 0; const orig = window.renderCatalog; window.renderCatalog = function () { rendered++; };
    window.saveProductsDelta = () => new Promise(r => setTimeout(() => r(true), 3000));   // سحابة بطيئة
    const t0 = performance.now(); const pr = catAddCode(P, '1234567890123'); await new Promise(r => setTimeout(r, 50));
    out.renderedBeforeCloud = rendered > 0; out.barcodeAppliedNow = P.barcodes.includes('1234567890123'); out.msAtCheck = Math.round(performance.now() - t0);
    // فشل الحفظ: يرجع ويعيد الرسم
    window.saveProductsDelta = async () => false; rendered = 0; P.barcodes = []; P.barcode = '';
    await catAddCode(P, '9999999999994'); out.rolledBack = P.barcodes.length === 0; out.reRenderedOnFail = rendered >= 2;
    // إعادة محاولة الصورة
    const im = document.createElement('img'); im.setAttribute('onerror', "this.dataset.removed='1'"); document.body.appendChild(im);
    im.src = ImgStore.RAW + 'images/none_' + Date.now() + '.jpg'; await new Promise(r => setTimeout(r, 1500));
    out.retryCount = im.dataset.rt || '0'; out.notRemovedYet = !im.dataset.removed;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

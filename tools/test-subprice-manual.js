const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }); let fail = 0;
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4000);
  const r = await pg.evaluate(() => {
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    const $ = id => document.getElementById(id), out = {};
    const base = { id: 9991, name: 'T', price: 12500, subCount: 100, subType: '1' };
    // مادة جديدة: تلقائي 250 ثم كتابة 125 يدوياً
    $('fPrice').value = '12500'; fillRetailForm(Object.assign({}, base, { subPrice: '', subManual: undefined }));
    out.auto = $('fSubPrice').value;
    $('fSubPrice').value = '125'; $('fSubPrice').dispatchEvent(new Event('input')); $('fSubPrice').oninput && $('fSubPrice').oninput();
    const rd = readRetailForm(); out.read = [rd.subPrice, rd.subManual];
    // إعادة فتح بعد الحفظ
    fillRetailForm(Object.assign({}, base, { subPrice: rd.subPrice, subManual: rd.subManual })); out.reopen = $('fSubPrice').value;
    // تغيير سعر العلبة بعد كتابة اليدوي ← يرجع تلقائياً (15000/100=150 → 250)
    $('fPrice').value = '15000'; retailAutoPrice(true); out.afterPrice = $('fSubPrice').value;
    // ثم يمكن كتابة يدوي جديد يبقى حتى مع retailAutoPrice() بلا تغيير سعر
    $('fSubPrice').value = '200'; $('fSubPrice').dispatchEvent(new Event('input')); $('fSubPrice').oninput && $('fSubPrice').oninput(); retailAutoPrice(true); out.manual2 = $('fSubPrice').value;
    // مادة محفوظة بعلامة قديمة (سعر مرجعي مختلف عن الحالي) تُعرض تلقائية
    fillRetailForm(Object.assign({}, base, { price: 14000, subPrice: 125, subManual: 12500 })); out.stale = [$('fSubPrice').dataset.manual, $('fSubPrice').value];
    // التطبيع عند الحفظ
    const q = { price: 14000, subCount: 100, subPrice: 125, subManual: 12500 }; subManualNorm(q); out.norm = [q.subPrice, q.subManual];
    const q2 = { price: 12500, subCount: 100, subPrice: 125, subManual: 12500 }; subManualNorm(q2); out.norm2 = [q2.subPrice, q2.subManual];
    // مسح الحقل يعيده تلقائياً
    $('fPrice').value = '12500'; fillRetailForm(Object.assign({}, base, { subPrice: '', subManual: false })); out.cleared = $('fSubPrice').value;
    const rd2 = readRetailForm(); out.read2 = [rd2.subPrice, rd2.subManual];
    // تلقائي محفوظ بعلامة false يبقى تلقائياً
    fillRetailForm(Object.assign({}, base, { subPrice: 250, subManual: false })); out.autoSaved = [$('fSubPrice').value, $('fSubPrice').dataset.manual];
    return out;
  });
  const exp = { auto: '250', read: [125, 12500], reopen: '125', afterPrice: '250', manual2: '200', stale: ['', '250'], norm: [250, false], norm2: [125, 12500], cleared: '250', read2: [250, false], autoSaved: ['250', ''] };
  for (const k in exp) { const ok = JSON.stringify(r[k]) === JSON.stringify(exp[k]); if (!ok) fail++; console.log((ok ? 'ok ' : 'FAIL ') + k + ' = ' + JSON.stringify(r[k])); }
  console.log('fail=' + fail); await b.close(); process.exit(fail ? 1 : 0); })();

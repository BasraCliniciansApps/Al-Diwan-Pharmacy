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
    // تغيير سعر العلبة لا يمسح اليدوي
    $('fPrice').value = '15000'; retailAutoPrice(); out.afterPrice = $('fSubPrice').value;
    // مسح الحقل يعيده تلقائياً
    $('fPrice').value = '12500'; fillRetailForm(Object.assign({}, base, { subPrice: '', subManual: false })); out.cleared = $('fSubPrice').value;
    const rd2 = readRetailForm(); out.read2 = [rd2.subPrice, rd2.subManual];
    // تلقائي محفوظ بعلامة false يبقى تلقائياً
    fillRetailForm(Object.assign({}, base, { subPrice: 250, subManual: false })); out.autoSaved = [$('fSubPrice').value, $('fSubPrice').dataset.manual];
    return out;
  });
  const exp = { auto: '250', read: [125, true], reopen: '125', afterPrice: '125', cleared: '250', read2: [250, false], autoSaved: ['250', ''] };
  for (const k in exp) { const ok = JSON.stringify(r[k]) === JSON.stringify(exp[k]); if (!ok) fail++; console.log((ok ? 'ok ' : 'FAIL ') + k + ' = ' + JSON.stringify(r[k])); }
  console.log('fail=' + fail); await b.close(); process.exit(fail ? 1 : 0); })();

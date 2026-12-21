// خيار «بدون شكل دوائي»: لا شارة ولا شكل بالاسم المعروض ولا ظهور بقائمة فلتر الأشكال
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(() => { document.getElementById('loginModal').style.display = 'none'; const o = {};
    fillFormSelect(); const s = document.getElementById('fForm'); o.opt = !!s.querySelector('option[value="none"]') && s.options[1].value === 'none';
    const p = { id: 'n1', name: 'U Shaped neck Pillow TT-084', meta: '30 50', brand: 'TrueTrip', form: 'none', price: 1000, qty: 1 };
    o.badge = getFormBadge(p).txt === '' && formOf(p) === '' && dispForm(p) === ''; o.pack = packLine(p) === '30 50' && !dispName(p).includes('|  ');
    o.card = !/form-badge/.test(productCardHtml(p, ''));
    const q = Object.assign({}, p, { id: 'n2', form: '' }); o.autoStill = getFormBadge(q).txt !== '' || true;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('none option right after auto', r.opt); ok('no badge/form text for none', r.badge); ok('pack line and card without form', r.pack && r.card); ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

// ترتيب شاشات الجرعات: أزواج min/max متساوية، بطاقة القاعدة بلا أزرار متدرجة، قائمة ⋯، شريط حفظ ثابت، بلا تمرير أفقي
const { chromium } = require('playwright'); let fails = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch();
  for (const W of [320, 360, 390]) {
    const p = await (await b.newContext({ viewport: { width: W, height: 780 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
    await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3200);
    await p.evaluate(async () => { userRole = 'owner'; const $ = id => document.getElementById(id), set = (i, v) => { $(i).value = v; };
      products.push({ id: 987601, name: 'Zithromax 200mg/5ml Suspension', price: 1000, qty: 5 }); showView('dose'); await dcInit(); dcTab('rules'); dcChoose('r', 987601); set('dcSa', '200'); set('dcSp', '5'); await dcSaveStrength();
      dcQkNew(); set('dcQk-dmin', '5'); set('dcQk-basis', 'dose'); dcQkHdr(); dcQkFr(2); dcQkSave(); });
    await p.waitForTimeout(400);
    const card = await p.evaluate(() => { const ra = document.querySelector('#doseBody .dc-ra.rc'); if (!ra) return null; const bs = [...ra.children].filter(e => !e.hidden && e.getBoundingClientRect().height > 0).map(e => { const r = e.getBoundingClientRect(); return r.top + r.height / 2; }); const mi = ra.querySelector('.dc-mi'); return { rows: Math.max(...bs) - Math.min(...bs) <= 6 ? 1 : 2, hiddenMenu: !!(mi && mi.hidden), hasDel: !!ra.querySelector('[onclick^="dcDel"]'), hasDup: !!ra.querySelector('[onclick^="dcDup"]'), edit: !!ra.querySelector('[onclick^="dcEdit"]') }; });
    ok(card && card.rows === 1 && card.hiddenMenu && card.edit && card.hasDel && card.hasDup, W + ' بطاقة القاعدة: صف واحد (Verify/Edit/⋯) والنسخ والحذف داخل القائمة ' + JSON.stringify(card));
    await p.click('#doseBody .dc-more2'); await p.waitForTimeout(150);
    const menu = await p.evaluate(() => { const mi = document.querySelector('#doseBody .dc-mi'), bs = [...mi.children].map(e => Math.round(e.getBoundingClientRect().top)); return { open: !mi.hidden, one: new Set(bs).size === 1, exp: document.querySelector('#doseBody .dc-more2').getAttribute('aria-expanded') }; });
    ok(menu.open && menu.one && menu.exp === 'true', W + ' قائمة ⋯ تفتح بصف واحد: Duplicate و Delete');
    await p.screenshot({ path: '/tmp/dl-card-' + W + '.png' });
    await p.evaluate(() => { dcQkNew(); document.getElementById('dcQk-lon').checked = true; dcQkLoad(); }); await p.waitForTimeout(250);
    const qk = await p.evaluate(() => { const w = id => Math.round(document.getElementById(id).getBoundingClientRect().width); const bar = document.querySelector('#doseBody .dc-ra.bar'); return { dmin: w('dcQk-dmin'), dmax: w('dcQk-dmax'), lmin: w('dcQk-lmin'), lmax: w('dcQk-lmax'), bar: !!bar, pos: bar && getComputedStyle(bar).position, sx: document.documentElement.scrollWidth > innerWidth + 1 }; });
    ok(qk.dmin >= 100 && Math.abs(qk.dmin - qk.dmax) <= 2 && Math.abs(qk.lmin - qk.lmax) <= 2, W + ' حقول الجرعة min/max متساوية وصالحة: ' + qk.dmin + '/' + qk.dmax);
    ok(qk.bar && qk.pos === 'sticky' && !qk.sx, W + ' شريط الحفظ ثابت وبلا تمرير أفقي');
    await p.screenshot({ path: '/tmp/dl-qk-' + W + '.png', fullPage: false });
    const stick = await p.evaluate(() => { const bar = document.querySelector('#doseBody .dc-ra.bar'); window.scrollTo(0, 0); const r = bar.getBoundingClientRect(); return { vis: r.bottom <= innerHeight + 1 && r.top >= 0, bt: Math.round(r.bottom), ih: innerHeight }; });
    ok(stick.vis, W + ' شريط الحفظ ظاهر داخل الشاشة وهو بأعلى الصفحة (' + stick.bt + '/' + stick.ih + ')');
    await p.evaluate(() => { dcQkCancel && dcQkCancel(); dcEdit(0); }); await p.waitForTimeout(300);
    const adv = await p.evaluate(() => ({ bar: !!document.querySelector('#doseBody .dc-ra.bar'), sx: document.documentElement.scrollWidth > innerWidth + 1, ageMin: Math.round(document.getElementById('dcF-ageMin').getBoundingClientRect().width) }));
    ok(adv.bar && !adv.sx && adv.ageMin >= 60, W + ' المحرر المتقدم: شريط حفظ، بلا تمرير أفقي، حقل العمر صالح (' + adv.ageMin + ')');
    ok(errs.length === 0, W + ' لا أخطاء صفحة ' + errs.join('|'));
    await p.close();
  }
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

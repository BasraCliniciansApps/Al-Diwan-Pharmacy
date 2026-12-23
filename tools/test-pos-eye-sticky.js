// شاشة البيع: شريط البحث/الباركود ثابت أعلى القائمة، وزر العين يعرض معاينة الفاتورة دون إصدار
const { chromium } = require('playwright');
let fails = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch(); const errs = [];
  for (const W of [390, 360]) {
    const pg = await b.newPage({ viewport: { width: W, height: 780 } }); pg.on('pageerror', e => errs.push(e.message));
    await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(3000);
    await pg.evaluate(() => { products.length = 0; for (let i = 1; i <= 14; i++) products.push({ id: i, name: 'Item ' + i, price: 1000 + i, qty: 50 }); bill = emptyInvoice(); posOpen(); for (let i = 1; i <= 14; i++) posAdd(i, 'pack', 1); billChanged(); p2Render(); });
    await pg.waitForTimeout(600);
    const top0 = await pg.evaluate(() => Math.round(document.querySelector('.p2-bar').getBoundingClientRect().top));
    await pg.evaluate(() => { const m = document.getElementById('p2Main'); m.scrollTop = 900; });
    await pg.waitForTimeout(250);
    const st = await pg.evaluate(() => ({ top: Math.round(document.querySelector('.p2-bar').getBoundingClientRect().top), sc: document.getElementById('p2Main').scrollTop }));
    ok(st.sc > 100, W + ' القائمة تمرّرت فعلاً (' + st.sc + ')');
    ok(Math.abs(st.top - top0) <= 1, W + ' الشريط لم يتحرك (' + top0 + ' → ' + st.top + ')');
    const g = await pg.evaluate(() => { const r = e => document.querySelector(e).getBoundingClientRect(); const q = r('#p2Q'), ey = r('#p2Eye'), a = r('#p2Auto'), c = r('.p2-cam'), bar = r('.p2-bar'); return { qw: Math.round(q.width), eh: Math.round(ey.height), ah: Math.round(a.height), ch: Math.round(c.height), inside: ey.right <= bar.right + 1 && ey.left >= bar.left - 1 && c.left >= bar.left - 1 }; });
    console.log(W, JSON.stringify(g));
    ok(g.eh === g.ah && g.ah === g.ch && g.inside, W + ' الأزرار بنفس الارتفاع وداخل الشاشة');
    await pg.screenshot({ path: '/tmp/p2-' + W + '.png' });
    // قائمة الفواتير المعلّقة تظهر فوق الشريط الثابت لا خلفه
    await pg.evaluate(() => { p2HeldSet([{ id: 'h1', bill: { items: [{ pid: 1, qty: 1, price: 1000, name: 'A' }] }, tot: 1000 }, { id: 'h2', bill: { items: [{ pid: 2, qty: 1, price: 1000, name: 'B' }] }, tot: 2000 }]); p2HeldOpen = true; p2HeldRender(); });
    await pg.waitForTimeout(250);
    const hv = await pg.evaluate(() => { const h = document.getElementById('p2Held').getBoundingClientRect(), bar = document.querySelector('.p2-bar').getBoundingClientRect(); const y = Math.round((Math.max(h.top, bar.top) + Math.min(h.bottom, bar.bottom)) / 2), x = Math.round(bar.left + bar.width / 2); const el = document.elementFromPoint(x, y); return { overlap: Math.min(h.bottom, bar.bottom) > Math.max(h.top, bar.top), inHeld: !!(el && el.closest('#p2Held')) }; });
    ok(hv.overlap && hv.inHeld, W + ' قائمة التعليق فوق شريط البحث (تتداخل=' + hv.overlap + ')');
    await pg.screenshot({ path: '/tmp/p2h-' + W + '.png' });
    await pg.evaluate(() => { p2HeldOpen = false; p2HeldSet([]); p2HeldRender(); });
    await pg.click('#p2Eye'); let n = 0; for (; n < 60 && !(await pg.$('#pvOv img')); n++) await pg.waitForTimeout(100);
    ok(!!(await pg.$('#pvOv img')), W + ' زر العين يعرض المعاينة (' + n * 100 + 'ms)');
    ok(await pg.evaluate(() => !bill.issued && !document.querySelector('#pvOv .pv-b.go')), W + ' بلا إصدار وبلا زر طباعة');
    await pg.click('#pvOv .pv-x'); await pg.waitForTimeout(300);
    ok(!(await pg.$('#pvOv')), W + ' الرجوع يغلق المعاينة');
    await pg.evaluate(() => { bill = emptyInvoice(); billChanged(); p2Render(); });
    await pg.click('#p2Eye'); await pg.waitForTimeout(400);
    ok(!(await pg.$('#pvOv')), W + ' فاتورة فارغة: لا معاينة');
    await pg.close();
  }
  ok(errs.length === 0, 'لا أخطاء صفحة ' + errs.join('|'));
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

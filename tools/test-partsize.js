// حجم الجزء التلقائي: أرقام عربية، حذف الحجم القديم، متابعة تغيير العدد للمادة المحفوظة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; showView('stock'); openFormModal(); await w(500);
    const m = document.getElementById('fMeta'), c = document.getElementById('fSubCount'), s = document.getElementById('fSubType');
    const set = (meta, cnt) => { m.value = meta; c.value = cnt; c.dispatchEvent(new Event('input', { bubbles: true })); };
    set('٣٠', '3'); o.arabic = s.value;
    set('30', '3'); o.latin = s.value;
    set('30', '35'); o.stale = s.value;            // 30 لا تقبل القسمة على 35: لا يبقى 10
    set('30', '5'); o.back = s.value;               // 6
    s.value = '7'; s.dispatchEvent(new Event('change')); set('30', '3'); o.manual = s.value;   // اختيار يدوي لا يُمسح
    // مادة محفوظة حجمها تلقائي: تغيير العدد يحدّث الحجم
    const p = { id: 880001, name: 'ZZ Part', meta: '30', subCount: 3, subType: '10', qty: 1, price: 1000 }; products.push(p); closeFormModal(); openFormModal(p.id); await w(400);
    const c2 = document.getElementById('fSubCount'), s2 = document.getElementById('fSubType'); c2.value = '5'; c2.dispatchEvent(new Event('input', { bubbles: true })); o.saved = s2.value;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('Arabic digits computed', r.arabic === '10'); ok('latin digits', r.latin === '10'); ok('stale size cleared', r.stale === ''); ok('recomputed after count change', r.back === '6');
  ok('manual value kept', r.manual === '7'); ok('saved auto size follows count change', r.saved === '6'); ok('no page errors', errs.length === 0); await b.close(); })();

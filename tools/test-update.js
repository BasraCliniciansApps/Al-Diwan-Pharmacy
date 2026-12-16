// إشعار التحديث: يذكر رقم النسخة الجديدة والحالية، ويعرض رقم النسخة في الإعدادات
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4000);
  const r = await pg.evaluate(async () => { const w = ms => new Promise(r => setTimeout(r, ms)), o = {};
    o.api = !!window.__appUpdate; o.real = window.__appUpdate.state().cur || ''; if (!o.real) window.__appUpdate.onVer('diwan-v1166'); o.cur = window.__appUpdate.state().cur;
    o.line = (document.getElementById('verLine') || {}).textContent || '';
    document.getElementById('formModal') && (document.getElementById('formModal').style.display = 'flex');   // نافذة مفتوحة: لا إعادة تحميل تلقائي
    window.__appUpdate.onVer('diwan-v1170'); await w(300);
    const bar = document.getElementById('updBar'); o.shown = !!bar && getComputedStyle(bar).display !== 'none'; o.txt = bar ? bar.textContent : '';
    o.btn = !!document.getElementById('updBtn'); return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('api present', r.api); ok('current version learned', /^\d+$/.test(r.cur)); ok('version shown in settings', r.line.includes(r.cur));
  ok('banner shown', r.shown); ok('banner names new version 1170', /1170/.test(r.txt)); ok('banner names current 1166', r.txt.includes('(الحالية ' + r.cur + ')')); ok('update button', r.btn);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs); await b.close(); })();

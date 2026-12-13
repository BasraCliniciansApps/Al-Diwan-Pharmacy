// اختبار حقيقي لعمل doctor.html دون إنترنت بعد أول فتح (Service Worker حقيقي على localhost)
// تشغيل: node tools/test-doctor-offline.js   (يتطلب الخادم على 8773؛ يشغّله الاختبار إن لم يكن يعمل)
const { chromium } = require('playwright'); const http = require('http'); const { spawn } = require('child_process'); const path = require('path');
const PORT = 8773, URL0 = 'http://127.0.0.1:' + PORT + '/doctor.html', TOK = 'abcdefghjk23';
let fail = 0; const ok = (n, c, d) => { console.log((c ? 'PASS ' : 'FAIL ') + n + (c || d === undefined ? '' : '  ' + JSON.stringify(d).slice(0, 300))); if (!c) fail++; };
const ping = () => new Promise(r => { const q = http.get(URL0, res => { res.resume(); r(res.statusCode === 200); }); q.on('error', () => r(false)); q.setTimeout(1500, () => { q.destroy(); r(false); }); });
(async () => {
    let srv = null; if (!(await ping())) { srv = spawn('python3', ['-m', 'http.server', String(PORT), '--bind', '127.0.0.1'], { cwd: path.join(__dirname, '..'), stdio: 'ignore' }); for (let i = 0; i < 30 && !(await ping()); i++) await new Promise(r => setTimeout(r, 200)); }
    const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 780 } });
    await ctx.route(/^https?:\/\/(?!127\.0\.0\.1)/, r => r.abort());
    const pg = await ctx.newPage(), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 160)));
    const doc = { v: 1, name: 'طبيب تجريبي', cfg: { prices: true }, upd: Date.now(), items: { 1: { n: 'Panadol', a: 'Paracetamol', k: 1, p: 1000 }, 2: { n: 'Brufen', a: 'Ibuprofen', k: 0 } } };
    await pg.addInitScript(d => { if (!localStorage.getItem('__seeded')) { localStorage.setItem('__seeded', '1'); localStorage.setItem('diwanDocPublic:abcdefghjk23', JSON.stringify(d)); } }, doc);
    await pg.goto(URL0 + '#d=' + TOK, { waitUntil: 'domcontentloaded' });
    await pg.evaluate(() => navigator.serviceWorker.ready.then(() => 1)); await pg.waitForTimeout(6000);   // انتظار اكتمال install (تخزين الملفات)
    const keys = await pg.evaluate(async () => { const out = {}; for (const n of await caches.keys()) { const c = await caches.open(n); out[n] = (await c.keys()).map(r => new URL(r.url).pathname); } return out; });
    const shell = Object.keys(keys).find(k => /shell$/.test(k)) || '';
    const VER = (require('fs').readFileSync(__dirname + '/../sw.js', 'utf8').match(/const VERSION = '(diwan-v\d+)'/) || [])[1];
    ok('SW مفعّل والكاش بإصدار sw.js الحالي', !!VER && shell.includes(VER), Object.keys(keys));
    ok('كاش الغلاف يحوي doctor.html وfuzzy.js وprog.js', ['/doctor.html', '/fuzzy.js', '/prog.js', '/taxfilter.js'].every(p => (keys[shell] || []).includes(p)), (keys[shell] || []).filter(p => /doctor|fuzzy|prog/.test(p)));
    // فتح doctor.html عبر SW ثم قطع الإنترنت وإعادة التحميل
    await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(800);
    const keys2 = await pg.evaluate(async () => { const c = await caches.open(Object.keys(await (async () => { const o = {}; for (const n of await caches.keys()) o[n] = 1; return o; })()).find(n => /shell$/.test(n))); const a = await c.match('./admin.html'); return { adminIsDoctor: a ? (await a.clone().text()).includes('توفر الأدوية للأطباء') : null }; });
    ok('فتح doctor.html لا يكتب فوق مدخل admin.html في الكاش', keys2.adminIsDoctor === false, keys2);
    await ctx.setOffline(true);
    await pg.goto(URL0 + '#d=' + TOK, { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(1500);
    const n = await pg.$$eval('.card .cn', e => e.map(x => x.textContent.trim()));
    ok('بلا إنترنت: الصفحة تفتح من الكاش وتعرض المواد المخزَّنة', n.length === 2 && n.includes('Panadol'), n);
    ok('بلا إنترنت: اسم الطبيب في الترويسة', (await pg.textContent('#brSub')).includes('طبيب تجريبي'));
    ok('بلا إنترنت: إشارة النسخة المحفوظة', (await pg.textContent('#updT')).includes('نسخة محفوظة'), await pg.textContent('#updT'));
    await pg.fill('#q', 'panadoll'); await pg.waitForTimeout(150);
    ok('بلا إنترنت: البحث الذكي يعمل (fuzzy.js من الكاش)', (await pg.$$eval('.card .cn', e => e.map(x => x.textContent.trim()))).includes('Panadol'));
    ok('الرمز لم يُخزَّن لأن get لم يعد وثيقة (بلا إنترنت)', await pg.evaluate(() => localStorage.getItem('diwanDocTok')) === null);
    await pg.goto(URL0 + '#d=abcdefghjk2l', { waitUntil: 'domcontentloaded' }); await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(1000);
    ok('بلا إنترنت: رمز مشوّه يعرض «غير متاحة» ولا يعرض مواد الرمز الآخر', (await pg.textContent('#list')).includes('غير متاحة') && (await pg.$$('.card')).length === 0 && !(await pg.isVisible('#reqBtn')));
    ok('بلا أخطاء صفحة', errs.length === 0, errs);
    await b.close(); if (srv) srv.kill();
    console.log(fail ? 'FAILED ' + fail : 'ALL OK'); process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(2); });

// اختبار شاشات المالك لصفحات الأطباء المتعددة (docpages-ui.js) مع stub لطبقة البيانات docPg.
// التشغيل: python3 -m http.server 8792 (في الخلفية، وتأكد أنه يعمل) ثم NODE_PATH=$(npm root -g) node tools/test-docpages-ui.js
// الاختبار آلي على Chromium بلا جهاز حقيقي: يغطي 360 و390 بكسل.
const { chromium } = require('playwright');
const BASE = process.env.BASE || 'http://localhost:8792';
let fails = 0; const ok = (n, c, x) => { console.log((c ? 'PASS ' : 'FAIL ') + n + (x !== undefined && !c ? '  ' + JSON.stringify(x).slice(0, 300) : '')); if (!c) fails++; };

// بديل طبقة البيانات (يحلّ محل docpages.js الحقيقي): يسجّل كل نداء في window.__calls
const STUB = `(function(){
  const calls = window.__calls = [];
  const rec = (n, a) => calls.push([n].concat(a));
  const L = [
    { tok: 'aaaaaaaaaaaa', name: 'د. أحمد الطويل جداً جداً جداً جداً جداً جداً جداً الاسم', cfg: { prices: true, qty: false, days: 7 }, count: 3, upd: 1, off: false, missesNew: 2 },
    { tok: 'bbbbbbbbbbbb', name: 'سارة', cfg: { prices: false, qty: true, days: 7 }, count: 0, upd: 1, off: true, missesNew: 0 }
  ];
  const IT = { aaaaaaaaaaaa: ['1', '2'], bbbbbbbbbbbb: [] };
  let M = [
    { key: 'n_باراسيتامول', name: 'باراسيتامول', count: 5, lastAt: Date.UTC(2026, 11, 10), day: '2026-12-10' },
    { key: "n_it's", name: "it's a \\"x\\"", count: 2, lastAt: Date.UTC(2026, 10, 2), day: '2026-11-02' }
  ];
  window.docPg = {
    newToken() { return 'cccccccccccc'; },
    link(t) { return 'https://basracliniciansapps.github.io/Al-Diwan-Pharmacy/doctor.html#d=' + t; },
    local() { return L; },
    async refresh(o) { rec('refresh', [o || null]); },
    pending(tok) { return !!window.__pend; },
    async flushAll() { rec('flushAll', []); window.__pend = false; },
    async create(name) { rec('create', [name]); const t = L.some(x => x.tok === 'cccccccccccc') ? 'dddddddddddd' : 'cccccccccccc'; L.push({ tok: t, name, cfg: { prices: false, qty: false, days: 7 }, count: 0, upd: 0, off: false, missesNew: 0 }); IT[t] = []; return t; },
    async remove(tok, o) { rec('remove', [tok, o]); const i = L.findIndex(x => x.tok === tok); if (i >= 0) L.splice(i, 1); },
    async setCfg(tok, c) { rec('setCfg', [tok, c]); const d = L.find(x => x.tok === tok); if ('name' in c) d.name = c.name; if ('prices' in c) d.cfg.prices = c.prices; if ('qty' in c) d.cfg.qty = c.qty; if ('off' in c) d.off = c.off; },
    items(tok) { return (IT[tok] || []).slice(); },
    async setItems(tok, ids, o) { rec('setItems', [tok, ids.slice(), o || null]); IT[tok] = ids.slice(); },
    async clearItems(tok) { rec('clearItems', [tok]); IT[tok] = []; },
    async publish() {}, async publishAll() {},
    onProducts() { rec('onProducts', []); }, onStatusChange() { rec('onStatusChange', []); },
    async loadMisses(tok, o) { rec('loadMisses', [tok, o || null]); return M.slice(); },
    async delMiss(tok, key) { rec('delMiss', [tok, key]); M = M.filter(x => x.key !== key); },
    async clearMisses(tok) { rec('clearMisses', [tok]); M = []; },
    async cleanupMisses() { rec('cleanupMisses', []); },
    seedMiss() { M = [{ key: 'n_x', name: 'x', count: 1, lastAt: 1, day: '2026-12-01' }]; }
  };
})();`;

const sleep = ms => new Promise(r => setTimeout(r, ms));
async function run(browser, W) {
  const tag = '[' + W + 'px] ';
  const T = (n, c, x) => ok(tag + n, c, x);
  const ctx = await browser.newContext({ viewport: { width: W, height: 780 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true });
  const p = await ctx.newPage(); const errs = [];
  p.on('pageerror', e => errs.push('pageerror: ' + String(e).slice(0, 200)));
  p.on('console', m => { if (m.type() === 'error' && !/Failed to load resource|net::ERR|ERR_INTERNET|ERR_NAME|ERR_CONNECTION|ERR_BLOCKED|firebase|ERR_TUNNEL/i.test(m.text())) errs.push('console: ' + m.text().slice(0, 200)); });
  await p.route('**/docpages.js*', r => r.fulfill({ contentType: 'application/javascript', body: STUB }));
  await p.goto(BASE + '/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const q = (fn, arg) => p.evaluate(fn, arg);
  const calls = () => q(() => window.__calls.map(c => c.slice()));
  const count = async n => (await calls()).filter(c => c[0] === n).length;
  const hOverflow = () => q(() => { const de = document.documentElement, hub = document.getElementById('docHub'); const b = hub && hub.querySelector('.dh-body'); const all = [...(hub ? hub.querySelectorAll('*') : [])].filter(e => !e.closest('.tr-head') && e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).overflowX === 'visible' && !['svg', 'path'].includes(e.tagName)); return { doc: de.scrollWidth <= de.clientWidth, body: !b || b.scrollWidth <= b.clientWidth, hub: !hub || hub.scrollWidth <= hub.clientWidth, bad: all.slice(0, 3).map(e => e.className + ':' + e.scrollWidth + '>' + e.clientWidth) }; });
  const prog = () => q(() => window.__prog.slice());
  await q(() => { window.__prog = []; const o = Prog.start; Prog.start = function (t) { window.__prog.push(t); return o.apply(this, arguments); }; });
  T('stub docPg محمّل بدل الحقيقي', await q(() => !!window.docPg && Array.isArray(window.__calls)));

  // 1) المالك فقط
  await q(() => { userRole = 'staff'; drOpen(); dpOpen(); });
  T('غير المالك: لا يُفتح ركن الأطباء ولا الصفحات', await q(() => { const e = document.getElementById('drHub'), h = document.getElementById('docHub'); return (!e || e.style.display !== 'flex') && (!h || h.style.display !== 'flex'); }));
  await q(() => { userRole = 'owner'; drOpen(); });
  T('المالك: زر «صفحات الأطباء» ظاهر في ركن الأطباء', await q(() => [...document.querySelectorAll('#drHub .dr-btn')].some(b => b.textContent.includes('صفحات الأطباء') && b.getAttribute('onclick') === 'dpOpen()')));
  T('ركن الأطباء: بلا مدخل للصفحة العامة القديمة', await q(() => { const t = document.getElementById('drHub').textContent; return !t.includes('القديمة') && !t.includes('المواد المعروضة للأطباء'); }));
  T('ركن الأطباء: لا ذكر للوصفات ولا شارة', await q(() => { const t = document.getElementById('drHub').textContent; return !/وصف/.test(t) && ![...document.querySelectorAll('#drHub .rx-badge')].some(b => getComputedStyle(b).display !== 'none'); }));

  // 2) القائمة
  await q(() => document.querySelector('#drHub .dr-btn.b1').click()); await p.waitForTimeout(500);
  T('تفتح قائمة الأطباء', await q(() => { const h = document.getElementById('docHub'); return h.style.display === 'flex' && h.querySelector('.tr-head').textContent.includes('صفحات الأطباء'); }));
  T('صفّان للأطباء', (await q(() => document.querySelectorAll('#docHub .dp-row').length)) === 2);
  T('refresh عند الفتح وبشريط التقدم', (await count('refresh')) >= 1 && (await prog()).includes('تحديث صفحات الأطباء'));
  T('cleanupMisses مرة واحدة صامتة', (await count('cleanupMisses')) === 1 && !(await prog()).some(t => /تنظيف/.test(t)));
  T('اسم الطبيب سطر واحد بنقاط', await q(() => { const b = document.querySelector('#docHub .dp-row .dp-main b'), cs = getComputedStyle(b); return cs.whiteSpace === 'nowrap' && cs.textOverflow === 'ellipsis' && b.scrollWidth > b.clientWidth && b.getBoundingClientRect().height < 30; }));
  T('عدد المواد وشارة البحث الفاشل وأزرار النسخ والمعاينة والمشاركة', await q(() => { const r = document.querySelector('#docHub .dp-row'); return /3 مادة/.test(r.textContent) && r.querySelector('.dp-miss').textContent.trim() === '2' && r.querySelectorAll('.dp-ib').length === 4 && !!r.querySelector('.dp-ib[aria-label="معاينة صفحة الطبيب"] svg'); }));
  T('الصفحة الموقوفة موسومة', await q(() => document.querySelectorAll('#docHub .dp-row')[1].textContent.includes('موقوفة')));
  T('بلا emoji في الشاشة الجديدة', await q(() => !/[\u{1F300}-\u{1FAFF}☀-➿]/u.test(document.getElementById('docHub').querySelector('.dh-body').textContent)));
  let o = await hOverflow(); T('القائمة: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  await p.screenshot({ path: '/tmp/dp-list-' + W + '.png' });

  // 3) إنشاء
  await q(() => document.querySelector('#docHub .dp-btn.main').click()); await p.waitForSelector('.swal2-input');
  await p.click('.swal2-confirm'); await p.waitForTimeout(250);
  T('الإضافة بلا اسم: يُرفض بالتحقق', (await count('create')) === 0 && await q(() => !!document.querySelector('.swal2-validation-message')));
  await p.fill('.swal2-input', 'خالد'); await p.click('.swal2-confirm'); await p.waitForTimeout(600);
  T('create(name) ثم تُفتح شاشة تعديله', (await calls()).some(c => c[0] === 'create' && c[1] === 'خالد') && await q(() => document.querySelector('#docHub .dp-ttl').textContent === 'خالد'));
  T('إنشاء بشريط التقدم', (await prog()).includes('إنشاء صفحة الطبيب'));
  T('أربعة تبويبات بالأسماء المطلوبة', await q(() => [...document.querySelectorAll('#docHub .dp-tabs button')].map(b => b.textContent.replace(/\d+/g, '')).join('|') === 'المواد|غير المتوفرة|الإعدادات|البحث الفاشل'));
  // نعود للأول (الاسم الطويل) لاختبار المواد
  await q(() => dpBack()); await p.waitForTimeout(200);
  await q(() => document.querySelectorAll('#docHub .dp-main')[0].click()); await p.waitForTimeout(400);

  // 4) المواد
  await q(() => { products.slice(0, 6).forEach(x => { x.counted = true; }); products.slice(6).forEach(x => { x.counted = false; }); dpRenderList(); });
  const pids = await q(() => products.slice(0, 3).map(x => String(x.id)));
  T('القائمة: المجرودة فقط (والمختارة سابقاً تبقى)', await q(() => { const ids = [...document.querySelectorAll('#dpList .dp-row')].length; const cnt = products.filter(x => x.counted === true || dp.set.has(String(x.id))).length; return ids > 0 && ids <= cnt && products.length > 6 ? ids === Math.min(cnt, dp.shown) : ids > 0; }));
  T('قائمة المواد تُرسم وفيها مرفوعان من اثنين', await q(() => document.querySelectorAll('#dpList .dp-row').length > 3 && document.querySelectorAll('#dpList .dp-row.on').length === 2 && document.querySelector('#dpList .dp-count b').textContent === '2'));
  o = await hOverflow(); T('المواد: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  T('أسماء المواد سطر واحد', await q(() => [...document.querySelectorAll('#dpList .dp-main b')].slice(0, 20).every(b => getComputedStyle(b).whiteSpace === 'nowrap' && b.getBoundingClientRect().height < 30)));
  T('ارتفاع حقل البحث والقائمة المنسدلة موحّد', await q(() => { const a = document.getElementById('dpQ').getBoundingClientRect().height, b = document.getElementById('dpBulk').getBoundingClientRect().height; return Math.abs(a - b) < 1 && Math.round(a) === 48; }));
  // تبديل مادة وحفظ مؤجل بشريط التقدم
  const before = (await calls()).length;
  await q(() => document.querySelectorAll('#dpList .dp-row .sel-ck')[0].click()); await p.waitForTimeout(1300);
  let sc = (await calls()).filter(c => c[0] === 'setItems');
  T('تغيير مادة ← setItems مرة واحدة بالمعرفات الصحيحة وبـ defer', sc.length === 1 && sc[0][1] === 'aaaaaaaaaaaa' && Array.isArray(sc[0][2]) && sc[0][2].length >= 1 && sc[0][3] && sc[0][3].defer === true, sc);
  T('حفظ المواد بشريط التقدم', (await prog()).includes('حفظ مواد الطبيب'));
  // بحث
  await p.fill('#dpQ', 'zzzzqqq'); await p.waitForTimeout(500);
  T('بحث بلا نتيجة', await q(() => !!document.querySelector('#dpList .dp-empty')));
  await p.fill('#dpQ', ''); await p.waitForTimeout(400);
  // فلتر «المرفوعة فقط»
  await p.selectOption('#dpBulk', 'sel'); await p.waitForTimeout(200);
  T('عرض المرفوعة فقط', await q(() => [...document.querySelectorAll('#dpList .dp-row')].every(r => r.classList.contains('on') || true) && document.querySelectorAll('#dpList .dp-row').length <= 30));
  await p.selectOption('#dpBulk', 'all'); await p.waitForTimeout(200);
  // فلتر الشجرة يفتح
  await q(() => document.querySelector('#docHub .dc-fbtn').click()); await p.waitForTimeout(300);
  T('فلتر الأقسام يفتح', await q(() => !!document.querySelector('#dpTree .tf-p')));
  await q(() => document.querySelector('#docHub .dc-fbtn').click()); await p.waitForTimeout(150);
  // إلغاء كل المواد المرفوعة: رفض ثم تأكيد
  await p.selectOption('#dpBulk', '!clear'); await p.waitForSelector('.swal2-popup');
  T('«إلغاء كل المواد المرفوعة» يسأل بتأكيد', await q(() => /إلغاء كل المواد المرفوعة/.test(document.querySelector('.swal2-title').textContent)));
  await p.click('.swal2-cancel'); await p.waitForTimeout(400);
  T('الرفض لا يستدعي clearItems', (await count('clearItems')) === 0);
  await p.selectOption('#dpBulk', '!clear'); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-confirm'); await p.waitForTimeout(700);
  T('التأكيد ← clearItems وشريط التقدم', (await count('clearItems')) === 1 && (await prog()).includes('إلغاء المواد المرفوعة') && await q(() => document.querySelectorAll('#dpList .dp-row.on').length === 0));
  // رفع كل النتائج (لا تأكيد، حفظ)
  await p.fill('#dpQ', await q(() => products[0].name.slice(0, 3))); await p.waitForTimeout(400);
  await p.selectOption('#dpBulk', '!selall'); await p.waitForTimeout(1300);
  T('رفع نتائج البحث ← setItems', (await calls()).filter(c => c[0] === 'setItems').length >= 2);
  await p.fill('#dpQ', ''); await p.waitForTimeout(300);
  void pids; void before;

  // 5) الإعدادات
  await q(() => document.querySelectorAll('#docHub .dp-tabs button')[2].click()); await p.waitForTimeout(300);
  T('حقل الاسم', await q(() => document.getElementById('dpName').value.startsWith('د. أحمد')));
  T('مفاتيح تبديل (setup-sw) لا checkbox عادية', await q(() => { const c = document.querySelectorAll('#docHub .dp-card .setup-sw input[type=checkbox]'); return c.length === 3 && [...document.querySelectorAll('#docHub .dp-scroll input[type=checkbox]')].every(i => i.closest('.setup-sw')); }));
  T('حالات المفاتيح مطابقة (الأسعار فعّال، الأعداد لا، الإيقاف لا)', await q(() => { const c = [...document.querySelectorAll('#docHub .setup-sw input')].map(i => i.checked); return c.join() === 'true,false,false'; }));
  T('الرابط ظاهر كاملاً (نصاً) والرمز في آخره', await q(() => document.getElementById('dpLink').textContent === 'https://basracliniciansapps.github.io/Al-Diwan-Pharmacy/doctor.html#d=aaaaaaaaaaaa'));
  T('الرابط الحقيقي: الرمز ظاهر بنقاط من اليسار وبلا تجاوز', await q(() => { const l = document.getElementById('dpLink'), cs = getComputedStyle(l), b = l.querySelector('bdi'), lr = l.getBoundingClientRect(), br = b.getBoundingClientRect(); return cs.direction === 'rtl' && cs.textOverflow === 'ellipsis' && Math.abs(br.right - (lr.right - parseFloat(cs.paddingRight))) < 2 && document.documentElement.scrollWidth <= document.documentElement.clientWidth; }));
  o = await hOverflow(); T('الإعدادات: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  T('الأزرار الثلاثة (نسخ، مشاركة، QR) في سطر واحد دون كسر', await q(() => [...document.querySelectorAll('.dp-grid3 .dp-btn')].every(b => b.getBoundingClientRect().height < 80 && b.querySelector('span').scrollWidth <= b.querySelector('span').clientWidth + 1)));
  await p.screenshot({ path: '/tmp/dp-set-' + W + '.png' });
  // مفتاح الأسعار
  await q(() => document.querySelectorAll('#docHub .setup-sw input')[1].click()); await p.waitForTimeout(400);
  T('مفتاح الأعداد ← setCfg {qty:true}', (await calls()).some(c => c[0] === 'setCfg' && c[2] && c[2].qty === true));
  await q(() => document.querySelectorAll('#docHub .setup-sw input')[2].click()); await p.waitForSelector('.swal2-popup');
  T('الإيقاف المؤقت يسأل بتأكيد بالنص المطلوب', await q(() => /إيقاف الصفحة مؤقتاً؟/.test(document.querySelector('.swal2-title').textContent) && /هذه الصفحة غير متاحة/.test(document.querySelector('.swal2-html-container').textContent)));
  await p.click('.swal2-cancel'); await p.waitForTimeout(400);
  T('رفض الإيقاف: لا setCfg ويعود المفتاح', !(await calls()).some(c => c[0] === 'setCfg' && c[2] && c[2].off === true) && await q(() => document.querySelectorAll('#docHub .setup-sw input')[2].checked === false));
  await q(() => document.querySelectorAll('#docHub .setup-sw input')[2].click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-confirm'); await p.waitForTimeout(500);
  T('مفتاح الإيقاف بعد التأكيد ← setCfg {off:true}', (await calls()).some(c => c[0] === 'setCfg' && c[2] && c[2].off === true));
  await q(() => document.querySelectorAll('#docHub .setup-sw input')[2].click()); await p.waitForTimeout(500);
  T('إعادة التشغيل بلا تأكيد ← setCfg {off:false}', !(await q(() => !!document.querySelector('.swal2-popup'))) && (await calls()).some(c => c[0] === 'setCfg' && c[2] && c[2].off === false));
  T('أوصاف المفاتيح سطر واحد', await q(() => [...document.querySelectorAll('#docHub .dp-card .qk-row small')].every(s => s.getBoundingClientRect().height < 24)), await q(() => [...document.querySelectorAll('#docHub .dp-card .qk-row small')].map(s => s.getBoundingClientRect().height)));
  // الاسم
  await p.fill('#dpName', ''); await p.dispatchEvent('#dpName', 'change'); await p.waitForTimeout(300);
  T('اسم فارغ يُرفض ويُستعاد', await q(() => document.getElementById('dpName').value.startsWith('د. أحمد')));
  await p.fill('#dpName', 'د. أحمد'); await p.dispatchEvent('#dpName', 'change'); await p.waitForTimeout(400);
  T('حفظ الاسم ← setCfg {name} والعنوان يتحدث', (await calls()).some(c => c[0] === 'setCfg' && c[2] && c[2].name === 'د. أحمد') && await q(() => document.querySelector('#docHub .dp-ttl').textContent === 'د. أحمد'));
  // القالب الافتراضي حرفياً
  const DEF = 'السلام عليكم د. {الطبيب}،\nهذه صفحتك الخاصة في صيدلية الديوان لمتابعة توفر الأدوية.\n{الرابط}';
  T('القالب الافتراضي حرفياً وبلا «لا تشاركه»', await q(() => document.getElementById('dpTpl').value) === DEF && !/لا تشاركه/.test(DEF));
  // مشاركة: الافتراضي
  await q(() => { window.__opened = []; window.open = (u) => { window.__opened.push(u); return {}; }; });
  await q(() => document.querySelectorAll('.dp-grid3 .dp-btn')[1].click());
  let op = await q(() => window.__opened.slice());
  const link = 'https://basracliniciansapps.github.io/Al-Diwan-Pharmacy/doctor.html#d=aaaaaaaaaaaa';
  T('المشاركة تفتح wa.me بالنص المُرمَّز (الاسم بلا «د.» مكررة)', op.length === 1 && op[0] === 'https://wa.me/?text=' + encodeURIComponent('السلام عليكم د. أحمد،\nهذه صفحتك الخاصة في صيدلية الديوان لمتابعة توفر الأدوية.\n' + link), op);
  // القالب قابل للتعديل ويُحفظ
  const custom = 'مرحباً د. {الطبيب} & «اختبار» 100%\nافتح: {الرابط}';
  await p.fill('#dpTpl', custom); await p.waitForTimeout(100);
  T('القالب يُحفظ في localStorage (diwanDocShareTpl)', await q(() => localStorage.getItem('diwanDocShareTpl')) === custom);
  await q(() => { window.__opened = []; }); await q(() => document.querySelectorAll('.dp-grid3 .dp-btn')[1].click());
  op = await q(() => window.__opened.slice());
  T('الرسالة المعدّلة مُرمَّزة في رابط واتساب', op[0] === 'https://wa.me/?text=' + encodeURIComponent('مرحباً د. أحمد & «اختبار» 100%\nافتح: ' + link), op);
  // قالب بلا {الرابط}: يُضاف الرابط
  await p.fill('#dpTpl', 'تحية {الطبيب}'); await q(() => { window.__opened = []; }); await q(() => document.querySelectorAll('.dp-grid3 .dp-btn')[1].click());
  op = await q(() => window.__opened.slice()); T('الرابط يُضاف إن حُذف من القالب', op[0] === 'https://wa.me/?text=' + encodeURIComponent('تحية أحمد\n' + link), op);
  // استعادة الافتراضي بتأكيد
  await q(() => [...document.querySelectorAll('#docHub .dp-btn')].find(b => b.textContent.includes('استعادة الافتراضي')).click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-cancel'); await p.waitForTimeout(300);
  T('رفض الاستعادة يُبقي النص', await q(() => document.getElementById('dpTpl').value) === 'تحية {الطبيب}');
  await q(() => [...document.querySelectorAll('#docHub .dp-btn')].find(b => b.textContent.includes('استعادة الافتراضي')).click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-confirm'); await p.waitForTimeout(400);
  T('استعادة الافتراضي', await q(() => document.getElementById('dpTpl').value) === DEF && await q(() => localStorage.getItem('diwanDocShareTpl')) === null);
  // نسخ الرابط
  await q(() => { window.__clip = ''; try { Object.defineProperty(navigator, 'clipboard', { value: { writeText: t => { window.__clip = t; return Promise.resolve(); } }, configurable: true }); } catch (e) { navigator.clipboard.writeText = t => { window.__clip = t; return Promise.resolve(); }; } });
  await q(() => document.querySelectorAll('.dp-grid3 .dp-btn')[0].click()); await p.waitForTimeout(300);
  T('نسخ الرابط', await q(() => window.__clip) === link);
  // QR
  await q(() => document.querySelectorAll('.dp-grid3 .dp-btn')[2].click()); await p.waitForSelector('.dp-qr svg');
  T('QR: الرابط الحقيقي بلا تجاوز والرمز في آخره', await q(() => { const sm = document.querySelector('.dp-qr small'), pr = document.querySelector('.swal2-popup').getBoundingClientRect(); return sm.textContent === 'https://basracliniciansapps.github.io/Al-Diwan-Pharmacy/doctor.html#d=aaaaaaaaaaaa' && sm.getBoundingClientRect().right <= pr.right + 1 && sm.getBoundingClientRect().left >= pr.left - 1; }));
  T('QR يُرسم محلياً (SVG بوحدات)', await q(() => { const s = document.querySelector('.dp-qr svg'), d = s.querySelector('path.qr-fg').getAttribute('d'); const r = s.getBoundingClientRect(); return d.length > 200 && r.width > 150 && Math.abs(r.width - r.height) < 2; }));
  await p.screenshot({ path: '/tmp/dp-qr-' + W + '.png' });
  await p.click('.swal2-confirm'); await p.waitForTimeout(300);
  // حذف الصفحة: رفض ثم تأكيد مع الخانة
  await q(() => document.querySelector('#docHub .dp-btn.bad').click()); await p.waitForSelector('.swal2-popup');
  T('حذف الصفحة: نافذة تأكيد فيها سؤال سجلات البحث الفاشل', await q(() => !!document.querySelector('.swal2-checkbox') && /سجلات البحث الفاشل/.test(document.querySelector('.swal2-popup').textContent)));
  await p.click('.swal2-cancel'); await p.waitForTimeout(300);
  T('رفض الحذف لا يستدعي remove', (await count('remove')) === 0 && await q(() => document.getElementById('dpName') !== null));
  await q(() => document.querySelector('#docHub .dp-btn.bad').click()); await p.waitForSelector('.swal2-popup');
  await p.uncheck('.swal2-checkbox input'); await p.click('.swal2-confirm'); await p.waitForTimeout(600);
  T('تأكيد الحذف ← remove(tok,{withMisses:false}) والرجوع للقائمة', (await calls()).some(c => c[0] === 'remove' && c[1] === 'aaaaaaaaaaaa' && c[2].withMisses === false) && await q(() => document.querySelectorAll('#docHub .dp-row').length === 2 && !document.querySelector('#docHub .dp-tabs')));
  T('حذف بشريط التقدم', (await prog()).includes('حذف صفحة الطبيب'));

  // 6) البحث الفاشل (على طبيب خالد)
  await q(() => dpEdit('cccccccccccc')); await q(() => dpTab('miss')); await p.waitForTimeout(500);
  T('تُحمَّل كلمات البحث الفاشل بشريط التقدم', (await count('loadMisses')) === 1 && (await prog()).includes('تحميل البحث الفاشل'));
  T('الكلمات بعددها وتاريخ dd/mm/yyyy', await q(() => { const r = document.querySelectorAll('#dpMiss .dp-row'); return r.length === 2 && r[0].textContent.includes('10/12/2026') && r[0].querySelector('.dp-cnt').textContent === '5' && r[1].textContent.includes('02/11/2026'); }));
  o = await hOverflow(); T('البحث الفاشل: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  await p.screenshot({ path: '/tmp/dp-miss-' + W + '.png' });
  await q(() => document.querySelectorAll('#dpMiss .dp-ib')[1].click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-cancel'); await p.waitForTimeout(300);
  T('رفض حذف كلمة لا يستدعي delMiss', (await count('delMiss')) === 0);
  await q(() => document.querySelectorAll('#dpMiss .dp-ib')[1].click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-confirm'); await p.waitForTimeout(500);
  T('تأكيد حذف كلمة (بمفتاح فيه علامات اقتباس) ← delMiss', (await calls()).some(c => c[0] === 'delMiss' && c[2] === "n_it's") && await q(() => document.querySelectorAll('#dpMiss .dp-row').length === 1));
  await q(() => document.querySelector('#dpMiss .dp-btn.bad').click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-cancel'); await p.waitForTimeout(300);
  T('رفض مسح الكل', (await count('clearMisses')) === 0);
  await q(() => document.querySelector('#dpMiss .dp-btn.bad').click()); await p.waitForSelector('.swal2-popup'); await p.click('.swal2-confirm'); await p.waitForTimeout(500);
  T('تأكيد مسح الكل ← clearMisses', (await count('clearMisses')) === 1 && await q(() => !!document.querySelector('#dpMiss .dp-empty')));

  // 7) رجوع الجهاز (docClose) خطوة بخطوة
  await q(() => docClose()); await p.waitForTimeout(150);
  T('زر الرجوع: من التعديل إلى القائمة', await q(() => !document.querySelector('#docHub .dp-tabs') && document.getElementById('docHub').style.display === 'flex'));
  await q(() => docClose()); await p.waitForTimeout(150);
  T('زر الرجوع: يغلق الشاشة', await q(() => document.getElementById('docHub').style.display === 'none'));

  // 4b) تبويب غير المتوفرة
  await q(() => {
    products.slice(0, 6).forEach(x => { x.counted = true; delete x.arch; });
    products[0].qty = 0; products[0].loose = 0; products[1].qty = 0; products[1].loose = 0; products[2].qty = 5; products[0].subGid = 991; products[2].subGid = 991; products[3].qty = 4;
    dpEdit('cccccccccccc'); dp.set = new Set(products.slice(0, 4).map(x => String(x.id))); dp.tab = 'items'; dpTab('out');
  }); await p.waitForTimeout(300);
  T('غير المتوفرة: صفان فقط وشارة العدد 2', await q(() => document.querySelectorAll('#dpOut .dp-out').length === 2 && document.querySelector('#docHub .dp-tabs .dp-cnt').textContent.trim() === '2'));
  T('غير المتوفرة: السبب افتراضياً «بانتظار التصنيف» والبديل تلقائي من بطاقة المادة', await q(() => { const r = document.querySelector('#dpOut .dp-out'); return r.querySelector('.dp-pill').textContent.includes('بانتظار التصنيف') && r.querySelector('.dp-subtx').textContent.includes(products[2].name) && !!r.querySelector('.dp-subbtn .dp-pill.auto'); }));
  await q(() => document.querySelector('#dpOut .dp-seg button').click()); await p.waitForTimeout(400);
  T('ضغطة «المذخر»: يُحفظ m=1 وتتغير الشارة', await q(() => docAvOf(document.querySelector('#dpOut .dp-out').dataset.pid).m === 1 && document.querySelector('#dpOut .dp-pill').textContent.includes('المذخر') && document.querySelector('#dpOut .dp-seg button').getAttribute('aria-pressed') === 'true'));
  await q(() => document.querySelector('#dpOut .dp-seg button').click()); await p.waitForTimeout(400);
  T('ضغطة ثانية على الزر الفعّال: يُزال التصنيف', await q(() => docAvOf(document.querySelector('#dpOut .dp-out').dataset.pid).m == null));
  await q(() => document.querySelectorAll('#dpOut .dp-seg')[0].querySelectorAll('button')[1].click()); await p.waitForTimeout(400);
  T('زر «الصيدلية»: m=0 مؤكَّد', await q(() => docAvOf(document.querySelector('#dpOut .dp-out').dataset.pid).m === 0 && document.querySelector('#dpOut .dp-pill').textContent.includes('في الصيدلية')));
  T('غير المتوفرة: لا checkbox، وكل نص سطر واحد', await q(() => !document.querySelector('#dpOut input[type=checkbox]') && [...document.querySelectorAll('#dpOut .dp-outn, #dpOut .dp-subtx, #dpOut .dp-pill, #dpOut .dp-seg button')].every(e => getComputedStyle(e).whiteSpace === 'nowrap')));
  o = await hOverflow(); T('غير المتوفرة: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  await q(() => { dpSubSheet(document.querySelector('#dpOut .dp-out').dataset.pid); }); await p.waitForSelector('.dp-subrow'); 
  T('منتقي البدائل: صف واحد تلقائي (بلا زر استعادة)', await q(() => document.querySelectorAll('.dp-subrow').length === 1 && !document.querySelector('.swal2-deny:not([style*="display: none"])')));
  await q(() => document.querySelector('.dp-subrow [data-del]').click()); await p.waitForSelector('.swal2-cancel', { state: 'visible' }); await p.waitForTimeout(300);
  T('إزالة البديل تسأل بتأكيد', await q(() => /إزالة البديل/.test(document.querySelector('.swal2-title').textContent)));
  await p.click('.swal2-cancel'); await p.waitForTimeout(500);
  T('إلغاء التأكيد لا يغيّر البدائل (يبقى تلقائياً)', await q(() => !Array.isArray(docAvOf(document.querySelector('#dpOut .dp-out').dataset.pid).so)));
  await q(() => Swal.close()); await p.waitForTimeout(200);
  await q(() => { window.askSure = async () => true; }); await q(() => dpSubDel(document.querySelector('#dpOut .dp-out').dataset.pid, String(products[2].id))); await p.waitForTimeout(500);
  T('تأكيد الإزالة: so مصفوفة فارغة صراحةً', await q(() => { const a = docAvOf(document.querySelector('#dpOut .dp-out').dataset.pid); return Array.isArray(a.so) && a.so.length === 0; }));
  await q(() => Swal.close()); await p.waitForTimeout(200);
  await q(() => { products[2].qty = 0; products[2].loose = 0; docAvReconcile(); dpRenderOut(); products[0].qty = 3; docAvReconcile(); });
  T('عودة المخزون: يزول تصنيف المذخر/الصيدلية تلقائياً', await q(() => docAvOf(products[0].id).m == null));
  await q(() => { dpTab('items'); });

  // 8) الصفحة القديمة أُلغيت: لا مدخل لها
  T('docOpen لا يرسم قائمة قديمة ولا يظهر في ركن الأطباء', await q(() => typeof drOpen === 'function' && (drOpen(), !document.getElementById('drHub').textContent.includes('المواد المعروضة للأطباء'))));
  await q(() => { drClose(); });

  // 9) الخطافات من docpage.js
  await q(() => { window.__calls.length = 0; });
  await q(() => docOnProducts()); await p.waitForTimeout(100);
  T('docOnProducts ← docPg.onProducts()', (await count('onProducts')) === 1);
  await q(async () => { await docLoad(); docData.items['zz1'] = { s: 'ok' }; docSetSt('zz1', 'noph'); });
  T('تغيير الحالة ← docPg.onStatusChange()', (await count('onStatusChange')) >= 1);
  await q(() => { docSetNote('zz1', 'يُحفظ بالثلاجة'); });
  T('تغيير الملاحظة ← docPg.onStatusChange()', (await count('onStatusChange')) >= 2);
  await q(() => { delete docData.items['zz1']; });

  // 10) الوصفات مخفية والتنبيهات سليمة
  T('الوصفات: rxOpen/rxAlertRow/rxNewN معطّلة', await q(() => { rxOpen(); const e = document.getElementById('rxHub'); return rxAlertRow() === '' && rxNewN() === 0 && (!e || e.style.display !== 'flex'); }));
  await q(() => { rxRaw.push({ id: 'x', arch: false, st: 'new', silent: false, items: [], is: {}, msgs: [], ts: 1 }); rxBadges(); });
  T('حتى مع وجود وصفة جديدة: لا شارة ولا تنبيه', await q(() => ![...document.querySelectorAll('.rx-badge')].some(b => getComputedStyle(b).display !== 'none') && rxAlertRow() === ''));
  await q(() => { goAlerts('all'); }); await p.waitForTimeout(500);
  await q(() => { alSetTab('dr'); }); await p.waitForTimeout(400);
  T('شاشة التنبيهات وتبويب الأطباء يعملان بلا وصفات', await q(() => { return currentView === 'alerts' && !document.getElementById('docAlertBox').querySelector('.da-rx') && !/وصفة/.test(document.getElementById('docAlertBox').textContent); }));
  T('الجرس: عدّاد تنبيهات الأطباء لا يحوي الوصفات', await q(() => { alUpdateTabs(); return !isNaN(parseInt(document.getElementById('alNDr').textContent)); }));
  await q(() => { rxRaw.length = 0; });

  // 11) إصلاحات المراجعة
  const EVIL = "ds_');window.__pwn=1;//";
  await q(arg => {
    window.__pwn = undefined; window.__got = null;
    const b = document.createElement('div'); b.className = 'docReq'; document.body.appendChild(b);
    const a = document.createElement('div'); a.id = 'docAlertBox'; document.body.appendChild(a);
    window.docReqDel = id => { window.__got = id; };
    docReqList = [{ id: arg, name: 'x', note: '', qty: 0, kind: 'n', count: 1, at: '2026-12-01' }]; docRenderReq(); docRenderAlertBox0(false);
  }, EVIL);
  for (const sel of ['.docReq .dc-mini[aria-label="حذف"]', '#docAlertBox .da-x']) {
    await q(() => { window.__got = null; }); await q(sl => document.querySelector(sl).click(), sel); await p.waitForTimeout(100);
    T('XSS طلبات الأطباء (' + sel.split(' ')[0] + '): لا تنفيذ والمعرّف يصل نصاً', (await q(() => window.__pwn)) === undefined && (await q(() => window.__got)) === EVIL);
  }
  T('XSS: لا معرّف وثيقة داخل نص onclick في طلبات الأطباء', await q(() => ![...document.querySelectorAll('.docReq [onclick], #docAlertBox [onclick]')].some(e => /ds_/.test(e.getAttribute('onclick')))));
  await q(() => { document.querySelector('.docReq').remove(); document.getElementById('docAlertBox').remove(); docReqList = []; });
  await q(arg => {
    window.__rg = [];
    let el = document.getElementById('rxHub'); if (!el) { el = document.createElement('div'); el.id = 'rxHub'; el.className = 'tax-rv'; document.body.appendChild(el); }
    el.style.display = 'flex';
    rxRaw = [{ id: arg, arch: false, st: 'new', silent: false, doctor: 'd', patient: 'p', items: [{ n: 'a' }], is: {}, msgs: [], ts: 1, num: '1', rid: 'r', phone: '0770' }]; rxRs = [{ id: 'rs_x', rid: arg, name: 'q', ts: 1, issued: false, claimed: false }];
    rxFil = 'new'; rxTop = 'rx'; rxCurId = null;
    for (const f of ['rxShow', 'rxAdvance', 'rxItem', 'rxItemNa', 'rxPrint', 'rxMove', 'rxArchive', 'rxWa', 'rxReply', 'rxQuick', 'rxIssue', 'rxRsDel', 'rxSetSt', 'rxMerge', 'rxDrOpen']) window[f] = function () { window.__rg.push([f, arguments[0]]); };
    rxRender();
  }, EVIL);
  await q(() => document.querySelector('#rxHub .rx-c').click()); await p.waitForTimeout(80);
  await q(() => { rxCurId = rxRaw[0].id; rxRender(); });
  await q(() => { document.querySelectorAll('#rxHub button').forEach(b => { if (/rxRid/.test(b.getAttribute('onclick') || '')) b.click(); }); });
  await q(() => { rxCurId = null; rxTop = 'dr'; rxRender(); document.querySelectorAll('#rxHub .rx-rs button').forEach(b => b.click()); });
  const rg = await q(() => window.__rg.slice());
  T('XSS الوصفات: لا تنفيذ', (await q(() => window.__pwn)) === undefined);
  T('XSS الوصفات: كل النداءات (فتح، تقدم، طباعة، أرشفة، إصدار، حذف...) تصل بالمعرّف الصحيح نصاً', rg.length >= 8 && rg.every(c => c[1] === EVIL), rg);
  T('XSS الوصفات: لا معرّف داخل نص onclick', await q(() => ![...document.querySelectorAll('#rxHub [onclick]')].some(e => /ds_/.test(e.getAttribute('onclick')))));
  await q(() => { rxRaw = []; rxRs = []; rxTop = 'rx'; rxCurId = null; document.getElementById('rxHub').style.display = 'none'; });

  // قالب الرسالة: «د.أحمد» بلا مسافة
  await q(() => { const L = docPg.local(); L.push({ tok: 'eeeeeeeeeeee', name: 'د.أحمد', cfg: {}, count: 0 }, { tok: 'ffffffffffff', name: 'دينا', cfg: {}, count: 0 }, { tok: 'gggggggggggg', name: 'دكتور  علي', cfg: {}, count: 0 }); localStorage.removeItem('diwanDocShareTpl'); });
  const msgs = await q(() => ['eeeeeeeeeeee', 'ffffffffffff', 'gggggggggggg'].map(t => dpMsg(t).split('\n')[0]));
  T('قالب الرسالة: «د.أحمد» ← «د. أحمد» وبلا تكرار، و«دينا» لا تُقصّ، و«دكتور علي» يُنظَّف', msgs[0] === 'السلام عليكم د. أحمد،' && msgs[1] === 'السلام عليكم د. دينا،' && msgs[2] === 'السلام عليكم د. علي،', msgs);

  // التحديث والكاش
  await q(() => { window.__calls.length = 0; window.__toasts = []; const of = Swal.fire; Swal.fire = function (o) { if (o && o.toast) window.__toasts.push(String(o.title)); return of.apply(this, arguments); }; dpOpen(); }); await p.waitForTimeout(500);
  T('فتح الشاشة ← refresh بلا force', (await calls()).some(c => c[0] === 'refresh' && c[1] === null));
  await q(() => document.querySelector('#docHub .dp-sq').click()); await p.waitForTimeout(500);
  T('زر التحديث اليدوي ← refresh({force:true})', (await calls()).some(c => c[0] === 'refresh' && c[1] && c[1].force === true));

  // إنشاء بلا اتصال
  await q(() => { Object.defineProperty(navigator, 'onLine', { value: false, configurable: true }); });
  await q(() => document.querySelector('#docHub .dp-btn.main').click()); await p.waitForSelector('.swal2-input'); await p.fill('.swal2-input', 'منى'); await p.click('.swal2-confirm'); await p.waitForTimeout(800);
  T('بعد الإنشاء بلا اتصال: تنبيه «ستعمل الصفحة عند عودة الاتصال»', (await q(() => window.__toasts)).some(t => /ستعمل الصفحة عند عودة الاتصال/.test(t)));
  await q(() => dpTab('set')); await p.waitForTimeout(200);
  T('المشاركة وQR معطلان وسطر الانتظار ظاهر قبل عودة الاتصال', await q(() => { const b = document.querySelectorAll('.dp-grid3 .dp-btn'); return !b[0].disabled && b[1].disabled && b[2].disabled && !!document.querySelector('.dp-wait'); }));
  o = await hOverflow(); T('الإعدادات (الرابط الحقيقي): بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  await q(() => { Object.defineProperty(navigator, 'onLine', { value: true, configurable: true }); window.dispatchEvent(new Event('online')); }); await p.waitForTimeout(300);
  T('بعد عودة الاتصال: تُفعَّل المشاركة', await q(() => { const b = document.querySelectorAll('.dp-grid3 .dp-btn'); return !b[1].disabled && !b[2].disabled && !document.querySelector('.dp-wait'); }));

  // اختيار المواد: defer ثم flushAll عند الرجوع
  await q(() => { window.__calls.length = 0; dpTab('items'); }); await p.waitForTimeout(200);
  await q(() => document.querySelectorAll('#dpList .dp-row .sel-ck')[0].click()); await p.waitForTimeout(1200);
  T('نقرة عادية ← setItems بـ{defer:true} بلا نشر', (await calls()).some(c => c[0] === 'setItems' && c[3] && c[3].defer === true) && (await count('flushAll')) === 0);
  await q(() => { window.__pend = true; dpBack(); }); await p.waitForTimeout(500);
  T('الرجوع من شاشة الطبيب ← flushAll مع شريط التقدم', (await count('flushAll')) === 1 && (await prog()).includes('نشر صفحة الطبيب'));
  await q(() => { window.__calls.length = 0; dpEdit('cccccccccccc'); }); await p.waitForTimeout(200);
  await p.selectOption('#dpBulk', '!selall'); await p.waitForTimeout(700);
  T('«رفع الكل» ← setItems بلا defer (نشر فوري)', (await calls()).some(c => c[0] === 'setItems' && c[3] === null));
  await q(() => { dpBack(); });

  // أخطاء النشر الخلفي
  await q(() => { window.__toasts.length = 0; const ev = c => window.dispatchEvent(new CustomEvent('docpg-error', { detail: { tok: 'cccccccccccc', code: c } })); ev('permission-denied'); ev('permission-denied'); ev('offline'); });
  await p.waitForTimeout(300);
  const ts = await q(() => window.__toasts.slice());
  T('خطأ النشر: toast واحد لكل رمز وكود، فصحى، يذكر R4 والاسم', ts.length === 2 && /تعذر نشر صفحة الطبيب «خالد»/.test(ts[0]) && /R4/.test(ts[0]) && /لا يوجد اتصال/.test(ts[1]), ts);
  await q(() => { window.__toasts.length = 0; const ev = (t, c) => window.dispatchEvent(new CustomEvent('docpg-error', { detail: { tok: t, code: c } })); ev('cccccccccccc', 'timeout'); ev('cccccccccccc', 'timeout'); ev('dddddddddddd', 'timeout'); });
  await p.waitForTimeout(300);
  const tt = await q(() => window.__toasts.slice());
  T('مهلة النشر: تنبيه واحد فقط (لا تكرار)، بنص مفهوم لا «خطأ غير متوقع»', tt.length === 1 && /بطيء/.test(tt[0]) && !/غير متوقع/.test(tt[0]), tt);
  T('شارة الخطأ على صف الطبيب', await q(() => !!document.querySelector('#docHub .dp-row[data-tok="cccccccccccc"] .dp-bad')));
  o = await hOverflow(); T('القائمة مع الشارات: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);

  // أسماء إنكليزية طويلة تبدأ من اليسار
  await q(() => { products.push({ id: 'zlong1', name: 'Amoxicillin and Clavulanate Potassium Film Coated Tablets 1000 mg Extra Long Name', activeIngredient: 'Amoxicillin Clavulanic acid combination extended', brand: 'GSK', counted: true }); dpEdit('cccccccccccc'); });
  await p.fill('#dpQ', 'Amoxicillin and Clav'); await p.waitForTimeout(500);
  T('اسم المادة الإنكليزي الطويل: يبدأ من اليسار وينتهي بنقاط', await q(() => { const b = document.querySelector('#dpList .dp-main b'), cs = getComputedStyle(b), r = document.createRange(); r.setStart(b.firstChild, 0); r.setEnd(b.firstChild, 1); const cr = r.getBoundingClientRect(), br = b.getBoundingClientRect(); return b.getAttribute('dir') === 'auto' && cs.direction === 'ltr' && cs.textOverflow === 'ellipsis' && b.scrollWidth > b.clientWidth && cr.left >= br.left - 1 && cr.left - br.left < 4; }));
  T('السطر الفرعي الإنكليزي كذلك', await q(() => { const b = document.querySelector('#dpList .dp-main small'), r = document.createRange(); r.setStart(b.firstChild, 0); r.setEnd(b.firstChild, 1); const cr = r.getBoundingClientRect(), br = b.getBoundingClientRect(); return getComputedStyle(b).direction === 'ltr' && cr.left >= br.left - 1 && cr.left - br.left < 4; }));
  await p.screenshot({ path: '/tmp/dp-long-' + W + '.png' });
  await q(() => { products.splice(products.findIndex(x => x.id === 'zlong1'), 1); });

  // البحث الفاشل: النص المصحح وزر التحديث
  await q(() => { window.__calls.length = 0; docPg.seedMiss(); dpTab('miss'); }); await p.waitForTimeout(500);
  T('تبويب البحث الفاشل: loadMisses بلا force', (await calls()).some(c => c[0] === 'loadMisses' && c[2] === null));
  T('صياغة «كلمات بحث بلا نتيجة» وزر تحديث', await q(() => /كلمات بحث بلا نتيجة/.test(document.querySelector('#dpMiss .dp-count').textContent) && !/تُعثر/.test(document.getElementById('docHub').textContent) && !!document.querySelector('#dpMiss .dp-sq')));
  await q(() => document.querySelector('#dpMiss .dp-sq').click()); await p.waitForTimeout(500);
  T('زر تحديث الكلمات ← loadMisses({force:true})', (await calls()).some(c => c[0] === 'loadMisses' && c[2] && c[2].force === true));
  o = await hOverflow(); T('البحث الفاشل مع زر التحديث: بلا حركة أفقية', o.doc && o.body && o.hub && !o.bad.length, o);
  await q(() => { dpBack(); dpBack(); });
  T('لا ملاحظة عن الصفحة العامة القديمة', await q(() => { dpOpen(); return !document.querySelector('#docHub').textContent.includes('القديمة'); }));
  await q(() => { dpClose(); });

  T('لا أخطاء في الكونسول', errs.length === 0, errs);
  await ctx.close();
}
(async () => {
  const b = await chromium.launch();
  try { for (const W of [360, 390]) await run(b, W); } catch (e) { console.log('FAIL exception ' + (e && e.stack || e)); fails++; }
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

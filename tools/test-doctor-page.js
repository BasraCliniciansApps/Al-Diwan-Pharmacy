// اختبار صفحة الطبيب (Playwright عند 360 و390px) بدون إنترنت: firebase مستبدل بـ stub يسجّل كل العمليات
// تشغيل: node tools/test-doctor-page.js   (يشغّل python3 -m http.server 8773 إن لم يكن يعمل)
const { chromium } = require('playwright'); const http = require('http'); const { spawn } = require('child_process'); const path = require('path');
const PORT = 8773, URL0 = 'http://127.0.0.1:' + PORT + '/doctor.html', TOK = 'abcdefghjk23', TOK2 = 'zzzzzzzz2222';
let fail = 0; const ok = (n, c, d) => { console.log((c ? 'PASS ' : 'FAIL ') + n + (c || d === undefined ? '' : '  ' + JSON.stringify(d).slice(0, 300))); if (!c) fail++; };
const ping = () => new Promise(r => { const q = http.get(URL0, res => { res.resume(); r(res.statusCode === 200); }); q.on('error', () => r(false)); q.setTimeout(1500, () => { q.destroy(); r(false); }); });
async function ensureServer() { if (await ping()) return null; const p = spawn('python3', ['-m', 'http.server', String(PORT), '--bind', '127.0.0.1'], { cwd: path.join(__dirname, '..'), stdio: 'ignore', detached: false }); for (let i = 0; i < 30; i++) { await new Promise(r => setTimeout(r, 200)); if (await ping()) return p; } throw new Error('الخادم لا يعمل'); }

const FB_STUB = `(function(){
  window.__log = []; window.__docs = window.__docs || {}; window.__err = window.__err || {}; window.__hold = !!window.__hold; window.__held = [];
  const snap = p => { const d = window.__docs[p]; return { exists: d != null, data: () => d == null ? undefined : JSON.parse(JSON.stringify(d)), id: p.split('/').pop() }; };
  const mkDoc = p => ({ get(o) { window.__log.push({ op: 'get', path: p, o }); const go = () => { const e = window.__err[p]; if (e) return Promise.reject(Object.assign(new Error(e), { code: e })); return Promise.resolve(snap(p)); }; if (window.__hold) return new Promise((res, rej) => window.__held.push(() => go().then(res, rej))); return go(); },
      update(data) { window.__log.push({ op: 'update', path: p, data: JSON.parse(JSON.stringify(data)) }); if (window.__docs[p] == null) return Promise.reject(Object.assign(new Error('nf'), { code: 'not-found' })); return Promise.resolve(); },
      set(data, opts) { window.__log.push({ op: 'set', path: p, data: JSON.parse(JSON.stringify(data)), opts }); return Promise.resolve(); },
      onSnapshot(cb, er) { window.__log.push({ op: 'onSnapshot', path: p }); setTimeout(() => cb(snap(p)), 10); return () => {}; },
      collection(n) { return mkCol(p + '/' + n); } });
  const mkCol = p => ({ doc: id => mkDoc(p + '/' + id) });
  const fs = { collection: n => mkCol(n) };
  const firebase = { apps: [], initializeApp() { firebase.apps.push({}); }, firestore: Object.assign(() => fs, { FieldValue: { increment: n => ({ __inc: n }), serverTimestamp: () => ({ __ts: 1 }) } }) };
  window.firebase = firebase; window.__release = () => { const h = window.__held.splice(0); h.forEach(f => f()); };
})();`;
const mkDoc = (o) => Object.assign({ v: 1, name: 'سعد الأحمد', cfg: { prices: true, qty: true, days: 7, auto: true }, upd: Date.now() - 60000, items: {
    '1': { n: 'Amoxicillin 500mg Caps', a: 'Amoxicillin', b: 'Amoxil', dn: ['مضادات حيوية'], cn: ['كبسول'], k: 1, p: 5000, q: 12 },
    '2': { n: 'Panadol Extra', a: 'Paracetamol', b: 'GSK', dn: ['مسكنات'], cn: ['اقراص'], k: 1, p: 2000 },
    '3': { n: 'Zinnat 500mg', a: 'Cefuroxime', b: 'GSK', dn: ['مضادات حيوية'], cn: ['اقراص'], k: 0 },
    '4': { n: 'Brufen 400', a: 'Ibuprofen', b: 'Abbott', dn: ['مسكنات'], cn: ['اقراص'], k: 1, p: 1500, q: 3 },
    '5': { n: 'Omeprazole 20mg', a: 'Omeprazole', dn: ['معدة'], cn: ['كبسول'], k: 1 },
    '6': { n: 'بانادول اكسترا', a: 'باراسيتامول', dn: ['مسكنات'], cn: ['اقراص'], k: 1 },
    '7': { n: 'اوميبرازول 20 ملغ', a: 'اوميبرازول', dn: ['معدة'], cn: ['كبسول'], k: 1 } } }, o || {});

async function open(browser, w, { url = URL0 + '#d=' + TOK, docs = {}, pre = null, hold = false, errs = {} } = {}) {
    const ctx = await browser.newContext({ viewport: { width: w, height: 780 }, serviceWorkers: 'block', locale: 'ar' });
    await ctx.route(/^https?:\/\/(?!127\.0\.0\.1)/, r => r.abort());
    await ctx.route('**/firebase-app-compat.js', r => r.fulfill({ contentType: 'application/javascript', body: FB_STUB }));
    await ctx.route('**/firebase-firestore-compat.js', r => r.fulfill({ contentType: 'application/javascript', body: '' }));
    const pg = await ctx.newPage(), pageErr = []; pg.on('pageerror', e => pageErr.push(String(e).slice(0, 200)));
    await pg.addInitScript(([docs, errs, pre, hold]) => { window.__docs = docs; window.__err = errs; window.__hold = hold; if (pre) Object.keys(pre).forEach(k => { if (!sessionStorage.getItem('__pre')) localStorage.setItem(k, pre[k]); }); sessionStorage.setItem('__pre', '1'); }, [docs, errs, pre, hold]);
    await pg.goto(url, { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(500);
    pg.__errs = pageErr; pg.__ctx = ctx; return pg;
}
const log = pg => pg.evaluate(() => window.__log);
const names = pg => pg.$$eval('.card .cn', e => e.map(x => x.textContent.trim()));
const hscroll = pg => pg.evaluate(() => ({ sw: document.documentElement.scrollWidth, cw: document.documentElement.clientWidth, bw: document.body.scrollWidth }));
const cardOf = (pg, n) => pg.$$eval('.card', (c, n) => { const x = c.find(e => e.querySelector('.cn').textContent.includes(n)); return x ? { price: !!x.querySelector('.cpr'), chip: x.querySelector('.chip').textContent.trim(), txt: x.textContent } : null; }, n);

(async () => {
    const srv = await ensureServer(); const browser = await chromium.launch();
    try {
        // ========== أ) المسار الجديد عند 360 و390 ==========
        for (const w of [360, 390]) {
            const D = mkDoc();
            const pg = await open(browser, w, { docs: { ['doctor_pages/' + TOK]: D } });
            const tag = '[' + w + '] ';
            ok(tag + 'الرمز من hash يُخزَّن', await pg.evaluate(() => localStorage.getItem('diwanDocTok')) === TOK);
            ok(tag + 'get واحد للوثيقة doctor_pages/<tok> ولا onSnapshot', await (async () => { const l = await log(pg); return l.filter(x => x.op === 'get' && x.path === 'doctor_pages/' + TOK).length === 1 && !l.some(x => x.op === 'onSnapshot'); })());
            ok(tag + 'عرض اسم الطبيب في الترويسة', (await pg.textContent('#brSub')).trim() === 'د. سعد الأحمد', await pg.textContent('#brSub'));
            ok(tag + 'عنوان التبويب يحوي الاسم', (await pg.title()).includes('سعد الأحمد'));
            ok(tag + 'المواد مرسومة (7)', (await names(pg)).length === 7, await names(pg));
            ok(tag + 'ثقة الحالة: Zinnat غير متوفر', (await cardOf(pg, 'Zinnat')).chip.includes('غير متوفر'));
            // الأسعار والأعداد حسب وجود الحقل
            const a1 = await cardOf(pg, 'Amoxicillin'), a2 = await cardOf(pg, 'Panadol'), a3 = await cardOf(pg, 'Zinnat'), a5 = await cardOf(pg, 'Omeprazole');
            ok(tag + 'سعر ظاهر حيث p موجود', a1.price && a2.price);
            ok(tag + 'لا سعر حيث p غير موجود', !a3.price && !a5.price);
            ok(tag + 'العدد ظاهر حيث q موجود فقط', a1.chip.includes('العدد') && a1.chip.includes('12') && !a2.chip.includes('العدد'), [a1.chip, a2.chip]);
            const hs = await hscroll(pg); ok(tag + 'لا حركة أفقية', hs.sw <= hs.cw && hs.bw <= hs.cw, hs);
            const hdr = await pg.evaluate(() => [...document.querySelectorAll('.top-row > *')].map(e => { const r = e.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.right), e.hidden || r.width === 0]; }));
            ok(tag + 'عناصر الترويسة داخل الشاشة', hdr.every(x => x[0] >= 0 && x[1] <= w), hdr);
            ok(tag + 'زر التحديث ظاهر وزر الوصفات مخفي', (await pg.isVisible('#rfBtn')) && !(await pg.isVisible('#rxBtn')));
            // الفوتر لا يتجاوز
            const ft = await pg.evaluate(() => { const r = document.querySelector('.foot-in').getBoundingClientRect(); return [r.left, r.right, document.querySelector('.foot-in').scrollWidth > document.querySelector('.foot-in').clientWidth]; });
            ok(tag + 'التذييل بلا تجاوز', ft[0] >= 0 && ft[1] <= w && !ft[2], ft);
            await pg.__ctx.close();
        }

        // ========== ب) الرسم الأولي من الكاش قبل رد الشبكة ==========
        {
            const snap = JSON.stringify(mkDoc({ name: 'من الكاش' }));
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc({ name: 'من الشبكة', upd: Date.now() }) }, pre: { ['diwanDocPublic:' + TOK]: snap }, hold: true });
            ok('الرسم من الكاش المحلي والـget معلّق', (await names(pg)).length === 7 && (await pg.textContent('#brSub')).includes('من الكاش'));
            await pg.evaluate(() => { window.__hold = false; window.__release(); }); await pg.waitForTimeout(300);
            ok('بعد رد الشبكة تُحدَّث النسخة وتُحفظ', (await pg.textContent('#brSub')).includes('من الشبكة') && JSON.parse(await pg.evaluate(t => localStorage.getItem('diwanDocPublic:' + t), TOK)).name === 'من الشبكة');
            await pg.__ctx.close();
        }
        // ========== ج) وثيقة محذوفة / موقوفة ==========
        for (const mode of ['missing', 'off', 'denied']) {
            const snap = JSON.stringify(mkDoc());
            const docs = mode === 'missing' ? {} : mode === 'off' ? { ['doctor_pages/' + TOK]: mkDoc({ off: true }) } : {};
            const pg = await open(browser, 390, { docs, errs: mode === 'denied' ? { ['doctor_pages/' + TOK]: 'permission-denied' } : {}, pre: { ['diwanDocPublic:' + TOK]: snap, ['diwanStat:' + TOK]: '{"1":"ok"}' } });
            const msg = (await pg.textContent('#list')).replace(/\s+/g, ' ').trim();
            ok('[' + mode + '] رسالة عدم التوفر', msg === 'هذه الصفحة غير متاحة. يرجى التواصل مع الصيدلية.', msg);
            ok('[' + mode + '] مسح لقطة الرمز', await pg.evaluate(t => localStorage.getItem('diwanDocPublic:' + t) === null && localStorage.getItem('diwanStat:' + t) === null, TOK));
            ok('[' + mode + '] لا بطاقات', (await names(pg)).length === 0);
            // إعادة الفتح: لا تعود النسخة القديمة (الرسالة من علامة الإيقاف أثناء الجلب)
            await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(400);
            ok('[' + mode + '] بعد إعادة الفتح تبقى الرسالة', (await pg.textContent('#list')).includes('غير متاحة') && (await names(pg)).length === 0);
            await pg.__ctx.close();
        }
        // ========== د) فشل الشبكة: آخر نسخة مخزنة مع إشارة ==========
        {
            const pg = await open(browser, 390, { docs: {}, errs: { ['doctor_pages/' + TOK]: 'unavailable' }, pre: { ['diwanDocPublic:' + TOK]: JSON.stringify(mkDoc()) } });
            ok('فشل الشبكة: تبقى النسخة المخزنة معروضة', (await names(pg)).length === 7);
            ok('فشل الشبكة: إشارة نسخة محفوظة', (await pg.textContent('#updT')).includes('نسخة محفوظة'), await pg.textContent('#updT'));
            ok('فشل الشبكة: اللقطة لم تُمسح', await pg.evaluate(t => localStorage.getItem('diwanDocPublic:' + t) !== null, TOK));
            await pg.__ctx.close();
        }
        // ========== هـ) زر التحديث اليدوي وعودة الواجهة ==========
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            const gets = async () => (await log(pg)).filter(x => x.op === 'get').length;
            ok('get واحد عند الفتح', await gets() === 1);
            await pg.click('#rfBtn'); await pg.waitForTimeout(300); ok('زر التحديث يجلب مرة', await gets() === 2);
            await pg.evaluate(() => document.dispatchEvent(new Event('visibilitychange'))); await pg.waitForTimeout(200); ok('عودة الواجهة قبل 10 دقائق لا تجلب', await gets() === 2);
            await pg.evaluate(() => { const r = Date.now; Date.now = () => r() + 11 * 60 * 1000; document.dispatchEvent(new Event('visibilitychange')); }); await pg.waitForTimeout(300);
            ok('عودة الواجهة بعد أكثر من 10 دقائق تجلب', await gets() === 3);
            ok('لا أخطاء صفحة', pg.__errs.length === 0, pg.__errs);
            await pg.__ctx.close();
        }
        // ========== و) البحث الذكي ==========
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            const search = async q => { await pg.fill('#q', q); await pg.waitForTimeout(80); return { n: await names(pg), guess: await pg.isVisible('.guess') }; };
            const cases = [['amoxycillin', 'Amoxicillin'], ['amoxicilin', 'Amoxicillin'], ['amoksisilin', 'Amoxicillin'], ['parasetamol', 'Panadol'], ['paracetmol', 'Panadol'], ['panadoll', 'Panadol'], ['ibuprofin', 'Brufen'], ['omeprazol', 'Omeprazole'], ['بنادول', 'بانادول'], ['براسيتمول', 'بانادول'], ['اوميبرزول', 'اوميبرازول']];
            for (const [q, exp] of cases) { const r = await search(q); ok('بحث: ' + q, r.n.some(x => x.includes(exp)) && r.n.length <= 8, r); }
            const rz = await search('zinc'); ok('سلبي: zinc لا تُظهر zinnat', !rz.n.some(x => x.includes('Zinnat')) && rz.n.length === 0, rz);
            const ra = await search('amx'); ok('سلبي: 3 أحرف لا تُصحَّح', ra.n.length === 0 && !ra.guess, ra);
            const rg = await search('amoxycillin'); ok('«هل تقصد» تظهر عند التصحيح', rg.guess);
            const rt = await search('amoxi'); ok('بحث نصي بلا «هل تقصد»', rt.n.length === 1 && !rt.guess);
            const rb = await search('GSK'); ok('الماركة داخل البحث', rb.n.length === 2, rb);
            await pg.__ctx.close();
        }
        // ========== ز) البحث الفاشل ==========
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            const miss = async () => (await log(pg)).filter(x => x.op === 'set' && x.path.includes('/misses/'));
            // 1) تصحيح إملائي لا يُسجَّل
            await pg.fill('#q', 'amoxicilin'); await pg.waitForTimeout(2300); ok('تصحيح إملائي لا يُسجَّل', (await miss()).length === 0);
            // 2) نتيجة في تبويب آخر/مفضلة لا تُعدّ فشلاً
            await pg.fill('#q', ''); await pg.click('.tab.t-noph'); await pg.fill('#q', 'panadol'); await pg.waitForTimeout(2300);
            ok('نتيجة في تبويب آخر لا تُسجَّل (لا نتائج في التبويب الحالي)', (await names(pg)).length === 0 && (await miss()).length === 0);
            await pg.click('.tab.t-noph'); await pg.click('#favBtn'); await pg.fill('#q', 'brufen'); await pg.waitForTimeout(2300);
            ok('نتيجة خارج المفضلة لا تُسجَّل', (await names(pg)).length === 0 && (await miss()).length === 0);
            await pg.click('#favBtn'); await pg.fill('#q', '');
            // 3) كلمة أقل من 3 أحرف لا تُرسل
            await pg.fill('#q', 'qz'); await pg.waitForTimeout(2300); ok('أقل من 3 أحرف لا تُرسل', (await miss()).length === 0);
            // 4) لا إرسال أثناء الكتابة ويُلغى المؤقت عند حرف جديد
            await pg.fill('#q', ''); await pg.type('#q', 'lorazepam', { delay: 150 }); await pg.waitForTimeout(1500);
            ok('لا إرسال قبل 2000ms من التوقف', (await miss()).length === 0);
            await pg.type('#q', 'x'); await pg.waitForTimeout(1500); ok('حرف جديد يلغي المؤقت (1500ms بعده بلا إرسال)', (await miss()).length === 0);
            await pg.waitForTimeout(800);
            const m1 = await miss(); ok('بعد التوقف 2000ms يُرسل مرة واحدة', m1.length === 1, m1);
            if (m1[0]) {
                const w = m1[0];
                ok('مسار الكتابة doctor_pages/<tok>/misses/n_<fold>', w.path === 'doctor_pages/' + TOK + '/misses/n_lorasebamx'.replace('lorasebamx', 'lorasebamks') || /^doctor_pages\/abcdefghjk23\/misses\/n_[^/]+$/.test(w.path), w.path);
                ok('الحقول: kind,name,count=increment(1),lastAt=serverTimestamp,day', w.data.kind === 'n' && w.data.name === 'lorazepamx' && w.data.count === 1 && w.data.lastAt.__ts === 1 && /^\d{4}-\d{2}-\d{2}$/.test(w.data.day) && Object.keys(w.data).length === 5, w.data);
                ok('الإنشاء الأول بـ set كامل (بلا merge) بعد update فاشلة not-found', !(w.opts && w.opts.merge) && (await log(pg)).filter(x => x.op === 'update' && x.path === w.path).length === 1 && Object.keys((await log(pg)).find(x => x.op === 'update' && x.path === w.path).data).sort().join() === 'count,day,lastAt');
            }
            // 5) حارس محلي: مرة لكل (رمز، كلمة، يوم)
            await pg.fill('#q', ''); await pg.fill('#q', 'lorazepamx'); await pg.waitForTimeout(2300); ok('نفس الكلمة في نفس اليوم لا تُرسل ثانية', (await miss()).length === 1);
            await pg.fill('#q', 'qwertyuiop'); await pg.waitForTimeout(2300); ok('كلمة أخرى تُرسل', (await miss()).length === 2);
            ok('الحارس مخزَّن حسب الرمز', await pg.evaluate(t => localStorage.getItem('diwanMissDay:' + t) !== null && localStorage.getItem('diwanMissDay') === null, TOK));
            ok('لا كتابة في pharmacy_search_misses في المسار الجديد', !(await log(pg)).some(x => x.op === 'set' && x.path.startsWith('pharmacy_search_misses')));
            await pg.__ctx.close();
        }
        // ========== ح) تعطيل الوصفات ==========
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() }, pre: { diwanRx: JSON.stringify([{ rid: 'r1', num: 'RX-1', patient: 'مريض', at: Date.now(), items: [{ n: 'x' }] }]) } });
            ok('زر الوصفات غير ظاهر', !(await pg.isVisible('#rxBtn')));
            await pg.evaluate(() => { try { rxOpen(); } catch (e) { } }); await pg.waitForTimeout(200);
            ok('استدعاء rxOpen لا يفتح شيئاً', !(await pg.isVisible('#bg')));
            await pg.click('#ntBtn'); await pg.waitForTimeout(300);
            const sh = (await pg.textContent('#sheet')).replace(/\s+/g, ' ');
            ok('الجرس يعمل ولا يعرض الوصفات', await pg.isVisible('#bg') && !sh.includes('RX-1') && sh.includes('تنبيهات توفر الأدوية'), sh.slice(0, 120));
            ok('لا onSnapshot على pharmacy/rx_*', !(await log(pg)).some(x => /rx_/.test(x.path)));
            ok('لا أخطاء صفحة', pg.__errs.length === 0, pg.__errs);
            await pg.__ctx.close();
        }
        // ========== ط) تنبيهات داخل الصفحة + مفاتيح حسب الرمز ==========
        {
            const D1 = mkDoc(), D2 = mkDoc(); D2.items['1'].k = 0; D2.items['3'].k = 1; D2.upd = Date.now();
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: D1 }, pre: { ['diwanDocFav:' + TOK]: '["1","3"]', ['diwanDocFav:' + TOK2]: '["5"]' } });
            await pg.evaluate(() => { window.__docs['doctor_pages/abcdefghjk23'] = JSON.parse(JSON.stringify(window.__docs['doctor_pages/abcdefghjk23'])); });
            ok('أول رسم: لا تنبيهات (بذر الحالة فقط)', (await pg.textContent('#ntN')).trim() === '');
            await pg.evaluate(d => { window.__docs['doctor_pages/abcdefghjk23'] = d; }, D2); await pg.click('#rfBtn'); await pg.waitForTimeout(400);
            ok('تنبيه عند نفاد/عودة مفضلة (2)', (await pg.textContent('#ntN')).trim() === '2', await pg.textContent('#ntN'));
            ok('شارة على عنوان التبويب', /^\(2\)/.test(await pg.title()), await pg.title());
            const av = await pg.evaluate(t => JSON.parse(localStorage.getItem('diwanAvail:' + t) || '[]').map(a => a.id + ':' + a.s).sort(), TOK);
            ok('الحالات: 1 نفدت، 3 عادت', av.join() === '1:noph,3:ok', av);
            ok('مفضلة الرمز الآخر معزولة', await pg.evaluate(t => localStorage.getItem('diwanDocFav:' + t) === '["5"]', TOK2));
            ok('لا مفاتيح قديمة بلا رمز للمفضلة/الحالة', await pg.evaluate(() => localStorage.getItem('diwanAvail') === null && localStorage.getItem('diwanDocSent') === null && localStorage.getItem('diwanDocPublic') === null));
            await pg.click('#ntBtn'); await pg.waitForTimeout(250);
            ok('التنبيهات تظهر في الجرس', (await pg.textContent('#sheet')).includes('Amoxicillin') && (await pg.textContent('#sheet')).includes('Zinnat'));
            await pg.__ctx.close();
        }
        // ========== ي) استعادة الرمز المخزَّن وغيابه ==========
        {
            const pg = await open(browser, 390, { url: URL0, docs: { ['doctor_pages/' + TOK]: mkDoc() }, pre: { diwanDocTok: TOK } });
            ok('بلا hash يُستعاد الرمز المخزَّن', (await log(pg)).some(x => x.op === 'get' && x.path === 'doctor_pages/' + TOK) && (await names(pg)).length === 7);
            await pg.__ctx.close();
            const pq = await open(browser, 390, { url: URL0 + '?d=' + TOK2, docs: { ['doctor_pages/' + TOK2]: mkDoc({ name: 'آخر' }) } });
            ok('?d= للتوافق', (await pq.textContent('#brSub')).includes('آخر') && await pq.evaluate(() => localStorage.getItem('diwanDocTok')) === TOK2);
            await pq.__ctx.close();
        }
        // ========== ك) المسار القديم بلا رمز ==========
        {
            const old = mkDoc(); delete old.name; old.cfg = { prices: false, qty: false, auto: true }; old.tx = { d: ['أ'], c: [] }; Object.values(old.items).forEach(i => { i.d = [0]; i.c = []; delete i.dn; delete i.cn; });
            const pg = await open(browser, 390, { url: URL0, docs: { 'pharmacy/doctor': old } });
            const l = await log(pg);
            ok('قديم: onSnapshot على pharmacy/doctor ولا get على doctor_pages', l.some(x => x.op === 'onSnapshot' && x.path === 'pharmacy/doctor') && !l.some(x => x.path.startsWith('doctor_pages')));
            ok('قديم: يعرض المواد ويحترم cfg.prices=false ولا زر تحديث', (await names(pg)).length === 7 && !(await cardOf(pg, 'Amoxicillin')).price && !(await pg.isVisible('#rfBtn')));
            ok('قديم: مفاتيح بلا رمز', await pg.evaluate(() => localStorage.getItem('diwanDocPublic') !== null));
            // فشل حقيقي في القديم يستعمل ds_
            await pg.fill('#q', 'qwertyuiop'); await pg.waitForTimeout(2300);
            const ds = (await log(pg)).filter(x => x.op === 'set' && x.path.startsWith('pharmacy_search_misses/ds_'));
            ok('قديم: البحث الفاشل بمعرّف ds_', ds.length === 1, ds.map(x => x.path));
            await pg.fill('#q', ''); await pg.click('.tab.t-noph'); await pg.fill('#q', 'panadol'); await pg.waitForTimeout(2300);
            ok('قديم: نتيجة في تبويب آخر لا تُسجَّل (إصلاح الخلل)', (await log(pg)).filter(x => x.op === 'set' && x.path.startsWith('pharmacy_search_misses/ds_')).length === 1);
            await pg.__ctx.close();
        }
        // ========== ل) إصلاحات المراجعة ==========
        const T3 = 'mnpqrstuv234', BAD = ['abcdefghjk2l', 'abcdefghjk20', 'abcdefghjk2i', 'abcdefghjk2o', 'short', 'abcdefghjk234', 'abcdefghjk2%3'];
        // 1) حالة غير متاحة تعطّل البحث والفلتر والمفضلة والجرس وطلب المادة
        {
            const pg = await open(browser, 360, { docs: {} });
            const st = await pg.evaluate(() => ['q', 'fbt', 'favBtn', 'ntBtn', 'reqBtn'].map(i => document.getElementById(i).disabled));
            ok('[unav] تعطيل البحث والفلتر والمفضلة والجرس وزر الطلب', st.every(Boolean), st);
            ok('[unav] زر طلب مادة العائم مخفي', !(await pg.isVisible('#reqBtn')));
            await pg.evaluate(() => { reqOpen('x'); qtyOpen('1'); }); ok('[unav] reqOpen/qtyOpen لا تفتحان شيئاً', !(await pg.isVisible('#bg')));
            await pg.evaluate(() => sendReq('q', '', 'abcdef', null, true, '', 1)); ok('[unav] sendReq لا يكتب', !(await log(pg)).some(x => x.op === 'set'));
            const hs = await hscroll(pg); ok('[unav] لا حركة أفقية عند 360', hs.sw <= hs.cw, hs);
            ok('[unav] placeholder يُقصّ بنقاط لا بقص حاد', await pg.evaluate(() => getComputedStyle(document.getElementById('q')).textOverflow === 'ellipsis'));
            await pg.__ctx.close();
        }
        // 2) رمز مشوّه في الرابط: غير متاحة بلا نزول للمسار القديم ولا تخزين ولا مساس بالمخزَّن
        for (const bt of BAD) {
            const pg = await open(browser, 390, { url: URL0 + '#d=' + encodeURIComponent(bt), docs: { 'pharmacy/doctor': mkDoc() }, pre: { diwanDocTok: TOK } });
            const l = await log(pg);
            ok('[bad ' + bt + '] غير متاحة', (await pg.textContent('#list')).includes('غير متاحة') && (await names(pg)).length === 0);
            ok('[bad ' + bt + '] لا مسار قديم ولا get', !l.some(x => x.path === 'pharmacy/doctor' || x.op === 'get'), l);
            ok('[bad ' + bt + '] المخزَّن لم يتغير', await pg.evaluate(t => localStorage.getItem('diwanDocTok') === t, TOK));
            await pg.__ctx.close();
        }
        {   // الرمز لا يُخزَّن إلا بعد وثيقة موجودة
            const pg = await open(browser, 390, { url: URL0 + '#d=' + T3, docs: {} });
            ok('وثيقة غير موجودة: الرمز لا يُخزَّن', await pg.evaluate(() => localStorage.getItem('diwanDocTok')) === null);
            await pg.__ctx.close();
            const pf = await open(browser, 390, { url: URL0 + '#d=' + T3, docs: {}, errs: { ['doctor_pages/' + T3]: 'unavailable' } });
            ok('فشل الشبكة: الرمز لا يُخزَّن', await pf.evaluate(() => localStorage.getItem('diwanDocTok')) === null);
            await pf.__ctx.close();
            const pd = await open(browser, 390, { url: URL0, docs: { 'pharmacy/doctor': mkDoc({ name: 'قديم' }) }, pre: { diwanDocTok: TOK } });
            ok('مخزَّن لصفحة محذوفة: يُحذف الرمز فيعود المسار القديم عند الفتح التالي', await pd.evaluate(() => localStorage.getItem('diwanDocTok')) === null);
            await pd.reload({ waitUntil: 'domcontentloaded' }); await pd.waitForTimeout(500);
            ok('بعد الحذف الرابط العاري يعرض الصفحة القديمة', (await names(pd)).length === 7, await names(pd));
            await pd.__ctx.close();
            const pe = await open(browser, 390, { url: URL0 + '#d=' + T3, docs: { ['doctor_pages/' + T3]: mkDoc() } });
            ok('وثيقة موجودة: الرمز يُخزَّن', await pe.evaluate(() => localStorage.getItem('diwanDocTok')) === T3);
            await pe.__ctx.close();
        }
        // 3) المشاركة لا تحوي الرابط/الرمز
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            await pg.evaluate(() => { window.__sh = []; navigator.share = d => { window.__sh.push(d); return Promise.resolve(); }; try { delete navigator.canShare; } catch (e) { } Object.defineProperty(navigator, 'canShare', { value: undefined, configurable: true }); navigator.clipboard && (navigator.clipboard.writeText = async t => { window.__sh.push({ clip: t }); }); });
            await pg.click('.card'); await pg.waitForTimeout(200); await pg.click('[data-share]'); await pg.waitForTimeout(600);
            const sh = await pg.evaluate(() => window.__sh), j = JSON.stringify(sh);
            ok('المشاركة نصية بلا رابط ولا رمز', sh.length === 1 && !/https?:|abcdefghjk23|d=|url/.test(j) && !('url' in sh[0]), sh);
            await pg.__ctx.close();
        }
        // 4) البحث الفاشل: update أولاً ثم set عند not-found، والحارس بعد النجاح، وقصّ الحقول وsafeId
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            const fk = await pg.evaluate(() => Fuzzy.fold('lorazepamxx').slice(0, 60));
            await pg.evaluate(([t, k]) => { window.__docs['doctor_pages/' + t + '/misses/n_' + k] = { kind: 'n', count: 1 }; }, [TOK, fk]);
            await pg.fill('#q', 'lorazepamxx'); await pg.waitForTimeout(2400);
            const l = await log(pg);
            ok('وثيقة موجودة: update فقط (count,lastAt,day) بلا set', l.filter(x => x.op === 'update').length === 1 && l.filter(x => x.op === 'set').length === 0 && Object.keys(l.find(x => x.op === 'update').data).sort().join() === 'count,day,lastAt', l);
            // فشل الكتابة: لا حارس
            await pg.evaluate(t => { window.__err['doctor_pages/' + t + '/misses/n_zzzqqq'] = 'x'; }, TOK);
            const long = 'qwrtkmnbvc'.repeat(9);
            await pg.fill('#q', long); await pg.waitForTimeout(2400);
            const s2 = (await log(pg)).filter(x => x.op === 'set' && x.path.includes('/misses/'));
            ok('اسم طويل: name مقصوص 60 ومعرّف الوثيقة بحد 60', s2.length === 1 && s2[0].data.name.length === 60 && s2[0].path.split('/n_')[1].length <= 60, s2.map(x => [x.path.length, x.data.name.length]));
            ok('الحارس المحلي سُجّل بعد النجاح', await pg.evaluate(t => Object.keys(JSON.parse(localStorage.getItem('diwanMissDay:' + t) || '{}')).length >= 1, TOK));
            // طلبات dn_/dq_: قصّ وsafeId
            await pg.evaluate(() => sendReq('q', '', "it's (x)* " + 'ن'.repeat(300), null, true, 'm'.repeat(300), 2));
            await pg.evaluate(() => sendReq('n', "a'b", 'n'.repeat(300), null, true, '', 1));
            const rq = (await log(pg)).filter(x => x.op === 'set' && x.path.startsWith('pharmacy_search_misses/'));
            ok('طلبات الطبيب: name وnote حتى 200', rq.length === 2 && rq.every(x => x.data.name.length <= 200 && x.data.note.length <= 200) && rq[0].data.note.length === 200, rq.map(x => [x.data.name.length, x.data.note.length]));
            ok('معرّفات dq_/dn_ آمنة (بلا ' + "'" + ' ( ) * !)', rq.every(x => /^pharmacy_search_misses\/(dn|dq)_[A-Za-z0-9%._~-]{1,200}$/.test(x.path)) && rq[1].path.endsWith('dn_a%27b'), rq.map(x => x.path));
            await pg.__ctx.close();
        }
        // 5) cfg.auto: غيابه = false
        {
            const D = mkDoc({ cfg: { prices: true, days: 7 }, items: { '1': { n: 'A1 Drug', k: 0 }, '2': { n: 'B2 Drug', k: 1, s: 'noph' }, '3': { n: 'C3 Drug', k: 1, s: 'nosup' }, '4': { n: 'D4 Drug', k: 0, s: 'back', t: Date.now() } } });
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: D } });
            const st = await pg.evaluate(() => Object.fromEntries(ALL.map(m => [m.n, m.st])));
            ok('بلا auto: k يُهمل والحالة اليدوية (s) تحكم', st['A1 Drug'] === 'ok' && st['B2 Drug'] === 'noph' && st['C3 Drug'] === 'nosup' && st['D4 Drug'] === 'back', st);
            await pg.evaluate(() => { doc.cfg.auto = false; docRev++; render(false); }); ok('auto=false مثله', (await pg.evaluate(() => ALL.find(m => m.n === 'A1 Drug').st)) === 'ok');
            await pg.evaluate(() => { doc.cfg.auto = true; docRev++; render(false); });
            const s2 = await pg.evaluate(() => Object.fromEntries(ALL.map(m => [m.n, m.st])));
            ok('auto=true: k يحدد المتوفر مع أولوية nosup وback', s2['A1 Drug'] === 'noph' && s2['B2 Drug'] === 'ok' && s2['C3 Drug'] === 'nosup' && s2['D4 Drug'] === 'back', s2);
            await pg.evaluate(() => { doc.cfg.auto = 'true'; docRev++; render(false); }); ok('auto غير منطقي لا يُعدّ تفعيلاً', (await pg.evaluate(() => ALL.find(m => m.n === 'A1 Drug').st)) === 'ok');
            await pg.__ctx.close();
        }
        // 6) شجرة الفلتر: doc.tx إن وُجد وإلا الاشتقاق
        {
            const D = mkDoc({ tx: { d: ['قسم س', 'قسم ص'], c: [{ n: 'تصنيف أ', d: 1 }] } }); D.items['1'].d = [1]; D.items['1'].c = [0]; D.items['2'] = { n: 'Only Names', dn: ['قسم س'], cn: ['تصنيف أ'], k: 1 };
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: D } });
            const tr = await pg.evaluate(() => tfTree().map(t => [t.n, t.cats.map(c => c.n)]));
            ok('tx المنشور يُستعمل كما هو', tr.length === 2 && tr[0][0] === 'قسم س' && tr[1][0] === 'قسم ص' && tr[1][1][0] === 'تصنيف أ', tr);
            const ks = await pg.evaluate(() => ALL.filter(m => m.id === '1' || m.id === '2').map(m => [m.id, m.dk.join(), m.ck.join()]));
            ok('عناصر بلا d/c تُكمَّل من الأسماء عبر tx', ks.find(x => x[0] === '1')[1] === 'd1' && ks.find(x => x[0] === '2')[1] === 'd0' && ks.find(x => x[0] === '2')[2] === 'c0', ks);
            await pg.__ctx.close();
            const pf = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            const t2 = await pf.evaluate(() => tfTree().map(t => t.n).join());
            ok('بلا tx: اشتقاق احتياطي من الأسماء', t2 === 'مضادات حيوية,مسكنات,معدة', t2);
            await pf.__ctx.close();
        }
        // 7) زر التحديث: 20 ثانية وتجاوز الإعادة عند تطابق upd
        {
            const D = mkDoc(); const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: D } });
            const gets = async () => (await log(pg)).filter(x => x.op === 'get').length;
            await pg.click('#rfBtn'); await pg.waitForTimeout(300); ok('أول نقرة تجلب', await gets() === 2);
            await pg.click('#rfBtn'); await pg.waitForTimeout(300);
            ok('نقرة خلال 20 ثانية لا تجلب وتعرض رسالة', await gets() === 2 && (await pg.$$eval('.toast', e => e.map(x => x.textContent))).includes('تم التحديث للتو'));
            const rev = await pg.evaluate(() => docRev); await pg.evaluate(() => { lastManual = 0; }); await pg.click('#rfBtn'); await pg.waitForTimeout(300);
            ok('upd متطابق: لا إعادة بناء (docRev ثابت) رغم الجلب', await gets() === 3 && await pg.evaluate(() => docRev) === rev);
            await pg.evaluate(t => { window.__docs['doctor_pages/' + t].upd += 5000; }, TOK); await pg.evaluate(() => { lastManual = 0; }); await pg.click('#rfBtn'); await pg.waitForTimeout(300);
            ok('upd مختلف: إعادة بناء', await pg.evaluate(() => docRev) === rev + 1);
            await pg.evaluate(t => { window.__docs['doctor_pages/' + t].qupd = 77; }, TOK); await pg.evaluate(() => { lastManual = 0; }); await pg.click('#rfBtn'); await pg.waitForTimeout(300);
            ok('qupd مختلف: إعادة بناء', await pg.evaluate(() => docRev) === rev + 2);
            await pg.__ctx.close();
        }
        // 8) q=0 لا يعرض «العدد: 0»
        {
            const D = mkDoc({ items: { '1': { n: 'Zero Qty', k: 1, q: 0 }, '2': { n: 'Has Qty', k: 1, q: 4 }, '3': { n: 'No Qty Field', k: 1 } } });
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: D } });
            const c = [await cardOf(pg, 'Zero Qty'), await cardOf(pg, 'Has Qty'), await cardOf(pg, 'No Qty Field')];
            ok('q غائب أو 0: لا «العدد»، والموجود يظهر', !c[0].chip.includes('العدد') && c[0].chip.includes('متوفر') && c[1].chip.includes('العدد: 4') && !c[2].chip.includes('العدد'), c.map(x => x.chip));
            await pg.__ctx.close();
        }
        // 9) escape للمعرّفات
        {
            const evil = '1"onmouseover="window.__x=1" x="';
            const D = mkDoc({ items: { [evil]: { n: 'Evil Id', k: 0, a: 'Zed' }, '9': { n: 'Alt Id', k: 1, a: 'Zed' } } });
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: D } });
            const r = await pg.$$eval('.card', c => c.map(x => [x.getAttribute('data-open'), x.hasAttribute('onmouseover'), [...x.querySelectorAll('[data-qty]')].map(b => [b.getAttribute('data-qty'), b.hasAttribute('onmouseover')])]));
            ok('معرّف خبيث لا يكسر السمة', r.some(x => x[0] === evil && !x[1] && x[2].every(y => y[0] === evil && !y[1])) && r.every(x => !x[1]), r);
            await pg.click('.card.s-noph'); await pg.waitForTimeout(200);
            ok('الورقة السفلية كذلك', await pg.$$eval('#sheet [data-fav],#sheet [data-share],#sheet [data-open],#sheet [data-qty],#sheet [data-watch]', e => e.every(x => !x.hasAttribute('onmouseover'))));
            await pg.__ctx.close();
        }
        // 10) زر المسح المزدوج مخفي
        {
            const pg = await open(browser, 390, { docs: { ['doctor_pages/' + TOK]: mkDoc() } });
            await pg.fill('#q', 'pan');
            ok('::-webkit-search-cancel-button مخفي', await pg.evaluate(() => [...document.styleSheets].some(sh => [...sh.cssRules].some(r => /search-cancel-button/.test(r.selectorText || '') && r.style.display === 'none'))));
            ok('زر المسح المخصص ظاهر', await pg.isVisible('#qx'));
            await pg.__ctx.close();
        }
        console.log(fail ? 'FAILED ' + fail : 'ALL OK');
    } finally { await browser.close(); if (srv) srv.kill(); }
    process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(2); });

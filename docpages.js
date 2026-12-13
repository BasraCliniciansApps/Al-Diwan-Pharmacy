// =====================================================================
// صفحات الأطباء المتعددة: طبقة البيانات (جهة المالك).
// مجموعة doctor_pages/{tok} (وثيقة عامة بالجلب المفرد) وتحتها misses/{key} (البحث الفاشل).
// العقد الملزم: docs/DOCTOR-PAGES.md. لا واجهة هنا؛ تستعملها شاشات المالك عبر window.docPg.
// لا تُمسّ pharmacy/doctor: الكتابة القديمة تبقى في docpage.js كما هي أثناء الانتقال.
// =====================================================================
(function () {
    'use strict';
    const COLL = 'doctor_pages', LS_LIST = 'diwanDocPages', LS_SEL = 'diwanDocPagesSel', LS_SEEN = 'diwanDocPagesSeen', LS_CLEAN = 'diwanDocPagesClean';
    const ALPHA = 'abcdefghjkmnpqrstuvwxyz23456789', TOK_LEN = 12;
    const ST_OK = { ok: 1, noph: 1, nosup: 1, back: 1 };
    const DAY = 864e5, MISS_KEEP_DAYS = 90, MAIN_DEBOUNCE = 6000, STATUS_DEBOUNCE = 2000, QTY_EVERY = 5 * 60000, DOC_MAX_BYTES = 800 * 1024, WRITE_TIMEOUT = 30000, HOLD_MS = 60000, SUB_MAX = 3;
    const MAIN_MAX_WAIT = 30000, DEFER_IDLE = 8000, DEFER_MAX = 30000, REFRESH_TTL = 15 * 60000, MISS_TTL = 5 * 60000, CLOUD_CHECK_EVERY = 3600e3, BACKOFF = [60e3, 300e3, 1800e3], MISS_NEW_LIMIT = 10;
    const FATAL = { 'permission-denied': 1, 'invalid-argument': 1, 'too-large': 1, 'items-drop': 1 };   // تحتاج تدخلاً: لا إعادة محاولة تلقائية
    const ITEM_KEYS = ['n', 'a', 'i', 'b', 'f', 'dn', 'cn', 'k', 's', 't', 'nt', 'ad', 'al', 'p', 'pp', 'pt', 'q', 'sb'];   // القائمة البيضاء الوحيدة لحقول العنصر

    // ---------- أدوات صغيرة ----------
    const err = (code, msg) => { const e = new Error(msg || code); e.code = code; return e; };
    const ls = {
        get(k, d) { try { const v = JSON.parse(localStorage.getItem(k)); return v == null ? d : v; } catch (e) { return d; } },
        set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { /* تجاهل: الامتلاء لا يوقف النشر */ } }
    };
    const str = (v, max) => String(v == null ? '' : v).slice(0, max);
    const num = v => { v = Number(v); return Number.isFinite(v) ? v : null; };
    const uniq = a => { const s = new Set(), o = []; (a || []).forEach(x => { x = String(x); if (x && !s.has(x)) { s.add(x); o.push(x); } }); return o; };
    function hash32(s) { let h = 2166136261; for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); } return (h >>> 0).toString(16) + ':' + s.length; }
    function canon(v) {   // تسلسل ثابت الترتيب لمقارنة البصمات
        if (v === null || typeof v !== 'object') return JSON.stringify(v === undefined ? null : v);
        if (Array.isArray(v)) return '[' + v.map(canon).join(',') + ']';
        return '{' + Object.keys(v).sort().map(k => JSON.stringify(k) + ':' + canon(v[k])).join(',') + '}';
    }
    const cleanDays = d => { d = Math.round(Number(d)); return d >= 1 && d <= 60 ? d : 7; };
    const nowMs = () => Date.now();
    const isOwner = () => typeof userRole !== 'undefined' && userRole === 'owner';
    const onAdmin = () => typeof IS_ADMIN_PAGE !== 'undefined' && !!IS_ADMIN_PAGE;
    const cloudOk = () => { try { return typeof cloudReady === 'function' && cloudReady() && !!db; } catch (e) { return false; } };
    const netDown = () => typeof navigator !== 'undefined' && navigator && navigator.onLine === false;
    function needWrite(o) {   // يرمي استثناءً برمز مفهوم إن لم تكن الكتابة ممكنة
        if (!isOwner()) throw err('not-owner', 'الكتابة متاحة للمالك فقط.');
        if (!(o && o.allowOffline) && (!cloudOk() || netDown())) throw err('offline', 'لا يوجد اتصال بالسحابة.');
        if (typeof writesAllowed === 'function' && !writesAllowed()) throw err('writes-blocked', 'الكتابة غير مسموحة الآن.');
    }
    const ref = tok => db.collection(COLL).doc(tok);
    const validTok = t => typeof t === 'string' && t.length === TOK_LEN && [...t].every(c => ALPHA.includes(c));
    function withTimeout(p, ms) { let t; return Promise.race([p, new Promise((_, rj) => { t = setTimeout(() => rj(err('timeout', 'انتهت مهلة الكتابة؛ ستُعاد المحاولة عند التغيير التالي.')), ms); })]).finally(() => clearTimeout(t)); }
    // كتابة حقيقية بانتظار وعد Firestore نفسه (لا fsSet: هو يُرجع 'queued'/'slow' قبل تأكيد الخادم فيُسجَّل نجاح وهمي).
    // عدّاد الاستهلاك: غلاف installUsage في data.js يلفّ DocumentReference.prototype.set فيحسب كل ref.set تلقائياً؛ لا نعدّ مرتين. وwritesAllowed تُفحص في needWrite.
    const writeDoc = (r, body) => withTimeout(Promise.resolve(r.set(body)), WRITE_TIMEOUT);
    function bytesOf(o) { const t = JSON.stringify(o); try { if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(t).length; } catch (e) { /* تجاهل */ } return unescape(encodeURIComponent(t)).length; }

    // ---------- الرمز والرابط ----------
    function newToken() {
        const n = ALPHA.length, lim = 256 - (256 % n), out = [];   // رفض البايتات الزائدة حتى لا ينحاز التوزيع
        while (out.length < TOK_LEN) {
            const buf = crypto.getRandomValues(new Uint8Array(TOK_LEN * 2));
            for (let i = 0; i < buf.length && out.length < TOK_LEN; i++) if (buf[i] < lim) out.push(ALPHA[buf[i] % n]);
        }
        return out.join('');
    }
    function link(tok) { const u = new URL('doctor.html', location.href); u.hash = 'd=' + encodeURIComponent(tok); return u.href; }

    // ---------- الحالة المحلية ----------
    // diwanDocPages: القائمة الظاهرة للشاشات. diwanDocPagesSel: مختار كل طبيب وبصماته وعلم عدم التزامن (محلي فقط، لا يُكتب في وثيقة عامة).
    const selAll = () => ls.get(LS_SEL, {});
    const selOf = tok => { const o = selAll()[tok]; return { ids: [], sigMain: '', sigQty: '', qpub: 0, dirty: false, dc: false, di: false, pend: false, rev: 0, pubUpd: 0, pubN: 0, ...(o || {}) }; };   // dc/di: تعديل صريح للإعدادات/للمواد لم يُنشر؛ rev: عدّاد تعديلات محلية؛ pend: وثيقة لم تُكتب بعد؛ pubUpd/pubN: upd وعدد مواد آخر نشر ناجح من هذا الجهاز
    function selPut(tok, patch) { const a = selAll(); a[tok] = { ...selOf(tok), ...patch }; ls.set(LS_SEL, a); }
    function selDrop(tok) { const a = selAll(); delete a[tok]; ls.set(LS_SEL, a); }
    function listAll() { const a = ls.get(LS_LIST, []); return Array.isArray(a) ? a : []; }
    function listPut(tok, patch) {
        const a = listAll(), i = a.findIndex(x => x.tok === tok), cur = i >= 0 ? a[i] : { tok, name: '', cfg: { prices: false, qty: false, days: 7 }, count: 0, upd: 0, off: false, missesNew: 0 };
        const nx = { ...cur, ...patch, cfg: { ...cur.cfg, ...(patch.cfg || {}) } };
        if (i >= 0) a[i] = nx; else a.push(nx);
        ls.set(LS_LIST, a);
    }
    function listDrop(tok) { ls.set(LS_LIST, listAll().filter(x => x.tok !== tok)); }
    function local() { return listAll().map(x => ({ tok: x.tok, name: x.name || '', cfg: { prices: !!(x.cfg && x.cfg.prices), qty: !!(x.cfg && x.cfg.qty), days: cleanDays(x.cfg && x.cfg.days) }, count: x.count || 0, upd: x.upd || 0, off: !!x.off, missesNew: x.missesNew || 0, pending: pendingOf(x.tok) })); }
    function pendingOf(tok) { const o = selAll()[tok]; return !!(o && (o.pend || o.dirty)); }   // true حتى تتأكد الكتابة في السحابة
    const pageOf = tok => local().find(x => x.tok === tok) || null;
    function items(tok) { return selOf(tok).ids.slice(); }

    // ---------- بناء الوثيقة العامة (دالة نقية) ----------
    // قائمة بيضاء صارمة: كائن جديد يُبنى حقلاً حقلاً، ولا نسخ ثم حذف. المصدر: docSnap/docEff/docQty من docpage.js.
    function deps() {
        const w = typeof window !== 'undefined' ? window : globalThis;
        const snap = typeof docSnap === 'function' ? docSnap : w.docSnap, eff = typeof docEff === 'function' ? docEff : w.docEff;
        const qty = typeof docQty === 'function' ? docQty : w.docQty;
        if (typeof snap !== 'function' || typeof eff !== 'function' || typeof qty !== 'function') throw err('deps', 'docpage.js غير محمّل.');
        return { snap, eff, qty };
    }
    // أقسام وتصنيفات المواد المختارة فقط (بنية المسار القديم): tx.d أسماء الأقسام، tx.c [{n, d: فهرس القسم المالك}]. القسم المالك من deptSubs وإلا أول قسم للمادة.
    function buildTx(items, ds) {
        try { if (!ds && typeof deptSubs !== 'undefined') ds = deptSubs; } catch (e) { /* تجاهل */ }
        ds = ds || {};
        const dIdx = new Map(), cIdx = new Map(), tx = { d: [], c: [] }, own = c => Object.keys(ds).find(k => (ds[k] || []).includes(c));
        const ids = Object.keys(items);
        ids.forEach(id => (items[id].dn || []).forEach(n => { if (!dIdx.has(n)) { dIdx.set(n, tx.d.length); tx.d.push(n); } }));   // الأقسام أولاً حتى يُحلّ القسم المالك حتى لو ظهر لاحقاً
        ids.forEach(id => {
            const it = items[id], first = (it.dn || []).length ? dIdx.get(it.dn[0]) : -1;
            (it.cn || []).forEach(n => {
                if (!cIdx.has(n)) { cIdx.set(n, tx.c.length); tx.c.push({ n, d: -1 }); }
                const c = tx.c[cIdx.get(n)]; if (c.d < 0) { const o = own(n), oi = o != null ? dIdx.get(o) : undefined; c.d = oi != null ? oi : first; }
            });
        });
        return tx;
    }
    function buildDoc(ids, prods, gItems, cfg, opt) {
        const D = deps(); cfg = cfg || {}; gItems = gItems || {}; opt = opt || {};
        const prices = cfg.prices === true, qty = cfg.qty === true, auto = cfg.auto === true, days = cleanDays(cfg.days), now = num(opt.now) || nowMs();
        const byId = new Map(); (prods || []).forEach(p => { if (p) byId.set(String(p.id), p); });
        const out = {};
        uniq(ids).forEach(id => {
            const p = byId.get(id); if (!p) return;   // مادة محذوفة: لا تُكتب
            const sn = D.snap(p) || {}, gi = gItems[id] || {}, it = {};
            it.n = str(sn.n, 200); it.a = str(sn.a, 200);
            if (sn.i) it.i = str(sn.i, 300);
            if (sn.b) it.b = str(sn.b, 120);
            if (sn.f) it.f = str(sn.f, 60);
            it.dn = (Array.isArray(sn.dn) ? sn.dn : []).filter(Boolean).map(x => str(x, 80));
            it.cn = (Array.isArray(sn.cn) ? sn.cn : []).filter(Boolean).map(x => str(x, 80));
            it.k = sn.k === 1 ? 1 : sn.k === 0 ? 0 : null;
            if (opt.hold && opt.hold.has(id) && it.k === 0) it.k = 1;   // نفاد حديث: يؤخَّر دقيقة حتى لا يتذبذب النشر
            // التوفر تلقائي من المخزن؛ لا تُنشر حالات «متوفر/غير متوفر» اليدوية. تبقى فقط «عاد بعد انقطاع» (ما لم يعد النفاد) و«غير متوفر في المذخر» المشتق من تصنيف المالك.
            if (gi.s === 'back' && it.k !== 0) { const t = num(gi.t) || 0; if (D.eff({ s: 'back', t, k: null }, { days }, now) === 'back') { it.s = 'back'; it.t = t; } }
            if (it.k === 0 && opt.av && opt.av[id] && opt.av[id].m === 1) it.s = 'nosup';
            const nt = str(gi.nt, 80).trim(); if (nt) it.nt = nt;
            const ad = num(gi.ad); if (ad && ad > 0) it.ad = ad;
            if (gi.al && ST_OK[gi.al.s] && num(gi.al.t) != null) it.al = { s: gi.al.s, t: num(gi.al.t) };
            if (prices) {   // السعر يُكتب فقط عند التفعيل
                it.p = num(sn.p) || 0;
                const pp = num(gi.pp), pt = num(gi.pt); if (pp != null && pt != null && pp > 0 && pt > 0) { it.pp = pp; it.pt = pt; }
            }
            if (qty && it.k !== null) { const q = D.qty(p); if (!(q === 0 && it.k === 1)) it.q = q; }   // العدد للمجرودة فقط؛ متوفرة بعدد صفر (أجزاء فقط) ← لا q (يعرض «متوفر» بلا عدد)
            out[id] = it;
        });
        Object.keys(out).forEach(id => {   // البدائل: لكل مادة نافدة، من المتوفر على صفحة هذا الطبيب فقط (حد أقصى SUB_MAX)
            if (out[id].k !== 0) return;
            const av = opt.av && opt.av[id], p = byId.get(id), group = p && p.subGid ? [...byId.values()].filter(x => x.subGid === p.subGid && String(x.id) !== id && !x.arch).map(x => String(x.id)) : [];
            const pick = list => (list || []).filter(c => c !== id && out[c] && out[c].k === 1).slice(0, SUB_MAX);
            const sb = av && Array.isArray(av.so) ? pick(av.so) : pick(group);   // so (حتى لو فارغة = «بلا بدائل» صراحةً) تتجاوز التلقائي
            if (sb.length) out[id].sb = sb;
        });
        const doc = { v: 1, name: str(cfg.name, 60).trim(), cfg: { prices, qty, days, auto }, items: out, tx: buildTx(out, opt.deptSubs), upd: now, qupd: qty ? now : 0 };   // auto: من إعدادات المالك العامة (true ← k يحدد المتوفر، غير ذلك ← s اليدوي)
        if (cfg.off === true) doc.off = true;
        return doc;
    }
    // بصمتان 32 بت محليتان من الوثيقة المبنية: الرئيسية (كل شيء عدا الأعداد والأوقات) والأعداد
    function sigsOf(doc) {
        const main = { v: doc.v, name: doc.name, cfg: doc.cfg, tx: doc.tx || null, off: doc.off === true, items: {} }, q = [];
        Object.keys(doc.items || {}).sort().forEach(id => { const it = { ...doc.items[id] }; if ('q' in it) { q.push(id + '#' + it.q); delete it.q; } main.items[id] = it; });
        return { main: hash32(canon(main)), qty: hash32(q.join('|')) };
    }

    // ---------- النشر ----------
    // قرارات التماسك (انظر docs/DOCTOR-PAGES.md §2):
    //  - لا يُعدّ النشر ناجحاً إلا بنجاح وعد ref.set الحقيقي؛ عند الفشل تبقى علامة dirty والبصمات القديمة فتُعاد المحاولة.
    //  - الخطأ النهائي (permission-denied وinvalid-argument وtoo-large وitems-drop) لا يُعاد تلقائياً؛ غيره بتأخير 1 ثم 5 ثم 30 دقيقة لكل طبيب.
    //  - جهازا مالك: النشر الآلي الأول لكل طبيب بعد فتح التطبيق (أو بعد ساعة) يقرأ الوثيقة السحابية بـ get واحدة؛ إن كان upd فيها أحدث من آخر نشر لهذا الجهاز
    //    تُعتمد منها الإعدادات والاسم والإيقاف ومعرّفات المواد (ما لم تكن لهذا الجهاز تعديلات صريحة غير منشورة)، ثم ننشر فوقها. التعديلات الصريحة (setCfg/setItems) تفوز دائماً على السحابة.
    const chains = {};   // تسلسل الكتابات لكل طبيب حتى لا تتداخل
    const missCache = {}, qtyDirty = new Set(), deleting = new Set(), blocked = {}, fails = {}, checked = {}, deferT = {}, deferAt = {};
    let mainT = null, mainFirst = 0, qtyT = null, retryT = null, lastErr = null;
    function setErr(e, tok) { lastErr = e ? { code: e.code || 'error', message: String(e.message || e), tok: tok || '', at: nowMs(), final: !!FATAL[e.code] } : null; if (e) { try { console.warn('docPg', tok || '', e); window.dispatchEvent(new CustomEvent('docpg-error', { detail: lastErr })); } catch (x) { /* تجاهل */ } } }
    async function loadGlobal() {
        let d = null;
        try { if (typeof docLoad === 'function') d = await docLoad(); } catch (e) { /* تجاهل */ }
        if (!d && typeof docData !== 'undefined') d = docData;
        d = d || {}; return { items: d.items || {}, av: d.av || {}, auto: true };   // التوفر تلقائي دائماً: k من المخزن يحدد المتوفر
    }
    function curCfg(tok, g) { const x = pageOf(tok); return x ? { name: x.name, prices: x.cfg.prices, qty: x.cfg.qty, days: x.cfg.days, off: x.off, auto: !!(g && g.auto) } : null; }
    // تأخير النفاد: مادة نزل مخزونها لصفر أثناء هذه الجلسة تبقى «متوفرة» في الصفحة دقيقة؛ ما كان صفراً عند أول رصد يُعدّ مستقراً (فلا كتابات عند فتح التطبيق)
    const prevZero = {}, zeroSince = {}; let holdT = null;
    function holdSet(prods) {
        const now = nowMs(), h = new Set();
        (prods || []).forEach(p => {
            const id = String(p.id), z = !(typeof setupSkip === 'function' && setupSkip(p)) && typeof isInStock === 'function' && !isInStock(p);
            if (prevZero[id] === false && z) zeroSince[id] = now;
            if (!z) delete zeroSince[id];
            prevZero[id] = z;
            if (zeroSince[id] && now - zeroSince[id] < HOLD_MS) h.add(id); else if (zeroSince[id]) delete zeroSince[id];
        });
        if (h.size && !holdT) holdT = setTimeout(() => { holdT = null; arm(1); }, HOLD_MS + 1000);
        return h;
    }
    const bopt = (g, prods) => ({ av: g.av, hold: holdSet(prods) });
    const prodsNow = () => (typeof products !== 'undefined' && Array.isArray(products)) ? products : [];
    function cloudSigs(x) { const cf = x.cfg || {}; return sigsOf({ v: x.v || 1, name: x.name || '', cfg: { prices: cf.prices === true, qty: cf.qty === true, days: cleanDays(cf.days), auto: cf.auto === true }, off: x.off === true, items: x.items || {}, tx: x.tx }); }

    // ---- الإخفاق وإعادة المحاولة ----
    function dueIn(tok) { if (blocked[tok]) return Infinity; const f = fails[tok]; if (!f) return 0; return Math.max(0, f.at + BACKOFF[Math.min(f.n - 1, BACKOFF.length - 1)] - nowMs()); }
    function clearFail(tok) { delete blocked[tok]; delete fails[tok]; }
    function scheduleRetry() {
        clearTimeout(retryT); retryT = null;
        const d = Object.keys(fails).map(dueIn).filter(Number.isFinite); if (!d.length) return;
        retryT = setTimeout(() => { retryT = null; evalAll().catch(e => setErr(e)); }, Math.min(...d) + 50);
    }
    function noteFail(tok, e, track) {
        e.noted = true; const code = e.code || 'error';
        if (code === 'offline') return;   // يُستأنف بحدث online لا بالمؤقتات
        if (track && FATAL[code]) blocked[tok] = code;
        else if (track && code !== 'not-owner' && code !== 'writes-blocked' && code !== 'unknown' && code !== 'deleting') { const f = fails[tok]; fails[tok] = { n: (f ? f.n : 0) + 1, at: nowMs() }; }
        setErr(e, tok); if (track) scheduleRetry();
    }

    function publish(tok, o) {
        o = o || {};
        if (deleting.has(tok)) { const e = err('deleting', 'الصفحة قيد الحذف.'); e.noted = true; return Promise.reject(e); }   // ما بعد علامة الحذف لا يُحيي الوثيقة؛ ما سبقها في السلسلة يُنجَز قبل الحذف
        const prev = chains[tok] || Promise.resolve();
        const run = prev.catch(() => { }).then(() => publishNow(tok, o)).then(r => { if (r && r.ok) clearFail(tok); return r; }, e => { const s = selOf(tok); noteFail(tok, e, o.auto === true || s.dirty || s.pend); throw e; });
        chains[tok] = run; return run;
    }
    // قراءة الوثيقة السحابية واعتماد ما هو أحدث منها (جهازا مالك). تُرجع 'gone' إن حُذفت الصفحة من جهاز آخر.
    async function adoptCloud(tok) {
        const sn = await withTimeout(Promise.resolve(ref(tok).get({ source: 'server' })), WRITE_TIMEOUT);
        checked[tok] = nowMs();
        if (!sn.exists) return 'gone';
        const x = sn.data() || {}, st = selOf(tok);
        if ((x.upd || 0) > (st.pubUpd || 0)) {
            const cf = x.cfg || {};
            if (!st.dc) listPut(tok, { name: x.name || '', off: x.off === true, cfg: { prices: cf.prices === true, qty: cf.qty === true, days: cleanDays(cf.days) } });
            const sg = cloudSigs(x), p = { pubUpd: x.upd || 0, pubN: Object.keys(x.items || {}).length, sigMain: sg.main, sigQty: sg.qty };
            if (!st.di) p.ids = Object.keys(x.items || {});
            selPut(tok, p);
        }
        return 'ok';
    }
    function dropLocal(tok) { listDrop(tok); selDrop(tok); qtyDirty.delete(tok); clearDefer(tok); clearFail(tok); delete checked[tok]; delete missCache[tok]; }
    async function publishNow(tok, o) {
        if (!pageOf(tok)) throw err('unknown', 'صفحة غير معروفة.');
        needWrite();
        const auto = o.auto === true, st0 = selOf(tok), prods = prodsNow();
        if (auto && !prods.length && !st0.pend) return { ok: true, wrote: false, reason: 'no-products' };   // قائمة مواد فارغة (تحميل لم يكتمل): لا نفرّغ وثيقة الطبيب
        if (!auto && !prods.length && st0.ids.length) throw err('no-products', 'قائمة المواد غير محمّلة بعد.');
        if (auto && !st0.pend && (!checked[tok] || nowMs() - checked[tok] > CLOUD_CHECK_EVERY)) {
            if (await adoptCloud(tok) === 'gone') { dropLocal(tok); return { ok: true, wrote: false, reason: 'gone' }; }
        }
        clearDefer(tok);   // هذا النشر يشمل كل ما حُفظ محلياً الآن
        const G = await loadGlobal(), st = selOf(tok), rev0 = st.rev;
        const doc = buildDoc(st.ids, prods, G.items, curCfg(tok, G), bopt(G, prods)), n = Object.keys(doc.items).length;
        const by = bytesOf(doc); if (by > DOC_MAX_BYTES) throw err('too-large', 'وثيقة الطبيب كبيرة جداً (' + Math.round(by / 1024) + ' ك.ب).');
        if (auto && st.pubN >= 2) { const lost = st.pubN - n; if (lost >= 2 && lost > st.pubN * 0.2) throw err('items-drop', 'فقدت وثيقة الطبيب أكثر من 20% من موادها دفعة واحدة؛ تحقّق ثم انشر يدوياً.'); }   // حارس: لا نفرّغ الوثيقة آلياً بلا سبب صريح
        const sg = sigsOf(doc);
        if (!o.force && !st.dirty && !st.pend && sg.main === st.sigMain && sg.qty === st.sigQty) { qtyDirty.delete(tok); return { ok: true, wrote: false, reason: 'nochange' }; }
        await writeDoc(ref(tok), doc);   // set كامل بلا merge حتى يُحذف أي حقل مخفي قديم؛ ما بعد هذا السطر لا يُنفَّذ إلا بعد تأكيد حقيقي
        const cur = selOf(tok), same = cur.rev === rev0, now = doc.upd;   // تعديل محلي جرى أثناء الكتابة يبقى dirty
        selPut(tok, { sigMain: sg.main, sigQty: sg.qty, dirty: same ? false : cur.dirty, dc: same ? false : cur.dc, di: same ? false : cur.di, pend: false, pubUpd: now, pubN: n, qpub: doc.cfg.qty ? now : st.qpub });
        listPut(tok, { name: doc.name, cfg: doc.cfg, off: doc.off === true, count: n, upd: now });
        qtyDirty.delete(tok); setErr(null);
        return { ok: true, wrote: true, upd: now, kb: Math.round(by / 1024) };
    }
    async function publishAll(o) {
        const res = {};
        for (const x of local()) { try { res[x.tok] = await publish(x.tok, o); } catch (e) { res[x.tok] = { ok: false, code: e.code || 'error', message: e.message }; if (!e.noted) setErr(e, x.tok); } }
        return res;
    }

    // ---------- النشر المؤجل ----------
    // تقييم كل الصفحات بالبصمات: الرئيسية تُنشر فوراً، وتغيّر الأعداد وحده يُجمَّع إلى مؤقت 5 دقائق.
    async function evalAll(o) {
        o = o || {};
        if (!onAdmin() || !isOwner() || !cloudOk() || netDown()) return;
        const pages = local().filter(x => !x.off); if (!pages.length) return;
        const g = await loadGlobal(), prods = prodsNow();
        for (const x of pages) {
            if (blocked[x.tok] || deleting.has(x.tok) || deferT[x.tok] || (!o.ignoreBackoff && dueIn(x.tok) > 0)) continue;
            try {
                const st = selOf(x.tok);
                if (st.dirty || st.pend) { await publish(x.tok, { auto: true }); continue; }
                if (!prods.length) continue;
                const doc = buildDoc(st.ids, prods, g.items, curCfg(x.tok, g), bopt(g, prods)), sg = sigsOf(doc);
                if (sg.main !== st.sigMain) { await publish(x.tok, { auto: true }); }
                else if (sg.qty !== st.sigQty) qtyDirty.add(x.tok);
            } catch (e) { if (!e.noted) setErr(e, x.tok); }
        }
        if (qtyDirty.size && !qtyT) qtyT = setTimeout(flushQty, QTY_EVERY);
    }
    async function flushQty() {
        clearTimeout(qtyT); qtyT = null;
        const toks = [...qtyDirty]; qtyDirty.clear();
        for (const tok of toks) { try { if (pageOf(tok) && !blocked[tok]) await publish(tok, { auto: true }); } catch (e) { qtyDirty.add(tok); if (!e.noted) setErr(e, tok); } }
        if (qtyDirty.size && !qtyT) qtyT = setTimeout(flushQty, QTY_EVERY);
    }
    function arm(ms) {   // debounce بحد أقصى 30 ثانية حتى لا يتجوّع النشر مع تدفق الأحداث
        if (!onAdmin() || !isOwner() || !local().length) return;
        const t = nowMs(); if (!mainT) mainFirst = t;
        clearTimeout(mainT); mainT = setTimeout(() => { mainT = null; mainFirst = 0; evalAll().catch(e => setErr(e)); }, Math.max(0, Math.min(ms, mainFirst + MAIN_MAX_WAIT - t)));
    }
    function onProducts() { arm(MAIN_DEBOUNCE); }   // تغيّر مخزون/أسعار/أسماء
    function onStatusChange() { arm(STATUS_DEBOUNCE); }   // تغيّر حالة/ملاحظة في الإعدادات العامة: خلال ثوانٍ
    async function flushNow() {   // لا ننتظر المؤقتات
        if (mainT) { clearTimeout(mainT); mainT = null; mainFirst = 0; await evalAll(); }
        if (qtyDirty.size) await flushQty();
    }
    // setItems المؤجَّل: يُنشر عند خمول 8 ثوانٍ وبحد أقصى 30 ثانية من أول تعديل معلّق
    function clearDefer(tok) { clearTimeout(deferT[tok]); delete deferT[tok]; delete deferAt[tok]; }
    function armDefer(tok) {
        const t = nowMs(); if (!deferAt[tok]) deferAt[tok] = t;
        clearTimeout(deferT[tok]);
        deferT[tok] = setTimeout(() => { clearDefer(tok); publish(tok).catch(e => { if (!e.noted) setErr(e, tok); }); }, Math.max(0, Math.min(DEFER_IDLE, deferAt[tok] + DEFER_MAX - t)));
    }
    async function flushAll() {   // ينشر كل معلّق فوراً (المؤجَّل ثم الباقي) ويُرجع {tok: نتيجة}
        const res = {}, toks = new Set(Object.keys(deferT));
        local().forEach(x => { if (pendingOf(x.tok) && !blocked[x.tok]) toks.add(x.tok); });
        toks.forEach(clearDefer);
        for (const tok of toks) { try { res[tok] = await publish(tok); } catch (e) { res[tok] = { ok: false, code: e.code || 'error', message: e.message }; if (!e.noted) setErr(e, tok); } }
        try { await flushNow(); } catch (e) { setErr(e); }
        return res;
    }
    try { if (typeof document !== 'undefined' && document.addEventListener) document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') flushAll().catch(e => setErr(e)); }); } catch (e) { /* تجاهل */ }
    try { if (typeof window !== 'undefined' && window.addEventListener) window.addEventListener('online', () => { Object.keys(fails).forEach(t => { fails[t].at = 0; }); setTimeout(() => evalAll({ ignoreBackoff: true }).catch(e => setErr(e)), 1500); }); } catch (e) { /* تجاهل */ }   // الاتصال عاد: نستأنف ما بقي dirty

    // ---------- إدارة الصفحات ----------
    let lastRefresh = 0;
    async function refresh(o) {
        o = o || {};
        if (!cloudOk()) { const a = local(); a.offline = true; return a; }
        if (!o.force && lastRefresh && nowMs() - lastRefresh < REFRESH_TTL) return local();   // كاش 15 دقيقة (force يتجاوزه)
        const snap = await db.collection(COLL).get();
        const seen = ls.get(LS_SEEN, {}), keep = new Map(listAll().map(x => [x.tok, x])), cloud = new Set();
        snap.forEach(d => {
            const x = d.data() || {}, tok = d.id; cloud.add(tok);
            const st = selOf(tok);
            if (st.dirty && keep.has(tok)) return;   // تعديل محلي لم يُنشر بعد: لا نطمسه
            const its = x.items || {}, cf = x.cfg || {}, sg = cloudSigs(x);
            const mine = st.pubUpd && st.pubUpd >= (x.upd || 0) && st.ids.length;   // هذا الجهاز آخر ناشر: معرّفاته المحلية أحدث (مواد غابت مؤقتاً تبقى في الاختيار)
            selPut(tok, { ids: mine ? st.ids : Object.keys(its), sigMain: sg.main, sigQty: sg.qty, dirty: false, dc: false, di: false, pend: false, qpub: x.qupd || 0, pubUpd: Math.max(st.pubUpd || 0, x.upd || 0), pubN: Object.keys(its).length });
            listPut(tok, { name: x.name || '', cfg: { prices: cf.prices === true, qty: cf.qty === true, days: cleanDays(cf.days) }, off: x.off === true, count: Object.keys(its).length, upd: x.upd || 0 });
        });
        listAll().forEach(x => { if (!cloud.has(x.tok) && !selOf(x.tok).pend) { listDrop(x.tok); selDrop(x.tok); } });
        // شارة البحث الفاشل الجديد: الأحدث من آخر اطلاع محفوظ لكل طبيب (LS_SEEN)، بحد 10 قراءات لكل طبيب؛ الواجهة تعرض «+9» عند بلوغ الحد (missBadge)
        const T = window.firebase && firebase.firestore && firebase.firestore.Timestamp;
        await Promise.all(local().map(async x => {
            try {
                const since = seen[x.tok] || 0;
                const q = db.collection(COLL).doc(x.tok).collection('misses').where('lastAt', '>', T ? T.fromMillis(since) : new Date(since)).limit(MISS_NEW_LIMIT);
                const s = await q.get(); listPut(x.tok, { missesNew: s.size });
            } catch (e) { setErr(e, x.tok); }
        }));
        lastRefresh = nowMs();
        return local();
    }
    const missBadge = n => { n = Number(n) || 0; return n >= MISS_NEW_LIMIT ? '+' + (MISS_NEW_LIMIT - 1) : String(n); };
    async function create(name) {
        needWrite({ allowOffline: true });
        name = str(name, 60).trim(); if (!name) throw err('bad-name', 'اسم الطبيب مطلوب.');
        const tok = newToken(), doc = buildDoc([], [], {}, { name, prices: false, qty: false, days: 7 }), sg = sigsOf(doc);
        // الحالة المحلية أولاً بعلامة pend؛ تُرجَع كاملة عند فشل نهائي، وتبقى (معلّقة) عند انقطاع أو مهلة فتُكتب لاحقاً (pending(tok))
        selPut(tok, { ids: [], dirty: true, pend: true, dc: false, di: false, rev: 1, pubUpd: 0, pubN: 0, sigMain: '', sigQty: '', qpub: 0 });
        listPut(tok, { name, cfg: doc.cfg, off: false, count: 0, upd: doc.upd, missesNew: 0 });
        const s = ls.get(LS_SEEN, {}); s[tok] = nowMs(); ls.set(LS_SEEN, s);
        if (!cloudOk() || netDown()) return tok;   // بلا اتصال: تُكتب عند عودته (evalAll عند حدث online)
        try {
            await writeDoc(ref(tok), doc);
            selPut(tok, { dirty: false, pend: false, sigMain: sg.main, sigQty: sg.qty, pubUpd: doc.upd, pubN: 0 });
        } catch (e) {
            if (FATAL[e && e.code]) { dropLocal(tok); delete s[tok]; ls.set(LS_SEEN, s); throw e; }   // رفض نهائي: تراجع كامل
            noteFail(tok, e, true);   // مهلة/انقطاع: تبقى معلّقة وتُعاد المحاولة
        }
        return tok;
    }
    async function remove(tok, o) {
        needWrite(); if (!pageOf(tok) && !validTok(tok)) throw err('unknown', 'صفحة غير معروفة.');
        if (deleting.has(tok)) throw err('busy', 'الحذف جارٍ.');
        deleting.add(tok); clearDefer(tok);   // من الآن أي publish لاحق يُرفض فلا يُحيي الوثيقة
        const prev = chains[tok] || Promise.resolve();
        const run = prev.catch(() => { }).then(async () => {   // ننتظر نشراً جارياً قبل الحذف
            if (o && o.withMisses) await clearMisses(tok, o);
            await withTimeout(Promise.resolve(ref(tok).delete()), WRITE_TIMEOUT);
        });
        chains[tok] = run.catch(() => { });
        try { await run; }
        catch (e) { deleting.delete(tok); const x = err('delete-failed', 'تعذّر حذف الصفحة من السحابة، وما زالت الصفحة قائمة في القائمة. حاول مرة أخرى عند توفر الاتصال.'); x.cause = e; x.causeCode = e && e.code; throw x; }
        dropLocal(tok); delete chains[tok]; deleting.delete(tok);
        const s = ls.get(LS_SEEN, {}); delete s[tok]; ls.set(LS_SEEN, s);
        return true;
    }
    async function setCfg(tok, c) {
        if (!pageOf(tok)) throw err('unknown', 'صفحة غير معروفة.');
        c = c || {}; const p = {}, cfg = {};
        if (c.name !== undefined) { const n = str(c.name, 60).trim(); if (!n) throw err('bad-name', 'اسم الطبيب مطلوب.'); p.name = n; }
        if (c.prices !== undefined) cfg.prices = c.prices === true;
        if (c.qty !== undefined) cfg.qty = c.qty === true;
        if (c.days !== undefined) cfg.days = cleanDays(c.days);
        if (c.off !== undefined) p.off = c.off === true;
        needWrite(); if (deleting.has(tok)) throw err('deleting', 'الصفحة قيد الحذف.');
        const prev = chains[tok] || Promise.resolve();
        const run = prev.catch(() => { }).then(async () => {   // التغيير المحلي داخل السلسلة: لا يراه أي نشر آخر قبل نجاح الكتابة
            const old = pageOf(tok); if (!old) throw err('unknown', 'صفحة غير معروفة.');
            const sOld = selOf(tok);
            listPut(tok, { ...p, cfg }); selPut(tok, { dirty: true, dc: true, rev: sOld.rev + 1 });
            try { const r = await publishNow(tok, { force: true }); clearFail(tok); return r; }   // فوراً: إخفاء السعر/العدد يجب أن ينعكس في الوثيقة المكتوبة
            catch (e) {   // rollback: نعيد ما غيّرناه فقط (لا نمسّ مواداً حُفظت أثناء ذلك)
                if (pageOf(tok)) {
                    listPut(tok, { name: old.name, off: old.off, cfg: old.cfg });
                    const cur = selOf(tok); selPut(tok, { dc: sOld.dc, dirty: !!(sOld.dirty || cur.di || cur.pend || e.code === 'timeout') });   // مهلة: قد تصل الكتابة لاحقاً فنُبقي dirty ليُعاد نشر الحالة القديمة
                }
                const s = selOf(tok); noteFail(tok, e, s.dirty || s.pend); throw e;
            }
        });
        chains[tok] = run; return run;
    }
    async function setItems(tok, ids, o) {
        if (!pageOf(tok)) throw err('unknown', 'صفحة غير معروفة.');
        ids = uniq(ids); o = o || {};
        if (o.defer) {   // يحفظ محلياً ويؤجل النشر حتى خمول 8 ثوانٍ (حد أقصى 30)؛ flushAll تنشره فوراً
            if (!isOwner()) throw err('not-owner', 'الكتابة متاحة للمالك فقط.');
            selPut(tok, { ids, dirty: true, di: true, rev: selOf(tok).rev + 1 }); listPut(tok, { count: ids.length });
            armDefer(tok); return { ok: true, wrote: false, deferred: true };
        }
        needWrite(); selPut(tok, { ids, dirty: true, di: true, rev: selOf(tok).rev + 1 });
        listPut(tok, { count: ids.length }); clearDefer(tok);
        return publish(tok);
    }
    const clearItems = tok => setItems(tok, []);

    // ---------- البحث الفاشل ----------
    const missCol = tok => ref(tok).collection('misses');
    function seenNow(tok) { const s = ls.get(LS_SEEN, {}); s[tok] = nowMs(); ls.set(LS_SEEN, s); listPut(tok, { missesNew: 0 }); }
    const toMs = v => (v && typeof v.toMillis === 'function') ? v.toMillis() : (v instanceof Date ? v.getTime() : num(v) || (Date.parse(v) || 0));
    async function loadMisses(tok, o) {   // كاش 5 دقائق لكل طبيب (force يتجاوزه)
        const c = missCache[tok]; if (!(o && o.force) && c && nowMs() - c.at < MISS_TTL) { seenNow(tok); return c.list.slice(); }
        if (!cloudOk()) throw err('offline', 'لا يوجد اتصال بالسحابة.');
        const s = await missCol(tok).orderBy('lastAt', 'desc').limit(500).get();
        const a = s.docs.map(d => { const x = d.data() || {}; return { key: d.id, name: x.name || '', count: x.count || 1, lastAt: toMs(x.lastAt), day: x.day || '' }; });
        a.sort((p, q) => q.lastAt - p.lastAt); seenNow(tok); missCache[tok] = { at: nowMs(), list: a };
        return a.slice();
    }
    async function delMiss(tok, key) { needWrite(); await missCol(tok).doc(String(key)).delete(); const c = missCache[tok]; if (c) c.list = c.list.filter(x => x.key !== String(key)); return true; }
    async function delBatched(tok, qfn, o) {   // حذف بدفعات 400 حتى لا يبقى شيء (أو حتى حد أمان)
        let total = 0;
        for (let round = 0; round < 50; round++) {
            const s = await qfn().limit(400).get(); if (s.empty) break;
            const b = db.batch(); s.docs.forEach(d => b.delete(d.ref)); await b.commit(); total += s.size;
            if (o && typeof o.onProgress === 'function') o.onProgress(total);
            if (s.size < 400) break;
        }
        return total;
    }
    async function clearMisses(tok, o) { needWrite(); const n = await delBatched(tok, () => missCol(tok), o); delete missCache[tok]; listPut(tok, { missesNew: 0 }); return n; }
    async function cleanupMisses(o) {   // أقدم من 90 يوماً لكل الأطباء؛ مرة كل 12 ساعة ما لم يُطلب force
        if (!isOwner() || !cloudOk()) return 0;
        const last = ls.get(LS_CLEAN, 0); if (!(o && o.force) && nowMs() - last < 12 * 3600e3) return 0;
        needWrite();
        const T = window.firebase && firebase.firestore && firebase.firestore.Timestamp, cut = nowMs() - MISS_KEEP_DAYS * DAY;
        let n = 0;
        for (const x of local()) n += await delBatched(x.tok, () => missCol(x.tok).where('lastAt', '<', T ? T.fromMillis(cut) : new Date(cut)), o);
        ls.set(LS_CLEAN, nowMs());
        return n;
    }

    const api = { newToken, link, local, refresh, create, remove, setCfg, items, setItems, clearItems, publish, publishAll, onProducts, onStatusChange, loadMisses, delMiss, clearMisses, cleanupMisses, buildDoc, pending: pendingOf, flushAll, missBadge,
        ALPHABET: ALPHA, TOKEN_LENGTH: TOK_LEN, ITEM_KEYS: ITEM_KEYS.slice(), flushNow, sigsOf, get lastErr() { return lastErr; } };
    (typeof window !== 'undefined' ? window : globalThis).docPg = api;
})();

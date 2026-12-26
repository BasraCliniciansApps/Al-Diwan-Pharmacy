// =====================================================================
// مخزن القوائم الكبيرة على الجهاز (IndexedDB): الواردات، الدفتر، المذاخر، ونسخة احتياطية للمواد.
// يعترض lsGet/lsSet لهذه المفاتيح فقط، فلا يتغير أي كود آخر؛ البيانات تُحفظ في IndexedDB بلا سقف
// وتُزال من localStorage (5 ميغا) بعد التأكد من نجاح الحفظ. إن تعذّر IndexedDB يعود كل شيء إلى localStorage كما كان.
// =====================================================================
const BigStore = (() => {
    const KEYS = new Set(['diwanPurchasesLocal', 'diwanLedgerLocal', 'diwanSuppliers', 'diwanMissed', 'diwanDoseRules', 'diwanDocData', 'diwanInvCloud']);
    const RESCUE = ['diwanCountLists'];   // مفاتيح نُقلت خطأً إلى هنا ثم أُعيدت إلى localStorage: تُسترد مرة واحدة وتبقى نسخة في rescued:
    const mem = new Map(), dirty = new Set(); let ready = false, failed = false, dbp = null, timer = 0, lastErr = '';
    const open = () => dbp || (dbp = new Promise((ok, no) => {
        try { const r = indexedDB.open('diwanBig', 1); r.onupgradeneeded = () => { if (!r.result.objectStoreNames.contains('kv')) r.result.createObjectStore('kv'); }; r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); r.onblocked = () => no(new Error('blocked')); } catch (e) { no(e); }
    }));
    const tx = (mode, fn) => open().then(d => new Promise((ok, no) => { const t = d.transaction('kv', mode), s = t.objectStore('kv'); const r = fn(s); t.oncomplete = () => ok(r && r.result); t.onerror = () => no(t.error); t.onabort = () => no(t.error); }));
    const ls = { get: k => { try { return localStorage.getItem(k); } catch (e) { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); return true; } catch (e) { return false; } }, del: k => { try { localStorage.removeItem(k); } catch (e) { /* تجاهل */ } } };
    let warnAt = 0;
    function warnFull() {   // تعذّر الحفظ في IndexedDB وlocalStorage معاً: لا نصمت (مرة كل دقيقة)
        if (Date.now() - warnAt < 60000) return; warnAt = Date.now();
        try { Swal.fire({ icon: 'error', title: 'ذاكرة الجهاز ممتلئة', text: 'تعذّر حفظ بيانات على هذا الجهاز. أفرغ مساحة أو أرسل البيانات المتراكمة إلى السحابة ثم أعد المحاولة.', confirmButtonText: 'حسناً' }); } catch (e) { /* تجاهل */ }
    }
    async function flush() {
        timer = 0; if (failed) { let bad = false; dirty.forEach(k => { if (!ls.set(k, mem.get(k))) bad = true; }); dirty.clear(); if (bad) warnFull(); return; }
        const ks = [...dirty]; if (!ks.length) return; dirty.clear();
        try { await tx('readwrite', s => { ks.forEach(k => s.put(mem.get(k), k)); }); ks.forEach(k => { ls.del(k); ls.del('pend:' + k); }); }   // لا يُمسح من localStorage إلا بعد نجاح الحفظ
        catch (e) { lastErr = (e && (e.name || e.message)) || 'خطأ'; let bad = false; ks.forEach(k => { dirty.add(k); if (!ls.set(k, mem.get(k))) bad = true; }); if (bad) warnFull(); }
    }
    const soon = () => { if (!timer) timer = setTimeout(flush, 400); };
    function get(k) { if (mem.has(k)) return mem.get(k); return ls.get(k); }   // قبل اكتمال التحميل: النسخة القديمة في localStorage
    function set(k, v) { mem.set(k, v); if (failed) { const ok = ls.set(k, v); if (!ok) warnFull(); return ok; } dirty.add(k); soon(); return true; }
    async function init() {
        try {
            const rows = {}; await tx('readonly', s => { const rq = s.openCursor(); rq.onsuccess = () => { const c = rq.result; if (c) { rows[c.key] = c.value; c.continue(); } }; return rq; });
            for (const k of RESCUE) {   // استرداد قوائم كانت قد انتقلت إلى هنا: دمج حسب المعرّف بلا حذف أي قائمة، ثم تُحفظ نسخة وتُزال الأصلية
                try {
                    const raw = rows[k]; if (raw == null) continue;
                    const a = JSON.parse(raw) || [], b = JSON.parse(ls.get(k) || '[]') || [], m = new Map(b.map(x => [String(x && x.id), x]));
                    a.forEach(x => { const id = String(x && x.id), y = m.get(id); if (!y || String(x.upd || x.createdTs || '') > String(y.upd || y.createdTs || '') || (String(x.upd || '') === String(y.upd || '') && (x.rows || []).length > (y.rows || []).length)) m.set(id, x); });
                    const out = JSON.stringify([...m.values()]);
                    if (ls.set(k, out) && ls.get(k) === out) { await tx('readwrite', st => { st.put(raw, 'rescued:' + k); st.delete(k); }); try { if (typeof cnLocal === 'function') cnLists = cnLocal(); } catch (e) { /* تجاهل */ } }
                } catch (e) { /* تجاهل: يبقى الصف في IndexedDB وتُعاد المحاولة في التشغيل التالي */ }
            }
            const conflicts = [];
            for (const k of KEYS) {
                const pend = ls.get('pend:' + k);   // نسخة طوارئ كُتبت عند إغلاق الصفحة قبل اكتمال حفظ IndexedDB: هي الأحدث من الصف المحفوظ
                if (pend != null) { if (!dirty.has(k)) { mem.set(k, pend); dirty.add(k); if (rows[k] != null && rows[k] !== pend) conflicts.push(['prev:' + k, rows[k]]); } else ls.del('pend:' + k); continue; }
                if (dirty.has(k)) { if (rows[k] != null && rows[k] !== mem.get(k)) conflicts.push(['preready:' + k, rows[k]]); continue; }   // كُتبت قبل اكتمال التحميل: هي الأحدث، وتُحفظ نسخة من الصف القديم كي لا يضيع شيء
                if (rows[k] != null) { mem.set(k, rows[k]); ls.del(k); }
                else { const legacy = ls.get(k); if (legacy != null) { mem.set(k, legacy); dirty.add(k); } }   // ترحيل لمرة واحدة من localStorage
            }
            if (conflicts.length) { try { await tx('readwrite', st => { conflicts.forEach(c => st.put(c[1], c[0])); }); } catch (e) { /* تجاهل */ } }
            ready = true; if (dirty.size) await flush();
            try { if (navigator.storage && navigator.storage.persist) navigator.storage.persist(); } catch (e) { /* تجاهل */ }
        } catch (e) { failed = true; lastErr = (e && (e.name || e.message)) || 'خطأ'; flush(); }
    }
    // نسخة احتياطية للمواد (تُستعمل إذا امتلأ localStorage فتُمسح نسخته)
    const mirror = (k, v) => failed ? Promise.resolve(false) : tx('readwrite', s => { s.put(v, 'mirror:' + k); }).then(() => true).catch(() => false);   // يُرجع وعداً: true عند نجاح الحفظ
    const mirrorGet = k => tx('readonly', s => s.get('mirror:' + k)).catch(() => null);
    async function diag() {
        /* lsBytes يُحسب بعدد الحروف: حد المتصفح نحو 5 ملايين حرف */ let usage = 0, quota = 0, persisted = null, lsBytes = 0;
        try { if (navigator.storage && navigator.storage.estimate) { const e = await navigator.storage.estimate(); usage = e.usage || 0; quota = e.quota || 0; } } catch (e) { /* تجاهل */ }
        try { if (navigator.storage && navigator.storage.persisted) persisted = await navigator.storage.persisted(); } catch (e) { /* تجاهل */ }
        try { for (let i = 0; i < localStorage.length; i++) { const k = localStorage.key(i); lsBytes += k.length + (localStorage.getItem(k) || '').length; } } catch (e) { /* تجاهل */ }
        let top = []; try { for (let i = 0; i < localStorage.length; i++) { const k = localStorage.key(i); top.push([k, k.length + (localStorage.getItem(k) || '').length]); } top.sort((a, b) => b[1] - a[1]); top = top.slice(0, 6); } catch (e) { /* تجاهل */ }
        return { usage, quota, persisted, lsBytes, lsLimit: 5e6, top, ready, failed, err: lastErr, big: [...KEYS].map(k => [k, (mem.get(k) || '').length]) };
    }
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden' && dirty.size) flush(); });
    window.addEventListener('pagehide', () => { if (dirty.size) { dirty.forEach(k => { const v = mem.get(k); if (typeof v === 'string' && v.length < 800000) ls.set('pend:' + k, v); }); flush(); } });   // نسخة طوارئ متزامنة: قد لا يكتمل حفظ IndexedDB قبل إغلاق العملية
    const api = { KEYS, get, set, init, flush, mirror, mirrorGet, diag, isReady: () => ready, isFailed: () => failed };
    return api;
})();
(function () {   // اعتراض lsGet/lsSet لمفاتيح القوائم الكبيرة فقط
    const g = window.lsGet, s = window.lsSet;
    window.lsGet = function (k) { return BigStore.KEYS.has(k) ? BigStore.get(k) : g(k); };
    window.lsSet = function (k, v) { if (BigStore.KEYS.has(k)) return BigStore.set(k, v) !== false; return s(k, v); };
})();
window.bigReady = BigStore.init();
window.BigStore = BigStore;

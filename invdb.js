// =====================================================================
// مخزن الفواتير الكامل على الجهاز (IndexedDB): بلا سقف 300 ولا حدود localStorage.
// billAll في الذاكرة = كل ما في المخزن؛ الحفظ بالفرق فقط (توقيع لكل فاتورة)، والحذف صريح.
// الملف المصدَّر (واتساب/نسخة احتياطية) يُبنى من billAll فيحمل كل الفواتير.
// البائع بصلاحية «فواتيره فقط» لا يستخدمه (قائمته خاصة به).
// =====================================================================
const InvDB = (() => {
    let dbp = null, loaded = false; const SIG = new Map();
    const open = () => dbp || (dbp = new Promise((ok, no) => {
        try { const r = indexedDB.open('diwanInv', 1); r.onupgradeneeded = () => { const d = r.result; if (!d.objectStoreNames.contains('inv')) d.createObjectStore('inv', { keyPath: 'id' }); }; r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); } catch (e) { no(e); }
    }));
    const sigOf = x => String(x.editedAt || x.cancelledAt || x.issuedTs || '') + '|' + (x.cancelled ? 1 : 0) + '|' + JSON.stringify(x).length;
    let lastFull = 0, CH = new Map();   // CH: توقيع خفيف (يغطي التعديل/الإلغاء/عدد الأصناف/المدفوع) ← التوقيع الكامل المحفوظ
    const lite = x => String(x.editedAt || x.cancelledAt || x.issuedTs || '') + '|' + (x.cancelled ? 1 : 0) + '|' + ((x.items || []).length) + '|' + (x.paid == null ? '' : x.paid) + '|' + (x.discount || '');
    function cheapOf(x, prevFull) { const l = lite(x), c = CH.get(x.id); if (c && c.l === l && prevFull) return prevFull; return sigOf(x); }
    const tsOf = x => String(x.editedAt || x.cancelledAt || x.issuedTs || '');
    const tx = (mode, fn) => open().then(d => new Promise((ok, no) => { const t = d.transaction('inv', mode), s = t.objectStore('inv'); const r = fn(s); t.oncomplete = () => ok(r && r.result); t.onerror = () => no(t.error); t.onabort = () => no(t.error); }));
    const on = () => typeof invOwnOnly !== 'function' || !invOwnOnly();
    let sigDone = Promise.resolve(), touched = new Set(), lastLite = 0;
    const tick = () => new Promise(r => setTimeout(r, 0));
    async function load() {   // يدمج المخزن في billAll (الأحدث تعديلاً يفوز)
        if (!on()) return 0;
        const t0 = performance.now(); let rows = []; try { rows = (await tx('readonly', s => s.getAll())) || []; } catch (e) { return 0; }
        const m = new Map(); (billAll || []).forEach(x => x && x.id && m.set(x.id, x));
        rows.forEach(x => { if (!x || !x.id) return; const c = m.get(x.id); if (!c || tsOf(x) > tsOf(c)) m.set(x.id, x); });
        billAll = [...m.values()].sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt)));
        const loadMs = Math.round(performance.now() - t0); window.__invBoot = { n: rows.length, loadMs, sigMs: 0, done: false };
        // التواقيع تُحسب على دفعات في الخلفية فلا تتجمّد الشاشة؛ الحفظ ينتظر اكتمالها
        sigDone = (async () => {
            const t1 = performance.now(); let k = 0;
            for (const x of rows) { if (!x || !x.id) continue; SIG.set(x.id, sigOf(x)); CH.set(x.id, { l: lite(x) }); if (++k % 4000 === 0) await tick(); }
            loaded = true; lastFull = Date.now(); window.__invBoot.sigMs = Math.round(performance.now() - t1); window.__invBoot.done = true;
            try { const L = JSON.parse(localStorage.getItem('diwanBootLog') || '[]'); L.unshift({ at: new Date().toISOString(), n: rows.length, loadMs, sigMs: window.__invBoot.sigMs, open: Math.round(performance.now()) }); localStorage.setItem('diwanBootLog', JSON.stringify(L.slice(0, 8))); } catch (e) { /* تجاهل */ }
        })();
        try { if (navigator.storage && navigator.storage.persist) navigator.storage.persist(); } catch (e) { /* تجاهل */ }
        return rows.length;
    }
    function touch(id) { if (id) touched.add(id); }
    async function save() {   // يحفظ المتغيّر فقط؛ لا يحذف شيئاً (الحذف صريح)
        if (!on()) return 0; await sigDone; if (!loaded) return 0;
        // مع مئات الآلاف: لكل بيع نفحص فحصاً كاملاً أحدث 300 فاتورة + ما وُسم صراحة (touch)،
        // والبقية بتوقيع خفيف مرة كل 20 ثانية، وفحصاً كاملاً لكل شيء كل 5 دقائق وعند إخفاء التطبيق، فلا يضيع أي تعديل
        const now = Date.now(), full = now - lastFull > 300000 || document.visibilityState === 'hidden', lite20 = full || now - lastLite > 20000; if (full) lastFull = now; if (lite20) lastLite = now;
        const ch = []; (billAll || []).forEach((x, i) => { if (!x || !x.id) return; const hot = i < 300 || touched.has(x.id); if (!hot && !lite20) return; const s = (full || hot) ? sigOf(x) : cheapOf(x, SIG.get(x.id)); if (SIG.get(x.id) !== s) ch.push([x, s]); });
        touched.clear();
        if (!ch.length) return 0;
        try { await tx('readwrite', s => { ch.forEach(([x]) => s.put(x)); }); ch.forEach(([x, s]) => { SIG.set(x.id, s); CH.set(x.id, { l: lite(x) }); }); } catch (e) { return 0; }
        return ch.length;
    }
    async function del(id) { try { await tx('readwrite', s => { s.delete(id); }); SIG.delete(id); } catch (e) { /* تجاهل */ } }
    const known = () => new Set(SIG.keys());
    async function prune() {   // استعادة «مطابقة تماماً»: يُحذف من المخزن ما ليس في billAll
        if (!on() || !loaded) return; const keep = new Set((billAll || []).map(x => x && x.id));
        for (const id of [...SIG.keys()]) if (!keep.has(id)) await del(id);
    }
    return { load, save, del, known, prune, touch, ready: () => sigDone, isLoaded: () => loaded };
})();
let invDbP = null;
function invDbLoad() { return invDbP || (invDbP = InvDB.load().catch(() => 0)); }
function invDbSave() { return InvDB.save().catch(() => 0); }
// تغليف تحميل الفواتير: المخزن المحلي أولاً، ثم الفرق من السحابة، ثم حفظ الجديد وحذف ما حُذف من السحابة
(function () {
    const core = loadInvoices;
    loadInvoices = async function (ttl) {
        await invDbLoad();
        await InvDB.ready(); const before = InvDB.known();
        const r = await core(ttl);
        if (before.size) { const now = new Set((billAll || []).map(x => x && x.id)); for (const id of before) if (!now.has(id)) await InvDB.del(id); }
        await invDbSave();
        return r;
    };
})();
setInterval(() => { invDbSave(); }, 20000);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') invDbSave(); });
window.addEventListener('pagehide', () => { invDbSave(); });
try { localStorage.removeItem('diwanSalesCache'); } catch (e) { /* تجاهل */ }   // ذاكرة قديمة (v910) تستهلك localStorage بلا فائدة
invDbLoad();   // تحميل مبكر عند الإقلاع
// تحميل فواتير آخر 12 أسبوعاً من السحابة مرة واحدة (صفحات 400) وحفظها في الجهاز
async function invDbBackfill() {
    if (!cloudReady() || !navigator.onLine) { Swal.fire({ icon: 'info', title: 'لا يوجد اتصال', text: 'التحميل الأول يحتاج اتصالاً بالإنترنت.', confirmButtonColor: '#0f1c38' }); return; }
    const from = typeof ndmFrom === 'function' ? ndmFrom() : sdAdd(todayLocalISO(), -83), h = Prog.start('تحميل الفواتير', { text: 'مرة واحدة وتُحفظ على الجهاز...', indeterminate: true });
    try {
        await invDbLoad(); let last = null, n = 0; const m = new Map((billAll || []).map(x => [x.id, x]));
        for (;;) {
            let q = db.collection('pharmacy_invoices').where('date', '>=', from).orderBy('date').limit(400); if (last) q = q.startAfter(last);
            const snap = await q.get(); if (snap.empty) break;
            snap.forEach(d => { const x = d.data(); if (x && x.id) { invCloudApply(m, x); n++; } }); last = snap.docs[snap.docs.length - 1];
            if (snap.size < 400) break;
        }
        billAll = invScope([...m.values()]).sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt)));
        await invDbSave(); try { localStorage.setItem('diwanInvNoOlder', '1'); } catch (e) { /* تجاهل */ } h.ok('تم: ' + fmtNum(n) + ' فاتورة'); if (typeof exRender === 'function') exRender();
    } catch (e) { h.fail('تعذر التحميل', (e && (e.code || e.message)) || ''); }
}

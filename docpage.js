// =====================================================================
// صفحة الطبيب (الإعدادات): تختار المواد التي تظهر للأطباء وحالة كل مادة.
// تُحفظ في وثيقة pharmacy/doctor (قراءة عامة، كتابة للمدير فقط) وتقرأها الصفحة العامة doctor.html بقراءة واحدة.
// لا تلمس المخزن ولا الجرد ولا وضع التأسيس.
// =====================================================================
const DOC_ST = { ok: 'متوفر', noph: 'غير متوفر في الصيدلية', nosup: 'غير متوفر في المذخر', back: 'عاد بعد انقطاع' };
const DOC_LS = 'diwanDocData';
let docReqList = [], docReqUnsub = null, docData = null, docLoadP = null, docPubT = null, docWatchT = null, docQ = '', docFil = 'all', docShown = 60, docMenu = false, docSel = { d: new Set(), c: new Set() }, docTreeCfg = null;
const docEsc = s => escapeHtml(String(s == null ? '' : s));
const docDefault = () => ({ cfg: { auto: false, prices: true, qty: false, detect: true, days: 7 }, items: {}, av: {}, upd: 0, sig: '' });
function docNorm(d) { const b = docDefault(); d = d || {}; return { cfg: { ...b.cfg, ...(d.cfg || {}) }, items: d.items || {}, av: d.av && typeof d.av === 'object' ? d.av : {}, upd: d.upd || 0, sig: d.sig || '' }; }
// الحالة الفعلية (نفس المنطق في doctor.html)
function docEff(it, cfg, now) {
    now = now || Date.now();
    if (it.s === 'back' && now - (it.t || 0) <= (cfg.days || 7) * 864e5 && !(cfg.auto && it.k === 0)) return 'back';   // نفاد جديد يلغي «عاد بعد انقطاع»
    if (it.s === 'nosup' && !(cfg.auto && it.k === 1)) return 'nosup';   // رجوع المخزون يلغي «غير متوفر في المذخر»
    if (cfg.auto && it.k != null) return it.k ? 'ok' : 'noph';
    return it.s === 'noph' ? 'noph' : 'ok';
}
async function docLoad() {
    if (docData) return docData;
    if (docLoadP) return docLoadP;
    docLoadP = (async () => {
        let loaded = false;
        try { await window.bigReady; } catch (e) { /* تجاهل */ }   // مخزن القوائم الكبيرة: لا قراءة ولا كتابة قبل اكتمال تحميله حتى لا تُحفظ نسخة افتراضية فوق الأصل
        try { const c = JSON.parse(lsGet(DOC_LS)); if (c) { docData = docNorm(c); loaded = true; } } catch (e) { /* تجاهل */ }   // المحلي أولاً (السحابي القديم لم يعد يُحدَّث)
        if (!loaded) { try { if (typeof cloudReady === 'function' && cloudReady()) { const d = await db.collection('pharmacy').doc('doctor').get(); if (d.exists) { docData = docNorm(d.data()); loaded = true; } } } catch (e) { /* تجاهل */ } }
        if (!docData) docData = docDefault();
        docLoadP = null; return docData;
    })();
    return docLoadP;
}
const docProd = id => products.find(p => String(p.id) === String(id));
// لقطة المادة التي تقرؤها الصفحة العامة (بدون أي كمية)
const DOC_IMG = 'https://raw.githubusercontent.com/BasraCliniciansApps/Al-Diwan-Pharmacy/main/';
function docSnap(p) {
    const o = { n: p.name || '', a: p.activeIngredient || '', p: Number(p.price) || 0 };
    const im = String(p.img || '').trim(); if (im && !im.startsWith('data:')) o.i = im.replace(DOC_IMG, '');
    if (p.brand && String(p.brand).trim().toUpperCase() !== 'GENERIC') o.b = String(p.brand).trim();
    try { if (p.form) o.f = formOf(p); } catch (e) { /* تجاهل */ }
    o.dn = deptsOf(p).filter(Boolean); o.cn = catsOf(p);
    o.k = (typeof setupSkip === 'function' && setupSkip(p)) ? null : (isInStock(p) ? 1 : 0);
    return o;
}
const docQty = p => Math.max(0, Math.floor(Number(p.qty) || 0));
function docSigOf(d) { return Object.keys(d.items).sort().map(id => { const p = docProd(id), x = p ? docSnap(p) : {}; return id + '|' + (x.n || '') + '|' + (x.p || 0) + '|' + (x.i || '') + (x.b || '') + (x.f || '') + (x.dn || []).join(',') + (x.cn || []).join(',') + (d.items[id].nt || '') + '|' + x.k + (d.cfg.qty && p ? '#' + docQty(p) : '') + '|' + d.items[id].s + '|' + d.items[id].t; }).join('~') + '|' + JSON.stringify(d.cfg); }
async function docPublish() {
    const d = await docLoad();
    Object.keys(d.items).forEach(id => {
        const p = docProd(id), it = d.items[id]; if (!p) return;
        const sn = docSnap(p);
        if (it.p != null && Number(it.p) !== sn.p && sn.p) { it.pp = Number(it.p); it.pt = Date.now(); }   // تغيّر السعر (تظهر الشارة أسبوعاً)
        delete it.i; delete it.b; delete it.f; delete it.q; Object.assign(it, sn);
        if (d.cfg.qty && sn.k !== null) it.q = docQty(p);
    });
    // أقسام وتصنيفات المواد المعروضة (فهارس مضغوطة) لفلتر صفحة الطبيب
    const dIdx = new Map(), cIdx = new Map(), tx = { d: [], c: [] }, own = c => Object.keys(deptSubs).find(k => (deptSubs[k] || []).includes(c));
    Object.keys(d.items).forEach(id => {
        const it = d.items[id]; if (!it.dn) return;
        it.d = it.dn.map(n => { if (!dIdx.has(n)) { dIdx.set(n, tx.d.length); tx.d.push(n); } return dIdx.get(n); });
        it.c = (it.cn || []).map(n => { if (!cIdx.has(n)) { cIdx.set(n, tx.c.length); tx.c.push({ n, d: -1 }); } return cIdx.get(n); });
        (it.cn || []).forEach((n, j) => { const k = cIdx.get(n); if (tx.c[k].d < 0) { const o = own(n), oi = o != null ? dIdx.get(o) : undefined; tx.c[k].d = oi != null ? oi : (it.d[0] != null ? it.d[0] : -1); } });
    });
    Object.keys(d.items).forEach(id => { delete d.items[id].dn; delete d.items[id].cn; });
    d.tx = tx;
    d.upd = Date.now(); d.sig = docSigOf(d);
    try { lsSet(DOC_LS, JSON.stringify(d)); } catch (e) { /* تجاهل */ }
    docPgChanged();   // pp/pt (تغيّر السعر) صارت في الذاكرة: تنشرها صفحات الأطباء بلا انتظار نشرة أخرى (بصمات فقط، بلا كتابة إضافية إن لم يتغيّر شيء)
    return false;   // الصفحة العامة القديمة أُلغيت: لا نشر في pharmacy/doctor (تبقى الحالة محلية لتغذي صفحات الأطباء)
    try { if (typeof cloudReady === 'function' && cloudReady() && userRole === 'owner') { const body = JSON.parse(JSON.stringify(d)); window.__docKB = Math.round(JSON.stringify(body).length / 1024); if (window.__docKB > 900) { console.warn('docPublish: الوثيقة كبيرة', window.__docKB); return false; } const wr = fsSet(db.collection('pharmacy').doc('doctor'), body), tm = new Promise(r => setTimeout(() => r('t'), 30000));
            if (await Promise.race([wr.then(() => 'ok'), tm]) === 't') {   // تشخيص: هل القناة نفسها تعمل؟ كتابة صغيرة للمقارنة
                const t0 = Date.now();
                try { await Promise.race([db.collection('pharmacy').doc('doctor_ping').set({ t: Date.now() }), new Promise((_, j) => setTimeout(() => j(new Error('to')), 15000))]); window.__docDiag = 'الكتابة الصغيرة وصلت خلال ' + Math.round((Date.now() - t0) / 1000) + ' ث (المشكلة بحجم الوثيقة)'; }
                catch (e) { window.__docDiag = 'الكتابة الصغيرة لم تصل أيضاً: ' + ((e && (e.code || e.message)) || '') + ' (المشكلة بقناة الإرسال)'; }
                try { if (typeof showSyncStatus === 'function' && document.getElementById('ssBox')) showSyncStatus(); } catch (e) { /* تجاهل */ }
            }
            await wr; return true; } } catch (e) { console.warn('docPublish', e); }
    return false;
}

// ---------- التوفر التلقائي: تصنيف المذخر والبدائل (لكل مادة، ينطبق على كل الأطباء) ----------
// docData.av[pid] = { m: 1 غير متوفر في المذخر | 0 في الصيدلية فقط (مؤكَّد), so: معرّفات بدائل يحددها المالك (تتجاوز التلقائي) }
function docAvPersist() { try { lsSet(DOC_LS, JSON.stringify(docData)); } catch (e) { /* تجاهل */ } }
function docAvOf(pid) { return (docData && docData.av && docData.av[String(pid)]) || {}; }
async function docAvSet(pid, patch) {
    const d = await docLoad(); d.av = d.av || {}; pid = String(pid);
    const cur = { ...(d.av[pid] || {}) };
    if ('m' in patch) { if (patch.m === 0 || patch.m === 1) cur.m = patch.m; else delete cur.m; }
    if ('so' in patch) { if (Array.isArray(patch.so)) cur.so = [...new Set(patch.so.map(String))].filter(x => x !== pid).slice(0, 3); else delete cur.so; }   // null ← عودة للتلقائي؛ مصفوفة (ولو فارغة) ← تحديد صريح
    if (Object.keys(cur).length) d.av[pid] = cur; else delete d.av[pid];
    docAvPersist(); docPgChanged(); return cur;
}
// البدائل التلقائية = بقية مجموعة الربط (subGid) من بطاقة المادة، بلا المؤرشف
function docSubsAuto(pid) {
    const p = docProd(pid); if (!p || !p.subGid) return [];
    return products.filter(x => x.subGid === p.subGid && String(x.id) !== String(pid) && !x.arch).map(x => String(x.id));
}
// تنظيف: المادة التي عاد مخزونها تفقد تصنيف المذخر؛ والمحذوفة تُزال مع بدائلها
function docAvReconcile() {
    if (!docData || !docData.av) return false;
    let ch = false;
    Object.keys(docData.av).forEach(id => {
        const p = docProd(id), e = docData.av[id];
        if (!p) { delete docData.av[id]; ch = true; return; }
        if (e.m != null && isInStock(p)) { delete e.m; ch = true; }
        if (Array.isArray(e.so)) { const n = e.so.filter(x => docProd(x)); if (n.length !== e.so.length) { e.so = n; ch = true; } }
        if (!Object.keys(e).length) { delete docData.av[id]; ch = true; }
    });
    if (ch) docAvPersist();
    return ch;
}
// يُبلَّغ بتغيّر الحالة أو الملاحظة (مصدرهما إعدادات المالك العامة) فتنشرهما صفحات الأطباء المتعددة (docpages.js)
function docPgChanged() { try { if (window.docPg && typeof docPg.onStatusChange === 'function') docPg.onStatusChange(); } catch (e) { /* تجاهل */ } }
function docSaveSoon() { clearTimeout(docPubT); docPubT = setTimeout(docPublish, 700); }
// مراقبة تغيّر الأسعار والتوفر وتحديث صفحة الطبيب تلقائياً
function docOnProducts() {
    try { const h = document.getElementById('docHub'); if (h && h.style.display === 'flex' && typeof docRenderList === 'function' && docData) docRenderList(); } catch (e) { /* تجاهل */ }
    try { if (typeof dpOnProducts === 'function') dpOnProducts(); } catch (e) { /* تجاهل */ }
    if (typeof IS_ADMIN_PAGE === 'undefined' || !IS_ADMIN_PAGE || userRole !== 'owner') return;
    try { docAvReconcile(); } catch (e) { /* تجاهل */ }
    try { if (window.docPg && typeof docPg.onProducts === 'function') docPg.onProducts(); } catch (e) { /* تجاهل */ }
    docStartWatch();
    clearTimeout(docWatchT);
    docWatchT = setTimeout(async () => {
        try { const d = await docLoad(); if (!Object.keys(d.items).length) return; if (docSigOf(d) !== d.sig || !d.tx) docPublish(); } catch (e) { /* تجاهل */ }
    }, 6000);
}
// اكتشاف العودة بعد الانقطاع من قوائم الوارد/البونص
async function docOnArrive(pids, src) {
    try {
        const d = await docLoad(); if (!d.cfg.detect) return;
        let ch = false;
        (pids || []).forEach(pid => {
            const it = d.items[String(pid)]; if (!it) return;
            const was = it.s === 'noph' || it.s === 'nosup' || (it.k === 0 && it.s !== 'back');   // k=0 (نفد عند آخر نشر) يُكتشف بالمقارنة حتى لو cfg.auto مطفأ، فتعمل شارة «عاد بعد انقطاع» عند cfg.detect دائماً
            if (was) { it.pv = it.s === 'back' ? 'ok' : it.s; it.s = 'back'; it.t = Date.now(); it.src = src || ''; ch = true; }
        });
        if (ch) { await docPublish(); docPgChanged(); if (document.getElementById('docHub') && document.getElementById('docHub').style.display === 'flex') docRenderList(); }
    } catch (e) { /* تجاهل */ }
}
async function docOnRevert(src) {
    try {
        const d = await docLoad(); let ch = false;
        Object.values(d.items).forEach(it => { if (it.src && it.src === src && it.s === 'back') { it.s = it.pv || 'ok'; delete it.pv; delete it.src; delete it.t; ch = true; } });
        if (ch) { await docPublish(); docPgChanged(); }
    } catch (e) { /* تجاهل */ }
}

// ---------- الواجهة ----------
function docEl() { return document.getElementById('docHub'); }
let docMode = 'list';
async function docOpen(mode) {
    try { if (typeof dpReset === 'function') dpReset(); } catch (e) { /* تجاهل */ }
    docMode = mode === 'set' ? 'set' : 'list';
    let el = docEl();
    if (!el) { el = document.createElement('div'); el.id = 'docHub'; el.className = 'tax-rv'; document.body.appendChild(el); }
    document.body.classList.add('doc-open'); el.style.display = 'flex'; el.innerHTML = '<div class="tr-head"><b>🩺 صفحة الطبيب</b></div><div class="dh-body"><div class="dh-note">جارٍ التحميل…</div></div>';
    await docLoad(); docQ = ''; docFil = 'all'; docShown = 60; docMenu = false; docKeep.clear(); docSel.d.clear(); docSel.c.clear(); docRender();
}
function docSyncOpen() { const on = ['docHub', 'rxHub', 'drHub'].some(i => { const e = document.getElementById(i); return e && e.style.display === 'flex'; }); document.body.classList.toggle('doc-open', on); }
function docClose() { try { if (typeof dpActive === 'function' && dpActive()) { dpBack(); return; } } catch (e) { /* تجاهل */ }
    const el = docEl(); if (el) el.style.display = 'none'; docSyncOpen(); }
function docLink() { try { return new URL('doctor.html', location.href).href; } catch (e) { return 'doctor.html'; } }
function docSw(label, sub, key) {
    return `<div class="qk-row"><div><b>${label}</b><small>${sub}</small></div><label class="setup-sw"><input type="checkbox" ${docData.cfg[key] ? 'checked' : ''} onchange="docCfg('${key}',this.checked)"><i></i></label></div>`;
}
// مصدر واحد لإعدادات صفحة الأطباء: يُرسم في صفحة الأطباء وفي الإعدادات معاً ويتزامن (أي تغيير بأحدهما يظهر بالآخر فوراً)
function docSetHtml() {
    const c = docData.cfg;
    return `
        <div class="dc-card">
            <button type="button" class="set-nav set-act" onclick="docCopy()"><div><b>نسخ رابط الصفحة</b><small>الرابط الذي يفتحه الطبيب.</small></div><i class="set-ico"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg></i></button>
            ${docSw('تحديث تلقائي من المخزن', 'تُحسب الحالة من كمية المخزن (المواد غير المجرودة تبقى يدوية). إذا كان مطفياً تتحكم بالحالة يدوياً.', 'auto')}
            ${docSw('إظهار العدد للطبيب', 'يعرض عدد العلب المتوفرة بدل عبارة «متوفر» في صفحة الطبيب، ويتحدث تلقائياً مع المخزن.', 'qty')}
            ${docSw('إظهار الأسعار للطبيب', 'إطفاؤه يخفي أسعار كل المواد في صفحة الطبيب.', 'prices')}
            ${docSw('اكتشاف العودة من الوارد تلقائياً', 'المادة غير المتوفرة التي تدخل في قائمة وارد أو بونص تصير «عاد بعد انقطاع».', 'detect')}
            <div class="qk-row"><div><b>مدة بقاء «عاد بعد انقطاع»</b><small>بعدها تعود المادة إلى «متوفر».</small></div>
                <select class="dc-days" onchange="docCfg('days',+this.value)">${[3, 7, 14, 30].map(n => `<option value="${n}" ${c.days === n ? 'selected' : ''}>${n} أيام</option>`).join('')}</select></div>
        </div>
        <div class="dc-card docReq"><div class="dh-note">جارٍ تحميل طلبات الأطباء…</div></div>
    `;
}
function docSetSync() { if (!docData) return; document.querySelectorAll('[data-doc-set]').forEach(c => { c.innerHTML = docSetHtml(); }); docLoadReq(); }
function docSetMount() { docLoad().then(docSetSync).catch(() => {}); }
function docRender() {
    const el = docEl(); if (!el) return;
    const c = docData.cfg;
    el.innerHTML = `<div class="tr-head"><b>${docMode === 'set' ? '⚙ إعدادات صفحة الأطباء' : '💊 المواد المعروضة للأطباء'}</b></div>
    <div class="dh-body dc-fx ${docMode === 'set' || docSetOpen ? 'sopen' : ''}">
      <div class="dc-fixed">
        ${docMode === 'set' ? `<div class="dc-setpanel" id="docSet" data-doc-set="1">${docSetHtml()}        </div>` : `<div class="dc-bar">
            <input id="docQ" type="search" placeholder="ابحث باسم المادة أو المادة الفعالة" value="${docEsc(docQ)}" oninput="docSearch(this.value)">
            <button type="button" class="dc-fbtn ${docFil !== 'all' || tfCount(docSel) ? 'on' : ''}" onclick="docToggleMenu()" aria-label="فلتر"><svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18M7 12h10M10 18h4"/></svg></button>
        </div>
        <div id="docMenu"></div>`}
      </div>
      ${docMode === 'set' ? '' : '<div id="docList" class="dc-scroll"></div>'}
    </div>`;
    docRenderMenu(); docRenderList(); docLoadReq();
}
function docFbtn() {
    const b = document.querySelector('.dc-fbtn'); if (!b) return; const n = tfCount(docSel) + (docFil !== 'all' ? 1 : 0);
    b.classList.toggle('on', n > 0); let i = b.querySelector('.fb-n'); if (!i) { i = document.createElement('i'); i.className = 'fb-n'; b.appendChild(i); } i.textContent = n; i.style.display = n ? '' : 'none';
}
function docRenderMenu() {
    const m = document.getElementById('docMenu'); if (!m) return;
    docFbtn();
    if (!docMenu) { m.innerHTML = ''; return; }
    m.innerHTML = `<div class="dc-drop"><div id="docTree"></div></div>`;
    docTreeCfg = docTreeCfg || { open: new Set(), q: '' };
    Object.assign(docTreeCfg, { tree: tfAdminTree(), sel: docSel, count: tfAdminCounter(products), onChange() { docShown = 60; docRenderList(); docFbtn(); }, onDone() { docMenu = false; docRenderMenu(); } });
    tfMount(document.getElementById('docTree'), docTreeCfg);
}
let docSetOpen = false;
let docKeep = new Set();   // مواد غُيّر تحديدها أثناء الفلتر الحالي: تبقى بمكانها حتى يتغير الفلتر
function docToggleSet() { docSetOpen = !docSetOpen; const p = document.getElementById('docSet'); if (p) p.hidden = !docSetOpen; const b = document.querySelector('.dc-setbtn'); if (b) b.classList.toggle('on', docSetOpen); const w = document.querySelector('.dh-body.dc-fx'); if (w) { w.classList.toggle('sopen', docSetOpen); w.scrollTop = 0; } }
function docToggleMenu() { docMenu = !docMenu; docRenderMenu(); }
function docSetFil(k) { docFil = k; docKeep.clear(); docShown = 60; docRenderMenu(); docRenderList(); }
let docSearchT = null;
function docSearch(v) { docQ = v; clearTimeout(docSearchT); docSearchT = setTimeout(() => { docShown = 60; docRenderList(); }, 180); }
const docNormS = s => String(s || '').toLowerCase();
function docFiltered() {
    const q = docNormS(docQ.trim());
    return products.filter(p => {
        const it = docData.items[String(p.id)];
        if (q && !(docNormS(p.name).includes(q) || docNormS(p.activeIngredient).includes(q))) return false;
        if ((docSel.d.size || docSel.c.size) && !tfMatch(docSel, deptsOf(p), catsOf(p))) return false;
        if (docFil === 'sel') return !!it || docKeep.has(String(p.id));
        if (docFil === 'unsel') return !it || docKeep.has(String(p.id));
        if (docFil === 'all') return true;
        { const e = docEff({ ...it, ...docSnap(p) }, docData.cfg); return !!it && (e === docFil || (docFil === 'noph' && e === 'nosup')); }
    });
}
function docRenderList() {
    const box = document.getElementById('docList'); if (!box) return;
    const all = docFiltered(), shown = all.slice(0, docShown), selN = Object.keys(docData.items).length;
    const selShown = all.filter(p => docData.items[String(p.id)]).length;
    const rows = shown.map(p => {
        const id = String(p.id), it = docData.items[id], sel = !!it, st = it ? docEff({ ...it, ...docSnap(p) }, docData.cfg) : '';
        return `<div class="dc-row ${sel ? 'on' : ''}">
            <button type="button" class="sel-ck ${sel ? 'on' : ''}" onclick="docToggle('${id}')" aria-label="تحديد">${sel ? '✓' : ''}</button>
            <div class="dc-nm" onclick="docDetail('${id}')" role="button"><b dir="auto">${docEsc(p.name)}</b>${p.brand && String(p.brand).trim().toUpperCase() !== 'GENERIC' ? `<small class="dc-co">${docEsc(String(p.brand).trim())}</small>` : ''}${p.activeIngredient ? `<small class="dc-ai" dir="auto">${docEsc(p.activeIngredient)}</small>` : ''}<small class="dc-pr">${p.price ? fmtNum(p.price) + ' د.ع' : 'بلا سعر'}</small></div>
            ${sel ? `<span class="dc-dot ${st}" title="${DOC_ST[st]}"></span>` : ''}
            <select class="dc-st" ${sel ? '' : 'disabled'} onchange="docSetSt('${id}',this.value)">${Object.keys(DOC_ST).map(k => `<option value="${k}" ${it && it.s === k ? 'selected' : ''}>${DOC_ST[k]}</option>`).join('')}</select>
            ${sel ? `<button type="button" class="dc-bell ${it.al && Date.now() - it.al.t < 864e5 ? 'sent' : ''}" onclick="docAlert('${id}')" aria-label="إرسال تنبيه بحالة المادة للأطباء" title="${it.al ? 'آخر تنبيه: ' + DOC_ST[it.al.s] : 'إرسال تنبيه بحالة المادة للأطباء'}"><svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg></button>` : ''}
            ${sel ? `<input type="text" class="dc-note" maxlength="80" placeholder="ملاحظة للطبيب (اختياري): مثل يُحفظ في الثلاجة" value="${docEsc(it.nt || '')}" onchange="docSetNote('${id}',this.value)">` : ''}
        </div>`;
    }).join('');
    const sc = box.scrollTop;
    box.innerHTML = `<div class="dc-stick"><div class="dc-count">معروض للطبيب <b>${fmtNum(selN)}</b> من ${fmtNum(products.length)} مادة${all.length !== products.length ? ' · نتائج الفلتر ' + fmtNum(all.length) : ''}</div>
    <div class="dc-actions">
        <select id="docBulk" onchange="docBulkSet(this.value)">${[['all', 'كل المواد'], ['unsel', 'غير المعروضة فقط'], ['sel', 'المعروضة فقط']].map(([k, t]) => `<option value="@${k}" ${docFil === k ? 'selected' : ''}>${t}</option>`).join('')}<option disabled>──────────</option>${Object.keys(DOC_ST).map(k => `<option value="@${k}" ${docFil === k ? 'selected' : ''}>${DOC_ST[k]}</option>`).join('')}</select>
    </div></div>
    ${rows || '<div class="dh-note">لا توجد مواد مطابقة.</div>'}
    ${all.length > shown.length ? `<button type="button" class="dc-more" onclick="docMore()">عرض المزيد (${fmtNum(all.length - shown.length)})</button>` : ''}`;
    box.scrollTop = sc;
}
function docLiftModals() {
    ['sheetBackdrop', 'bottomSheet'].forEach(i => { const e = document.getElementById(i); if (e && e.parentNode !== document.body) document.body.appendChild(e); });
    document.querySelectorAll('#stockView .modal-overlay').forEach(e => document.body.appendChild(e));   // نماذج التعديل والتصنيفات تظهر فوق الإعدادات
}
function docDetail(id) {
    const p = docProd(id); if (!p || typeof openSheet !== 'function') return;
    // نافذة التفاصيل داخل عرض المخزن المخفي؛ ننقلها إلى جذر الصفحة لتظهر فوق الإعدادات
    docLiftModals();
    openSheet(p.id);
}
function docMore() { docShown += 80; docRenderList(); }
function docCopy() { try { navigator.clipboard.writeText(docLink()); Swal.fire({ icon: 'success', title: 'تم نسخ الرابط', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 }); } catch (e) { /* تجاهل */ } }
function docCfg(k, v) { docData.cfg[k] = v; docSaveSoon(); docRenderList(); docSetSync(); }
function docToggle(id) {
    docKeep.add(String(id));
    if (docData.items[id]) delete docData.items[id]; else docData.items[id] = { s: 'ok', ad: Date.now() };
    docSaveSoon(); docRenderList();
}
function docSetSt(id, v) {
    const it = docData.items[id]; if (!it) return;
    it.s = v; if (v === 'back') { it.t = Date.now(); delete it.src; delete it.pv; } else { delete it.t; delete it.src; delete it.pv; }
    docSaveSoon(); docPgChanged(); docRenderList();
}
// تنبيه الأطباء بحالة المادة الآن: يُحفظ مع المادة في وثيقة الطبيب، وتلتقطه صفحة كل طبيب مرة واحدة على جهازه
async function docAlert(id) {
    const it = docData.items[id], p = docProd(id); if (!it || !p) return;
    const st = docEff({ ...it, ...docSnap(p) }, docData.cfg);
    if (!(await askSure('إرسال تنبيه للأطباء؟', 'سيصل الأطباء تنبيه بأن «' + p.name + '»: ' + DOC_ST[st] + '.', 'إرسال التنبيه'))) return;
    const h = Prog.start('إرسال التنبيه', { text: 'نشر حالة المادة...' });
    const old = it.al; it.al = { s: st, t: Date.now() };
    const ok = await docPublish();
    if (ok) docPgChanged();
    if (ok) { h.ok('وصل التنبيه إلى صفحة الأطباء'); logAction('edit', p, [{ f: 'تنبيه الأطباء', from: '', to: DOC_ST[st] }]); }
    else { if (old) it.al = old; else delete it.al; h.fail('تعذر الإرسال', 'تحقق من الاتصال وسجّل دخول المدير'); }
    docRenderList();
}
function docSetNote(id, v) { const it = docData.items[id]; if (!it) return; v = String(v || '').trim(); if (v) it.nt = v; else delete it.nt; docSaveSoon(); docPgChanged(); }
function docSelAll() { docFiltered().forEach(p => { const id = String(p.id); if (!docData.items[id]) docData.items[id] = { s: 'ok', ad: Date.now() }; }); docSaveSoon(); docRenderList(); }
async function docClearAll() {
    const ids = docFiltered().filter(p => docData.items[String(p.id)]).map(p => String(p.id));
    if (!ids.length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد محددة ضمن النتائج', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); return; }
    if (!(await askSure('إلغاء تحديد ' + fmtNum(ids.length) + ' مادة؟', 'ستختفي هذه المواد من صفحة الطبيب.', 'إلغاء التحديد'))) return;
    ids.forEach(id => delete docData.items[id]); docSaveSoon(); docRenderList();
}
function docBulkSet(v) { if (v && v[0] === '@') docSetFil(v.slice(1)); }
function docSetStQuiet(id, v) { const it = docData.items[id]; it.s = v; if (v === 'back') { it.t = Date.now(); } else delete it.t; delete it.src; delete it.pv; }

// ---------- طلبات الأطباء (من «أحتاج هذه المادة» و«اطلب هذه المادة») ----------
async function docLoadReq() {
    const boxes = [...document.querySelectorAll('.docReq')]; if (!boxes.length) return;
    const box = { set innerHTML(h) { boxes.forEach(b => { b.innerHTML = h; }); } };
    if (docReqList && docReqList.length) docRenderReq();   // عرض ما حُمّل سابقاً فوراً ثم التحديث من السحابة
    try {
        if (!(typeof cloudReady === 'function' && cloudReady())) { box.innerHTML = '<div class="dh-note">طلبات الأطباء تحتاج اتصالاً بالسحابة.</div>'; return; }
        const snap = await db.collection('pharmacy_search_misses').where('dr', '==', 1).get();
        docReqList = docMapReq(snap); docReqList.sort((a, b) => b.count - a.count || String(b.at).localeCompare(String(a.at)));
        docRenderReq();
    } catch (e) { box.innerHTML = '<div class="dh-note">تعذر تحميل طلبات الأطباء.</div>'; }
}
function docRenderReq() {
    const boxes = [...document.querySelectorAll('.docReq')]; if (!boxes.length) return;
    const box = { set innerHTML(h) { boxes.forEach(b => { b.innerHTML = h; }); } };
    if (!docReqList.length) { box.innerHTML = '<div class="qk-row"><div><b>طلبات الأطباء</b><small>لا توجد طلبات بعد. تظهر هنا المواد التي يحتاجها الأطباء، مرتبة بالأكثر طلباً.</small></div></div>'; return; }
    box.innerHTML = `<div class="qk-row"><div><b>طلبات الأطباء (${fmtNum(docReqList.length)})</b><small>مرتبة بالأكثر طلباً؛ استفد منها في قرارات الشراء.</small></div><button type="button" class="dc-mini" onclick="docReqClear()">مسح الكل</button></div>`
        + docReqList.slice(0, 40).map(r => `<div class="qk-row"><div><b dir="auto">${docEsc(r.name)}</b><small>${DOC_KIND[r.kind] || 'طلب'}${r.qty ? ' · الكمية: <b>' + fmtNum(r.qty) + '</b>' : ''}${r.note ? ' — ' + docEsc(r.note) : ''}${r.at ? ' · <bdi>' + docEsc(String(r.at).slice(0, 10)) + '</bdi>' : ''}</small></div><span class="dc-cnt">${fmtNum(r.count)}</span><button type="button" class="dc-mini" data-id="${docEsc(r.id)}" onclick="docReqDel(this.dataset.id)" aria-label="حذف">✕</button></div>`).join('');
}
async function docReqDel(id) {
    if (!(await askSure('حذف هذا الطلب؟', 'سيُحذف الطلب من القائمة.', 'حذف'))) return;
    const h = Prog.start('حذف الطلب', { text: 'حذف من السحابة...' });
    try { await db.collection('pharmacy_search_misses').doc(id).delete(); docReqList = docReqList.filter(r => r.id !== id); docRenderReq(); docRenderAlertBox(false); docBadges(); h.ok('تم حذف الطلب'); } catch (e) { h.fail('تعذر الحذف', 'تحقق من الاتصال وحاول مرة أخرى.'); }
}
async function docReqClear() {
    if (!(await askSure('مسح كل طلبات الأطباء؟', 'ستُحذف ' + fmtNum(docReqList.length) + ' طلباً نهائياً.', 'مسح الكل'))) return;
    const h = Prog.start('مسح طلبات الأطباء', { indeterminate: false, text: 'حذف الطلبات...' });
    try { const n = docReqList.length; for (let i = 0; i < n; i += 400) { const b = db.batch(); docReqList.slice(i, i + 400).forEach(r => b.delete(db.collection('pharmacy_search_misses').doc(r.id))); await b.commit(); h.tick(Math.min(i + 400, n), n); } docReqList = []; docRenderReq(); h.ok('تم مسح الطلبات'); } catch (e) { h.fail('تعذر المسح', 'تحقق من الاتصال وحاول مرة أخرى.'); }
}

// ---------- مراقبة طلبات الأطباء لحظياً وإظهارها كتنبيه ----------
const DOC_SEEN = 'diwanDocSeen';
const DOC_KIND = { n: 'طلب توفر لمادة معروضة', q: 'طلب مادة غير موجودة في القائمة', s: 'بحث دون نتيجة', x: 'دواء وصفه الطبيب وغير موجود في الصيدلية (عدد مرات الوصف)' };
function docMapReq(snap) {
    const a = []; rxRaw = []; rxRs = [];
    snap.forEach(d => { const x = d.data(); if (x.kind === 'rs') { rxRs.push({ id: d.id, rid: x.rid || d.id.replace(/^rs_/, ''), name: x.doctor || x.name || '', ts: Date.parse(x.lastAt) || 0, issued: !!x.issued, claimed: !!x.claimed }); return; } if (x.kind === 'r') { rxRaw.push({ id: d.id, did: x.did || '', arch: !!x.arch, rid: x.rid || d.id.replace(/^rx_/, ''), num: x.num || '', doctor: x.doctor || '', patient: x.patient || '', phone: x.phone || '', clinic: x.clinic || null, dx: x.dx || '', note: x.note || '', items: x.items || [], st: x.st || 'new', silent: !!x.silent, is: x.is || {}, msgs: x.msgs || [], ts: Date.parse(x.lastAt) || 0 }); return; } a.push({ id: d.id, name: x.name || '', note: x.note || '', qty: x.qty || 0, kind: x.kind, count: x.count || 1, at: x.lastAt || '' }); });
    return a.sort((p, q) => String(q.at).localeCompare(String(p.at)));
}
function docSeen() { try { return localStorage.getItem(DOC_SEEN) || ''; } catch (e) { return ''; } }
function docBadges() {
    const s = docSeen(), n = docReqList.filter(r => String(r.at) > s).length;
    document.querySelectorAll('.doc-badge').forEach(e => { e.textContent = n; e.style.display = n ? 'flex' : 'none'; });
}
function docMarkSeen() {
    const m = docReqList.reduce((a, r) => String(r.at) > a ? String(r.at) : a, '');
    if (m) { try { localStorage.setItem(DOC_SEEN, m); } catch (e) { /* تجاهل */ } }
    docBadges();
}
function docStartWatch() {
    if (docReqUnsub || typeof IS_ADMIN_PAGE === 'undefined' || !IS_ADMIN_PAGE || userRole !== 'owner' || !(typeof cloudReady === 'function' && cloudReady())) return;
    try {
        docReqUnsub = db.collection('pharmacy_search_misses').where('dr', '==', 1).onSnapshot(snap => {
            docReqList = docMapReq(snap); docBadges(); if (typeof rxChanged === 'function') rxChanged();
            const v = document.getElementById('alertsView'); if (v && v.classList.contains('active')) docRenderAlertBox(false);
            if (document.querySelector('.docReq')) docRenderReq();
        }, () => { docReqUnsub = null; });
    } catch (e) { docReqUnsub = null; }
}
function docRenderAlertBox(markSeen) { docRenderAlertBox0(markSeen); try { alUpdateTabs(); } catch (e) { /* تجاهل */ } }
function docRenderAlertBox0(markSeen) {
    const box = document.getElementById('docAlertBox'); if (!box) return;
    if (!docReqList.length) { box.innerHTML = typeof rxAlertRow === 'function' ? rxAlertRow() : ''; return; }
    const s = docSeen(), nNew = docReqList.filter(r => String(r.at) > s).length;
    box.innerHTML = (typeof rxAlertRow === 'function' ? rxAlertRow() : '') + `<div class="da-card"><div class="da-head">🩺 تنبيهات الأطباء${nNew ? ` <em>${fmtNum(nNew)} جديد</em>` : ''}</div>`
        + docReqList.slice(0, 15).map(r => `<div class="da-row ${String(r.at) > s ? 'new' : ''}"><div><b dir="auto">${docEsc(r.name)}</b><small>${DOC_KIND[r.kind] || 'طلب'}${r.qty ? ' · الكمية: <b>' + fmtNum(r.qty) + '</b>' : ''}${r.note ? ' — ' + docEsc(r.note) : ''}${r.at ? ' · <bdi>' + docEsc(String(r.at).slice(0, 10)) + '</bdi>' : ''}</small></div>${r.count > 1 ? `<span class="da-cnt">${fmtNum(r.count)}×</span>` : ''}<button type="button" class="da-x" data-id="${docEsc(r.id)}" onclick="docReqDel(this.dataset.id)" aria-label="حذف">✕</button></div>`).join('')
        + (docReqList.length > 15 ? `<div class="da-more">و ${fmtNum(docReqList.length - 15)} طلباً آخر في إعدادات صفحة الطبيب</div>` : '') + '</div>';
    if (markSeen) docMarkSeen();
}



// ---------- ركن الأطباء: شاشة واحدة تجمع كل ما يخص الأطباء ----------
function drEl() { return document.getElementById('drHub'); }
function drOpen() { if (typeof userRole !== "undefined" && userRole !== "owner") return;
    let el = drEl();
    if (!el) { el = document.createElement('div'); el.id = 'drHub'; el.className = 'tax-rv'; document.body.appendChild(el); }
    const ic = d => `<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
    const btn = (cls, on, i, t, sm) => `<button type="button" class="dr-btn ${cls}" onclick="${on}">${ic(i)}<span><b>${t}</b><small>${sm}</small></span></button>`;
    el.innerHTML = `<div class="tr-head"><b>🩺 ركن الأطباء</b></div>
    <div class="dh-body dr-body">
        ${btn('b1', 'dpOpen()', '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3M21 14v.01M14 21h.01M17 21h4v-4"/>', 'صفحات الأطباء', 'صفحة خاصة لكل طبيب برابط ورمز QR ومواد يحددها المالك')}
    </div>`;
    document.body.classList.add('doc-open'); el.style.display = 'flex';
    try { rxBadges(); } catch (e) { /* تجاهل */ }
}
function drClose() { const el = drEl(); if (el) el.style.display = 'none'; docSyncOpen(); }

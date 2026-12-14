// =====================================================================
// صفحات الأطباء المتعددة: شاشات المالك (القسم 4 من docs/DOCTOR-PAGES.md).
// تعتمد على طبقة البيانات window.docPg (docpages.js) ولا تكتب في Firestore بنفسها.
// الشاشات تُرسم داخل العنصر docHub نفسه (كما يفعل docpage.js) ليعمل زر الرجوع في الجهاز بلا تعديل data.js:
// docClose() يستدعي dpBack() عندما تكون هذه الشاشات هي الظاهرة.
// =====================================================================
const DP_TPL_KEY = 'diwanDocShareTpl';
const DP_TPL_DEFAULT = 'السلام عليكم د. {الطبيب}،\nهذه صفحتك الخاصة في صيدلية الديوان لمتابعة توفر الأدوية.\n{الرابط}';
const DP_IC = {
    copy: '<rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
    share: '<circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><path d="m8.59 13.51 6.83 3.98M15.41 6.51l-6.82 3.98"/>',
    qr: '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3M21 14v.01M14 21h.01M17 21h4v-4"/>',
    trash: '<path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    next: '<path d="m15 18-6-6 6-6"/>',
    back: '<path d="m9 18 6-6-6-6"/>',
    refresh: '<path d="M3 12a9 9 0 0 1 15-6.7L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-15 6.7L3 16"/><path d="M8 16H3v5"/>',
    filter: '<path d="M3 6h18M7 12h10M10 18h4"/>',
    check: '<path d="M20 6 9 17l-5-5"/>',
    eye: '<path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8S1 12 1 12z"/><circle cx="12" cy="12" r="3"/>',
    swap: '<path d="M16 3l4 4-4 4"/><path d="M20 7H4"/><path d="M8 21l-4-4 4-4"/><path d="M4 17h16"/>',
    send: '<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4z"/>'
};
const dpSvg = (k, n) => `<svg viewBox="0 0 24 24" width="${n || 20}" height="${n || 20}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${DP_IC[k]}</svg>`;
const dpE = s => escapeHtml(String(s == null ? '' : s));
const dp = { active: false, cur: null, tab: 'items', q: '', fil: 'all', menu: false, shown: 60, sel: { d: new Set(), c: new Set() }, tree: null, set: new Set(), keep: new Set(), saveT: null, saving: null, dirty: false, misses: null, missErr: false, busy: false, cleaned: false, deferred: false, wait: new Set(), err: {} };
const dpPg = () => window.docPg || null;
const dpEl = () => document.getElementById('docHub');
const dpToast = (t, icon, ms) => { try { Swal.fire({ icon: icon || 'success', title: t, toast: true, position: 'bottom', showConfirmButton: false, timer: ms || 1600 }); } catch (e) { /* تجاهل */ } };
const dpLocal = () => { try { return (dpPg() && dpPg().local()) || []; } catch (e) { return []; } };
const dpEntry = tok => dpLocal().find(x => x.tok === tok) || null;
const dpLink = tok => { try { return dpPg().link(tok); } catch (e) { return ''; } };

// ---------- حالة الشاشة والرجوع ----------
function dpActive() { const el = dpEl(); return dp.active && !!el && el.style.display === 'flex'; }
function dpReset() { if (dp.dirty) dpFlush(); dp.active = false; dp.cur = null; dp.misses = null; }
function dpClose() { dp.active = false; dp.cur = null; const el = dpEl(); if (el) el.style.display = 'none'; if (typeof docSyncOpen === 'function') docSyncOpen(); }
function dpBack() {
    if (dp.cur) { const tok = dp.cur; dpFlush(); dp.cur = null; dp.misses = null; dp.menu = false; dpRender(); dpPublishNow(tok); return; }
    dpClose();
}
// نشر ما بقي معلقاً (النقرات العادية تُحفظ محلياً وتُنشر بعد خمول) عند مغادرة شاشة الطبيب
async function dpPublishNow(tok) {
    const pg = dpPg(); if (!pg || typeof pg.flushAll !== 'function') return;
    let need = dp.deferred; try { if (!need && typeof pg.pending === 'function') need = !!pg.pending(tok); } catch (e) { need = dp.deferred; }
    if (!need) return;
    if (dp.saving) { try { await dp.saving; } catch (e) { /* تجاهل */ } }
    const h = Prog.start('نشر صفحة الطبيب', { text: 'نشر التغييرات...' });
    try { await pg.flushAll(); dp.deferred = false; delete dp.err[tok]; h.ok('تم نشر الصفحة'); }
    catch (e) { h.fail('تعذر نشر الصفحة', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    if (dp.active && !dp.cur) dpRender();
}
function dpOpen() {
    if (typeof userRole !== 'undefined' && userRole !== 'owner') return;
    let el = dpEl();
    if (!el) { el = document.createElement('div'); el.id = 'docHub'; el.className = 'tax-rv'; }
    document.body.appendChild(el);   // آخر العناصر في الصفحة: يظهر فوق ركن الأطباء ويُغلق أولاً بزر الرجوع
    dp.active = true; dp.cur = null; dp.misses = null;
    document.body.classList.add('doc-open'); el.style.display = 'flex';
    dpRender();
    dpRefresh();
    if (!dp.cleaned && dpPg() && typeof dpPg().cleanupMisses === 'function') { dp.cleaned = true; try { Promise.resolve(dpPg().cleanupMisses()).catch(() => {}); } catch (e) { /* تجاهل */ } }
}
async function dpRefresh(force) {
    const pg = dpPg(); if (!pg || dp.busy) return;
    dp.busy = true;
    const h = Prog.start('تحديث صفحات الأطباء', { text: 'قراءة الصفحات من السحابة...' });
    try { await (force === true ? pg.refresh({ force: true }) : pg.refresh()); h.ok('تم تحديث القائمة'); }
    catch (e) { h.fail('تعذر تحديث القائمة', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    dp.busy = false;
    if (dp.active && !dp.cur) dpRender();
}
function dpOnProducts() { if (dpActive() && dp.cur && dp.tab === 'items') dpRenderList(); if (dpActive() && dp.cur && dp.tab === 'out') dpRenderOut(); }
function dpRender() {
    const el = dpEl(); if (!el) return;
    if (!dpPg()) { el.innerHTML = dpHead('صفحات الأطباء', false) + '<div class="dh-body dp-body"><div class="dp-empty">خدمة صفحات الأطباء غير متاحة في هذه النسخة.</div></div>'; return; }
    if (dp.cur) dpRenderEdit(el); else dpRenderHome(el);
}
function dpHead(title) {
    return `<div class="tr-head"><b class="dp-ttl">${dpE(title)}</b><button type="button" class="tr-x" onclick="dpBack()" aria-label="رجوع">${dpSvg('back')}</button></div>`;
}

// ---------- قائمة الأطباء ----------
function dpRenderHome(el) {
    const list = dpLocal();
    const rows = list.map(d => {
        const n = Number(d.count) || 0, mn = Number(d.missesNew) || 0, tk = dpE(d.tok), er = dp.err[d.tok], wt = dpWaiting(d.tok);
        return `<div class="dp-row ${d.off ? 'off' : ''}" data-tok="${tk}">
            <button type="button" class="dp-main" onclick="dpEdit(this.closest('[data-tok]').dataset.tok)"><b dir="auto">${dpE(d.name || 'بلا اسم')}</b><small dir="auto">${fmtNum(n)} مادة${d.off ? ' · موقوفة مؤقتاً' : ''}</small></button>
            ${er ? `<span class="dp-bad" title="${dpE(dpErrText(er))}" aria-label="خطأ في النشر">خطأ</span>` : ''}
            ${mn ? `<span class="dp-miss" title="بحث فاشل جديد" aria-label="بحث فاشل جديد">${fmtNum(mn)}</span>` : ''}
            <button type="button" class="dp-ib" onclick="dpCopy(this.closest('[data-tok]').dataset.tok)" aria-label="نسخ الرابط" title="نسخ الرابط">${dpSvg('copy')}</button>
            <button type="button" class="dp-ib" onclick="dpPreview(this.closest('[data-tok]').dataset.tok)" aria-label="معاينة صفحة الطبيب" title="معاينة صفحة الطبيب">${dpSvg('eye')}</button>
            <button type="button" class="dp-ib" onclick="dpShare(this.closest('[data-tok]').dataset.tok)" aria-label="مشاركة الرابط" title="${wt ? 'المشاركة بعد عودة الاتصال' : 'مشاركة الرابط'}" ${wt ? 'disabled' : ''}>${dpSvg('share')}</button>
            <button type="button" class="dp-ib dp-go" onclick="dpEdit(this.closest('[data-tok]').dataset.tok)" aria-label="تعديل" title="تعديل">${dpSvg('next')}</button>
        </div>`;
    }).join('');
    el.innerHTML = dpHead('صفحات الأطباء') + `<div class="dh-body dp-body">
        <div class="dp-bar"><button type="button" class="dp-btn main" onclick="dpAdd()">${dpSvg('plus')}<span>إضافة طبيب</span></button><button type="button" class="dp-btn dp-sq" onclick="dpRefresh(true)" aria-label="تحديث القائمة" title="تحديث القائمة">${dpSvg('refresh')}</button></div>
        ${rows || '<div class="dp-empty">لا توجد صفحات أطباء بعد. اضغط «إضافة طبيب» لإنشاء صفحة خاصة بكل طبيب.</div>'}
    </div>`;
}
async function dpAdd() {
    const pg = dpPg(); if (!pg) return;
    const r = await Swal.fire({ title: 'إضافة طبيب', input: 'text', inputLabel: 'اسم الطبيب', inputAttributes: { maxlength: 60, autocomplete: 'off' }, showCancelButton: true, confirmButtonText: 'إضافة', cancelButtonText: 'إلغاء', reverseButtons: true,
        inputValidator: v => (String(v || '').trim() ? undefined : 'اكتب اسم الطبيب أولاً') });
    if (!r.isConfirmed) return;
    const name = String(r.value || '').trim(); if (!name) return;
    const h = Prog.start('إنشاء صفحة الطبيب', { text: 'حفظ الصفحة...' });
    try {
        const tok = await pg.create(name); h.ok('تم إنشاء الصفحة');
        if (tok && dpWaiting(tok, true)) { dp.wait.add(tok); dpToast('ستعمل الصفحة عند عودة الاتصال', 'info', 3500); }
        if (dp.active && tok) dpEdit(tok); else if (dp.active) dpRender();
    }
    catch (e) { h.fail('تعذر إنشاء الصفحة', 'تحقق من الاتصال وحاول مرة أخرى.'); }
}

// الصفحة «غير جاهزة» ما دام الجهاز بلا اتصال أو فيها نشر معلق: لا يُعرض خيار المشاركة كأنه جاهز
function dpWaiting(tok, fresh) {
    if (!fresh && !dp.wait.has(tok)) return false;
    let w = typeof navigator !== 'undefined' && navigator.onLine === false;
    try { if (!w && dpPg() && typeof dpPg().pending === 'function') w = !!dpPg().pending(tok); } catch (e) { /* تجاهل */ }
    if (!w) dp.wait.delete(tok);
    return w;
}
window.addEventListener('online', () => { if (dp.active && (dp.wait.size)) { [...dp.wait].forEach(t => dpWaiting(t)); if (dp.active) dpRender(); } });

// ---------- أخطاء النشر الخلفي ----------
function dpErrText(code) {
    const m = { 'permission-denied': 'قواعد الأمان R4 غير منشورة في Firebase؛ انشرها ثم أعد المحاولة.', 'offline': 'لا يوجد اتصال بالإنترنت، وسيُعاد النشر عند عودته.', 'unavailable': 'لا يوجد اتصال بالإنترنت، وسيُعاد النشر عند عودته.', 'too-large': 'حجم الصفحة كبير جداً؛ قلّل عدد المواد المرفوعة.', 'resource-exhausted': 'بلغ التطبيق حد الكتابة اليومي في السحابة.', 'timeout': 'الاتصال بالسحابة بطيء، وستُعاد المحاولة تلقائياً.', 'deadline-exceeded': 'الاتصال بالسحابة بطيء، وستُعاد المحاولة تلقائياً.' };
    return m[code] || ('حدث خطأ غير متوقع (' + code + ').');
}
const dpErrSeen = {};
window.addEventListener('docpg-error', ev => {
    const d = (ev && ev.detail) || {}, code = String(d.code || 'error'), tok = String(d.tok || '');
    if (tok) dp.err[tok] = code;
    // أعطال الاتصال العابرة (مهلة/بطء/انقطاع) تُعاد تلقائياً: تنبيه واحد كل 15 دقيقة لكل نوع بدل تكراره مع كل محاولة؛ وحالتها تبقى ظاهرة في بطاقة الطبيب
    const transient = code === 'timeout' || code === 'deadline-exceeded' || code === 'unavailable' || code === 'offline';
    const k = transient ? 'T|' + code : tok + '|' + code, now = Date.now();
    if (!dpErrSeen[k] || now - dpErrSeen[k] > (transient ? 15 * 60000 : 60000)) {
        dpErrSeen[k] = now;
        const nm = (dpEntry(tok) || {}).name;
        dpToast((transient ? 'تأخر نشر صفحة الطبيب' : 'تعذر نشر صفحة الطبيب') + (nm ? ' «' + dpE(nm) + '»' : '') + ': ' + dpErrText(code), transient ? 'warning' : 'error', 5000);
    }
    if (dpActive() && !dp.cur) dpRender();
});

// ---------- مشاركة الرابط ----------
function dpTpl() { try { const v = localStorage.getItem(DP_TPL_KEY); if (v != null && String(v).trim()) return v; } catch (e) { /* تجاهل */ } return DP_TPL_DEFAULT; }
function dpMsg(tok) {
    const d = dpEntry(tok) || {}, link = dpLink(tok), name = String(d.name || '').replace(/^\s*(?:د\.\s*|(?:د|دكتور|الدكتور)\s+)/, '').trim();
    const t = dpTpl(), body = t.split('{الطبيب}').join(name).split('{الرابط}').join(link);
    return t.indexOf('{الرابط}') >= 0 ? body : body.replace(/\s+$/, '') + '\n' + link;   // الرابط يُضاف دائماً حتى لو حُذف من القالب
}
function dpShare(tok) {
    const url = 'https://wa.me/?text=' + encodeURIComponent(dpMsg(tok));
    let w = null; try { w = window.open(url, '_blank'); } catch (e) { /* تجاهل */ }
    if (w) { try { w.opener = null; } catch (e) { /* تجاهل */ } } else { try { location.href = url; } catch (e) { /* تجاهل */ } }
}
async function dpShareSys(tok) {
    if (!navigator.share) return;
    try { await navigator.share({ text: dpMsg(tok) }); } catch (e) { /* أُلغيت المشاركة */ }
}
function dpPreview(tok) { const u = dpLink(tok); if (!u) return; try { window.open(u, '_blank', 'noopener'); } catch (e) { location.href = u; } }
async function dpCopy(tok) {
    const link = dpLink(tok); if (!link) return;
    let ok = false;
    try { await navigator.clipboard.writeText(link); ok = true; } catch (e) { /* نجرّب البديل */ }
    if (!ok) { try { const t = document.createElement('textarea'); t.className = 'dp-clip'; t.value = link; document.body.appendChild(t); t.select(); ok = document.execCommand('copy'); t.remove(); } catch (e) { ok = false; } }
    dpToast(ok ? 'تم نسخ الرابط' : 'تعذر نسخ الرابط', ok ? 'success' : 'error');
}
function dpQr(tok) {
    const link = dpLink(tok), d = dpEntry(tok) || {};
    if (!link || typeof qrSvg !== 'function') { dpToast('تعذر إنشاء الرمز', 'error'); return; }
    Swal.fire({ title: dpE(d.name || 'رمز QR'), html: `<div class="dp-qr">${qrSvg(link, { label: 'رمز QR لصفحة الطبيب' })}<small class="dp-tail"><bdi dir="ltr">${dpE(link)}</bdi></small></div>`, confirmButtonText: 'إغلاق' });
}
function dpTplInput(v) { try { localStorage.setItem(DP_TPL_KEY, v); } catch (e) { /* تجاهل */ } }
async function dpTplReset() {
    if (!(await askSure('استعادة النص الافتراضي؟', 'سيُستبدل نص الرسالة الحالي بالنص الافتراضي.', 'استعادة'))) return;
    try { localStorage.removeItem(DP_TPL_KEY); } catch (e) { /* تجاهل */ }
    const t = document.getElementById('dpTpl'); if (t) t.value = DP_TPL_DEFAULT;
    dpToast('تمت استعادة النص الافتراضي');
}

// ---------- تعديل الطبيب ----------
function dpEdit(tok) {
    dp.cur = tok; dp.tab = 'items'; dp.q = ''; dp.fil = 'all'; dp.menu = false; dp.shown = 60; dp.keep.clear(); dp.sel.d.clear(); dp.sel.c.clear(); dp.misses = null; dp.missErr = false;
    try { dp.set = new Set((dpPg().items(tok) || []).map(String)); } catch (e) { dp.set = new Set(); }
    dpRender();
}
function dpTab(t) {
    if (dp.tab === t) return;
    dpFlush(); dp.tab = t; dp.menu = false; dpRender();
    if (t === 'miss') dpLoadMisses(false);
}
function dpRenderEdit(el) {
    const d = dpEntry(dp.cur);
    if (!d) { dp.cur = null; dpRenderHome(el); return; }
    const tabs = [['items', 'المواد'], ['out', 'غير المتوفرة'], ['set', 'الإعدادات'], ['miss', 'البحث الفاشل']], nOut = dpOutRows().length;
    const top = `<div class="dp-tabs" role="tablist">${tabs.map(([k, t]) => `<button type="button" role="tab" aria-selected="${dp.tab === k}" class="${dp.tab === k ? 'on' : ''}" onclick="dpTab('${k}')"><span>${t}</span>${k === 'out' && nOut ? `<span class="dp-cnt">${fmtNum(nOut)}</span>` : ''}</button>`).join('')}</div>`;
    let fixed = top, body = '';
    if (dp.tab === 'items') {
        fixed += `<div class="dc-bar"><input id="dpQ" type="search" placeholder="ابحث باسم المادة أو المادة الفعالة" autocomplete="off" value="${dpE(dp.q)}" oninput="dpSearch(this.value)">
            <button type="button" class="dc-fbtn ${tfCount(dp.sel) ? 'on' : ''}" onclick="dpToggleMenu()" aria-label="فلتر">${dpSvg('filter')}</button></div><div id="dpMenu"></div>`;
        body = '<div id="dpList" class="dp-scroll"></div>';
    } else if (dp.tab === 'out') body = '<div id="dpOut" class="dp-scroll"></div>';
    else if (dp.tab === 'set') body = `<div class="dp-scroll">${dpSetHtml(d)}</div>`;
    else body = `<div id="dpMiss" class="dp-scroll">${dpMissHtml()}</div>`;
    el.innerHTML = dpHead(d.name || 'صفحة طبيب') + `<div class="dh-body dp-body dp-fx"><div class="dp-fixed">${fixed}</div>${body}</div>`;
    if (dp.tab === 'items') { dpRenderMenu(); dpRenderList(); }
    if (dp.tab === 'out') dpRenderOut();
}

// ----- تبويب غير المتوفرة: التصنيف بضغطة (المذخر / الصيدلية) والبديل -----
// التوفر نفسه تلقائي من المخزن؛ هنا يحدد المالك فقط سبب النفاد والبديل، وينطبق ذلك على كل صفحات الأطباء.
const dpIsOut = p => !!p && !(typeof setupSkip === 'function' && setupSkip(p)) && !isInStock(p);
function dpOutRows() { return products.filter(p => dp.set.has(String(p.id)) && dpIsOut(p)); }
const dpAv = id => (typeof docAvOf === 'function' ? docAvOf(id) : {});
// البدائل الفعلية: تحديد المالك إن وُجد وإلا بقية مجموعة الربط في بطاقة المادة
function dpSubsEff(id) { const a = dpAv(id); return Array.isArray(a.so) ? a.so.map(String) : (typeof docSubsAuto === 'function' ? docSubsAuto(id) : []); }
function dpSubState(x) { const p = products.find(q => String(q.id) === String(x)); if (!p) return { n: 'مادة محذوفة', ok: false, why: 'محذوفة' }; if (!isInStock(p)) return { n: p.name, ok: false, why: 'غير متوفرة' }; if (!dp.set.has(String(p.id))) return { n: p.name, ok: false, why: 'غير مرفوعة للطبيب' }; return { n: p.name, ok: true, why: '' }; }
function dpOutRowHtml(p) {
    const id = String(p.id), a = dpAv(id), m = a.m === 1 ? 1 : a.m === 0 ? 0 : -1, subs = dpSubsEff(id), names = subs.map(x => dpSubState(x).n);
    const pill = m === 1 ? ['dp-pill bad', 'غير متوفرة في المذخر'] : m === 0 ? ['dp-pill', 'غير متوفرة في الصيدلية'] : ['dp-pill wait', 'بانتظار التصنيف'];
    const subTxt = names.length ? names.join(' · ') : 'لا بديل';
    return `<div class="dp-out" data-pid="${dpE(id)}">
        <div class="dp-outh"><b class="dp-outn" dir="ltr"><bdi>${dpE(p.name)}</bdi></b><span class="${pill[0]}">${pill[1]}</span></div>
        <div class="dp-seg" role="group" aria-label="سبب عدم التوفر">
            <button type="button" class="${m === 1 ? 'on' : ''}" aria-pressed="${m === 1}" onclick="dpOutSet(this,1)">المذخر</button>
            <button type="button" class="${m === 0 ? 'on' : ''}" aria-pressed="${m === 0}" onclick="dpOutSet(this,0)">الصيدلية</button></div>
        <button type="button" class="dp-subbtn" onclick="dpSubSheet(this.closest('[data-pid]').dataset.pid)" aria-label="تعديل البدائل">${dpSvg('swap', 18)}<span class="dp-subtx">${dpE(subTxt)}</span>${Array.isArray(a.so) ? '' : '<span class="dp-pill auto">تلقائي</span>'}</button></div>`;
}
function dpRenderOut() {
    const box = document.getElementById('dpOut'); if (!box) return;
    const rows = dpOutRows().sort((a, b) => String(a.name).localeCompare(String(b.name), 'en'));
    const wait = rows.filter(p => dpAv(p.id).m == null).length;
    if (!dp.set.size) { box.innerHTML = '<div class="dp-empty">لا توجد مواد مرفوعة لهذا الطبيب بعد.</div>'; return; }
    if (!rows.length) { box.innerHTML = '<div class="dp-empty">جميع مواد الصفحة متوفرة.</div>'; return; }
    box.innerHTML = `<div class="dp-count">غير متوفرة <b>${fmtNum(rows.length)}</b> · بانتظار التصنيف ${fmtNum(wait)}</div><div class="dp-hint">التصنيف ينطبق على كل صفحات الأطباء، ويزول تلقائياً عند عودة المخزون.</div>` + rows.map(dpOutRowHtml).join('');
}
async function dpOutSet(btn, v) {
    const pid = btn.closest('[data-pid]').dataset.pid, cur = dpAv(pid).m;
    const h = Prog.start('حفظ سبب عدم التوفر', { text: 'حفظ التصنيف...' });
    try { await docAvSet(pid, { m: cur === v ? null : v }); h.ok('تم الحفظ'); } catch (e) { h.fail('تعذر الحفظ', 'حاول مرة أخرى.'); }
    dpRenderOut();
}
async function dpSubSheet(pid) {
    const p = products.find(q => String(q.id) === String(pid)); if (!p) return;
    const subs = dpSubsEff(pid), auto = !Array.isArray(dpAv(pid).so);
    const rows = subs.map(x => { const s = dpSubState(x); return `<div class="dp-subrow"><span class="dp-subn" dir="ltr"><bdi>${dpE(s.n)}</bdi></span>${s.ok ? '' : `<span class="dp-pill wait">${dpE(s.why)}</span>`}<button type="button" class="dp-ib" data-del="${dpE(x)}" aria-label="إزالة البديل">${dpSvg('trash', 18)}</button></div>`; }).join('') || '<div class="dp-empty">لا توجد بدائل.</div>';
    const r = await Swal.fire({
        title: 'بدائل المادة', html: `<div class="dp-subhead" dir="ltr"><bdi>${dpE(p.name)}</bdi></div><div class="dp-sublist">${rows}</div><div class="dp-hint">${auto ? 'البدائل مأخوذة تلقائياً من بطاقة المادة.' : 'البدائل محددة يدوياً لهذه المادة.'} تظهر للطبيب المتوفرة منها والمرفوعة في صفحته فقط.</div>`,
        showCancelButton: true, showDenyButton: !auto, confirmButtonText: 'إضافة بديل', denyButtonText: 'استعادة التلقائي', cancelButtonText: 'إغلاق',
        didOpen: () => { const l = Swal.getHtmlContainer(); l.addEventListener('click', e => { const b = e.target.closest('[data-del]'); if (!b) return; Swal.close(); dpSubDel(pid, b.dataset.del); }); }
    });
    if (r.isConfirmed) { const id = await lkPick('اختيار البديل'); if (id != null) { const cur = dpSubsEff(pid); if (!cur.includes(String(id)) && String(id) !== String(pid)) { if (cur.length >= 3) { dpToast('الحد الأقصى ثلاثة بدائل', 'info'); } else { await docAvSet(pid, { so: [...cur, String(id)] }); } } dpRenderOut(); dpSubSheet(pid); } }
    else if (r.isDenied) { if (await askSure('استعادة البدائل التلقائية؟', p.name, 'استعادة')) { await docAvSet(pid, { so: null }); } dpRenderOut(); dpSubSheet(pid); }
}
async function dpSubDel(pid, x) {
    const s = dpSubState(x);
    if (await askSure('إزالة البديل؟', s.n, 'إزالة')) { await docAvSet(pid, { so: dpSubsEff(pid).filter(y => y !== String(x)) }); }
    dpRenderOut(); dpSubSheet(pid);
}

// ----- تبويب المواد -----
const dpNorm = s => String(s || '').toLowerCase();
function dpFiltered() {
    const q = dpNorm(dp.q.trim());
    return products.filter(p => {
        const id = String(p.id), on = dp.set.has(id);
        if (p.counted !== true && !on) return false;   // المجرودة فقط (والمختارة سابقاً تبقى ظاهرة ليمكن إلغاؤها)
        if (q && !(dpNorm(p.name).includes(q) || dpNorm(p.activeIngredient).includes(q))) return false;
        if ((dp.sel.d.size || dp.sel.c.size) && !tfMatch(dp.sel, deptsOf(p), catsOf(p))) return false;
        if (dp.fil === 'sel') return on || dp.keep.has(id);
        if (dp.fil === 'unsel') return !on || dp.keep.has(id);
        return true;
    });
}
function dpRenderList() {
    const box = document.getElementById('dpList'); if (!box) return;
    const all = dpFiltered(), shown = all.slice(0, dp.shown), selN = dp.set.size, pool = products.filter(p => p.counted === true || dp.set.has(String(p.id))).length;
    const rows = shown.map(p => {
        const id = String(p.id), on = dp.set.has(id), sub = [p.brand && String(p.brand).trim().toUpperCase() !== 'GENERIC' ? String(p.brand).trim() : '', p.activeIngredient || ''].filter(Boolean).join(' · ');
        return `<div class="dp-row ${on ? 'on' : ''}"><button type="button" class="sel-ck ${on ? 'on' : ''}" role="checkbox" aria-checked="${on}" data-id="${dpE(id)}" onclick="dpToggle(this.dataset.id)" aria-label="تحديد المادة">${on ? dpSvg('check', 18) : ''}</button>
            <div class="dp-main dp-plain"><b dir="auto">${dpE(p.name)}</b>${sub ? `<small dir="auto">${dpE(sub)}</small>` : ''}</div></div>`;
    }).join('');
    const opt = (v, t) => `<option value="${v}" ${dp.fil === v ? 'selected' : ''}>${t}</option>`;
    const sc = box.scrollTop;
    box.innerHTML = `<div class="dp-stick"><div class="dp-count">مرفوعة لهذا الطبيب <b>${fmtNum(selN)}</b> من ${fmtNum(pool)} مادة مجرودة${all.length !== pool ? ' · نتائج الفلتر ' + fmtNum(all.length) : ''}</div>
        <select id="dpBulk" class="dp-field" onchange="dpBulk(this)" aria-label="عرض وإجراءات">
            <optgroup label="العرض">${opt('all', 'كل المواد')}${opt('sel', 'المرفوعة فقط')}${opt('unsel', 'غير المرفوعة فقط')}</optgroup>
            <optgroup label="إجراءات"><option value="!selall">رفع كل نتائج البحث والفلتر</option><option value="!clear">إلغاء كل المواد المرفوعة</option></optgroup>
        </select></div>
        ${rows || '<div class="dp-empty">لا توجد مواد مطابقة.</div>'}
        ${all.length > shown.length ? `<button type="button" class="dp-btn" onclick="dpMore()">عرض المزيد (${fmtNum(all.length - shown.length)})</button>` : ''}`;
    box.scrollTop = sc;
}
function dpMore() { dp.shown += 80; dpRenderList(); }
let dpSearchT = null;
function dpSearch(v) { dp.q = v; clearTimeout(dpSearchT); dpSearchT = setTimeout(() => { dp.shown = 60; dpRenderList(); }, 180); }
function dpFbtn() {
    const b = document.querySelector('#docHub .dc-fbtn'); if (!b) return; const n = tfCount(dp.sel);
    b.classList.toggle('on', n > 0); let i = b.querySelector('.fb-n'); if (!i) { i = document.createElement('i'); i.className = 'fb-n'; b.appendChild(i); } i.textContent = n; i.style.display = n ? '' : 'none';
}
function dpToggleMenu() { dp.menu = !dp.menu; dpRenderMenu(); }
function dpRenderMenu() {
    const m = document.getElementById('dpMenu'); if (!m) return;
    dpFbtn();
    if (!dp.menu) { m.innerHTML = ''; return; }
    m.innerHTML = '<div class="dc-drop"><div id="dpTree"></div></div>';
    dp.tree = dp.tree || { open: new Set(), q: '' };
    Object.assign(dp.tree, { tree: tfAdminTree(), sel: dp.sel, count: tfAdminCounter(products), onChange() { dp.shown = 60; dpRenderList(); dpFbtn(); }, onDone() { dp.menu = false; dpRenderMenu(); } });
    tfMount(document.getElementById('dpTree'), dp.tree);
}
function dpToggle(id) {
    id = String(id); dp.keep.add(id);
    if (dp.set.has(id)) dp.set.delete(id); else dp.set.add(id);
    dpSaveSoon(); dpRenderList();
}
function dpBulk(sel) {
    const v = sel.value;
    if (v === '!selall') { dpFiltered().forEach(p => dp.set.add(String(p.id))); dp.dirty = true; dpFlush(true); }
    else if (v === '!clear') { dpClearAll(); }
    else { dp.fil = v; dp.keep.clear(); dp.shown = 60; }
    dpRenderList();
}
function dpSaveSoon() { dp.dirty = true; clearTimeout(dp.saveT); dp.saveT = setTimeout(() => dpFlush(), 700); }
// now=true: يُنشر فوراً (إجراءات جماعية)؛ وإلا يُحفظ محلياً وينشر طبقة البيانات بعد خمول 8 ثوانٍ
async function dpFlush(now) {
    clearTimeout(dp.saveT);
    if (!dp.dirty || !dp.cur || !dpPg()) return;
    const tok = dp.cur, ids = [...dp.set]; dp.dirty = false;
    if (dp.saving) { try { await dp.saving; } catch (e) { /* تجاهل */ } }
    const h = Prog.start('حفظ مواد الطبيب', { text: 'حفظ الاختيار...' });
    const run = (async () => {
        try { await (now === true ? dpPg().setItems(tok, ids) : dpPg().setItems(tok, ids, { defer: true })); if (now !== true) dp.deferred = true; else delete dp.err[tok]; h.ok('تم حفظ المواد'); }
        catch (e) { dp.dirty = true; h.fail('تعذر حفظ المواد', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    })();
    dp.saving = run; await run; if (dp.saving === run) dp.saving = null;
    if (dp.active && dp.cur === tok && dp.tab === 'items') { const c = document.querySelector('#docHub .dp-count b'); if (c) c.textContent = fmtNum(dp.set.size); }
}
async function dpClearAll() {
    const tok = dp.cur; if (!tok) return;
    if (!dp.set.size) { dpToast('لا توجد مواد مرفوعة', 'info'); return; }
    if (!(await askSure('إلغاء كل المواد المرفوعة؟', 'ستُزال كل المواد (' + fmtNum(dp.set.size) + ') من صفحة هذا الطبيب.', 'إلغاء المواد'))) return;
    clearTimeout(dp.saveT); dp.dirty = false;
    const h = Prog.start('إلغاء المواد المرفوعة', { text: 'تحديث صفحة الطبيب...' });
    try { await dpPg().clearItems(tok); dp.set.clear(); dp.keep.clear(); h.ok('تم إلغاء كل المواد'); }
    catch (e) { h.fail('تعذر إلغاء المواد', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    if (dp.active && dp.cur === tok && dp.tab === 'items') dpRenderList();
}

// ----- تبويب الإعدادات -----
function dpSw(label, sub, key, on) {
    return `<div class="qk-row"><div><b>${label}</b><small>${sub}</small></div><label class="setup-sw"><input type="checkbox" ${on ? 'checked' : ''} aria-label="${label}" onchange="dpCfgSw('${key}',this)"><i></i></label></div>`;
}
function dpSetHtml(d) {
    const c = d.cfg || {}, link = dpLink(d.tok), tk = dpE(d.tok), wt = dpWaiting(d.tok), dis = wt ? 'disabled' : '';
    return `<div class="dp-card"><label class="dp-lbl" for="dpName">اسم الطبيب</label>
            <input id="dpName" class="dp-field" type="text" maxlength="60" autocomplete="off" value="${dpE(d.name)}" onchange="dpSaveName(this)"></div>
        <div class="dp-card">
            ${dpSw('إظهار الأسعار', 'تظهر أسعار المواد في صفحة هذا الطبيب.', 'prices', !!c.prices)}
            ${dpSw('إظهار الأعداد', 'يظهر عدد العلب المتوفرة بدل كلمة «متوفر».', 'qty', !!c.qty)}
            ${dpSw('إيقاف الصفحة مؤقتاً', 'تظهر للطبيب عبارة «هذه الصفحة غير متاحة».', 'off', !!d.off)}
        </div>
        <div class="dp-card" data-tok="${tk}"><span class="dp-lbl">رابط الصفحة</span>
            <div class="dp-link" id="dpLink" title="${dpE(link)}"><bdi dir="ltr">${dpE(link)}</bdi></div>
            ${wt ? '<div class="dp-hint dp-wait">ستعمل الصفحة عند عودة الاتصال.</div>' : ''}
            <div class="dp-grid3">
                <button type="button" class="dp-btn dp-col" onclick="dpCopy(this.closest('[data-tok]').dataset.tok)">${dpSvg('copy')}<span>نسخ الرابط</span></button>
                <button type="button" class="dp-btn dp-col" ${dis} onclick="dpShare(this.closest('[data-tok]').dataset.tok)">${dpSvg('send')}<span>مشاركة</span></button>
                <button type="button" class="dp-btn dp-col" ${dis} onclick="dpQr(this.closest('[data-tok]').dataset.tok)">${dpSvg('qr')}<span>رمز QR</span></button>
            </div>
            ${navigator.share ? `<button type="button" class="dp-btn" ${dis} onclick="dpShareSys(this.closest('[data-tok]').dataset.tok)">${dpSvg('share')}<span>مشاركة عبر تطبيق آخر</span></button>` : ''}
            <label class="dp-lbl" for="dpTpl">نص الرسالة</label>
            <textarea id="dpTpl" class="dp-field dp-ta" rows="4" oninput="dpTplInput(this.value)" aria-describedby="dpTplHint">${dpE(dpTpl())}</textarea>
            <div class="dp-hint" id="dpTplHint">المتغيران المتاحان في النص: {الطبيب} و{الرابط}</div>
            <button type="button" class="dp-btn" onclick="dpTplReset()">استعادة الافتراضي</button>
        </div>
        <div class="dp-card"><button type="button" class="dp-btn bad" onclick="dpDelete()">${dpSvg('trash')}<span>حذف الصفحة</span></button></div>`;
}
async function dpSaveName(inp) {
    const tok = dp.cur, d = dpEntry(tok); if (!d) return;
    const v = String(inp.value || '').trim();
    if (!v) { inp.value = d.name || ''; dpToast('اكتب اسم الطبيب أولاً', 'warning'); return; }
    if (v === d.name) return;
    const h = Prog.start('حفظ اسم الطبيب', { text: 'حفظ الاسم...' });
    try { await dpPg().setCfg(tok, { name: v }); h.ok('تم حفظ الاسم'); const t = document.querySelector('#docHub .dp-ttl'); if (t) t.textContent = v; }
    catch (e) { inp.value = d.name || ''; h.fail('تعذر حفظ الاسم', 'تحقق من الاتصال وحاول مرة أخرى.'); }
}
async function dpCfgSw(key, inp) {
    const tok = dp.cur, v = !!inp.checked; if (!tok) return;
    if (key === 'off' && v && !(await askSure('إيقاف الصفحة مؤقتاً؟', 'ستظهر للطبيب عبارة «هذه الصفحة غير متاحة» إلى أن تعيد تشغيلها.', 'إيقاف'))) { inp.checked = false; return; }
    const h = Prog.start('حفظ الإعدادات', { text: 'حفظ التغيير...' });
    try { await dpPg().setCfg(tok, { [key]: v }); h.ok('تم الحفظ'); }
    catch (e) { inp.checked = !v; h.fail('تعذر الحفظ', 'تحقق من الاتصال وحاول مرة أخرى.'); }
}
async function dpDelete() {
    const tok = dp.cur, d = dpEntry(tok); if (!d) return;
    const r = await Swal.fire({ icon: 'warning', title: 'حذف صفحة الطبيب؟', text: 'ستُحذف صفحة «' + (d.name || '') + '» ويتوقف رابطها عن العمل نهائياً.', input: 'checkbox', inputValue: 1, inputPlaceholder: 'حذف سجلات البحث الفاشل الخاصة بها أيضاً',
        showCancelButton: true, confirmButtonText: 'حذف', cancelButtonText: 'رجوع', reverseButtons: true });
    if (!r.isConfirmed) return;
    const withMisses = !!Number(r.value);
    const h = Prog.start('حذف صفحة الطبيب', { text: 'حذف الصفحة من السحابة...' });
    try { await dpPg().remove(tok, { withMisses }); h.ok('تم حذف الصفحة'); dp.dirty = false; clearTimeout(dp.saveT); dp.cur = null; dp.misses = null; if (dp.active) dpRender(); }
    catch (e) { h.fail('تعذر حذف الصفحة', 'تحقق من الاتصال وحاول مرة أخرى.'); }
}

// ----- تبويب البحث الفاشل -----
function dpDay(m) {
    if (m.day) return fmtDateDMY(m.day);
    let t = m.lastAt;
    if (t && typeof t.toMillis === 'function') t = t.toMillis();
    const d = typeof t === 'number' ? new Date(t) : (typeof t === 'string' ? new Date(t) : null);
    if (!d || isNaN(d)) return '';
    return fmtDateDMY(d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'));
}
function dpMissHtml() {
    const rf = `<button type="button" class="dp-btn dp-sq" onclick="dpLoadMisses(true)" aria-label="تحديث الكلمات" title="تحديث الكلمات">${dpSvg('refresh')}</button>`;
    if (dp.misses === null) return `<div class="dp-empty">${dp.missErr ? 'تعذر تحميل البحث الفاشل.' : 'جارٍ التحميل...'}</div>` + (dp.missErr ? `<div class="dp-bar">${rf}</div>` : '');
    if (!dp.misses.length) return `<div class="dp-empty">لا توجد عمليات بحث فاشلة لهذا الطبيب.</div><div class="dp-bar">${rf}</div>`;
    const rows = dp.misses.map((m, i) => `<div class="dp-row"><div class="dp-main dp-plain"><b dir="auto">${dpE(m.name)}</b><small>آخر مرة: <bdi>${dpE(dpDay(m))}</bdi></small></div>
        <span class="dp-cnt" title="عدد مرات البحث">${fmtNum(m.count)}</span>
        <button type="button" class="dp-ib" onclick="dpDelMiss(${i})" aria-label="حذف الكلمة" title="حذف الكلمة">${dpSvg('trash')}</button></div>`).join('');
    return `<div class="dp-bar"><div class="dp-count">كلمات بحث بلا نتيجة: <b>${fmtNum(dp.misses.length)}</b></div>${rf}<button type="button" class="dp-btn bad dp-wide" onclick="dpClearMiss()">${dpSvg('trash')}<span>مسح الكل</span></button></div>${rows}`;
}
function dpPaintMiss() { const b = document.getElementById('dpMiss'); if (b) b.innerHTML = dpMissHtml(); }
async function dpLoadMisses(force) {
    const tok = dp.cur; if (!tok) return;
    dp.misses = null; dp.missErr = false; dpPaintMiss();
    const h = Prog.start('تحميل البحث الفاشل', { text: 'قراءة الكلمات من السحابة...' });
    try {
        const l = await (force === true ? dpPg().loadMisses(tok, { force: true }) : dpPg().loadMisses(tok));
        if (dp.cur !== tok) { h.close(); return; }
        dp.misses = (l || []).slice().sort((a, b) => (b.count || 0) - (a.count || 0) || String(b.day || '').localeCompare(String(a.day || '')));
        h.ok('تم التحميل');
    } catch (e) { dp.misses = null; dp.missErr = true; h.fail('تعذر تحميل البحث الفاشل', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    if (dp.cur === tok && dp.tab === 'miss') dpPaintMiss();
}
async function dpDelMiss(i) {
    const tok = dp.cur, m = (dp.misses || [])[i]; if (!tok || !m) return; const key = m.key;
    if (!(await askSure('حذف هذه الكلمة؟', 'ستُحذف الكلمة «' + m.name + '» من سجل البحث الفاشل.', 'حذف'))) return;
    const h = Prog.start('حذف كلمة البحث', { text: 'حذف من السحابة...' });
    try { await dpPg().delMiss(tok, key); dp.misses = (dp.misses || []).filter(x => x.key !== key); h.ok('تم حذف الكلمة'); }
    catch (e) { h.fail('تعذر الحذف', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    if (dp.cur === tok && dp.tab === 'miss') dpPaintMiss();
}
async function dpClearMiss() {
    const tok = dp.cur; if (!tok || !(dp.misses || []).length) return;
    if (!(await askSure('مسح كل كلمات البحث الفاشل؟', 'ستُحذف ' + fmtNum(dp.misses.length) + ' كلمة نهائياً.', 'مسح الكل'))) return;
    const h = Prog.start('مسح البحث الفاشل', { text: 'حذف الكلمات من السحابة...' });
    try { await dpPg().clearMisses(tok); dp.misses = []; h.ok('تم مسح الكلمات'); }
    catch (e) { h.fail('تعذر المسح', 'تحقق من الاتصال وحاول مرة أخرى.'); }
    if (dp.cur === tok && dp.tab === 'miss') dpPaintMiss();
}
// حفظ ما بقي معلقاً عند إخفاء الصفحة (إغلاق التطبيق أو تبديله)
document.addEventListener('visibilitychange', () => { if (document.hidden && dp.dirty) dpFlush(); });

// =====================================================================
// واجهة الإعدادات: صفحة رئيسية ببطاقات + صفحات منفصلة لكل موضوع + بحث داخل الإعدادات + ملخص حالة لكل بطاقة.
// ما تغيّر محتوى الإعدادات القديمة، بس ترتّبه (تعرض صناديق كل صفحة وتخفي الباقي).
// =====================================================================
const SH_PAGES = [
    { id: 'invset', g: 'g1', ico: '🧾', t: 'الفواتير والبيع', boxes: ['invoice'], kw: 'فاتورة فواتير عنوان الصيدلية هاتف ختم توقيع سياسة الإرجاع شاشة البيع جرد عند أول بيع طباعة invoice print' },
    { id: 'inv', g: 'g1', ico: '📦', t: 'المخزون والتنبيهات', boxes: ['alerts'], kw: 'مخزون تنبيه تنبيهات نقص كمية قليلة صلاحية انتهاء مدة نفاذ تواريخ الوارد inventory alerts' },
    { id: 'price', g: 'g1', ico: '💰', t: 'التسعير', boxes: ['pricing'], kw: 'سعر تسعير نقابة كتاب صرف دولار دينار نسبة شرائح تقريب إعادة تسعير pricing' },
    { id: 'tax', g: 'g1', ico: '🗂️', t: 'الأقسام والتصنيف', boxes: ['depts', 'cats', 'forms'], quick: true, kw: 'قسم اقسام تصنيف تصنيفات فرعية اشكال الاشكال الدوائية مجموعة حجم الجزء اجزاء الإدخال السريع تعلم تلقائي ما تعلمه التطبيق forms categories departments' },
    { id: 'maint', g: 'g2', ico: '🧰', t: 'مركز تجهيز البيانات', act: 'shGoDataHub', boxes: [], kw: 'مركز تجهيز البيانات مواد فعالة مراجعة التصنيف مكررة ناقصة تعبئة الشركات قواعد تصنيف صيانة' },
    { id: 'exp', g: 'g2', ico: '📅', t: 'استيراد تواريخ الانتهاء', act: 'puExpBackfill', boxes: [], kw: 'استيراد تواريخ الانتهاء فواتير وارد مؤجلة مخزن' },
    { id: 'scanner', g: 'g2', ico: '🔎', t: 'فاحص المادة', boxes: [], scan: true, kw: 'فاحص المادة مسح باركود حد الخصم الخصم المحمي الكامل هامش الامان اكسباير حاسبة الخصم scanner discount' },
    { id: 'ai', g: 'g2', ico: '✨', t: 'الذكاء الصناعي', boxes: ['ai'], kw: 'ذكاء صناعي مسح عبوة gemini firebase groq openrouter مفتاح نموذج بحث بالاسم قراءة العبوة ocr' },
    { id: 'lan', g: 'g4', ico: '🔄', t: 'المزامنة عبر الحاسوب', boxes: ['lan'], kw: 'مزامنة عبر الحاسوب شبكة محلية واي فاي ربط الهاتف بالحاسوب سحابة بديلة lan sync' },
    { id: 'wa', g: 'g4', ico: '📲', t: 'المبيعات عبر واتساب', boxes: ['wa'], kw: 'واتساب وتساب مبيعات ملف مستخدم استيراد لقطة مخزون ربط جهاز بدون انترنت whatsapp' },
    { id: 'device', g: 'g5', ico: '📱', t: 'التثبيت والقفل والتذكيرات', boxes: ['install', 'device'], kw: 'تثبيت التطبيق بصمة قفل تذكير طباعة ورق طابعة اسماء الاطباء المحفوظة الجهاز install' },
    { id: 'desk', g: 'g5', ico: '💻', t: 'برنامج الحاسوب (الحاسبة)', boxes: ['desk'], kw: 'الحاسبة برنامج الحاسوب نسخة احتياطية قرص الاستقبال فقط مجلد' },
    { id: 'about', g: 'g5', ico: 'ℹ️', t: 'عن التطبيق', boxes: ['about'], kw: 'عن التطبيق نسخة اصدار إصدار رقم النسخة تحديث' },
    { id: 'users', g: 'g3', ico: '👥', t: 'المستخدمون والصلاحيات', act: 'openUsers', boxes: [], kw: 'مستخدم مستخدمين صلاحيات حساب بائع اضافة مستخدم users' },
    { id: 'sec', g: 'g3', ico: '🔐', t: 'الأمان والخصوصية', boxes: ['protect'], kw: 'مستخدم مستخدمين صلاحيات حساب بائع حماية بيانات المخزون فصل سعر الشراء كلفة اخفاء أمان خصوصية users permissions security' },
    { id: 'sys', g: 'g3', ico: '💾', t: 'النسخ الاحتياطي والاسترجاع', boxes: ['backup', 'restore'], kw: 'نسخ احتياطي استرجاع تصدير اكسل csv backup restore export' },
    { id: 'cloud', g: 'g3', ico: '☁️', t: 'النسخ السحابية', act: 'openCloudBackupsModal', boxes: [], kw: 'نسخ سحابية سحابة cloud backups' },
    { id: 'trash', g: 'g3', ico: '🗑️', t: 'سلة المحذوفات', act: 'openTrashModal', boxes: [], kw: 'سلة محذوفات حذف استرجاع المحذوف trash' },
];
// الرجوع الصحيح: النافذة التي تُفتح من الإعدادات (اختصار/أداة) تغلق الإعدادات مؤقتًا؛ عند الرجوع منها نعيد الإعدادات
// في الصفحة التي كنت فيها، لا أن نتركك في الرئيسية. kind: 'layer' نافذة (تُراقَب) أو 'view' شاشة (تُعاد بزر الرجوع).
let shRet = null;
function shLeave(kind) {
    const m = document.getElementById('catModal');
    if (!m || !m.style.display || m.style.display === 'none') { shRet = null; return; }   // لم نأتِ من الإعدادات (مثلاً من الرئيسية): لا نعيدك إليها
    shRet = { page: typeof shCur !== 'undefined' ? shCur : null, kind, seen: false, t: Date.now() };
    try { closeCategoryManager(); } catch (e) { /* تجاهل */ }
}
function shReturn(src) {
    const r = shRet; if (!r) return;
    const d = typeof window.__backDepth === 'function' ? window.__backDepth() : 0;
    if (d > 0) { r.seen = true; return; }
    if (!r.seen) { if (Date.now() - r.t > 60000) shRet = null; return; }
    if (r.kind === 'view' && src !== 'back') return;
    shRet = null;
    try { openCategoryManager(); if (r.page) shOpen(r.page); } catch (e) { /* تجاهل */ }
}
window.__shRetClear = () => { shRet = null; };
window.__shStale = () => { if (shRet && shRet.kind === 'view' && shRet.seen) shRet = null; };   // انتقلتَ لشاشة أخرى بنفسك بعد مغادرة الإعدادات: لا تُعاد الإعدادات لاحقاً
window.__shReturn = shReturn;
window.__shSnap = () => (shRet ? { page: shRet.page } : null);   // لمعرفة صفحة الإعدادات التي جئنا منها
setInterval(() => { if (shRet) shReturn(); }, 350);
function shGoDataHub() { dhOpen(); }
// «عن التطبيق»: أرقام النسخ (التطبيق، تطبيق الهاتف، برنامج الحاسوب)
async function shAboutFill() {
    const box = document.getElementById('aboutRows'); if (!box) return;
    const rows = [];
    let ver = '';
    try { const ks = await caches.keys(); const n = ks.map(k => (/^diwan-v(\d+)/.exec(k) || [])[1]).filter(Boolean).map(Number).sort((a, b) => b - a)[0]; if (n) ver = String(n); } catch (e) { /* تجاهل */ }
    if (!ver) { try { const t = await (await fetch('sw.js', { cache: 'no-store' })).text(); ver = (/diwan-v(\d+)/.exec(t) || [])[1] || ''; } catch (e) { /* تجاهل */ } }
    rows.push(['رقم نسخة التطبيق', ver ? ver : 'غير معروف']);
    const D = window.diwanDesktop, C = window.Capacitor;
    if (D && D.isDesktop) { let v = ''; try { v = D.version ? await D.version() : ''; } catch (e) { /* تجاهل */ } rows.push(['نسخة برنامج الحاسوب', v || 'غير معروفة']); }
    else if (C && C.isNativePlatform && C.isNativePlatform()) {
        let v = ''; try { const i = await C.Plugins.App.getInfo(); v = i.version + (i.build ? ' (' + i.build + ')' : ''); } catch (e) { /* تجاهل */ }
        rows.push(['نسخة تطبيق الهاتف', v || 'غير معروفة']);
    }
    rows.push(['بيئة التشغيل', D && D.isDesktop ? 'برنامج الحاسوب' : (C && C.isNativePlatform && C.isNativePlatform() ? 'تطبيق الهاتف' : 'المتصفح')]);
    box.innerHTML = rows.map(r => '<div class="qk-row"><div><b>' + r[0] + '</b></div><span dir="ltr" style="font-weight:700">' + r[1] + '</span></div>').join('');
}

// «الحالة والحدود» داخل «عن التطبيق»: كل الأرقام تُحسب من الجهاز فقط (بلا أي قراءة من السحابة)
async function shStatusFill() {
    const host = document.getElementById('aboutStatusBody'), det = document.getElementById('aboutStatus'); if (!host || !det || !det.open) return;
    const N = n => (typeof fmtNum === 'function' ? fmtNum(n) : String(n)), ok = f => { try { return f(); } catch (e) { return null; } }, mb = n => (n / 1048576).toFixed(1);
    const bar = (label, n, cap, note) => { const pc = Math.min(100, Math.round(n / Math.max(1, cap) * 100)); return '<div class="ss-use"><div class="ss-ut"><span>' + label + '</span><b>' + N(n) + ' من ' + N(cap) + '</b></div><div class="ss-bar"><i class="' + (pc >= 90 ? 'hi' : pc >= 70 ? 'mid' : '') + '" style="width:' + pc + '%"></i></div>' + (note ? '<small class="ss-bn">' + note + '</small>' : '') + '</div>'; };
    const row = (l, v) => '<div class="qk-row"><div><b>' + l + '</b></div><span style="font-weight:700">' + v + '</span></div>';
    const H = x => '<h5 class="ss-h">' + x + '</h5>';
    const u = ok(() => usageGet()) || { r: 0, w: 0 }, cr = ok(() => usageCap('r')) || 0, cw = ok(() => usageCap('w')) || 0;
    let h = H('حدود السحابة (Firebase)') + bar('القراءات اليوم (هذا الجهاز)', u.r, cr || 25000) + bar('الكتابات اليوم (هذا الجهاز)', u.w, cw || 3000)
        + bar('حصة المشروع للقراءات', u.r, 50000, 'حصة مجانية مشتركة بين الأجهزة، والمعروض استهلاك هذا الجهاز فقط') + bar('حصة المشروع للكتابات', u.w, 20000, 'حصة مجانية مشتركة بين الأجهزة، والمعروض استهلاك هذا الجهاز فقط');
    let d = null; try { if (window.BigStore) d = await BigStore.diag(); } catch (e) { /* تجاهل */ }
    h += H('مساحة الجهاز');
    if (d) { h += bar('مساحة التخزين (م.ب)', Math.round(d.usage / 1048576), Math.max(1, Math.round(d.quota / 1048576))) + bar('الذاكرة الصغيرة (حرف)', d.lsBytes, d.lsLimit, 'حدّها نحو 5 ملايين حرف'); }
    const pu = ok(() => puAll.length), sup = ok(() => puSuppliers.length), lg = ok(() => lgAll.length), cn = ok(() => cnLists.length), bl = ok(() => billAll.length), pr = ok(() => products.length), ms = ok(() => fmLocal().length);
    h += H('حجم البيانات مقابل حدود القراءة من السحابة');
    if (pu != null) h += bar('قوائم الوارد (مرجع 1000)', pu, 1000, 'تُقرأ الواردات كلها على صفحات؛ لا حد صارم');
    if (sup != null) h += bar('المذاخر', sup, 500, 'حد القراءة الكاملة 500');
    if (lg != null) h += bar('سجلات الدفتر', lg, 3000, 'حد القراءة الكاملة 3000');
    if (cn != null) h += bar('قوائم الجرد', cn, 100, 'حد القراءة الكاملة 100');
    h += H('أعداد وإحصاءات');
    const yr = String(new Date().getFullYear());
    if (pr != null) h += row('المواد في الكتالوج', N(pr));
    if (bl != null) h += row('الفواتير على هذا الجهاز', N(bl)) + row('فواتير هذه السنة', N(ok(() => billAll.filter(b => b && b.issued && !b.cancelled && String(b.date || '').slice(0, 4) === yr).length) || 0));
    if (pu != null) h += row('واردات هذه السنة', N(ok(() => puAll.filter(r => r && !r.cancelled && String(r.date || '').slice(0, 4) === yr).length) || 0));
    if (ms != null) h += row('الطلبات غير المتوفرة المسجّلة', N(ms));
    h += H('المزامنة والإرسال');
    h += row('الاتصال', navigator.onLine ? 'متصل' : 'بدون إنترنت') + row('حفظ بدون إنترنت', ok(() => persistenceOn) ? 'مفعّل' : 'غير مفعّل');
    h += row('كتابات بانتظار الإرسال', N(ok(() => pendingOps) || 0)) + row('فواتير لم تصل للسحابة', N(ok(() => (window.INV_UNSENT || []).length) || 0));
    if (window.WA) h += row('مبيعات لم تُرسل عبر واتساب', N(ok(() => WA.pendingCount()) || 0));
    const ls = ok(() => lastSyncAt); h += row('آخر مزامنة ناجحة', ls ? (ok(() => fmtDateTime(ls)) || ls) : 'غير معروف');
    h += H('الأداء');
    let L = []; try { L = JSON.parse(localStorage.getItem('diwanBootLog') || '[]'); } catch (e) { /* تجاهل */ }
    const sec = n => (n / 1000).toFixed(1) + ' ث';
    if (L.length) { const l = L[0]; h += row('آخر تحميل للفواتير', N(l.n) + ' فاتورة خلال ' + sec(l.loadMs + l.sigMs)) + row('متوسط آخر ' + L.length + ' مرات', sec(L.reduce((a, x) => a + x.loadMs + x.sigMs, 0) / L.length)); }
    if (performance.memory) h += row('ذاكرة التطبيق', mb(performance.memory.usedJSHeapSize) + ' ميغابايت');
    h += '<small class="ss-bn">كل هذه الأرقام محسوبة من الجهاز ولا تستهلك أي قراءة من السحابة.</small>';
    host.innerHTML = h;
}
setInterval(() => { const det = document.getElementById('aboutStatus'); if (det && det.open) shStatusFill(); }, 4000);
setInterval(() => { const m = document.getElementById('catModal'); if (m && m.style.display && m.style.display !== 'none') shAboutFill(); }, 2500);
window.addEventListener('load', () => setTimeout(shAboutFill, 2000));
let shCur = null, shHubY = 0, shHubQ = '';
const shNorm = s => String(s || '').toLowerCase().replace(/[ً-ٟ]/g, '').replace(/[أإآ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه');
// الصناديق تُعرَّف بمعرّف ثابت data-k (لا بأرقام ترتيب)، فلا تنزاح الصفحات مهما تغيّرت المحتويات
function shBoxes() { return [...document.querySelectorAll('#catModal .cat-manager-box[data-k]')]; }
function shBox(k) { return document.querySelector('#catModal .cat-manager-box[data-k="' + k + '"]'); }
function shCard() { return document.querySelector('#catModal .modal-card'); }
function shBuzz() { try { if (navigator.vibrate) navigator.vibrate(8); } catch (e) { /* تجاهل */ } }
function shSummary(p) {
    try {
        if (p.id === 'tax') { const n = (typeof taxSeeded === 'function' && taxSeeded()) ? taxMissingSubs().length + taxPendingRenames().length + taxPendingMoves().length : 0; return { s: `${fmtNum(departments.length)} قسم · ${fmtNum(subCategories.length)} تصنيف · الأشكال الدوائية`, badge: n ? fmtNum(n) + ' جديد' : '' }; }
        if (p.id === 'inv') return { s: `حد الكمية ${fmtNum(lowStockThreshold)} · الصلاحية ${alertMonths.join('/')} أشهر` };
        if (p.id === 'price') return { s: `سعر الصرف ${fmtNum(pricingCfg.rate)} · الشرائح والتقريب` };
        if (p.id === 'invset') return { s: 'هوية الفاتورة · الختم والتوقيع · شاشة البيع · الطباعة' };
        if (p.id === 'maint') return { s: 'المادة الفعالة · المكرر · النواقص · قواعد التصنيف' };
        if (p.id === 'exp') return { s: 'من فواتير الوارد المؤجَّلة' };
        if (p.id === 'cloud') return { s: 'نسخ المخزن المحفوظة على السحابة' };
        if (p.id === 'trash') return { s: 'المحذوفات (أصناف ووارد وفواتير وسجلات) خلال ' + fmtNum(typeof trashDays === 'function' ? trashDays() : 30) + ' يوماً' };
        if (p.id === 'scanner') { const c = typeof scCfg === 'function' ? scCfg() : null; return { s: c ? (c.on ? 'مشغّل · ' : 'متوقف · ') + (c.mode === 'safe' ? 'خصم محمي' : 'خصم كامل') : '' }; }
        if (p.id === 'ai') return { s: 'محرك القراءة · المفتاح · اختبار الاتصال' };
        if (p.id === 'docset') return { s: 'الرابط · الأسعار والعدد · طلبات الأطباء' };
        if (p.id === 'desk') return { s: 'نسخة احتياطية على القرص · وضع الاستقبال فقط' };
        if (p.id === 'wa') return { s: window.WA ? (userRole === 'owner' ? 'استيراد مبيعات المستخدمين وإرسال لقطة المخزون إليهم' : (WA.on() ? 'مفعّل · لم تُرسل: ' + WA.pendingCount() : 'إرسال المبيعات كملف')) : '' };
        if (p.id === 'lan') return { s: (window.LAN && LAN.mode() === 'lan' ? 'مفعّلة · ' : 'متوقفة · ') + 'الشبكة المحلية بدل السحابة' };
        if (p.id === 'device') return { s: (window.NAT && NAT.is) ? 'قفل التطبيق بالبصمة · تذكير الصلاحية اليومي' : 'تثبيت التطبيق على شاشة الجهاز' };
        if (p.id === 'about') return { s: 'رقم النسخة · بيئة التشغيل' };
        if (p.id === 'users') return { s: 'إضافة المستخدمين وتحديد ما يفعله كل واحد' };
        if (p.id === 'sec') return { s: 'حماية بيانات المخزون · فصل سعر الشراء' };
        if (p.id === 'sys') return { s: 'نسخة كاملة · تصدير Excel · استرجاع من ملف' };
    } catch (e) { /* تجاهل */ }
    return { s: '' };
}
const SH_GROUPS = { g1: 'المتجر', g2: 'الأدوات', g3: 'الحسابات والبيانات', g4: 'الاتصال والمزامنة', g5: 'الجهاز والتطبيق' };
function shHubHtml() {
    const card = p => { const m = shSummary(p); return `<button type="button" class="sh-card" data-p="${p.id}" data-k="${(p.t + ' ' + (p.kw || '') + ' ' + m.s).replace(/"/g, '')}"><span class="sh-ico">${p.ico}</span><span class="sh-tx"><b>${p.t}</b><small>${m.s}</small></span>${m.badge ? `<em class="sh-badge">${m.badge}</em>` : ''}</button>`; };
    const grid = Object.keys(SH_GROUPS).map(g => `<div class="sh-grp" data-g="${g}"><h5 class="sh-gh">${SH_GROUPS[g]}</h5>` + SH_PAGES.filter(p => p.g === g && !(p.id === 'desk' && !(window.diwanDesktop && window.diwanDesktop.isDesktop)) && !(p.id === 'device' && !((window.NAT && NAT.is) || !isStandalone()))).map(card).join('') + '</div>').join('');
    return `<div class="sh-grid" id="shGrid">${grid}</div>
    <div class="sh-res" id="shRes" hidden></div>`;
}
function shQuickHtml() {
    const c = qkCfg(), rows = Object.keys(QK_LABELS).map(k => `<div class="qk-row"><div><b>${QK_LABELS[k][0]}</b><small>${QK_LABELS[k][1]}</small></div><label class="setup-sw"><input type="checkbox" ${c[k] ? 'checked' : ''} onchange="qkSet('${k}', this.checked)" aria-label="${QK_LABELS[k][0]}"><i></i></label></div>`).join('');
    const lr = typeof learnRules === 'function' ? learnRules().length : 0;
    return `<small style="display:block;color:var(--text-sub);margin:0 0 6px">إعدادات الإدخال السريع محفوظة على هذا الجهاز</small>${rows}
    <div class="qk-row"><div><b>التعلّم من اختياراتي بصمت</b><small>يتذكّر تصنيفاتك وأشكالك ويطبّقها لاحقاً (يتزامن بين الأجهزة)</small></div><label class="setup-sw"><input type="checkbox" ${learnOn() ? 'checked' : ''} onchange="learnToggle(this.checked)" aria-label="التعلّم"><i></i></label></div>
    <div class="qk-row"><div><b>ما تعلّمه التطبيق</b><small>${fmtNum(lr)} قاعدة متعلَّمة من اختياراتك · اعرضها واحذف ما لا تريده</small></div><button type="button" class="ln-btn" onclick="learnOpen()">فتح</button></div>
    <div class="sh-danger"><h5>⚠️ منطقة الخطر</h5><p>يمسح كل ما تعلّمه التطبيق من اختياراتك (المواد لا تتأثر).</p><button type="button" class="sh-dbtn" onclick="learnClear()">🗑️ مسح كل التعلّم</button></div>`;
}
function shTaxExtraHtml() {   // أسفل صفحة «الأقسام والتصنيف»: الإدخال السريع والتعلّم
    return `<div class="cat-manager-box sh-show" id="shQkBox"><h4>🧩 الإدخال السريع والتعلّم</h4><p class="set-desc"><i class="set-scope">هذا الجهاز</i> اقتراحات تلقائية تختصر إدخال المواد الجديدة، وتتعلّم من اختياراتك.</p>${shQuickHtml()}</div>`;
}
function shInit() {
    const card = shCard(); if (!card || card.dataset.sh) return; card.dataset.sh = '1';
    card.insertAdjacentHTML('afterbegin', '<div class="sh-grab" aria-hidden="true"></div>');
    const h3 = card.querySelector('h3'); if (h3) { h3.id = 'shTitle'; h3.classList.add('hd-2'); h3.innerHTML = (typeof hdRowHtml === 'function' ? hdRowHtml() : '') + '<span id="shTT">⚙️ الإعدادات</span>'; }
    h3.insertAdjacentHTML('afterend', '<div id="shSBar" class="sh-sbar"><input type="search" id="shQ" placeholder="ابحث في الإعدادات…" autocomplete="off" aria-label="بحث في الإعدادات"></div><div id="shBar" class="sh-bar" hidden><button type="button" class="sh-back" id="shBack"><i>›</i> الإعدادات</button><b id="shPT"></b></div><div id="shHub"></div><div id="shQuick" class="cat-manager-box sh-quick" hidden></div>');
    document.getElementById('shBack').addEventListener('click', () => { shBuzz(); shHome(true); });
    card.addEventListener('click', e => { const b = e.target.closest('.sh-card'); if (b) { shBuzz(); shOpen(b.dataset.p); return; } const r = e.target.closest('.sh-r'); if (r) { shBuzz(); shOpen(r.dataset.p, r.dataset.b || null); } });
    card.addEventListener('input', e => { if (e.target.id === 'shQ') shSearch(e.target.value); });
    card.classList.add('sh');
}
function shHome(anim) {
    const card = shCard(); if (!card) return; shCur = null;
    { const o = document.getElementById('shScopeTop'); if (o) o.remove(); }
    card.classList.remove('sh-on');
    shBoxes().forEach(b => b.classList.remove('sh-show'));
    const q = document.getElementById('shQuick'); if (q) q.hidden = true;
    document.getElementById('shBar').hidden = true;
    { const sb = document.getElementById('shSBar'); if (sb) { sb.hidden = false; const i = document.getElementById('shQ'); if (i) i.value = ''; } shSbarPos(); }
    const t = document.getElementById('shTitle'); if (t) { t.style.display = ''; const tt = document.getElementById('shTT'); if (tt) tt.textContent = '⚙️ الإعدادات'; } shSbarPos();
    const hub = document.getElementById('shHub'); hub.hidden = false; hub.innerHTML = shHubHtml();
    if (anim) { hub.classList.remove('sh-in-back'); void hub.offsetWidth; hub.classList.add('sh-in-back'); }
    card.scrollTop = 0;
    if (anim && (shHubY > 0 || shHubQ)) { const y = shHubY, q = shHubQ; shHubY = 0; shHubQ = ''; if (q) { const i = document.getElementById('shQ'); if (i) { i.value = q; shSearch(q); } } [0, 60, 200].forEach(ms => setTimeout(() => { if (!shCur) card.scrollTo({ top: y, behavior: 'instant' }); }, ms)); } else { shHubY = 0; shHubQ = ''; }
}
function shPrnName(c, raw) { const n = c.conn === 'usb' ? c.usbName : c.printerName; return n ? (raw ? n : escapeHtml(n)) : 'لم تُحدَّد طابعة بعد.'; }   // اسم الطابعة بحسب طريقة الاتصال
// صفوف الجهاز: خيارات التطبيق الأصلي (أندرويد) فقط
function shDeviceRows() {
    try { if (typeof pvRenderSetting === 'function') pvRenderSetting(); } catch (e) { /* تجاهل */ }
    try { const ib = shBox('install'); if (ib) ib.hidden = !!((window.NAT && NAT.is) || isStandalone()); } catch (e) { /* تجاهل */ }
    try { const db = shBox('device'); if (db) db.hidden = !(window.NAT && NAT.is); } catch (e) { /* تجاهل */ }
    const host = document.getElementById('devNativeRows'), ph = document.getElementById('devPrintRows');
    if (!(window.NAT && NAT.is)) { if (host) host.innerHTML = ''; if (ph) ph.innerHTML = ''; return; }
    const c = NAT.cfg(), ps = c.paperSize || 'A4', ori = c.orient || 'portrait';
    const sw = (id, on, t, d) => `<div class="qk-row"><div><b>${t}</b><small>${d}</small></div><label class="setup-sw"><input type="checkbox" id="${id}" ${on ? 'checked' : ''}><i></i></label></div>`;
    const sel = (id, t, opts, cur) => `<div class="qk-row"><div><b>${t}</b></div><select id="${id}" class="dev-sel">${opts.map(o => `<option value="${o[0]}" ${cur === o[0] ? 'selected' : ''}>${o[1]}</option>`).join('')}</select></div>`;
    host.innerHTML = `<h5 class="set-sec">الأمان والتذكيرات</h5>
        ${sw('devBio', c.bio, 'قفل التطبيق بالبصمة', 'يطلب البصمة أو قفل الشاشة عند فتح التطبيق.')}
        ${sw('devRem', c.remind, 'تذكير يومي بالصلاحية', 'إشعار الساعة 9 صباحاً بالمواد المنتهية والقريبة من الانتهاء.')}`;
    if (ph) ph.innerHTML = bsSecHtml('الطابعة الحرارية', 'dev', 'thermal', `
        ${sel('devConn', 'طريقة الاتصال بالطابعة', [['bt', 'بلوتوث'], ['usb', 'USB (كابل OTG)']], c.conn || 'bt')}
        ${sw('devP80', c.paper === 80, 'عرض الورق 80 ملم', 'الافتراضي 58 ملم.')}
        ${sw('devDisc', c.autoDisc !== false, 'قطع اتصال البلوتوث بعد كل طباعة', 'يُبقي الطابعة متاحة لجهاز آخر (هاتف ثان). يزيد الطباعة نحو ثانيتين لإعادة الاتصال، ولا يؤثر على USB.')}
        <button type="button" class="set-nav" id="devPrn"><div><b>اختيار الطابعة الحرارية</b><small id="devPrnN">${shPrnName(c)}</small></div><i>‹</i></button>`)
        + bsSecHtml('الطباعة العادية (A4)', 'dev', 'a4', `
        ${sel('devPaper', 'حجم الورق الافتراضي', [['A4', 'A4'], ['A5', 'A5'], ['LETTER', 'Letter'], ['LEGAL', 'Legal']], ps)}
        ${sel('devOri', 'اتجاه الورق', [['portrait', 'عمودي'], ['landscape', 'أفقي']], ori)}`);
    try { if (typeof bsRefresh === 'function') bsRefresh(); } catch (e) { /* تجاهل */ }
    const g = id => document.getElementById(id);
    if (g('devBio')) g('devBio').onchange = async e => { const ok = await NAT.setBio(e.target.checked); if (!ok) e.target.checked = !e.target.checked; else shToast('تم الحفظ ✓'); };
    if (g('devRem')) g('devRem').onchange = e => { NAT.setRemind(e.target.checked); shToast('تم الحفظ ✓'); };
    if (g('devPaper')) g('devPaper').onchange = e => { NAT.setCfg({ paperSize: e.target.value }); shToast('تم الحفظ ✓'); };
    if (g('devOri')) g('devOri').onchange = e => { NAT.setCfg({ orient: e.target.value }); shToast('تم الحفظ ✓'); };
    if (g('devConn')) g('devConn').onchange = e => { NAT.setCfg({ conn: e.target.value }); if (g('devPrnN')) g('devPrnN').textContent = shPrnName(NAT.cfg(), true); shToast('تم الحفظ ✓'); };
    if (g('devP80')) g('devP80').onchange = e => { NAT.setCfg({ paper: e.target.checked ? 80 : 58 }); shToast('تم الحفظ ✓'); };
    if (g('devDisc')) g('devDisc').onchange = e => { NAT.setCfg({ autoDisc: e.target.checked }); shToast('تم الحفظ ✓'); };
    if (g('devPrn')) g('devPrn').onclick = async () => { await NAT.printerChoose(); g('devPrnN').textContent = shPrnName(NAT.cfg(), true); };
}
function shScopeOnce(els) {
    const old = document.getElementById('shScopeTop'); if (old) old.remove();
    document.querySelectorAll('#catModal .set-scope.sh-hid').forEach(c => c.classList.remove('sh-hid'));
    const chips = els.flatMap(b => [...b.querySelectorAll('.set-desc > .set-scope')]);
    if (chips.length < 2) return;
    const txt = chips[0].textContent.trim(); if (!chips.every(c => c.textContent.trim() === txt && c.className === chips[0].className)) return;
    const cls = chips[0].className; chips.forEach(c => c.classList.add('sh-hid'));
    const bar = document.getElementById('shBar'); if (bar) bar.insertAdjacentHTML('afterend', `<div id="shScopeTop" class="sh-scope-top"><i class="${cls}">${txt}</i> ينطبق على كل خيارات هذه الصفحة.</div>`);
}
function shOpen(id, boxKey) {
    if (!shCur) { const c0 = shCard(); if (c0) { shHubY = c0.scrollTop; const q0 = document.getElementById('shQ'); shHubQ = q0 ? q0.value : ''; } }   // نتذكر مكانك في قائمة الإعدادات
    if (id === 'invset') { try { initBillSettings(); } catch (e) { /* تجاهل */ } }
    if (id === 'docset') { try { docSetMount(); } catch (e) { /* تجاهل */ } }
    if (id === 'wa' && window.WA) { try { WA.render(); WA.loadUsers(); } catch (e) { /* تجاهل */ } }
    if (id === 'lan' && window.LAN) { try { LAN.refreshUi(); } catch (e) { /* تجاهل */ } }
    if (id === 'desk' && typeof dsRender === 'function') { try { dsRender(); } catch (e) { /* تجاهل */ } }
    if (id === 'device' || id === 'invset') { try { shDeviceRows(); } catch (e) { /* تجاهل */ } }
    const card = shCard(), p = SH_PAGES.find(x => x.id === id); if (!card || !p) return;
    if (p.act) { if (typeof window[p.act] === 'function') window[p.act](); return; }
    shInit(); shCur = id; card.classList.add('sh-on');
    document.getElementById('shHub').hidden = true;
    const t = document.getElementById('shTitle'); if (t) t.style.display = 'none';
    { const sb = document.getElementById('shSBar'); if (sb) sb.hidden = true; }
    document.getElementById('shBar').hidden = false; document.getElementById('shPT').textContent = p.ico + ' ' + p.t;
    if (typeof setupSettingsAccordion === 'function') setupSettingsAccordion();
    shBoxes().forEach(b => { b.classList.remove('sh-show', 'sh-single'); });
    const q = document.getElementById('shQuick'), hub = document.getElementById('shHub');
    q.hidden = true; q.innerHTML = ''; q.classList.remove('sh-show', 'sh-pg', 'cat-manager-box'); hub.after(q);
    if (p.scan) { q.innerHTML = shScanHtml(); q.hidden = false; q.classList.add('cat-manager-box', 'sh-show'); q.classList.remove('sh-pg'); void q.offsetWidth; q.classList.add('sh-pg'); }
    const els = p.boxes.map(shBox).filter(Boolean);
    let anchor = q; els.forEach(b => { anchor.after(b); anchor = b; });   // ترتيب الصناديق كما هو معرَّف للصفحة
    if (p.quick) { q.innerHTML = shTaxExtraHtml(); if (typeof setupSettingsAccordion === 'function') { const qb = document.getElementById('shQkBox'); if (qb) delete qb.dataset.acc; setupSettingsAccordion(); } q.hidden = false; q.classList.add('sh-show', 'sh-pg'); anchor.after(q); }
    try { shScopeOnce(els); } catch (e) { /* تجاهل */ }
    const firstVis = els.find(b => !b.hidden);
    els.forEach(b => { b.classList.add('sh-show'); if (els.length === 1) b.classList.add('sh-single'); b.classList.remove('sh-pg'); void b.offsetWidth; b.classList.add('sh-pg'); if (els.length === 1 || (boxKey ? b.dataset.k === boxKey : b === firstVis)) b.classList.add('open'); });
    const tb = boxKey && shBox(boxKey);
    if (tb) { tb.classList.add('open'); setTimeout(() => { tb.scrollIntoView({ behavior: 'smooth', block: 'start' }); tb.classList.add('sh-flash'); setTimeout(() => tb.classList.remove('sh-flash'), 1600); }, 120); }
    else card.scrollTop = 0;
}
function shSbarPos() { try { const h = document.getElementById('shTitle'), sb = document.getElementById('shSBar'); if (h && sb) { const hh = h.getBoundingClientRect().height; sb.style.top = Math.floor(hh) + 'px'; sb.style.backgroundPosition = '0 ' + (-Math.round(hh) - 2) + 'px'; } } catch (e) { /* تجاهل */ } }
function shSearch(v) {
    const q = shNorm(v).trim(), grid = document.getElementById('shGrid'), res = document.getElementById('shRes');
    grid.hidden = false;
    grid.querySelectorAll('.sh-card').forEach(c => { c.hidden = q.length >= 1 && !shNorm(c.dataset.k).includes(q); });
    grid.querySelectorAll('.sh-grp').forEach(g => { g.hidden = !g.querySelector('.sh-card:not([hidden])'); });
    if (q.length < 2) { res.hidden = true; return; }
    const out = [];
    SH_PAGES.forEach(p => {
        const pk = shNorm(p.t + ' ' + p.kw);
        if (!p.boxes.length) { if (pk.includes(q)) out.push({ p, b: '', title: p.t }); return; }
        p.boxes.forEach(k => {
            const b = shBox(k); if (!b) return;
            const h = b.querySelector('h4'), title = h ? h.textContent.replace('▾', '').trim() : p.t;
            if (shNorm(b.textContent).includes(q) || pk.includes(q)) out.push({ p, b: k, title });
        });
    });
    res.hidden = false;
    res.innerHTML = out.length ? out.map(r => `<button type="button" class="sh-r" data-p="${r.p.id}" data-b="${r.b}"><span class="sh-ico">${r.p.ico}</span><span class="sh-tx"><b>${r.title}</b><small>${r.p.t}</small></span></button>`).join('') : '<div class="ln-empty">لا يوجد ما يطابق هذا البحث</div>';
}
if (typeof openCategoryManager === 'function') {
    const _oc = openCategoryManager;
    openCategoryManager = function () { _oc.apply(this, arguments); try { shInit(); shHome(false); } catch (e) { /* تجاهل */ } };
    const _os = openSettingsSection;
    openSettingsSection = function (id) { try { shInit(); const b = document.getElementById(id), k = b && b.dataset.k, p = k && SH_PAGES.find(x => x.boxes.includes(k)); if (p) { shOpen(p.id, k); return; } } catch (e) { /* تجاهل */ } return _os(id); };
}

// ===== إشعار صغير مع «تراجع» =====
let shToastT = null;
function shToast(msg, undo) {
    let el = document.getElementById('shToast');
    if (!el) { el = document.createElement('div'); el.id = 'shToast'; el.className = 'sh-toast'; el.setAttribute('role', 'status'); document.body.appendChild(el); }
    el.innerHTML = `<span>${msg}</span>${undo ? '<button type="button">تراجع</button>' : ''}`;
    if (undo) el.querySelector('button').onclick = () => { clearTimeout(shToastT); el.classList.remove('on'); try { undo(); } catch (e) { /* تجاهل */ } };
    void el.offsetWidth; el.classList.add('on'); clearTimeout(shToastT); shToastT = setTimeout(() => el.classList.remove('on'), 4200);
}
function shSilent(fn) { const o = Swal.fire; Swal.fire = function (a) { if (a && a.toast) return Promise.resolve({}); return o.apply(this, arguments); }; try { return fn(); } finally { Swal.fire = o; } }
// ===== حفظ تلقائي للقيم الرقمية =====
const SH_AUTO = {
    lowThresholdInput: { ids: ['lowThresholdInput'], ok: v => Number.isInteger(+v[0]) && v[0] !== '' && +v[0] >= 0, save: () => saveLowThreshold(), get: () => [String(lowStockThreshold)] },
    alertM: { ids: ['alertM1', 'alertM2', 'alertM3'], ok: v => v.every(x => x !== '' && +x >= 1) && +v[0] < +v[1] && +v[1] < +v[2], save: () => saveAlertMonths(), get: () => alertMonths.map(String) },
    puWindowInput: { ids: ['puWindowInput'], ok: v => v[0] !== '' && +v[0] >= 1 && +v[0] <= 60, save: () => savePuWindow(), get: () => [String(typeof puWindowMonths === 'function' ? puWindowMonths() : '')] }
};
function shAutoBind() {
    const card = shCard(); if (!card || card.dataset.shA) return; card.dataset.shA = '1';
    card.addEventListener('change', e => {
        const id = e.target && e.target.id; if (!id) return;
        const g = Object.values(SH_AUTO).find(x => x.ids.includes(id)); if (!g) return;
        const vals = g.ids.map(i => document.getElementById(i).value);
        g.ids.forEach(i => document.getElementById(i).classList.remove('sh-bad'));
        if (!g.ok(vals)) { if (g.ids.every(i => document.getElementById(i).value !== '')) g.ids.forEach(i => document.getElementById(i).classList.add('sh-bad')); return; }
        const before = g.prev || g.get(); const prevVals = before.slice();
        shSilent(g.save);
        const now = g.get(); g.prev = now.slice();
        shToast('تم الحفظ ✓', () => { g.ids.forEach((i, k) => { const el = document.getElementById(i); if (el) el.value = prevVals[k]; }); shSilent(g.save); g.prev = g.get(); shToast('تم التراجع'); });
    });
    Object.values(SH_AUTO).forEach(g => { g.prev = null; });
}
{ const _si = shInit; shInit = function () { _si(); shAutoBind(); }; }
{ const _so = shOpen; shOpen = function () { Object.values(SH_AUTO).forEach(g => { try { g.prev = g.get(); } catch (e) { g.prev = null; } }); const r = _so.apply(this, arguments); try { if (window.__mlStale) renderManagerLists(); } catch (e) { /* تجاهل */ } return r; }; }
// حفظ تلقائي لإعدادات التسعير (بدون إعادة تسعير المواد) وإعدادات الذكاء الصناعي
{
    let pT = null, aT = null;
    document.addEventListener('change', e => {
        const t = e.target, id = t && t.id || '';
        if (/^pc(Rate|BookNo|BookDate|Round|Boundary|Max\d+|Pct\d+)$/.test(id) && t.closest('#pricingBox')) {
            clearTimeout(pT); pT = setTimeout(async () => { const ok = await savePricingSettings(true); t.classList.toggle('sh-bad', ok === false); if (ok) shToast('تم الحفظ ✓ — لتغيير أسعار المواد اضغط «تطبيق الأسعار على المواد»'); }, 250);
        } else if (t && t.closest && t.closest('#aiSettingsBox') && /^(INPUT|SELECT)$/.test(t.tagName) && t.id !== 'aiEngineSelect' && !/Pick$/.test(t.id)) {
            clearTimeout(aT); aT = setTimeout(() => { if (saveAiSettings(true)) shToast('تم الحفظ ✓'); }, 400);
        }
    });
}
// مفاتيح الإدخال السريع والتعلّم: حفظ فوري + تراجع
if (typeof qkSet === 'function') { const _q = qkSet; qkSet = function (k, v) { _q(k, v); shToast('تم الحفظ ✓', () => { _q(k, !v); if (shCur === 'tax') shOpen('tax'); shToast('تم التراجع'); }); }; }
if (typeof learnToggle === 'function') { const _l = learnToggle; learnToggle = function (v) { _l(v); shToast('تم الحفظ ✓', () => { _l(!v); if (shCur === 'tax') shOpen('tax'); shToast('تم التراجع'); }); }; }
// ===== منطقة الخطر =====
async function shRestore() {
    const r = await Swal.fire({ icon: 'warning', title: 'استرجاع من نسخة احتياطية', html: '<div style="text-align:right;font-size:.88rem;line-height:1.9">الاسترجاع يدمج النسخة مع بياناتك الحالية ويرفعها للسحابة.<br><b>يُنصح بأخذ نسخة كاملة قبله.</b><br>اكتب كلمة <b>استرجاع</b> للمتابعة:</div>', input: 'text', inputPlaceholder: 'استرجاع', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'متابعة', cancelButtonText: 'رجوع', preConfirm: v => (String(v || '').trim() === 'استرجاع') || (Swal.showValidationMessage('اكتب الكلمة بالضبط'), false) });
    if (r.isConfirmed) { const f = document.getElementById('restoreInput'); if (f) f.click(); }
}
function shDangerInit() {
    const lab = document.querySelector('#catModal label[for="restoreInput"]'); if (!lab || document.getElementById('shDangerBk')) return;
    const box = lab.closest('.cat-manager-box'), host = box && (box.querySelector('.cmb-body') || box);
    lab.remove();
    host.insertAdjacentHTML('beforeend', '<div class="sh-danger" id="shDangerBk"><h5>⚠️ منطقة الخطر</h5><p>إجراءات تغيّر بياناتك الحالية وتحتاج إلى تأكيد.</p><button type="button" class="sh-dbtn" onclick="shRestore()">♻️ استرجاع من نسخة احتياطية</button></div>');
}
{ const _si2 = shInit; shInit = function () { _si2(); shDangerInit(); shBoxes().forEach(b => { const sp = b.querySelector('.cmb-head span'); if (sp) sp.innerHTML = sp.innerHTML.replace(/^\s*\d+\.\s*/, ''); }); }; }

// الشاشات الكاملة (مركز تجهيز البيانات، مراجعة التصنيف) تُفتح داخل نافذة الإعدادات إن فُتحت منها، وإلا تبقى فوق الصفحة
function shMountHub(el) {
    const cm = document.getElementById('catModal'), card = shCard();
    if (card && cm && cm.style.display && cm.style.display !== 'none') { if (el.parentNode !== card) card.appendChild(el); el.classList.add('in-settings'); card.scrollTop = 0; card.classList.add('sh-subopen'); }
    else { if (el.parentNode !== document.body) document.body.appendChild(el); el.classList.remove('in-settings'); }
}
function shUnmountHub(el) {
    if (!el) return;
    const card = shCard(); el.style.display = 'none';
    if (card && !card.querySelector('.tax-rv.in-settings[style*="flex"]')) card.classList.remove('sh-subopen');
}

// ترويسة الشاشات المفتوحة داخل الإعدادات: نفس شريط الإعدادات (زر رجوع + عنوان) بدل الشريط الداكن وزر الإغلاق
function shHubHead(el, back, label) {
    if (!el || !el.classList.contains('in-settings')) return;
    const head = el.querySelector(':scope > .tr-head'); if (!head) return;
    const b = head.querySelector('b'), title = b ? b.innerHTML : '';
    head.className = 'sh-bar sh-bar-in';
    head.innerHTML = `<button type="button" class="sh-back" onclick="${back}"><i>›</i> ${label}</button><b>${title}</b>`;
}

// صلاحيات تظهر/تخفي أزرار حسب الدور: زر الملصقات في المخزن، وتقارير النظام للمدير فقط
setInterval(() => { if (document.hidden) return; try { document.body.classList.toggle('can-stockedit', can('stockEdit')); document.body.classList.toggle('can-followups', can('followups')); const r = document.getElementById('repSys'); if (r) r.hidden = userRole !== 'owner'; } catch (e) { /* تجاهل */ } }, 1000);

document.addEventListener('click', e => { const d = e.target.closest && e.target.closest('#catModal .set-desc'); if (d && !e.target.closest('a,button')) d.classList.toggle('open'); });

// شاشة داخل الإعدادات (بدل نافذة منبثقة): شريط رجوع موحّد ومحتوى قابل للتمرير. تُرجع false إن لم تكن الإعدادات مفتوحة فيُستعمل الأسلوب القديم.
function shScreen(id, title, html) {
    const cm = document.getElementById('catModal'), card = shCard();
    if (!card || !cm || !cm.style.display || cm.style.display === 'none') return false;
    let el = document.getElementById(id);
    if (!el) { el = document.createElement('div'); el.id = id; el.className = 'tax-rv in-settings sh-screen'; }
    if (el.parentNode !== card) card.appendChild(el);
    el.innerHTML = `<div class="sh-bar sh-bar-in"><button type="button" class="sh-back" onclick="shScreenClose('${id}')"><i>›</i> الإعدادات</button><b>${title}</b></div><div class="sh-screen-body">${html}</div>`;
    el.style.display = 'flex'; card.classList.add('sh-subopen'); card.scrollTop = 0;
    return true;
}
function shScreenClose(id) { const el = document.getElementById(id); if (el) shUnmountHub(el); }

// إغلاق الإعدادات يغلق كل شاشاتها الداخلية أيضاً (لا تبقى معلّقة وتظهر عند الفتح التالي)
if (typeof closeCategoryManager === 'function') {
    const _cc = closeCategoryManager;
    closeCategoryManager = function () { ['userFormScr', 'usersScr', 'trashScr', 'cloudScr'].forEach(i => { const e = document.getElementById(i); if (e) shScreenClose(i); }); return _cc.apply(this, arguments); };
}

// الشاشات المفتوحة داخل الإعدادات (سجل المادة الفعالة وغيره) مثبّتة بأعلى النافذة: إن حرّكها المتصفح بسبب تركيز زر أو إغلاق رسالة نعيدها مكانها
document.addEventListener('scroll', e => {
    const t = e.target; if (!t || !t.classList) return;
    if ((t.classList.contains('sh-subopen') || (t.classList.contains('tax-rv') && t.classList.contains('in-settings'))) && (t.scrollTop || t.scrollLeft)) t.scrollTo({ top: 0, left: 0, behavior: 'instant' });
}, true);

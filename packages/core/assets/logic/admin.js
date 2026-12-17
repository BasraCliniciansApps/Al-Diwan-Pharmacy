// =====================================================================
// واجهة الصيدلي: دخول ← الرئيسية (فاتورة / مخزن) ← الصفحات
// =====================================================================
let currentView = 'splash';
let splashTimer = null;

const VIEW_PERM = { bill: 'sell', stock: 'stockView', purch: 'purchases', alerts: 'stockView', catalog: 'catalog', scan: 'scan', dose: 'doseCalc' };
function showView(v) {
    if (VIEW_PERM[v] && typeof can === 'function' && !can(VIEW_PERM[v])) v = 'home';
    const _vs = window.__viewStack = window.__viewStack || [];
    const _vsc = window.__viewScroll = window.__viewScroll || {};
    if (currentView && currentView !== v) _vsc[currentView] = window.scrollY;   // موضع التمرير يُحفظ لكل شاشة
    if (v === 'home') { _vs.length = 0; try { const hv = document.getElementById('homeView'); if (hv) { hv.classList.remove('tiles-in'); void hv.offsetWidth; hv.classList.add('tiles-in'); setTimeout(() => hv.classList.remove('tiles-in'), 900); } } catch (e) { /* تجاهل */ } }
    else if (!window.__navBack && currentView && currentView !== v && !['splash', 'login', 'home'].includes(currentView)) { if (_vs[_vs.length - 1] !== currentView) _vs.push(currentView); }
    currentView = v;
    document.body.dataset.view = v;
    const _back = !!window.__navBack && _vsc[v] > 0;
    window.scrollTo({ top: _back ? _vsc[v] : 0, behavior: 'instant' });
    if (v === 'home') refreshHome();
    else if (v === 'stock') { renderAll(); }
    else if (v === 'bill') { onShowBill(); }
    else if (v === 'purch') { onShowPurch(); }
    else if (v === 'alerts') { renderAlerts(); }
    else if (v === 'catalog') { renderCatalog(); }
    else if (v === 'dose') { if (typeof dcInit === 'function') dcInit(); }
    else if (v === 'scan') { if (typeof scInit === 'function') scInit(); }
    if (_back) { const y = _vsc[v]; [0, 90, 280].forEach(ms => setTimeout(() => { if (currentView === v) window.scrollTo({ top: y, behavior: 'instant' }); }, ms)); }   // الرجوع: نعود لنفس الموضع
}

// يُستدعى من data.js عند تغيّر حالة الدخول
function onAdminAuth(user) {
    clearTimeout(splashTimer);
    try { if (user) localStorage.setItem('diwanHadSess', userRole === 'owner' ? 'owner' : 'staff'); else localStorage.removeItem('diwanHadSess'); } catch (e) { /* تجاهل */ }
    if (user) { if (currentView === 'splash' || currentView === 'login') showView('home'); }
    else showView('login');
}

async function gateLogin() {
    let email = document.getElementById('gateEmail').value.trim();
    const pass = document.getElementById('gatePass').value;
    const err = document.getElementById('gateError'), btn = document.getElementById('gateBtn');
    const fail = m => { err.innerText = m; err.style.display = 'block'; };
    err.style.display = 'none';
    if (!email || !pass) return fail('أدخل اسم المستخدم (أو البريد) وكلمة المرور');
    if (navigator.onLine === false) return fail('لا يوجد اتصال بالإنترنت. تسجيل الدخول الجديد يحتاج اتصالاً (لمرة واحدة فقط).');
    if (!isFirebaseReady || !auth) return fail('الاتصال بـ Firebase غير جاهز. تأكد من الإنترنت ثم أعد تحميل الصفحة.');
    btn.disabled = true; btn.innerText = 'جاري التحقق...';
    try {
        if (!email.includes('@')) {   // اسم مستخدم: نجلب بريده الداخلي
            let em = '';
            try { const ld = await db.collection('pharmacy_logins').doc(loginKey(email)).get(); em = ld.exists ? (ld.data() || {}).email : ''; } catch (e) { /* تجاهل */ }
            if (!em) return fail('بيانات الدخول غير صحيحة');
            email = em;
        }
        await auth.signInWithEmailAndPassword(email, pass);
        document.getElementById('gatePass').value = '';
    } catch (e) {
        fail(e && e.code === 'auth/network-request-failed' ? 'تعذّر الاتصال بالخادم. تحقق من الإنترنت وأعد المحاولة.' : 'بيانات الدخول غير صحيحة');
    } finally { btn.disabled = false; btn.innerText = 'تسجيل الدخول'; }
}

async function gateLogout() {
    const r = await Swal.fire({ title: 'تسجيل الخروج؟', icon: 'question', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، خروج', cancelButtonText: 'إلغاء' });
    if (!r || !r.isConfirmed) return;
    try { localStorage.removeItem('diwanRoleCache'); localStorage.removeItem('diwanKpiCache'); } catch (e) { /* تجاهل */ }
    try { if (typeof stopStockListener === 'function') stopStockListener(); } catch (e) { /* تجاهل */ }
    try { if (auth) await Promise.race([auth.signOut(), new Promise(res => setTimeout(res, 4000))]); } catch (e) { console.warn('signOut:', e && e.message); }
    // نضمن الخروج من الواجهة حتى لو تأخر رد Firebase
    currentUser = null; document.body.classList.remove('admin-mode');
    showView('login');
}

function goStock(tab) { showView('stock'); setMainTab(tab || 'all'); }
function goAddProduct() { openFormModal(); }   // تُفتح فوق الشاشة الحالية، فيرجعك الإغلاق إلى مكانك لا إلى المخزن

// آخر أرقام عُرضت تُحفظ محلياً لتظهر فور فتح التطبيق قبل اكتمال تحميل البيانات
const KPI_KEY = 'diwanKpiCache';
const kpiRingHtml = '<svg class="kpi-ring" aria-hidden="true"><rect class="kr-tr" x="1.5" y="1.5" rx="16" ry="16" pathLength="100"/><rect class="kr-fg" x="1.5" y="1.5" rx="16" ry="16" pathLength="100"/></svg>';
function kpiPaint(c) {
    const el = document.getElementById('homeKpis'); if (!el || !c) return;
    const kpi = (cls, label, val, onclick) => `<button type="button" class="kpi ${cls}${cls === 'k-sales' && window.__salesBusy ? ' busy' : ''}" onclick="${onclick}"><b>${val}</b><span>${label}</span>${cls === 'k-sales' ? kpiRingHtml : ''}</button>`;
    el.innerHTML = kpi('k-out', 'غير متوفر', c.out, "goStock('out')") + kpi('k-low', 'كمية قليلة', c.low, "goAlerts('low')") +
        kpi('k-exp', 'قريب الانتهاء', c.exp, "goAlerts('m6')") + kpi('k-sales', 'مبيعات اليوم', c.sales, 'homeSalesTap()');
    ['homeAlertCount', 'stockAlertCount'].forEach(id => { const b = document.getElementById(id); if (b) { b.innerText = c.alerts; b.style.display = c.alerts ? 'flex' : 'none'; } });
    window.hdAlertN = Number(c.alerts) || 0; if (window.hdToolsRefresh) window.hdToolsRefresh();
}
try { const c = JSON.parse(localStorage.getItem(KPI_KEY) || 'null'); if (c) { if (c.day !== new Date().toDateString()) c.sales = '0'; kpiPaint(c); } } catch (e) { /* تجاهل */ }

async function refreshHome() {
    if ((!products.length || !stockReady) && localStorage.getItem(KPI_KEY)) return;   // المخزون لم يصل بعد: نُبقي الأرقام المحفوظة بدل أرقام خاطئة مؤقتة
    const out = products.filter(p => !p.arch && !isInStock(p)).length;
    const low = products.filter(isLowStock).length;
    let exp = 0; try { exp = getExpiringProducts().length; } catch (e) { /* تجاهل */ }
    const kpi = (cls, label, val, onclick) => `<button type="button" class="kpi ${cls}${cls === 'k-sales' && window.__salesBusy ? ' busy' : ''}" onclick="${onclick}"><b>${val}</b><span>${label}</span>${cls === 'k-sales' ? kpiRingHtml : ''}</button>`;
    const alertsTotal = products.filter(p => alertKinds(p).any).length;
    if (typeof puLoad === 'function' && can('purchases')) Promise.all([puLoad(360), typeof lgLoad === 'function' ? lgLoad(360) : null]).then(puHomeBadge).catch(() => {});   // محلي أولاً؛ السحابة كل 6 ساعات على الأكثر   // المردود المرتبط يأتي من دفتر الحسابات: ننتظره قبل حساب المستحق
    const hb = document.getElementById('homeAlertCount');
    if (hb) { hb.innerText = alertsTotal; hb.style.display = alertsTotal ? 'flex' : 'none'; }
    window.hdAlertN = alertsTotal; if (window.hdToolsRefresh) window.hdToolsRefresh();
    const sb = document.getElementById('stockAlertCount');
    if (sb) { sb.innerText = alertsTotal; sb.style.display = alertsTotal ? 'flex' : 'none'; }
    const render = (sales) => {
        document.getElementById('homeKpis').innerHTML =
            kpi('k-out', 'غير متوفر', out, "goStock('out')") +
            kpi('k-low', 'كمية قليلة', low, "goAlerts('low')") +
            kpi('k-exp', 'قريب الانتهاء', exp, "goAlerts('m6')") +
            kpi('k-sales', 'مبيعات اليوم', typeof sales === 'string' ? sales : fmtNum(sales), 'homeSalesTap()');
    };
    const save = (sales) => { try { localStorage.setItem(KPI_KEY, JSON.stringify({ out, low, exp, alerts: alertsTotal, sales: fmtNum(sales), day: new Date().toDateString() })); } catch (e) { /* تجاهل */ } };
    let prevSales = null; try { const c0 = JSON.parse(localStorage.getItem(KPI_KEY) || 'null'); if (c0 && c0.day === new Date().toDateString()) prevSales = c0.sales; } catch (e) { /* تجاهل */ }
    if (billAll && billAll.length) { render(salesTodayTotal()); save(salesTodayTotal()); }
    else if (prevSales !== null) { render(prevSales); }   // الفواتير لم تُحمَّل بعد: نُبقي آخر رقم محفوظ بدل صفر مؤقت
    else render(0);
    try { await loadInvoices(360); render(salesTodayTotal()); save(salesTodayTotal()); } catch (e) { /* تجاهل */ }   // محلي أولاً؛ السحابة كل 6 ساعات على الأكثر أو بضغط «مبيعات اليوم»
}
// مبيعات اليوم: الضغطة الأولى تحدّث الرقم من السحابة وتدور حلقة ذهبية حول الزر (كحلقة الشعار)، والضغطة الثانية (خلال 20 ثانية) تفتح التفاصيل
let homeSalesBusy = false, homeSalesArm = 0;
function kpiRing(on, done) {
    const b = document.querySelector('.kpi.k-sales'); if (!b) return;
    b.classList.toggle('busy', !!on);
    if (done) { b.classList.add('done'); setTimeout(() => { const x = document.querySelector('.kpi.k-sales'); if (x) x.classList.remove('done'); }, 800); }
}
async function homeSalesTap() {
    if (homeSalesBusy) return;
    if (Date.now() < homeSalesArm) { homeSalesArm = 0; showView('bill'); billTab('reports'); return; }
    homeSalesBusy = true; window.__salesBusy = true; kpiRing(true);
    let off = false;
    try {
        if (!(typeof cloudReady === 'function' && cloudReady() && navigator.onLine)) off = true; else await loadInvoices(0);
        await refreshHome();
    } catch (e) { /* تجاهل */ }
    homeSalesBusy = false; window.__salesBusy = false; homeSalesArm = Date.now() + 20000;
    kpiRing(false, !off);
    if (off) { try { Swal.fire({ icon: 'warning', title: 'لا يوجد اتصال: يُعرض ما هو محفوظ على الجهاز', toast: true, position: 'bottom', showConfirmButton: false, timer: 2600 }); } catch (e) { /* تجاهل */ } }
}

// ---------------- شاشة التنبيهات ----------------
let alertFilterV = 'all';
const monthsTxt = n => n === 1 ? 'شهر' : n === 2 ? 'شهرين' : n + (n <= 10 ? ' أشهر' : ' شهراً');
const ALERT_LABELS = {
    get all() { return 'كل التنبيهات'; },
    get expired() { return 'منتهية الصلاحية'; },
    get m1() { return 'تنتهي خلال ' + monthsTxt(alertMonths[0]); },
    get m3() { return 'تنتهي خلال ' + monthsTxt(alertMonths[1]); },
    get m6() { return 'تنتهي خلال ' + monthsTxt(alertMonths[2]); },
    get low() { return 'مخزون منخفض'; },
    get dead() { return 'راكدة: بلا مبيعات منذ ' + (typeof deadDays === 'function' ? deadDays() : 90) + ' يوماً'; }
};
function expiryDaysOf(dateStr) {   // نفس حساب التطبيق: اعتبار تاريخ النفاذ هو أول يوم من الشهر
    const m = /^(\d{4})-(\d{2})/.exec(dateStr || '');
    if (!m) return null;
    const today = new Date(); today.setHours(0, 0, 0, 0);
    return Math.ceil((new Date(parseInt(m[1]), parseInt(m[2]) - 1, 1) - today) / 864e5);
}
// يحدد حالات التنبيه للصنف حسب أقرب تاريخ نفاذ (التصنيف تراكمي: خلال شهر ⊂ خلال 3 أشهر ⊂ خلال 6 أشهر)
function alertKinds(p, wantDead) {
    if (p.arch) return { days: null, date: '', bq: null, expired: false, m1: false, m3: false, m6: false, low: false, dead: false, any: false };
    let days = null, date = '', bq = null;
    const bts = p.bt ? getBatches(p).filter(b => b.e) : null;
    (bts ? bts.map(b => b.e) : (hasUnits(p) ? getProductExpiryDates(p) : [])).forEach(d => { const n = expiryDaysOf(d); if (n !== null && (days === null || n < days)) { days = n; date = d; } });
    if (bts && date) { const same = bts.filter(b => b.e === date); bq = same.length > 1 ? { e: date, q: same.reduce((s, b) => s + (b.q || 0), 0), l: same.reduce((s, b) => s + (b.l || 0), 0) } : same[0]; }
    const k = { days, date, bq, expired: days !== null && days <= 0, m1: days !== null && days <= alertMonths[0] * 30, m3: days !== null && days <= alertMonths[1] * 30, m6: days !== null && days <= alertMonths[2] * 30, low: isLowStock(p) };
    k.any = k.m6 || k.low;
    k.dead = wantDead && typeof deadOf === 'function' ? deadOf(p) : false;   // لا تدخل في «الكل» ولا في شارة الرئيسية
    return k;
}
// بطاقة الدواء ونافذة التصفية تُرفع إلى مستوى الصفحة لتظهر فوق أي شاشة (كانت داخل شاشة المخزن فتنخفي عند فتحها من التنبيهات وغيرها)
(function liftSheets() { ['sheetBackdrop', 'bottomSheet', 'filterBackdrop', 'filterSheet'].forEach(i => { const e = document.getElementById(i); if (e && e.parentNode !== document.body) document.body.appendChild(e); }); })();
let alTab = 'ph';
function alUpdateTabs() {
    const ph = document.getElementById('alNPh'), dr = document.getElementById('alNDr'); if (!ph || !dr) return;
    ph.textContent = typeof alPhN === 'number' ? alPhN : 0;
    dr.textContent = (typeof docReqList !== 'undefined' ? docReqList.length : 0) + (typeof rxNewN === 'function' ? rxNewN() : 0);
}
let alPhN = 0;
function alSetTab(t) {
    alTab = t === 'dr' ? 'dr' : 'ph';
    document.getElementById('alTabPh').classList.toggle('on', alTab === 'ph'); document.getElementById('alTabDr').classList.toggle('on', alTab === 'dr');
    document.getElementById('alPanePh').style.display = alTab === 'ph' ? '' : 'none'; document.getElementById('alPaneDr').style.display = alTab === 'dr' ? '' : 'none';
    if (alTab === 'dr') { try { docRenderAlertBox(true); } catch (e) { /* تجاهل */ } }
    alUpdateTabs();
}
function goAlerts(f) { alertFilterV = f || 'all'; showView('alerts'); }
function setAlertFilter(v) { alertFilterV = (alertFilterV === v && v !== 'all') ? 'all' : v; renderAlerts(); }   // الضغط على البطاقة المحددة يعيد «الكل»
// ---- تحديد المواد وإتلافها / إضافتها للنواقص ----
let alSel = new Set(), alSelOn = false;
function alSelToggle() { alSelOn = !alSelOn; if (!alSelOn) alSel.clear(); renderAlerts(); }
function alSelAll() { alSel = new Set(alertListIds); renderAlerts(); }
function alSelUi() {
    const bar = document.getElementById('alSelBar'), b = document.getElementById('alSelBtn'); if (!bar || !b) return;
    bar.hidden = !alSelOn || !alSel.size; b.textContent = alSelOn ? 'إلغاء التحديد' : 'تحديد'; b.classList.toggle('on', alSelOn);
    document.getElementById('alSelN').textContent = alSel.size + ' محددة';
}
function alSelPO() {
    if (!alSel.size) return; const ns = ndState(); alSel.forEach(id => { delete ns.off[id]; delete ns.ordered[id]; if (!ns.extra.includes(id)) ns.extra.push(id); }); ndSave(ns); ndOpen();
    Swal.fire({ icon: 'success', title: 'أضيف ' + alSel.size + ' صنف إلى قائمة النواقص', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
}
function alSelDispose() {
    if (!alSel.size || typeof lgxOpen !== 'function') return;
    const ids = [...alSel]; alSelOn = false; alSel = new Set();
    showView('purch'); puTab('exp'); lgxOpen('exp', { items: ids.map(pid => ({ pid })) });   // تُعبَّأ الدفعات المنتهية بكمياتها تلقائياً، وتراجعها قبل الحفظ
}
function alExpVal(p) {   // كلفة الدفعات المنتهية (للمالك فقط)
    let v = 0; try { getBatches(p).forEach(b => { if (b.e && billExpired(b.e)) { const c = (typeof batchCostOf === 'function' && batchCostOf(p, b.e)) || parseFloat(p.costPrice) || 0; v += (parseInt(b.q) || 0) * c; } }); } catch (e) { /* تجاهل */ }
    return v;
}
const AL_SHORT = { expired: 'منتهية', low: 'مخزون منخفض', dead: 'راكدة' };
const alShort = k => AL_SHORT[k] || ('خلال ' + monthsTxt(alertMonths[k === 'm1' ? 0 : k === 'm3' ? 1 : 2]));
let alertListIds = [];
function alertsToPO() {
    if (!alertListIds.length) { Swal.fire({ icon: 'info', title: 'القائمة فارغة', confirmButtonColor: '#0f1c38' }); return; }
    const ns = ndState(); alertListIds.forEach(id => { delete ns.off[id]; delete ns.ordered[id]; if (!ns.extra.includes(id)) ns.extra.push(id); }); ndSave(ns);
    ndOpen();
    Swal.fire({ icon: 'success', title: 'أضيف ' + alertListIds.length + ' صنف إلى قائمة النواقص', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
}
function renderAlerts() {
    const sel = document.getElementById('alCards');
    if (typeof deadReset === 'function') deadReset();
    const all = products.map(p => ({ p, k: alertKinds(p, true) }));
    const deadOk = typeof deadReady === 'function' && deadReady();
    const cnt = key => all.filter(x => key === 'all' ? x.k.any : x.k[key]).length;
    const own = typeof userRole !== 'undefined' && userRole === 'owner', val = { expired: 0, m1: 0, m3: 0, m6: 0, low: 0, dead: 0 };
    if (own) all.forEach(x => { const k = x.k, sv = Math.max(parseInt(x.p.qty) || 0, 0) * (parseFloat(x.p.costPrice) || 0); if (k.expired) val.expired += alExpVal(x.p); ['m1', 'm3', 'm6', 'low', 'dead'].forEach(key => { if (k[key]) val[key] += sv; }); });
    const keys = ['expired', 'm1', 'm3', 'm6', 'low'].concat(typeof deadOf === 'function' ? ['dead'] : []);
    sel.innerHTML = keys.map(key => `<button type="button" class="al-card al-${key} ${alertFilterV === key ? 'on' : ''}" onclick="setAlertFilter('${key}')"><b>${key === 'dead' && !deadOk ? '…' : fmtNum(cnt(key))}</b><span>${alShort(key)}</span>${own && val[key] > 0 && !(key === 'dead' && !deadOk) ? `<small>${fmtNum(Math.round(val[key]))} د.ع</small>` : '<small></small>'}</button>`).join('');
    const q = normSearch(document.getElementById('alertSearch').value);
    const toks = q ? q.split(' ') : [];
    let list = all.filter(x => (alertFilterV === 'all' ? x.k.any : x.k[alertFilterV]) && (!q || searchScore(x.p, q, toks) > 0));
    if (alertFilterV === 'dead') list.sort((a, b) => b.k.dead - a.k.dead || (parseInt(b.p.qty) || 0) - (parseInt(a.p.qty) || 0));
    else list.sort((a, b) => (a.k.days === null ? 1e9 : a.k.days) - (b.k.days === null ? 1e9 : b.k.days) || (parseInt(a.p.qty) || 0) - (parseInt(b.p.qty) || 0));
    alertListIds = list.map(x => x.p.id);
    document.getElementById('alertPoBtn').style.display = list.length && alertFilterV !== 'dead' ? '' : 'none';
    document.getElementById('alertTitle').innerText = ALERT_LABELS[alertFilterV];
    document.getElementById('alertCount').innerText = list.length + ' صنف';
    const tag = ({ p, k }) => {
        if (alertFilterV === 'dead') return `<span class="exp-tag t-low">🕸 ${k.dead >= 99999 ? 'لا مبيعات خلال ' + deadDays() + ' يوماً' : 'بلا مبيعات منذ ' + k.dead + ' يوماً'} · المتوفر: ${escapeHtml(stockLabel(p))}</span>`;
        if (alertFilterV === 'low' || (k.days === null || !k.m6)) return `<span class="exp-tag t-low">📉 كمية قليلة: ${escapeHtml(stockLabel(p))}</span>`;
        if (k.expired) return `<span class="exp-tag t-exp">⛔ منتهية · ${k.date}${k.bq ? ' · ' + btFmt(k.bq, p) : ''}</span>`;
        const cls = k.m1 ? 't-m1' : k.m3 ? 't-m3' : 't-m6';
        return `<span class="exp-tag ${cls}">⏳ ${k.date} · ${k.days} يوم${k.bq ? ' · ' + btFmt(k.bq, p) : ''}</span>`;
    };
    const cont = document.getElementById('alertsContainer'); if (!cont.__alSel) { cont.__alSel = 1; cont.addEventListener('click', ev => { if (!alSelOn) return; const it = ev.target.closest('.al-it'); if (!it) return; ev.preventDefault(); ev.stopPropagation(); const id = parseInt(it.dataset.id); if (alSel.has(id)) alSel.delete(id); else alSel.add(id); it.classList.toggle('sel', alSel.has(id)); alSelUi(); }, true); }
    alSel = new Set([...alSel].filter(id => alertListIds.includes(id)));
    cont.classList.toggle('al-selmode', alSelOn);
    cont.innerHTML = list.map(x => `<div class="al-it ${alSel.has(x.p.id) ? 'sel' : ''}" data-id="${x.p.id}">${productCardHtml(x.p, tag(x))}<i class="al-ck"></i></div>`).join('') ||
        (alertFilterV === 'dead' && !deadOk ? `<div class="empty-state empty-wide"><div class="empty-ico">⏳</div><div>جارٍ تحميل مبيعات الفترة لتحديد المواد الراكدة...</div></div>` : `<div class="empty-state empty-wide"><div class="empty-ico">✅</div><div>لا توجد أصناف ضمن هذا التنبيه</div></div>`);
    if (alertFilterV === 'dead' && !deadOk && typeof deadEnsure === 'function') deadEnsure();
    alSelUi();
    alPhN = all.filter(x => x.k.any).length;
    try { if (typeof docRenderAlertBox === 'function') docRenderAlertBox(alTab === 'dr'); } catch (e) { /* تجاهل */ }
    alUpdateTabs();
}

// الشاشة الأولى: انتظر حالة الدخول، وإلا اذهب لشاشة الدخول
document.body.dataset.view = 'splash';
// إن كان هناك مستخدم مسجَّل سابقاً ننتظر استعادة جلسته أطول قبل عرض شاشة الدخول (لا نُظهرها ثم نخفيها)
let _hadSess = false; try { _hadSess = !!localStorage.getItem('diwanHadSess'); } catch (e) { /* تجاهل */ }   // الجلسة عند Firebase تُحفظ في IndexedDB لا localStorage، فنحفظ علامة خاصة بنا
splashTimer = setTimeout(() => { if (currentView === 'splash') showView('login'); }, _hadSess ? 15000 : 3500);

// فتح سريع: إن كانت هناك جلسة سابقة نعرض الرئيسية فوراً من البيانات المحلية بالصلاحيات المحفوظة، ويكتمل التحقق من الحساب في الخلفية
// (إن تبيّن أن الجلسة انتهت أو عُطّل الحساب تعود شاشة الدخول تلقائياً)
try {
    const sr = localStorage.getItem('diwanHadSess'); let ok = false;
    if (sr === 'owner') { userRole = 'owner'; userName = 'المدير'; ok = true; }
    else if (sr === 'staff') { const rc = JSON.parse(localStorage.getItem('diwanRoleCache') || 'null'); if (rc && rc.doc && rc.doc.active !== false) { userRole = 'staff'; userPerms = rc.doc.perms || {}; userName = rc.doc.name || ''; window.userOrd = parseInt(rc.doc.ord) || 0; ok = true; } }
    if (ok) { document.body.classList.add('admin-mode'); if (typeof applyRoleUI === 'function') applyRoleUI(); clearTimeout(splashTimer); showView('home'); }
} catch (e) { /* تجاهل: نكمل بالمسار العادي */ }

// ============================================================================
// سحب للأسفل للتحديث (بدون إعادة تحميل التطبيق): يجلب أحدث البيانات ويبقى بنفس الشاشة والتبويب
// ============================================================================
let ptrBusy = false;
async function softRefresh() {
    if (ptrBusy) return; ptrBusy = true;
    const y = window.scrollY;
    try {
        if (typeof syncLocalRecords === 'function' && isFirebaseReady && navigator.onLine) { try { await syncLocalRecords(false); } catch (e) { /* تجاهل */ } }
        const jobs = [];
        window.__forceCloud++;   // السحب للتحديث طلب صريح: يتجاوز بوّابة المدة
        try {
        if (typeof puLoad === 'function' && can('purchases')) jobs.push(puLoad());
        if (typeof loadInvoices === 'function' && can('sell')) jobs.push(loadInvoices());
        if (typeof lgLoad === 'function' && can('purchases')) jobs.push(lgLoad());
        } finally { window.__forceCloud = Math.max(0, window.__forceCloud - 1); }
        await Promise.allSettled(jobs);   // (الاستدعاءات أعلاه داخل withForceCloud)
        const editing = (currentView === 'purch' && (puTabName || 'new') === 'new') || (currentView === 'bill' && (currentBillTab || 'new') === 'new');
        if (!editing && currentView !== 'splash' && currentView !== 'login') showView(currentView);   // يبقى بنفس الشاشة والتبويب
        window.scrollTo(0, y);
        try { Swal.fire({ icon: 'success', title: 'تم التحديث', toast: true, position: 'bottom', showConfirmButton: false, timer: 1200 }); } catch (e) { /* تجاهل */ }
    } catch (e) { /* تجاهل */ }
    ptrBusy = false;
}
(function setupPullToRefresh() {
    const ind = document.createElement('div'); ind.id = 'ptrInd'; ind.innerHTML = '<span>↓</span>'; document.body.appendChild(ind);
    const BLOCK = '#bottomSheet, .bottom-sheet, .modal-card, .swal2-container, #barcodeModal, #zoomModal, #formModal, input, textarea, select, .pu-d-scroll, .no-ptr';
    let sy = 0, dy = 0, on = false, sc = null;
    const scrollParent = el => { for (let e = el; e && e !== document.body && e !== document.documentElement; e = e.parentElement) { const o = getComputedStyle(e).overflowY; if ((o === 'auto' || o === 'scroll') && e.scrollHeight > e.clientHeight + 1) return e; } return null; };
    document.addEventListener('touchstart', ev => {
        on = false; if (ptrBusy || ev.touches.length !== 1 || currentView === 'splash' || currentView === 'login') return;
        if (ev.target.closest && ev.target.closest(BLOCK)) return;
        sc = scrollParent(ev.target);
        if ((sc ? sc.scrollTop : window.scrollY) > 0) return;
        sy = ev.touches[0].clientY; dy = 0; on = true;
    }, { passive: true });
    document.addEventListener('touchmove', ev => {
        if (!on) return;
        dy = ev.touches[0].clientY - sy;
        if (dy <= 0 || (sc ? sc.scrollTop : window.scrollY) > 0) { ind.className = ''; ind.style.transform = ''; if (dy <= 0) on = false; return; }
        const t = Math.min(dy * 0.5, 64);
        ind.className = 'pull' + (dy > 80 ? ' ready' : ''); ind.style.transform = 'translate(-50%,' + t + 'px)'; ind.firstChild.textContent = dy > 80 ? '⟳' : '↓';
    }, { passive: true });
    const end = () => {
        if (!on) return; on = false;
        const go = dy > 80; ind.className = go ? 'pull spin' : ''; ind.style.transform = go ? 'translate(-50%,48px)' : '';
        if (go) softRefresh().finally(() => { ind.className = ''; ind.style.transform = ''; });
    };
    document.addEventListener('touchend', end, { passive: true }); document.addEventListener('touchcancel', end, { passive: true });
})();

// الأمان: فصل التكلفة إلى مجموعة pharmacy_cost المقفلة على المدير (ثم الأدوار والمستخدمون)
const COST_RULE = `match /pharmacy_cost/{id} {
  allow read: if request.auth != null && (request.auth.uid == "VrZUN6AMvTPMklvhlZcwKlqJciY2" || get(/databases/$(database)/documents/pharmacy_users/$(request.auth.uid)).data.perms.get("scanCost", false) == true);
  allow write: if request.auth != null && request.auth.uid == "VrZUN6AMvTPMklvhlZcwKlqJciY2";
}`;
function costLeftovers() { return Object.entries(stockMap).filter(([, s]) => s && COST_FIELDS.some(f => f in s)).map(([id]) => id); }
async function openCostSplit() {
    if (!currentUser || !isFirebaseReady) { Swal.fire({ icon: 'error', title: 'سجّل الدخول أولاً', confirmButtonColor: '#0f1c38' }); return; }
    const withCost = products.filter(p => parseFloat(p.costPrice) > 0 || p.lastPurchase || parseFloat(p.markupPct) > 0).length;
    const left = costLeftovers().length;
    const state = !costSplitOn ? 'غير مفعّل' : left ? 'مفعّل — بقي ' + left + ' مستند فيه تكلفة في المكان القديم' : 'مفعّل ومؤمَّن ✅';
    const r = await Swal.fire({
        title: 'فصل سعر الشراء (التكلفة)', showCancelButton: true, cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
        showConfirmButton: !costSplitOn || left > 0, confirmButtonText: !costSplitOn ? '① نسخ وتفعيل' : '② تأمين: حذف من المكان القديم',
        html: `<div class="sw-form"><div class="sw-info">الحالة: <b>${state}</b><br>أصناف لها تكلفة: <b>${fmtNum(withCost)}</b></div>
            <small>الخطوة ①: تُنزَّل نسخة كاملة، ثم تُنسخ التكلفة وآخر وارد ونسبة الربح إلى مجموعة مقفلة عليك. لا يتغير شيء في عملك.<br>الخطوة ②: بعد أن تتأكد أن كل شيء ظاهر كما كان، تُحذف هذه الحقول من المكان القديم، فلا يراها أي مستخدم آخر مستقبلاً.</small>
            ${costSplitOn ? '' : '<small>تحتاج أولاً أن تضيف هذه القاعدة في Firebase ← Firestore ← Rules داخل match /databases/{database}/documents، ثم Publish:</small><div class="sw-info" dir="ltr" style="font-size:.75rem;white-space:pre-wrap;text-align:left">' + escapeHtml(COST_RULE) + '</div>'}</div>` });
    if (!r.isConfirmed) return;
    if (!costSplitOn) await costSplitStep1(); else await costSplitStep2();
}
async function costSplitStep1() {
    if (!requireOnline() || !writesAllowed()) return;
    const h = Prog.start('تأمين التكلفة — الخطوة ①', { text: 'نسخة احتياطية...', indeterminate: false });
    try {
        await downloadFile('diwan-before-cost-split-' + todayStamp() + '.json', JSON.stringify(buildFullBackup()), 'application/json');
        h.set(15, 'فحص القاعدة...');
        try { await db.collection('pharmacy_cost').doc('_meta').set({ on: false, test: true }); }
        catch (e) { h.fail('القاعدة غير مضافة بعد'); Swal.fire({ icon: 'error', title: 'القاعدة غير مضافة بعد', html: 'أضف هذه القاعدة في Firebase ثم أعد المحاولة:<div class="sw-info" dir="ltr" style="font-size:.75rem;white-space:pre-wrap;text-align:left">' + escapeHtml(COST_RULE) + '</div>', confirmButtonColor: '#0f1c38' }); return; }
        const docs = products.map(p => { const o = { id: p.id }; COST_FIELDS.forEach(f => { if (p[f] !== undefined && p[f] !== null) o[f] = p[f]; }); return o; });
        for (let i = 0; i < docs.length; i += 20) {
            const b = db.batch();
            docs.slice(i, i + 20).forEach(o => b.set(db.collection('pharmacy_cost').doc(String(o.id)), JSON.parse(JSON.stringify(o))));
            await fsCommit(b);
            h.set(20 + 65 * Math.min(i + 20, docs.length) / docs.length, 'نسخ ' + fmtNum(Math.min(i + 20, docs.length)) + ' من ' + fmtNum(docs.length));
        }
        h.set(90, 'التحقق من النسخ...');
        const snap = await db.collection('pharmacy_cost').get();
        const n = snap.docs.filter(d => d.id !== '_meta').length;
        if (n < docs.length) throw new Error('عدد المستندات المنسوخة ' + n + ' أقل من المتوقع ' + docs.length);
        await db.collection('pharmacy_cost').doc('_meta').set({ on: true, at: new Date().toISOString(), count: n });
        costSplitOn = true; docs.forEach(o => { costMap[String(o.id)] = o; });
        h.ok('نُسخت التكلفة (' + fmtNum(n) + ' صنف)');
        Swal.fire({ icon: 'success', title: 'تم نسخ التكلفة', html: 'نُسخ <b>' + fmtNum(n) + '</b> صنفاً إلى المكان المقفل.<br>تصفّح التطبيق وتأكد أن الأسعار وآخر وارد كما هي، ثم نفّذ الخطوة ② من نفس الزر.', confirmButtonColor: '#0f1c38' });
    } catch (e) { h.fail('تعذر الإكمال', (e && e.message) || String(e)); Swal.fire({ icon: 'error', title: 'تعذر الإكمال', text: (e && e.message) || String(e), confirmButtonColor: '#0f1c38' }); }
}
async function costSplitStep2() {
    if (!requireOnline() || !writesAllowed()) return;
    const ids = costLeftovers(), F = fv(); if (!F) return;
    const c = await Swal.fire({ icon: 'warning', title: 'تأمين التكلفة؟', text: 'ستُحذف التكلفة من المكان القديم لـ ' + ids.length + ' مستند. تأكد أنك رأيت الأسعار وآخر وارد سليمة في التطبيق.', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، أمّن', cancelButtonText: 'إلغاء' });
    if (!c.isConfirmed) return;
    const h = Prog.start('تأمين التكلفة — الخطوة ②', { text: 'جاري التأمين...', indeterminate: false });
    try {
        for (let i = 0; i < ids.length; i += 20) {
            const b = db.batch();
            ids.slice(i, i + 20).forEach(id => { const u = {}; COST_FIELDS.forEach(f => { u[f] = F.delete(); }); b.update(db.collection('pharmacy_stock').doc(id), u); });
            await fsCommit(b);
            h.set(95 * Math.min(i + 20, ids.length) / ids.length, 'أُمّن ' + fmtNum(Math.min(i + 20, ids.length)) + ' من ' + fmtNum(ids.length));
        }
        ids.forEach(id => { if (stockMap[id]) COST_FIELDS.forEach(f => { delete stockMap[id][f]; }); });
        h.ok('تم تأمين التكلفة');
        Swal.fire({ icon: 'success', title: 'تم التأمين', text: 'صارت التكلفة في مجموعة مقفلة عليك فقط.', confirmButtonColor: '#0f1c38' });
    } catch (e) { h.fail('تعذر التأمين', (e && e.message) || String(e)); Swal.fire({ icon: 'error', title: 'تعذر التأمين', text: (e && e.message) || String(e), confirmButtonColor: '#0f1c38' }); }
}

// ============================================================================
// المستخدمون والصلاحيات
// كل موظف حساب Firebase حقيقي (بريد داخلي + رمز سري)، وصلاحياته في pharmacy_users/{uid}،
// وقواعد Firestore (firestore.rules) هي التي تفرضها فعلاً، والواجهة تُخفي الأزرار فقط.
// ============================================================================
const PERM_LABELS = { customers: 'الزبائن: عرض الآجل وتسديد الدفعات', posCost: 'شاشة البيع: خصم بسعر الكلفة', sell: 'إصدار الفواتير (البيع)', stockView: 'عرض المخزن والكميات', stockEdit: 'تعديل المواد والكميات والجرد', purchases: 'الوارد والمذاخر والسجلات', catalog: 'سجل الأدوية (تسعير وكميات وإضافة سريعة — يشمل تعديل المواد)', scan: 'فاحص المادة (سعر البيع وتواريخ الانتهاء)', scanDisc: 'فاحص المادة: حد الخصم وحاسبة الخصم', scanDel: 'فاحص المادة: حذف تواريخ الانتهاء (يحتاج تعديل المواد)', overSell: 'البيع: تجاوز المخزون للمواد المجرودة', scanCost: 'فاحص المادة: سعر الشراء والربح', newItem: 'إضافة صنف جديد أو ربط باركود عند مسح باركود غير مسجّل', invList: 'قوائم الجرد (إدخال الأعداد والأسعار وتحديث المخزن منها)', cancelOwn: 'إلغاء فواتيره هو (تُرجَع الكميات إلى المخزن)', deleteOwn: 'حذف فواتيره الملغاة نهائياً', followups: 'المتابعات (وعود المندوبين والمواد المأخوذة)', doseCalc: 'حاسبة الجرعات (القواعد المعتمدة فقط)' };
const PERM_PRESETS = { seller: { sell: true, stockView: true }, manager: { sell: true, stockView: true, stockEdit: true, catalog: true } };
function loginKey(n) { return String(n || '').trim().toLowerCase().replace(/\s+/g, '_').replace(/[\/#?\[\]\.]/g, ''); }

async function resolveRole(user) {
    userRole = 'staff'; userPerms = {}; userName = ''; window.userOrd = 0;
    if (user.uid === OWNER_UID) { userRole = 'owner'; userName = 'المدير'; window.userOrd = 1; setTimeout(() => { userEnsureOrds().catch(() => { }); }, 4000); return true; }
    let doc = null, failed = false;
    const RK = 'diwanRoleCache';
    try { const s = await Promise.race([db.collection('pharmacy_users').doc(user.uid).get(), new Promise((_, no) => setTimeout(() => no(new Error('timeout')), 6000))]); doc = s.exists ? s.data() : null; } catch (e) { failed = true; }   // مهلة 6 ثوانٍ: واي فاي بلا إنترنت يعلّق الطلب طويلاً
    if (failed) {   // لا اتصال: نعتمد آخر صلاحيات حُفظت على هذا الجهاز لنفس الحساب (تتحدّث وتُتحقق من السحابة عند توفر الإنترنت)
        try { const c = JSON.parse(localStorage.getItem(RK)); if (c && c.uid === user.uid && c.doc && c.doc.active !== false) { userPerms = c.doc.perms || {}; userName = c.doc.name || ''; window.userOrd = parseInt(c.doc.ord) || 0; return true; } } catch (e) { /* تجاهل */ }
        // لا نسخة صلاحيات محفوظة (حساب لم يدخل من قبل بهذه النسخة): المستخدم مسجَّل أصلاً في Firebase، فلا نطرده بسبب انقطاع الإنترنت.
        // نمنحه صلاحية البائع الدنيا مؤقتاً (البيع والعرض) ولا تُحفظ، والقواعد في السحابة هي التي تفرض الصلاحيات الحقيقية، ويُعاد التحقق فور رجوع الإنترنت.
        userPerms = { sell: true, stockView: true }; userName = user.displayName || ''; window.__roleProvisional = true;
        if (!window.__roleRetry) { window.__roleRetry = true; const again = async () => { if (!navigator.onLine || !auth.currentUser) return; window.removeEventListener('online', again); window.__roleRetry = false; try { const ok = await resolveRole(auth.currentUser); if (ok) { window.__roleProvisional = false; applyRoleUI(); } } catch (e) { window.__roleRetry = false; } }; window.addEventListener('online', again); setTimeout(() => { if (window.__roleRetry && navigator.onLine) again(); }, 20000); }
        return true;
    }
    if (doc && doc.active !== false) { try { localStorage.setItem(RK, JSON.stringify({ uid: user.uid, doc: { name: doc.name || '', perms: doc.perms || {}, ord: doc.ord || 0, active: true } })); } catch (e) { /* تجاهل */ } }
    else { try { localStorage.removeItem(RK); } catch (e) { /* تجاهل */ } }
    if (!doc || doc.active === false) {
        try { await auth.signOut(); } catch (e) { /* تجاهل */ }
        currentUser = null; document.body.classList.remove('admin-mode', 'role-staff');
        showView('login');
        const err = document.getElementById('gateError'); if (err) { err.innerText = doc ? 'هذا الحساب معطّل. راجع المدير.' : 'هذا الحساب غير مفعّل في النظام. راجع المدير.'; err.style.display = 'block'; }
        return false;
    }
    userPerms = doc.perms || {}; userName = doc.name || ''; window.userOrd = parseInt(doc.ord) || 0;
    return true;
}
// يمنح كل مستخدم قديم بلا رقم تسلسلي رقماً بحسب تاريخ إنشاء حسابه (يعمل عند دخول المدير)
async function userEnsureOrds() {
    if (!cloudReady() || !navigator.onLine || userRole !== 'owner' || (typeof recvOnly === 'function' && recvOnly())) return;
    const snap = await db.collection('pharmacy_users').get(); const all = [];
    snap.forEach(d => all.push({ id: d.id, ...d.data() }));
    let mx = Math.max(1, ...all.map(u => parseInt(u.ord) || 0));
    const todo = all.filter(u => !(parseInt(u.ord) > 0)).sort((a, b) => String(a.createdAt || '').localeCompare(String(b.createdAt || '')));
    for (const u of todo) { mx++; await db.collection('pharmacy_users').doc(u.id).update({ ord: mx }); }
}
function applyRoleUI() {
    const b = document.body;
    b.classList.toggle('role-staff', userRole !== 'owner');
    Object.keys(PERM_LABELS).forEach(p => b.classList.toggle('can-' + p.toLowerCase(), can(p)));
    const t = document.querySelector('#homeView .page-title');
    if (t) t.textContent = userRole === 'owner' ? '🏠 الرئيسية' : '👤 ' + userName;
}

// ---------- إدارة المستخدمين (للمدير) ----------
function secAuth() {
    const app = firebase.apps.find(a => a.name === 'sec') || firebase.initializeApp(firebaseConfig, 'sec');
    return app.auth();
}
const permBoxes = (cur) => Object.keys(PERM_LABELS).map(p => `<label class="pu-chk"><input type="checkbox" class="uPerm" data-p="${p}" ${cur && cur[p] ? 'checked' : ''}><span>${PERM_LABELS[p]}</span></label>`).join('');
const readPerms = () => { const o = {}; document.querySelectorAll('.uPerm').forEach(c => { if (c.checked) o[c.dataset.p] = true; }); if (o.deleteOwn) o.cancelOwn = true; if (o.cancelOwn || o.ownInv) o.sell = true; if (o.catalog) o.stockEdit = true; if (o.sell || o.stockEdit || o.purchases || o.invList) o.stockView = true; return o; };
let usersCache = [];
async function openUsers() {
    if (userRole !== 'owner') return;
    if (!requireOnline()) return;
    { const cm = document.getElementById('catModal'); if (cm && (!cm.style.display || cm.style.display === 'none') && typeof openCategoryManager === 'function') openCategoryManager(); }
    // تظهر الشاشة فوراً (بآخر قائمة محفوظة إن وُجدت) مع شريط التقدّم، ثم تُحدَّث بعد القراءة من السحابة
    shScreen('usersScr', 'المستخدمون والصلاحيات', usersCache.length ? usersHtml() : '<div class="bill-none">جاري تحميل المستخدمين...</div>');
    const h = Prog.start('تحميل المستخدمين', { text: 'جاري القراءة من السحابة...' });
    try {
        let snap; try { snap = await db.collection('pharmacy_users').get(); } catch (e1) { snap = await db.collection('pharmacy_users').get({ source: 'server' }); }   // خلل داخلي عابر في ذاكرة Firestore المحلية: نقرأ من الخادم مباشرة
        usersCache = [];
        snap.forEach(d => usersCache.push({ uid: d.id, ...d.data() }));
        // ترحيل لمرة واحدة: الخيار العام القديم «سعر الكلفة» يصير صلاحية لكل مستخدم بيع
        try {
            const c = typeof scCfg === 'function' ? scCfg() : null;
            if (c && c.posCostChip) {
                for (const u of usersCache) if (u.perms && u.perms.sell && !u.perms.posCost) { u.perms.posCost = true; await db.collection('pharmacy_users').doc(u.uid).update({ 'perms.posCost': true }); }
                c.posCostChip = false; scSave(c);
            }
        } catch (e2) { /* تجاهل */ }
        h.ok('تم التحميل');
    } catch (e) { h.fail('تعذر القراءة'); shScreenClose('usersScr'); Swal.fire({ icon: 'error', title: 'تعذر قراءة المستخدمين', html: ((e && e.code === 'permission-denied') ? 'أضف قواعد المستخدمين في Firebase أولاً (ملف firestore.rules).' : 'تعذّرت القراءة من السحابة. تحقق من الاتصال ثم أعد المحاولة، وإن تكرر أغلق التطبيق وافتحه من جديد.') + '<br><small>' + escapeHtml(e.message || '') + '</small>', confirmButtonColor: '#0f1c38' }); return; }
    shScreen('usersScr', 'المستخدمون والصلاحيات', usersHtml());
}
function usersHtml() {
    const chev = '<i>‹</i>';
    const list = usersCache.map(u => `<button type="button" class="set-nav" onclick="userEdit('${u.uid}')"><div><b>${escapeHtml(u.name)}${u.active === false ? ' <em class="tg bad">معطّل</em>' : ''}</b><small>${Object.keys(u.perms || {}).filter(p => PERM_LABELS[p] && p !== 'stockView').map(p => PERM_LABELS[p]).join(' • ') || 'عرض فقط'}</small></div>${chev}</button>`).join('') || '<div class="bill-none">لا يوجد مستخدمون بعد.</div>';
    const html = `<h5 class="set-sec">المستخدمون</h5><div class="us-list">${list}</div>
        <button type="button" class="icon-btn primary-btn us-add" onclick="userAdd()">+ إضافة مستخدم</button>`;
    return html;
}
// ---------- نموذج المستخدم (إضافة / تعديل) كشاشة داخل الإعدادات ----------
const PERM_GROUPS = [
    ['المبيعات', ['sell', 'ownInv', 'cancelOwn', 'deleteOwn', 'posCost', 'customers', 'overSell']],
    ['المخزن', ['stockView', 'stockEdit', 'catalog', 'newItem', 'invList']],
    ['الوارد والسجلات', ['purchases']],
    ['فاحص المادة', ['scan', 'scanDisc', 'scanCost', 'scanDel']],
    ['المتابعات', ['followups']]
];
const PERM_TXT = {
    sell: ['إصدار الفواتير', 'البيع من شاشة البيع.'],
    ownInv: ['فواتيره فقط', 'لا يرى إلا الفواتير التي أصدرها بنفسه ولا يرى فواتير بقية الموظفين. إن لم تُفعَّل رأى كل الفواتير. صلاحية «الزبائن» تتجاوزها لأنها تعرض الآجل لكل الفواتير. يتطلب صلاحية البيع.'],
    customers: ['الزبائن وتسديد الدفعات', 'تظهر له أيقونة الزبائن: يرى الآجل على كل الزبائن ويسجّل دفعات التسديد (تُحفظ باسمه). لا يستطيع تعديل أي شيء آخر في الفواتير. مغلق افتراضياً.'],
    posCost: ['شاشة البيع: خصم بسعر الكلفة', 'يظهر له زر «سعر الكلفة» في شاشة البيع، ويكشف له سعر الشراء مقرّباً. مغلق افتراضياً.'],
    overSell: ['تجاوز المخزون', 'يستطيع بيع كمية أكبر من المتوفر في المواد المجرودة بعد تأكيد، ويُسجَّل التجاوز. إن لم تُفعَّل مُنع من ذلك. يتطلب صلاحية البيع. مغلق افتراضياً.'],
    cancelOwn: ['إلغاء فواتيره', 'يلغي فواتيره هو وتُرجَع الكميات إلى المخزن. يتطلب صلاحية البيع.'],
    deleteOwn: ['حذف فواتيره الملغاة نهائياً', 'يتطلب صلاحية إلغاء الفواتير.'],
    stockView: ['عرض المخزن والكميات', 'رؤية الأصناف وكمياتها.'],
    stockEdit: ['تعديل المواد والكميات والجرد', 'تعديل بيانات الأصناف وجردها.'],
    catalog: ['سجل الأدوية', 'التسعير والكميات والإضافة السريعة، ويشمل تعديل المواد.'],
    newItem: ['إضافة صنف من الباركود', 'إضافة صنف جديد أو ربط باركود عند مسح باركود غير مسجّل.'],
    invList: ['قوائم الجرد', 'إدخال الأعداد والأسعار وتحديث المخزن منها.'],
    purchases: ['الوارد والمذاخر والسجلات', 'فواتير الوارد والمذاخر وسجلاتها.'],
    scan: ['فاحص المادة', 'سعر البيع وتواريخ الانتهاء.'],
    scanDisc: ['حد الخصم وحاسبة الخصم', 'داخل فاحص المادة.'],
    scanCost: ['فاحص المادة: سعر الشراء والربح', 'يظهر له داخل فاحص المادة أقل وأعلى وآخر سعر شراء والربح. مغلق افتراضياً، ويحتاج نشر قواعد Firebase المحدّثة.'],
    scanDel: ['حذف تواريخ الانتهاء', 'داخل فاحص المادة، ويتطلب تعديل المواد.'],
    followups: ['المتابعات', 'تسجيل وعود المندوبين والمواد المأخوذة ومتابعتها. خصم الكميات من المخزن يتطلب صلاحية البيع أو تعديل المواد.']
};
const PERM_REQ = { overSell: ['sell'], ownInv: ['sell'], posCost: ['sell'], scanCost: ['scan'], cancelOwn: ['sell'], deleteOwn: ['cancelOwn'], catalog: ['stockEdit'], sell: ['stockView'], stockEdit: ['stockView'], purchases: ['stockView'], invList: ['stockView'], scanDel: ['stockEdit'] };
let usForm = null;   // { uid, dirty }
function usPermRows(cur) {
    return PERM_GROUPS.map(([g, keys]) => `<h5 class="set-sec">${g}</h5>` + keys.map(k => `<div class="qk-row"><div><b>${PERM_TXT[k][0]}</b><small>${PERM_TXT[k][1]}</small></div><label class="setup-sw"><input type="checkbox" class="uPerm" data-p="${k}" ${cur && cur[k] ? 'checked' : ''}><i></i></label></div>`).join('')).join('');
}
function usBind() {
    const root = document.getElementById('userFormScr'); if (!root) return;
    const get = k => root.querySelector(`.uPerm[data-p="${k}"]`);
    root.addEventListener('input', () => { if (usForm) usForm.dirty = true; });
    root.addEventListener('change', e => {
        const t = e.target; if (usForm) usForm.dirty = true;
        if (!t.classList || !t.classList.contains('uPerm')) return;
        const k = t.dataset.p;
        if (t.checked) { const up = x => (PERM_REQ[x] || []).forEach(r => { const c = get(r); if (c && !c.checked) { c.checked = true; up(r); } }); up(k); }
        else { const down = x => Object.keys(PERM_REQ).forEach(d => { if (PERM_REQ[d].includes(x)) { const c = get(d); if (c && c.checked) { c.checked = false; down(d); } } }); down(k); }
    });
    root.querySelectorAll('[data-preset]').forEach(b => b.addEventListener('click', () => {
        const pr = PERM_PRESETS[b.dataset.preset] || {};
        root.querySelectorAll('.uPerm').forEach(c => { c.checked = !!pr[c.dataset.p]; });
        if (usForm) usForm.dirty = true; shToast('تم تطبيق القالب');
    }));
}
function usForm_(u) {
    const isNew = !u;
    const html = `${isNew ? `<div class="form-group"><label>الاسم (يدخل به)</label><input type="text" id="uName" autocomplete="off"></div>` : ''}
        <div class="form-group"><label>${isNew ? 'الرمز السري' : 'رمز سري جديد'}</label><small class="set-hint">${isNew ? '6 خانات على الأقل.' : 'اتركه فارغاً للإبقاء على الرمز الحالي. تغييره ينشئ حساباً جديداً بنفس الاسم.'}</small><input type="text" id="uPin" dir="ltr" autocomplete="off" inputmode="text"></div>
        ${isNew ? '' : `<div class="qk-row"><div><b>الحساب فعّال</b><small>عند الإيقاف لا يستطيع المستخدم تسجيل الدخول.</small></div><label class="setup-sw"><input type="checkbox" id="uActive" ${u.active === false ? '' : 'checked'}><i></i></label></div>`}
        <h5 class="set-sec">قالب سريع</h5>
        <div class="us-presets"><button type="button" class="icon-btn" data-preset="seller">بائع</button><button type="button" class="icon-btn" data-preset="manager">مدير مخزن</button></div>
        ${usPermRows(u ? u.perms : PERM_PRESETS.seller)}
        <div class="us-actions"><button type="button" class="icon-btn primary-btn" onclick="userSave()">${isNew ? 'إنشاء المستخدم' : 'حفظ'}</button>
        ${isNew ? '' : `<button type="button" class="icon-btn" onclick="userPreview('${u.uid}')"><svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2.06 12.35a1 1 0 0 1 0-.7 10.75 10.75 0 0 1 19.88 0 1 1 0 0 1 0 .7 10.75 10.75 0 0 1-19.88 0"/><circle cx="12" cy="12" r="3"/></svg> معاينة صفحة هذا المستخدم</button><button type="button" class="icon-btn" onclick="userEnter('${u.uid}')">🔑 دخول للحساب</button><button type="button" class="icon-btn us-del" onclick="userDelete('${u.uid}')">حذف المستخدم</button>`}</div>`;
    usForm = { uid: u ? u.uid : null, dirty: false };
    if (typeof shScreen === 'function' && shScreen('userFormScr', isNew ? 'مستخدم جديد' : escapeHtml(u.name), html)) {
        const bk = document.querySelector('#userFormScr .sh-back'); if (bk) { bk.removeAttribute('onclick'); bk.onclick = usBack; }
        const body = document.querySelector('#userFormScr .sh-screen-body'); if (body) body.scrollTop = 0;
        usBind();
    }
}
async function usBack() {
    if (usForm && usForm.dirty) {
        const r = await Swal.fire({ icon: 'warning', title: 'تجاهل التغييرات؟', text: 'لم تُحفظ التغييرات على هذا المستخدم.', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'نعم، تجاهل', cancelButtonText: 'متابعة التعديل' });
        if (!r.isConfirmed) return;
    }
    usForm = null; shScreenClose('userFormScr');
}
async function userSave() {
    const f = usForm; if (!f) return;
    const pin = (document.getElementById('uPin').value || '').trim(), perms = readPerms();
    if (!f.uid) {
        const name = (document.getElementById('uName').value || '').trim();
        if (!name) { Swal.fire({ icon: 'warning', title: 'اكتب الاسم', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
        if (pin.length < 6) { Swal.fire({ icon: 'warning', title: 'الرمز 6 خانات على الأقل', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
        if (await userCreate(name, pin, perms)) { usForm = null; shScreenClose('userFormScr'); }
        return openUsers();
    }
    const u = usersCache.find(x => x.uid === f.uid); if (!u) { Swal.fire({ icon: 'warning', title: 'تعذّر تحديد المستخدم', text: 'أعد فتح قائمة المستخدمين ثم حاول مرة أخرى.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const active = document.getElementById('uActive').checked;
    if (pin && pin.length < 6) { Swal.fire({ icon: 'warning', title: 'الرمز 6 خانات على الأقل', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const hp = Prog.start('حفظ المستخدم', { text: 'جاري الحفظ في السحابة...' });
    try {
        if (pin) { await userCreate(u.name, pin, perms, f.uid); }
        else {
            const sv = h2 => Promise.race([h2, new Promise((_, rej) => setTimeout(() => { const te = new Error('انتهت مهلة الحفظ'); te.isTimeout = true; rej(te); }, 20000))]);
            try {
                try { await sv(db.collection('pharmacy_users').doc(f.uid).update({ perms, active })); }
                catch (e1) { if (!/INTERNAL ASSERTION|Unexpected state/i.test((e1 && e1.message) || '')) throw e1; await sv(db.collection('pharmacy_users').doc(f.uid).set({ perms, active }, { merge: true })); }
                if (u.login) { if (active) await db.collection('pharmacy_logins').doc(u.login).set({ email: u.email }); else await db.collection('pharmacy_logins').doc(u.login).delete(); }
            } catch (e2) {
                // انتهاء المهلة أو الحصة: الكتابة باقية في طابور الجهاز وتُرسل لوحدها، فلا نعرض «تعذر الحفظ»
                if (!(isTimeoutErr(e2) || isQuotaErr(e2))) throw e2;
                u.perms = perms; u.active = active;   // تظهر القائمة بالقيم الجديدة فوراً
                if (u.login) { try { (active ? db.collection('pharmacy_logins').doc(u.login).set({ email: u.email }) : db.collection('pharmacy_logins').doc(u.login).delete()).catch(() => { }); } catch (e3) { /* تجاهل */ } }
                hp.ok(isQuotaErr(e2) ? 'حُفظ على الجهاز: الحصة المجانية منتهية' : QUEUED_MSG);
                Swal.fire({ icon: 'info', title: isQuotaErr(e2) ? 'الحصة المجانية منتهية' : QUEUED_MSG, text: isQuotaErr(e2) ? QUOTA_MSG : '', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
                usForm = null; shScreenClose('userFormScr'); openUsers(); return;
            }
        }
        hp.ok('تم الحفظ'); usForm = null; shScreenClose('userFormScr'); shToast('تم الحفظ ✓');
    } catch (e) {
        if (isQuotaErr(e)) { hp.ok('حُفظ على الجهاز: الحصة المجانية منتهية'); Swal.fire({ icon: 'info', title: 'الحصة المجانية منتهية', text: QUOTA_MSG, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
        hp.fail('تعذر الحفظ'); Swal.fire({ icon: 'error', title: 'تعذر الحفظ', text: (e && e.message) || String(e), confirmButtonColor: '#0f1c38' }); return;
    }
    openUsers();
}
async function userDelete(uid) {
    const u = usersCache.find(x => x.uid === uid); if (!u) return;
    const c = await Swal.fire({ icon: 'warning', title: 'حذف ' + escapeHtml(u.name) + '؟', text: 'لن يستطيع الدخول بعد الآن.', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'حذف', cancelButtonText: 'رجوع' });
    if (!c.isConfirmed) return;
    try { await db.collection('pharmacy_users').doc(uid).delete(); if (u.login) await db.collection('pharmacy_logins').doc(u.login).delete(); }
    catch (e) { Swal.fire({ icon: 'error', title: 'تعذر الحذف', text: e.message, confirmButtonColor: '#0f1c38' }); return; }
    usForm = null; shScreenClose('userFormScr'); openUsers();
}
function userAdd() { usForm_(null); }
async function userCreate(name, pin, perms, replaceUid) {
    const key = loginKey(name);
    const h = Prog.start('إنشاء المستخدم', { text: 'جاري الإنشاء...' });
    try {
        const ex = await db.collection('pharmacy_logins').doc(key).get();
        if (ex.exists && !replaceUid) throw new Error('الاسم مستخدم. اختر اسماً آخر.');
        const email = Math.random().toString(36).slice(2, 10) + Date.now().toString(36) + '@diwan.local';
        const sa = secAuth();
        const cred = await sa.createUserWithEmailAndPassword(email, pin);
        const uid = cred.user.uid; await sa.signOut();
        let ord = 0;
        if (replaceUid) { try { const o = await db.collection('pharmacy_users').doc(replaceUid).get(); if (o.exists) ord = parseInt(o.data().ord) || 0; } catch (e) { /* تجاهل */ } }
        if (!ord) { const all = await db.collection('pharmacy_users').get(); all.forEach(d => { ord = Math.max(ord, parseInt(d.data().ord) || 0); }); ord = Math.max(ord, 1) + 1; }   // المدير = 1، ثم المستخدمون بحسب أقدمية الإنشاء
        await db.collection('pharmacy_users').doc(uid).set({ name, login: key, email, perms, active: true, ord, createdAt: new Date().toISOString() });
        await db.collection('pharmacy_logins').doc(key).set({ email });
        if (replaceUid) { try { await db.collection('pharmacy_users').doc(replaceUid).delete(); } catch (e) { /* تجاهل */ } }
        h.ok('تم إنشاء ' + name + ' — يدخل من صفحة الدخول باسمه ورمزه');
        return true;
    } catch (e) {
        h.fail('تعذر الإنشاء', (e && e.message) || String(e));
        return false;
    }
}
function userEdit(uid) { const u = usersCache.find(x => x.uid === uid); if (u) usForm_(u); }

// ---------- معاينة صفحة مستخدم (للمدير): عرض فقط، تُمنع كل عمليات الكتابة ----------
let pvSaved = null;
const PV_MSG = 'وضع المعاينة: العمليات معطّلة';
const pvOrig = {};
function pvBlock(on) {
    try {
        const F = firebase.firestore, targets = [['DocumentReference', ['set', 'update', 'delete']], ['WriteBatch', ['commit']], ['Firestore', ['runTransaction']]];
        targets.forEach(([cn, names]) => names.forEach(n => { const proto = F[cn] && F[cn].prototype; if (!proto || !proto[n]) return;
            const k = cn + '.' + n;
            if (on) { if (!pvOrig[k]) { pvOrig[k] = proto[n]; proto[n] = function () { return Promise.reject(new Error(PV_MSG)); }; } }
            else if (pvOrig[k]) { proto[n] = pvOrig[k]; delete pvOrig[k]; }
        }));
    } catch (e) { /* تجاهل */ }
}
// دخول المدير لحساب مستخدم: نفس المعاينة لكن العمليات فعلية (حفظ وبيع وتعديل) وتُنسب لهذا المستخدم، مع بقاء جلسة المدير الحقيقية (بلا رمز سري)
async function userEnter(uid) {
    const u = usersCache.find(x => x.uid === uid); if (!u || pvSaved) return;
    const r = await Swal.fire({ icon: 'question', title: 'الدخول إلى حساب «' + escapeHtml(u.name || '') + '»؟', html: 'ستعمل بصلاحيات هذا المستخدم وبصفحاته، وكل عملية تُنفَّذ ستُحفظ فعلياً وتُنسب إليه.<br><small>للعرض فقط دون تنفيذ استعمل «معاينة».</small>', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'دخول', cancelButtonText: 'إلغاء' });
    if (r.isConfirmed) userPreview(uid, true);
}
function userPreview(uid, act) {
    const u = usersCache.find(x => x.uid === uid); if (!u || pvSaved) return;
    pvSaved = { role: userRole, perms: userPerms, name: userName, ord: window.userOrd, act: !!act, sh: window.__shSnap ? window.__shSnap() : null, edit: uid };
    if (window.__shRetClear) window.__shRetClear();   // لا نعيد الإعدادات أثناء المعاينة
    try { ['usersScr', 'userFormScr', 'trashScr', 'cloudScr'].forEach(i => { if (typeof shScreenClose === 'function') shScreenClose(i); }); closeCategoryManager(); } catch (e) { /* تجاهل */ }   // تُغلق الإعدادات كاملة: المعاينة تعرض التطبيق كما يراه المستخدم
    userRole = 'staff'; userPerms = Object.assign({}, u.perms || {}); userName = u.name || '';
    if (act) { window.__actAs = { uid: u.uid, name: u.name || '' }; window.userOrd = parseInt(u.ord) || 0; } else { pvBlock(true); window.__pvOn = true; }
    const d = document.createElement('div'); d.id = 'pvBar'; d.className = 'pv-bar'; d.dir = 'rtl';
    d.innerHTML = act ? `<span>🔑 تعمل بحساب: <b>${escapeHtml(u.name || '')}</b></span><button type="button" onclick="userPreviewExit()">خروج من الحساب</button>` : `<span>👁 معاينة: <b>${escapeHtml(u.name || '')}</b></span><button type="button" onclick="userPreviewExit()">خروج من المعاينة</button>`;
    document.body.appendChild(d); document.body.classList.add('pv-on');
    try { applyRoleUI(); } catch (e) { /* تجاهل */ }
    showView('home'); try { renderAll(); } catch (e) { /* تجاهل */ }
}
function userPreviewExit() {
    if (!pvSaved) return;
    const pvSaved0 = pvSaved.sh, pvBack = pvSaved.edit; userRole = pvSaved.role; userPerms = pvSaved.perms; userName = pvSaved.name; window.userOrd = pvSaved.ord; pvSaved = null; window.__pvOn = false; window.__actAs = null;
    pvBlock(false);
    const d = document.getElementById('pvBar'); if (d) d.remove(); document.body.classList.remove('pv-on');
    try { applyRoleUI(); } catch (e) { /* تجاهل */ }
    const sh = pvSaved0; showView('home'); try { renderAll(); } catch (e) { /* تجاهل */ }
    const back = pvBack;
    try { openCategoryManager(); if (sh && sh.page) shOpen(sh.page); } catch (e) { /* تجاهل */ }
    openUsers().then(() => { if (back) userEdit(back); });
}

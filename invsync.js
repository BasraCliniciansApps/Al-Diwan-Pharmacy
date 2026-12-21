// مزامنة الفواتير الصادرة: حذف ناعم (يصل كل الأجهزة) + طلب حذف بموافقة المدير + تسديد بمعرّفات لا تُفقد ولا تتكرر
// الفكرة: الحذف علامة deleted على المستند نفسه (لا مسح) فيمر في المزامنة التدريجية كأي تعديل؛ والدفعة سجل له pid يُضاف بـ arrayUnion و increment بدل إعادة كتابة الفاتورة كلها.
const INV_TOMB_K = 'diwanInvTomb', INV_PAYQ_K = 'diwanInvPayQ';
let _tombRaw = null, _tombMap = {};
function invTombMap() {
    let raw = null; try { raw = lsGet(INV_TOMB_K); } catch (e) { raw = null; }
    if (raw !== _tombRaw) { _tombRaw = raw; try { _tombMap = JSON.parse(raw) || {}; } catch (e) { _tombMap = {}; } }
    return _tombMap;
}
const invTombHas = id => !!(id && invTombMap()[id]);
function invTombAdd(ids) {
    const m = Object.assign({}, invTombMap()); let ch = false;
    (ids || []).forEach(id => { if (id && !m[id]) { m[id] = Date.now(); ch = true; } });
    if (!ch) return;
    const ks = Object.keys(m); if (ks.length > 3000) ks.sort((a, b) => m[a] - m[b]).slice(0, ks.length - 3000).forEach(k => delete m[k]);
    lsSet(INV_TOMB_K, JSON.stringify(m));
}
function invTombRemove(id) { const m = Object.assign({}, invTombMap()); if (!m[id]) return; delete m[id]; lsSet(INV_TOMB_K, JSON.stringify(m)); }
const invDead = x => !!(x && (x.deleted === true || invTombHas(x.id)));
// إزالة فواتير من كل النسخ المحلية (القائمة، ذاكرة السحابة، المخزن الكامل، سجل المرسل)
function invKill(ids) {
    const set = new Set((ids || []).filter(Boolean)); if (!set.size) return 0;
    try { const list = JSON.parse(lsGet(BILL_LS.list)) || []; lsSet(BILL_LS.list, JSON.stringify(list.filter(x => !(x && set.has(x.id))))); } catch (e) { /* تجاهل */ }
    try { const raw = lsGet(INV_CK); if (raw) { const o = JSON.parse(raw); if (Array.isArray(o)) lsSet(INV_CK, JSON.stringify(o.filter(x => x && !set.has(x.id)))); } } catch (e) { /* تجاهل */ }
    try { const sent = JSON.parse(lsGet(INV_SENT_K)) || {}; let ch = false; set.forEach(id => { if (sent[id]) { delete sent[id]; ch = true; } }); if (ch) lsSet(INV_SENT_K, JSON.stringify(sent)); } catch (e) { /* تجاهل */ }
    try { billAll = (billAll || []).filter(x => !set.has(x.id)); } catch (e) { /* تجاهل */ }
    try { if (typeof InvDB !== 'undefined') set.forEach(id => InvDB.del(id)); } catch (e) { /* تجاهل */ }
    try { if (typeof bill !== 'undefined' && bill && set.has(bill.id) && bill.issued) { bill = emptyInvoice(); lsSet(BILL_LS.draft, JSON.stringify(bill)); } } catch (e) { /* تجاهل */ }
    return set.size;
}
// ---------- الدفعات المعلّقة ----------
function invPayQ() { try { return JSON.parse(lsGet(INV_PAYQ_K)) || []; } catch (e) { return []; } }
function invPayQSet(q) { try { lsSet(INV_PAYQ_K, JSON.stringify(q)); } catch (e) { /* تجاهل */ } window.INV_PAYQ = q.length; try { syncRefresh(); } catch (e) { /* تجاهل */ } }
function invPayQAdd(id, pay) { const q = invPayQ().filter(x => !(x && x.pay && x.pay.pid === pay.pid)); q.push({ id, pay }); invPayQSet(q); }
function invPayQDone(pid) { invPayQSet(invPayQ().filter(x => !(x && x.pay && x.pay.pid === pid))); }
// دمج نسخة السحابة مع دفعات لم تصل بعد (تبقى ظاهرة محلياً ولا تُحسب مرتين)
function invMergePay(c, pend) {
    const have = new Set((c.payments || []).map(p => p && p.pid).filter(Boolean));
    const miss = (pend || []).filter(x => x && x.pay && !have.has(x.pay.pid)); if (!miss.length) return c;
    return Object.assign({}, c, { payments: (c.payments || []).concat(miss.map(x => x.pay)), paid: (Number(c.paid) || 0) + miss.reduce((s, x) => s + (Number(x.pay.amount) || 0), 0) });
}
// تطبيق مستند وصل من السحابة على الخريطة: المحذوف يُزال نهائياً، وما سواه يُدمج مع دفعاته المعلّقة
function invCloudApply(map, x) {
    if (!x || !x.id) return '';
    if (x.deleted === true) { invTombAdd([x.id]); if (map) map.delete(x.id); invKill([x.id]); return 'dead'; }
    if (invTombHas(x.id)) { if (map) map.delete(x.id); return 'dead'; }
    const pend = invPayQ().filter(q => q && q.id === x.id);
    if (map) map.set(x.id, pend.length ? invMergePay(x, pend) : x);
    return 'ok';
}
// ---------- كتابات الحقول (لا إعادة كتابة المستند كله) ----------
function invFS() { return firebase.firestore.FieldValue; }
function invPatch(id, fields) {   // update حقلي؛ إن رفضت القواعد الختم _su نعيد بدونه (دون إيقاف الختم عالمياً)
    const ref = db.collection('pharmacy_invoices').doc(id), base = Object.assign({}, fields, { _u: trustedISO() });
    const pr = ref.update(Object.assign({}, base, { _su: invFS().serverTimestamp() })).catch(e => { if (e && e.code === 'permission-denied') return ref.update(base); throw e; });
    return fsWrite(pr);
}
function invPayPush(id, pay) { return invPatch(id, { payments: invFS().arrayUnion(pay), paid: invFS().increment(Number(pay.amount) || 0) }); }
async function invTombPush(b) {   // حذف ناعم: يرجع 'none' إن لم تصل الفاتورة للسحابة أصلاً
    try { return await invPatch(b.id, { deleted: true, deletedAt: trustedISO(), deletedBy: (typeof actorName === 'function' ? actorName() : ''), delReq: null }); }
    catch (e) { if (e && e.code === 'not-found') return 'none'; throw e; }
}
async function invDelReqPush(b) {
    const me = (typeof currentUser !== 'undefined' && currentUser && ((window.__actAs && window.__actAs.uid) || currentUser.uid)) || '';
    return invPatch(b.id, { delReq: { uid: me, by: (typeof userName !== 'undefined' && userName) || '', at: trustedISO() } });
}
let invPayBusy = false;
async function invPayRetry() {   // لا نعيد الإرسال إلا بعد أن تنتهي كتابات Firestore المعلّقة وتتأكد غياب pid من السيرفر (لا تكرار)
    if (invPayBusy || typeof cloudReady !== 'function' || !cloudReady() || !navigator.onLine) return;
    const q = invPayQ(); if (!q.length) return;
    invPayBusy = true;
    try {
        try { await Promise.race([db.waitForPendingWrites(), new Promise((_, rej) => setTimeout(() => rej(new Error('timeout')), 8000))]); } catch (e) { return; }
        const keep = []; let err = '';
        for (const it of q) {
            try {
                const d = await db.collection('pharmacy_invoices').doc(it.id).get({ source: 'server' });
                if (d.exists) {
                    const c = d.data() || {};
                    if (c.deleted === true || (c.payments || []).some(p => p && p.pid === it.pay.pid)) continue;
                    const r = await invPayPush(it.id, it.pay); if (r !== 'ok') keep.push(it);
                } else {
                    let rec = null; try { rec = (JSON.parse(lsGet(BILL_LS.list)) || []).find(x => x && x.id === it.id); } catch (e) { rec = null; }
                    if (!rec || invTombHas(it.id)) continue;
                    const r = await fsSet(db.collection('pharmacy_invoices').doc(it.id), rec); if (r !== 'ok') keep.push(it);
                }
            } catch (e) { keep.push(Object.assign({}, it, { err: (e && (e.code || e.message)) || 'خطأ' })); if (!err) err = (e && (e.code || e.message)) || 'خطأ'; }
        }
        window.INV_PAYERR = err; invPayQSet(keep);
    } finally { invPayBusy = false; }
}
window.addEventListener('online', () => setTimeout(invPayRetry, 3500));
setTimeout(invPayRetry, 10000); setInterval(invPayRetry, 2 * 60000);
window.INV_PAYQ = invPayQ().length;
function invPayWarnHtml() {
    const n = (window.INV_PAYQ | 0); if (!n) return '';
    const e = String(window.INV_PAYERR || ''), hint = /permission|denied/i.test(e) ? 'لا تملك صلاحية تعديل هذه الفاتورة على السحابة: يلزم أن يسجّل المدير الدفعة.' : e ? 'سبب الخطأ: ' + escapeHtml(e) : 'ستُرسل تلقائياً عند توفر الاتصال.';
    return `<div class="ss-warn"><b>${fmtNum(n)} دفعة لم تصل إلى السحابة بعد</b> (محفوظة على هذا الجهاز):<br><small>${hint}</small></div>`;
}
// ---------- طلبات الحذف (يراجعها المدير) ----------
function invDelReqs() { return (billAll || []).filter(b => b && b.delReq && !invDead(b)); }
function invDelReqBar() {
    if (typeof userRole === 'undefined' || userRole !== 'owner') return '';
    const n = invDelReqs().length; if (!n) return '';
    return `<button type="button" class="ss-link" onclick="invDelReqOpen()">طلبات حذف بانتظار موافقتك (${fmtNum(n)})<small>راجع الفواتير التي طلب المستخدمون حذفها ووافق أو ارفض</small></button>`;
}
function invDelReqOpen() {
    const arr = invDelReqs();
    if (!arr.length) { Swal.close(); return; }
    Swal.fire({
        title: 'طلبات حذف الفواتير', showConfirmButton: false, showCloseButton: true,
        html: `<div class="fu-det" dir="rtl">${arr.map(b => `<div class="fu-dr fm-e"><span dir="ltr">${escapeHtml(b.no || '')}</span><b>${escapeHtml(b.delReq.by || '')}${b.delReq.at ? ' • ' + escapeHtml(fmtDateDMY(String(b.delReq.at).slice(0, 10))) : ''} • ${fmtNum(invTotalOf(b))} د.ع</b></div>
        <div class="fu-acts"><button type="button" class="fu-ab bad" onclick="invDelReqAct('${b.id}','ok')">موافقة وحذف</button><button type="button" class="fu-ab" onclick="invDelReqAct('${b.id}','no')">رفض الطلب</button></div>`).join('')}</div>`
    });
}
async function invDelReqAct(id, act) {
    const b = (billAll || []).find(x => x.id === id); if (!b) return;
    if (act === 'no') {
        const c = await Swal.fire({ icon: 'question', title: 'رفض طلب الحذف؟', text: 'تبقى الفاتورة كما هي ويُزال الطلب.', showCancelButton: true, confirmButtonText: 'رفض الطلب', cancelButtonText: 'رجوع' });
        if (!c.isConfirmed) { invDelReqOpen(); return; }
        const h = Prog.start('رفض الطلب', { text: 'جارٍ الحفظ...' });
        try { await invPatch(id, { delReq: null }); b.delReq = null; h.ok('أُزيل الطلب'); } catch (e) { h.fail('تعذر الحفظ', (e && (e.code || e.message)) || ''); }
        try { renderIssuedList(); } catch (e) { /* تجاهل */ } invDelReqOpen(); return;
    }
    const c = await Swal.fire({ icon: 'warning', title: 'حذف الفاتورة ' + escapeHtml(b.no || '') + ' نهائياً؟', html: 'ستُحذف من كل الأجهزة، وتبقى نسخة منها في سلة المحذوفات.', showCancelButton: true, confirmButtonText: 'نعم، احذفها', cancelButtonText: 'رجوع' });
    if (!c.isConfirmed) { invDelReqOpen(); return; }
    await deleteInvoicePermanently(id, true);
    invDelReqOpen();
}
// دفعة جديدة بمعرّف فريد (pid): يمنع تكرارها عند إعادة الإرسال ويسمح بدمج دفعات جهازين معاً
function invNewPay(amount) {
    const pid = (window.crypto && crypto.randomUUID) ? crypto.randomUUID() : 'p' + Date.now().toString(36) + Math.random().toString(36).slice(2, 10);
    return { pid, at: todayLocalISO(), amount: Number(amount) || 0, by: (typeof userName !== 'undefined' && userName) || (typeof userRole !== 'undefined' && userRole === 'owner' ? 'المدير' : ''), byUid: (typeof currentUser !== 'undefined' && currentUser && ((window.__actAs && window.__actAs.uid) || currentUser.uid)) || '' };
}
// ---------- مستمع حي للفواتير (يقرأ المتغيّر فقط) ----------
// يبدأ بعد أول تحميل ناجح للفواتير (المؤشر diwanCur_inv موجود) ويكمل من نفس المؤشر؛ ما عدا «فواتيري فقط» (يحتاج فهرساً مركّباً فيبقى على الجلب الدوري).
// عند أي خلل يتوقف ويبقى الجلب الدوري القديم يعمل كما هو.
let invLiveUn = null, invLiveBad = 0, invLiveBuf = [], invLiveT = null;
function invLiveEnsure() {
    try {
        if (invLiveUn || invLiveBad || typeof cloudReady !== 'function' || !cloudReady() || (typeof invOwnOnly === 'function' && invOwnOnly())) return false;
        if (typeof usagePaused !== 'undefined' && usagePaused) return false;
        if (window.LAN && LAN.mode && (LAN.mode() === 'lan' || LAN.mode() === 'wa')) return false;
        if (lsGet('diwanNoStamp') === '1') return false;
        const cur = +lsGet('diwanCur_inv') || 0; if (!cur) return false;
        const from = Math.max(0, cur - 120000);
        invLiveUn = db.collection('pharmacy_invoices').where('_su', '>', firebase.firestore.Timestamp.fromMillis(from)).onSnapshot(snap => {
            snap.docChanges().forEach(ch => { if (ch.type === 'removed') return; const d = ch.doc; if (d.metadata && d.metadata.hasPendingWrites) return; const x = d.data(); if (x && x.id) invLiveBuf.push(x); });
            clearTimeout(invLiveT); invLiveT = setTimeout(invLiveFlush, 400);
        }, err => { invLiveBad = 1; try { invLiveUn && invLiveUn(); } catch (e) { /* تجاهل */ } invLiveUn = null; });
        return true;
    } catch (e) { invLiveBad = 1; return false; }
}
function invLiveFlush() {
    const docs = invLiveBuf; invLiveBuf = []; if (!docs.length) return;
    const map = new Map((billAll || []).map(x => [x.id, x])); let mx = 0;
    docs.forEach(x => { const t = x._su && x._su.toMillis ? x._su.toMillis() : 0; if (t > mx) mx = t; invCloudApply(map, x); });
    invReMergeOwn(map);
    billAll = [...map.values()].sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt)));
    try { lsSet(INV_CK, JSON.stringify(billAll.slice(0, 300))); } catch (e) { /* تجاهل */ }
    try { const cur = +lsGet('diwanCur_inv') || 0; if (mx > cur) lsSet('diwanCur_inv', String(mx)); } catch (e) { /* تجاهل */ }
    try {   // تحديث الشاشة المفتوحة فوراً
        if (typeof currentBillTab !== 'undefined') { if (currentBillTab === 'issued' && typeof renderIssuedList === 'function' && document.getElementById('billList')) renderIssuedList(); else if (currentBillTab === 'debt' && typeof renderDebt === 'function' && document.getElementById('debtList')) renderDebt(); }
        if (typeof cuOpenFlag !== 'undefined' && cuOpenFlag && typeof cuScr !== 'undefined') { if (cuScr === 'detail' && typeof cuDetailRender === 'function') cuDetailRender(); else if (typeof cuListRender === 'function') cuListRender(true); }
        if (typeof cuBadge === 'function') cuBadge();
    } catch (e) { /* تجاهل */ }
}

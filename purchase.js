// =====================================================================
// الوارد من المذاخر (للصيدلي فقط): فاتورة وارد، سجل، مستحقات، كشف شهري، مذاخر وأسعار
// يعتمد على دوال invoice.js و data.js (products, saveProductsBatch, logAction ...)
// =====================================================================
const PU_LS = { list: 'diwanPurchasesLocal', draft: 'diwanPurchDraft', sup: 'diwanSuppliers' };
let pu = null;                 // مسودة الوارد الحالي
let puAll = [];                // كل الواردات المحفوظة
let puSuppliers = [];          // [{id,name,phone}]
let puTabName = 'new';
let puPendingBc = '';          // باركود جديد بانتظار ربطه بدواء
let puDraftTimer = null;

function emptyPurchase() { return { supplier: '', no: '', date: todayLocalISO(), items: [], returnAmt: '', paid: '', notes: '', stmt: false, useEntry: false, cash: false, updStock: true }; }
const puNum = v => parseFloat(v) || 0;
function puBatchMap(l) {   // توزيع كمية السطر على تواريخ نفاذها: الدفعة الرئيسية (+البونص) والدفعات الإضافية
    const m = {}; if (!l || l.applied === false) return m;
    const xb = (l.xb || []).filter(b => parseInt(b.q) > 0), tot = (parseInt(l.qty) || 0) + (parseInt(l.bonus) || 0), xs = xb.reduce((s, b) => s + (parseInt(b.q) || 0), 0);
    m[l.expiry || ''] = (m[l.expiry || ''] || 0) + Math.max(tot - xs, 0);
    xb.forEach(b => { m[b.expiry || ''] = (m[b.expiry || ''] || 0) + (parseInt(b.q) || 0); });
    return m;
}
// ---- مراجعة السعر عند الوارد: سعر مادة تغيّر وعندها مخزون قديم → إبقاء القديم بسعره (يُختم على دفعاته) أو استبداله بالجديد ----
function puNewPriceOf(it, p, gift) {   // سعر البيع الذي سيُطبَّق على المادة من هذا السطر (0 = لا تغيير)
    const ecost = gift ? puNum(it.cost) : puEffCost(it);
    if (gift) return puNum(it.pprice) > 0 ? puNum(it.pprice) : 0;
    const pm = puPM(it);
    if (pm === 'percent') return ecost > 0 ? (markupCalc(ecost, puNum(puMk(it))) || 0) : 0;
    if (pm === 'syndicate') return ecost > 0 ? (syndPrice(ecost) || 0) : 0;
    return puNum(it.pprice) > 0 ? puNum(it.pprice) : 0;
}
function puStampOld(p, price) {   // يختم سعر المادة الحالي على كل دفعاتها غير المسعّرة (الكميات والتواريخ لا تتغير)
    if (!(price > 0)) return false;
    const arr = getBatches(p); if (!arr.length || arr.some(b => b.legacy)) return false;
    if (!arr.some(b => !(b.pr > 0))) return false;
    const keep = btDateRows(btDateOnly(p)).filter(x => !arr.some(a => a.e === x.e));
    btApply(p, arr.map(b => b.pr > 0 ? b : { ...b, pr: Math.round(price) }).concat(keep));
    return true;
}
async function puPriceReview(items, gift, upd) {   // يرجع Map(pid → 'keep'|'replace') أو null إذا ألغى الصيدلي
    const dec = new Map();
    if (!upd || !qkCfg().prrev) return dec;
    const cand = [];
    items.forEach(it => {
        const p = products.find(x => x.id === it.pid); if (!p || setupSkip(p) || cand.some(c => c.p.id === p.id)) return;
        const oldP = Number(p.price) || 0, newP = puNewPriceOf(it, p, gift);
        if (!(oldP > 0) || !(newP > 0) || Math.round(oldP) === Math.round(newP)) return;
        if (!((parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0)) return;
        const arr = getBatches(p); if (!arr.length || arr.some(b => b.legacy) || !arr.some(b => !(b.pr > 0))) return;
        cand.push({ p, oldP, newP });
    });
    if (!cand.length) return dec;
    cand.forEach(c => dec.set(c.p.id, 'keep'));
    const rows = cand.map(c => `<div class="pr-row" data-pid="${escapeHtml(String(c.p.id))}"><b class="pr-nm">${escapeHtml(dispName(c.p))}</b><small class="pr-in">${escapeHtml(btFmt({ q: parseInt(c.p.qty) || 0, l: parseInt(c.p.loose) || 0 }, c.p))} قديمة • ${fmtNum(c.oldP)} ← ${fmtNum(c.newP)}</small><div class="pr-seg"><button type="button" class="on" data-m="keep">إبقاء القديم</button><button type="button" data-m="replace">استبدال بالجديد</button></div></div>`).join('');
    const r = await Swal.fire({ icon: 'question', title: 'مراجعة أسعار الوارد', html: `<div class="pr-help"><div>إبقاء: القديم بسعره والوارد بالجديد</div><div>استبدال: كل المخزون بالسعر الجديد</div></div><div class="pr-list">${rows}</div>`, showCancelButton: true, confirmButtonText: 'اعتماد', cancelButtonText: 'رجوع', allowOutsideClick: false,
        didOpen: el => { el.querySelectorAll('.pr-row').forEach(row => row.querySelectorAll('.pr-seg button').forEach(b => b.addEventListener('click', () => { row.querySelectorAll('.pr-seg button').forEach(x => x.classList.toggle('on', x === b)); const pid = cand.find(c => String(c.p.id) === row.dataset.pid); if (pid) dec.set(pid.p.id, b.dataset.m); }))); } });
    return r.isConfirmed ? dec : null;
}
// كلفة عبوة دفعة بتاريخ نفاذ معيّن: من آخر وارد مسجّل بهذا التاريخ (للمالك فقط). 0 = غير معروفة فتُستعمل آخر كلفة للمادة
function batchCostOf(p, e) {
    if (!p || !e || (typeof userRole !== 'undefined' && userRole !== 'owner')) return 0;
    for (const { l } of puLinesOf(p.id)) {
        if (l.applied === false) continue;
        const c = puNum(l.ecost) || puNum(l.cost); if (!(c > 0)) continue;
        if ((l.expiry || '') === e || (l.xb || []).some(b => (b.expiry || '') === e)) return c;
    }
    return 0;
}
function puBatchHint(p, newL, oldL) {   // الفرق بين السطر الجديد والقديم يُرسل كتلميح لدفعات المادة
    const a = puBatchMap(newL), b = puBatchMap(oldL), out = [];
    new Set([...Object.keys(a), ...Object.keys(b)]).forEach(e => { const d = (a[e] || 0) - (b[e] || 0); if (d) out.push({ e, q: d }); });
    if (out.length) p._badd = (p._badd || []).concat(out);
}
// تاريخ أضافته القائمة لا يُحذف إذا بقيت تحته كمية من وارد آخر (يُستدعى بعد puBatchHint وتعديل الكمية)
const puStillStock = (p, e) => !!p.bt && getBatches(p).some(b => b.e === e);
// البونص المحتسب من الكلفة: السعر الفعلي للقطعة = (العدد × سعر الشراء) ÷ (العدد + البونص). الفاتورة والمبلغ المستحق لا يتغيران.
const puEffCost = it => { const q = parseInt(it.qty) || 0, b = parseInt(it.bonus) || 0, c = puNum(it.cost); return (it.bc && b > 0 && q > 0 && c > 0) ? Math.round(c * q / (q + b) * 100) / 100 : c; };
const puLQ = l => l.applied === false ? 0 : (parseInt(l.qty) || 0) + (parseInt(l.bonus) || 0);   // الكمية الداخلة للمخزن = المشتراة + البونص
function puTotalOf(r) { return (r.items || []).reduce((s, it) => s + puNum(it.qty) * puNum(it.cost), 0); }
function puNetOf(r) { return Math.max(puTotalOf(r) - puNum(r.returnAmt) - (typeof lgLinkedRet === 'function' ? lgLinkedRet(r.id, 'all') : 0), 0); }
function puRemaining(r) { return r.cancelled ? 0 : Math.max(puNetOf(r) - puNum(r.paid), 0); }
// وارد «بونص فقط» مستورد: يظهر في سجل البونص ولا يظهر كقائمة شراء عادية
// قائمة «بونص فقط» بالمحتوى: كل موادها بلا كمية مشتراة (بونص مجاني فقط) وليس فيها مردود ولا كشف حساب؛ فقيمتها صفر وتُسجَّل في سجل البونص فقط.
// أما القائمة التي فيها مردود أو مادة مشتراة فتبقى وارداً عادياً حتى لو كانت قيمتها صفراً.
const puLooksBonus = r => !!(r && !r.gift && !r.stmt && !(puNum(r.returnAmt) > 0) && (r.items || []).length > 0 && r.items.every(l => (parseInt(l.qty) || 0) === 0 && (parseInt(l.bonus) || 0) > 0 && !(puNum(l.ret) > 0)));
const puIsBonusOnly = r => !!(r && (r.bonusOnly || String(r.no || '').startsWith('BONUS-') || puLooksBonus(r)));
const puKey = s => String(s || '').trim().toLowerCase();

// ---------- التخزين (محلي + سحابة) ----------
function puLocalList() { try { return JSON.parse(lsGet(PU_LS.list)) || []; } catch (e) { return []; } }
async function puLoad(ttl) {   // ttl: مهلة إعادة الجلب بالدقائق (الافتراضي 3)
    const TT = ttl > 0 ? ttl : 3;
    // لا إعادة بناء ولا كتابة (1.5 ميغابايت) في التخزين المحلي إن لم يحن موعد قراءة السحابة: القائمة في الذاكرة هي المرجع (كل تعديل محلي يحدّثها)
    if (puAll.length && puSuppliers.length && !(cloudReady() && navigator.onLine && (cloudDeltaDue('pu', TT, true) || cloudDeltaDue('pus', TT, true)))) return puAll;
    const map = new Map();
    puLocalList().forEach(x => x && x.id && map.set(x.id, x));
    let sup = [];
    try { sup = JSON.parse(lsGet(PU_LS.sup)) || []; } catch (e) { sup = []; }
    const smap = new Map(sup.map(s => [s.id, s]));
    if (cloudReady() && navigator.onLine) {
        try {
            const r1 = await cloudDelta('pu', 'pharmacy_purchases', map.size > 0, TT, 24, c => c.limit(1000), true); if (!r1) throw { skip: 1 };
            const snap = r1.snap, cloud = new Map();
            snap.forEach(d => { const x = d.data(); if (x && x.id) cloud.set(x.id, x); });
            // حماية من التكرار: سجل محلي فقط (غير موجود بالسحابة) له نفس المذخر والرقم والتاريخ لسجل سحابي بمعرّف مختلف = نسخة مكررة، فلا نبقيها ولا نرسلها
            const ck = r => puKey(r.supplier) + '|' + puKey(r.no) + '|' + String(r.date || '') + '|' + puTotalOf(r);   // الرقم والمبلغ معاً: قائمتان بلا رقم أو بمبلغين مختلفين لا تُعدّان نسخة مكررة
            const ckeys = new Set([...cloud.values()].filter(r => puKey(r.no)).map(ck));
            [...map.values()].forEach(x => { if (!cloud.has(x.id) && puKey(x.no) && ckeys.has(ck(x))) map.delete(x.id); });
            const pend = new Set(puQ());
            cloud.forEach((x, id) => { if (!(pend.has(id) && map.has(id))) map.set(id, x); });
        } catch (e) { /* القواعد غير مضافة، أو لا حاجة للقراءة الآن */ }
        try { const r2 = await cloudDelta('pus', 'pharmacy_suppliers', smap.size > 0, TT, 24, c => c.limit(500)); if (r2) r2.snap.forEach(d => { const x = d.data(); if (x && x.id) smap.set(x.id, x); }); } catch (e) { /* القواعد غير مضافة */ }
    }
    puAll = [...map.values()].sort((a, b) => String(b.date).localeCompare(String(a.date)) || String(b.createdTs).localeCompare(String(a.createdTs)));
    puSuppliers = [...smap.values()];
    lsSet(PU_LS.list, JSON.stringify(puAll));
    lsSet(PU_LS.sup, JSON.stringify(puSuppliers));
    return puAll;
}
// ---------- الكتابة السحابية لقوائم الشراء ----------
// كل كتابة لقائمة تمر من هنا: تسديدات الهاتف (src:'m') التي لا تعرفها هذه النسخة تُدمج من نسخة السحابة قبل الكتابة، فلا تمسحها نسخة قديمة.
// المعاملة لا تعمل بلا اتصال: يبقى معرّف القائمة في طابور (diwanPuQ) وترسَل لاحقاً بالدالة نفسها.
const PU_Q_K = 'diwanPuQ', puSending = new Map();
function puQ() { try { return JSON.parse(lsGet(PU_Q_K)) || []; } catch (e) { return []; } }
function puQSet(id, on) { const q = puQ().filter(x => x !== id); if (on) q.push(id); try { lsSet(PU_Q_K, JSON.stringify(q)); } catch (e) { /* تجاهل */ } }
async function puTxWrite(rec) {
    const ref = db.collection('pharmacy_purchases').doc(rec.id);
    if (typeof db.runTransaction !== 'function') return fsSet(ref, JSON.parse(JSON.stringify(rec)));
    const run = stamp => db.runTransaction(async tx => {
        const s = await tx.get(ref), c = s.exists ? (s.data() || {}) : {};
        const have = new Set((rec.payments || []).map(p => p && p.pid).filter(Boolean));
        const miss = (c.payments || []).filter(p => p && p.src === 'm' && p.pid && !have.has(p.pid));
        if (miss.length) { rec.payments = (rec.payments || []).concat(miss); rec.paid = puNum(rec.paid) + miss.reduce((a, p) => a + puNum(p.amount), 0); }
        const out = JSON.parse(JSON.stringify(rec)); delete out._su; out._u = trustedISO();
        if (stamp) out._su = firebase.firestore.FieldValue.serverTimestamp();
        tx.set(ref, out);
        return miss.length;
    });
    const first = lsGet('diwanNoStamp') !== '1';
    const n = await run(first).catch(e => { if (first && e && e.code === 'permission-denied') return run(false); throw e; });
    if (n) puKeepMerged(rec);
}
function puKeepMerged(rec) {   // النسخة المحلية تأخذ ما دُمج من السحابة
    const add = x => {   // تُضاف دفعات الموبايل الناقصة فقط؛ لا يُستبدل ما سُجّل محلياً بعد بدء الكتابة
        const have = new Set((x.payments || []).map(p => p && p.pid).filter(Boolean));
        const miss = (rec.payments || []).filter(p => p && p.src === 'm' && p.pid && !have.has(p.pid));
        if (miss.length) { x.payments = (x.payments || []).concat(miss); x.paid = puNum(x.paid) + miss.reduce((a, p) => a + puNum(p.amount), 0); }
        return x;
    };
    const put = list => list.map(x => x && x.id === rec.id ? add(x) : x);
    try { puAll = put(puAll || []); lsSet(PU_LS.list, JSON.stringify(put(puLocalList()))); } catch (e) { /* تجاهل */ }
}
function puCloudSet(rec) {   // 'ok' أو 'queued'؛ الكتابات لنفس القائمة بالترتيب
    const id = rec.id; puQSet(id, true);
    if (!navigator.onLine) return Promise.resolve('queued');
    const prev = puSending.get(id) || Promise.resolve();
    const job = prev.catch(() => {}).then(() => puTxWrite(rec)).then(
        () => { if (puSending.get(id) === job) { puSending.delete(id); puQSet(id, false); } return 'ok'; },
        e => { const last = puSending.get(id) === job; if (last) puSending.delete(id); if (!e || (e.code !== 'permission-denied' && e.code !== 'invalid-argument')) return 'queued';   // خطأ عابر: تبقى في الطابور
            if (last) puQSet(id, false); throw e; });
    puSending.set(id, job);
    return fsWrite(job).then(r => r === 'ok' ? job : r);
}
let puFlushBusy = false;
async function puFlush() {
    if (puFlushBusy || !puQ().length || !navigator.onLine || typeof cloudReady !== 'function' || !cloudReady()) return;
    if (typeof recvOnly === 'function' && recvOnly()) return;
    puFlushBusy = true;
    try {
        for (const id of puQ()) {
            if (puSending.has(id)) continue;
            const r = (puAll || []).find(x => x.id === id) || puLocalList().find(x => x && x.id === id);
            if (!r) { puQSet(id, false); continue; }
            try { await puCloudSet(r); } catch (e) { lsSet('diwanNeedsPush', '1'); }
        }
    } finally { puFlushBusy = false; }
}
window.addEventListener('online', () => setTimeout(puFlush, 4000));
setTimeout(puFlush, 12000); setInterval(puFlush, 2 * 60000);
async function puSaveRecord(r) {
    puAll = puAll.filter(x => x.id !== r.id); puAll.unshift(r);
    lsSet(PU_LS.list, JSON.stringify(puAll));
    try { if (window.WA && WA.tapRecord) WA.tapRecord('purchase', r); } catch (e) { /* تجاهل */ }
    if (window.LAN && LAN.active()) { LAN.captureRecord('purchase', r); return; }
    if (cloudReady() && (navigator.onLine || persistenceOn)) {
        // محلي أولاً: النسخة المحلية كُتبت أعلاه، والسحابة تُرفع بالخلفية فلا تنتظرها الشاشة (الفشل يُعلَّم للإعادة التلقائية ويُنبَّه عليه)
        puCloudSet(r).catch(e => { lsSet('diwanNeedsPush', '1'); Swal.fire({ icon: 'warning', title: 'حُفظ الوارد على هذا الجهاز فقط', text: 'أضف قاعدة pharmacy_purchases إلى قواعد Firestore لتُحفظ في السحابة أيضاً. ستُعاد المحاولة تلقائياً.', confirmButtonColor: '#0f1c38' }); });
    } else lsSet('diwanNeedsPush', '1');
}
async function puSaveSupplierRec(s) {
    puSuppliers = puSuppliers.filter(x => x.id !== s.id); puSuppliers.push(s);
    lsSet(PU_LS.sup, JSON.stringify(puSuppliers));
    if (cloudReady() && (navigator.onLine || persistenceOn)) { fsSet(db.collection('pharmacy_suppliers').doc(s.id), s).catch(() => lsSet('diwanNeedsPush', '1')); } else lsSet('diwanNeedsPush', '1');   // محلي أولاً والسحابة بالخلفية
}
async function puUpsertSupplier(name) {
    name = String(name || '').trim(); if (!name) return;
    if (puSuppliers.some(s => puKey(s.name) === puKey(name))) return;
    await puSaveSupplierRec({ id: 's' + Date.now() + Math.floor(Math.random() * 99), name, phone: '' });
}
function puSupplierNames(openOnly) {
    const set = new Map();
    puSuppliers.forEach(s => set.set(puKey(s.name), s.name));
    puAll.forEach(r => { if (r.supplier && !set.has(puKey(r.supplier))) set.set(puKey(r.supplier), r.supplier); });
    if (openOnly) { const closed = new Set(puSuppliers.filter(s => s.closed).map(s => puKey(s.name))); return [...set.entries()].filter(([k]) => !closed.has(k)).map(([, v]) => v).sort((a, b) => a.localeCompare(b, 'ar')); }
    return [...set.values()].sort((a, b) => a.localeCompare(b, 'ar'));
}

// ---------- آخر وارد للصنف (يظهر في بطاقة الصنف للصيدلي) ----------
function puLinesOf(pid) {
    const src = (puAll && puAll.length) ? puAll : puLocalList();
    const out = [];
    src.filter(r => r && !r.cancelled && !puIsBonusOnly(r)).forEach(r => (r.items || []).filter(l => l.pid === pid).forEach(l => out.push({ r, l })));
    return out.sort((a, b) => String(b.r.date).localeCompare(String(a.r.date)) || String(b.r.createdTs).localeCompare(String(a.r.createdTs)));
}
function puLastExpBtn(p, arr) {   // زر صغير: استدعاء/إدخال تاريخ نفاذ آخر وارد
    const lp = p.lastPurchase, exp = (lp && lp.expiry) || (arr[0] && arr[0].l.expiry) || '';
    if (!lp && !arr.length) return '';
    const has = exp && getProductExpiryDates(p).includes(exp);
    return `<button type="button" class="lp-exp ${has ? 'done' : ''}" onclick="puLastExpiry(${p.id})" title="${has ? 'تاريخ النفاذ مضاف' : 'إضافة تاريخ نفاذ هذا الوارد'}">${has ? '✓ نفاذ' : '📅 نفاذ'}</button>`;
}
async function puLastExpiry(pid) {
    const p = products.find(x => x.id === pid); if (!p || !can('stockEdit') || !writesAllowed()) return;
    const arr = puLinesOf(pid), top = arr[0], lp = p.lastPurchase;
    let exp = (lp && lp.expiry) || (top && top.l.expiry) || '';
    if (exp && getProductExpiryDates(p).includes(exp)) { Swal.fire({ icon: 'info', title: 'تاريخ النفاذ ' + exp + ' مضاف أصلاً', toast: true, position: 'bottom', showConfirmButton: false, timer: 2000 }); return; }
    let fromUser = false;
    if (!exp) {
        const r = await Swal.fire({ title: 'تاريخ نفاذ آخر وارد', showCancelButton: true, confirmButtonText: 'إضافة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38',
            html: `<div class="sw-form"><div class="sw-info" dir="ltr"><b>${escapeHtml(p.name)}</b></div><label>الشهر والسنة<input id="swLpExp" type="month" class="swal2-input"></label><small>يُضاف لتواريخ نفاذ المادة ويُسجَّل على فاتورة الوارد.</small></div>`,
            preConfirm: () => { const v = document.getElementById('swLpExp').value; if (!v) { Swal.showValidationMessage('اختر الشهر'); return false; } return v; } });
        if (!r.isConfirmed || !r.value) return;
        exp = r.value; fromUser = true;
    }
    const before = getProductExpiryDates(p).slice();
    puExpiryPush(p, exp);
    const add = getProductExpiryDates(p).filter(e => !before.includes(e));
    if (fromUser) {
        if (top) { top.l.expiry = exp; top.l.expAdded = true; await puSaveRecord(top.r); }
        if (lp) p.lastPurchase = { ...lp, expiry: exp };
    }
    const ok = await saveProductsDelta([{ p, dq: 0, dl: 0, expChanged: true, expAdd: add, expRemove: [], ...(fromUser && lp ? { lastSet: true, last: p.lastPurchase } : {}) }]);
    if (!ok) { p.expiryDates = before; p.expiryDate = before[0] || ''; return; }
    logAction('edit', p, [{ f: 'تاريخ النفاذ', from: '', to: exp }]);
    renderAll(); try { openSheet(pid); } catch (e) { /* تجاهل */ }
    Swal.fire({ icon: 'success', title: 'أُضيف تاريخ النفاذ ' + exp, toast: true, position: 'bottom', showConfirmButton: false, timer: 2000 });
}
function lastPurchaseHtml(p) {
    const arr = puLinesOf(p.id);
    const cur = p.costPrice ? `<div class="sab-line"><span class="sab-k">💰 سعر الشراء الحالي</span><span class="sab-v"><bdi>${fmtNum(p.costPrice)}</bdi> د.ع</span></div>` : '';
    const lp = p.lastPurchase;
    if (lp && (!arr.length || String(lp.date || '') >= String(arr[0].r.date || ''))) {
        const rows = arr.length ? arr.slice(0, 3).map(x => `<div style="font-size:.75rem;color:#64748b;">• <b>${escapeHtml(x.r.supplier)}</b> — ${escapeHtml(fmtDateDMY(x.r.date))} — ${fmtNum(x.l.qty)} عبوة${x.l.cost ? ' × ' + fmtNum(x.l.cost) : ''}</div>`).join('') : '';
        return cur + `<div style="font-size:0.78rem; margin-bottom:8px; padding:6px 8px; border-radius:8px; background:#ecfdf5;"><div style="font-weight:800;color:#065f46;">📥 آخر وارد: <b>${escapeHtml(lp.supplier)}</b> — ${escapeHtml(fmtDateDMY(lp.date))} — ${fmtNum(lp.qty)} عبوة${lp.cost ? ' × ' + fmtNum(lp.cost) : ''} — فاتورة <span dir="ltr">${escapeHtml(lp.no)}</span>${lp.expiry ? ' — نفاذ <span dir="ltr">' + escapeHtml(lp.expiry) + '</span>' : ''} ${puLastExpBtn(p, arr)}</div>${rows}</div>`;
    }
    if (!arr.length) return cur + '<div class="sab-line sab-muted"><span class="sab-k">📥 آخر وارد</span><span class="sab-v">لا يوجد وارد مسجّل</span></div>';
    const row = (x, first) => `<div style="${first ? 'font-weight:800;color:#065f46;' : 'font-size:.75rem;color:#64748b;'}">${first ? '📥 آخر وارد: ' : '• '}<b>${escapeHtml(x.r.supplier)}</b> — ${escapeHtml(fmtDateDMY(x.r.date))} — ${fmtNum(x.l.qty)} عبوة${x.l.cost ? ' × ' + fmtNum(x.l.cost) : ''} — فاتورة <span dir="ltr">${escapeHtml(x.r.no)}</span>${x.l.batch ? ' — دفعة <span dir="ltr">' + escapeHtml(x.l.batch) + '</span>' : ''}${first ? ' ' + puLastExpBtn(p, arr) : ''}</div>`;
    return cur + `<div style="font-size:0.78rem; margin-bottom:8px; padding:6px 8px; border-radius:8px; background:#ecfdf5;">${row(arr[0], true)}${arr.slice(1, 4).map(x => row(x, false)).join('')}</div>`;
}

// ---------- التبويبات ----------
function puRenderPane(name) {   // رسم تبويب الوارد المفتوح من البيانات الحالية (يُستدعى عند الدخول وعند التحديث اللحظي)
        puFillSupplierList();
        if (name === 'log') renderPuLog(); else if (name === 'debt') renderPuDebt(); else if (name === 'month') puInitMonth(); else if (name === 'ret') lgInitRet('ret'); else if (name === 'unrec') lgInitRet('unrec'); else if (name === 'pay') lgInitPay(); else if (name === 'bonus') lgInitBonus(); else if (name === 'blink') lgInitBlink(); else if (name === 'unify') lgInitUnify(); else if (name === 'xfer') lgInitXfer(); else if (name === 'exp') lgInitExp(); else if (name === 'hub') lgRenderHub(); else if (name === 'sum') lgInitSum(); else if (name === 'sup') renderPuSuppliers(); else if (name === 'pull') pullInit();
        if (typeof lgOptRestore === 'function' && typeof LG_REGS !== 'undefined' && LG_REGS.includes(name)) lgOptRestore(name);
}
function puTab(name) {
    puTabName = name;
    document.querySelectorAll('#puTabs button').forEach(b => b.classList.toggle('active', b.dataset.tab === name || (b.dataset.tab === 'hub' && typeof LG_REGS !== 'undefined' && LG_REGS.includes(name))));
    try { const ab = document.querySelector('#puTabs button.active'); if (ab && ab.scrollIntoView) ab.scrollIntoView({ inline: 'center', block: 'nearest' }); } catch (e) { /* تجاهل */ }
    if (typeof lgHubInit === 'function') lgHubInit();
    document.querySelectorAll('.pu-pane').forEach(p => { p.classList.toggle('active', p.id === 'puPane-' + name); p.classList.remove('print-active'); });
    if (name === 'month') $b('puPane-month').classList.add('print-active');
    if (typeof lgTabBadge === 'function') lgTabBadge();
    if (name === 'new') puInitNew();
    // عرض فوري من المخزن المحلي ثم تحديث من السحابة بالخلفية (يُعاد الرسم فقط إن تغيّرت البيانات)
    const render = () => puRenderPane(name);
    const sig = () => (puAll || []).map(r => r.id + '|' + (r.editedAt || r.createdTs || '') + '|' + (r.paid || 0) + '|' + (r.cancelled ? 1 : 0) + '|' + (r.returnAmt || 0)).join(',') + '#' + ((typeof lgAll !== 'undefined' && lgAll) || []).map(e => e.id + (e.upd || '')).join(',') + '#' + (puSuppliers || []).length;
    let warm = Array.isArray(puAll) && puAll.length > 0;
    if (!warm) { const loc = puLocalList(); if (loc.length) { puAll = loc.filter(x => x && x.id).sort((a, b) => String(b.date).localeCompare(String(a.date)) || String(b.createdTs).localeCompare(String(a.createdTs))); try { puSuppliers = puSuppliers && puSuppliers.length ? puSuppliers : (JSON.parse(lsGet(PU_LS.sup)) || []); } catch (e) { /* تجاهل */ } if (typeof lgLocal === 'function' && typeof lgAll !== 'undefined' && !lgAll.length) lgAll = lgLocal(); warm = true; } }
    const before = warm ? sig() : '';
    if (warm) render();
    (typeof lgLoad === 'function' ? Promise.all([puLoad(), lgLoad()]) : puLoad()).then(() => {
        if (puTabName !== name) return;   // غادر المستخدم التبويب
        if (!warm || sig() !== before) render();
    });
}
function onShowPurch() { puTab(puTabName || 'new'); }
function puFillSupplierList() { const dl = $b('puSupList'); if (dl) dl.innerHTML = puSupplierNames(true).map(n => `<option value="${escapeHtml(n)}"></option>`).join(''); }

// ---------- وارد جديد ----------
function puInitNew() {
    if (!pu) { try { pu = JSON.parse(lsGet(PU_LS.draft)); } catch (e) { pu = null; } if (!pu || !Array.isArray(pu.items)) pu = emptyPurchase(); }
    puWriteFields(); puRenderItems(); puRecalc(); puFillSupplierList();
    const eb = $b('puEditBar'); if (eb) { eb.style.display = pu.editId ? 'flex' : 'none'; }
    $b('puSaveBtn').innerText = pu.editId ? '💾 حفظ التعديلات' : (pu.gift ? '🎁 حفظ البونص وإضافته للمخزن' : '✅ حفظ الوارد وإضافته للمخزن');
    puGiftUi();
}
// ---- قائمة بونص مجاني من مذخر: تُدخل مثل الوارد (بحث/باركود/مادة جديدة/سعر/انتهاء) وتُضاف للمخزن، لكنها لا تدخل سجل الوارد ولا حساباته وتبقى بسجل البونص ----
function puGiftUi() {
    const g = !!(pu && pu.gift);
    document.body.classList.toggle('pu-gift', g);
    const bar = $b('puGiftBar'); if (bar) bar.style.display = g ? 'flex' : 'none';
    const gd = $b('puGiftDel'); if (gd) gd.style.display = (g && pu.editId) ? '' : 'none';
    const lb = document.querySelector('#puPane-new .pu-form label:first-child > span'); if (lb) lb.textContent = g ? 'المذخر / المندوب' : 'المذخر المجهز';
    const nb = $b('puNo'); if (nb && nb.parentElement) nb.parentElement.querySelector('span').textContent = g ? 'رقم القائمة (اختياري)' : 'رقم فاتورة المذخر';
    if (typeof ptApplyView === 'function') ptApplyView();
}
function puGiftNew() {
    const go = () => { pu = emptyPurchase(); pu.gift = true; lsSet(PU_LS.draft, JSON.stringify(pu)); showView('purch'); puTab('new'); puInitNew(); window.scrollTo(0, 0); };
    if (pu && pu.items && pu.items.length && !pu.editId && !pu.gift) { askSure('بدء قائمة بونص جديدة؟', 'المسودة الحالية للوارد ستُمسح.', 'نعم').then(ok => { if (ok) go(); }); return; }
    if (pu && pu.gift && pu.items && pu.items.length && !pu.editId) { showView('purch'); puTab('new'); puInitNew(); return; }   // مسودة بونص قائمة: نكمل عليها
    go();
}
async function puGiftToNormal() {
    if (pu.items && pu.items.length && !(await askSure('الرجوع للوارد العادي؟', 'ستُمسح قائمة البونص الحالية غير المحفوظة.', 'نعم'))) return;
    pu = emptyPurchase(); lsSet(PU_LS.draft, JSON.stringify(pu)); puInitNew();
}
async function puGiftCancel() {
    const id = pu && pu.editId; if (!id) return;
    await puCancel(id);
    const r = puAll.find(x => x.id === id);
    if (r && r.cancelled) { pu = emptyPurchase(); lsSet(PU_LS.draft, JSON.stringify(pu)); puInitNew(); puTab('bonus'); }
}
function puWriteFields() {
    $b('puSupplier').value = pu.supplier || ''; $b('puNo').value = pu.no || ''; $b('puDate').value = pu.date || todayLocalISO();
    $b('puReturn').value = pu.returnAmt === '' ? '' : pu.returnAmt; $b('puPaid').value = pu.paid === '' ? '' : pu.paid; $b('puNotes').value = pu.notes || '';
    if ($b('puStmt')) $b('puStmt').checked = !!pu.stmt; if ($b('puUseEntry')) $b('puUseEntry').checked = !!pu.useEntry; if ($b('puCash')) $b('puCash').checked = !!pu.cash;
    if ($b('puUpdStock')) $b('puUpdStock').checked = pu.updStock !== false;
}
function puReadFields() {
    pu.supplier = $b('puSupplier').value; pu.no = $b('puNo').value; pu.date = $b('puDate').value || todayLocalISO();
    pu.returnAmt = $b('puReturn').value; pu.paid = $b('puPaid').value; pu.notes = $b('puNotes').value;
    pu.stmt = !!($b('puStmt') && $b('puStmt').checked); pu.useEntry = !!($b('puUseEntry') && $b('puUseEntry').checked); pu.cash = !!($b('puCash') && $b('puCash').checked);
    if ($b('puUpdStock')) pu.updStock = $b('puUpdStock').checked;
}
function puChanged() { puReadFields(); puRecalc(); clearTimeout(puDraftTimer); puDraftTimer = setTimeout(() => lsSet(PU_LS.draft, JSON.stringify(pu)), 300); }
function puTotToggle(force) {
    const el = $b('puTotals'); if (!el) return;
    const on = typeof force === 'boolean' ? force : !el.classList.contains('open');
    el.classList.toggle('open', on);
    const h = el.querySelector('.pu-thead'); if (h) h.setAttribute('aria-expanded', on ? 'true' : 'false');
}
function puRecalc() {
    const tot = puTotalOf(pu), net = puNetOf(pu);
    if (pu.cash) { pu.paid = net; const pe = $b('puPaid'); if (pe) { pe.value = net || ''; pe.disabled = true; } } else { const pe = $b('puPaid'); if (pe && pe.disabled) pe.disabled = false; }
    const rem = Math.max(net - puNum(pu.paid), 0);
    $b('puTotal').innerText = fmtNum(tot); $b('puNet').innerText = fmtNum(net); $b('puRem').innerText = fmtNum(rem);
    pu.items.forEach((it, i) => {
        const sum = fmtNum(puNum(it.qty) * puNum(it.cost)), set = (id, v) => { const el = $b(id + i); if (el) el.innerText = v; };
        { const el = $b('puPs-' + i); if (el) el.innerHTML = puPM(it) === 'syndicate' ? syndHintHtml(puEffCost(it)) : puPM(it) === 'percent' ? markupHintHtml(puEffCost(it), it.pmarkup) : ''; }
        { const el = $b('puBcH-' + i); if (el) { const on = it.bc && (parseInt(it.bonus) || 0) > 0 && puNum(it.cost) > 0; el.style.display = on ? 'block' : 'none'; if (on) el.innerHTML = 'الكلفة الفعلية للقطعة: <b>' + fmtNum(Math.round(puEffCost(it))) + '</b> (' + fmtNum(puNum(it.qty)) + ' + ' + fmtNum(puNum(it.bonus)) + ' مجاناً) — يُسعَّر البيع وتُقيَّد كلفة المخزن على هذا الأساس'; } }
        { const el = $b('puMg-' + i); if (el) { const co = puEffCost(it), pr = puSellPrice(it, co); const on = !pu.gift && pr > 0 && co > 0; el.style.display = on ? 'block' : 'none'; if (on) { el.className = 'fs-margin' + (pr < co ? ' bad' : ''); el.innerHTML = 'الربح للقطعة: <b>' + fmtNum(Math.round(pr - co)) + ' د.ع (' + ((pr - co) / pr * 100).toFixed(1) + '٪)</b>'; } } }
                puRetailRefresh(i); set('puLine-', sum); set('puBq-', fmtNum(puNum(it.qty))); set('puBc-', puNum(it.cost) > 0 ? fmtNum(it.cost) : '⚠ بلا سعر'); set('puBs-', sum);
    });
}
function puThumb(pid) { const p = products.find(x => x.id === pid); return p && p.img ? `<img class="pk-img" src="${escapeHtml(p.img)}" alt="" onerror="this.style.visibility='hidden'">` : '<span class="pk-img pk-noimg">💊</span>'; }
function puSub(pid) { const p = products.find(x => x.id === pid); return p ? [p.brand, fixMetaOrder(p.meta || ''), 'بالمخزن ' + stockLabel(p)].filter(Boolean).join(' · ') : ''; }
function puPM(it) { const p = products.find(x => x.id === it.pid); return it.pmode || (p && (p.pricing === 'syndicate' || p.pricing === 'percent' || p.pricing === 'free') ? p.pricing : 'manual'); }
function puMk(it) { const p = products.find(x => x.id === it.pid); return it.pmarkup != null && it.pmarkup !== '' ? it.pmarkup : (p && p.pricing === 'percent' && p.markupPct != null ? p.markupPct : ''); }
function puCurPrice(pid) { const p = products.find(x => x.id === pid); return p && p.price ? '(الحالي ' + fmtNum(p.price) + ')' : ''; }
function puPriceMode(i, v) { const it = pu.items[i]; if (!it) return; it.pmode = v; const a = $b('puPm-' + i), b = $b('puPs-' + i); if (a) a.style.display = v === 'manual' || v === 'free' ? 'block' : 'none'; if (b) b.style.display = v === 'syndicate' || v === 'percent' ? 'block' : 'none'; const c = $b('puPk-' + i); if (c) c.style.display = v === 'percent' ? 'block' : 'none'; if (v === 'percent' && it.pmarkup == null) it.pmarkup = puMk(it); puRecalc(); puChanged(); }
// فتح تعديل المادة (سريع/مفصل) من سطر الوارد، ثم تحديث السطور
async function puEditProduct(pid) {
    if (typeof catPrice !== 'function' || !can('stockEdit')) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'تعديل المادة يحتاج صلاحية تعديل المواد.', confirmButtonColor: '#0f1c38' }); return; }
    const p0 = products.find(x => x.id === pid), autos = p0 ? pu.items.filter(it => it.pid === pid && puNameAuto(it, p0)) : [];   // السطور التي اسمها تلقائي (يتبع المادة)
    const sync = () => { const p = products.find(x => x.id === pid); if (p) autos.forEach(it => { it.name = dispName(p); }); try { puRenderItems(); } catch (e) { /* تجاهل */ } };
    await catPrice(pid, undefined, () => setTimeout(sync, 300));
    sync();
}
function puRenderItems() {
    $b('puCount').innerText = pu.items.length ? 'عدد المواد في الفاتورة: ' + pu.items.length : '';
    const _lb = $b('puItems'), _st = _lb.scrollTop, _grew = pu.items.length > (window.__puN || 0) && (window.__puN || 0) > 0;
    window.__puN = pu.items.length;
    _lb.innerHTML = pu.items.map((it, i) => `
        <div class="pu-item ${it.open ? 'open' : 'closed'}${puNoExpOf(it, pu.gift) && (puHasX(it) || (parseInt(it.qty) || 0) > 0) && it.expAsk ? ' pu-noexp' : ''}" id="puItem-${i}">
            <div class="pu-bar" onclick="puToggle(${i})">
                <span class="pu-chev">${it.open ? '▾' : '▸'}</span>
                <span class="pu-bar-name" dir="ltr">${puNameHtml(it)}</span>
                ${pu.gift ? `<span class="pu-bar-sum">🎁 <b>${fmtNum(puNum(it.bonus))}</b> مجاناً</span>` : `<span class="pu-bar-sum"><span id="puBq-${i}"></span> × <span id="puBc-${i}"></span> = <b id="puBs-${i}"></b></span>`}
                ${pu.fuLoan ? '' : `<button type="button" class="pt-ret ${puNum(it.ret) > 0 ? 'on' : ''}" onclick="event.stopPropagation();ptRet(${i})" title="مردود لهذه المادة">↩️${puNum(it.ret) > 0 ? ' ' + puNum(it.ret) : ''}</button>`}<button type="button" class="pu-x" onclick="event.stopPropagation();puRemoveItem(${i})" aria-label="حذف">✕</button>
            </div>
            <div class="pu-body" style="display:${it.open ? 'block' : 'none'}">
                <div class="pu-item-h">${puThumb(it.pid)}<span class="pu-item-t" role="button" title="تعديل المادة" style="cursor:pointer" onclick="puEditProduct(${it.pid})"><b dir="ltr">${puNameHtml(it)}</b><span>${escapeHtml(puSub(it.pid))}</span></span></div>
                <div class="pu-grid">
                    ${pu.gift ? '' : `<label><span>العدد (عبوة)</span><input type="number" min="1" inputmode="numeric" value="${escapeHtml(String(puMainQty(it)))}" oninput="puItemEdit(${i},'qty',this.value)"></label>`}
                    ${pu.fuLoan ? '' : `<label class="pu-bonusf"><span>${pu.gift ? 'عدد البونص (مجاني)' : 'بونص (مجاني)'}</span><input type="number" min="0" inputmode="numeric" placeholder="0" value="${escapeHtml(it.bonus || '')}" oninput="puItemEdit(${i},'bonus',this.value)"></label>`}
                    ${pu.gift ? '' : `<label><span>سعر الشراء</span><input type="number" min="0" inputmode="decimal" value="${escapeHtml(it.cost)}" oninput="puItemEdit(${i},'cost',this.value)"></label>`}
                    <label><span>تاريخ الانتهاء</span><input type="month" dir="ltr" value="${escapeHtml(it.expiry || '')}" oninput="puItemEdit(${i},'expiry',this.value)"></label>
                    <label><span>رقم الدفعة (اختياري)</span><input dir="ltr" value="${escapeHtml(it.batch || '')}" oninput="puItemEdit(${i},'batch',this.value)"></label>
                </div>
                ${pu.gift ? '' : puXbHtml(it, i) + `<button type="button" class="pu-xb-add" onclick="puXbAdd(${i})">＋ دفعة بانتهاء آخر لنفس المادة</button>`}
                ${pu.gift || pu.fuLoan ? '' : `<label class="pu-chk pu-bcrow"><input type="checkbox" ${it.bc ? 'checked' : ''} onchange="puBcSet(${i},this.checked)"><span>احتساب البونص من الكلفة (يخفّض سعر القطعة ولا يُسجَّل في سجل البونص)</span></label><div class="pu-syn" id="puBcH-${i}" style="display:none"></div>`}
                <div class="pu-price">
                    <label class="${pu.fuLoan ? '' : 'pu-nogift'}"><span>طريقة تسعير البيع</span><select onchange="puPriceMode(${i},this.value)">
                        <option value="manual" ${puPM(it) === 'manual' ? 'selected' : ''}>تسعيرة وزارة الصحة (الملصق)</option>
                        <option value="free" ${puPM(it) === 'free' ? 'selected' : ''}>يدوي</option>
                        <option value="syndicate" ${puPM(it) === 'syndicate' ? 'selected' : ''}>حسب كتاب نقابة الصيادلة</option>
                        <option value="percent" ${puPM(it) === 'percent' ? 'selected' : ''}>بنسبة مئوية أدخلها (سعر الشراء + %)</option></select></label>
                    <label id="puPk-${i}" style="display:${puPM(it) === 'percent' ? 'block' : 'none'}"><span>نسبة الإضافة على سعر الشراء (%)</span><input type="number" min="0" step="any" inputmode="decimal" placeholder="مثال: 25" value="${escapeHtml(String(puMk(it)))}" oninput="puItemEdit(${i},'pmarkup',this.value)"></label>
                    <label id="puPm-${i}" style="display:${(pu.gift || puPM(it) === 'manual' || puPM(it) === 'free') ? 'block' : 'none'}"><span>سعر البيع المطبوع على الملصق ${puCurPrice(it.pid)}</span><input type="number" min="0" inputmode="decimal" placeholder="اتركه فارغاً للإبقاء على السعر الحالي" value="${escapeHtml(it.pprice || '')}" oninput="puItemEdit(${i},'pprice',this.value)"></label>
                    <div id="puPs-${i}" class="pu-syn" style="display:${puPM(it) === 'syndicate' || puPM(it) === 'percent' ? 'block' : 'none'}"></div>
                    <div id="puMg-${i}" class="fs-margin"></div>
                </div>
                ${puRetailHtml(it, i)}
                ${pu.gift ? '' : `<div class="pu-line">المجموع: <b id="puLine-${i}">0</b> د.ع</div>`}
            </div>
        </div>`).join('') || '<div class="bill-none">ابحث عن دواء أو امسح باركوده لإضافته إلى الفاتورة الواردة.</div>';
    puRecalc();
    _lb.scrollTop = _grew ? _lb.scrollHeight : _st;   // القائمة لها تمرير خاص: تبقى مكانها، وعند إضافة مادة تنزل لآخرها
    puStkSet();
}
// ---- التجزئة داخل بطاقة الوارد (قابلة للطي) ----
function puSubManual(p) {   // سعر الجزء المحفوظ يدوي؟ (العلامة إن وُجدت، وإلا مقارنة بالمحسوب من سعر البيع المخزون)
    if (!p || !hasRetail(p) || !(parseFloat(p.subPrice) > 0)) return false;
    { const ms = subManualState(p); if (ms !== undefined) return ms; }
    const sp = parseFloat(p.subPrice) || 0, c = subCountOf(p);
    return !(Math.round((parseFloat(p.price) || 0) / c) === sp || subPriceCalc(p.price, c) === sp);
}
function puRC(it) { const p = products.find(x => x.id === it.pid); return it.rsc != null ? it.rsc : (p && subCountOf(p) ? subCountOf(p) : ''); }
function puRT(it) {   // حجم الجزء: ما كتبه المستخدم، وإلا عبوة المادة ÷ عدد الأجزاء تلقائياً، وإلا القيمة المحفوظة
    const p = products.find(x => x.id === it.pid);
    return it.rst || partSizeCalc(p && p.meta, puRC(it)) || (p && p.subType ? p.subType : '');
}
function puRP(it) { const p = products.find(x => x.id === it.pid); return it.rsp != null ? it.rsp : (puSubManual(p) ? p.subPrice : ''); }
function puRetailWarn(it) {   // تنبيه: سعر جزء يدوي محفوظ يختلف عن المحسوب من السعر الجديد
    if (it.rsp != null) return '';
    const p = products.find(x => x.id === it.pid); if (!puSubManual(p)) return '';
    const auto = puRetailPriceAuto(it); return auto > 0 && Math.round(auto) !== Math.round(puNum(p.subPrice)) ? `<br><span style="color:#c0392b">⚠ سعر الجزء اليدوي المحفوظ (<bdi>${fmtNum(p.subPrice)}</bdi> د.ع) يختلف عن المحسوب من السعر الجديد (<bdi>${fmtNum(auto)}</bdi> د.ع). امسح الخانة ليُحسب تلقائياً.</span>` : '';
}
function puSellPrice(it, cost) {   // سعر البيع الذي سيُعتمد لهذه المادة بحسب طريقة التسعير
    const p = products.find(x => x.id === it.pid), pm = puPM(it);
    if (pm === 'percent' && cost > 0) return markupCalc(cost, puNum(puMk(it)));
    if (pm === 'syndicate' && cost > 0) return syndPrice(cost);
    if (puNum(it.pprice) > 0) return puNum(it.pprice);
    return p ? Number(p.price) || 0 : 0;
}
function puRetailPriceAuto(it) {
    const p = products.find(x => x.id === it.pid); const pm = puPM(it), cost = puEffCost(it);
    let price = p ? Number(p.price) || 0 : 0;
    if (pm === 'percent' && cost > 0) price = markupCalc(cost, puNum(puMk(it))); else if (pm === 'syndicate' && cost > 0) price = syndPrice(cost); else if (puNum(it.pprice) > 0) price = puNum(it.pprice);
    return subPriceCalc(price, puNum(puRC(it)));
}
function puRetailPrice(it) {   // سعر الجزء المتوقع: اليدوي أو من سعر البيع الجديد
    if (puNum(puRP(it)) > 0) return puNum(puRP(it));
    const p = products.find(x => x.id === it.pid); const pm = puPM(it), cost = puEffCost(it);
    let price = p ? Number(p.price) || 0 : 0;
    if (pm === 'percent' && cost > 0) price = markupCalc(cost, puNum(puMk(it))); else if (pm === 'syndicate' && cost > 0) price = syndPrice(cost); else if (puNum(it.pprice) > 0) price = puNum(it.pprice);
    return subPriceCalc(price, puNum(puRC(it)));
}
// ملخص التجزئة: كل جزء معزول اتجاهياً حتى لا تختلط الأرقام والكلمات الإنكليزية والعربية
const puRetailSumHtml = (c, ty, price) => `<bdi>${escapeHtml(String(c))} أجزاء</bdi> • حجم الجزء <bdi>${escapeHtml(String(ty || '—'))}</bdi> • سعر الجزء <bdi>${fmtNum(price)} د.ع</bdi>`;
function puRetailHtml(it, i) {
    const c = puNum(puRC(it)), on = c > 1;
    const types = subTypes.slice(); if (!types.includes(puRT(it))) types.push(puRT(it));
    return `<div class="pu-retail ${it.ropen ? 'open' : ''}" id="puR-${i}">
        <div class="pu-rbar" onclick="puRToggle(${i})"><span class="pu-chev">${it.ropen ? '▾' : '▸'}</span><span>🧩 التجزئة وتسعيرها</span><small id="puRs-${i}" dir="rtl">${on ? puRetailSumHtml(c, puRT(it), puRetailPrice(it)) : 'غير مفعّلة'}</small></div>
        <div class="pu-rbody" style="display:${it.ropen ? 'grid' : 'none'}">
            <label><span>عدد الأجزاء في العبوة</span><input type="number" min="0" inputmode="numeric" placeholder="مثال: 10" value="${escapeHtml(String(puRC(it)))}" oninput="puRetailEdit(${i},'rsc',this.value)"></label>
            <label><span>حجم الجزء</span><input type="text" id="puRt-${i}" inputmode="numeric" autocomplete="off" placeholder="تلقائي" value="${escapeHtml(puRT(it))}" onchange="puRetailEdit(${i},'rst',this.value)"></label>
            <label><span>سعر الجزء (فارغ = يُحسب تلقائياً)</span><input type="number" min="0" inputmode="decimal" placeholder="تلقائي" value="${escapeHtml(String(puRP(it)))}" oninput="puRetailEdit(${i},'rsp',this.value)"></label>
            <div class="pu-syn" id="puRh-${i}">${on ? 'سعر الجزء المتوقع: <b>' + fmtNum(puRetailPrice(it)) + '</b> د.ع' + puRetailWarn(it) : 'اتركه فارغاً إذا كانت المادة لا تُباع بالتجزئة.'}</div>
        </div></div>`;
}
function puRToggle(i) { const it = pu.items[i]; if (!it) return; it.ropen = !it.ropen; const el = $b('puR-' + i); if (!el) return; el.classList.toggle('open', it.ropen); el.querySelector('.pu-rbody').style.display = it.ropen ? 'grid' : 'none'; el.querySelector('.pu-chev').textContent = it.ropen ? '▾' : '▸'; puChanged(); }
function puRetailEdit(i, f, v) { const it = pu.items[i]; if (!it) return; it[f] = v; puRetailRefresh(i); puChanged(); }
function puRetailRefresh(i) {
    const it = pu.items[i]; if (!it) return; const c = puNum(puRC(it)), on = c > 1;
    const s = $b('puRs-' + i), h = $b('puRh-' + i), ti = $b('puRt-' + i);
    if (ti && !it.rst && document.activeElement !== ti) ti.value = puRT(it);
    if (s) s.innerHTML = on ? puRetailSumHtml(c, puRT(it), puRetailPrice(it)) : 'غير مفعّلة';
    if (h) h.innerHTML = on ? 'سعر الجزء المتوقع: <b>' + fmtNum(puRetailPrice(it)) + '</b> د.ع' + puRetailWarn(it) : 'اتركه فارغاً إذا كانت المادة لا تُباع بالتجزئة.';
}
function puToggle(i) { if (!pu.items[i]) return; pu.items[i].open = !pu.items[i].open; puRenderItems(); if (pu.items[i].open) { const el = $b('puItem-' + i); if (el) el.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); } }
// ---- دفعات إضافية (تواريخ انتهاء مختلفة لنفس المادة في السطر الواحد): it.qty = الإجمالي دائماً، it.q0 = دفعة السطر الأولى، it.xb = الدفعات الإضافية
const puHasX = it => !!(it.xb && it.xb.length);
const puMainQty = it => puHasX(it) ? (it.q0 == null ? '' : it.q0) : it.qty;
function puSyncQty(it) {
    if (!puHasX(it)) { if (it.q0 != null) { it.qty = it.q0; delete it.q0; } delete it.xb; return; }
    it.qty = (parseInt(it.q0) || 0) + it.xb.reduce((s, b) => s + (parseInt(b.q) || 0), 0);
}
function puBcSet(i, on) { const it = pu.items[i]; if (!it) return; it.bc = !!on; puRecalc(); puChanged(); }
function puItemEdit(i, f, v) {
    const it = pu.items[i]; if (!it) return;
    if (f === 'qty' && puHasX(it)) { it.q0 = v; puSyncQty(it); } else it[f] = v;
    if (f === 'expiry' && v && it.expAsk) { it.expAsk = false; const el = document.getElementById('puItem-' + i); if (el) el.classList.remove('pu-noexp'); }   // اكتمل التاريخ: يزول التمييز
    puChanged();
}
function puXbAdd(i) { const it = pu.items[i]; if (!it) return; if (!puHasX(it)) { it.q0 = it.qty; it.xb = []; } it.xb.push({ q: '', expiry: '', batch: '' }); puSyncQty(it); it.open = true; puRenderItems(); puChanged(); }
function puXbEdit(i, j, f, v) { const it = pu.items[i]; if (!it || !it.xb || !it.xb[j]) return; it.xb[j][f] = v; puSyncQty(it); puRecalc(); puChanged(); }
async function puXbDel(i, j) { const it = pu.items[i]; if (!it || !it.xb) return; const b = it.xb[j]; if (b && (parseInt(b.q) > 0 || b.expiry || b.batch) && !(await askSure('حذف هذه الدفعة؟', 'دفعة ' + (j + 2), 'حذف'))) return; it.xb.splice(j, 1); puSyncQty(it); puRenderItems(); puChanged(); }
const puXbHtml = (it, i) => (it.xb || []).map((b, j) => `<div class="pu-xb"><div class="pu-xb-h"><b>دفعة ${j + 2}</b><button type="button" class="pu-x" onclick="puXbDel(${i},${j})" aria-label="حذف الدفعة">✕</button></div><div class="pu-grid"><label><span>العدد (عبوة)</span><input type="number" min="0" inputmode="numeric" value="${escapeHtml(String(b.q))}" oninput="puXbEdit(${i},${j},'q',this.value)"></label><label><span>تاريخ الانتهاء</span><input type="month" dir="ltr" value="${escapeHtml(b.expiry || '')}" oninput="puXbEdit(${i},${j},'expiry',this.value)"></label><label class="pu-xb-b"><span>رقم الدفعة (اختياري)</span><input dir="ltr" value="${escapeHtml(b.batch || '')}" oninput="puXbEdit(${i},${j},'batch',this.value)"></label></div></div>`).join('');

async function puRemoveItem(i) { const it = pu.items[i]; if (!it) return; if (!(await askSure('حذف هذه المادة من الفاتورة؟', it.name, 'حذف'))) return; pu.items.splice(i, 1); puRenderItems(); puChanged(); }
// اسم المادة بسطر الوارد بنفس صيغة فاتورة البيع: الاسم التجاري والتركيز | العبوة الشكل الدوائي | الشركة
function puNameAuto(it, p) { const n = String(it.name || '').trim(); return !n || n === p.name || n === dispName(p) || n === dispName(p, true); }
function puNameHtml(it) { const p = it.pid ? products.find(x => x.id === it.pid) : null; return p && puNameAuto(it, p) ? dispNameHtml(p) : escapeHtml(it.name); }
function puAddProduct(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    if (p.arch) {   // دخول مادة مؤرشفة بفاتورة وارد جديدة يفك أرشفتها تلقائيًا
        p.arch = false;
        saveProductsDelta([{ p, dq: 0, dl: 0 }]).then(ok => {
            if (!ok) { p.arch = true; return; }
            logAction('edit', p, [{ f: 'الأرشفة', from: 'مؤرشفة', to: 'ظاهرة (فاتورة وارد)' }]);
            Swal.fire({ icon: 'info', title: 'أُلغيت أرشفة «' + p.name + '»', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
        });
    }
    if (puPendingBc) { puAttachBarcode(p, puPendingBc); puPendingBc = ''; puShowPending(); }
    const ex = pu.items.find(it => it.pid === id);
    pu.items.forEach(it => { it.open = false; });   // القديمة تنطوي والجديدة تُفتح
    if (pu.gift) {
        if (ex) ex.bonus = (parseInt(ex.bonus) || 0) + 1; else pu.items.push({ pid: id, name: dispName(p), qty: 0, bonus: 1, cost: '', expiry: '', batch: '', open: true, ropen: hasRetail(p) });
        if (ex) ex.open = true;
    } else if (ex) { if (puHasX(ex)) { ex.q0 = (parseInt(ex.q0) || 0) + 1; puSyncQty(ex); } else ex.qty = (parseInt(ex.qty) || 0) + 1; ex.open = true; }
    else pu.items.push({ pid: id, name: dispName(p), qty: 1, bonus: '', cost: p.costPrice || '', expiry: '', batch: '', open: true, ropen: hasRetail(p) });
    $b('puSearch').value = ''; $b('puResults').style.display = 'none';
    puRenderItems(); puChanged();
    const cards = document.querySelectorAll('#puItems .pu-item');   //    // التمرير للصنف المضاف وتمييزه
    const idx = pu.items.findIndex(it => it.pid === id), card = cards[idx];
    if (card) { card.classList.add('pu-flash'); card.scrollIntoView({ block: 'center', behavior: 'smooth' }); setTimeout(() => card.classList.remove('pu-flash'), 1400); }
}
// ---- صنف غير موجود في المخزن: إنشاؤه من داخل الوارد ثم إضافته للفاتورة تلقائياً
let puAwaiting = false;
function puCreateProduct(name, barcode) {
    puAwaiting = true;
    openFormModal();
    document.getElementById('fName').value = name || '';
    document.getElementById('fQty').value = 0;   // الكمية تأتي من الوارد نفسه
    if (barcode) { formBarcodes = [cleanBarcode(barcode)]; renderBarcodeChips(); }
    $b('puResults').style.display = 'none';
}
function onProductSaved(obj) {
    if (puAwaiting && currentView === 'purch') { puAwaiting = false; puAddProduct(obj.id); Swal.fire({ icon: 'success', title: 'أُضيف الصنف الجديد إلى الوارد', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 }); }
}
async function puAttachBarcode(p, code) {
    const list = barcodesOf(p); if (!list.includes(code)) list.push(code);
    p.barcodes = list; p.barcode = list[0];
    await saveProductsDelta([{ p, dq: 0, dl: 0 }]);
    Swal.fire({ icon: 'success', title: 'رُبط الباركود بـ ' + p.name, toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
}
function puShowPending() {
    const h = $b('puPendingHint');
    if (puPendingBc) { h.innerHTML = `باركود جديد <b dir="ltr">${escapeHtml(puPendingBc)}</b> — اختر الدواء من البحث لربطه به. <button type="button" onclick="puPendingBc='';puShowPending()">إلغاء</button>`; h.style.display = 'block'; }
    else h.style.display = 'none';
}
let puFound = [];
function puSearchInput() {
    const qn = normSearch($b('puSearch').value), box = $b('puResults');
    if (!qn) { box.style.display = 'none'; puFound = []; return; }
    const toks = qn.split(' ');
    puFound = products.map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
    box.innerHTML = puFound.length
        ? puFound.map(p => productPickHtml(p, 'puAddProduct', 'بالمخزن ' + stockLabel(p) + (p.costPrice ? ' · آخر شراء ' + fmtNum(p.costPrice) : ''))).join('')
        : `<div class="bill-noresult">الصنف غير موجود في المخزن<button type="button" class="pu-newprod" onclick="puCreateProduct(decodeURIComponent('${encodeURIComponent($b('puSearch').value.trim())}'),'')">➕ إضافة «${escapeHtml($b('puSearch').value.trim())}» كصنف جديد</button></div>`;
    box.style.display = 'block';
}
function puSearchEnter() {
    const raw = $b('puSearch').value.trim(), code = cleanBarcode(raw);
    if (code && code.length >= 4 && /\d/.test(code)) { puAddByBarcode(code); $b('puSearch').value = ''; $b('puResults').style.display = 'none'; return; }
    if (puFound.length) puAddProduct(puFound[0].id);
}
function puScan() { openBarcodeScanner(puAddByBarcode); }
function puAddByBarcode(code, gs1) {
    gs1 = gs1 || parseGS1(code);
    code = gs1 ? gs1.gtin : cleanBarcode(code);
    const p = findByBarcode(code);
    if (p) {
        const ex0 = pu.items.find(x => x.pid === p.id);
        if (ex0 && gs1 && gs1.exp && ex0.expiry && ex0.expiry !== gs1.exp) {   // نفس المادة بتاريخ انتهاء مختلف ← دفعة إضافية
            let b = (ex0.xb || []).find(x => x.expiry === gs1.exp);
            if (b) b.q = (parseInt(b.q) || 0) + 1; else { if (!puHasX(ex0)) { ex0.q0 = ex0.qty; ex0.xb = []; } ex0.xb.push({ q: 1, expiry: gs1.exp, batch: gs1.batch || '' }); }
            puSyncQty(ex0); pu.items.forEach(x => { x.open = false; }); ex0.open = true; puRenderItems(); puChanged();
            Swal.fire({ icon: 'success', title: 'دفعة جديدة بانتهاء ' + gs1.exp + ': ' + p.name, toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); return;
        }
        puAddProduct(p.id); const it = pu.items.find(x => x.pid === p.id); if (it && gs1) { if (gs1.batch && !it.batch) it.batch = gs1.batch; if (gs1.exp && !it.expiry) it.expiry = gs1.exp; puRenderItems(); puChanged(); } Swal.fire({ icon: 'success', title: 'أُضيف: ' + p.name, toast: true, position: 'bottom', showConfirmButton: false, timer: 1200 }); return; }
    offerUnknownBarcode(code, p2 => puAddProduct(p2.id), { onNew: c => puCreateProduct('', c) });
}
function puNew() {
    const has = pu && (pu.items.length || pu.supplier || pu.no) && !pu.editId;
    const g0 = !!(pu && pu.gift && !pu.editId);
    const go = () => { pu = emptyPurchase(); if (g0) pu.gift = true; lsSet(PU_LS.draft, JSON.stringify(pu)); puPendingBc = ''; puShowPending(); puInitNew(); };
    if (!has) return go();
    Swal.fire({ icon: 'question', title: 'وارد جديد؟', text: 'سيتم مسح البيانات الحالية.', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم', cancelButtonText: 'إلغاء' }).then(r => { if (r.isConfirmed) go(); });
}
function puExpiryPush(p, e) {   // يُرجع true إذا أُضيف تاريخ جديد
    const dates = getProductExpiryDates(p);
    if (dates.includes(e)) return false;
    dates.push(e); dates.sort(); p.expiryDates = dates; p.expiryDate = dates[0]; return true;
}
// قفل الحفظ: ضغطتان متتاليتان لا تسجّلان الوارد مرتين (والمعرّف الثابت للمسودة يمنع التكرار عند إعادة المحاولة)
// ---- مواد بلا تاريخ نفاذ: تنبيه قبل حفظ الوارد (واستثناء دائم «بلا تاريخ فعلاً» لكل مادة p.noExp) ----
const puNoExpOf = (it, gift) => { const p = products.find(x => x.id === it.pid); return !!p && !p.noExp && !String(it.expiry || '').trim() && (gift ? (parseInt(it.bonus) || 0) > 0 : ((parseInt(puMainQty(it)) || 0) > 0 || (parseInt(it.bonus) || 0) > 0)); };
async function puExpAsk(miss) {   // يرجع null للرجوع، أو مصفوفة معرّفات المواد المعلَّمة «بلا تاريخ فعلاً»
    const esc = escapeHtml, shown = miss.slice(0, 8), more = miss.length - shown.length;
    const rows = shown.map(it => `<div class="pu-ne-row"><span class="pu-ne-n" dir="ltr">${esc(it.name || '')}</span><label class="pu-ne-sw"><span>بلا تاريخ فعلاً</span><span class="setup-sw"><input type="checkbox" data-ne="${it.pid}"><i></i></span></label></div>`).join('');
    const r = await Swal.fire({ icon: 'warning', title: 'مواد بلا تاريخ نفاذ', html: `<div class="pu-ne"><p>هذه المواد لا تحمل تاريخ نفاذ. إن كانت فعلاً بلا تاريخ فعّل «بلا تاريخ فعلاً» ولن يُسأل عنها مرة أخرى.</p>${rows}${more > 0 ? `<small>و${more} مواد أخرى.</small>` : ''}</div>`, showDenyButton: true, confirmButtonText: 'حفظ كما هي', denyButtonText: 'رجوع لإكمال التواريخ', allowOutsideClick: false,
        preConfirm: () => [...document.querySelectorAll('.pu-ne [data-ne]')].filter(x => x.checked).map(x => parseInt(x.dataset.ne)) });
    if (r.isConfirmed) return r.value || [];
    return null;
}
async function puSave() {
    if (window.__puSaving) return;
    window.__puSaving = true; const sb = $b('puSaveBtn'); if (sb) sb.disabled = true;
    try { return await puSave0(); } finally { window.__puSaving = false; const b2 = $b('puSaveBtn'); if (b2) b2.disabled = false; }
}
async function puSave0() {
    puReadFields();
    const editing = pu.editId ? puAll.find(x => x.id === pu.editId) : null;
    if (!pu.uid) { pu.uid = 'u' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6); lsSet(PU_LS.draft, JSON.stringify(pu)); }   // معرّف ثابت للمسودة: يُستخدم معرّفاً للسجل ومفتاحاً للعملية (يُحفظ فوراً ليصمد أمام إغلاق التطبيق)
    const recId = editing ? editing.id : 'pu' + pu.uid;
    const supplier = pu.supplier.trim();
    let no = pu.no.trim(); if (pu.gift && !no) no = 'BONUS-' + String(pu.date || todayLocalISO()) + '-' + String(Date.now()).slice(-4);
    const gift = !!pu.gift;
    const items = pu.items.filter(it => gift ? parseInt(it.bonus) > 0 : (parseInt(it.qty) > 0 || parseInt(it.bonus) > 0));
    const warn = t => Swal.fire({ icon: 'warning', title: t, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
    if (!supplier) return warn(gift ? 'اكتب اسم المذخر أو المندوب' : 'اكتب اسم المذخر');
    if (!no) return warn('اكتب رقم فاتورة المذخر');
    if (!items.length) return warn(gift ? 'أضف مادة واحدة على الأقل مع عدد البونص' : 'أضف مادة واحدة على الأقل بعدد صحيح');
    if (items.some(it => parseInt(it.qty) > 0 && !(puNum(it.cost) > 0))) {
        const r = await Swal.fire({ icon: 'question', title: 'بعض المواد بلا سعر شراء', text: 'لن يُحسب لها ربح ولن يتغير سعر شرائها. متابعة؟', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'متابعة', cancelButtonText: 'رجوع' });
        if (!r.isConfirmed) return;
    }
    let neFlag = [];
    { const miss = items.filter(it => puNoExpOf(it, gift));
      if (miss.length) { const r = await puExpAsk(miss); if (r === null) { miss.forEach(it => { it.open = true; it.expAsk = true; }); try { puRenderItems(); const el = document.getElementById('puItem-' + pu.items.indexOf(miss[0])); if (el && el.scrollIntoView) el.scrollIntoView({ block: 'center', behavior: 'smooth' }); } catch (e) { /* تجاهل */ } return; } neFlag = r; } }
    if (!puAll.length) await puLoad();   // السجل المحلي كافٍ للفحص؛ لا ننتظر السحابة
    if (!gift && puAll.some(x => x.id !== pu.editId && !x.cancelled && !puIsBonusOnly(x) && puKey(x.supplier) === puKey(supplier) && puKey(x.no) === puKey(no))) {
        const r = await Swal.fire({ icon: 'warning', title: 'رقم الفاتورة مسجّل سابقاً لهذا المذخر', text: 'هل تريد تسجيلها مرة أخرى؟', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'تسجيل', cancelButtonText: 'رجوع' });
        if (!r.isConfirmed) return;
    }
    if (!writesAllowed()) return;
    if (typeof lgGuardClosed === 'function' && !(await lgGuardClosed([pu.date, editing && editing.date].filter(Boolean).map(d => puMonthOf({ date: d, useEntry: pu.useEntry, createdTs: editing && editing.createdTs }))))) return;
    const total = items.reduce((s, it) => s + puNum(it.qty) * puNum(it.cost), 0), ret = puNum(pu.returnAmt);
    if (ret > total) return warn('مبلغ الاسترجاع أكبر من مجموع الفاتورة');
    const prDec = editing ? new Map() : await puPriceReview(items, gift, pu.updStock !== false);   // التعديل لا يُسأل: السعر المُطبَّق سابقاً يبقى
    if (prDec === null) return;
    const oldLines = editing ? (editing.items || []) : [];
    const oldBy = new Map(oldLines.map(l => [l.pid, l])), upd = pu.updStock !== false;
    const snaps = new Map(), lines = [];
    const snap = p => { if (!snaps.has(p.id)) snaps.set(p.id, { p, qty: p.qty, loose: p.loose, costPrice: p.costPrice, price: p.price, pricing: p.pricing, markupPct: p.markupPct, expiryDates: p.expiryDates, expiryDate: p.expiryDate, lastPurchase: p.lastPurchase, subCount: p.subCount, subType: p.subType, subPrice: p.subPrice, subManual: p.subManual, badd: (p._badd || []).slice(), b: btSnapOf(p) }); };
    // 1) الأصناف التي أُزيلت من الفاتورة عند التعديل: نُنقص كميتها السابقة
    const newIds = new Set(items.map(it => it.pid));
    oldLines.filter(l => !newIds.has(l.pid)).forEach(l => {
        const p = products.find(x => x.id === l.pid); if (!p) return; snap(p);
        p.qty = Math.max((parseInt(p.qty) || 0) - puLQ(l), 0);
        puBatchHint(p, null, l);
        if (l.applied !== false && l.cost > 0 && puNum(p.costPrice) === l.cost) p.costPrice = l.prevCost || 0;
        if ((l.applied !== false || l.expOnly) && l.expAdded && l.expiry) { p.expiryDates = getProductExpiryDates(p).filter(e => e !== l.expiry || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
        if ((l.applied !== false || l.expOnly) && l.expAddedX && l.expAddedX.length) { p.expiryDates = getProductExpiryDates(p).filter(e => !l.expAddedX.includes(e) || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
    });
    // 2) الأصناف الحالية: الفرق بين الكمية الجديدة والقديمة
    items.forEach(it => {
        const p = products.find(x => x.id === it.pid); if (!p) return; snap(p);
        const n = parseInt(it.qty) || 0, bn = parseInt(it.bonus) || 0, cost = puNum(it.cost), ecost = gift ? cost : puEffCost(it), isBc = !gift && !!it.bc && bn > 0 && ecost !== cost, old = oldBy.get(it.pid);
        const wasMan = puSubManual(p);
        const xb = (it.xb || []).map(b => ({ q: parseInt(b.q) || 0, expiry: b.expiry || '', batch: (b.batch || '').trim() })).filter(b => b.q > 0);
        const line = { pid: p.id, name: puNameAuto(it, p) ? dispName(p) : it.name, qty: n, bonus: bn, cost, expiry: it.expiry || '', batch: (it.batch || '').trim(), prevQty: (old && old.applied !== false) ? old.prevQty : (parseInt(p.qty) || 0), prevCost: (old && old.applied !== false) ? old.prevCost : (p.costPrice || 0), expAdded: (old && old.applied !== false) ? !!old.expAdded : false };
        if (isBc) { line.bc = true; line.ecost = ecost; }   // بونص محتسب من الكلفة: لا يدخل سجل البونص ولا أرباحه
        const applied = old ? old.applied !== false : (upd && !setupSkip(p));   // السطر القديم يبقى على حاله؛ الجديد لا يحدّث مادة غير مجرودة (وضع التأسيس)
        if (!applied && !old) line.setupSkip = !!(upd && setupSkip(p));
        line.applied = applied;
        const prevPriceTop = Number(p.price) || 0, dec1 = applied ? prDec.get(p.id) : null;
        if (dec1 === 'keep') puStampOld(p, prevPriceTop);
        if (old && old.covered && !applied) line.covered = true;
        if (old && old.setupSkip && !applied) line.setupSkip = true;   // لا تضيع علامة «مؤجَّل» عند تعديل الفاتورة
        if (xb.length) line.xb = xb;
        // السعر والكلفة يُحفظان دائماً (وضع التأسيس يحمي الكمية فقط)
        if (ecost > 0) p.costPrice = ecost;
        if (gift) { if (puNum(it.pprice) > 0) { p.markupPct = null; p.pricing = 'manual'; p.price = puNum(it.pprice); } }   // البونص بلا كلفة: السعر الجديد فقط إن كتبته، وإلا يبقى سعر المادة الحالي
        else { const pm = puPM(it); if (pm === 'percent') { const mk = puNum(puMk(it)); p.pricing = 'percent'; p.markupPct = mk; if (ecost > 0) p.price = markupCalc(ecost, mk); } else if (pm === 'syndicate') { p.markupPct = null; p.pricing = 'syndicate'; if (ecost > 0) p.price = syndPrice(ecost); } else { p.markupPct = null; p.pricing = pm === 'free' ? 'free' : 'manual'; if (puNum(it.pprice) > 0) p.price = puNum(it.pprice); } }
        line.salePrice = Number(p.price) || 0;   // سعر البيع وقت الوارد (للرجوع إليه)
        { const pp = old && old.prevPrice > 0 ? old.prevPrice : prevPriceTop; if (applied && pp > 0 && pp !== line.salePrice) line.prevPrice = pp; if (dec1) line.prDec = dec1; }
        if (!applied) {   // مادة غير مجرودة / «لا تحدّث المخزن»: الكمية ما تتغير لكن قيمة البونص تنحسب
            line.bonusSale = isBc ? 0 : bn * (Number(p.price) || 0);
            if (line.setupSkip) {   // التأسيس يؤجّل الكمية فقط؛ تاريخ الانتهاء حقيقي فيُضاف للمادة دائماً (ويُتتبَّع ليُزال عند التعديل أو الإلغاء)
                if (old && old.expOnly && old.expAdded && old.expiry && old.expiry !== line.expiry) { p.expiryDates = getProductExpiryDates(p).filter(e => e !== old.expiry || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
                if (line.expiry) { if (puExpiryPush(p, line.expiry) || (old && old.expOnly && old.expAdded && old.expiry === line.expiry)) line.expAdded = true; }
                const oldX = (old && old.expOnly && old.expAddedX) || [], want = [...new Set(xb.map(b => b.expiry).filter(Boolean))];
                const gone = oldX.filter(e => !want.includes(e)); if (gone.length) { p.expiryDates = getProductExpiryDates(p).filter(e => !gone.includes(e) || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
                const addedX = want.filter(e => puExpiryPush(p, e) || oldX.includes(e)); if (addedX.length) line.expAddedX = addedX;
                if (line.expAdded || addedX.length) line.expOnly = true;
            }
            lines.push(line); return;
        }
        p.qty = Math.max((parseInt(p.qty) || 0) + n + bn - (old ? puLQ(old) : 0), 0);
        puBatchHint(p, line, old);
        if (old && old.expiry !== line.expiry && old.expAdded && old.expiry) { p.expiryDates = getProductExpiryDates(p).filter(e => e !== old.expiry || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; line.expAdded = false; }
        if (ecost > 0) p.costPrice = ecost;
        if (it.rsc != null || it.rst != null || it.rsp != null) {   // تعديل التجزئة من بطاقة الوارد
            const rc = Math.round(puNum(puRC(it)));
            if (rc > 1) { p.subCount = rc; p.subType = puRT(it); const man = puNum(puRP(it)); p.subManual = man > 0 ? (parseFloat(p.price) > 0 ? parseFloat(p.price) : true) : false; p.subPrice = man > 0 ? man : subPriceCalc(p.price, rc); }
            else { p.subCount = ''; p.subPrice = ''; p.subManual = false; p.loose = 0; }
        } else if (hasRetail(p) && !wasMan && subCountOf(p) > 1) p.subPrice = subPriceCalc(p.price, subCountOf(p));   // التجزئة تتبع سعر البيع الجديد
        line.bonusSale = isBc ? 0 : bn * (Number(p.price) || 0);
        if (line.expiry && puExpiryPush(p, line.expiry)) line.expAdded = true;
        if (xb.length) {   // الدفعات الإضافية: تواريخ انتهائها تُضاف للمادة، وتُتتبَّع لتُزال عند التعديل أو الإلغاء
            line.xb = xb; const oldX = (old && old.expAddedX) || [], want = [...new Set(xb.map(b => b.expiry).filter(Boolean))];
            const gone = oldX.filter(e => !want.includes(e)); if (gone.length) { p.expiryDates = getProductExpiryDates(p).filter(e => !gone.includes(e) || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
            line.expAddedX = want.filter(e => puExpiryPush(p, e) || oldX.includes(e));
        } else if (old && old.expAddedX && old.expAddedX.length) { p.expiryDates = getProductExpiryDates(p).filter(e => !old.expAddedX.includes(e) || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
        const lp = p.lastPurchase;
        if (!gift && (!lp || String(pu.date) >= String(lp.date || ''))) p.lastPurchase = { supplier, no, date: pu.date, qty: n, cost, batch: line.batch, expiry: line.expiry };
        lines.push(line);
    });
    const touched = [...snaps.values()].map(s => s.p);
    let ok; window.__fsWait = 200; try { ok = await saveProductsDelta([...snaps.values()].map(s => deltaFromSnap(s.p, s)), { key: 'pu:' + recId + ':' + pu.uid, kind: 'purchase', inv: recId, no }); } finally { window.__fsWait = null; }   // الحفظ محلي فوراً والمزامنة تكمل بالخلفية
    if (!ok) { snaps.forEach(s => { s.p.qty = s.qty; s.p.loose = s.loose; s.p.costPrice = s.costPrice; s.p.expiryDates = s.expiryDates; s.p.expiryDate = s.expiryDate; s.p.lastPurchase = s.lastPurchase; s.p.price = s.price; s.p.pricing = s.pricing; s.p.markupPct = s.markupPct; s.p.subCount = s.subCount; s.p.subType = s.subType; s.p.subPrice = s.subPrice; s.p.subManual = s.subManual; s.p._badd = s.badd; btBack(s.p, s.b); }); renderAll(); return; }
    try {   // علامة «بلا تاريخ فعلاً»: تُحفظ بالمادة، وتزول تلقائياً عندما يُدخل لها تاريخ نفاذ
        const chg = []; items.forEach(it => { const p = products.find(x => x.id === it.pid); if (!p) return; if (neFlag.includes(it.pid) && !p.noExp) { p.noExp = true; chg.push(p); } else if (p.noExp && String(it.expiry || '').trim()) { delete p.noExp; chg.push(p); } });
        if (chg.length) saveProductsPub(chg).catch(() => {});
    } catch (e) { /* تجاهل */ }
    // تحقق من وصول الكميات للسحابة بالخلفية (لا يوقف العمل)
    setTimeout(async () => {
        try {
            await new Promise(r => setTimeout(r, 4000));
            if (cloudReady() && navigator.onLine && pendingOps === 0) {
                const sn2 = [...snaps.values()], got = await Promise.all(sn2.map(sn => db.collection('pharmacy_stock').doc(String(sn.p.id)).get().catch(() => null)));
                const bad = []; sn2.forEach((sn, k) => { const d = got[k]; if (!d) return; const data = d.exists ? d.data() : null; if (!data || (parseInt(data.qty) || 0) !== (parseInt(sn.p.qty) || 0)) bad.push(sn.p.name); });
                if (bad.length) Swal.fire({ icon: 'warning', title: 'تنبيه: لم تصل بعض الكميات للسحابة', text: 'الأصناف: ' + bad.join('، ') + '. تأكد من قواعد pharmacy_stock ومن الاتصال ثم أعد المحاولة.', confirmButtonColor: '#0f1c38' });
            }
        } catch (e) { /* تجاهل */ }
    }, 0);
    lines.filter(l => l.applied !== false).forEach(l => { const p = products.find(x => x.id === l.pid); const old = oldBy.get(l.pid); logAction('qty', p, [{ f: 'الكمية (' + (editing ? 'تعديل وارد ' : 'وارد ') + no + ' - ' + supplier + ')', from: String(old ? puLQ(old) : l.prevQty), to: String(old ? puLQ(l) : l.prevQty + puLQ(l)) }]); });
    // عند التعديل يُطبَّق على المدفوع ما غيّره المستخدم فقط؛ دفعة وصلت من الموبايل أثناء التعديل لا تُمحى
    const typed = editing && typeof pu.paidWas === 'number' ? Math.max(puNum(editing.paid) + puNum(pu.paid) - pu.paidWas, 0) : puNum(pu.paid);
    const paid = pu.cash ? Math.max(total - ret, 0) : Math.min(typed, Math.max(total - ret, 0));
    let rec;
    if (editing) {
        const diff = paid - puNum(editing.paid);
        rec = { ...editing, seq: (editing.seq && puMonthOf({ ...editing, date: pu.date, useEntry: !!pu.useEntry }) === puMonthOf(editing)) ? editing.seq : puNextSeq(puMonthOf({ ...editing, date: pu.date, useEntry: !!pu.useEntry }), editing.id), stmt: !!pu.stmt, useEntry: !!pu.useEntry, cash: !!pu.cash, supplier, no, date: pu.date, items: lines, returnAmt: ret, paid, notes: pu.notes.trim(), editedAt: new Date().toISOString() };
        rec.payments = (editing.payments || []).slice(); if (Math.abs(diff) > 0.001) rec.payments.push({ at: todayLocalISO(), amount: diff, adj: true });
    } else {
        rec = { id: recId, seq: puNextSeq((pu.useEntry ? todayLocalISO() : String(pu.date)).slice(0, 7)), stmt: !!pu.stmt, useEntry: !!pu.useEntry, cash: !!pu.cash, supplier, no, date: pu.date, items: lines, returnAmt: ret, paid, payments: paid > 0 ? [{ at: pu.date, amount: paid }] : [], notes: pu.notes.trim(), cancelled: false, createdTs: new Date().toISOString(), ...(pu.fuLoan ? { fuLoan: pu.fuLoan } : {}) };
    }
    if (rec.cash) delete rec.seq;   // الشراء النقدي لا يأخذ رقماً في سجل الطلبيات
    if (gift) { rec.gift = true; rec.bonusOnly = true; delete rec.seq; }
    else if (puLooksBonus(rec) && !(pu.items || []).some(it => puNum(it.ret) > 0)) { rec.bonusOnly = true; rec.autoBonus = true; delete rec.seq; }   // قائمة كلها بونص: لا تدخل سجل الوارد ولا الطلبيات
    else if (rec.autoBonus) { rec.bonusOnly = false; rec.autoBonus = false; if (!rec.seq) rec.seq = puNextSeq(puMonthOf(rec), rec.id); }
    const autoBo = !gift && !!rec.autoBonus;
    puSaveRecord(rec).catch(() => {});   // محلي فوراً، والسحابة بالخلفية
    try { if (typeof docOnArrive === 'function') docOnArrive((rec.items || []).map(l => l.pid), rec.id); } catch (e) { /* تجاهل */ }
    puUpsertSupplier(supplier).catch(() => {});
    renderAll();
    const retMap = {}; (pu.items || []).forEach(it => { if (puNum(it.ret) > 0) retMap[it.pid] = puNum(it.ret); });   // مواد علّمتها «مردود» أثناء الإدخال
    pu = emptyPurchase(); lsSet(PU_LS.draft, JSON.stringify(pu)); puInitNew();
    if (gift) { Swal.fire({ icon: 'success', title: editing ? 'حُفظت التعديلات وصُحّح المخزن' : 'حُفظ البونص وأُضيف للمخزن', toast: true, position: 'bottom', showConfirmButton: false, timer: 2500 }); if (!editing && typeof fuAfterPurchase === 'function') setTimeout(() => fuAfterPurchase(rec), 2700); if (!editing && typeof ndAfterPurchase === 'function') ndAfterPurchase(rec); puTab('bonus'); return; }
    Swal.fire({ icon: 'success', title: autoBo ? 'حُفظت كقائمة بونص وأُضيفت للمخزن (سجل البونص فقط)' : editing ? 'حُفظت التعديلات وصُحّح المخزن' : 'حُفظ الوارد وأُضيفت الكميات للمخزن', toast: true, position: 'bottom', showConfirmButton: false, timer: 2500 });
    if (!editing && typeof fuAfterPurchase === 'function') setTimeout(() => fuAfterPurchase(rec), 2700);   // وعود بونص مفتوحة على موادّ هذا الوارد
    if (!editing && typeof ndAfterPurchase === 'function') ndAfterPurchase(rec);   // خروج المواد الواصلة من «قيد الطلب»
    if (editing) puTab('log');
    if (Object.keys(retMap).length && typeof ptOpenReturnFor === 'function') ptOpenReturnFor(rec, retMap);
}
async function puCancelEdit() { if (!(await askSure('إلغاء التعديل؟', 'ستضيع كل التغييرات غير المحفوظة على هذه الفاتورة.', 'إلغاء التعديل'))) return; const wasGift = !!(pu && pu.gift); pu = emptyPurchase(); lsSet(PU_LS.draft, JSON.stringify(pu)); puInitNew(); if (wasGift) puTab('bonus'); }
function puEdit(id) {
    const r = puAll.find(x => x.id === id); if (!r || r.cancelled) return;
    if (pu && pu.items.length && !pu.editId) { /* المسودة الحالية ستُستبدل */ }
    pu = { editId: r.id, gift: !!r.gift, stmt: !!r.stmt, useEntry: !!r.useEntry, cash: !!r.cash, supplier: r.supplier, no: r.no, date: r.date, returnAmt: r.returnAmt || '', paid: r.paid || '', paidWas: puNum(r.paid), notes: r.notes || '', items: (r.items || []).map(l => ({ pid: l.pid, name: l.name, qty: l.qty, bonus: l.bonus || '', bc: !!l.bc, cost: l.cost, expiry: l.expiry || '', batch: l.batch || '', xb: l.xb && l.xb.length ? l.xb.map(b => ({ ...b })) : undefined, q0: l.xb && l.xb.length ? (parseInt(l.qty) || 0) - l.xb.reduce((t, b) => t + (parseInt(b.q) || 0), 0) : undefined })) };
    puTab('new'); window.scrollTo(0, 0);
}

// ---------- السجل ----------
function puCardHtml(r, extra, withSeq) {
    const rem = puRemaining(r);
    const tags = (r.cancelled ? '<em class="tg bad">ملغى</em>' : '') + (rem > 0 ? `<em class="tg warn">متبقي ${fmtNum(rem)}</em>` : '') + (puNum(r.returnAmt) > 0 ? `<em class="tg">استرجاع ${fmtNum(r.returnAmt)}</em>` : '') + (r.stmt ? '<em class="tg">✓ كشف</em>' : '') + (r.cash ? '<em class="tg">نقدي</em>' : '');
    return `<div class="bill-card ${r.cancelled ? 'cancelled' : ''}">
        ${withSeq && puSelMode ? `<button type="button" class="sel-ck ${puSel.has(r.id) ? 'on' : ''}" onclick="puSelToggle('${r.id}',event)" aria-label="تحديد">${puSel.has(r.id) ? '✓' : ''}</button>` : ''}
        ${withSeq ? `<div class="pu-seqbox" onclick="puSeqEdit('${r.id}', event)" title="رقم القائمة في الشهر — انقر للتعديل">${r.cash ? '—' : (r.seq || '؟')}</div>` : ''}
        <div class="bill-card-main" onclick="${withSeq && puSelMode ? `puSelToggle('${r.id}',event)` : `puOpen('${r.id}')`}">
            <b>${escapeHtml(r.supplier)}</b> <span dir="ltr">${escapeHtml(r.no)}</span> ${tags}
            <small>${escapeHtml(fmtDateDMY(r.date))} • ${(r.items || []).length} مادة</small>
        </div>
        <div class="bill-card-amt">${fmtNum(puNetOf(r))}<small>د.ع</small></div>
        ${withSeq && !r.cancelled ? `<button type="button" class="stmt-ck ${r.stmt ? 'on' : ''}" onclick="event.stopPropagation();lgToggleStmt('inv','${r.id}')" aria-label="وصل الكشف" title="وصل كشف هذه القائمة">${r.stmt ? '✓' : ''}<small>كشف</small></button>` : ''}
        ${extra || (r.cancelled ? `<button type="button" class="bill-tb-btn bill-danger" onclick="puDeletePermanently('${r.id}')">🗑 حذف</button>` : '')}
    </div>`;
}
// حذف نهائي لوارد ملغى فقط؛ الكميات أُنقصت أصلاً عند الإلغاء ولا يدخل في المستحقات
async function puDeletePermanently(id) {
    const r = puAll.find(x => x.id === id);
    if (!r || !r.cancelled) { Swal.fire({ icon: 'info', title: 'الحذف النهائي للوارد الملغى فقط', text: 'ألغِ الوارد أولاً ثم احذفه.', confirmButtonColor: '#0f1c38' }); return; }
    const c = await Swal.fire({ icon: 'warning', title: 'حذف وارد ' + escapeHtml(r.supplier) + ' (' + escapeHtml(r.no) + ') نهائياً؟', html: 'سيُحذف من هذا الجهاز ومن السحابة ولا يمكن استرجاعه.<br>لا يتأثر المخزون ولا مستحقات المذاخر (فهو ملغى أصلاً).', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'احذف نهائياً', cancelButtonText: 'تراجع' });
    if (!c.isConfirmed) return;
    if (cloudReady() && !navigator.onLine && !persistenceOn) { Swal.fire({ icon: 'error', title: 'لا يوجد اتصال', text: 'الحذف النهائي يحتاج اتصالاً حتى لا يعود الوارد من السحابة.', confirmButtonColor: '#0f1c38' }); return; }
    await trashPut('purchase', r);   // نسخة في سلة المحذوفات
    const _was = puAll.slice();
    puAll = puAll.filter(x => x.id !== r.id);   // يختفي فوراً، ويُعاد إن رفضت السحابة الحذف
    lsSet(PU_LS.list, JSON.stringify(puAll));
    if (typeof renderPuLog === 'function' && $b('puLogList')) renderPuLog();
    try {
        if (cloudReady()) await fsWrite(db.collection('pharmacy_purchases').doc(r.id).delete());
        Swal.fire({ icon: 'success', title: 'حُذف الوارد نهائياً', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    } catch (e) { puAll = _was; lsSet(PU_LS.list, JSON.stringify(puAll)); if (typeof renderPuLog === 'function' && $b('puLogList')) renderPuLog(); Swal.fire({ icon: 'error', title: 'تعذر الحذف', text: e.message || String(e), confirmButtonColor: '#0f1c38' }); }
}
// ترقيم القوائم الشهري (عمود «ت» في الإكسل): يبدأ من 1 كل شهر ويتبع الإدخال، ويمكن تعديله بالنقر عليه
function puMonthRecs(m) { return puAll.filter(r => !puIsBonusOnly(r) && !r.cash && puMonthOf(r) === m); }
function puNextSeq(m, exceptId) { return puMonthRecs(m).filter(r => r.id !== exceptId).reduce((a, r) => Math.max(a, parseInt(r.seq) || 0), 0) + 1; }
function puSeqCmp(a, b) { return ((parseInt(a.seq) || 1e9) - (parseInt(b.seq) || 1e9)) || String(a.createdTs || a.date).localeCompare(String(b.createdTs || b.date)); }
function puMonthsList() { return [...new Set(puAll.filter(r => !puIsBonusOnly(r)).map(puMonthOf).filter(Boolean))].sort().reverse(); }
function puLogFillMonths() {
    const sel = $b('puLogMonth'); if (!sel) return;
    const cur = sel.value, ms = puMonthsList();
    sel.innerHTML = '<option value="">كل الأشهر</option>' + ms.map(m => `<option value="${m}">${m} (${puMonthRecs(m).length})</option>`).join('');
    if (!sel.dataset.init) { sel.dataset.init = '1'; sel.value = ms[0] || ''; } else sel.value = (cur === '' || ms.includes(cur)) ? cur : (ms[0] || '');
}
function renderPuLog() {
    puLogFillMonths();
    const q = puKey($b('puLogSearch').value), m = $b('puLogMonth') ? $b('puLogMonth').value : '';
    let arr = puAll.filter(r => !puIsBonusOnly(r)).filter(r => !m || puMonthOf(r) === m).filter(r => !q || [r.supplier, r.no].some(x => puKey(x).includes(q)) || (r.items || []).some(l => puKey(l.name).includes(q)));
    arr = m ? arr.slice().sort(puSeqCmp) : arr.slice().sort((a, b) => puMonthOf(b).localeCompare(puMonthOf(a)) || puSeqCmp(a, b));
    puLogShown = arr.map(r => r.id);
    $b('puLogList').innerHTML = arr.map(r => puCardHtml(r, undefined, true)).join('') || '<div class="bill-none">لا توجد واردات مسجّلة بعد.</div>';
    puSelBarRender();
}
async function puSeqEdit(id, ev) {
    if (ev) ev.stopPropagation();
    const r = puAll.find(x => x.id === id); if (!r) return;
    const res = await Swal.fire({ title: 'رقم القائمة في شهر ' + puMonthOf(r), text: 'يتطابق مع ترقيم القوائم الورقية', input: 'number', inputValue: r.seq || puNextSeq(puMonthOf(r), r.id), inputAttributes: { min: 1, step: 1 }, showCancelButton: true, confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
    if (!res.isConfirmed) return;
    const n = parseInt(res.value); if (!(n > 0)) return;
    const dup = puMonthRecs(puMonthOf(r)).find(x => x.id !== r.id && parseInt(x.seq) === n);
    if (dup) { const c = await Swal.fire({ icon: 'question', title: 'الرقم ' + n + ' مستخدم', text: 'مستخدم لقائمة ' + dup.supplier + ' (' + dup.no + '). المتابعة تعطي الرقمين نفسه.', showCancelButton: true, confirmButtonText: 'متابعة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' }); if (!c.isConfirmed) return; }
    r.seq = n; await puSaveRecord(r); renderPuLog();
}
function puOpen(id) {
    const r = puAll.find(x => x.id === id); if (!r) return;
    const rows = (r.items || []).map(it => `<tr><td dir="ltr">${puNameHtml(it)}${it.applied === false ? ' <em class="tg warn">' + puLineTag(it) + '</em>' : ''}</td><td>${fmtNum(it.qty)}${it.bonus ? ' <small>+' + fmtNum(it.bonus) + ' بونص</small>' : ''}</td><td>${fmtNum(it.cost)}</td><td dir="ltr">${escapeHtml(it.expiry || '—')}${(it.xb || []).map(b => '<br><small><bdi>' + fmtNum(b.q) + ' × ' + escapeHtml(b.expiry || '—') + '</bdi></small>').join('')}</td><td dir="ltr">${escapeHtml(it.batch || '—')}</td><td>${fmtNum(it.qty * it.cost)}</td></tr>`).join('');
    const pays = (r.payments || []).map(p => `<div>${escapeHtml(fmtDateDMY(p.at))} — ${fmtNum(p.amount)} د.ع</div>`).join('') || '<div>لا دفعات</div>';
    const btn = (label, fn, cls) => `<button type="button" class="bill-tb-btn ${cls || ''}" onclick="Swal.close();${fn}">${label}</button>`;
    Swal.fire({
        title: escapeHtml(r.supplier) + ' — ' + escapeHtml(r.no), showConfirmButton: false, showCloseButton: true, width: 640,
        html: `<div class="pu-detail"><div class="pu-d-meta">${escapeHtml(fmtDateDMY(r.date))}${r.cancelled ? ' • <b style="color:#b91c1c">ملغى</b>' : ''}</div>
            <div class="pu-d-scroll"><table class="bill-table"><thead><tr><th>المادة</th><th>العدد</th><th>السعر</th><th>الانتهاء</th><th>الدفعة</th><th>المجموع</th></tr></thead><tbody>${rows}</tbody></table></div>
            <div class="pu-d-tot"><div>المجموع: <b>${fmtNum(puTotalOf(r))}</b></div><div>الاسترجاع: <b>${fmtNum(puNum(r.returnAmt) + (typeof lgLinkedRet === 'function' ? lgLinkedRet(r.id, 'all') : 0))}</b></div><div>الصافي: <b>${fmtNum(puNetOf(r))}</b></div><div>المدفوع: <b>${fmtNum(r.paid)}</b></div><div>المتبقي: <b>${fmtNum(puRemaining(r))}</b></div></div>
            <div class="pu-d-pays"><b>الدفعات:</b>${pays}</div>${typeof lgLinkedHtml === 'function' ? lgLinkedHtml(r.id) : ''}${r.notes ? `<div class="pu-d-pays"><b>ملاحظات:</b> ${escapeHtml(r.notes)}</div>` : ''}
            <div class="pu-d-btns"><button type="button" class="bill-tb-btn" onclick="puOneOut('${r.id}','print')">🖨️ طباعة</button><button type="button" class="bill-tb-btn" onclick="puOneOut('${r.id}','csv')">⬇️ Excel</button>${r.cancelled ? btn('🗑 حذف نهائي', `puDeletePermanently('${r.id}')`, 'bill-danger') : btn('✏️ تعديل الفاتورة', `puEdit('${r.id}')`) + btn('📦 تحديث المخزن', `puApplyDialog('${r.id}')`) + btn('💳 تسديد', `puPay('${r.id}')`, 'bill-pay') + btn('📦 إرجاع مواد', `lgOpenReturn({listId:'${r.id}'})`) + btn('↩️ مبلغ الاسترجاع', `puSetReturn('${r.id}')`) + btn('✖ إلغاء الوارد', `puCancel('${r.id}')`, 'bill-danger')}</div></div>`
    });
}
async function puSetReturn(id) {
    const r = puAll.find(x => x.id === id); if (!r) return;
    const res = await Swal.fire({ title: 'مبلغ الاسترجاع', html: `مجموع الفاتورة: <b>${fmtNum(puTotalOf(r))} د.ع</b>`, input: 'number', inputValue: puNum(r.returnAmt) || '', inputAttributes: { min: 0, max: puTotalOf(r) }, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء' });
    if (!res.isConfirmed) return;
    if (typeof lgGuardClosed === 'function' && !(await lgGuardClosed([puMonthOf(r)]))) return;
    r.returnAmt = Math.min(Math.max(puNum(res.value), 0), puTotalOf(r));
    if (puNum(r.paid) > puNetOf(r)) r.paid = puNetOf(r);
    await puSaveRecord(r); puRefreshCurrent();
}
async function puCancel(id) {
    const r = puAll.find(x => x.id === id); if (!r || r.cancelled) return;
    const res = await Swal.fire({ icon: 'warning', title: 'إلغاء الوارد؟', text: 'ستُنقص الكميات المضافة من المخزن ويُلغى مبلغها من المستحقات.', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'نعم، إلغاء', cancelButtonText: 'رجوع' });
    if (!res.isConfirmed) return;
    if (!writesAllowed()) return;
    if (typeof lgGuardClosed === 'function' && !(await lgGuardClosed([puMonthOf(r)]))) return;
    const touched = [], csnaps = new Map();
    (r.items || []).forEach(l => {
        const p = products.find(x => x.id === l.pid); if (!p) return;
        if (!csnaps.has(p.id)) csnaps.set(p.id, { qty: p.qty, loose: p.loose, costPrice: p.costPrice, price: p.price, subPrice: p.subPrice, expiryDates: p.expiryDates, expiryDate: p.expiryDate, lastPurchase: p.lastPurchase, badd: (p._badd || []).slice(), b: btSnapOf(p) });
        p.qty = Math.max((parseInt(p.qty) || 0) - puLQ(l), 0);
        puBatchHint(p, null, l);
        if (l.applied !== false && l.cost > 0 && puNum(p.costPrice) === l.cost) p.costPrice = l.prevCost || 0;
        if ((l.applied !== false || l.expOnly) && l.expAdded && l.expiry) { p.expiryDates = getProductExpiryDates(p).filter(e => e !== l.expiry || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
        if ((l.applied !== false || l.expOnly) && l.expAddedX && l.expAddedX.length) { p.expiryDates = getProductExpiryDates(p).filter(e => !l.expAddedX.includes(e) || puStillStock(p, e)); p.expiryDate = p.expiryDates[0] || ''; }
        if (l.applied !== false && l.prevPrice > 0 && Number(p.price) === Number(l.salePrice)) { p.price = l.prevPrice; if (hasRetail(p) && !puSubManual(p) && subCountOf(p) > 1) p.subPrice = subPriceCalc(p.price, subCountOf(p)); }   // إلغاء الوارد يرجع السعر السابق إن لم يتغير بعده
        touched.push(p);
    });
    r.cancelled = true;   // مؤقتاً لإعادة حساب «آخر وارد» دون هذه الفاتورة
    touched.forEach(pp => { const rest = puLinesOf(pp.id)[0]; pp.lastPurchase = rest ? { supplier: rest.r.supplier, no: rest.r.no, date: rest.r.date, qty: rest.l.qty, cost: rest.l.cost, batch: rest.l.batch || '', expiry: rest.l.expiry || '' } : null; });
    r.cancelled = false;
    if (touched.length) {   // مفتاح عملية ثابت: إلغاء الوارد نفسه من جهازين لا يُنقص المخزن مرتين
        const _cop = { key: 'pu:' + r.id + ':cancel', kind: 'pucancel', inv: r.id, no: r.no };
        const okc = await saveProductsDelta([...new Set(touched)].map(p => deltaFromSnap(p, csnaps.get(p.id))), _cop);
        if (!okc) { [...new Set(touched)].forEach(p => { const sn = csnaps.get(p.id); p.qty = sn.qty; p.loose = sn.loose; p.costPrice = sn.costPrice; p.price = sn.price; p.subPrice = sn.subPrice; p.expiryDates = sn.expiryDates; p.expiryDate = sn.expiryDate; p.lastPurchase = sn.lastPurchase; p._badd = sn.badd; btBack(p, sn.b); }); renderAll(); return; }
    }
    r.cancelled = true; r.cancelledAt = todayLocalISO();
    await puSaveRecord(r); renderAll(); puRefreshCurrent();
    try { if (typeof docOnRevert === 'function') docOnRevert(r.id); } catch (e) { /* تجاهل */ }
}
function puRefreshCurrent() { if (puTabName === 'log') renderPuLog(); else if (puTabName === 'debt') renderPuDebt(); else if (puTabName === 'month') renderPuMonth(); else if (puTabName === 'ret') lgRenderRet('ret'); else if (puTabName === 'unrec') lgRenderRet('unrec'); else if (puTabName === 'pay') lgPayRender(); else if (puTabName === 'bonus') lgRenderBonus(); else if (puTabName === 'blink') lgRenderBlink(); else if (puTabName === 'unify') lgRenderUnify(); else if (puTabName === 'xfer') lgRenderXfer(); else if (puTabName === 'exp') lgRenderExp(); else if (puTabName === 'sum') lgRenderSum(true); else if (puTabName === 'hub') lgRenderHub(); else if (puTabName === 'sup') renderPuSuppliers(); }

// ---------- المستحقات ----------
async function puPay(id) {
    const r = puAll.find(x => x.id === id); if (!r) return;
    const rem = puRemaining(r);
    if (rem <= 0) { Swal.fire({ icon: 'info', title: 'لا يوجد مبلغ متبقٍ', confirmButtonColor: '#0f1c38' }); return; }
    const res = await Swal.fire({ title: 'تسديد للمذخر — ' + escapeHtml(r.no), html: `المتبقي: <b>${fmtNum(rem)} د.ع</b>`, input: 'number', inputValue: rem, inputAttributes: { min: 0, max: rem }, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'تسجيل الدفعة', cancelButtonText: 'إلغاء' });
    const amt = parseFloat(res && res.value);
    if (!res.isConfirmed || !(amt > 0)) return;
    const pay = Math.min(amt, rem);
    r.paid = puNum(r.paid) + pay; (r.payments = r.payments || []).push({ at: todayLocalISO(), amount: pay });
    await puSaveRecord(r); puRefreshCurrent();
}
async function puPaySupplier(name) {
    const list = puAll.filter(r => puKey(r.supplier) === puKey(name) && puRemaining(r) > 0).sort((a, b) => String(a.date).localeCompare(String(b.date)));
    const owed = list.reduce((s, r) => s + puRemaining(r), 0); if (owed <= 0) return;
    const res = await Swal.fire({ title: 'تسديد للمذخر ' + escapeHtml(name), html: `إجمالي المستحق: <b>${fmtNum(owed)} د.ع</b><br><small>يُوزَّع المبلغ على الفواتير الأقدم أولاً</small>`, input: 'number', inputValue: owed, inputAttributes: { min: 0, max: owed }, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'تسجيل', cancelButtonText: 'إلغاء' });
    let left = Math.min(parseFloat(res && res.value) || 0, owed);
    if (!res.isConfirmed || !(left > 0)) return;
    for (const r of list) {
        if (left <= 0) break;
        const pay = Math.min(left, puRemaining(r)); left -= pay;
        r.paid = puNum(r.paid) + pay; (r.payments = r.payments || []).push({ at: todayLocalISO(), amount: pay });
        await puSaveRecord(r);
    }
    puRefreshCurrent();
}
function renderPuDebt() {
    const groups = new Map();
    puAll.filter(r => puRemaining(r) > 0).forEach(r => { const k = puKey(r.supplier); if (!groups.has(k)) groups.set(k, { name: r.supplier, list: [] }); groups.get(k).list.push(r); });
    const arr = [...groups.values()].map(g => ({ ...g, owed: g.list.reduce((s, r) => s + puRemaining(r), 0) })).sort((a, b) => b.owed - a.owed);
    const total = arr.reduce((s, g) => s + g.owed, 0);
    $b('puDebtSummary').innerHTML = `<span>إجمالي مستحقات المذاخر</span><b>${fmtNum(total)} د.ع</b><small>${arr.length} مذخر</small>`;
    $b('puDebtList').innerHTML = arr.map(g => `
        <div class="pu-group">
            <div class="pu-group-h"><b>${escapeHtml(g.name)}</b><span>${fmtNum(g.owed)} د.ع</span><button type="button" class="bill-tb-btn bill-pay" onclick="puPaySupplier(decodeURIComponent('${encodeURIComponent(g.name)}'))">تسديد للمذخر</button></div>
            ${g.list.sort((a, b) => String(a.date).localeCompare(String(b.date))).map(r => puCardHtml(r, `<button type="button" class="bill-tb-btn bill-pay" onclick="puPay('${r.id}')">تسديد</button>`)).join('')}
        </div>`).join('') || '<div class="bill-none">لا توجد مستحقات للمذاخر 🎉</div>';
    puHomeBadge();
}
function puHomeBadge() {
    const el = $b('homePuOwed'); if (!el) return;
    const total = puAll.reduce((s, r) => s + puRemaining(r), 0);
    el.innerText = total > 0 ? 'مستحق للمذاخر: ' + fmtNum(total) : 'فواتير المذاخر';
}

// ---------- الكشف الشهري ----------
function puMonthNow() { return todayLocalISO().slice(0, 7); }
// (سجل الطلبيات الشهري/السنوي: انظر ledger.js)
const PU_PANE_TITLES = { month: 'تقرير الوارد الشهري', ret: 'سجل المردود', unrec: 'المردود غير المقطوع', pay: 'مدفوعات المذاخر', bonus: 'البونص', xfer: 'التبادل بين الصيدليات', exp: 'المنتهي والتالف', sum: 'الملخص المالي' };
function puPrint(paneId) {   // معاينة داخل التطبيق لمحتوى التبويب (بدون عناصر التحكم) مع زر الطباعة
    const pane = document.getElementById(paneId); if (!pane) return;
    const c = pane.cloneNode(true);
    c.querySelectorAll('.print-only').forEach(e => { e.classList.remove('print-only'); e.style.display = 'block'; });   // ورقة الطباعة تظهر بالمعاينة
    c.querySelectorAll('.no-print, button, input, select, textarea, script, label.pu-chk').forEach(e => e.remove());
    c.querySelectorAll('[onclick]').forEach(e => e.removeAttribute('onclick'));
    c.removeAttribute('id'); c.querySelectorAll('[id]').forEach(e => e.removeAttribute('id'));
    c.classList.remove('pu-pane', 'active', 'print-active'); c.style.display = 'block';
    const key = paneId.replace('puPane-', '');
    openReport({ title: PU_PANE_TITLES[key] || 'تقرير', html: c.innerHTML, fileName: puPdfName(key) });
}

// اسم ملف PDF بالإنكليزية: Al-Diwan-Pharmacy_Purchase-Invoices_Monthly_2026-10 / ..._Yearly_2026
function puPdfName(key) {
    const base = 'Al-Diwan-Pharmacy_', day = (typeof todayLocalISO === 'function' ? todayLocalISO() : '');
    if (key === 'month' && typeof puStmtRange === 'function') {
        const rg = puStmtRange(), sup = ($b('puMonthSup') || {}).value || '';
        return base + 'Purchase-Invoices_' + (rg.year ? 'Yearly_' : 'Monthly_') + rg.file + (sup ? '_' + (String(sup).replace(/[^A-Za-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'Supplier') : '');
    }
    const N = { ret: 'Supplier-Returns', unrec: 'Unrecognized-Returns', pay: 'Supplier-Payments', bonus: 'Bonus', xfer: 'Pharmacy-Transfers', exp: 'Expired-and-Damaged', sum: 'Financial-Summary' };
    return base + (N[key] || 'Report') + (day ? '_' + day : '');
}

// ---------- المذاخر والأسعار ----------
function renderPuSuppliers() {
    const names = puSupplierNames();
    $b('puSupList2').innerHTML = names.map(n => {
        const list = puAll.filter(r => !r.cancelled && puKey(r.supplier) === puKey(n));
        const net = list.reduce((s, r) => s + puNetOf(r), 0), owed = list.reduce((s, r) => s + puRemaining(r), 0);
        const rec = puSuppliers.find(s => puKey(s.name) === puKey(n)) || {};
        const enc = encodeURIComponent(n);
        return `<div class="bill-card ${rec.closed ? 'is-closed' : ''}"><div class="bill-card-main" onclick="puEditSupplier(decodeURIComponent('${enc}'))"><b>${escapeHtml(n)}</b>${rec.closed ? '<em class="tg">مغلق</em>' : ''}${owed > 0 ? `<em class="tg warn">مستحق ${fmtNum(owed)}</em>` : ''}<small>${rec.phone ? escapeHtml(rec.phone) + ' • ' : ''}${list.length} فاتورة • إجمالي التعامل ${fmtNum(net)} د.ع</small></div><button type="button" class="bill-tb-btn" onclick="puEditSupplier(decodeURIComponent('${enc}'))">تعديل</button></div>`;
    }).join('') || '<div class="bill-none">لا توجد مذاخر بعد — تُضاف تلقائياً عند أول وارد.</div>';
}
async function puEditSupplier(name) {
    const isNew = !name, rec = puSuppliers.find(s => puKey(s.name) === puKey(name)) || { id: '', name: '', phone: '' };
    const res = await Swal.fire({
        title: isNew ? 'إضافة مذخر' : 'تعديل المذخر', showCancelButton: true, showDenyButton: !isNew, denyButtonText: '🗑 حذف المذخر', confirmButtonColor: '#0f1c38', confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء',
        html: `<div class="sw-form"><label>اسم المذخر<input id="swSupName" class="swal2-input" value="${escapeHtml(rec.name || name)}"></label>
            <label>الهاتف (اختياري)<input id="swSupPhone" class="swal2-input" dir="ltr" inputmode="tel" value="${escapeHtml(rec.phone || '')}"></label>
            <label class="pu-chk"><input type="checkbox" id="swSupClosed" ${rec.closed ? 'checked' : ''}><span>مذخر مغلق (يُخفى من اقتراحات الوارد الجديد ويبقى سجله)</span></label></div>`,
        preConfirm: () => { const n = document.getElementById('swSupName').value.trim(); if (!n) { Swal.showValidationMessage('اكتب اسم المذخر'); return false; } return { name: n, phone: document.getElementById('swSupPhone').value.trim(), closed: document.getElementById('swSupClosed').checked }; }
    });
    if (res.isDenied) { await puDeleteSupplier(rec.name || name); return; }
    if (!res.isConfirmed || !res.value) return;
    const nn = res.value.name, old = rec.name || name;
    await puSaveSupplierRec({ id: rec.id || 's' + Date.now(), name: nn, phone: res.value.phone, closed: !!res.value.closed });
    if (old && puKey(old) !== puKey(nn)) {   // إعادة التسمية تنعكس على الواردات السابقة
        for (const r of puAll.filter(x => puKey(x.supplier) === puKey(old))) { r.supplier = nn; await puSaveRecord(r); }
    }
    puFillSupplierList(); renderPuSuppliers();
}
function puCmpInput() {
    const qn = normSearch($b('puCmpSearch').value), box = $b('puCmpResults');
    if (!qn) { box.style.display = 'none'; return; }
    const toks = qn.split(' ');
    const found = products.map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 6).map(x => x[0]);
    box.innerHTML = found.map(p => productPickHtml(p, 'puCmpShow', '')).join('') || '<div class="bill-noresult">لا توجد نتائج</div>';
    box.style.display = 'block';
}
function puCmpShow(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    $b('puCmpResults').style.display = 'none'; $b('puCmpSearch').value = p.name;
    const by = new Map();
    puAll.filter(r => !r.cancelled && !puIsBonusOnly(r)).forEach(r => (r.items || []).filter(l => l.pid === id && l.cost > 0).forEach(l => {
        const k = puKey(r.supplier), e = by.get(k) || { name: r.supplier, last: null, count: 0, qty: 0 };
        e.count++; e.qty += l.qty; if (!e.last || String(r.date) >= String(e.last.date)) e.last = { date: r.date, cost: l.cost }; by.set(k, e);
    }));
    const arr = [...by.values()].sort((a, b) => a.last.cost - b.last.cost);
    $b('puCmpBody').innerHTML = arr.length
        ? `<table class="bill-table"><thead><tr><th>المذخر</th><th>آخر سعر</th><th>تاريخه</th><th>مرات الشراء</th></tr></thead><tbody>${arr.map((e, i) => `<tr class="${i === 0 ? 'pu-best' : ''}"><td>${i === 0 ? '✅ ' : ''}${escapeHtml(e.name)}</td><td><b>${fmtNum(e.last.cost)}</b></td><td>${escapeHtml(fmtDateDMY(e.last.date))}</td><td>${e.count}</td></tr>`).join('')}</tbody></table><div class="bill-set-hint">سعر البيع الحالي: ${fmtNum(p.price)} د.ع${p.costPrice ? ' • سعر الشراء المسجّل: ' + fmtNum(p.costPrice) : ''}</div>`
        : '<div class="bill-none">لا توجد مشتريات مسجّلة لهذا الدواء بعد.</div>';
}

// ---------- إعادة إرسال السجلات المحفوظة محلياً فقط ----------
let syncingLocal = false;
function localOnlyCounts() { return ''; }
async function syncLocalRecords(auto) {
    if (!cloudReady() || !navigator.onLine || syncingLocal) return 0;
    if (typeof recvOnly === 'function' && recvOnly()) return 0;   // الاستقبال فقط: لا رفع إلى السحابة
    // الفحص الشامل يقرأ آلاف المستندات (فواتير ووارد ومذاخر ودفتر): تلقائياً مرة كل 12 ساعة، ويدوياً (سحب للتحديث أو «مزامنة الآن») مرة كل 3 ساعات،
    // وفوراً فقط إن وُجدت سجلات لم تُرسل (diwanNeedsPush). الكتابات العادية تُرسل لوحدها من طابور Firestore ولا تحتاج مقارنة.
    if (lsGet('diwanNeedsPush') !== '1') {
        const ago = Date.now() - (+lsGet('diwanPushedAt') || 0);
        if (auto ? (lsGet('diwanPushedOnce') === sessionStorage.getItem('diwanSess') || ago < 12 * 3600e3) : ago < 3 * 3600e3) return 0;
    }
    syncingLocal = true; let n = 0, allOk = true;
    const _isOwner = typeof userRole !== 'undefined' && userRole === 'owner', _denied = e => !!(e && e.code === 'permission-denied');   // رفض الصلاحية للموظف ليس فشلاً قابلاً للإعادة
    try {
        try { n += await pushLocalInvoices(); } catch (e) { if (!_denied(e)) allOk = false; /* القواعد */ }
        try {
            const snap = await fsGetAllPaged('pharmacy_purchases'); const have = new Map(); snap.forEach(d => have.set(d.id, d.data()));
            const dk = c => puKey(c.supplier) + '|' + puKey(c.no) + '|' + String(c.date || '') + '|' + puTotalOf(c);   // نفس معيار puLoad: الرقم والمبلغ معاً
            const hk = new Set([...have.values()].filter(c => puKey(c.no)).map(dk));
            for (const r of puLocalList()) { const c = have.get(r.id); if (!c && puKey(r.no) && hk.has(dk(r))) continue; /* نسخة مكررة: لا تُرسل للسحابة */ if (!c || (!!r.cancelled && !c.cancelled) || String(r.editedAt || '') > String(c.editedAt || '') || (r.payments || []).length > (c.payments || []).length) { await puCloudSet(r); n++; } }
            const ss = await db.collection('pharmacy_suppliers').limit(500).get(); const sh = new Map(); ss.forEach(d => sh.set(d.id, d.data() || {}));
            let sup = []; try { sup = JSON.parse(lsGet(PU_LS.sup)) || []; } catch (e) { sup = []; }
            for (const s of sup) { const c = sh.get(s.id); if (!c || c.name !== s.name || (c.phone || '') !== (s.phone || '') || !!c.closed !== !!s.closed) { await fsSet(db.collection('pharmacy_suppliers').doc(s.id), s); n++; } }   // المفقود أو المعدَّل
        } catch (e) { if (!_denied(e)) allOk = false; /* القواعد */ }
        {   // الدفتر لمن له صلاحية المشتريات، والمصروفات للمدير فقط (قواعد Firestore)
            try { if ((_isOwner || (typeof can === 'function' && can('purchases'))) && typeof lgSyncLocal === 'function') n += await lgSyncLocal(); } catch (e) { if (!_denied(e)) allOk = false; /* القواعد */ }
            try { if (!_isOwner) throw Object.assign(new Error('skip'), { code: 'permission-denied' }); if (typeof exSyncLocal === 'function') n += await exSyncLocal(); } catch (e) { if (!_denied(e)) allOk = false; /* القواعد */ }
        }
        if (allOk) lsSet('diwanNeedsPush', '0');   // لا نمسح العلامة إلا إذا نجحت كل المراحل
        lsSet('diwanPushedAt', String(Date.now()));
        try { sessionStorage.setItem('diwanSess', sessionStorage.getItem('diwanSess') || String(Date.now())); lsSet('diwanPushedOnce', sessionStorage.getItem('diwanSess')); } catch (e) { /* تجاهل */ }
    } finally { syncingLocal = false; }
    return n;
}

// ---------- تحديث المواد من سجل الوارد (للفواتير المسجّلة سابقاً) ----------
async function puBackfill() {
    await puLoad();
    const best = new Map();   // آخر سطر لكل مادة
    const now = (typeof todayLocalISO === 'function' ? todayLocalISO() : new Date().toISOString()).slice(0, 7), yearAgo = new Date(Date.now() - puWindowMonths() * 30.4375 * 864e5).toISOString().slice(0, 10);
    const exps = new Map();   // تواريخ نفاذ حديثة وغير منتهية
    puAll.filter(r => !r.cancelled && !puIsBonusOnly(r)).forEach(r => (r.items || []).forEach(l => {
        const k = l.pid, cur = best.get(k);
        if (!cur || String(r.date).localeCompare(cur.r.date) > 0 || (r.date === cur.r.date && String(r.createdTs).localeCompare(String(cur.r.createdTs)) > 0)) best.set(k, { r, l });
        if (l.expiry && l.expiry >= now && String(r.date) >= yearAgo) { if (!exps.has(k)) exps.set(k, new Set()); exps.get(k).add(l.expiry); }
    }));
    const snaps = [], plan = [];
    best.forEach(({ r, l }, pid) => {
        const p = products.find(x => x.id === pid); if (!p) return;
        const s = { qty: p.qty, loose: p.loose, costPrice: p.costPrice, expiryDates: p.expiryDates, expiryDate: p.expiryDate, lastPurchase: p.lastPurchase };
        let ch = [];
        const lp = { supplier: r.supplier, no: r.no, date: r.date, qty: l.qty, cost: l.cost, batch: l.batch || '', expiry: l.expiry || '' };
        if (JSON.stringify(p.lastPurchase || null) !== JSON.stringify(lp)) { p.lastPurchase = lp; ch.push('آخر مذخر'); }
        if (l.cost > 0 && puNum(p.costPrice) !== l.cost) { p.costPrice = l.cost; ch.push('سعر الشراء'); }
        let added = false; (exps.get(pid) || []).forEach(e => { if (puExpiryPush(p, e)) added = true; });
        if (added) ch.push('تاريخ النفاذ');
        if (ch.length) plan.push({ p, s, ch });
    });
    if (!plan.length) return Swal.fire({ icon: 'success', title: 'كل المواد محدّثة', text: 'لا يوجد ما يحتاج تحديثاً من سجل الوارد.', confirmButtonColor: '#0f1c38' });
    const res = await Swal.fire({ icon: 'question', title: 'تحديث ' + plan.length + ' مادة من سجل الوارد؟', html: '<div style="text-align:right;max-height:240px;overflow:auto;font-size:.85rem">' + plan.slice(0, 40).map(x => '• <b dir="ltr">' + escapeHtml(x.p.name) + '</b>: ' + x.ch.join('، ')).join('<br>') + (plan.length > 40 ? '<br>...' : '') + '<br><small style="color:#64748b">النفاذ: تُضاف فقط التواريخ غير المنتهية من وارد آخر ' + puWindowMonths() + ' شهراً (يمكن تغييرها من الإعدادات). الكميات لا تتغير.</small></div>', showCancelButton: true, confirmButtonText: 'تحديث', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
    if (!res.isConfirmed) { plan.forEach(x => Object.assign(x.p, x.s)); return; }
    const ok = await saveProductsDelta(plan.map(x => deltaFromSnap(x.p, x.s)));
    if (!ok) { plan.forEach(x => Object.assign(x.p, x.s)); renderAll(); return; }
    renderAll();
    Swal.fire({ icon: 'success', title: 'حُدّثت ' + plan.length + ' مادة', toast: true, position: 'bottom', showConfirmButton: false, timer: 2500 });
}

function puWindowMonths() { try { const n = parseInt(localStorage.getItem('diwanPuWindow')); return n >= 1 && n <= 60 ? n : 12; } catch (e) { return 12; } }
function savePuWindow() {
    const n = parseInt(document.getElementById('puWindowInput').value);
    if (!(n >= 1 && n <= 60)) { Swal.fire({ icon: 'warning', title: 'أدخل عدد أشهر بين 1 و 60', confirmButtonColor: '#0f1c38' }); return; }
    try { localStorage.setItem('diwanPuWindow', String(n)); } catch (e) { /* تجاهل */ }
    Swal.fire({ icon: 'success', title: 'تم الحفظ', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 });
}

// حذف مذخر: إن لم يكن له أي سجل يُحذف نهائياً، وإن كان له سجل يُغلق (يُخفى من الاقتراحات ويبقى تاريخه سليماً)
async function puDeleteSupplier(name) {
    const k = puKey(name), rec = puSuppliers.find(s => puKey(s.name) === k);
    const used = puAll.filter(r => puKey(r.supplier) === k).length + (typeof lgAll !== 'undefined' ? lgAll.filter(e => puKey(e.supplier) === k).length : 0);
    if (used) {
        const c = await Swal.fire({ icon: 'question', title: 'إغلاق المذخر «' + escapeHtml(name) + '»؟', html: 'له ' + used + ' سجل (وارد/مردود/تسديد)، لذلك لا يُحذف حتى لا يضيع تاريخه وحساباته.<br>سيُغلق: يختفي من اقتراحات الوارد الجديد ويبقى في السجلات.', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'إغلاق المذخر', cancelButtonText: 'إلغاء' });
        if (!c.isConfirmed) return;
        await puSaveSupplierRec({ ...(rec || { id: 's' + Date.now(), name, phone: '' }), closed: true });
    } else {
        const c = await Swal.fire({ icon: 'warning', title: 'حذف المذخر «' + escapeHtml(name) + '» نهائياً؟', text: 'لا توجد له أي سجلات.', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'حذف', cancelButtonText: 'إلغاء' });
        if (!c.isConfirmed) return;
        if (rec) {
            try { if (cloudReady()) await fsWrite(db.collection('pharmacy_suppliers').doc(rec.id).delete()); }
            catch (e) { Swal.fire({ icon: 'error', title: 'تعذر الحذف من السحابة', text: e.message || String(e), confirmButtonColor: '#0f1c38' }); return; }
            puSuppliers = puSuppliers.filter(x => x.id !== rec.id); lsSet(PU_LS.sup, JSON.stringify(puSuppliers));
        }
    }
    puFillSupplierList(); renderPuSuppliers();
}


// ---------- تحديد قوائم وارد للطباعة / Excel ----------
let puSelMode = false, puLogShown = []; const puSel = new Set();
function puSelRecs() { return puAll.filter(r => puSel.has(r.id)).sort((a, b) => puMonthOf(a).localeCompare(puMonthOf(b)) || puSeqCmp(a, b)); }
function puSelBarRender() {
    const bar = $b('puSelBar'); if (!bar) return;
    if (!puSelMode) { bar.innerHTML = '<button type="button" class="bill-tb-btn" onclick="puSelStart()">☑️ تحديد قوائم للطباعة أو Excel</button>'; return; }
    const recs = puSelRecs(), net = recs.reduce((s, r) => s + (r.cancelled ? 0 : puNetOf(r)), 0), none = !recs.length;
    bar.innerHTML = `<div class="psb-info"><b>${fmtNum(recs.length)}</b> قائمة محددة${recs.length ? ` · الصافي <b>${fmtNum(net)}</b> د.ع` : ''}</div>
        <div class="psb-grid"><button type="button" class="bill-tb-btn" onclick="puSelAllShown()">☑️ تحديد المعروض (${fmtNum(puLogShown.length)})</button>
        <button type="button" class="bill-tb-btn" onclick="puSelClear()" ${none ? 'disabled' : ''}>🧹 مسح التحديد</button>
        <button type="button" class="bill-tb-btn" onclick="puSelOut('csv')" ${none ? 'disabled' : ''}>⬇️ Excel</button>
        <button type="button" class="bill-tb-btn bill-tb-primary" onclick="puSelOut('print')" ${none ? 'disabled' : ''}>🖨️ طباعة</button></div>
        <button type="button" class="psb-end" onclick="puSelEnd()">✕ إنهاء التحديد</button>`;
}
function puSelStart() { puSelMode = true; renderPuLog(); }
function puSelEnd() { puSelMode = false; puSel.clear(); renderPuLog(); }
function puSelClear() { puSel.clear(); renderPuLog(); }
function puSelAllShown() { puLogShown.forEach(id => puSel.add(id)); renderPuLog(); }
function puSelToggle(id, ev) { if (ev) ev.stopPropagation(); if (puSel.has(id)) puSel.delete(id); else puSel.add(id); renderPuLog(); }
async function puSelOut(kind) {
    const recs = puSelRecs(); if (!recs.length) return;
    const r = await Swal.fire({ title: kind === 'csv' ? 'شكل جدول Excel' : 'شكل الطباعة', html: `<div class="sw-form"><div class="sw-info"><b>${fmtNum(recs.length)}</b> قائمة محددة. اختر شكل الجدول:</div></div>`, showCancelButton: true, showDenyButton: true, confirmButtonText: '📄 سطر لكل قائمة', denyButtonText: '📋 سطر لكل مادة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', denyButtonColor: '#0f766e' });
    if (!r.isConfirmed && !r.isDenied) return;
    puOutRender(kind, recs, r.isConfirmed ? 'lists' : 'items');
}
function puOutRender(kind, recs, mode, title) {
    const tbl = puSelTable(recs, mode); if (title) tbl.title = title;
    lgCsvDownload('orders-' + (title ? 'invoice' : 'selected-' + mode) + '-' + todayLocalISO() + '.csv', [[tbl.title], [], tbl.head, ...tbl.rows, tbl.foot], tbl.title);
    // زر Excel في المعاينة يُنزّل ملف xlsx بتنسيق ملف الصيدلية (من اليمين لليسار، نفس تسلسل الأعمدة والتنسيقات) بدل CSV
    if (typeof puXlsxSave === 'function' && typeof rvState !== 'undefined' && rvState) rvState.xlsx = () => puXlsxSave(recs, mode, 'Al-Diwan-Pharmacy_Purchase-' + (mode === 'lists' ? 'Orders' : 'Items') + '_' + todayLocalISO());
}
// طباعة / Excel لقائمة وارد واحدة من نافذة تفاصيلها (تفصيل المواد)
function puOneOut(id, kind) {
    const r = puAll.find(x => x.id === id); if (!r) return;
    try { Swal.close(); } catch (e) { /* تجاهل */ }
    puOutRender(kind, [r], 'items', 'قائمة وارد — ' + r.supplier + ' — ' + r.no + ' — ' + fmtDateDMY(r.date));
}
function puSelTable(recs, mode) {
    const n = v => puNum(v), f = v => (v === '' || v == null) ? '' : fmtNum(v);
    if (mode === 'lists') {
        let tot = 0, ret = 0, net = 0, paid = 0, rem = 0;
        const rows = recs.map((r, i) => {
            const t = puTotalOf(r), nt = puNetOf(r), rt = t - nt, pd = n(r.paid), rm = puRemaining(r);
            if (!r.cancelled) { tot += t; ret += rt; net += nt; paid += pd; rem += rm; }
            return [r.seq || i + 1, r.supplier, r.no, fmtDateDMY(r.date), (r.items || []).length, f(t), f(rt), f(nt), f(pd), f(rm), (r.cancelled ? 'ملغى' : '') + (r.stmt ? (r.cancelled ? ' · ' : '') + 'كشف ✓' : '')];
        });
        return { title: 'قوائم الوارد المحددة', head: ['ت', 'المذخر', 'رقم القائمة', 'التاريخ', 'المواد', 'المبلغ', 'المردود', 'الصافي', 'المدفوع', 'المتبقي', 'ملاحظة'], rows, foot: ['', 'المجموع', '', '', '', f(tot), f(ret), f(net), f(paid), f(rem), ''], numFrom: 4 };
    }
    let all = 0, k = 0; const rows = [];
    recs.forEach(r => (r.items || []).forEach(it => { const t = n(it.qty) * n(it.cost); k++; if (!r.cancelled) all += t; rows.push([k, r.supplier, r.no, fmtDateDMY(r.date), it.name, f(n(it.qty)), it.bonus ? f(n(it.bonus)) : '', f(n(it.cost)), f(t), it.expiry || '', it.batch || '']); }));
    return { title: 'تفصيل مواد قوائم الوارد المحددة', head: ['ت', 'المذخر', 'رقم القائمة', 'التاريخ', 'المادة', 'العدد', 'بونص', 'السعر', 'المجموع', 'الانتهاء', 'الدفعة'], rows, foot: ['', 'المجموع', '', '', '', '', '', '', f(all), '', ''], numFrom: 5 };
}


// ---------- تحديث المخزن من قائمة وارد موجودة (اختيار المواد) ----------
// وسم السطر غير المحدَّث: مشمول بالجرد / مؤجَّل (التأسيس) / لم يُحدَّث (يُستنتج للأسطر القديمة من حالة المادة)
function puLineTag(l) {
    if (l.covered) return 'مشمول بالجرد';
    const p = products.find(x => x.id === l.pid);
    if (l.expOnly) return 'الكمية مؤجَّلة — الانتهاء مضاف';
    return l.setupSkip || (p && setupSkip(p)) ? 'مؤجَّل — التأسيس' : 'لم يُحدَّث';
}
// بعد جرد مادة: أسطر الوارد غير المحدَّثة لها تُعلَّم «مشمولة بالجرد» (كميتها داخل رقم الجرد) فلا تُضاف مرة ثانية
async function puCoverLines(pids) {
    try {
        const S = new Set((pids || []).map(String)); if (!S.size) return;
        for (const r of (puAll || [])) {
            if (r.cancelled) continue; let ch = false;
            (r.items || []).forEach(l => { if (l.applied === false && !l.covered && S.has(String(l.pid))) { l.covered = true; ch = true; } });
            if (ch) await puSaveRecord(r);
        }
        if ($b('puLogList')) renderPuLog();
    } catch (e) { /* تجاهل */ }
}
async function puApplyDialog(id) {
    const r = puAll.find(x => x.id === id); if (!r) return;
    const items = r.items || [];
    const rows = items.map((l, i) => {
        const p = products.find(x => x.id === l.pid), un = l.applied === false;
        return `<label class="pu-chk pa-row"><input type="checkbox" class="paCk" data-i="${i}" ${un && p && !l.setupSkip && !l.covered ? 'checked' : ''} ${p && !l.covered && un ? '' : 'disabled'}><span dir="ltr"><b>${escapeHtml(l.name)}</b> — ${fmtNum(puNum(l.qty))}${l.bonus ? ' + ' + fmtNum(puNum(l.bonus)) + ' بونص' : ''}</span>${p ? (un ? '<em class="tg warn">' + puLineTag(l) + '</em>' : '<em class="tg">محدَّث</em>') : '<em class="tg bad">المادة محذوفة</em>'}</label>`;
    }).join('');
    const res = await Swal.fire({ title: 'تحديث المخزن من هذه القائمة', showCancelButton: true, confirmButtonText: '📦 حدّث المخزن', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', width: 'min(94vw, 520px)', customClass: { popup: 'dw-pop' },
        html: `<div class="sw-form"><div class="sw-info">${escapeHtml(r.supplier)} — <span dir="ltr">${escapeHtml(r.no)}</span><br><small>اختر المواد التي تريد إضافة كمياتها إلى المخزن. أما المعلَّمة «محدَّث» فلا تحدّثها مرة أخرى حتى لا تتكرر الكمية.</small></div><div class="pa-list">${rows}</div></div>`,
        preConfirm: () => { const sel = [...document.querySelectorAll('.paCk:checked')].map(c => parseInt(c.dataset.i)); if (!sel.length) { Swal.showValidationMessage('اختر مادة واحدة على الأقل'); return false; } return sel; } });
    if (!res.isConfirmed || !res.value) return;
    await puApplyLines(r, res.value);
}
async function puApplyLines(r, idxs) {
    if (!writesAllowed()) return;
    const snaps = new Map(), done = [];
    idxs.forEach(i => {
        const l = (r.items || [])[i]; if (!l) return;
        if (l.applied !== false || l.covered) return;   // السطر محدَّث أصلاً أو مشمول بالجرد: لا تُضاف كميته مرة ثانية
        const p = products.find(x => x.id === l.pid); if (!p) return;
        if (!snaps.has(p.id)) snaps.set(p.id, { p, qty: p.qty, loose: p.loose, costPrice: p.costPrice, expiryDates: p.expiryDates, expiryDate: p.expiryDate, lastPurchase: p.lastPurchase, line: l, badd: (p._badd || []).slice(), b: btSnapOf(p) });
        const before = parseInt(p.qty) || 0, n = (parseInt(l.qty) || 0) + (parseInt(l.bonus) || 0), cost = puNum(l.cost);
        l.prevQty = before; l.prevCost = p.costPrice || 0;
        p.qty = before + n;
        puBatchHint(p, { ...l, applied: true }, null);
        if (cost > 0) p.costPrice = cost;
        if (l.expiry && (puExpiryPush(p, l.expiry) || (l.expOnly && l.expAdded))) l.expAdded = true;
        if (l.xb && l.xb.length) { const w = [...new Set(l.xb.map(b => b.expiry).filter(Boolean))], ox = (l.expOnly && l.expAddedX) || []; l.expAddedX = w.filter(e => puExpiryPush(p, e) || ox.includes(e)); }
        const lp = p.lastPurchase;
        if (!lp || String(r.date) >= String(lp.date || '')) p.lastPurchase = { supplier: r.supplier, no: r.no, date: r.date, qty: parseInt(l.qty) || 0, cost, batch: l.batch || '', expiry: l.expiry || '' };
        done.push({ p, l, before, n });
    });
    if (!done.length) return;
    const ok = await saveProductsDelta([...snaps.values()].map(s => deltaFromSnap(s.p, s)), { key: 'puapply:' + r.id + ':' + done.map(d => (r.items || []).indexOf(d.l)).sort((x, y) => x - y).join(','), kind: 'puapply', inv: r.id, no: r.no });   // نفس القائمة والمواد من جهازين: تُطبَّق مرة واحدة
    if (!ok) { snaps.forEach(s => { s.p.qty = s.qty; s.p.costPrice = s.costPrice; s.p.expiryDates = s.expiryDates; s.p.expiryDate = s.expiryDate; s.p.lastPurchase = s.lastPurchase; s.p._badd = s.badd; btBack(s.p, s.b); }); return; }
    done.forEach(d => { d.l.applied = true; delete d.l.expOnly; logAction('qty', d.p, [{ f: 'الكمية (تحديث المخزن من وارد ' + r.no + ' - ' + r.supplier + ')', from: String(d.before), to: String(d.before + d.n) }]); });
    await puSaveRecord(r);
    try { renderAll(); } catch (e) { /* تجاهل */ }
    if ($b('puLogList')) renderPuLog();
    Swal.fire({ icon: 'success', title: 'تم تحديث المخزن (' + done.length + ' مادة)', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    puOpen(r.id);
}

// ---------- نموذج تعديل المادة: عرض آخر سعر شراء من الوارد (للتسعير على أساسه) ----------
(function () {
    const orig = window.openFormModal; if (typeof orig !== 'function') return;
    window.openFormModal = function (id) {
        const r = orig.apply(this, arguments);
        try { puCostHint(id); } catch (e) { /* تجاهل */ }
        return r;
    };
})();
function puCostHint(id) {
    const old = document.getElementById('fCostHint'); if (old) old.remove();
    const inp = document.getElementById('fCost'); if (!inp || !id) return;
    const p = products.find(x => x.id === id); if (!p) return;
    const src = (puAll && puAll.length) ? puAll : puLocalList(), out = [];
    src.filter(r => r && !r.cancelled).forEach(r => (r.items || []).forEach(l => { if ((l.pid === id || (!l.pid && puKey(l.name) === puKey(p.name))) && puNum(l.cost) > 0 && puNum(l.qty) > 0) out.push({ r, l }); }));
    out.sort((a, b) => String(b.r.date).localeCompare(String(a.r.date)));
    const x = out[0];
    const d = document.createElement('div'); d.id = 'fCostHint'; d.style.cssText = 'margin-top:6px;font-size:.8rem;font-weight:700;color:#065f46;background:#ecfdf5;border-radius:10px;padding:8px 10px;display:flex;align-items:center;gap:8px;flex-wrap:wrap';
    if (x) d.innerHTML = `<span>📥 آخر سعر شراء بالوارد: <b>${fmtNum(x.l.cost)}</b> (${escapeHtml(x.r.supplier)} — ${escapeHtml(fmtDateDMY(x.r.date))})</span>` + (puNum(inp.value) === puNum(x.l.cost) ? '' : `<button type="button" class="bill-tb-btn" onclick="document.getElementById('fCost').value='${x.l.cost}';document.getElementById('fCost').dispatchEvent(new Event('input'));this.parentNode.remove()">استخدمه</button>`);
    else d.innerHTML = '<span style="color:#64748b">لا يوجد سعر شراء مسجّل لهذه المادة بالوارد.</span>';
    inp.insertAdjacentElement('afterend', d);
}

// ---- إضافة تواريخ الانتهاء من أسطر الوارد المؤجَّلة (التأسيس) لمرة واحدة، بعد مراجعتك ----
async function puExpBackfill() {
    const cur = todayLocalISO().slice(0, 7), plan = [];
    puAll.filter(r => r && !r.cancelled).forEach(r => (r.items || []).forEach(l => {
        if (l.applied !== false || l.expOnly) return;
        const p = products.find(x => x.id === l.pid); if (!p) return;
        const dates = [...new Set([l.expiry, ...((l.xb || []).map(b => b.expiry))].filter(e => e && e >= cur))].filter(e => !getProductExpiryDates(p).includes(e));
        if (dates.length) plan.push({ r, l, p, dates });
    }));
    if (!plan.length) { Swal.fire({ icon: 'info', title: 'لا توجد تواريخ انتهاء مؤجَّلة', text: 'كل تواريخ الفواتير المؤجَّلة (غير المنتهية) مضافة للمواد.', confirmButtonColor: '#0f1c38' }); return; }
    const list = plan.slice(0, 60).map(x => `<div style="text-align:right;font-size:.82rem;padding:4px 0;border-bottom:1px solid #eee"><b dir="ltr">${escapeHtml(x.p.name)}</b> — <span dir="ltr">${x.dates.map(escapeHtml).join(' ، ')}</span></div>`).join('') + (plan.length > 60 ? `<small>… و${fmtNum(plan.length - 60)} أخرى</small>` : '');
    const ok = (await Swal.fire({ icon: 'question', title: 'إضافة ' + fmtNum(plan.length) + ' تاريخ انتهاء؟', html: `<div style="max-height:260px;overflow:auto">${list}</div><small style="display:block;margin-top:8px">لا تتغير أي كمية. تُتجاهل التواريخ المنتهية.</small>`, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'إضافة', cancelButtonText: 'إلغاء' })).isConfirmed;
    if (!ok || !writesAllowed()) return;
    const snaps = new Map(), recs = new Set();
    plan.forEach(x => {
        const p = x.p; if (!snaps.has(p.id)) snaps.set(p.id, { p, qty: p.qty, loose: p.loose, costPrice: p.costPrice, expiryDates: getProductExpiryDates(p).slice(), expiryDate: p.expiryDate, lastPurchase: p.lastPurchase });
        const added = x.dates.filter(e => puExpiryPush(p, e));
        if (x.l.expiry && added.includes(x.l.expiry)) x.l.expAdded = true;
        const ax = added.filter(e => e !== x.l.expiry); if (ax.length) x.l.expAddedX = ax;
        if (added.length) { x.l.expOnly = true; recs.add(x.r); }
    });
    if (!(await saveProductsDelta([...snaps.values()].map(s => deltaFromSnap(s.p, s))))) { snaps.forEach(s => { s.p.expiryDates = s.expiryDates; s.p.expiryDate = s.expiryDate; }); return; }
    for (const r of recs) await puSaveRecord(r);
    plan.forEach(x => { try { logAction('edit', x.p, [{ f: 'تاريخ النفاذ (من وارد مؤجَّل)', from: '', to: x.dates.join(' ، ') }]); } catch (e) { /* تجاهل */ } });
    try { renderAll(); } catch (e) { /* تجاهل */ }
    Swal.fire({ icon: 'success', title: 'أُضيفت تواريخ الانتهاء', toast: true, position: 'bottom', showConfirmButton: false, timer: 2400 });
}

// ارتفاع الشريط العلوي (العنوان + التبويبات) ليلتصق شريط البحث والباركود تحته أثناء تمرير الصفحة
function puStkSet() { try { const v = document.getElementById('purchView'), t = document.getElementById('puTabs'), h = v && v.querySelector('.bill-top'); if (v && t && h && h.offsetHeight) v.style.setProperty('--pu-stk', (h.offsetHeight - 1 + t.offsetHeight) + 'px'); } catch (e) { /* تجاهل */ } }
window.addEventListener('resize', puStkSet);

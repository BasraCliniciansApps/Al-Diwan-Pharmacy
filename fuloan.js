// الأمانات (المواد المأخوذة): عمليات متعددة على السجل الواحد: إرجاع، تسوية بمبلغ، تسوية بمواد (فاتورة وارد)، وكلها قابلة للتجزئة.
// السجل يحمل events: [{id, kind:'return'|'cash'|'items', at, qty, loose, amount, puId, puNo, note, by}] والمتبقي = الأصل − مجموع العمليات.
const FU_EVN = { return: 'إرجاع', cash: 'تسوية بمبلغ', items: 'تسوية بمواد' };
const fuEvents = r => (r && Array.isArray(r.events)) ? r.events : [];
const fuAmountOnly = r => !!r && fuInt(r.qty) === 0 && fuInt(r.loose) === 0;
function fuRem(r) {
    const ev = fuEvents(r);
    return { qty: Math.max(0, fuInt(r.qty) - ev.reduce((s, e) => s + fuInt(e.qty), 0)), loose: Math.max(0, fuInt(r.loose) - ev.reduce((s, e) => s + fuInt(e.loose), 0)) };
}
const fuRemTxt = r => { const m = fuRem(r); return [m.qty ? fmtNum(m.qty) + ' علبة' : '', m.loose ? fmtNum(m.loose) + ' جزء' : ''].filter(Boolean).join(' + ') || '—'; };
const fuEvQty = e => [fuInt(e.qty) ? fmtNum(fuInt(e.qty)) + ' علبة' : '', fuInt(e.loose) ? fmtNum(fuInt(e.loose)) + ' جزء' : ''].filter(Boolean).join(' + ');
function fuEventsHtml(r) {
    const ev = fuEvents(r); if (!ev.length) return '';
    return `<div class="fu-dr fu-evh"><span>العمليات المسجلة</span><b>${fmtNum(ev.length)}</b></div>` + ev.map(e => `<div class="fu-dr fu-ev"><span>${fuEsc(FU_EVN[e.kind] || '')} • ${fuEsc(fmtDateDMY(e.at))}</span><b>${fuEsc([fuEvQty(e), fuNum(e.amount) > 0 ? fmtNum(fuNum(e.amount)) + ' د.ع' : '', e.puNo ? 'فاتورة ' + e.puNo : ''].filter(Boolean).join(' • ') || '—')}</b></div>`).join('');
}
// تعديل المخزن بكميات محددة (مفتاح ثابت لكل عملية: التكرار أو إعادة المحاولة لا يخصم ولا يضيف مرتين)
async function fuStockQty(rec, q0, l0, sign, suf) {
    const p = products.find(x => x.id === rec.pid); if (!p) return true;
    if (!writesAllowed()) return false;
    const q = fuInt(q0) * sign, l = fuInt(l0) * sign; if (!q && !l) return true;
    const from = { qty: p.qty, loose: p.loose }; p.qty = fuInt(p.qty) + q; p.loose = fuInt(p.loose) + l;
    const op = { key: 'fu:' + rec.id + ':' + suf, kind: sign < 0 ? 'loan' : 'loan-return', inv: rec.id, no: rec.person || '' };
    const ok = await saveProductsDelta([{ p, dq: q, dl: l }], op);
    if (!ok) { p.qty = from.qty; p.loose = from.loose; return false; }
    if (op.already) { try { renderAll(); } catch (e) { /* تجاهل */ } return true; }
    try { logAction('qty', p, [{ f: (sign < 0 ? 'مادة مأخوذة للتبديل (تراجع): ' : 'إعادة مادة مأخوذة: ') + (rec.person || ''), from: String(fuInt(from.qty)), to: String(fuInt(p.qty)) }]); } catch (e) { /* تجاهل */ }
    return true;
}
const fuEvId = () => 'e' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
// إغلاق السجل إن لم يبق متبقٍّ
function fuLoanFinish(rec) {
    const ev = fuEvents(rec), m = fuRem(rec), done = fuAmountOnly(rec) ? ev.length > 0 : (m.qty === 0 && m.loose === 0);
    if (done) {
        rec.status = ev.every(e => e.kind === 'return') ? 'returned' : 'settled'; rec.doneAt = todayLocalISO();
        rec.settle = ev.filter(e => e.kind !== 'return').map(e => e.kind === 'cash' ? 'مبلغ ' + fmtNum(fuNum(e.amount)) + ' د.ع' : 'مواد' + (e.puNo ? ' (فاتورة ' + e.puNo + ')' : '')).join(' + ');
    } else { rec.status = 'open'; delete rec.doneAt; delete rec.settle; }
    return rec;
}
async function fuLoanSave(rec) {
    const h = Prog.start('حفظ المتابعة', { text: 'جارٍ الحفظ...' }), ok = await fuPut(rec);
    ok ? h.ok('تم الحفظ') : h.fail('حُفظت على هذا الجهاز فقط', 'أضف قاعدة pharmacy_followups إلى قواعد Firestore.');
    if (fuOpenFlag && fuScr === 'list') fuListRender(); fuBadge();
}
// ---------- نافذة الإرجاع/التسوية ----------
let fuEvKind = 'cash', fuEvBusy = false;
function fuLnQty(f, v) { if (typeof pu !== 'undefined' && pu && pu.fuLoan) { pu.fuLoan[f] = Math.max(0, parseInt(v) || 0); lsSet(PU_LS.draft, JSON.stringify(pu)); } }
function fuEvSet(k) {
    fuEvKind = k; document.querySelectorAll('.fu-evk button').forEach(b => b.classList.toggle('on', b.dataset.k === k));
    const w = document.getElementById('fuEvAmW'); if (w) w.hidden = k !== 'cash';
}
function fuEvAmCalc() {   // المبلغ يتبع عدد العلب المسوّاة ما لم تعدّله يدوياً
    const a = document.getElementById('fuEvAm'), q = document.getElementById('fuEvQ'); if (!a || !q || a.dataset.man === '1') return;
    const per = parseFloat(a.dataset.pu) || 0; if (per > 0) a.value = Math.round(per * (parseInt(q.value) || 0));
}
function fuLoanDlg(id, mode) {   // mode: 'return' | 'settle'
    const r = fuAll.find(x => x.id === id); if (!r || r.type !== 'loan' || fuEvBusy) return;
    if (mode === 'settle') return fuSettleOpen(r, 'cash').catch(e => Swal.fire({ icon: 'error', title: 'تعذّر فتح نافذة التسوية', text: String((e && e.message) || e).slice(0, 160), confirmButtonText: 'حسناً' }));
    const m = fuRem(r), p = r.pid ? products.find(x => x.id === r.pid) : null, noRetail = p && !hasRetail(p), amtOnly = fuAmountOnly(r), isRet = mode === 'return';
    const perUnit = fuNum(r.amount) > 0 && fuInt(r.qty) > 0 && !fuInt(r.loose) ? fuNum(r.amount) / fuInt(r.qty) : 0;   // المبلغ المتفق عليه موزّع على العلب
    const defAm = perUnit > 0 ? Math.round(perUnit * m.qty) : (fuNum(r.amount) > 0 ? fuNum(r.amount) : '');
    fuEvKind = 'cash';
    const html = `<div class="fu-det fu-evd" dir="rtl">
        ${isRet ? '' : `<div class="cu-seg fu-evk"><button type="button" class="on" data-k="cash" onclick="fuEvSet('cash')">مبلغ</button><button type="button" data-k="items" onclick="fuEvItems('${fuEsc(id)}')">مواد</button></div>`}
        ${amtOnly ? '' : `<div class="fu-two"><label class="fu-l">العلب (المتبقي ${fmtNum(m.qty)})<input id="fuEvQ" class="fu-in" type="number" inputmode="numeric" min="0" max="${m.qty}" value="${m.qty}" oninput="fuEvAmCalc()"></label>
        <label class="fu-l">الأجزاء (المتبقي ${fmtNum(m.loose)})<input id="fuEvL" class="fu-in" type="number" inputmode="numeric" min="0" max="${m.loose}" value="${m.loose}" ${noRetail || !m.loose ? 'disabled' : ''}></label></div>`}
        ${isRet ? '' : `<label class="fu-l" id="fuEvAmW">المبلغ المستلم (د.ع)<input id="fuEvAm" class="fu-in" type="number" inputmode="decimal" min="0" value="${fuEsc(defAm)}" data-pu="${perUnit}" oninput="this.dataset.man='1'"></label>`}
        <label class="fu-l">ملاحظة (اختياري)<input id="fuEvNote" class="fu-in"></label></div>`;
    Swal.fire({
        title: isRet ? 'إرجاع المادة' : 'تسوية الأمانة', html, showCancelButton: true, confirmButtonText: isRet ? 'تأكيد الإرجاع' : 'تسجيل التسوية', cancelButtonText: 'إلغاء',
        preConfirm: () => {
            const q = amtOnly ? 0 : fuInt((document.getElementById('fuEvQ') || {}).value), l = amtOnly ? 0 : fuInt((document.getElementById('fuEvL') || {}).value), am = fuNum((document.getElementById('fuEvAm') || {}).value), note = String((document.getElementById('fuEvNote') || {}).value || '').trim();
            if (q < 0 || l < 0 || q > m.qty || l > m.loose) { Swal.showValidationMessage('الكمية أكبر من المتبقي'); return false; }
            if (!amtOnly && !(q > 0 || l > 0)) { Swal.showValidationMessage('أدخل عدد العلب أو الأجزاء'); return false; }
            if (!isRet && fuEvKind === 'cash' && !(am > 0)) { Swal.showValidationMessage('أدخل المبلغ المستلم'); return false; }
            return { kind: isRet ? 'return' : fuEvKind, qty: q, loose: l, amount: !isRet && fuEvKind === 'cash' ? am : 0, note };
        }
    }).then(res => { if (res.isConfirmed && res.value) fuLoanDo(id, res.value).catch(e => Swal.fire({ icon: 'error', title: 'تعذّر تنفيذ العملية', text: String((e && e.message) || e).slice(0, 160), confirmButtonText: 'حسناً' })); });
}
async function fuLoanDo(id, v) {
    if (fuEvBusy) return; fuEvBusy = true;
    try {
        const r = fuAll.find(x => x.id === id); if (!r) return;
        if (v.kind === 'items') { fuEvBusy = false; try { await fuLoanItems(r, v); } catch (e) { Swal.fire({ icon: 'error', title: 'تعذّر فتح شاشة الوارد', text: String((e && e.message) || e).slice(0, 160), confirmButtonText: 'حسناً' }); } return; }
        const ev = { id: fuEvId(), kind: v.kind, at: todayLocalISO(), qty: v.qty, loose: v.loose, amount: v.amount || 0, note: v.note || '', by: (typeof userName !== 'undefined' && userName) || 'المدير' };
        if (v.kind === 'return' && r.stockOut && !(await fuStockQty(r, v.qty, v.loose, +1, 'ev:' + ev.id))) return;
        await fuLoanSave(fuLoanFinish({ ...r, events: fuEvents(r).concat([ev]) }));
    } finally { fuEvBusy = false; }
}
// التسوية بمواد: نافذة إدخال مواد مثل الوارد تماماً (بحث/باركود/عدد/انتهاء/سعر/تسعير/تجزئة) تُبنى بنقل لوحة «وارد جديد» نفسها إلى نافذة فوق شاشة المتابعات، فيُحفظ بنفس مسار الوارد ويدخل المخزن بالطريقة ذاتها
let fuLnPrev = null, fuLnOrigSave = null, fuLnLoan = null;
function fuLnVisible() { return !!document.getElementById('fuLnOv'); }
async function fuLoanItems(r, v) { return fuSettleOpen(r, 'items', v); }
// نافذة التسوية: تبويبان ثابتان (مبلغ | مواد) داخل نافذة واحدة؛ تبويب «مواد» يحمل لوحة إدخال الوارد نفسها
async function fuSettleOpen(r, tab, v0) {
    if (fuLnVisible()) return;
    const pane = document.getElementById('puPane-new'); if (!pane) throw new Error('شاشة الوارد غير متاحة');
    const m = fuRem(r), amt = fuAmountOnly(r), v = v0 || { qty: amt ? 0 : m.qty, loose: amt ? 0 : m.loose, note: '' };
    fuLnPrev = (typeof pu !== 'undefined' && pu) ? pu : null; fuLnLoan = r.id;   // مسودة الوارد الحالية تُحفظ وتُستعاد بعد الإغلاق
    const sup = String(r.company || r.rep || r.person || '').trim();
    pu = emptyPurchase(); pu.supplier = sup || 'تسوية أمانة'; pu.cash = true; pu.no = 'AMN-' + todayLocalISO().replace(/-/g, '') + '-' + String(Date.now()).slice(-4);
    pu.notes = 'تسوية أمانة — ' + (r.person || '') + (r.item ? ' — ' + r.item : '');
    pu.fuLoan = { id: r.id, qty: fuInt(v.qty), loose: fuInt(v.loose), note: '' };
    const p = r.pid ? products.find(x => x.id === r.pid) : null, noRetail = p && !hasRetail(p);
    const perUnit = fuNum(r.amount) > 0 && fuInt(r.qty) > 0 && !fuInt(r.loose) ? fuNum(r.amount) / fuInt(r.qty) : 0;
    const defAm = perUnit > 0 ? Math.round(perUnit * fuInt(v.qty)) : (fuNum(r.amount) > 0 ? fuNum(r.amount) : '');
    // نفس مظهر نوافذ التطبيق المنبثقة الكاملة (dw-page): شريط عنوان، زر إغلاق، محتوى، شريط أزرار سفلي
    const ov = document.createElement('div'); ov.id = 'fuLnOv'; ov.className = 'swal2-container swal2-center swal2-backdrop-show dw-cont-page no-print'; ov.setAttribute('dir', 'rtl'); ov.style.display = 'grid';   // يُعرَّف كطبقة فعّالة ليغلقها زر الرجوع بدل الخروج من التطبيق
    ov.innerHTML = `<div class="swal2-popup swal2-modal swal2-show dw-pop dw-page" role="dialog"><button type="button" class="swal2-close dw-page-x" aria-label="إغلاق" onclick="fuLnClose()">×</button>
        <h2 class="swal2-title dw-title">تسوية الأمانة — ${fuEsc((r.person || '') + (r.item ? ' • ' + r.item : ''))}</h2>
        <div class="swal2-html-container dw-text" id="fuLnBody">
        <div class="cu-seg fu-evk"><button type="button" data-k="cash" onclick="fuLnTab('cash')">مبلغ</button><button type="button" data-k="items" onclick="fuLnTab('items')">مواد</button></div>
        ${amt ? '' : `<div class="fu-two fu-ln-q"><label class="fu-l">العلب المسوّاة (المتبقي ${fmtNum(m.qty)})<input id="fuEvQ" class="fu-in" type="number" inputmode="numeric" min="0" max="${m.qty}" value="${fuInt(v.qty)}" oninput="fuLnQty('qty', this.value); fuEvAmCalc()"></label>
        <label class="fu-l">الأجزاء المسوّاة (المتبقي ${fmtNum(m.loose)})<input id="fuEvL" class="fu-in" type="number" inputmode="numeric" min="0" max="${m.loose}" value="${fuInt(v.loose)}" oninput="fuLnQty('loose', this.value)" ${noRetail || !m.loose ? 'disabled' : ''}></label></div>`}
        <div class="fu-ln-pn" id="fuLnCash"><label class="fu-l">المبلغ المستلم (د.ع)<input id="fuEvAm" class="fu-in" type="number" inputmode="decimal" min="0" value="${fuEsc(defAm)}" data-pu="${perUnit}" oninput="this.dataset.man='1'"></label>
        <label class="fu-l">ملاحظة (اختياري)<input id="fuEvNote" class="fu-in"></label></div>
        <div class="fu-ln-pn" id="fuLnItems" hidden></div></div>
        <div class="swal2-actions dw-actions" id="fuLnAct"><button type="button" class="swal2-confirm swal2-styled dw-btn dw-btn-main" onclick="fuLnCashSave()">تسجيل التسوية</button><button type="button" class="swal2-cancel swal2-styled dw-btn dw-btn-ghost" onclick="fuLnClose()">إلغاء</button></div></div>`;
    document.body.appendChild(ov);
    document.getElementById('fuLnItems').appendChild(pane); pane.classList.add('active');
    document.body.classList.add('pu-loan', 'ov-open'); document.documentElement.classList.add('lk');
    fuLnOrigSave = window.puSave;
    window.puSave = async function () { const was = pu && pu.fuLoan; const q = was && fuLnQtyBad(); if (q) { Swal.fire({ icon: 'warning', title: q, confirmButtonText: 'حسناً' }); return; } await fuLnOrigSave.apply(this, arguments); if (was && (!pu || !pu.fuLoan)) fuLnClose(true); };
    puInitNew(); fuLnTab(tab || 'cash');
}
function fuLnQtyBad() {   // التحقق من الكمية المسوّاة قبل حفظ وارد المواد
    const r = fuAll.find(x => x.id === fuLnLoan); if (!r || !pu || !pu.fuLoan) return '';
    const m = fuRem(r), q = fuInt(pu.fuLoan.qty), l = fuInt(pu.fuLoan.loose);
    if (q > m.qty || l > m.loose) return 'الكمية المسوّاة أكبر من المتبقي';
    if (!fuAmountOnly(r) && !(q > 0 || l > 0)) return 'أدخل عدد العلب أو الأجزاء المسوّاة';
    return '';
}
function fuLnTab(k) {
    document.querySelectorAll('#fuLnOv .fu-evk button').forEach(b => b.classList.toggle('on', b.dataset.k === k));
    const c = document.getElementById('fuLnCash'), i = document.getElementById('fuLnItems'); if (c) c.hidden = k !== 'cash'; if (i) i.hidden = k !== 'items'; const ac = document.getElementById('fuLnAct'); if (ac) ac.hidden = k !== 'cash';
}
async function fuLnCashSave() {
    const r = fuAll.find(x => x.id === fuLnLoan); if (!r || fuEvBusy) return;
    const bad = fuLnQtyBad(); if (bad) { Swal.fire({ icon: 'warning', title: bad, confirmButtonText: 'حسناً' }); return; }
    const am = fuNum((document.getElementById('fuEvAm') || {}).value), note = String((document.getElementById('fuEvNote') || {}).value || '').trim();
    if (!(am > 0)) { Swal.fire({ icon: 'warning', title: 'أدخل المبلغ المستلم', confirmButtonText: 'حسناً' }); return; }
    const q = fuInt(pu.fuLoan.qty), l = fuInt(pu.fuLoan.loose);
    await fuLnClose(true); await fuLoanDo(r.id, { kind: 'cash', qty: q, loose: l, amount: am, note });
}
async function fuLnClose(saved) {
    if (!fuLnVisible()) return;
    if (!saved && pu && pu.items && pu.items.length && !(await askSure('إلغاء التسوية بمواد؟', 'ستضيع المواد المدخلة ولن تُسجَّل التسوية.', 'نعم، إلغاء'))) return;
    const pane = document.getElementById('puPane-new'), host = document.querySelector('#purchView .bill-scroll');
    if (pane && host) { host.insertBefore(pane, host.firstChild); pane.classList.add('active'); }
    if (fuLnOrigSave) window.puSave = fuLnOrigSave; fuLnOrigSave = null;
    const ov = document.getElementById('fuLnOv'); if (ov) ov.remove();
    document.body.classList.remove('pu-loan'); if (!fuOpenFlag) { document.body.classList.remove('ov-open'); document.documentElement.classList.remove('lk'); }
    if (!saved) { pu = fuLnPrev || emptyPurchase(); lsSet(PU_LS.draft, JSON.stringify(pu)); }
    else if (fuLnPrev && fuLnPrev.items && fuLnPrev.items.length) { pu = fuLnPrev; lsSet(PU_LS.draft, JSON.stringify(pu)); }
    fuLnPrev = null; try { puInitNew(); } catch (e) { /* تجاهل */ }
    if (fuOpenFlag) { try { fuScr = 'list'; fuListRender(); } catch (e) { /* تجاهل */ } }
}
async function fuLoanFromPurchase(rec) {   // بعد حفظ وارد التسوية
    const c = rec && rec.fuLoan; if (!c) return;
    const r = fuAll.find(x => x.id === c.id && x.type === 'loan'); if (!r) return;
    if (fuEvents(r).some(e => e.puId === rec.id)) return;
    let am = 0; try { am = typeof puNetOf === 'function' ? puNetOf(rec) : 0; } catch (e) { am = 0; }
    const ev = { id: fuEvId(), kind: 'items', at: todayLocalISO(), qty: Math.min(fuInt(c.qty), fuRem(r).qty), loose: Math.min(fuInt(c.loose), fuRem(r).loose), amount: am > 0 ? am : 0, puId: rec.id, puNo: rec.no || '', note: c.note || '', by: (typeof userName !== 'undefined' && userName) || 'المدير' };
    await fuLoanSave(fuLoanFinish({ ...r, events: fuEvents(r).concat([ev]) }));
    Swal.fire({ icon: 'success', title: 'سُجّلت تسوية الأمانة', toast: true, position: 'bottom', showConfirmButton: false, timer: 2400 });
}
// التراجع عن آخر عملية (إرجاع: تُخصم الكمية ثانية؛ مبلغ: يُحذف؛ مواد: لا تُلغى من هنا)
async function fuLoanUndo(id) {
    const r = fuAll.find(x => x.id === id); if (!r) return; const ev = fuEvents(r), e = ev[ev.length - 1]; if (!e) return;
    if (e.kind === 'items') { Swal.fire({ icon: 'info', title: 'لا يمكن التراجع من هنا', text: 'هذه التسوية أدخلت مواد للمخزن بالفاتورة ' + (e.puNo || '') + '. احذف الفاتورة من سجل الوارد أولاً (فتُصحَّح الكميات)، ثم احذف هذا السجل أو أنشئ غيره.', confirmButtonText: 'حسناً' }); return; }
    const x = await Swal.fire({ icon: 'warning', title: 'التراجع عن آخر عملية؟', html: fuEsc(FU_EVN[e.kind]) + (fuEvQty(e) ? ' • ' + fuEsc(fuEvQty(e)) : '') + (fuNum(e.amount) > 0 ? ' • ' + fmtNum(fuNum(e.amount)) + ' د.ع' : '') + (e.kind === 'return' && r.stockOut ? '<br>ستُخصم الكمية من المخزن مرة أخرى.' : ''), showCancelButton: true, confirmButtonText: 'نعم، تراجع', cancelButtonText: 'إلغاء', reverseButtons: true });
    if (!x.isConfirmed) return;
    if (e.kind === 'return' && r.stockOut && !(await fuStockQty(r, e.qty, e.loose, -1, 'evu:' + e.id))) return;
    await fuLoanSave(fuLoanFinish({ ...r, events: ev.slice(0, -1) }));
}

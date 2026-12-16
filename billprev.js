/* =====================================================
   تبويب «معاينة الفاتورة»: عرض وطباعة فقط (التعديل من زر «تعديل» في بطاقة الفاتورة).
   مفتاح «فاتورة A4 | فاتورة حرارية»؛ A4: طباعة عادية + PDF، والحرارية: بلوتوث + USB + PDF.
   ومسح باركود رقم الفاتورة لفتحها مباشرة هنا.
   ===================================================== */
const PREV = { mode: 'th', w: 576, images: null };   // w: عرض الورق (576 = 80 ملم تلقائياً عند كل فتح للمعاينة)   // الافتراضي: الإيصال الحراري
let _prevSeq = 0;
const prevIc = n => (window.AppIcons ? AppIcons.svg(n) : '');
function prevW() { return PREV.w === 384 ? 384 : 576; }
function prevSetW(w) { PREV.w = w === 384 ? 384 : 576; pvPut({ pw: w }); try { if (window.NAT && NAT.setCfg) NAT.setCfg({ paper: w === 576 ? 80 : 58 }); } catch (e) { /* تجاهل */ } }
function prevOpenMode(m) { PREV.w = 576; PREV.mode = m === 'th' ? 'th' : 'a4'; billTab('prev'); }
function prevMode(m) { if (m === PREV.mode) return; PREV.mode = m; prevRender(); }
async function prevRender() {
    const host = document.getElementById('billPrevBody'); if (!host) return;
    const seq = ++_prevSeq;
    if (typeof bill === 'undefined' || !bill || !bill.items || !bill.items.length) {
        PREV.images = null;
        host.innerHTML = `<div class="pvt-empty"><b>لا توجد مواد في الفاتورة</b><small>افتح فاتورة من «الصادرة» أو أصدر فاتورة من شاشة البيع.</small><button type="button" class="pv-b go" onclick="try { posOpen(); } catch (e) { billTab('issued'); }">${prevIc('shopping-cart')}<span>شاشة البيع</span></button></div>`;
        return;
    }
    const h = Prog.start('تجهيز المعاينة', { text: 'رسم الفاتورة...' });
    try {
        let images;
        if (PREV.mode === 'a4') images = [{ src: await pvCaptureBill(), flow: true }];
        else { const w = prevW(); images = [await pvThermalOf(await pvReceiptPng(w, null), w)]; }
        if (seq !== _prevSeq) { h.ok('تم'); return; }
        PREV.images = images; prevDraw(); h.ok('المعاينة جاهزة');
    } catch (e) { h.fail('تعذر تجهيز المعاينة', String(e && e.message || e)); }
}
function prevDraw() {
    const host = document.getElementById('billPrevBody'); if (!host || !PREV.images) return;
    const th = PREV.mode === 'th', w = prevW(), esc = escapeHtml, cx = !!bill.cancelled;
    const seg = (attr, list, cur) => `<div class="pv-seg" role="group">${list.map(x => `<button type="button" class="${x.k === cur ? 'on' : ''}" ${attr}="${x.k}">${esc(x.t)}</button>`).join('')}</div>`;
    const pages = PREV.images.map(im => `<figure class="pv-pg ${im.flow ? 'flow' : 'fix'}"><img alt="معاينة الفاتورة" src="${im.src}">${im.cap ? `<figcaption>${esc(im.cap)}</figcaption>` : ''}</figure>`).join('');
    const btn = (cls, ic, t, fn) => `<button type="button" class="pv-b ${cls}" onclick="${fn}">${prevIc(ic)}<span>${esc(t)}</span></button>`;
    const acts = (cx ? btn('', 'file-text', 'حفظ PDF', "prevPdf('save')") : btn('go', 'printer', 'طباعة', 'prevAsk()')) + btn('', 'message-circle', 'مشاركة واتساب', "prevPdf('share')");
    host.innerHTML = `<div class="pvt-stick">${seg('data-m', [{ k: 'th', t: 'طابعة حرارية' }, { k: 'a4', t: 'طابعة عادية A4' }], PREV.mode)}
        ${th ? seg('data-w', [{ k: 576, t: 'ورق 80 ملم' }, { k: 384, t: 'ورق 58 ملم' }], w) : ''}</div>
        <div class="pvt-pages">${pages}</div>
        <div class="pvt-acts">${acts}</div>`;
    try { const tb = document.querySelector('.bill-tabs'); if (tb) host.style.setProperty('--pvt-top', Math.round((parseFloat(getComputedStyle(tb).top) || 0) + tb.offsetHeight) + 'px'); } catch (e) { /* تجاهل */ }   // يثبت تحت الشريط العلوي والتبويبات
    host.querySelectorAll('[data-m]').forEach(b => b.onclick = () => prevMode(b.dataset.m));
    host.querySelectorAll('[data-w]').forEach(b => b.onclick = () => { prevSetW(+b.dataset.w); prevRender(); });
}
// زر «طباعة»: نافذة اختيار الطريقة حسب نوع المعاينة (حرارية: بلوتوث/USB/PDF — عادية: طابعة/PDF)
async function prevAsk() {
    const th = PREV.mode === 'th', isApp = !!(window.NAT && NAT.is);
    window.__p2pm = '';
    const b = (k, ic, t, d) => `<button type="button" class="p2-pm" onclick="window.__p2pm='${k}';Swal.clickConfirm()"><span class="p2-pm-i">${prevIc(ic)}</span><span><b>${t}</b><small>${d}</small></span></button>`;
    const list = th
        ? (isApp ? b('thermal', 'receipt-text', 'حرارية — بلوتوث', 'طباعة الإيصال على الطابعة الحرارية') : b('thermal', 'receipt-text', 'طابعة حرارية (عبر ويندوز)', 'طباعة الإيصال عبر نافذة الطباعة')) + (isApp ? b('thermal-usb', 'receipt-text', 'حرارية — USB', 'طباعة الإيصال بكبل USB') : '') + b('pdf', 'file-text', 'ملف PDF', 'حفظ في الجهاز وفتح نافذة المشاركة')
        : b('normal', 'printer', 'طابعة عادية', 'طباعة A4 عبر نافذة الطباعة') + b('pdf', 'file-text', 'ملف PDF', 'حفظ في الجهاز وفتح نافذة المشاركة');
    const r = await Swal.fire({ title: 'طريقة الطباعة', showConfirmButton: false, showCancelButton: true, cancelButtonText: 'إلغاء', html: `<div class="p2-pms">${list}</div>` });
    if (r.isConfirmed && window.__p2pm) { if (window.__p2pm === 'pdf') prevPdf('both'); else prevPrint(window.__p2pm); }
}
function prevPrint(mode) {
    if (mode === 'thermal' || mode === 'thermal-usb') { prevSetW(prevW()); try { readInvoiceFields(); } catch (e) { /* تجاهل */ } }
    p2PrintBy(mode);
}
function prevPdf(mode) {
    if (!PREV.images) return;
    pvSavePdf({ mode: mode || 'both', title: 'فاتورة ' + (bill.no || ''), images: PREV.images.map(im => ({ src: im.src, pdf: im.pdf, flow: im.flow, wmm: im.wmm, hmm: im.hmm })), pdfName: bill.no || 'invoice' });
}
// ---------- مسح باركود رقم الفاتورة ----------
function invLoadAll() {
    if (billAll.length) return;
    try { billAll = (JSON.parse(lsGet(BILL_LS.list)) || []).filter(x => x && x.id).sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt))); } catch (e) { /* تجاهل */ }
}
function invFindByNo(code) {
    const c = String(code || '').trim().toUpperCase(); if (!c) return null;
    invLoadAll(); return billAll.find(b => String(b.no || '').trim().toUpperCase() === c) || null;
}
function invOpenByCode(code) {
    const b = invFindByNo(code);
    if (b) { billOpenSaved(b.id); return true; }
    Swal.fire({ icon: 'info', title: 'لم يُعثر على فاتورة بهذا الرقم', text: String(code || ''), toast: true, position: 'bottom', showConfirmButton: false, timer: 2600 });
    return false;
}
function billScanInvoice() { openBarcodeScanner(code => { invOpenByCode(code); }); }
function billListEnter(ev) {   // قارئ الباركود الخارجي (يكتب الرقم ثم Enter) داخل خانة البحث
    if (!ev || ev.key !== 'Enter') return;
    const v = (ev.target.value || '').trim(); if (v && invFindByNo(v)) { ev.preventDefault(); invOpenByCode(v); }
}
// أيقونة زر المسح في «الصادرة»
(function () { const set = () => { const b = document.getElementById('billListScanBtn'); if (b && !b.firstChild) b.innerHTML = prevIc('scan-barcode'); }; if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', set); else set(); })();
// زر «معاينة» في بطاقة الفاتورة (الصادرة): يفتح المعاينة الحرارية افتراضياً
function prevOpenFor(id) { return billOpenSaved(id); }
// سلة بيع غير مصدرة: تُعلَّق (ضمن الفواتير المعلّقة) قبل فتح فاتورة صادرة بدل أن تُمسح؛ تُرجع false إن رفض المستخدم المتابعة
async function invStashDraft() {
    try { if (!(typeof p2HeldOk === 'function' && p2HeldOk())) return true; } catch (e) { return true; }
    const a = p2HeldGet();
    if (a.length < P2_HELD_MAX) { a.push(p2HeldSnap()); p2HeldSet(a); Swal.fire({ icon: 'success', title: 'عُلّقت سلة البيع الحالية', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); return true; }
    return !!(await askSure('سلة بيع غير مصدرة', 'ستُمسح المواد الحالية (' + fmtNum(bill.items.length) + ' مادة) عند فتح الفاتورة، ولا يمكن تعليقها لبلوغ الحد الأقصى للفواتير المعلّقة.', 'متابعة'));
}
// ملف PDF للفاتورة (A4) مباشرة: يُحفظ في الجهاز وتُفتح نافذة المشاركة
async function invPdfNow() {
    try { readInvoiceFields(); } catch (e) { /* تجاهل */ }
    if (!bill || !bill.items || !bill.items.length) { printInvoice(); return; }
    const h = Prog.start('تجهيز ملف PDF', { text: 'تصوير الفاتورة...' });
    let png; try { png = await pvCaptureBill(); h.ok('تم'); } catch (e) { h.fail('تعذر تجهيز الفاتورة', String(e && e.message || e)); return; }
    pvSavePdf({ title: 'فاتورة ' + (bill.no || ''), images: [{ src: png, flow: true }], pdfName: bill.no || 'invoice' });
}

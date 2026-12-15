/* =====================================================
   تبويب «معاينة الفاتورة»: عرض وطباعة فقط (التعديل من «فاتورة جديدة»).
   مفتاح «فاتورة A4 | فاتورة حرارية»؛ A4: طباعة عادية + PDF، والحرارية: بلوتوث + USB + PDF.
   ومسح باركود رقم الفاتورة لفتحها مباشرة هنا.
   ===================================================== */
const PREV = { mode: 'th', images: null };   // الافتراضي: الإيصال الحراري
let _prevSeq = 0;
const prevIc = n => (window.AppIcons ? AppIcons.svg(n) : '');
function prevW() { const w = pvGet().pw; if (w === 384 || w === 576) return w; try { if (window.NAT && NAT.cfg) return NAT.cfg().paper === 80 ? 576 : 384; } catch (e) { /* تجاهل */ } return 384; }
function prevSetW(w) { pvPut({ pw: w }); try { if (window.NAT && NAT.setCfg) NAT.setCfg({ paper: w === 576 ? 80 : 58 }); } catch (e) { /* تجاهل */ } }
function prevOpenMode(m) { PREV.mode = m === 'th' ? 'th' : 'a4'; billTab('prev'); }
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
    const th = PREV.mode === 'th', w = prevW(), esc = escapeHtml, isApp = !!(window.NAT && NAT.is);
    const seg = (attr, list, cur) => `<div class="pv-seg" role="group">${list.map(x => `<button type="button" class="${x.k === cur ? 'on' : ''}" ${attr}="${x.k}">${esc(x.t)}</button>`).join('')}</div>`;
    const pages = PREV.images.map(im => `<figure class="pv-pg ${im.flow ? 'flow' : 'fix'}"><img alt="معاينة الفاتورة" src="${im.src}">${im.cap ? `<figcaption>${esc(im.cap)}</figcaption>` : ''}</figure>`).join('');
    const btn = (cls, ic, t, fn) => `<button type="button" class="pv-b ${cls}" onclick="${fn}">${prevIc(ic)}<span>${esc(t)}</span></button>`;
    const acts = th
        ? btn('go', 'printer', 'طباعة حرارية — بلوتوث', "prevPrint('thermal')") + (isApp ? btn('go', 'printer', 'طباعة حرارية — USB', "prevPrint('thermal-usb')") : '') + btn('', 'file-text', 'ملف PDF (حفظ ومشاركة)', 'prevPdf()')
        : btn('go', 'printer', 'طباعة بالطابعة العادية', "prevPrint('normal')") + btn('', 'file-text', 'ملف PDF (حفظ ومشاركة)', 'prevPdf()');
    host.innerHTML = `<div class="pvt-bar"><div class="pvt-no"><b dir="ltr">${esc(bill.no || '')}</b>${bill.issued ? '<em class="tg ok">صادرة</em>' : '<em class="tg warn">مسودة</em>'}${bill.cancelled ? '<em class="tg bad">ملغاة</em>' : ''}</div>
        <button type="button" class="bill-tb-btn pvt-scan" onclick="billScanInvoice()" aria-label="مسح باركود فاتورة">${prevIc('scan-barcode')}<span>مسح باركود</span></button></div>
        ${seg('data-m', [{ k: 'a4', t: 'فاتورة A4' }, { k: 'th', t: 'فاتورة حرارية' }], PREV.mode)}
        ${th ? seg('data-w', [{ k: 384, t: 'ورق 58 ملم' }, { k: 576, t: 'ورق 80 ملم' }], w) + seg('data-s', RC_STYLES, rcStyle()) : ''}
        <div class="pvt-pages">${pages}</div>
        <div class="pvt-acts">${acts}${bill.issued && !bill.cancelled && bill.id ? btn('', 'pencil', 'تعديل الفاتورة', `billListEdit('${bill.id}','items')`) : ''}</div>`;
    host.querySelectorAll('[data-m]').forEach(b => b.onclick = () => prevMode(b.dataset.m));
    host.querySelectorAll('[data-w]').forEach(b => b.onclick = () => { prevSetW(+b.dataset.w); prevRender(); });
    host.querySelectorAll('[data-s]').forEach(b => b.onclick = () => { rcStyleSet(b.dataset.s); prevRender(); });
}
function prevPrint(mode) {
    if (mode === 'thermal' || mode === 'thermal-usb') { prevSetW(prevW()); try { readInvoiceFields(); } catch (e) { /* تجاهل */ } }
    p2PrintBy(mode);
}
function prevPdf() {
    if (!PREV.images) return;
    pvSavePdf({ title: 'فاتورة ' + (bill.no || ''), images: PREV.images.map(im => ({ src: im.src, pdf: im.pdf, flow: im.flow, wmm: im.wmm, hmm: im.hmm })), pdfName: bill.no || 'invoice' });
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
    Swal.fire({ icon: 'info', title: 'لم تُعثر على فاتورة بهذا الرقم', text: String(code || ''), toast: true, position: 'bottom', showConfirmButton: false, timer: 2600 });
    return false;
}
function billScanInvoice() { openBarcodeScanner(code => { invOpenByCode(code); }); }
function billListEnter(ev) {   // قارئ الباركود الخارجي (يكتب الرقم ثم Enter) داخل خانة البحث
    if (!ev || ev.key !== 'Enter') return;
    const v = (ev.target.value || '').trim(); if (v && invFindByNo(v)) { ev.preventDefault(); invOpenByCode(v); }
}
// أيقونة زر المسح في «الصادرة»
(function () { const set = () => { const b = document.getElementById('billListScanBtn'); if (b && !b.firstChild) b.innerHTML = prevIc('scan-barcode'); }; if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', set); else set(); })();
// زر العين في بطاقة الفاتورة (الصادرة): يفتح المعاينة الحرارية افتراضياً
function prevOpenFor(id) {
    const x = billAll.find(v => v.id === id); if (!x) return;
    bill = JSON.parse(JSON.stringify(x)); lsSet(BILL_LS.draft, JSON.stringify(bill));
    PREV.mode = 'th'; currentBillTab = 'issued'; billTab('prev'); window.scrollTo(0, 0);
}
// ملف PDF للفاتورة (A4) مباشرة: يُحفظ في الجهاز وتُفتح نافذة المشاركة
async function invPdfNow() {
    try { readInvoiceFields(); } catch (e) { /* تجاهل */ }
    if (!bill || !bill.items || !bill.items.length) { printInvoice(); return; }
    const h = Prog.start('تجهيز ملف PDF', { text: 'تصوير الفاتورة...' });
    let png; try { png = await pvCaptureBill(); h.ok('تم'); } catch (e) { h.fail('تعذر تجهيز الفاتورة', String(e && e.message || e)); return; }
    pvSavePdf({ title: 'فاتورة ' + (bill.no || ''), images: [{ src: png, flow: true }], pdfName: bill.no || 'invoice' });
}

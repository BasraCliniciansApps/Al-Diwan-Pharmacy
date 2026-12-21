// =====================================================================
// نظام الفواتير (للصيدلي فقط): جديدة، صادرة، آجل، تقارير، طلب شراء، إعدادات
// =====================================================================
const BILL_LS = { list: 'diwanInvoicesLocal', draft: 'diwanInvoiceDraft', seq: 'diwanInvoiceSeq', meta: 'diwanInvoiceMeta', sig: 'diwanInvoiceSig', stamp: 'diwanInvoiceStamp', supplier: 'diwanPoSupplier' };
let bill = null;
let billSaveTimer = null;
let billAll = [];            // كل الفواتير الصادرة (محلي + سحابي)
let currentBillTab = 'issued';

function lsGet(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
let lsFullAt = 0;
function lsSet(k, v) {
    try { localStorage.setItem(k, v); return true; }
    catch (e) {   // الذاكرة ممتلئة: لا نفشل بصمت (الدفتر والمسودة وترقيم الفواتير تعتمد على هذا الحفظ)
        if (Date.now() - lsFullAt > 60000) { lsFullAt = Date.now(); try { Swal.fire({ icon: 'error', title: 'ذاكرة الجهاز ممتلئة', text: 'تعذّر حفظ بيانات على هذا الجهاز. أفرغ مساحة أو أرسل البيانات المتراكمة إلى السحابة ثم أعد المحاولة.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); } catch (e2) { /* تجاهل */ } }
        return false;
    }
}
function lsDel(k) { try { localStorage.removeItem(k); } catch (e) { /* تجاهل */ } }
const $b = id => document.getElementById(id);

function todayLocalISO() {
    const d = new Date();
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
}
function fmtDateDMY(iso) {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || '');
    return m ? `${m[3]}/${m[2]}/${m[1]}` : '';
}
function fmtNum(n) { n = Number(n) || 0; return n.toLocaleString('en-US', { maximumFractionDigits: 2 }); }
// ترقيم الفواتير: بادئة فريدة لكل (مستخدم + جهاز) فلا يتكرر الرقم حتى عند البيع دون إنترنت من جهازين
function billDevTag() {
    let t = ''; try { t = localStorage.getItem('diwanDevTag') || ''; } catch (e) { /* تجاهل */ }
    if (!/^[A-Z2-9]{3}$/.test(t)) {
        const A = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; t = ''; for (let i = 0; i < 3; i++) t += A[Math.floor(Math.random() * A.length)];
        try { localStorage.setItem('diwanDevTag', t); } catch (e) { /* تجاهل */ }
    }
    return t;
}
function billUserCode() {   // المدير = 1، والمستخدمون بحسب أقدمية إنشاء حسابهم (2، 3، ...)
    if (typeof userRole !== 'undefined' && userRole === 'owner') return '1';
    const o = parseInt(window.userOrd) || 0; if (o > 0) return String(o);
    const u = (typeof currentUser !== 'undefined' && currentUser && currentUser.uid) || '';
    return u ? 'X' + u.slice(0, 2).toUpperCase().replace(/[^A-Z0-9]/g, 'X') : 'X';
}
function billPrefix() { return 'INV-' + billUserCode() + billDevTag() + '-'; }
function billSplitNo(no) { const m = /^(.*?)(\d+)$/.exec(String(no || '')); return m ? { pre: m[1], n: parseInt(m[2]) || 0 } : { pre: String(no || ''), n: 0 }; }
function billSeqKey(pre) { return pre === 'INV-' ? BILL_LS.seq : BILL_LS.seq + ':' + pre; }
function nextInvoiceNumber() { const pre = billPrefix(); return pre + String((parseInt(lsGet(billSeqKey(pre))) || 0) + 1).padStart(4, '0'); }
function emptyInvoice() {
    return { id: '', no: nextInvoiceNumber(), to: '', date: todayLocalISO(), items: [], discount: '', paid: '', customer: '', doctor: '', notes: '', issued: false, cancelled: false, deduct: true, dateAuto: true };
}

// ---------- تفقيط المبلغ بالعربية ----------
const AR_UNITS = ['', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية', 'تسعة', 'عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', 'خمسة عشر', 'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر'];
const AR_TENS = ['', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون'];
const AR_HUND = ['', 'مائة', 'مئتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة', 'ستمائة', 'سبعمائة', 'ثمانمائة', 'تسعمائة'];
function arBelow100(n) {
    if (n < 20) return AR_UNITS[n];
    const u = n % 10, t = Math.floor(n / 10);
    return (u ? AR_UNITS[u] + ' و' : '') + AR_TENS[t];
}
function arGroup(n) {   // 1..999
    const h = Math.floor(n / 100), r = n % 100;
    const parts = [];
    if (h) parts.push(AR_HUND[h]);
    if (r) parts.push(arBelow100(r));
    return parts.join(' و');
}
function arScale(n, one, two, few, many) {   // n بين 1 و 999
    if (n === 1) return one;
    if (n === 2) return two;
    if (n >= 3 && n <= 10) return arGroup(n) + ' ' + few;
    return arGroup(n) + ' ' + many;
}
function numberToArabicWords(num) {
    num = Math.round(Number(num) || 0);
    if (num <= 0) return num === 0 ? 'صفر' : '';
    if (num >= 1e12) return '';
    const bil = Math.floor(num / 1e9), mil = Math.floor(num / 1e6) % 1000, th = Math.floor(num / 1e3) % 1000, rest = num % 1000;
    const parts = [];
    if (bil) parts.push(arScale(bil, 'مليار', 'ملياران', 'مليارات', 'مليار'));
    if (mil) parts.push(arScale(mil, 'مليون', 'مليونان', 'ملايين', 'مليون'));
    if (th) parts.push(arScale(th, 'ألف', 'ألفان', 'آلاف', 'ألف'));
    if (rest) parts.push(arGroup(rest));
    return parts.join(' و');
}


// ---------- الحالة والحفظ ----------
function billChanged() {
    if (bill && !bill.items.length && !bill.issued && !bill.editing) { bill.discount = ''; const di = $b('billDiscount'); if (di) di.value = ''; }   // الفاتورة فارغة: يُمسح الخصم معها
    readInvoiceFields();
    recalcInvoice();
    clearTimeout(billSaveTimer);
    billSaveTimer = setTimeout(() => lsSet(BILL_LS.draft, JSON.stringify(bill)), 300);
}
// اسم الطبيب المعالج: تُضاف «د. » تلقائياً أمام الاسم (ويُوحَّد «د» و«دكتور» و«Dr» إلى «د. »)
function fmtDoctor(v) {
    v = String(v == null ? '' : v).trim().replace(/\s+/g, ' '); if (!v || v === 'د') return '';
    const rest = v.replace(/^(?:د\.\s*|د\s+|(?:ال)?دكتور\s+|dr\.?\s+)/i, '');
    return rest ? 'د. ' + rest : '';
}
// مسودة جديدة لم يغيّر المستخدم تاريخها يدوياً: تأخذ تاريخ اليوم (المسودة المحفوظة من أمس كانت تحمل تاريخ أمس)
function billFreshDate() {
    if (!bill || bill.id || bill.issued || bill.editing || bill.dateAuto === false) return;
    const t = todayLocalISO(); if (bill.date !== t) { bill.date = t; try { lsSet(BILL_LS.draft, JSON.stringify(bill)); } catch (e) { /* تجاهل */ } }
}
function readInvoiceFields() {
    const v = id => $b(id).value;
    { const nd = v('billDate'); if (nd && nd !== bill.date && !bill.issued) bill.dateAuto = false; bill.date = nd; }
    bill.no = v('billNo'); bill.to = v('billTo');
    bill.discount = v('billDiscount'); bill.paid = v('billPaid');
    bill.customer = v('billCustomer'); bill.doctor = fmtDoctor(v('billDoctor')); bill.notes = v('billNotes');
    bill.deduct = $b('billDeduct').checked;
}
function writeInvoiceFields() {
    const set = (id, val) => { $b(id).value = val == null ? '' : val; };
    set('billNo', bill.no); set('billTo', bill.to); set('billDate', bill.date);
    set('billDiscount', bill.discount); set('billPaid', bill.paid);
    set('billCustomer', bill.customer); set('billDoctor', bill.doctor); set('billNotes', bill.notes);
    autoGrow($b('billNotes'));
    $b('billDeduct').checked = bill.deduct !== false;
    updateIssuedUI();
}
const BILL_DIRECT_KEY = 'diwanBillDirect';
function billDirectOn() { return lsGet(BILL_DIRECT_KEY) === '1'; }
function billDirectSet(on) {
    try { localStorage.setItem(BILL_DIRECT_KEY, on ? '1' : '0'); } catch (e) { /* تجاهل */ }
    document.querySelectorAll('.im-bd').forEach(c => { c.checked = !!on; });
    billApplyRO();
}
// الفاتورة للعرض فقط ما لم يُفعَّل التعديل المباشر من الإعدادات (أو كنا في وضع تعديل فاتورة صادرة)
function billStickySync() {
    try { const t = document.getElementById('billTabs'); if (t) document.documentElement.style.setProperty('--bt', Math.round((parseFloat(getComputedStyle(t).top) || 0) + t.offsetHeight) + 'px'); } catch (e) { /* تجاهل */ }
}
try { window.addEventListener('resize', () => billStickySync()); if (window.ResizeObserver) document.addEventListener('DOMContentLoaded', () => { const t = document.getElementById('billTabs'), b = document.querySelector('.bill-top'); const ro = new ResizeObserver(() => billStickySync()); if (t) ro.observe(t); if (b) ro.observe(b); }); } catch (e) { /* تجاهل */ }
function billMoreToggle(force) {   // قائمة «المزيد» في شريط الإجراءات السفلي (الجوال)
    const a = document.querySelector('#billPane-new > .bill-actions'), b = document.getElementById('billMoreBtn'); if (!a) return;
    const on = typeof force === 'boolean' ? force : !a.classList.contains('more-open');
    a.classList.toggle('more-open', on); if (b) b.setAttribute('aria-expanded', on ? 'true' : 'false');
}
function billApplyRO() {
    billStickySync();
    const sheet = document.getElementById('billSheet'); if (!sheet) return;
    const ro = !billDirectOn() && !(typeof bill !== 'undefined' && bill && bill.editing);
    sheet.classList.toggle('bill-ro', ro);
    sheet.querySelectorAll('input:not([type=checkbox]), textarea').forEach(e => { e.readOnly = ro; if (ro) e.tabIndex = -1; else e.removeAttribute('tabindex'); });
    sheet.querySelectorAll('select').forEach(e => { e.disabled = ro; });
}
function updateIssuedUI() {
    const note = $b('billIssuedNote'), chk = $b('billDeduct'), sheet = $b('billSheet');
    const show = (id, on) => { $b(id).style.display = on ? '' : 'none'; };
    const issued = !!bill.issued, cancelled = !!bill.cancelled, editing = issued && !!bill.editing;
    sheet.classList.toggle('locked', issued && !editing);
    sheet.classList.toggle('cancelled', cancelled);
    show('billNewBtn', !editing);
    try { pvBtnSync(); } catch (e) { /* تجاهل */ }
    show('billPrintOnlyBtn', !issued); show('billIssueOnlyBtn', !issued); show('billIssueBtn', !issued);
    show('billReprintBtn', issued && !editing && !cancelled); show('billEditBtn', issued && !editing && !cancelled); show('billInfoBtn', issued && !editing && !cancelled); show('billCancelBtn', issued && !editing && !cancelled && invCanOwn(bill, 'cancelOwn')); show('billDeleteBtn', issued && cancelled && invCanOwn(bill, 'deleteOwn'));
    show('billEditBackBtn', editing); show('billSaveEditBtn', editing); show('billSaveEditPrintBtn', editing);
    if (issued) {
        note.style.display = 'block';
        note.className = 'bill-issued no-print' + (cancelled ? ' bad' : '');
        note.innerText = editing ? '✏️ وضع التعديل: عدّل ما تشاء ثم احفظ — سيُصحَّح المخزن تلقائياً بالفرق.'
            : cancelled
            ? '✖ هذه الفاتورة ملغاة' + (bill.cancelledAt ? ' بتاريخ ' + fmtDateDMY(bill.cancelledAt) : '') + (bill.deducted ? ' وأُرجعت الكميات للمخزن.' : '.')
            : '✅ صدرت هذه الفاتورة' + (bill.issuedAt ? ' بتاريخ ' + fmtDateDMY(bill.issuedAt) : '') + (bill.deducted ? ' وتم خصم الكميات من المخزن.' : ' (بدون خصم من المخزن).') + (bill.editedAt ? ' • عُدّلت بتاريخ ' + fmtDateDMY(bill.editedAt.slice(0, 10)) : '');
        chk.disabled = true;
    } else { note.style.display = 'none'; chk.disabled = false; }
    billApplyRO();
}
function autoGrow(el) { if (!el) return; el.style.height = 'auto'; el.style.height = Math.max(el.scrollHeight, 28) + 'px'; }

// وحدة الجزء المعروضة في الفاتورة: إن كان حجم الجزء رقماً فاسم المادة يحمله أصلاً (مثل 10 Capsule) فيُكتب العدد وحده كالعبوة الكاملة
function billPartLbl(it) { const p = it.pid && products.find(x => x.id === it.pid); if (p && /^\d+(\.\d+)?$/.test(String(subSizeOf(p)).trim())) return ''; return it.partType === 'جزء' && !p ? '' : (it.partType || ''); }
function billTotals() {
    const sub = bill.items.reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0), 0);
    let disc = parseFloat(bill.discount) || 0;
    disc = Math.min(Math.max(disc, 0), sub);
    const total = sub - disc;
    const paidRaw = bill.paid === '' || bill.paid == null ? null : (parseFloat(bill.paid) || 0);
    return { sub, disc, total, paid: paidRaw, rem: paidRaw === null ? null : Math.max(total - paidRaw, 0) };
}
function recalcInvoice() {
    const t = billTotals();
    $b('billSub').innerText = fmtNum(t.sub) + ' د.ع';
    $b('billTotal').innerText = fmtNum(t.total) + ' د.ع';
    { const dk = document.getElementById('billDockTotal'); if (dk) dk.innerText = fmtNum(t.total) + ' د.ع'; }
    $b('billRemRow').style.display = t.paid === null ? 'none' : 'flex';
    $b('billRem').innerText = fmtNum(t.rem || 0) + ' د.ع';
    $b('billDateTxt').innerText = fmtDateDMY(bill.date);
    const w = numberToArabicWords(t.total);
    $b('billWords').innerHTML = (t.total > 0 && w) ? `<span>المبلغ كتابةً:</span> ${escapeHtml(w)} دينار عراقي فقط لا غير` : '';
    bill.items.forEach((it, i) => {
        const el = $b('billSum' + i);
        if (el) el.innerText = fmtNum((parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0));
        const pv = $b('billPv' + i); if (pv) pv.innerText = it.price === '' ? '' : fmtNum(it.price);
        const qv = $b('billQv' + i); if (qv) qv.innerText = fmtNum(it.qty) + (it.unit === 'part' && billPartLbl(it) ? ' ' + billPartLbl(it) : '');
    });
    $b('billDiscTxt').innerText = t.disc ? fmtNum(t.disc) + ' د.ع' : '';
    $b('billPaidTxt').innerText = t.paid === null ? '' : fmtNum(t.paid) + ' د.ع';
    $b('billDiscRow').classList.toggle('bill-empty', !t.disc);
}
function itemProduct(it) { return it.pid ? products.find(x => x.id === it.pid) : null; }
function renderInvoiceRows() {
    const body = $b('billRows');
    if (!bill.items.length && !bill.issued && !bill.editing && bill.discount) { bill.discount = ''; const di = $b('billDiscount'); if (di) di.value = ''; }   // الفاتورة فارغة: يُمسح الخصم معها
    if (!bill.items.length) {
        body.innerHTML = `<tr class="bill-empty-row no-print"><td colspan="6">لا توجد مواد بعد</td></tr>`;
    } else {
        body.innerHTML = bill.items.map((it, i) => {
            const p = itemProduct(it);
            const unitSel = p && hasRetail(p) && !sellLocked(p)
                ? `<select class="bill-unit no-print" onchange="billSetUnit(${i}, this.value)"><option value="pack" ${it.unit !== 'part' ? 'selected' : ''}>عبوة</option><option value="part" ${it.unit === 'part' ? 'selected' : ''}>${escapeHtml(subTypeOf(p))} (جزء)</option></select>` : '';
            return `
            <tr>
                <td class="c-n">${i + 1}</td>
                <td class="c-name"><textarea rows="1" dir="auto" oninput="billItemEdit(${i}, 'name', this.value); autoGrow(this)">${escapeHtml(it.name)}</textarea>${it.exp ? `<small class="bill-exp">📅 ${escapeHtml(it.exp)}</small>` : ''}${unitSel}${it.pid && typeof spOpen === 'function' ? `<button type="button" class="bill-bt no-print" onclick="spOpen(${it.pid}, { edit: true })">📅 الدفعات والسعر</button>` : ''}</td>
                <td class="c-qty has-pv"><div class="bill-stepper"><button type="button" class="bill-step" onclick="billStep(${i}, -1)" aria-label="إنقاص">−</button><input type="number" inputmode="numeric" min="0" step="1" value="${escapeHtml(String(it.qty))}" oninput="billItemEdit(${i}, 'qty', this.value)"><button type="button" class="bill-step" onclick="billStep(${i}, 1)" aria-label="زيادة">+</button></div><span class="bill-pv" id="billQv${i}"></span></td>
                <td class="c-price has-pv"><input type="number" inputmode="decimal" min="0" value="${escapeHtml(String(it.price))}" oninput="billItemEdit(${i}, 'price', this.value)"><span class="bill-pv" id="billPv${i}"></span></td>
                <td class="c-sum" id="billSum${i}">0</td>
                <td class="c-del no-print"><button type="button" aria-label="حذف السطر" onclick="billRemoveRow(${i})">✕</button></td>
            </tr>`;
        }).join('');
        body.querySelectorAll('textarea').forEach(autoGrow);
    }
    recalcInvoice();
    billApplyRO();
}
function billItemEdit(i, field, val) { if (!bill.items[i]) return; bill.items[i][field] = val; billChanged(); }
function billStep(i, d) {
    const it = bill.items[i]; if (!it) return;
    it.qty = Math.max(0, (parseFloat(it.qty) || 0) + d);
    const inp = $b('billRows').querySelectorAll('tr')[i].querySelector('.c-qty input'); if (inp) inp.value = it.qty;
    billChanged();
}
function billSetUnit(i, unit) {
    const it = bill.items[i], p = itemProduct(it); if (!it || !p) return;
    const oldAuto = [dispName(p, it.unit === 'part'), p.name].includes(String(it.name || '').trim());   // الاسم لم يُعدَّل يدوياً
    it.unit = unit; it.partType = unit === 'part' ? subTypeOf(p) : '';
    if (oldAuto) it.name = dispName(p, unit === 'part');
    it.price = unit === 'part' ? subPriceOf(p) : (p.price || '');
    if (typeof lkResync === 'function') lkResync(it.pid, parseFloat(it.qty) || 1, unit);
    renderInvoiceRows(); billChanged();
}
async function billRemoveRow(i) { const it = bill.items[i]; if (!it) return; if (!(await askSure('حذف هذا السطر من الفاتورة؟', it.name || '', 'حذف'))) return; bill.items.splice(i, 1); renderInvoiceRows(); billChanged(); }
function billAddBlank() { bill.items.push({ name: '', qty: 1, price: '', unit: 'pack' }); renderInvoiceRows(); billChanged(); const t = document.querySelectorAll('#billRows textarea'); if (t.length) t[t.length - 1].focus(); }
function billAddProduct(id) {
    const p = products.find(x => x.id === id);
    if (!p) return;
    if (typeof spOpen === 'function') { $b('billSearch').value = ''; $b('billResults').style.display = 'none'; spOpen(id, { scan: true }); return; }   // نافذة البيع تفرض كتابة السعر
    const existing = bill.items.find(it => it.pid === id && it.unit !== 'part' && !it.exp);
    if (existing) existing.qty = (parseFloat(existing.qty) || 0) + 1;
    else bill.items.push({ pid: id, name: dispName(p), qty: 1, price: p.price || '', unit: 'pack' });
    $b('billSearch').value = ''; $b('billResults').style.display = 'none';
    renderInvoiceRows(); billChanged();
}
function productPickHtml(p, fn, extra) {   // سطر نتيجة بحث: صورة + اسم + شركة + عبوة
    const img = p.img ? `<img class="pk-img" src="${escapeHtml(p.img)}" alt="" loading="lazy" onerror="this.style.visibility='hidden'">` : '<span class="pk-img pk-noimg">💊</span>';
    const meta = fixMetaOrder(p.meta || '');
    return `<button type="button" class="pk-row" onclick="${fn}(${p.id})">${img}<span class="pk-info"><b dir="ltr">${dispNameHtml(p)}</b>${p.arch ? '<i class="pk-arch">مؤرشفة</i>' : ''}${extra ? `<em>${extra}</em>` : ''}</span></button>`;
}
let billFound = [];
function billSearchInput() {
    const q = $b('billSearch').value;
    const box = $b('billResults');
    const qn = normSearch(q);
    if (!qn) { box.style.display = 'none'; billFound = []; return; }
    const toks = qn.split(' ');
    billFound = products.map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
    box.innerHTML = billFound.length
        ? billFound.map(p => productPickHtml(p, 'billAddProduct', (p.price ? fmtNum(p.price) + ' د.ع' : '') + (isInStock(p) ? ' · المتوفر ' + stockLabel(p) : ' · غير متوفر'))).join('')
        : `<div class="bill-noresult">لا توجد نتائج — يمكنك إضافة سطر وكتابة الاسم يدوياً</div>`;
    box.style.display = 'block';
}
// Enter: باركود مكتوب/ممسوح بقارئ USB → الصنف المطابق، وإلا أول نتيجة بحث
function billSearchEnter() {
    const raw = $b('billSearch').value.trim();
    const code = cleanBarcode(raw);
    if (code && code.length >= 4 && /\d/.test(code)) {
        const p = findByBarcode(code);
        if (p) { if (typeof spOpen === 'function') { $b('billSearch').value = ''; $b('billResults').style.display = 'none'; spOpen(p.id, { scan: true }); } else billAddProduct(p.id); return; }
    }
    if (billFound.length) billAddProduct(billFound[0].id);
}
const BILL_SCAN_WAIT_MS = 8000;   // إن لم يُقرأ باركود خلال هذه المدة تُغلق الكاميرا ويُفتح البحث بالاسم تلقائياً
function billScan() {
    let t = 0;
    const cb = (code, gs1) => { clearTimeout(t); billAddByBarcode(code, gs1); };
    t = setTimeout(() => {
        if (typeof barcodeCallback === 'undefined' || barcodeCallback !== cb) return;   // أُغلق الماسح يدوياً أو قُرئ باركود
        const m = document.getElementById('bcManual');
        if (m && (m.value || document.activeElement === m)) return;                    // المستخدم يكتب الباركود بنفسه
        closeBarcodeScanner('found');
        const s = $b('billSearch');
        if (s) { s.scrollIntoView({ block: 'center' }); s.focus(); }
        Swal.fire({ icon: 'info', title: 'لم يُقرأ باركود — ابحث بالاسم', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    }, BILL_SCAN_WAIT_MS);
    openBarcodeScanner(cb);
}
function billAddByBarcode(code) {
    const p = findByBarcode(code);
    if (!p) { offerUnknownBarcode(code, p2 => billAddProduct(p2.id)); return; }
    if (typeof spOpen === 'function') { spOpen(p.id, { scan: true }); return; }
    billAddProduct(p.id);
    Swal.fire({ icon: 'success', title: 'أُضيف: ' + p.name, toast: true, position: 'bottom', showConfirmButton: false, timer: 1200 });
}

// ---------- بيانات الصيدلية والصور ----------
function defaultInvMeta() {
    const w = String(typeof PHARMACY_WHATSAPP !== 'undefined' ? PHARMACY_WHATSAPP : '').replace(/^964/, '0');
    return { addr: '', phone: w.length === 11 ? `${w.slice(0, 4)} ${w.slice(4, 7)} ${w.slice(7)}` : w, lic: '', exp: '1', cl: '0', ret: 'الأدوية المباعة لا تُرد ولا تُستبدل بعد الاستلام', foot: 'شكراً لثقتكم بصيدلية الديوان' };
}
function getInvMeta() { try { const m = { ...defaultInvMeta(), ...(JSON.parse(lsGet(BILL_LS.meta)) || {}) }; if (!m.lic && m.reg) m.lic = m.reg; delete m.reg; return m; } catch (e) { return defaultInvMeta(); } }   // حقل واحد «رقم التسجيل» (يخزَّن باسم lic)
const imField = k => document.querySelector('.im-f[data-k="' + k + '"]');
function billSaveMeta(src) {
    if (src && src.dataset && src.dataset.k) document.querySelectorAll('.im-f[data-k="' + src.dataset.k + '"]').forEach(e => { if (e !== src) e.value = src.value; });   // مزامنة النسختين فوراً
    const v = k => (imField(k) || { value: '' }).value;
    lsSet(BILL_LS.meta, JSON.stringify({ addr: v('addr'), phone: v('phone'), lic: v('lic'), exp: getInvMeta().exp === '0' ? '0' : '1', cl: getInvMeta().cl === '1' ? '1' : '0', ret: v('ret'), foot: v('foot') }));
    renderInvMeta(); invMetaPush();
}
// ---- مزامنة بيانات الفاتورة عبر السحابة (pharmacy/metadata.invMeta): المدير يكتب والباقون يقرؤون ----
let _imPushT = 0, _imPend = false;
function invMetaPush() {
    clearTimeout(_imPushT); _imPend = true;
    _imPushT = setTimeout(() => {
        _imPend = false;
        try { if (userRole !== 'owner' || typeof isFirebaseReady === 'undefined' || !isFirebaseReady || !currentUser || !navigator.onLine) return; fsSet(db.collection('pharmacy').doc('metadata'), { invMeta: getInvMeta() }, { mergeFields: ['invMeta'] }).catch(() => { /* تجاهل */ }); } catch (e) { /* تجاهل */ }
    }, 1500);
}
function invMetaImport(o) {   // يصل من السحابة: يُحفظ محلياً ويُحدَّث العرض (لا يُستورد أثناء تعديل غير مرفوع)
    try { if (typeof pvClearOn === 'function') pvClearOn(); } catch (e) { /* تجاهل */ }   // ترحيل إعداد الوضوح المحلي القديم عند المدير قبل استقبال بيانات السحابة
    if (!o || typeof o !== 'object' || _imPend) return;
    try {
        const cur = getInvMeta(), nw = { ...defaultInvMeta(), ...o }; delete nw.reg;
        if (JSON.stringify(cur) === JSON.stringify(nw)) return;
        lsSet(BILL_LS.meta, JSON.stringify(nw)); renderInvMeta();
        ['addr', 'phone', 'lic', 'ret', 'foot'].forEach(k => document.querySelectorAll('.im-f[data-k="' + k + '"]').forEach(e => { e.value = nw[k] || ''; }));
        document.querySelectorAll('.im-ex').forEach(c => { c.checked = nw.exp !== '0'; });
    } catch (e) { /* تجاهل */ }
}
function invMetaSeed() {   // أول مرة: إن لم تكن البيانات في السحابة وعند المدير بيانات محلية يرفعها
    try { const m = getInvMeta(); if (userRole === 'owner' && (m.addr || m.lic)) invMetaPush(); } catch (e) { /* تجاهل */ }
}
function invMetaLock() {   // غير المدير: عرض فقط
    const ro = userRole !== 'owner';
    document.querySelectorAll('.im-f').forEach(e => { e.readOnly = ro; });
    document.querySelectorAll('.im-ex').forEach(c => { c.disabled = ro; });
}
function renderInvMeta() {
    const m = getInvMeta();
    document.getElementById('billPhLine1').innerText = m.addr || '';
    document.getElementById('billPhLine2').innerHTML = [m.phone ? 'هاتف: <bdi dir="ltr">' + escapeHtml(m.phone) + '</bdi>' : '', m.lic ? 'رقم التسجيل: <bdi dir="ltr">' + escapeHtml(m.lic) + '</bdi>' : ''].filter(Boolean).join('  |  ');
    const sh = document.getElementById('billSheet'); if (sh) sh.classList.toggle('no-exp', m.exp === '0');   // إخفاء تاريخ النفاذ من الفاتورة (A4)
    document.getElementById('billFootTxt').innerText = m.foot || '';
    document.getElementById('billRetTxt').innerText = m.ret ? 'سياسة الإرجاع: ' + m.ret : '';
}
function billExpSet(on) {   // إظهار/إخفاء تاريخ النفاذ في الفاتورة (A4 والحرارية)؛ الافتراضي: يظهر
    const m = { ...getInvMeta(), exp: on ? '1' : '0' }; lsSet(BILL_LS.meta, JSON.stringify(m));
    document.querySelectorAll('.im-ex').forEach(c => { c.checked = !!on; }); renderInvMeta(); invMetaPush();
}
function renderInvImages() {
    const put = (boxId, key) => {
        const src = lsGet(BILL_LS[key]);
        document.getElementById(boxId).innerHTML = src ? `<img src="${src}" alt="">` : '';
    };
    put('billSigBox', 'sig'); put('billStampBox', 'stamp');
}
function billPickImage(key, input) {
    const f = input.files && input.files[0];
    if (!f) return;
    const img = new Image();
    const url = URL.createObjectURL(f);
    img.onload = () => {
        const max = 420, k = Math.min(1, max / Math.max(img.width, img.height));
        const c = document.createElement('canvas');
        c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
        c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
        lsSet(BILL_LS[key], c.toDataURL('image/png'));
        URL.revokeObjectURL(url); renderInvImages(); input.value = '';
    };
    img.onerror = () => URL.revokeObjectURL(url);
    img.src = url;
}
async function billClearImages() { if (!(await askSure('إزالة الصورتين؟', 'سيُحذف التوقيع والختم المحفوظان.', 'إزالة'))) return; lsDel(BILL_LS.sig); lsDel(BILL_LS.stamp); renderInvImages(); }


// ---------- فتح الصفحات ----------
function billTab(name) {
    if (name === 'new') name = 'issued';   // محرر الفاتورة القديم لم يعد تبويباً: الإصدار والتعديل من شاشة البيع
    if (typeof userRole !== 'undefined' && userRole !== 'owner' && !['prev', 'issued', 'sync'].includes(name)) name = 'issued';
    currentBillTab = name;
    document.querySelectorAll('#billTabs button').forEach(b => b.classList.toggle('active', b.dataset.tab === name));
    document.querySelectorAll('.bill-pane').forEach(p => { p.classList.toggle('active', p.id === 'billPane-' + name); p.classList.remove('print-active'); });
    const pane = $b('billPane-' + name); if (pane && (name === 'new' || name === 'po')) pane.classList.add('print-active');
    if (name === 'new') initBillEditor();
    else if (name === 'prev') { initBillEditor(); if (typeof prevRender === 'function') prevRender(); }
    else if (name === 'settings') initBillSettings();
    else if (name === 'po') renderPO();
    else if (name === 'sync') invSyncRender();
    else {   // عرض فوري من المخزن المحلي ثم تحديث من السحابة بالخلفية (يُعاد الرسم فقط إن تغيّرت البيانات)
        const draw = () => { if (name === 'issued') renderIssuedList(); else if (name === 'debt') renderDebt(); else if (name === 'reports') renderReport(); };
        const sig = () => (billAll || []).map(b => b.id + '|' + (b.editedAt || b.cancelledAt || b.issuedTs || '') + '|' + (b.paid || 0) + '|' + (b.cancelled ? 1 : 0)).join(',');
        if (!billAll.length) { try { billAll = (JSON.parse(lsGet(BILL_LS.list)) || []).filter(x => x && x.id).sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt))); } catch (e) { /* تجاهل */ } }
        const warm = billAll.length > 0, before = warm ? sig() : '';
        if (warm) draw();
        loadInvoices().then(() => { if (!warm || sig() !== before) draw(); });
    }
}
function initBillEditor() {
    if (!bill) { try { bill = JSON.parse(lsGet(BILL_LS.draft)); } catch (e) { bill = null; } if (!bill || !Array.isArray(bill.items)) bill = emptyInvoice(); }
    if (bill && !bill.issued && !bill.id && !String(bill.no || '').startsWith(billPrefix())) bill.no = nextInvoiceNumber();   // مسودة قديمة: رقم جديد بالبادئة الحالية
    billFreshDate();
    if (bill.editing && !billEditBase) bill.editing = false;
    writeInvoiceFields(); renderInvoiceRows(); renderInvMeta(); renderInvImages();
}
// مصدر واحد لإعدادات الفواتير: يُرسم في صفحة الفواتير وفي الإعدادات معاً، فأي حقل يُضاف هنا يظهر في الاثنين ويتزامن تلقائياً (data-k للنصوص، im-pc للخيارات)
// قسم مطوي في صفحات الإعدادات: عنوان + شارة النطاق (كل الأجهزة / هذا الجهاز) + سطر ملخّص يتحدث لحاله + المحتوى
function bsSecHtml(title, scope, key, body) {
    const sc = scope === 'all' ? '<i class="set-scope all">كل الأجهزة</i>' : '<i class="set-scope">هذا الجهاز</i>';
    return `<details class="bs-sec" data-bs="${key}"><summary class="bs-sum"><span class="bs-t">${title}</span>${sc}<small class="bs-s" data-s="${key}"></small></summary><div class="bs-body">${body}</div></details>`;
}
function bsRefresh() {   // تحديث أسطر الملخّص من القيم الحالية
    const set = (k, t) => document.querySelectorAll('.bs-s[data-s="' + k + '"]').forEach(e => { e.textContent = t; });
    try {
        const m = getInvMeta(), n = ['addr', 'phone', 'lic', 'ret', 'foot'].filter(k => String(m[k] || '').trim()).length;
        set('id', 'مُدخل ' + n + ' من 5');
        set('sig', 'التوقيع: ' + (lsGet(BILL_LS.sig) ? 'موجود' : 'لا') + ' · الختم: ' + (lsGet(BILL_LS.stamp) ? 'موجود' : 'لا'));
        set('cont', 'تاريخ النفاذ: ' + (m.exp === '0' ? 'مخفي' : 'يظهر'));
        const ex = (typeof products !== 'undefined' ? products : []).filter(p => p && p.noRound && !p.arch).length, pc = !!scCfg().posCount;
        set('sale', 'جرد أول بيع: ' + (pc ? 'يعمل' : 'متوقف') + ' · مستثنى: ' + ex);
    } catch (e) { /* تجاهل */ }
    try {
        if (window.NAT && NAT.is) { const c = NAT.cfg(); set('thermal', (c.conn === 'usb' ? 'USB' : 'بلوتوث') + ' · ' + (c.paper === 80 ? '80' : '58') + ' ملم'); set('a4', (c.paperSize || 'A4') + ' · ' + ((c.orient || 'portrait') === 'landscape' ? 'أفقي' : 'عمودي')); }
        if (typeof pvModeGet === 'function') set('ptype', (pvModeGet() === 'a4' ? 'عادية A4' : 'حرارية') + (pvModeGet() === 'th' ? ' · ' + (pvWidthGet() === 384 ? '58' : '80') + ' ملم' : ''));
        if (typeof pvOn === 'function') set('prev', 'المعاينة قبل الطباعة: ' + (pvOn() ? 'تعمل' : 'متوقفة'));
        if (typeof pvClearOn === 'function') set('rcl', 'تحسين الوضوح: ' + (pvClearOn() ? 'مفعّل' : 'متوقف'));
    } catch (e) { /* تجاهل */ }
}
let _bsT = 0; function bsRefreshSoon() { clearTimeout(_bsT); _bsT = setTimeout(bsRefresh, 150); }
document.addEventListener('change', e => { if (e.target.closest && e.target.closest('.bs-sec')) bsRefreshSoon(); }, true);
document.addEventListener('input', e => { if (e.target.closest && e.target.closest('.bs-sec')) bsRefreshSoon(); }, true);
const INV_SET_HTML = `${bsSecHtml('هوية الفاتورة', 'all', 'id', `<label class="bill-field"><span>العنوان</span><input class="im-f" data-k="addr" oninput="billSaveMeta(this)" placeholder="مثال: البصرة - ..."></label>
<label class="bill-field"><span>الهاتف</span><input class="im-f" data-k="phone" dir="ltr" oninput="billSaveMeta(this)"></label>
<label class="bill-field"><span>رقم تسجيل الصيدلاني أو رقم الإجازة</span><input class="im-f" data-k="lic" dir="ltr" oninput="billSaveMeta(this)" placeholder="يظهر أسفل الهاتف في الفاتورة"></label>
<label class="bill-field"><span>سياسة الإرجاع</span><input class="im-f" data-k="ret" oninput="billSaveMeta(this)" placeholder="مثال: الأدوية المباعة لا تُرد ولا تُستبدل بعد الاستلام"></label>
<label class="bill-field"><span>سطر أسفل الفاتورة</span><input class="im-f" data-k="foot" oninput="billSaveMeta(this)" placeholder="مثال: شكراً لثقتكم"></label>`)}
${bsSecHtml('التوقيع والختم', 'dev', 'sig', `<div class="bill-set-imgs">
<label class="bill-tb-btn">🖋️ صورة التوقيع<input type="file" accept="image/*" hidden onchange="billPickImage('sig', this)"></label>
<label class="bill-tb-btn">🔵 صورة الختم<input type="file" accept="image/*" hidden onchange="billPickImage('stamp', this)"></label>
<button type="button" class="bill-tb-btn" onclick="billClearImages()">إزالة الصورتين</button>
</div>
<div class="bill-set-hint">التوقيع والختم يظهران في فاتورة A4 فقط. إن تركت الصورتين فارغتين يبقى مكانهما فارغاً لتوقّع وتختم بيدك بعد الطباعة.</div>`)}
${bsSecHtml('محتوى الفاتورة', 'all', 'cont', `<div class="qk-row"><div><b>إظهار تاريخ النفاذ</b><small>يظهر تحت اسم المادة في الفاتورة الحرارية وفاتورة A4. الافتراضي: يظهر.</small></div><label class="setup-sw"><input type="checkbox" class="im-ex" onchange="billExpSet(this.checked)"><i></i></label></div>`)}
${bsSecHtml('شاشة البيع', 'dev', 'sale', `<div class="qk-row"><div><b>طلب جرد المادة عند أول بيع</b><small>للمواد غير المجرودة في وضع التأسيس: يظهر تنبيه على المادة داخل شاشة البيع، وبالضغط عليه تُدخل عدد العلب وعدد الأجزاء والسعر فتصبح المادة مجرودة. متوقف افتراضياً، ويتطلب صلاحية تعديل المواد.</small></div><label class="setup-sw"><input type="checkbox" class="im-pc" onchange="posCountSet(this.checked)"><i></i></label></div>
<div class="bs-sub">المواد المستثناة من تسوية السعر</div>
<div class="bill-set-hint">المواد المستثناة لا يتغير سعرها عند ضغط «تسوية السعر» في شاشة البيع، كالسرنجة (تبقى بسعرها).</div>
<div class="rn-box"></div>`)}`;
function invSettingsRender() { document.querySelectorAll('[data-inv-set]').forEach(c => { if (!c.dataset.r) { c.innerHTML = INV_SET_HTML; c.dataset.r = '1'; } }); try { if (typeof rnRender === 'function') rnRender(); } catch (e) { /* تجاهل */ } bsRefresh(); }
function initBillSettings() {
    invSettingsRender();
    const m = getInvMeta();
    document.querySelectorAll('.im-ex').forEach(c => { c.checked = m.exp !== '0'; });
    invMetaLock();
    try { const on = !!scCfg().posCount; document.querySelectorAll('.im-pc').forEach(c => { c.checked = on; }); } catch (e) { /* تجاهل */ }
    ['addr', 'phone', 'lic', 'ret', 'foot'].forEach(k => document.querySelectorAll('.im-f[data-k="' + k + '"]').forEach(e => { e.value = m[k] || ''; }));
}
function onShowBill() { billTab(currentBillTab || 'issued'); }
function newInvoice() {
    const hasData = bill && !bill.issued && (bill.items.length || bill.to || bill.customer || bill.doctor);
    const go = () => { bill = emptyInvoice(); lsSet(BILL_LS.draft, JSON.stringify(bill)); initBillEditor(); };
    if (!hasData) return go();
    Swal.fire({ icon: 'question', title: 'فاتورة جديدة؟', text: 'سيتم مسح الفاتورة الحالية.', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، جديدة', cancelButtonText: 'إلغاء' })
        .then(r => { if (r.isConfirmed) go(); });
}
function printInvoice(draftOnly) {
    readInvoiceFields();
    if (!bill.items.length) { Swal.fire({ icon: 'warning', title: 'القائمة فارغة', text: 'أضف مادة واحدة على الأقل قبل الطباعة.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    lsSet(BILL_LS.draft, JSON.stringify(bill));
    if (typeof pvOn === 'function' && pvOn()) { pvInvoice(() => doPrint('billPane-new')); return; }   // معاينة قبل الطباعة (اختيارية من الإعدادات)
    doPrint('billPane-new');
}
function fitSheetToPage(sheet) {   // يضبط المحتوى على ورقة A4 واحدة (هامش 12مم)
    if (!sheet) return;
    sheet.style.zoom = ''; sheet.style.width = '186mm';
    const avail = 270 / 25.4 * 96;                 // الارتفاع المتاح بالبكسل
    const h = sheet.getBoundingClientRect().height;
    if (h > avail) { const z = Math.max(0.35, avail / h); sheet.style.zoom = z.toFixed(3); sheet.style.width = (186 / z).toFixed(1) + 'mm'; }
}
function doPrint(paneId) {
    document.querySelectorAll('.bill-pane').forEach(p => p.classList.toggle('print-active', p.id === paneId));
    document.body.classList.add('printing-bill');
    document.querySelectorAll('#' + paneId + ' textarea').forEach(autoGrow);
    const sheet = document.querySelector('#' + paneId + ' .bill-sheet');
    const done = () => { document.body.classList.remove('printing-bill'); if (sheet) { sheet.style.zoom = ''; sheet.style.width = ''; } window.removeEventListener(PEV, done); };
    const PEV = (window.NAT && NAT.is) ? 'diwan-afterprint' : 'afterprint';   // في التطبيق: حدث خاص يُطلق عند انتهاء مهمة الطباعة فقط
    window.addEventListener(PEV, done);
    setTimeout(() => { fitSheetToPage(sheet); window.print(); if (!(window.NAT && NAT.is)) setTimeout(done, 1500); }, 50);   // في التطبيق ينتهي بحدث afterprint بعد إغلاق نافذة الطباعة
}

// ---------- خطة الخصم من المخزن (تدعم العبوة والتجزئة) ----------
function billPlan() {
    const map = new Map();
    bill.items.forEach(it => {
        const p = itemProduct(it); const n = parseFloat(it.qty) || 0;
        if (!p || n <= 0 || setupSkip(p)) return;   // وضع التأسيس: المادة غير المجرودة لا يُخصم منها
        let e = map.get(p.id);
        if (!e) { e = { p, from: { qty: parseInt(p.qty) || 0, loose: parseInt(p.loose) || 0 }, to: null, short: false, lines: [], hints: [], bat: getBatches(p).map(b => ({ e: b.e, pr: b.pr || 0, u: b.q * btSc(p) + b.l })), track: !!p.bt || !getBatches(p).some(b => b.legacy) }; e.to = { ...e.from }; map.set(p.id, e); }
        const unit = it.unit === 'part' && hasRetail(p) ? 'part' : 'pack';
        const sc = subCountOf(p);
        const avail = unit === 'part' ? e.to.qty * sc + e.to.loose : e.to.qty;
        if (avail < n) e.short = true;
        e.to = stockAfterSale({ ...p, qty: e.to.qty, loose: e.to.loose }, n, unit);
        const _al = billAllocate(e, p, unit, n, it.exp, it.bpr); BILL_ALLOC.set(it, _al.map(a => ({ e: a.e, n: a.n })));   // الدفعات التي سُحب منها هذا السطر (لحساب كلفته)
        _al.forEach(a => {   // توزيع الكمية على الدفعات: الدفعة المحددة أولاً ثم الأقرب نفاذاً
            e.lines.push({ pid: p.id, unit, n: a.n, exp: a.e, ...(a.pr ? { pr: a.pr } : {}), ...(a.over ? { over: true } : {}) });
            if (e.track && !a.over) e.hints.push({ e: a.e, pr: a.pr, q: unit === 'pack' ? -a.n : 0, l: unit === 'part' ? -a.n : 0 });
        });
    });
    return [...map.values()];
}
const BILL_ALLOC = new WeakMap();
function billExpired(e) { if (!e) return false; const d = typeof expiryDaysOf === 'function' ? expiryDaysOf(e) : null; return d !== null && d <= 0; }
function billAllocate(en, p, unit, n, prefer, preferPr) {   // يرجع [{e, n}]؛ المنتهية لا تُباع (ما لا يُغطّى يُعدّ زائداً over)
    const sc = btSc(p), per = unit === 'part' ? 1 : sc, out = [];
    const rank = b => (prefer && b.e === prefer && (b.pr || 0) === (preferPr || 0) ? 0 : 1) * 10 + (billExpired(b.e) ? 3 : (b.e ? 0 : 1));
    const order = en.bat.slice().sort((a, b) => rank(a) - rank(b) || String(a.e).localeCompare(String(b.e)) || (a.pr || 0) - (b.pr || 0));
    let need = n;
    for (const b of order) {
        if (need <= 0) break;
        if (billExpired(b.e)) continue;
        const avail = Math.floor(b.u / per), take = Math.min(need, avail);
        if (take > 0) { b.u -= take * per; need -= take; out.push({ e: b.e, n: take, pr: b.pr || 0 }); }
    }
    if (need > 0) out.push({ e: '', n: need, over: true });
    return out;
}
function stockTxt(p, s) { return hasRetail(p) && s.loose ? `${s.qty}+${s.loose}` : String(s.qty); }

// ---------- إصدار الفاتورة ----------
async function issueInvoice(doPrintAfter, skipConfirm) {   // true/undefined: إصدار وطباعة، false: إصدار فقط
    readInvoiceFields(); if (!bill.issued) { billFreshDate(); try { writeInvoiceFields(); } catch (e) { /* تجاهل */ } }
    if (bill.issued) { printInvoice(); return; }
    if (!bill.items.length) { printInvoice(); return; }
    if (billHasExpired()) return;
    const t = billTotals();
    const deduct = bill.deduct !== false;
    const plan = deduct ? billPlan() : [];
    const short = plan.filter(e => e.short);
    if (short.length && !(await sgGate(short))) return;   // مواد مجرودة فوق المتوفر: منع أو تجاوز بتأكيد
    let hubWarn = '';
    try { if (deduct && plan.length && window.LAN && LAN.preSale) { const hs = await LAN.preSale(plan); if (hs.length) hubWarn = `<div style="margin-top:10px;color:#b91c1c;font-weight:700;font-size:.85rem;">⚠️ المتوفر حسب الحاسوب أقل من المطلوب (قد بيعت من جهاز آخر):<br>${hs.map(x => escapeHtml(x.name) + ' (المتوفر ' + x.av + ')').join('<br>')}</div>`; } } catch (e) { /* لا يعطّل البيع */ }
    const manual = bill.items.filter(it => !it.pid).length;
    const r = skipConfirm ? (hubWarn ? await Swal.fire({ icon: 'warning', title: 'تنبيه التوفر', html: hubWarn, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'متابعة البيع', cancelButtonText: 'إلغاء' }) : { isConfirmed: true }) : await Swal.fire({
        icon: 'question', title: 'إصدار الفاتورة ' + escapeHtml(bill.no),
        html: `المبلغ الكلي: <b>${fmtNum(t.total)} د.ع</b><br>` +
            (deduct ? `سيتم خصم الكميات من المخزن (${plan.length} مادة).` : 'بدون خصم من المخزن.') +
            (manual && deduct ? `<br><small>${manual} سطر مكتوب يدوياً لن يُخصم لأنه غير مرتبط بصنف.</small>` : '') +
            hubWarn + (short.length ? `<div style="margin-top:10px;color:#b45309;font-weight:700;font-size:.85rem;">⚠️ كميات غير كافية في المخزن:<br>${short.map(e => escapeHtml(e.p.name) + ' (المتوفر ' + stockLabel(e.p) + ')').join('<br>')}<br><small>ستصبح الكمية 0.</small></div>` : ''),
        showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: doPrintAfter === false ? 'إصدار' : 'إصدار وطباعة', cancelButtonText: 'إلغاء'
    });
    if (!r.isConfirmed) return;
    billSnapCosts();
    let lines = [];
    if (deduct && plan.length) {
        if (!writesAllowed()) return;
        bill.id = bill.id || (String(Date.now()) + Math.random().toString(36).slice(2, 6));   // المعرّف قبل الخصم ليكون مفتاح العملية ثابتاً
        billEnsureUniqueNo();
        {   // دفتر الإصدار: يُكتب محلياً قبل أي خصم، فلو انقطع التطبيق بين الخصم وحفظ الفاتورة تُستكمل عند الفتح بنفس الرقم (فلا تضيع الفاتورة ولا يتكرر الخصم)
            const _ln = plan.reduce((a, e) => a.concat(e.lines), []);
            const _sn = Object.assign(JSON.parse(JSON.stringify(bill)), { issued: true, issuedAt: todayLocalISO(), issuedTs: new Date().toISOString(), deducted: _ln.length > 0, deductedLines: _ln });
            try { const _old = invIssuingJ(); if (_old && _old.bill && _old.bill.id !== bill.id) invIssuingQueuePush(_old); } catch (e) { /* تجاهل */ }   // لا نكتب فوق دفتر فاتورة سابقة لم تُؤكَّد
            try { lsSet('diwanIssuing', JSON.stringify({ v: 1, bill: _sn, ents: plan.map(e => ({ pid: e.p.id, dq: e.to.qty - e.from.qty, dl: e.to.loose - e.from.loose, tq: e.to.qty, tl: e.to.loose })) })); lsSet(BILL_LS.draft, JSON.stringify(bill)); } catch (e) { /* تجاهل */ }
        }
        plan.forEach(e => { e.p.qty = e.to.qty; e.p.loose = e.to.loose; e.p._badd = (e.p._badd || []).concat(e.hints); });
        // نمط محلي أولاً: الخصم يُطبَّق محلياً ويُرسل للسحابة بالخلفية دون انتظار؛ مفتاح العملية ثابت فلا يتكرر الخصم، والدفتر يبقى حتى يُؤكَّد الإرسال (أو يُعاد تلقائياً)
        const _bid = bill.id; invInflight(_bid, true);
        const _op = { key: _bid + ':sale', kind: 'sale', inv: _bid, no: bill.no };
        saveProductsDelta(plan.map(e => ({ p: e.p, dq: e.to.qty - e.from.qty, dl: e.to.loose - e.from.loose })), _op)
            .then(ok => {
                if (!ok) { invInflight(_bid, false); invIssuingDone(_bid, false); return; }
                // لا يُمسح الدفتر عند «قبول الكتابة محلياً»: ننتظر تأكيد الخادم الفعلي (بلا اتصال يبقى الدفتر وتُكمله إعادة المحاولة عند الفتح)
                Promise.resolve(_op.committed).then(() => { invInflight(_bid, false); invIssuingDone(_bid, true); }, () => { invInflight(_bid, false); invIssuingDone(_bid, false); });
            })
            .catch(() => { invInflight(_bid, false); invIssuingDone(_bid, false); });
        plan.forEach(e => { logAction('qty', e.p, [{ f: 'الكمية (فاتورة ' + bill.no + ')', from: stockTxt(e.p, e.from), to: stockTxt(e.p, e.to) }]); lines = lines.concat(e.lines); });
        renderAll();
    }
    bill.issued = true; bill.issuedAt = todayLocalISO(); bill.issuedTs = new Date().toISOString(); bill.deducted = lines.length > 0; bill.deductedLines = lines;
    bill.id = bill.id || (String(Date.now()) + Math.random().toString(36).slice(2, 6));
    billEnsureUniqueNo();
    billSeqBump(bill.no);
    lsSet(BILL_LS.draft, JSON.stringify(bill));
    saveInvoiceRecord(bill).catch(() => { /* الحفظ المحلي تم أولاً؛ الرفع يُعاد تلقائياً */ });   // الحفظ المحلي فوري والرفع بالخلفية
    updateIssuedUI();
    if (doPrintAfter === false) Swal.fire({ icon: 'success', title: 'صدرت الفاتورة ' + bill.no, toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    else printInvoice();
}
function billHasExpired() {   // بيع دفعة منتهية ممنوع نهائياً
    const bad = bill.items.filter(it => it.exp && billExpired(it.exp));
    if (!bad.length) return false;
    Swal.fire({ icon: 'error', title: 'دفعة منتهية الصلاحية', html: 'لا يمكن بيع دفعة منتهية:<br>' + bad.map(it => escapeHtml(it.name) + ' (' + escapeHtml(it.exp) + ')').join('<br>') + '<br><small>احذف السطر أو غيّر الدفعة.</small>', confirmButtonColor: '#0f1c38' });
    return true;
}
function billSnapCosts(prev) {   // كلفة الشراء وقت الإصدار (لحساب الربح لاحقاً): من الدفعات التي سُحب منها السطر فعلاً، والسطر المعدَّل بلا تغيير يحتفظ بكلفته السابقة
    const un = x => x.unit === 'part' ? 'part' : 'pack';
    bill.items.forEach(it => {
        const p = itemProduct(it); if (!p) { delete it.cost; return; }
        const keep = (prev || []).find(x => x.pid === it.pid && un(x) === un(it) && (x.exp || '') === (it.exp || '') && (x.bpr || 0) === (it.bpr || 0) && x.cost > 0);
        if (keep) { it.cost = keep.cost; return; }
        const base = parseFloat(p.costPrice) || 0, al = BILL_ALLOC.get(it);
        let tot = 0, w = 0;
        (al && al.length ? al : [{ e: it.exp || '', n: 1 }]).forEach(a => { tot += (batchCostOf(p, a.e) || base) * a.n; w += a.n; });
        const c = w > 0 ? tot / w : base;
        if (c > 0) it.cost = it.unit === 'part' && hasRetail(p) ? c / subCountOf(p) : c; else delete it.cost;
    });
}

// ---------- تعديل فاتورة صادرة (مع تصحيح المخزن بالفرق) ----------
let billEditBase = null;
function restoreDeducted(lines, snap) {
    (lines || []).forEach(l => {
        const p = products.find(x => x.id === l.pid); if (!p) return; snap(p);
        if (l.unit === 'part' && hasRetail(p)) { const tot = totalParts(p) + l.n, sc = subCountOf(p); p.qty = Math.floor(tot / sc); p.loose = tot % sc; }
        else p.qty = (parseInt(p.qty) || 0) + l.n;
        if (l.exp !== undefined && !l.over && (p.bt || !getBatches(p).some(b => b.legacy))) p._badd = (p._badd || []).concat([{ e: l.exp, pr: l.pr, q: l.unit === 'part' ? 0 : l.n, l: l.unit === 'part' ? l.n : 0 }]);   // يرجع للدفعة نفسها
    });
}
function invMayEdit() {   // المدير يعدّل كل الفواتير، وغيره فاتورته فقط
    if (userRole !== 'owner' && bill.byUid && typeof currentUser !== 'undefined' && currentUser && bill.byUid !== ((window.__actAs && window.__actAs.uid) || currentUser.uid)) { Swal.fire({ icon: 'info', title: 'لا يمكن تعديل هذه الفاتورة', text: 'هذه الفاتورة أصدرها مستخدم آخر. يعدّلها صاحبها أو المدير.', confirmButtonColor: '#0f1c38' }); return false; }
    return true;
}
function editIssuedInvoice() {   // يفتح شاشة البيع بوضع التعديل محمّلةً بمواد الفاتورة
    if (!bill || !bill.issued || bill.cancelled || bill.editing) return;
    if (!invMayEdit()) return;
    billEditBase = JSON.parse(JSON.stringify(bill));
    bill.editing = true; $b('billDeduct').checked = bill.deducted !== false;
    updateIssuedUI(); renderInvoiceRows(); recalcInvoice();
    if (typeof posOpen === 'function') posOpen();
}
// تعديل سريع لبيانات الفاتورة الصادرة (الشركة، الزبون، الطبيب، الملاحظات، الخصم، المدفوع) دون المساس بالمواد أو المخزن
async function quickEditInvoice() { try { await quickEditInvoice_(); } finally { billReturnGo(); } }   // الرجوع للصادرة (إن فُتحت من القائمة) بعد الحفظ أو الإلغاء
async function quickEditInvoice_() {
    if (!bill || !bill.issued || bill.cancelled || bill.editing) return;
    if (!invMayEdit()) return;
    const v = k => escapeHtml(String(bill[k] == null ? '' : bill[k]));
    const sub = (bill.items || []).reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0), 0);
    const credit = !(bill.paid === '' || bill.paid == null);
    const r = await Swal.fire({
        title: 'تعديل بيانات الفاتورة ' + escapeHtml(bill.no), showCancelButton: true, confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38',
        html: `<div class="pos-fields" style="text-align:right">
            <label>إلى شركة<input id="qeTo" list="qiDl_to" autocomplete="off" value="${v('to')}"></label>
            <label>اسم الزبون<input id="qeCu" list="qiDl_customer" autocomplete="off" value="${v('customer')}"></label>
            <label>اسم الطبيب المعالج<input id="qeDo" list="qiDl_doctor" autocomplete="off" value="${v('doctor')}"></label>
            <label>تاريخ الفاتورة<input id="qeDt" type="date" max="${todayLocalISO()}" value="${v('date')}"></label>
            <label>ملاحظات<textarea id="qeNo" rows="2">${v('notes')}</textarea></label>
            <label>الخصم (د.ع)<input id="qeDi" type="number" inputmode="numeric" min="0" value="${v('discount')}"></label>
            <label>المبلغ المدفوع (د.ع)<input id="qePa" type="number" inputmode="numeric" min="0" value="${credit ? v('paid') : ''}" placeholder="اتركه فارغاً إن كانت الفاتورة مدفوعة كاملة"></label>
            ${['to', 'customer', 'doctor'].map(k => (typeof qiDl === 'function' ? qiDl(k) : '')).join('')}</div>
            <div style="margin-top:8px;font-size:.8rem;color:#64748b;text-align:right">لا يؤثر هذا التعديل على المواد ولا على المخزن. لتعديل المواد أو الكميات استعمل «تعديل الفاتورة».</div>`,
        preConfirm: () => {
            const g = id => document.getElementById(id), d = g('qeDi').value.trim(), pa = g('qePa').value.trim();
            const disc = d === '' ? 0 : parseFloat(d), paid = pa === '' ? null : parseFloat(pa);
            const dt = g('qeDt').value; if (!/^\d{4}-\d{2}-\d{2}$/.test(dt) || dt > todayLocalISO()) { Swal.showValidationMessage('تاريخ الفاتورة غير صالح (لا يجوز تاريخ مستقبلي)'); return false; }
            if (!(disc >= 0) || disc > sub) { Swal.showValidationMessage('الخصم يجب أن يكون بين صفر ومجموع الفاتورة'); return false; }
            if (paid !== null && !(paid >= 0)) { Swal.showValidationMessage('المبلغ المدفوع غير صالح'); return false; }
            const total = sub - disc, isCr = paid !== null && paid < total, cu = g('qeCu').value.trim();
            if (isCr && !cu) { Swal.showValidationMessage('اسم الزبون مطلوب للبيع الآجل'); return false; }
            if (userRole !== 'owner' && disc > (parseFloat(bill.discount) || 0) && typeof posLimits === 'function') { const L = posLimits(); if (disc > L.allow) { Swal.showValidationMessage(L.allow > 0 ? 'الخصم يتجاوز الحد المسموح' : 'لا يُسمح بخصم على هذه المواد'); return false; } }
            return { date: dt, to: g('qeTo').value.trim(), customer: cu, doctor: g('qeDo').value.trim(), notes: g('qeNo').value.trim(), disc, paid: isCr ? paid : null, total };
        }
    });
    if (!r.isConfirmed || !r.value) return;
    const o = r.value, fr = await invFresh(bill);
    if (fr && fr.cancelled) { await invAdoptFresh(bill, fr); lsSet(BILL_LS.draft, JSON.stringify(bill)); try { writeInvoiceFields(); updateIssuedUI(); } catch (e) { /* تجاهل */ } Swal.fire({ icon: 'warning', title: 'الفاتورة ملغاة', text: 'أُلغيت هذه الفاتورة من جهاز آخر، فلم يُحفظ التعديل.', confirmButtonColor: '#0f1c38' }); return; }
    const oldPaid = (bill.paid === '' || bill.paid == null) ? null : (parseFloat(bill.paid) || 0);
    if (o.date && o.date !== bill.date) { (bill.dateLog = bill.dateLog || []).push({ from: bill.date, to: o.date, at: new Date().toISOString() }); bill.date = o.date; }
    bill.to = o.to; bill.customer = o.customer; bill.doctor = fmtDoctor(o.doctor); bill.notes = o.notes; bill.discount = o.disc ? String(o.disc) : '';
    bill.paid = o.paid === null ? '' : String(o.paid);
    if (oldPaid !== null && o.paid !== null && Math.abs(o.paid - oldPaid) > 0.001) (bill.payments = bill.payments || []).push({ at: todayLocalISO(), amount: o.paid - oldPaid, adj: true });
    bill.editedAt = new Date().toISOString();
    try { qiRemember(); } catch (e) { /* تجاهل */ }
    lsSet(BILL_LS.draft, JSON.stringify(bill));
    await saveInvoiceRecord(bill);
    writeInvoiceFields(); renderInvoiceRows(); recalcInvoice(); updateIssuedUI();
    Swal.fire({ icon: 'success', title: 'حُفظت بيانات الفاتورة', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
}
async function cancelInvoiceEdit() {
    if (!(await askSure('إلغاء التعديل؟', 'ستضيع كل التغييرات غير المحفوظة على هذه الفاتورة.', 'إلغاء التعديل'))) return;
    cancelInvoiceEditNow();
}
function cancelInvoiceEditNow() {
    if (!billEditBase) { if (bill) bill.editing = false; updateIssuedUI(); billReturnGo(); return; }
    bill = billEditBase; billEditBase = null; bill.editing = false;
    lsSet(BILL_LS.draft, JSON.stringify(bill)); writeInvoiceFields(); renderInvoiceRows(); recalcInvoice();
    billReturnGo();
}
async function saveInvoiceEdit(doPrintAfter) {
    if (!bill || !bill.issued || !bill.editing) return;
    if (!invMayEdit()) return;
    readInvoiceFields();
    if (!bill.items.length) { Swal.fire({ icon: 'warning', title: 'القائمة فارغة', text: 'لا يمكن حفظ فاتورة بلا مواد. استعمل «إلغاء الفاتورة» بدلاً من ذلك.', confirmButtonColor: '#0f1c38' }); return; }
    if (billHasExpired()) return;
    const fr = await invFresh(billEditBase || bill);
    if (fr && (fr.cancelled || invStable(fr.deductedLines || []) !== invStable((billEditBase || bill).deductedLines || []))) {
        billEditBase = null; bill.editing = false; await invAdoptFresh(bill, fr);
        lsSet(BILL_LS.draft, JSON.stringify(bill)); try { writeInvoiceFields(); renderInvoiceRows(); recalcInvoice(); updateIssuedUI(); } catch (e) { /* تجاهل */ }
        Swal.fire({ icon: 'warning', title: fr.cancelled ? 'الفاتورة ملغاة' : 'الفاتورة معدَّلة من جهاز آخر', text: 'لم يُحفظ تعديلك حتى لا تتكرر حركة المخزون. حُدّثت الفاتورة بآخر نسخة، أعد التعديل إن لزم.', confirmButtonColor: '#0f1c38' });
        return;
    }
    const old = billEditBase || bill;
    const hadDeduct = !!old.deducted;
    const snaps = new Map(), snap = p => { if (!snaps.has(p.id)) snaps.set(p.id, { p, qty: p.qty, loose: p.loose, b: btSnapOf(p) }); };
    let lines = [], plan = [];
    if (hadDeduct) {
        restoreDeducted(old.deductedLines, snap);      // 1) إرجاع ما خُصم سابقاً
        plan = billPlan();                              // 2) خصم الفاتورة الجديدة
        plan.forEach(e => { snap(e.p); });
    }
    const short = plan.filter(e => e.short);
    if (short.length && !(await sgGate(short))) { snaps.forEach(s => { s.p.qty = s.qty; s.p.loose = s.loose; delete s.p._badd; btBack(s.p, s.b); }); return; }
    const r = await Swal.fire({ icon: 'question', title: 'حفظ تعديل الفاتورة ' + escapeHtml(bill.no) + '؟', html: `المبلغ الكلي: <b>${fmtNum(billTotals().total)} د.ع</b>` + (hadDeduct ? '<br>سيُصحَّح المخزن بالفرق عن الفاتورة السابقة.' : '') + (short.length ? `<div style="margin-top:10px;color:#b45309;font-weight:700;font-size:.85rem;">⚠️ كميات غير كافية:<br>${short.map(e => escapeHtml(e.p.name) + ' (المتوفر ' + stockLabel(e.p) + ')').join('<br>')}</div>` : ''), showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'حفظ', cancelButtonText: 'رجوع' });
    const rollback = () => { snaps.forEach(s => { s.p.qty = s.qty; s.p.loose = s.loose; delete s.p._badd; btBack(s.p, s.b); }); };
    if (!r.isConfirmed) { rollback(); return; }
    if (hadDeduct) {
        if (!writesAllowed()) { rollback(); return; }
        plan.forEach(e => { e.p.qty = e.to.qty; e.p.loose = e.to.loose; lines = lines.concat(e.lines); e.p._badd = (e.p._badd || []).concat(e.hints); });
        const ok = await saveProductsDelta([...snaps.values()].map(s => ({ p: s.p, dq: (parseInt(s.p.qty) || 0) - (parseInt(s.qty) || 0), dl: (parseInt(s.p.loose) || 0) - (parseInt(s.loose) || 0) })), { key: bill.id + ':edit:' + Date.now(), kind: 'edit', inv: bill.id, no: bill.no });
        if (!ok) { rollback(); renderAll(); return; }
        snaps.forEach(s => { const from = { qty: parseInt(s.qty) || 0, loose: parseInt(s.loose) || 0 }, to = { qty: parseInt(s.p.qty) || 0, loose: parseInt(s.p.loose) || 0 }; if (from.qty !== to.qty || from.loose !== to.loose) logAction('qty', s.p, [{ f: 'الكمية (تعديل فاتورة ' + bill.no + ')', from: stockTxt(s.p, from), to: stockTxt(s.p, to) }]); });
        renderAll();
    }
    billSnapCosts(old.items);
    bill.deducted = lines.length > 0; bill.deductedLines = lines;
    bill.editing = false; bill.editedAt = new Date().toISOString(); billEditBase = null;
    billSeqBump(bill.no);
    lsSet(BILL_LS.draft, JSON.stringify(bill));
    await saveInvoiceRecord(bill);
    updateIssuedUI(); renderInvoiceRows(); recalcInvoice();
    if (doPrintAfter) { billReturn = null; printInvoice(); }   // الطباعة تبقى في شاشة الفاتورة
    else { Swal.fire({ icon: 'success', title: 'حُفظ تعديل الفاتورة', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 }); billReturnGo(); }
    return true;
}
function billSeqBump(no) {
    const x = billSplitNo(no), k = billSeqKey(x.pre);
    if (x.n > (parseInt(lsGet(k)) || 0)) lsSet(k, String(x.n));
}

// ---------- إلغاء فاتورة وإرجاع الكميات ----------
// آخر نسخة من الفاتورة في السحابة (إن توفر اتصال): تمنع إرجاع/خصم المخزون مرتين عند الإلغاء أو التعديل من جهاز آخر بنسخة قديمة
async function invFresh(b) {
    try {
        if (!b || !b.id || typeof cloudReady !== 'function' || !cloudReady() || !navigator.onLine) return null;
        const s = await Promise.race([db.collection('pharmacy_invoices').doc(b.id).get({ source: 'server' }), new Promise((_, rej) => setTimeout(() => rej(new Error('timeout')), 5000))]);
        return s.exists ? s.data() : null;
    } catch (e) { return null; }
}
const invStable = v => JSON.stringify(v, (k, x) => (x && typeof x === 'object' && !Array.isArray(x)) ? Object.keys(x).sort().reduce((o, key) => (o[key] = x[key], o), {}) : x);   // مقارنة لا تتأثر بترتيب الحقول
async function invAdoptFresh(b, fr) {   // يحدّث النسخة المحلية بما في السحابة
    Object.assign(b, fr);
    try { await saveInvoiceRecord(b); } catch (e) { /* تجاهل */ }
}
// صلاحية البائع على فاتورة: يلزم تفعيلها من المدير وأن تكون فاتورته هو
function invCanOwn(b, perm) {
    if (userRole === 'owner') return true;
    return can(perm) && !!b && !!b.byUid && typeof currentUser !== 'undefined' && !!currentUser && b.byUid === ((window.__actAs && window.__actAs.uid) || currentUser.uid);
}
async function cancelInvoice(target) {
    const b = target || bill;
    if (!b || !b.issued || b.cancelled) return;
    if (!invCanOwn(b, 'cancelOwn')) { Swal.fire({ icon: 'info', title: 'لا يمكن إلغاء هذه الفاتورة', text: can('cancelOwn') ? 'هذه الفاتورة أصدرها مستخدم آخر. يلغيها صاحبها أو المدير.' : 'لا تملك صلاحية إلغاء الفواتير. راجع المدير.', confirmButtonColor: '#0f1c38' }); return; }
    const r = await Swal.fire({ icon: 'warning', title: 'إلغاء الفاتورة ' + escapeHtml(b.no) + '؟', text: b.deducted ? 'ستُرجَع الكميات المخصومة إلى المخزن.' : 'لم تُخصم كميات بهذه الفاتورة.', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'نعم، ألغِ', cancelButtonText: 'رجوع' });
    if (!r.isConfirmed) return;
    const h = Prog.start('إلغاء الفاتورة', { text: 'التحقق من الفاتورة...' });
    let ok = false;
    try { ok = await cancelInvoiceRun(b); } catch (e) { h.fail('تعذر إلغاء الفاتورة', String(e && e.message || e)); return; }
    if (ok) h.ok('أُلغيت الفاتورة'); else h.ok('تم');
}
async function cancelInvoiceRun(b) {   // تنفيذ الإلغاء بعد التأكيد؛ تُرجع true عند نجاح الإلغاء
    const fr = await invFresh(b);
    if (fr && fr.cancelled) {
        await invAdoptFresh(b, fr);
        if (b === bill) { lsSet(BILL_LS.draft, JSON.stringify(bill)); updateIssuedUI(); }
        if (currentBillTab !== 'new') billTab(currentBillTab);
        Swal.fire({ icon: 'info', title: 'الفاتورة ملغاة مسبقاً', text: 'أُلغيت من جهاز آخر وأُرجعت كمياتها إلى المخزن، فلم تُرجَع مرة ثانية.', confirmButtonColor: '#0f1c38' });
        return false;
    }
    if (fr) { b.deducted = fr.deducted; b.deductedLines = fr.deductedLines; }   // نعتمد أحدث خصم مسجّل
    if (b.deducted && (b.deductedLines || []).length) {
        if (!writesAllowed()) return false;
        const touched = new Map();
        (b.deductedLines || []).forEach(l => {
            const p = products.find(x => x.id === l.pid); if (!p) return;
            if (!touched.has(p.id)) touched.set(p.id, { p, from: { qty: parseInt(p.qty) || 0, loose: parseInt(p.loose) || 0, b: btSnapOf(p) } });
            if (l.unit === 'part' && hasRetail(p)) {
                const tot = totalParts(p) + l.n, sc = subCountOf(p);
                p.qty = Math.floor(tot / sc); p.loose = tot % sc;
            } else p.qty = (parseInt(p.qty) || 0) + l.n;
            if (l.exp !== undefined && !l.over && (p.bt || !getBatches(p).some(x => x.legacy))) p._badd = (p._badd || []).concat([{ e: l.exp, pr: l.pr, q: l.unit === 'part' ? 0 : l.n, l: l.unit === 'part' ? l.n : 0 }]);
        });
        const _cop = { key: b.id + ':cancel', kind: 'cancel', inv: b.id, no: b.no };
        const ok = await saveProductsDelta([...touched.values()].map(e => ({ p: e.p, dq: (parseInt(e.p.qty) || 0) - e.from.qty, dl: (parseInt(e.p.loose) || 0) - e.from.loose })), _cop);
        if (!ok) { touched.forEach(e => { e.p.qty = e.from.qty; e.p.loose = e.from.loose; delete e.p._badd; btBack(e.p, e.from.b); }); renderAll(); return false; }
        if (_cop.already) { touched.forEach(e => { delete e.p._badd; btBack(e.p, e.from.b); }); renderAll(); Swal.fire({ icon: 'info', title: 'أُرجعت كميات هذه الفاتورة مسبقاً', text: 'لن تتكرر الكميات في المخزن.', confirmButtonColor: '#0f1c38' }); }
        else touched.forEach(e => logAction('qty', e.p, [{ f: 'الكمية (إلغاء فاتورة ' + b.no + ')', from: stockTxt(e.p, e.from), to: stockTxt(e.p, { qty: parseInt(e.p.qty) || 0, loose: parseInt(e.p.loose) || 0 }) }]));
        renderAll();
    }
    b.cancelled = true; b.cancelledAt = todayLocalISO();
    await saveInvoiceRecord(b);
    if (b === bill) { lsSet(BILL_LS.draft, JSON.stringify(bill)); updateIssuedUI(); }
    if (currentBillTab !== 'new') billTab(currentBillTab);
    return true;
}

// حذف نهائي لفاتورة ملغاة فقط (لا يمكن التراجع عنه)؛ الكميات أُرجعت أصلاً عند الإلغاء
async function deleteInvoicePermanently(id, approved) {   // approved: موافقة المدير على طلب حذف (التأكيد أُخذ في نافذة الطلبات)
    id = id || (bill && bill.id);
    const b = billAll.find(x => x.id === id) || (bill && bill.id === id ? bill : null);
    if (b && !invCanOwn(b, 'deleteOwn') && typeof userRole !== 'undefined' && userRole !== 'owner' && can('deleteOwn') && b.cancelled) { await invDelReqAsk(b); return; }
    if (b && !invCanOwn(b, 'deleteOwn')) { Swal.fire({ icon: 'info', title: 'لا يمكن حذف هذه الفاتورة', text: can('deleteOwn') ? 'هذه الفاتورة أصدرها مستخدم آخر.' : 'لا تملك صلاحية حذف الفواتير. راجع المدير.', confirmButtonColor: '#0f1c38' }); return; }
    if (!b || !b.cancelled) { Swal.fire({ icon: 'info', title: 'الحذف النهائي للفواتير الملغاة فقط', text: 'ألغِ الفاتورة أولاً ثم احذفها.', confirmButtonColor: '#0f1c38' }); return; }
    if (!approved) {
        const r = await Swal.fire({ icon: 'warning', title: 'حذف الفاتورة ' + escapeHtml(b.no || '') + ' نهائياً؟', html: 'ستُحذف من هذا الجهاز ومن السحابة ولا يمكن استرجاعها.<br>لا يتأثر المخزون ولا حسابات المبيعات (فهي ملغاة أصلاً).', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'احذف نهائياً', cancelButtonText: 'تراجع' });
        if (!r.isConfirmed) return;
    }
    if (cloudReady() && !navigator.onLine && !persistenceOn) { Swal.fire({ icon: 'error', title: 'لا يوجد اتصال', text: 'الحذف النهائي يحتاج اتصالاً حتى لا تعود الفاتورة من السحابة.', confirmButtonColor: '#0f1c38' }); return; }
    await trashPut('invoice', b);   // نسخة في سلة المحذوفات
    const hd = Prog.start('حذف الفاتورة', { text: 'جارٍ الحذف من كل الأجهزة...' });
    try {
        if (cloudReady()) await invTombPush(b);   // حذف ناعم: يصل كل الأجهزة كأي تعديل ولا يُحيى من نسخة قديمة
        invTombAdd([b.id]);
        let list = []; try { list = JSON.parse(lsGet(BILL_LS.list)) || []; } catch (e) { list = []; }
        lsSet(BILL_LS.list, JSON.stringify(list.filter(x => x.id !== b.id)));
        billAll = billAll.filter(x => x.id !== b.id); try { if (typeof InvDB !== 'undefined') InvDB.del(b.id); } catch (e) { /* تجاهل */ }
        // الحذف النهائي يشمل كل النسخ المحلية حتى لا تعود الفاتورة من الذاكرات المؤقتة
        [INV_CK].forEach(k => { try { const raw = lsGet(k); if (!raw) return; const o = JSON.parse(raw); if (Array.isArray(o)) lsSet(k, JSON.stringify(o.filter(x => x && x.id !== b.id))); else if (o && Array.isArray(o.inv)) { o.inv = o.inv.filter(x => x && x.id !== b.id); lsSet(k, JSON.stringify(o)); } } catch (e) { /* تجاهل */ } });
        if (bill && bill.id === b.id) { bill = emptyInvoice(); lsSet(BILL_LS.draft, JSON.stringify(bill)); }
        billTab(currentBillTab === 'new' ? 'issued' : (currentBillTab || 'issued'));
        hd.ok('حُذفت الفاتورة نهائياً');
    } catch (e) { hd.fail('تعذر الحذف', (e && (e.code === 'permission-denied' ? 'لا تملك صلاحية حذف هذه الفاتورة على السحابة.' : e.message)) || String(e)); }
}

// موظف يملك صلاحية الحذف لكن الفاتورة لمستخدم آخر: يُرسل طلباً يوافق عليه المدير
async function invDelReqAsk(b) {
    if (b.delReq) { Swal.fire({ icon: 'info', title: 'الطلب مرسل مسبقاً', text: 'هذه الفاتورة بانتظار موافقة المدير على الحذف.' }); return; }
    const r = await Swal.fire({ icon: 'question', title: 'طلب حذف الفاتورة ' + escapeHtml(b.no || ''), text: 'هذه الفاتورة أصدرها مستخدم آخر. سيصل المدير طلب الحذف ويقرر الموافقة عليه.', showCancelButton: true, confirmButtonText: 'إرسال الطلب', cancelButtonText: 'تراجع' });
    if (!r.isConfirmed) return;
    const h = Prog.start('إرسال الطلب', { text: 'جارٍ الإرسال إلى المدير...' });
    try { await invDelReqPush(b); b.delReq = { by: (typeof userName !== 'undefined' && userName) || '', at: trustedISO() }; h.ok('أُرسل طلب الحذف إلى المدير'); }
    catch (e) { h.fail('تعذر إرسال الطلب', (e && (e.code === 'permission-denied' ? 'لا تملك صلاحية إرسال الطلب.' : e.message)) || ''); }
}
// ---------- أرشيف الفواتير ----------
function invRemaining(b) {
    if (!b.issued || b.cancelled || b.paid === '' || b.paid == null) return 0;
    const sub = (b.items || []).reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0), 0);
    const disc = Math.min(Math.max(parseFloat(b.discount) || 0, 0), sub);
    return Math.max(sub - disc - (parseFloat(b.paid) || 0), 0);
}
function invTotalOf(b) {
    const sub = (b.items || []).reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0), 0);
    return sub - Math.min(Math.max(parseFloat(b.discount) || 0, 0), sub);
}
async function saveInvoiceRecord(b, opt) {   // opt.pay: دفعة جديدة (pid) تُرسل كتحديث حقلي بدل إعادة كتابة الفاتورة كلها
    if (b && invTombHas(b.id)) return;   // فاتورة محذوفة (وصل حذفها من جهاز آخر): لا تُحيى بكتابة قديمة
    const rec = JSON.parse(JSON.stringify({ ...b, total: invTotalOf(b) }));
    if (!rec.byUid && typeof currentUser !== 'undefined' && currentUser) { rec.byUid = (window.__actAs && window.__actAs.uid) || currentUser.uid; rec.by = (typeof userName !== 'undefined' && userName) || (userRole === 'owner' ? 'المدير' : ''); }
    let list = [];
    try { list = JSON.parse(lsGet(BILL_LS.list)) || []; } catch (e) { list = []; }
    list = list.filter(x => x.id !== rec.id); list.unshift(rec);
    {   // آخر 300 فاتورة، ولا تُسقَط من القائمة المحلية فاتورة لم يتأكد وصولها للسحابة بعد (قد تتجاوز 300 عند عمل طويل بلا اتصال)
        let sent = {}; try { sent = JSON.parse(lsGet(INV_SENT_K)) || {}; } catch (e) { sent = {}; }
        const keepOld = list.slice(300).filter(x => x && x.id && x.issued && sent[x.id] !== invSig(x));
        lsSet(BILL_LS.list, JSON.stringify(list.slice(0, 300).concat(keepOld)));
    }
    billAll = billAll.filter(x => x.id !== rec.id); billAll.unshift(rec); try { if (typeof InvDB !== 'undefined') InvDB.touch(rec.id); if (typeof invDbSave === 'function') invDbSave(); if (typeof exOpenFlag !== 'undefined' && exOpenFlag && ['need', 'need2', 'xf'].includes(exTab)) exRender(); } catch (e) { /* تجاهل */ }
    try { if (window.WA && WA.tapRecord) WA.tapRecord('invoice', rec); } catch (e) { /* تجاهل */ }
    if (window.LAN && LAN.active()) { LAN.captureRecord('invoice', rec); return; }
    if (opt && opt.pay) invPayQAdd(rec.id, opt.pay);   // تبقى في الطابور حتى يؤكَّد وصولها
    if (cloudReady() && (navigator.onLine || persistenceOn)) {
        if (opt && opt.pay) {
            try { const r = await invPayPush(rec.id, opt.pay); if (r === 'ok') invPayQDone(opt.pay.pid); else setTimeout(invPayRetry, 6000); }
            catch (e) {
                if (e && e.code === 'not-found') { try { const r2 = await fsSet(db.collection('pharmacy_invoices').doc(rec.id), rec); if (r2 === 'ok') invPayQDone(opt.pay.pid); } catch (e2) { window.INV_PAYERR = (e2 && (e2.code || e2.message)) || 'خطأ'; } }
                else { window.INV_PAYERR = (e && (e.code || e.message)) || 'خطأ'; setTimeout(invPayRetry, 2500); lsSet('diwanNeedsPush', '1'); try { syncRefresh(); } catch (x) { /* تجاهل */ } }
            }
            return;
        }
        try { await fsSet(db.collection('pharmacy_invoices').doc(rec.id), rec); setTimeout(invCheckUnsent, 7000); }
        catch (e) { window.INV_ERR = (e && (e.code || e.message)) || 'خطأ'; setTimeout(invCheckUnsent, 1500); lsSet('diwanNeedsPush', '1'); Swal.fire({ icon: 'warning', title: 'حُفظت الفاتورة على هذا الجهاز فقط', text: 'أضف قاعدة pharmacy_invoices إلى قواعد Firestore لتُحفظ في السحابة أيضاً. ستُعاد المحاولة تلقائياً.', confirmButtonColor: '#0f1c38' }); }
    } else lsSet('diwanNeedsPush', '1');
}
// ---------- إعادة إرسال ما حُفظ محلياً فقط + ترقيم فريد ----------
function billKnownNos(exceptId) { const m = new Map(); (billAll || []).concat((() => { try { return JSON.parse(lsGet(BILL_LS.list)) || []; } catch (e) { return []; } })()).forEach(x => { if (x && x.issued && x.id !== exceptId && x.no) m.set(String(x.no), x.id); }); return m; }
function billEnsureUniqueNo() {
    if (!bill.issued && !String(bill.no || '').startsWith(billPrefix())) bill.no = nextInvoiceNumber();   // مسودة برقم قديم أو من مستخدم/جهاز آخر
    const known = billKnownNos(bill.id);
    let guard = 0;
    while (known.has(String(bill.no)) && guard++ < 500) {
        const x = billSplitNo(bill.no);
        bill.no = x.pre + String(x.n + 1).padStart(4, '0');
    }
    if ($b('billNo')) $b('billNo').value = bill.no;
}
function billDuplicateNumbers() {
    const seen = new Map(), dup = new Set();
    (billAll || []).forEach(x => { if (!x || !x.issued || x.cancelled || !x.no) return; if (seen.has(x.no) && seen.get(x.no) !== x.id) dup.add(x.no); else seen.set(x.no, x.id); });
    return [...dup];
}
// ---------- «فواتيره فقط»: موظف يحدده المدير لا يرى إلا الفواتير التي أصدرها بنفسه ----------
const invMyUid = () => (window.__actAs && window.__actAs.uid) || (typeof currentUser !== 'undefined' && currentUser && currentUser.uid) || '';
const invOwnOnly = () => typeof userRole !== 'undefined' && userRole !== 'owner' && can('ownInv') && !can('customers');   // صلاحية الزبائن تعني رؤية الآجل لكل الفواتير فتُستثنى
function invScope(arr) {
    if (!invOwnOnly()) return arr;
    let ids = new Set(); try { ids = new Set((JSON.parse(lsGet(BILL_LS.list)) || []).map(x => x && x.id)); } catch (e) { /* تجاهل */ }
    const me = invMyUid(); return arr.filter(b => b && (b.byUid === me || ids.has(b.id)));
}
async function invOwnCloud() { return db.collection('pharmacy_invoices').where('byUid', '==', invMyUid()).get(); }
// فاتورة وصلت السحابة سابقاً (diwanInvSent) ثم اختفت منها = حُذفت من جهاز آخر (المدير): نُزيل نسختها المحلية بعد حفظ نسخة في سلة المحذوفات.
// لا نمسّ ما لم يصل السحابة قط (غير المرفوعة) ولا ما هو قيد الإصدار، ولا نعمل إلا على لقطة كاملة من السيرفر.
function invDropRemoteDeleted(cloudIds, map, minDate, byDate, onlyUid) {
    // minDate: حد نافذة اللقطة (يُستثنى ما يساوي الحد لأن limit قد يقطع فواتير بنفس التاريخ)؛ byDate: اللقطة مرتبة بالحقل date (فواتير بلا date لا تظهر فيها)؛ onlyUid: لا نمسّ فواتير غير هذا المستخدم
    try {
        let list = JSON.parse(lsGet(BILL_LS.list)) || [], sent = {}; try { sent = JSON.parse(lsGet(INV_SENT_K)) || {}; } catch (e) { sent = {}; }
        const infl = window.__inflightIds || new Set();
        const gone = list.filter(r => r && r.id && r.issued && sent[r.id] && !cloudIds.has(r.id) && !infl.has(r.id) && !(r.syncIssue)
            && (!onlyUid || r.byUid === onlyUid) && (!byDate || !!r.date) && (!minDate || String(r.date || '') > minDate));
        if (!gone.length) return 0;
        const dropped = [];
        gone.forEach(r => {   // لا تُزال فاتورة قبل التأكد أن نسختها صارت في سلة المحذوفات المحلية
            try { trashPut('invoice', r); } catch (e) { /* تجاهل */ }
            let ok = false; try { ok = (JSON.parse(lsGet(LS_TRASH)) || []).some(x => x && x.id === 'invoice_' + r.id); } catch (e) { ok = false; }
            if (ok) dropped.push(r);
        });
        if (!dropped.length) return 0;
        const ids = new Set(dropped.map(r => r.id));
        dropped.forEach(r => { delete sent[r.id]; if (map) map.delete(r.id); try { if (typeof InvDB !== 'undefined') InvDB.del(r.id); } catch (e) { /* تجاهل */ } });
        list = JSON.parse(lsGet(BILL_LS.list)) || [];   // إعادة قراءة فورية قبل الكتابة (لا نطمس فاتورة حُفظت للتو)
        lsSet(BILL_LS.list, JSON.stringify(list.filter(r => !ids.has(r.id)))); lsSet(INV_SENT_K, JSON.stringify(sent));
        try { const raw = lsGet(INV_CK); if (raw) { const o = JSON.parse(raw); if (Array.isArray(o)) lsSet(INV_CK, JSON.stringify(o.filter(x => x && !ids.has(x.id)))); } } catch (e) { /* تجاهل */ }
        billAll = (billAll || []).filter(x => !ids.has(x.id));
        try { Swal.fire({ icon: 'info', title: 'أُزيلت ' + dropped.length + ' فاتورة حُذفت من جهاز آخر', text: dropped.slice(0, 5).map(r => r.no || '').join('، ') + ' — نسخها محفوظة في سلة المحذوفات.', toast: true, position: 'bottom', showConfirmButton: false, timer: 4500 }); } catch (e) { /* تجاهل */ }
        return dropped.length;
    } catch (e) { return 0; }
}
// مزامنة يدوية لمستخدم غير المالك بصلاحيات تتجاوز «فواتيري فقط»: فواتيره التي حُذفت من جهاز آخر (المدير) تُزال محلياً أيضاً (استعلام byUid كامل من السيرفر)
async function invReconcileOwn() {
    if (!cloudReady() || !navigator.onLine || typeof userRole === 'undefined' || userRole === 'owner' || invOwnOnly()) return 0;
    const snap = await invOwnCloud(); if (snap.metadata && snap.metadata.fromCache) return 0;
    const ids = new Set(); snap.forEach(d => { const x = d.data(); if (x && x.id) ids.add(x.id); });
    return invDropRemoteDeleted(ids, null, '', false, invMyUid());
}
async function pushLocalInvoices() {
    if (!cloudReady()) return 0;
    let local = []; try { local = JSON.parse(lsGet(BILL_LS.list)) || []; } catch (e) { return 0; }
    if (!local.length) return 0;
    let cloud = new Map();
    const snap = invOwnOnly() ? await invOwnCloud() : await db.collection('pharmacy_invoices').orderBy('issuedTs', 'desc').limit(300).get();
    snap.forEach(d => { const x = d.data(); if (x && x.id) cloud.set(x.id, x); });
    let n = 0, sent = {}; try { sent = JSON.parse(lsGet(INV_SENT_K)) || {}; } catch (e) { sent = {}; }
    const complete = (invOwnOnly() || snap.size < 300) && !(snap.metadata && snap.metadata.fromCache);
    for (const r of local) {
        const c = cloud.get(r.id);
        if (invTombHas(r.id)) continue;   // محذوفة: لا تُعاد
        if (c && c.deleted === true) { invTombAdd([r.id]); invKill([r.id]); continue; }
        if (!c && complete && sent[r.id]) continue;   // وصلت السحابة سابقاً ثم حُذفت من جهاز آخر: لا نُعيد رفعها (إحياء فاتورة محذوفة)
        const newer = !c || String(r.editedAt || r.cancelledAt || '') > String(c.editedAt || c.cancelledAt || '') || (!!r.cancelled && !c.cancelled);
        if (newer) { try { await fsSet(db.collection('pharmacy_invoices').doc(r.id), r); n++; } catch (e) { window.INV_ERR = (e && (e.code || e.message)) || 'خطأ'; } }
    }
    return n;
}
// فواتير السحابة (فواتير المستخدمين) تُحفظ محلياً في مفتاح مستقل diwanInvCloud (لا تُدمج في قائمة فواتير الجهاز حتى لا يُعاد رفع نسخة قديمة منها)
const INV_CK = 'diwanInvCloud';
function invStampOf(b) { return String((b && (b.editedAt || b.cancelledAt || b.issuedTs || b.issuedAt)) || ''); }
// هل نسخة الجهاز أحدث أو مساوية لنسخة السحابة؟ (لا نطمس دفعة أو إلغاءً أو تعديلاً وصل من جهاز آخر)
function invLocalWins(l, c) {
    if (!c) return true;
    if (c.cancelled && !l.cancelled) return false;
    const tl = invStampOf(l), tc = invStampOf(c);
    if (tl !== tc) return tl > tc;
    const nl = (l.payments || []).length, nc = (c.payments || []).length;
    if (nl !== nc) return nl > nc;
    return (Number(l.paid) || 0) >= (Number(c.paid) || 0);
}
function invReMergeOwn(map) { try { (JSON.parse(lsGet(BILL_LS.list)) || []).forEach(x => { if (x && x.id && !invTombHas(x.id) && invLocalWins(x, map.get(x.id))) map.set(x.id, x); }); [...map.keys()].forEach(k => { if (invTombHas(k)) map.delete(k); }); } catch (e) { /* تجاهل */ } }   // فواتير حُفظت على الجهاز أثناء انتظار تحميل السحابة؛ النسخة الأحدث هي التي تبقى
async function loadInvoices(ttl) {   // ttl: مهلة إعادة الجلب بالدقائق (الافتراضي 3، و0 يفرض الجلب)
    try { if (lsGet('diwanInvFix') !== '675') { lsDel('diwanFull_inv'); lsDel('diwanLd_inv'); lsSet('diwanInvFix', '675'); } } catch (e) { /* تجاهل */ }   // مرة واحدة: تحميل كامل بالاستعلام الجديد (بالتاريخ) بدل انتظار الدورة الكاملة كل 24 ساعة
    let cached = [], own = []; const hasCache = lsGet(INV_CK) != null;
    try { cached = (JSON.parse(lsGet(INV_CK)) || []).filter(x => x && x.id); } catch (e) { cached = []; }
    try { own = (JSON.parse(lsGet(BILL_LS.list)) || []).filter(x => x && x.id); } catch (e) { own = []; }
    const map = new Map();
    cached.forEach(x => map.set(x.id, x));   // ما حُمّل سابقاً من السحابة يبقى بعد إغلاق التطبيق
    (billAll || []).forEach(x => x && x.id && map.set(x.id, x));   // ما حُمّل سابقاً (مثل الأقدم من تاريخ) لا يُفقد عند التحديث
    own.forEach(x => { if (invLocalWins(x, map.get(x.id))) map.set(x.id, x); });
    if (invOwnOnly()) {   // استعلام واحد بشرط byUid (تفرضه القواعد)، بمهلة 10 دقائق، دون فهارس مركّبة
        let ids = new Set(own.map(x => x.id)); const me = invMyUid();
        [...map.keys()].forEach(k => { const x = map.get(k); if (!(x.byUid === me || ids.has(k))) map.delete(k); });
        let last = 0; try { last = +lsGet('diwanInvOwnAt') || 0; } catch (e) { /* تجاهل */ }
        if (cloudReady() && navigator.onLine && (ttl === 0 || window.__forceCloud > 0 || Date.now() - last > 10 * 60000)) {
            try { const snap = await invOwnCloud(), cids = new Set(); snap.forEach(d => { const x = d.data(); if (x && x.id) { invCloudApply(map, x); cids.add(x.id); } }); lsSet('diwanInvOwnAt', String(Date.now())); if (!(snap.metadata && snap.metadata.fromCache)) invDropRemoteDeleted(cids, map, '', false, me); } catch (e) { /* تجاهل */ }
        }
        invReMergeOwn(map);
        billAll = [...map.values()].sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt)));
        try { lsSet(INV_CK, JSON.stringify(billAll.slice(0, 300))); } catch (e) { /* تجاهل */ }
        return billAll;
    }
    // الترتيب بالتاريخ: كل فاتورة لها تاريخ، أما الفاتورة بلا issuedTs فكانت تُستبعد من الاستعلام
    if (cloudReady() && navigator.onLine) {
        try {
            const r1 = await cloudDelta('inv', 'pharmacy_invoices', map.size > 0 && hasCache, ttl == null ? 3 : ttl, 24, c => c.orderBy('date', 'desc').limit(300));
            if (r1) {
                const ids = new Set(); let minD = '9999';
                r1.snap.forEach(d => { const x = d.data(); if (x && x.id) { invCloudApply(map, x); ids.add(x.id); if (String(x.date || '') < minD) minD = String(x.date || ''); } });
                if (r1.full && !(r1.snap.metadata && r1.snap.metadata.fromCache)) invDropRemoteDeleted(ids, map, r1.snap.size < 300 ? '' : minD, true, invOwnOnly() ? invMyUid() : '');
                if (r1.full) { const ownIds = new Set(own.map(x => x.id)); cached.forEach(c => { if (!ids.has(c.id) && !ownIds.has(c.id) && (r1.snap.size < 300 || String(c.date || '') >= minD)) map.delete(c.id); }); }   // حُذفت من السحابة
                invReMergeOwn(map);
                billAll = [...map.values()].sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt)));
                try { lsSet(INV_CK, JSON.stringify(billAll.slice(0, 300))); lsSet('diwanInvAt', String(Date.now())); } catch (e) { /* تجاهل */ }
            }
        } catch (e) { /* تجاهل */ }
    }
    invReMergeOwn(map);
    billAll = [...map.values()].sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt)));
    try { invLiveEnsure(); } catch (e) { /* تجاهل */ }   // بعد أول تحميل ناجح: مستمع حي للمتغيّر فقط
    return billAll;
}
function invTimeOf(b) {   // وقت الإصدار بالتوقيت المحلي HH:MM (24 ساعة)، فارغ للفواتير القديمة المحفوظة بلا وقت
    const t = b && b.issuedTs; if (!t) return ''; const d = new Date(t); if (isNaN(d)) return '';
    return String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0');
}
function billCardHtml(b, extra) {
    const rem = invRemaining(b);
    const sk = invSyncKind(b);
    const tags = (b.cancelled ? '<em class="tg bad">ملغاة</em>' : '') + (rem > 0 ? `<em class="tg warn">آجل ${fmtNum(rem)}</em>` : '') + (sk === 'deduct' ? '<em class="tg bad">لم تنخصم من مخزن السحابة</em>' : sk === 'upload' ? '<em class="tg warn">لم تُرفع للسحابة</em>' : '');
    const ic = n => (window.AppIcons ? AppIcons.svg(n) : '');
    const bt = (fn, icon, t, cls) => `<button type="button" class="bc-b ${cls || ''}" onclick="${fn}" aria-label="${t}" title="${t}">${ic(icon)}</button>`;
    const acts = extra ? extra
        : bt(`prevOpenFor('${b.id}')`, 'eye', 'معاينة')
        + (b.issued && !b.cancelled ? bt(`billListEdit('${b.id}','items')`, 'pencil', 'تعديل') + bt(`billListEdit('${b.id}','data')`, 'file-pen', 'تعديل بيانات') : '')
        + (sk ? `<button type="button" class="bc-b" onclick="billTab('sync')"><span>معالجة</span></button>` : '')
        + (b.cancelled && invCanOwn(b, 'deleteOwn') ? bt(`deleteInvoicePermanently('${b.id}')`, 'trash', 'حذف نهائي', 'bill-danger') : '');
    return `<div class="bill-card bc2 ${b.cancelled ? 'cancelled' : ''}" data-bid="${escapeHtml(String(b.id))}">
        <div class="bill-card-main" onclick="billOpenSaved('${b.id}')">
            <div class="bc-top"><b dir="ltr">${escapeHtml(b.no || '')}</b>${tags}<span class="bc-amt">${fmtNum(invTotalOf(b))}<small>د.ع</small></span></div>
            <div class="bc-name">${escapeHtml(b.customer || 'بدون اسم')}</div>
            <small class="bc-meta">${escapeHtml(fmtDateDMY(b.date))}${invTimeOf(b) ? ' ' + '<bdi dir="ltr">' + invTimeOf(b) + '</bdi>' : ''} • ${(b.items || []).length} مادة${b.by ? ' • ' + escapeHtml(b.by) : ''}</small>
        </div>
        <div class="bc-acts">${acts}</div>
    </div>`;
}
const _bhs = new WeakMap();
function billHay(b) {   // نص البحث لكل فاتورة (مطبَّع كبحث المخزن) يُحسب مرة ويُعاد استعماله حتى تتغير الفاتورة
    const k = String(b.editedAt || '') + '|' + (b.items || []).length + '|' + (b.to || '') + (b.customer || ''); let c = _bhs.get(b); if (c && c.k === k) return c.h;
    const h = normSearch([b.no, b.to, b.customer, b.doctor, b.by, b.date, b.total].concat((b.items || []).map(l => l.name)).filter(x => x != null && x !== '').join(' ')); _bhs.set(b, { k, h }); return h;
}
let _bhT = 0;
function renderIssuedListSoon() { clearTimeout(_bhT); _bhT = setTimeout(renderIssuedList, 150); }
function renderIssuedList() {
    const qn = normSearch(($b('billListSearch').value || '').trim()), toks = qn ? qn.split(' ').filter(Boolean) : [];
    const arr = !toks.length ? billAll : billAll.filter(b => { const h = billHay(b); return toks.every(t => h.includes(t)); });   // كل كلمة مكتوبة يجب أن توجد في الفاتورة (بأي ترتيب)
    $b('billList').innerHTML = invDelReqBar() + arr.map(b => billCardHtml(b)).join('') || '<div class="bill-none">لا توجد فواتير صادرة بعد.</div>';
    const nt = document.getElementById('billOlderNote'); if (nt) nt.textContent = 'المعروض ' + arr.length + ' فاتورة' + (billAll.length >= 300 ? ' — القائمة الافتراضية آخر 300 فاتورة، ولعرض الأقدم اختر تاريخاً.' : '.');
}
function billListEdit(id, mode) {   // من بطاقة الفاتورة: تعديل المواد (شاشة البيع بوضع التعديل) أو تعديل البيانات السريع، دون المرور بفتح الفاتورة
    const b = billAll.find(x => x.id === id); if (!b) return;
    billReturn = { id, y: window.scrollY, q: ($b('billListSearch') || {}).value || '' };   // نقطة العودة: نفس الفاتورة ونفس مكان التمرير في الصادرة
    bill = JSON.parse(JSON.stringify(b));
    lsSet(BILL_LS.draft, JSON.stringify(bill));
    initBillEditor();   // يهيّئ المحرر المخفي الذي تقرأ منه شاشة البيع، دون تغيير التبويب الظاهر
    window.scrollTo(0, 0);
    if (mode === 'data') quickEditInvoice(); else { editIssuedInvoice(); if (!bill.editing) billReturnGo(); }
}
let billReturn = null;
function billReturnGo() {   // يعيد إلى تبويب الصادرة على نفس الفاتورة التي فُتح التعديل منها
    const r = billReturn; if (!r || !bill || bill.id !== r.id) return false;
    billReturn = null;
    try { if (typeof posClose === 'function' && typeof posOpenFlag !== 'undefined' && posOpenFlag) posClose(); } catch (e) { /* تجاهل */ }
    billTab('issued');
    const s = $b('billListSearch'); if (s) s.value = r.q;
    renderIssuedList();
    const fit = () => { window.scrollTo({ top: r.y, behavior: 'instant' }); const c = [...document.querySelectorAll('#billList [data-bid]')].find(e => e.dataset.bid === r.id); if (c) { const t = c.getBoundingClientRect(); if (t.top < 60 || t.bottom > window.innerHeight - 20) c.scrollIntoView({ block: 'center' }); } };
    fit(); setTimeout(fit, 120); setTimeout(fit, 400);
    return true;
}
async function billOpenSaved(id) {
    const b = billAll.find(x => x.id === id); if (!b) return;
    if (!(await invStashDraft())) return;   // سلة بيع غير مصدرة: تُعلَّق قبل فتح الفاتورة بدل أن تُمسح
    bill = JSON.parse(JSON.stringify(b));
    lsSet(BILL_LS.draft, JSON.stringify(bill));
    currentBillTab = 'issued';   // لا تُقرأ حقول المحرر فوق الفاتورة المفتوحة
    billTab('prev');   // فتح الفاتورة من الصادرة يدخل على تبويب المعاينة (العرض والطباعة)؛ التعديل من زر «تعديل» في البطاقة
    window.scrollTo(0, 0);
}
function renderDebt() {
    const arr = billAll.filter(b => invRemaining(b) > 0);
    const total = arr.reduce((s, b) => s + invRemaining(b), 0);
    $b('debtSummary').innerHTML = `<span>إجمالي الآجل</span><b>${fmtNum(total)} د.ع</b><small>${arr.length} فاتورة</small>`;
    $b('debtList').innerHTML = arr.map(b => billCardHtml(b, `<button type="button" class="bill-tb-btn bill-pay" onclick="payDebt('${b.id}')">تسديد</button>`)).join('') || '<div class="bill-none">لا توجد ديون 🎉</div>';
}
async function payDebt(id) {
    const b = billAll.find(x => x.id === id); if (!b) return;
    const rem = invRemaining(b);
    const r = await Swal.fire({ title: 'تسديد دفعة — ' + escapeHtml(b.no), html: `المتبقي: <b>${fmtNum(rem)} د.ع</b>`, input: 'number', inputValue: rem, inputAttributes: { min: 0, max: rem }, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'تسجيل الدفعة', cancelButtonText: 'إلغاء' });
    const amt = parseFloat(r && r.value);
    if (!r.isConfirmed || !(amt > 0)) return;
    const pay = Math.min(amt, rem);
    const pr = invNewPay(pay);
    b.paid = (parseFloat(b.paid) || 0) + pay;
    (b.payments = b.payments || []).push(pr);
    await saveInvoiceRecord(b, { pay: pr });
    if (bill && bill.id === b.id) bill = JSON.parse(JSON.stringify(b));
    renderDebt();
}

// ---------- التقارير ----------
let reportRange = 'today';
function setReportRange(r) { reportRange = r; document.querySelectorAll('#reportRange button').forEach(x => x.classList.toggle('active', x.dataset.r === r)); renderReport(); }
function reportInvoices() {
    const today = todayLocalISO();
    const d = new Date(); const ago = new Date(d.getTime() - 6 * 864e5);
    const weekStart = ago.getFullYear() + '-' + String(ago.getMonth() + 1).padStart(2, '0') + '-' + String(ago.getDate()).padStart(2, '0');
    return billAll.filter(b => b.issued && !b.cancelled && (reportRange === 'all' || (reportRange === 'today' && b.date === today) || (reportRange === 'week' && b.date >= weekStart) || (reportRange === 'month' && String(b.date).slice(0, 7) === today.slice(0, 7))));
}
function renderReport() {
    const arr = reportInvoices();
    let gross = 0, disc = 0, net = 0, owed = 0, cost = 0, costRev = 0, noCost = 0; const items = new Map(), days = new Map();
    arr.forEach(b => {
        const sub = (b.items || []).reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0), 0);
        const t = invTotalOf(b); gross += sub; disc += sub - t; net += t; owed += invRemaining(b);
        days.set(b.date, (days.get(b.date) || 0) + t);
        (b.items || []).forEach(it => { if (it.cost > 0) { const q = parseFloat(it.qty) || 0; cost += it.cost * q; costRev += q * (parseFloat(it.price) || 0) * (sub > 0 ? t / sub : 1); } else noCost++; });
        (b.items || []).forEach(it => { const k = (it.name || '—') + (it.unit === 'part' && billPartLbl(it) ? ' (' + billPartLbl(it) + ')' : ''); const e = items.get(k) || { q: 0, v: 0 }; e.q += parseFloat(it.qty) || 0; e.v += (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0); items.set(k, e); });
    });
    const top = [...items.entries()].sort((a, b) => b[1].v - a[1].v).slice(0, 10);
    const dayRows = [...days.entries()].sort((a, b) => b[0].localeCompare(a[0])).slice(0, 14);
    const maxDay = Math.max(1, ...dayRows.map(x => x[1]));
    $b('reportBody').innerHTML = `
        <div class="rep-cards">
            <div><span>الفواتير</span><b>${arr.length}</b></div>
            <div><span>صافي المبيعات</span><b>${fmtNum(net)}</b></div>
            <div><span>الخصومات</span><b>${fmtNum(disc)}</b></div>
            <div><span>الآجل</span><b>${fmtNum(owed)}</b></div>
            ${cost > 0 ? `<div class="rep-profit"><span>الربح التقديري</span><b>${fmtNum(costRev - cost)}</b></div>` : ''}
        </div>
        ${cost > 0 && noCost ? `<div class="bill-set-hint">الربح محسوب من المواد التي لها سعر شراء فقط (${noCost} سطر بلا سعر شراء).</div>` : (cost <= 0 ? `<div class="bill-set-hint">أضف «سعر الشراء» لأصنافك لتظهر أرباحك هنا.</div>` : '')}
        ${dayRows.length > 1 ? `<h4 class="rep-h">المبيعات اليومية</h4>` + dayRows.map(([d, v]) => `<div class="rep-bar"><span>${escapeHtml(fmtDateDMY(d))}</span><i style="width:${Math.max(4, Math.round(v / maxDay * 100))}%"></i><b>${fmtNum(v)}</b></div>`).join('') : ''}
        <h4 class="rep-h">الأكثر مبيعاً</h4>
        ${top.map(([n, e]) => `<div class="rep-row"><span dir="auto">${escapeHtml(n)}</span><small>× ${fmtNum(e.q)}</small><b>${fmtNum(e.v)}</b></div>`).join('') || '<div class="bill-none">لا مبيعات في هذه الفترة.</div>'}`;
}
function salesTodayTotal() { const t = todayLocalISO(); return billAll.filter(b => b.issued && !b.cancelled && b.date === t).reduce((s, b) => s + invTotalOf(b), 0); }

// ---------- طلب الشراء ----------
let poState = {};
const poExtra = new Set();   // أصناف أُضيفت يدوياً من صفحة التنبيهات
function poCandidates() { return products.filter(p => !p.arch && (!isInStock(p) || isLowStock(p) || poExtra.has(p.id))).sort((a, b) => (parseInt(a.qty) || 0) - (parseInt(b.qty) || 0) || String(a.brand).localeCompare(String(b.brand))); }
function renderPO() {
    const m = getInvMeta();
    $b('poPhLine').innerHTML = [escapeHtml(m.addr || ''), m.phone ? 'هاتف: <bdi dir="ltr">' + escapeHtml(m.phone) + '</bdi>' : ''].filter(Boolean).join('  |  ');
    $b('poDateTxt').innerText = fmtDateDMY(todayLocalISO());
    $b('poFoot').innerText = m.foot || '';
    $b('poSupplier').value = lsGet(BILL_LS.supplier) || '';
    const list = poCandidates();
    list.forEach(p => { if (!poState[p.id]) poState[p.id] = { on: true, qty: Math.max(getMinQty(p) * 2 - (parseInt(p.qty) || 0), 1) }; });
    $b('poRows').innerHTML = list.map(p => `
        <tr class="${poState[p.id].on ? '' : 'po-off'}">
            <td class="c-n no-print"><input type="checkbox" class="chk-real" ${poState[p.id].on ? 'checked' : ''} onchange="poToggle(${p.id}, this.checked)"></td>
            <td class="c-name"><b dir="ltr">${escapeHtml(p.name)}</b><small>${escapeHtml(p.brand || '')}</small></td>
            <td class="c-qty">${escapeHtml(stockLabel(p))}</td>
            <td class="c-qty has-pv"><input type="number" min="1" value="${poState[p.id].qty}" oninput="poQty(${p.id}, this.value)"><span class="bill-pv">${poState[p.id].qty}</span></td>
        </tr>`).join('') || `<tr><td colspan="4" class="bill-empty-row">لا توجد مواد ناقصة 🎉</td></tr>`;
}
function poToggle(id, on) { poState[id].on = on; renderPO(); }
function poQty(id, v) { poState[id].qty = Math.max(1, parseInt(v) || 1); const row = [...$b('poRows').querySelectorAll('input[type=number]')]; /* بدون إعادة رسم لتبقى لوحة المفاتيح */ }
function poSelectAll(on) { poCandidates().forEach(p => { poState[p.id].on = on; }); renderPO(); }
function poSaveSupplier() { lsSet(BILL_LS.supplier, $b('poSupplier').value); }
function poSelected() { return poCandidates().filter(p => poState[p.id] && poState[p.id].on).map(p => ({ p, qty: poState[p.id].qty })); }
function poPrint() {
    if (!poSelected().length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد محددة', confirmButtonColor: '#0f1c38' }); return; }
    document.querySelectorAll('#poRows tr').forEach((tr, i) => { const inp = tr.querySelector('input[type=number]'); const pv = tr.querySelector('.bill-pv'); if (inp && pv) pv.innerText = inp.value; });
    doPrint('billPane-po');
}
function poShareWhatsApp() {
    const sel = poSelected();
    if (!sel.length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد محددة', confirmButtonColor: '#0f1c38' }); return; }
    const sup = ($b('poSupplier').value || '').trim();
    const txt = `طلب شراء — صيدلية الديوان${sup ? '\nإلى: ' + sup : ''}\n${fmtDateDMY(todayLocalISO())}\n\n` + sel.map((x, i) => `${i + 1}) ${x.p.name}${x.p.brand ? ' (' + x.p.brand + ')' : ''} × ${x.qty}`).join('\n');
    window.open('https://wa.me/?text=' + encodeURIComponent(txt), '_blank');
}

// تحميل الفواتير الأقدم من تاريخ يختاره المدير (القائمة الافتراضية آخر 300 فاتورة فقط)
async function billLoadOlder() {
    const inp = document.getElementById('billOlderFrom'), from = inp && inp.value;
    if (!from) { Swal.fire({ icon: 'info', title: 'اختر التاريخ أولاً', toast: true, position: 'top', showConfirmButton: false, timer: 1600 }); return; }
    const h = Prog.start('تحميل الفواتير', { text: 'من ' + fmtDateDMY(from) + '...' });
    try { await invEnsureSince(from); renderIssuedList(); h.ok('تم التحميل'); } catch (e) { h.fail('تعذر التحميل', e && e.message); }
}

// ---------- فواتير لم تصل للسحابة: عدّاد وإعادة إرسال وتشخيص ----------
window.INV_UNSENT = [];
const INV_SENT_K = 'diwanInvSent';
const invSig = r => String(r.editedAt || r.cancelledAt || r.issuedTs || '') + '|' + (r.cancelled ? 1 : 0);
let invChecking = false;
async function invCheckUnsent() {
    if (invChecking || typeof IS_ADMIN_PAGE === 'undefined' || !IS_ADMIN_PAGE || !cloudReady() || !navigator.onLine || usagePaused || (typeof recvOnly === 'function' && recvOnly())) return;   // الاستقبال فقط: لا فواتير لترسل
    invChecking = true;
    try {
        let list = []; try { list = JSON.parse(lsGet(BILL_LS.list)) || []; } catch (e) { list = []; }
        let sent = {}; try { sent = JSON.parse(lsGet(INV_SENT_K)) || {}; } catch (e) { sent = {}; }
        const cand = list.filter(r => r && r.id && r.issued && sent[r.id] !== invSig(r)).slice(0, 40);
        const bad = []; let firstErr = '';
        for (const r of cand) {
            try {
                const d = await Promise.race([db.collection('pharmacy_invoices').doc(r.id).get({ source: 'server' }), new Promise((_, rej) => setTimeout(() => rej(new Error('timeout')), 6000))]);
                const c = d.exists ? d.data() : null;
                if (c && invSig(c) >= invSig(r)) sent[r.id] = invSig(r); else bad.push(r);
            } catch (e) { if (!firstErr) firstErr = (e && (e.code || e.message)) || 'خطأ'; bad.push(r); }
        }
        const keep = {}; list.forEach(r => { if (sent[r.id]) keep[r.id] = sent[r.id]; });
        lsSet(INV_SENT_K, JSON.stringify(keep));
        window.INV_UNSENT = bad.map(r => ({ id: r.id, no: r.no, total: invTotalOf(r) }));
        if (firstErr) window.INV_ERR = firstErr;
        if (!bad.length) window.INV_ERR = '';
        syncRefresh();
    } finally { invChecking = false; }
}
function invUnsentHtml() {
    const u = window.INV_UNSENT || []; if (!u.length) return '';
    const e = String(window.INV_ERR || '');
    const hint = /permission|denied/i.test(e) ? 'قواعد Firestore ترفض حفظ الفواتير: انشر آخر نسخة من firestore.rules وتأكد أن صلاحية «المبيعات» مفعّلة لهذا المستخدم.' : /timeout|unavailable|network/i.test(e) ? 'الاتصال ضعيف أو متقطع.' : e ? 'سبب الخطأ: ' + escapeHtml(e) : '';
    return `<div class="ss-warn"><b>${fmtNum(u.length)} فاتورة لم تصل إلى السحابة</b> (محفوظة على هذا الجهاز فقط):<br>${u.slice(0, 12).map(x => escapeHtml(String(x.no)) + ' (' + fmtNum(x.total) + ')').join('، ')}${u.length > 12 ? ' ...' : ''}${hint ? '<br><small>' + hint + '</small>' : ''}<br><button type="button" class="ss-link" style="margin-top:8px" onclick="Swal.close();invResendUnsent()">إعادة إرسال الفواتير الآن</button></div>`;
}
async function invResendUnsent() {
    if (!writesAllowed() || !cloudReady()) return;
    const h = Prog.start('إعادة إرسال الفواتير', { text: 'جارٍ الإرسال...', indeterminate: false });
    let list = []; try { list = JSON.parse(lsGet(BILL_LS.list)) || []; } catch (e) { list = []; }
    const ids = new Set((window.INV_UNSENT || []).map(x => x.id)); const todo = list.filter(r => ids.has(r.id));
    let ok = 0, err = '';
    for (let i = 0; i < todo.length; i++) {
        try { await fsSet(db.collection('pharmacy_invoices').doc(todo[i].id), todo[i]); ok++; } catch (e) { err = (e && (e.code || e.message)) || 'خطأ'; }
        h.tick(i + 1, todo.length, fmtNum(i + 1) + ' من ' + fmtNum(todo.length));
    }
    if (err) window.INV_ERR = err;
    await invCheckUnsent();
    const left = (window.INV_UNSENT || []).length;
    left ? h.fail('تعذّر إرسال ' + fmtNum(left) + ' فاتورة', window.INV_ERR || '') : h.ok('وصلت كل الفواتير (' + fmtNum(ok) + ')');
}
window.addEventListener('online', () => setTimeout(invCheckUnsent, 3000));
setTimeout(invCheckUnsent, 9000);
setInterval(invCheckUnsent, 5 * 60000);

// ---------- دفتر الإصدار: يبقى حتى يُؤكَّد إرسال الخصم للسحابة ----------
function invInflight(id, on) { const s = window.__inflightIds || (window.__inflightIds = new Set()); if (on) s.add(id); else s.delete(id); }
function invIssuingJ() { try { return JSON.parse(lsGet('diwanIssuing') || 'null'); } catch (e) { return null; } }
function invIssuingQ() { try { return JSON.parse(lsGet('diwanIssuingQ') || '[]') || []; } catch (e) { return []; } }
function invIssuingQueuePush(j) { const q = invIssuingQ().filter(x => x && x.bill && x.bill.id !== j.bill.id); q.push(j); try { lsSet('diwanIssuingQ', JSON.stringify(q)); } catch (e) { /* تجاهل */ } }
function invIssuingClear() {   // يمسح الدفتر الحالي ويُحيي التالي من الطابور إن وُجد
    lsDel('diwanIssuing');
    const q = invIssuingQ(); if (q.length) { const nx = q.shift(); try { lsSet('diwanIssuingQ', JSON.stringify(q)); lsSet('diwanIssuing', JSON.stringify(nx)); } catch (e) { /* تجاهل */ } setTimeout(invRecoverIssuing, 800); }
}
function invHaveBill(id) {
    if ((billAll || []).some(x => x.id === id)) return true;
    try { return (JSON.parse(lsGet(BILL_LS.list)) || []).some(x => x && x.id === id); } catch (e) { return false; }
}
function invIssuingDone(id, ok) {
    const j = invIssuingJ(); if (!j || !j.bill || j.bill.id !== id) return;
    if (ok) { invIssuingClear(); return; }
    j.tries = (j.tries || 0) + 1; j.err = (window.__lastWriteErr && window.__lastWriteErr.code) || j.err || ''; try { lsSet('diwanIssuing', JSON.stringify(j)); } catch (e) { /* تجاهل */ }   // فشل: يعيد invRecoverIssuing المحاولة
}
async function invIssuingApply(j, force) {   // يرسل خصم الفاتورة (بنفس مفتاح العملية) ويرجع true عند النجاح
    const b = j.bill, ents = [], undo = [];
    (j.ents || []).forEach(x => {
        const p = products.find(q => String(q.id) === String(x.pid)); if (!p) return;
        let la = false;
        if (force || (parseInt(p.qty) || 0) !== x.tq || (parseInt(p.loose) || 0) !== x.tl) { la = true; undo.push([p, p.qty, p.loose]); p.qty = (parseInt(p.qty) || 0) + x.dq; p.loose = (parseInt(p.loose) || 0) + x.dl; }   // الأثر المحلي غير مطبّق: نطبّقه ليتطابق مع مسار البيع العادي
        ents.push({ p, dq: x.dq, dl: x.dl, la });   // la=false: الأثر مطبَّق سابقاً، فلا يُعكس إن كانت العملية موجودة في السحابة
    });
    const _op = { key: b.id + ':sale', kind: 'sale', inv: b.id, no: b.no, retry: true };
    let ok = ents.length ? await saveProductsDelta(ents, _op) : true;
    if (ok && ents.length && _op.pending) return 'pending';   // العملية موجودة في الطابور المحلي فقط: لم تُؤكَّد من الخادم بعد
    if (!ok) undo.forEach(u => { u[0].qty = u[1]; u[0].loose = u[2]; });
    if (ok && ents.length && _op.committed && !_op.already) {   // لا نعتبرها ناجحة عند القبول المحلي فقط: ننتظر تأكيد الخادم (مهلة 20 ثانية، وبعدها تبقى «معلّقة» ويُكمل الدفتر لاحقاً)
        const c = await Promise.race([Promise.resolve(_op.committed).then(() => 'ok', () => 'rej'), new Promise(r => setTimeout(() => r('pending'), 20000))]);
        if (c === 'rej') { ok = false; undo.forEach(u => { u[0].qty = u[1]; u[0].loose = u[2]; }); }
        else if (c === 'pending') return 'pending';
    }
    return ok === 'pending' ? 'pending' : !!ok;
}
async function invRecoverIssuing() {
    if (window.__invRec) return;
    const j = invIssuingJ(); if (!j || !j.bill || !j.bill.id) return;
    if (window.__inflightIds && window.__inflightIds.has(j.bill.id)) return;   // الإرسال الأصلي ما زال جارياً
    if (!products || !products.length || typeof currentUser === 'undefined' || !currentUser || typeof saveProductsDelta !== 'function') return;   // ننتظر جاهزية الدخول والمخزن
    window.__invRec = true;
    try {
        try { if (typeof InvDB !== 'undefined' && InvDB.ready) await InvDB.ready(); } catch (e) { /* تجاهل */ }
        const b = j.bill, have = invHaveBill(b.id);
        if ((j.tries || 0) >= 3) {   // تعذّر الإرسال مراراً (غالباً رفض صلاحيات): نوقف ونُنبّه مرة واحدة
            invIssuingClear();
            {   // نحفظ الفاتورة نفسها (إن لم تكن محفوظة) مع علامة الفشل حتى تظهر في تبويب «لم تُزامن» ولا تضيع
                let rec = (billAll || []).find(x => x.id === b.id); if (!rec) { try { rec = (JSON.parse(lsGet(BILL_LS.list)) || []).find(x => x && x.id === b.id); } catch (e) { /* تجاهل */ } }
                if (!rec) { rec = JSON.parse(JSON.stringify(b)); try { billSeqBump(b.no); } catch (e) { /* تجاهل */ } billAll = [rec].concat(billAll || []); }
                rec.deductFailed = true; rec.syncIssue = { kind: 'deduct', code: j.err || '', at: new Date().toISOString(), tries: j.tries || 0, ents: j.ents || [] };
                saveInvoiceRecord(rec).catch(() => { /* تجاهل */ });
            }
            try { invSyncBadge(); } catch (e) { /* تجاهل */ }
            try {
                const canWa = !!(window.WA && typeof WA.exportSales === 'function');
                Swal.fire({ icon: 'warning', title: 'تعذّر خصم مخزن فاتورة ' + escapeHtml(b.no), html: 'الفاتورة محفوظة على هذا الجهاز، لكن خصم الكميات لم يصل السحابة.' + (canWa ? '<br>أرسل مبيعاتك للمدير عبر واتساب ليُطبّق الخصم من جهازه.' : '<br>أبلغ المدير ليراجع كميات موادها.'), showCancelButton: canWa, confirmButtonColor: '#0f1c38', confirmButtonText: canWa ? '📤 إرسال مبيعاتي للمدير' : 'حسناً', cancelButtonText: 'لاحقاً' })
                    .then(r => { if (r.isConfirmed && canWa) { try { WA.exportSales(); } catch (e) { /* تجاهل */ } } });
            } catch (e) { /* تجاهل */ }
            window.__invRec = false; return;
        }
        if (b.deducted && (j.ents || []).length) { const ok = await invIssuingApply(j); if (ok === 'pending') { window.__invRec = false; return; } if (!ok) { invIssuingDone(b.id, false); window.__invRec = false; return; } }   // pending: الإرسال معلّق (بلا اتصال): يبقى الدفتر دون عدّ محاولة
        if (!have) { billSeqBump(b.no); await saveInvoiceRecord(b); }
        invIssuingClear();
        try { const d = JSON.parse(lsGet(BILL_LS.draft) || 'null'); if (d && d.id === b.id) { lsSet(BILL_LS.draft, JSON.stringify(b)); if (bill && bill.id === b.id) { bill = JSON.parse(JSON.stringify(b)); if (typeof updateIssuedUI === 'function') updateIssuedUI(); } } } catch (e) { /* تجاهل */ }
        if (!have) { try { Swal.fire({ icon: 'info', title: 'اكتملت فاتورة ' + escapeHtml(b.no), text: 'كانت قد انقطعت قبل حفظها، فاستُكملت تلقائياً بدون تكرار الخصم.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); } catch (e) { /* تجاهل */ } }
    } catch (e) { /* نعيد المحاولة لاحقاً */ }
    window.__invRec = false;
}
setTimeout(invRecoverIssuing, 9000); setInterval(invRecoverIssuing, 45000); window.addEventListener('online', () => setTimeout(invRecoverIssuing, 3000));

// ---------- تبويب «لم تُزامن»: فواتير لم ينخصم مخزنها من السحابة أو لم تُرفع ----------
function invSyncKind(b) {
    if (!b) return '';
    if (b.syncIssue && b.syncIssue.kind === 'deduct') return 'deduct';
    if ((window.INV_UNSENT || []).some(x => x.id === b.id)) return 'upload';
    return '';
}
function invSyncWhy(code) {
    const c = String(code || '');
    if (/permission/i.test(c)) return 'رفض الخادم الكتابة (الصلاحيات أو قواعد Firestore)';
    if (/unauth/i.test(c)) return 'انتهت الجلسة؛ سجّل الدخول من جديد';
    if (/unavailable|deadline|network|timeout/i.test(c)) return 'تعذّر الاتصال بالخادم';
    if (/not-found/i.test(c)) return 'مادة غير موجودة في السحابة';
    return c ? 'سبب غير مصنّف (' + c + ')' : 'سبب غير معروف';
}
function invSyncItems() {
    const out = [], seen = new Set();
    (billAll || []).forEach(b => { const k = invSyncKind(b); if (k && !seen.has(b.id)) { seen.add(b.id); out.push({ b, k }); } });
    const j = invIssuingJ(); if (j && j.bill && !seen.has(j.bill.id) && (j.tries || 0) > 0) out.unshift({ b: j.bill, k: 'pending', j });   // ما زالت تُعاد تلقائياً
    return out;
}
function invSyncBadge() {
    const n = invSyncItems().filter(x => x.k !== 'pending').length, el = document.getElementById('billSyncN');
    if (el) { el.textContent = n ? String(n) : ''; el.style.display = n ? '' : 'none'; }
    return n;
}
function invSyncMine(b) { const me = invMyUid(); return !b.byUid || b.byUid === me; }
async function invSyncReplayOne(b, quiet) {   // يعيد إرسال خصم المخزن بنفس مفتاح العملية (آمن: لا يتكرر)
    const si = b.syncIssue; if (!si || !(si.ents || []).length) return { ok: false, why: 'لا بيانات للخصم محفوظة مع هذه الفاتورة' };
    window.__quietWriteErr = !!quiet;
    try {
        const ok = await invIssuingApply({ bill: b, ents: si.ents }, !invSyncMine(b));
        if (ok === 'pending') return { ok: false, why: 'الإرسال معلّق حتى يعود الاتصال بالخادم' };
        if (!ok) return { ok: false, why: invSyncWhy(window.__lastWriteErr && window.__lastWriteErr.code) };
    } finally { window.__quietWriteErr = false; }
    const rec = billAll.find(x => x.id === b.id) || b; delete rec.syncIssue; delete rec.deductFailed;
    rec.syncFixed = { at: new Date().toISOString(), by: (typeof userName !== 'undefined' && userName) || (userRole === 'owner' ? 'المدير' : ''), how: 'replay' };
    await saveInvoiceRecord(rec); return { ok: true };
}
async function invSyncReplay(id) {
    const b = billAll.find(x => x.id === id); if (!b) return;
    const h = Prog.start('إعادة إرسال الخصم', { text: escapeHtml(String(b.no)) });
    const r = await invSyncReplayOne(b, true);
    if (r.ok) h.ok('تم خصم الفاتورة ' + b.no + ' من مخزن السحابة'); else h.fail('تعذّر الخصم', r.why);
    invSyncRender();
}
async function invSyncUpload(id) {
    const h = Prog.start('رفع الفاتورة', { text: 'جارٍ الرفع...' });
    try { await pushLocalInvoices(); await invCheckUnsent(); const left = (window.INV_UNSENT || []).some(x => x.id === id); if (left) h.fail('لم تُرفع بعد', invSyncWhy(window.INV_ERR)); else h.ok('رُفعت الفاتورة'); }
    catch (e) { h.fail('تعذّر الرفع', invSyncWhy(e && (e.code || e.message))); }
    invSyncRender();
}
async function invSyncResolve(id) {
    const b = billAll.find(x => x.id === id); if (!b) return;
    const r = await Swal.fire({ icon: 'warning', title: 'تعليم الفاتورة «تم حلها يدوياً»؟', html: 'تأكد أنك صحّحت كمية المواد في السحابة بنفسك. بعد التعليم تختفي الفاتورة من هذه القائمة، ويبقى سجل بمن علّمها ومتى.', showCancelButton: true, confirmButtonText: 'نعم، تم الحل', cancelButtonText: 'رجوع', confirmButtonColor: '#0f1c38' });
    if (!r.isConfirmed) return;
    delete b.syncIssue; delete b.deductFailed; b.syncFixed = { at: new Date().toISOString(), by: (typeof userName !== 'undefined' && userName) || (userRole === 'owner' ? 'المدير' : ''), how: 'manual' };
    await saveInvoiceRecord(b); invSyncRender();
}
async function invSyncRetryAll() {
    const items = invSyncItems().filter(x => x.k === 'deduct' || x.k === 'upload');
    if (!items.length) return;
    const h = Prog.start('إعادة المحاولة لكل الفواتير', { text: '0 من ' + items.length, indeterminate: false });
    let ok = 0, fail = 0, why = '';
    try { if (items.some(x => x.k === 'upload')) { await pushLocalInvoices(); await invCheckUnsent(); } } catch (e) { why = invSyncWhy(e && (e.code || e.message)); }
    let i = 0;
    for (const it of items) {
        i++;
        if (it.k === 'deduct') { const r = await invSyncReplayOne(it.b, true); if (r.ok) ok++; else { fail++; why = why || r.why; } }
        else if ((window.INV_UNSENT || []).some(x => x.id === it.b.id)) fail++; else ok++;
        h.set(Math.round(i / items.length * 100), i + ' من ' + items.length);
    }
    if (fail) h.fail('تمت معالجة ' + ok + ' وبقي ' + fail, why || 'راجع السبب أسفل كل فاتورة'); else h.ok('عولجت ' + ok + ' فاتورة');
    invSyncRender();
}
function invSyncRender() {
    const box = document.getElementById('billSyncList'); if (!box) return;
    const items = invSyncItems(), isOwner = typeof userRole !== 'undefined' && userRole === 'owner';
    const bar = document.getElementById('billSyncBar');
    if (bar) bar.innerHTML = items.length ? `<button type="button" class="bill-tb-btn" onclick="invSyncRetryAll()">🔄 إعادة المحاولة لكل الفواتير</button>` + (!isOwner && window.WA && WA.exportSales ? `<button type="button" class="bill-tb-btn" onclick="WA.exportSales()">📤 إرسال مبيعاتي للمدير</button>` : '') : '';
    box.innerHTML = items.map(({ b, k, j }) => {
        const why = k === 'upload' ? invSyncWhy(window.INV_ERR) : invSyncWhy(k === 'pending' ? j.err : (b.syncIssue && b.syncIssue.code));
        const tag = k === 'deduct' ? '<em class="tg bad">لم تنخصم من مخزن السحابة</em>' : k === 'upload' ? '<em class="tg warn">لم تُرفع للسحابة</em>' : '<em class="tg warn">قيد إعادة الإرسال تلقائياً</em>';
        const mine = invSyncMine(b);
        const btns = k === 'deduct' ? `<button type="button" class="bill-tb-btn" onclick="invSyncReplay('${b.id}')">${isOwner && !mine ? 'تطبيق الخصم من جهازي' : 'إعادة المحاولة'}</button><button type="button" class="bill-tb-btn" onclick="invSyncResolve('${b.id}')">تم الحل يدوياً</button>`
            : k === 'upload' ? `<button type="button" class="bill-tb-btn" onclick="invSyncUpload('${b.id}')">إعادة الرفع</button>` : '';
        return `<div class="bill-card"><div class="bill-card-main" onclick="billOpenSaved('${b.id}')"><b dir="ltr">${escapeHtml(b.no || '')}</b> <span>${escapeHtml(b.customer || b.to || 'بدون اسم')}</span> ${tag}<small>${escapeHtml(fmtDateDMY(b.date))} • ${(b.items || []).length} مادة${b.by ? ' • ' + escapeHtml(b.by) : ''}</small><small class="bill-sync-why">السبب: ${escapeHtml(why)}</small></div><div class="bill-card-amt">${fmtNum(invTotalOf(b))}<small>د.ع</small></div><div class="bill-sync-btns">${btns}</div></div>`;
    }).join('') || '<div class="bill-none">كل الفواتير متزامنة مع السحابة ✅</div>';
    invSyncBadge();
}
setInterval(() => { try { invSyncBadge(); } catch (e) { /* تجاهل */ } }, 20000); setTimeout(() => { try { invSyncBadge(); } catch (e) { /* تجاهل */ } }, 4000);

// =====================================================================
// إدخال الأرقام السريع: عند الضغط على أي حقل رقمي يُحدَّد محتواه كله، فالرقم الجديد يستبدل القديم (لا «02» ولا «20» من صفر قديم).
// وإن بقي صفر زائد في بداية رقم صحيح («02») يُحذف تلقائياً. لا يمس الباركود والهاتف والدفعة ورقم الفاتورة (الصفر الأول له معنى).
// يعمل على كل حقل رقمي حالي ومستقبلي دون تعديل كل حقل. لإيقافه لحقل بعينه: data-keep-zero على الحقل.
// =====================================================================
(function () {
    'use strict';
    const SKIP = /barcode|bcmanual|qpbc|phone|tel|mobile|batch|lotno|serial|invno|billno|licen|otp|lancode|رقم/i;
    const numeric = el => {
        if (!el || el.tagName !== 'INPUT' || el.readOnly || el.disabled || el.hasAttribute('data-keep-zero')) return false;
        const t = (el.type || '').toLowerCase(), im = (el.getAttribute('inputmode') || '').toLowerCase();
        if (t !== 'number' && im !== 'numeric' && im !== 'decimal') return false;
        return !SKIP.test((el.id || '') + ' ' + (el.name || '') + ' ' + (el.className || ''));
    };
    let pend = null;
    document.addEventListener('focusin', e => {
        const el = e.target; if (!numeric(el)) return; pend = el;
        setTimeout(() => { try { if (document.activeElement === el && el.value !== '') el.select(); } catch (er) { /* تجاهل */ } }, 0);
    }, true);
    document.addEventListener('mouseup', e => { if (pend && e.target === pend) { e.preventDefault(); } pend = null; }, true);   // الفأرة: لا يُلغى التحديد عند رفع الزر
    document.addEventListener('input', e => {
        const el = e.target; if (!numeric(el)) return;
        const v = el.value;
        if (/^0\d/.test(v)) { const n = v.replace(/^0+(?=\d)/, ''); if (n !== v) el.value = n; }
    }, true);
})();

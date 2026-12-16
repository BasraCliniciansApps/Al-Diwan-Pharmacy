// =====================================================================
// التحديث اللحظي للشاشات المفتوحة (فواتير/وارد/سجلات): أي تغيير في البيانات المحلية يظهر فوراً دون الخروج من الشاشة والرجوع.
// السبب الذي عالجه: هذه الشاشات كانت تُرسم عند الدخول للتبويب فقط (أو من الإجراء نفسه)، أما تغيّر البيانات من مكان آخر
// (نافذة بيع، إلغاء من شاشة التعديل، حفظ في تبويب آخر، تحميل سحابي...) فلا يعيد رسمها.
// الطريقة: نقارن «توقيع» بيانات التبويب المفتوح بآخر ما رُسم، وعند الاختلاف نعيد رسم هذا التبويب فقط.
// لا قراءات سحابية ولا تغيير في تخزين البيانات؛ فقط عرض. لا نعيد الرسم أثناء الكتابة في حقل أو وجود نافذة (Swal) أو شاشة بيع فوقها.
// =====================================================================
(function () {
    'use strict';
    const base = {};   // آخر توقيع رُسم لكل تبويب
    let t = 0, tries = 0, rendering = false;
    const vis = id => { const e = document.getElementById(id); return !!e && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden'; };
    const swalOpen = () => { const p = document.querySelector('.swal2-popup:not(.swal2-toast)'); return !!p && p.getClientRects().length > 0; };
    const typing = pane => { const a = document.activeElement; return !!(a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName) && (!pane || pane.contains(a))); };
    const covered = () => ['posOv', 'p2Ov', 'pvOv', 'reportViewer', 'barcodeModal'].some(vis);   // شاشة فوق التبويب: لا نرسم خلفها

    const billSig = () => (typeof billAll !== 'undefined' && billAll ? billAll : []).map(b => [b.id, b.editedAt || '', b.cancelledAt || '', b.issuedTs || '', b.paid || 0, b.cancelled ? 1 : 0, b.customer || '', b.to || '', (b.items || []).length, b.total || b.amount || ''].join('|')).join(',');
    const puSig = () => ((typeof puAll !== 'undefined' && puAll) || []).map(r => [r.id, r.editedAt || '', r.createdTs || '', r.paid || 0, r.cancelled ? 1 : 0, r.returnAmt || 0, r.supplier || '', r.no || '', (r.items || []).length].join('|')).join(',')
        + '#' + ((typeof lgAll !== 'undefined' && lgAll) || []).map(e => e.id + (e.upd || '')).join(',') + '#' + ((typeof puSuppliers !== 'undefined' && puSuppliers) || []).length;

    const BILL = { issued: () => renderIssuedList(), debt: () => renderDebt(), reports: () => renderReport() };
    const PU_OK = ['log', 'debt', 'month', 'ret', 'unrec', 'pay', 'bonus', 'blink', 'hub', 'sum', 'sup', 'pull'];   // (التبويبات التي هي نماذج إدخال لا تُعاد: new, sel, unify, xfer, exp)

    function current() {   // التبويب المفتوح الآن: {key, pane, sig(), render()} أو null
        try {
            if (typeof currentView === 'undefined') return null;
            if (currentView === 'bill' && typeof currentBillTab !== 'undefined' && BILL[currentBillTab]) return { key: 'bill:' + currentBillTab, pane: document.getElementById('billPane-' + currentBillTab), sig: billSig, render: BILL[currentBillTab] };
            if (currentView === 'purch' && typeof puTabName !== 'undefined' && PU_OK.includes(puTabName) && typeof puRenderPane === 'function') return { key: 'pu:' + puTabName, pane: document.getElementById('puPane-' + puTabName), sig: puSig, render: () => puRenderPane(puTabName) };
        } catch (e) { /* تجاهل */ }
        return null;
    }
    function run() {
        t = 0;
        const c = current(); if (!c || !c.pane || rendering) return;
        let s; try { s = c.sig(); } catch (e) { return; }
        if (base[c.key] === undefined) { base[c.key] = s; return; }   // أول مرة بعد الدخول: التبويب رُسم للتوّ
        if (base[c.key] === s) return;
        if (swalOpen() || typing(c.pane) || covered()) { if (tries++ < 12) t = setTimeout(run, 500); return; }   // نعيد المحاولة حين تنتهي الكتابة/النافذة
        tries = 0; base[c.key] = s; rendering = true;
        const y = window.scrollY;
        try { c.render(); } catch (e) { console.warn('live refresh:', e && e.message); }
        finally { rendering = false; try { window.scrollTo({ top: y, behavior: 'instant' }); } catch (e) { /* تجاهل */ } }
    }
    function poke(ms) { if (t) clearTimeout(t); t = setTimeout(run, ms == null ? 160 : ms); }
    function reset() { for (const k in base) delete base[k]; }   // عند تبديل الشاشة/التبويب: التوقيع الجديد يُسجَّل بعد الرسم الأول

    // 1) كل حفظ محلي (إلا المسودات) 2) كل نقرة/تغيير (الإجراء قد يعدّل الذاكرة دون حفظ فوري) 3) عودة التطبيق للواجهة
    const wrap = () => { const o = window.lsSet; if (typeof o !== 'function' || o.__live) return; const w = function (k) { const r = o.apply(this, arguments); if (!/draft/i.test(String(k))) poke(); return r; }; w.__live = 1; window.lsSet = w; };
    wrap(); window.addEventListener('load', wrap);
    document.addEventListener('click', () => poke(280), true);
    document.addEventListener('change', () => poke(280), true);
    document.addEventListener('visibilitychange', () => { if (!document.hidden) poke(100); });
    ['billTab', 'puTab', 'showView'].forEach(n => { const f = window[n]; if (typeof f !== 'function') return; window[n] = function () { reset(); const r = f.apply(this, arguments); try { const c = current(); if (c) base[c.key] = c.sig(); } catch (e) { /* تجاهل */ } poke(900); return r; }; });
    window.__liveRefresh = { poke, reset, base };   // للاختبارات
})();

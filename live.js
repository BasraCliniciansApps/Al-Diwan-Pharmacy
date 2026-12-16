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
    let t = 0, tries = 0, rendering = false, force = false;
    const vis = id => { const e = document.getElementById(id); return !!e && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden'; };
    const swalOpen = () => { const p = document.querySelector('.swal2-popup:not(.swal2-toast)'); return !!p && p.getClientRects().length > 0; };
    const typing = pane => { const a = document.activeElement; return !!(a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName) && (!pane || pane.contains(a))); };
    const COVERS = ['posOv', 'p2Ov', 'pvOv', 'reportViewer', 'barcodeModal', 'formModal'], OVS = ['cuOv', 'fuOv', 'exOv', 'ndOv', 'cnOv'];   // شاشات تعلو التبويبات
    const covered = own => COVERS.concat(OVS).some(id => id !== own && vis(id));   // شاشة فوق ما نريد رسمه: لا نرسم خلفها

    const billSig = () => (typeof billAll !== 'undefined' && billAll ? billAll : []).map(b => [b.id, b.editedAt || '', b.cancelledAt || '', b.issuedTs || '', b.paid || 0, b.cancelled ? 1 : 0, b.customer || '', b.to || '', (b.items || []).length, b.total || b.amount || ''].join('|')).join(',');
    const puSig = () => ((typeof puAll !== 'undefined' && puAll) || []).map(r => [r.id, r.editedAt || '', r.createdTs || '', r.paid || 0, r.cancelled ? 1 : 0, r.returnAmt || 0, r.supplier || '', r.no || '', (r.items || []).length].join('|')).join(',')
        + '#' + ((typeof lgAll !== 'undefined' && lgAll) || []).map(e => e.id + (e.upd || '')).join(',') + '#' + ((typeof puSuppliers !== 'undefined' && puSuppliers) || []).length;

    const BILL = { issued: () => renderIssuedList(), debt: () => renderDebt(), reports: () => renderReport() };
    const PU_OK = ['log', 'debt', 'month', 'ret', 'unrec', 'pay', 'bonus', 'blink', 'hub', 'sum', 'sup', 'pull'];   // (التبويبات التي هي نماذج إدخال لا تُعاد: new, sel, unify, xfer, exp)

    const J = x => { try { return JSON.stringify(x); } catch (e) { return String(Math.random()); } };
    const prodSig = () => (typeof products !== 'undefined' && products ? products : []).map(p => [p.id, p.name, p.brand, p.price, p.cost, p.qty, p.loose, p.parts, p.minQty, p.min, p.counted ? 1 : 0, p.arch ? 1 : 0, p.exp, p.barcode].join('|')).join(',');
    function overlay() {   // شاشات كاملة فوق الواجهة (زبائن، متابعات، مصاريف/نواقص): تُعاد وهي على القائمة فقط لا أثناء نموذج أو تفصيل
        try {
            if (vis('cuOv') && typeof cuScr !== 'undefined') return { key: 'cu:' + cuScr, own: 'cuOv', pane: document.getElementById('cuOv'), sig: billSig, render: () => (cuScr === 'list' ? cuListRender(true) : cuDetailRender()) };
            if (vis('fuOv') && typeof fuScr !== 'undefined' && fuScr === 'list') return { key: 'fu:list', own: 'fuOv', pane: document.getElementById('fuOv'), sig: () => J(fuAll), render: () => fuListRender() };
            if (vis('exOv') && typeof exRender === 'function') return { key: 'ex:' + (typeof exTab !== 'undefined' ? exTab : ''), own: 'exOv', pane: document.getElementById('exOv'), sig: () => J(typeof exAll !== 'undefined' ? exAll : []) + '#' + billSig() + '#' + prodSig(), render: () => exRender() };
            if (vis('cnOv') && typeof cnScr !== 'undefined' && (cnScr === 'list' || cnScr === 'hub')) return { key: 'cn:' + cnScr, own: 'cnOv', pane: document.getElementById('cnOv'), sig: prodSig, render: () => (cnScr === 'list' ? cnListRender() : cnHubRender()) };
            if (vis('ndOv') && typeof ndScr !== 'undefined' && ndScr === 'list') return { key: 'nd:list', own: 'ndOv', pane: document.getElementById('ndOv'), sig: prodSig, render: () => ndRender() };
        } catch (e) { /* تجاهل */ }
        return null;
    }
    function current() {   // الشاشة/التبويب المفتوح الآن: {key, pane, sig(), render()} أو null
        const ov = overlay(); if (ov) return ov;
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
        if (base[c.key] === undefined && !force) { base[c.key] = s; return; }   // أول مرة بعد الدخول: التبويب رُسم للتوّ
        if (base[c.key] === s && !force) return;
        if (swalOpen() || typing(c.pane) || covered(c.own)) { if (tries++ < 12) t = setTimeout(run, 500); return; }   // نعيد المحاولة حين تنتهي الكتابة/النافذة
        tries = 0; force = false; base[c.key] = s; rendering = true;
        const y = window.scrollY, inner = [];   // مواضع تمرير القوائم الداخلية (شاشات كاملة) لاستعادتها بعد الرسم
        try { c.pane.querySelectorAll('*').forEach(e => { if (e.scrollTop > 0 && e.scrollHeight > e.clientHeight) inner.push([e.id ? '#' + e.id : (e.classList[0] ? '.' + e.classList[0] : ''), e.scrollTop]); }); } catch (e) { /* تجاهل */ }
        try { c.render(); } catch (e) { console.warn('live refresh:', e && e.message); }
        finally { rendering = false; try { window.scrollTo({ top: y, behavior: 'instant' }); inner.forEach(([q, top]) => { if (!q) return; const e = c.pane.querySelector(q); if (e) e.scrollTop = top; }); } catch (e) { /* تجاهل */ } }
    }
    function poke(ms) { if (t) clearTimeout(t); t = setTimeout(run, ms == null ? 160 : ms); }
    function reset() { for (const k in base) delete base[k]; }   // عند تبديل الشاشة/التبويب: التوقيع الجديد يُسجَّل بعد الرسم الأول

    // 1) كل حفظ محلي (إلا المسودات) 2) كل نقرة/تغيير (الإجراء قد يعدّل الذاكرة دون حفظ فوري) 3) عودة التطبيق للواجهة
    const wrap = () => { const o = window.lsSet; if (typeof o !== 'function' || o.__live) return; const w = function (k) { const r = o.apply(this, arguments); if (!/draft/i.test(String(k))) poke(); return r; }; w.__live = 1; window.lsSet = w; };
    wrap(); window.addEventListener('load', wrap);
    document.addEventListener('click', () => poke(280), true);
    document.addEventListener('change', () => poke(280), true);
    document.addEventListener('visibilitychange', () => { if (!document.hidden) poke(100); });
    const wrapNav = () => {
    ['billTab', 'puTab', 'showView', 'cuOpen', 'fuOpen', 'exOpen', 'ndOpen'].forEach(n => { const f = window[n]; if (typeof f !== 'function' || f.__lv) return; const g = window[n] = function () { reset(); const r = f.apply(this, arguments); try { const c = current(); if (c) base[c.key] = c.sig(); } catch (e) { /* تجاهل */ } poke(900); return r; }; g.__lv = 1; });
    };
    wrapNav(); window.addEventListener('load', wrapNav);
    document.addEventListener('diwan:product', () => { force = true; poke(120); });
    // شاشات لا تُعاد بالتوقيع: صفحة الأطباء (قائمة المواد) ونتائج بحث حاسبة الاحتياج؛ تُعاد فقط عند حفظ مادة وبلا كتابة ولا نافذة
    document.addEventListener('diwan:product', () => setTimeout(() => {
        if (swalOpen() || vis('formModal')) return;
        try { const d = document.getElementById('docHub'); if (d && vis(d) && !typing(d) && typeof docMode !== 'undefined' && docMode === 'list' && typeof docRenderList === 'function') docRenderList(); } catch (e) { /* تجاهل */ }
        try { const q = document.getElementById('ndcQ'); if (q && vis('ndcOv') && q.value.trim() && typeof ndcSearch === 'function') { const v = q.value; ndcSearch(v); } } catch (e) { /* تجاهل */ }
    }, 250));   // حفظ بطاقة المادة: تحديث فوري للشاشة المفتوحة خلفها
    window.__liveRefresh = { poke, reset, base };   // للاختبارات
})();

// =====================================================================
// التحديث التلقائي للتطبيق: فحص دوري + إشعار برقم النسخة الجديدة + إعادة تحميل آمنة.
// التطبيق (APK) يفتح الموقع مباشرة، فالنسخة الجديدة تصل بمجرد أن يكتشفها الـService Worker.
// المشكلة التي يعالجها: أندرويد يبقي التطبيق بالخلفية أياماً فلا يُفحص التحديث إلا عند فتح جديد كامل.
// لا قراءات سحابية ولا تغيير في البيانات المخزّنة.
// =====================================================================
(function () {
    'use strict';
    if (!('serviceWorker' in navigator)) return;
    const num = v => { const m = /(\d+)\s*$/.exec(String(v || '')); return m ? m[1] : String(v || ''); };
    let cur = '', nxt = '', reg = null, reloading = false, tm = 0;
    const hadCtl = !!navigator.serviceWorker.controller;

    const busy = () => !!document.querySelector('.swal2-container') ||
        ['formModal', 'barcodeModal', 'posOv', 'p2Ov'].some(i => { const m = document.getElementById(i); return m && m.style.display && m.style.display !== 'none' && m.getClientRects().length > 0; }) ||
        /INPUT|TEXTAREA|SELECT/.test((document.activeElement || {}).tagName || '');

    function bar() {
        let b = document.getElementById('updBar');
        if (!b) {
            b = document.createElement('div'); b.id = 'updBar'; b.className = 'upd-bar no-print'; b.setAttribute('dir', 'rtl'); b.setAttribute('role', 'status');
            b.innerHTML = '<span id="updTxt"></span><button type="button" id="updBtn">حدّث الآن</button>';
            document.body.appendChild(b);
            b.querySelector('#updBtn').addEventListener('click', () => reload(true));
        }
        return b;
    }
    function show() {
        if (!nxt) return;
        const b = bar(); b.style.display = 'flex';
        document.getElementById('updTxt').textContent = 'يوجد تحديث جديد: النسخة ' + nxt + (cur ? ' (الحالية ' + cur + ')' : '');
        clearTimeout(tm); tm = setTimeout(function again() { if (reloading) return; if (!busy()) reload(false); else tm = setTimeout(again, 4000); }, 5000);   // يعيد التحميل تلقائياً حين لا تكون هناك نافذة أو كتابة
    }
    function reload(manual) {
        if (reloading) return; reloading = true;
        try { const t = document.getElementById('updTxt'); if (t) t.textContent = 'جارٍ التحديث إلى النسخة ' + nxt + '...'; const bt = document.getElementById('updBtn'); if (bt) bt.disabled = true; } catch (e) { /* تجاهل */ }
        try { if (window.Prog && Prog.start) Prog.start('تحديث التطبيق', { text: 'جارٍ تحميل النسخة ' + nxt }); } catch (e) { /* تجاهل */ }
        setTimeout(() => location.reload(), 400);
    }
    function onVer(v) {
        v = num(v); if (!v) return;
        if (!cur) { cur = v; verLine(); return; }   // أول رد: هذه نسخة الصفحة الحالية
        if (v !== cur) { nxt = v; show(); }
    }
    function ask() { try { const c = navigator.serviceWorker.controller; if (c) c.postMessage({ type: 'GET_VERSION' }); } catch (e) { /* تجاهل */ } }
    function check() { try { if (reg && !document.hidden) reg.update(); } catch (e) { /* تجاهل */ } }
    function verLine() {   // رقم النسخة في الإعدادات
        try {
            const h = document.querySelector('#catModal .modal-card > h3'); if (!h || !cur) return;
            let p = document.getElementById('verLine');
            if (!p) { p = document.createElement('p'); p.id = 'verLine'; p.className = 'set-desc'; h.insertAdjacentElement('afterend', p); }
            p.textContent = 'رقم النسخة: ' + cur;
        } catch (e) { /* تجاهل */ }
    }

    navigator.serviceWorker.addEventListener('message', e => { if (e.data && e.data.type === 'SW_VERSION') onVer(e.data.version); });
    navigator.serviceWorker.addEventListener('controllerchange', () => {   // نسخة جديدة فعّلت نفسها
        if (!hadCtl) return;
        setTimeout(ask, 50);
        setTimeout(() => { if (!nxt) { nxt = '؟'; } show(); }, 1500);   // احتياط: إن لم يصل الرقم يُعرض الإشعار دونه
    });
    navigator.serviceWorker.register('sw.js').then(r => { reg = r; check(); ask(); }).catch(() => { });
    navigator.serviceWorker.ready.then(() => setTimeout(ask, 300)).catch(() => { });
    document.addEventListener('visibilitychange', () => { if (!document.hidden) { check(); ask(); } });
    setInterval(check, 10 * 60 * 1000);
    window.addEventListener('load', () => setTimeout(verLine, 1500));
    window.__appUpdate = { check, ask, onVer, state: () => ({ cur, nxt }) };   // للاختبارات
})();

// تحسين شكل النوافذ المنبثقة (SweetAlert2): أسئلة/تأكيدات = ورقة من الأسفل، والباقي = بطاقة مدمجة
(function () {
    'use strict';
    if (!window.Swal || !Swal.fire || Swal.__dw) return;
    var ICMAP = { question: 'circle-question-mark', warning: 'triangle-alert', error: 'circle-x', success: 'circle-check', info: 'info' };
    // تنبيهات غير مهمة: تأكيدات إجراء أثره ظاهر فوراً على الشاشة (صف جديد، مفتاح تبديل، قائمة تغيّرت). الأخطاء والتحذيرات وما لا يظهر أثره (نسخ، مزامنة، نسخ احتياطي، قوائم أخرى) تبقى.
    var DW_QUIET = /^(تم التحديث|تم تغيير الاسم|أُضيفت المادة|تم تعديل العدد|أُضيف الشكل|أُضيف (?!المرافق)[^\s]+ «|تم النقل إلى|نُقل إلى «|أُزيل ارتباطه|(أُضيفت|عُدّلت): |أُضيف الباركود|وضع التأسيس|فُعّل |أُوقف |سُمح للمدير|مُنع |ستُفتح الكاميرا|أُلغي فتح الكاميرا|أُرشفت المادة|أُلغيت أرشفة|يجري تجهيز القارئ|تم الضم$|حُذفت المادة$)/;
    var orig = Swal.fire.bind(Swal);   // ملاحظة: التسعير السريع (qp-pop) يمر عبر الغلاف ليُعرض كصفحة كاملة مثل المفصل
    Swal.fire = function (o) {
        if (o && typeof o === 'object' && o.toast && (o.icon === 'success' || o.icon === 'info') && DW_QUIET.test(String(o.title || ''))) return Promise.resolve({ isConfirmed: false, isDismissed: true, dismiss: 'quiet' });   // تأكيد أثره ظاهر على الشاشة: لا يُعرض
        if (o && typeof o === 'object' && o.toast) {   // الإشعارات الخفيفة: بطاقة بيضاء أسفل الترويسة بشريط لون يدل على النوع
            var ot = Object.assign({}, o), ct = Object.assign({}, o.customClass || {}), od0 = o.didOpen;
            ct.popup = 'dw-toast dw-t-' + (o.icon || 'info') + ((String(o.title || '').length > 34 || o.text || o.html) ? ' dw-t-long' : '') + (ct.popup ? ' ' + ct.popup : ''); ct.container = (ct.container ? ct.container + ' ' : '') + 'dw-cont-toast';
            ot.customClass = ct; ot.position = 'top';
            if (o.icon && ICMAP[o.icon] && window.AppIcons && !o.iconHtml) ot.iconHtml = AppIcons.svg(ICMAP[o.icon]);
            ot.didOpen = function (el) {
                try { var tb = document.querySelector('.top-bar'), c = el.parentNode; if (tb && c) { var r = tb.getBoundingClientRect(); c.style.paddingTop = (r.bottom > 0 ? Math.round(r.bottom) + 8 : 8) + 'px'; } } catch (er) { /* تجاهل */ }
                if (od0) return od0.apply(this, arguments);
            };
            return orig(ot);
        }
        if (!o || typeof o !== 'object' || (o.customClass && o.customClass.popup && o.customClass.popup !== 'lbl-pop' && o.customClass.popup !== 'dw-pop qp-pop')) return orig.apply(null, arguments);
        var o2 = Object.assign({}, o);
        if (o2.confirmButtonText === undefined) o2.confirmButtonText = 'حسناً';   // لا يظهر «OK» الإنجليزي أبداً
        if (o2.cancelButtonText === undefined) o2.cancelButtonText = 'إلغاء';
        if (o2.denyButtonText === undefined) o2.denyButtonText = 'لا';
        // نوافذ الأدوات داخل الإعدادات: تُعرض كصفحة داخل الإعدادات نفسها لا كنافذة منبثقة
        var host = document.querySelector('#catModal .modal-card'), cm = document.getElementById('catModal');
        if (host && cm && cm.style.display && cm.style.display !== 'none' && (o.html || o.input) && !o.icon && !o.timer && !o.target) {
            var cci = Object.assign({}, o.customClass || {});
            cci.popup = 'dw-pop dw-inline'; cci.container = 'dw-cont-inline'; cci.title = 'dw-title'; cci.htmlContainer = 'dw-text'; cci.actions = 'dw-actions';
            cci.confirmButton = 'dw-btn dw-btn-main'; cci.cancelButton = 'dw-btn dw-btn-ghost'; cci.denyButton = 'dw-btn dw-btn-ghost';
            o2.customClass = cci; o2.target = host; o2.backdrop = false; o2.heightAuto = false; o2.position = 'center'; o2.grow = false;
            o2.showClass = { popup: '', backdrop: '', icon: '' }; o2.hideClass = { popup: '', backdrop: '', icon: '' };
            o2.buttonsStyling = false; o2.reverseButtons = false; o2.returnFocus = false;
            var od = o.didOpen, oc = o.willClose;
            o2.didOpen = function () { host.scrollTop = 0; host.classList.add('sh-subopen'); if (od) return od.apply(this, arguments); };
            o2.didDestroy = function () { host.classList.remove('sh-subopen'); if (o.didDestroy) return o.didDestroy.apply(this, arguments); };
            return orig(o2);
        }
        // نوافذ النماذج الثقيلة (3 حقول فأكثر أو محتوى طويل فيه حقول): تُعرض كصفحة كاملة لا كنافذة منبثقة
        var hs = typeof o.html === 'string' ? o.html : '', ctl = (hs.match(/<(input|select|textarea)\b/gi) || []).length;
        var page = !o.toast && !o.timer && !o.icon && !o.target && (ctl >= 3 || (ctl >= 1 && hs.length > 1400));
        if (page) {
            var ccp = Object.assign({}, o.customClass || {});
            ccp.popup = 'dw-pop dw-page' + (o.customClass && o.customClass.popup ? ' ' + o.customClass.popup : ''); ccp.container = 'dw-cont-page'; ccp.title = 'dw-title'; ccp.htmlContainer = 'dw-text'; ccp.actions = 'dw-actions';
            ccp.confirmButton = 'dw-btn dw-btn-main' + (/^#(b91c1c|dc2626|ef4444|991b1b|c0392b)/i.test(String(o.confirmButtonColor || '')) ? ' dw-btn-danger' : ''); ccp.cancelButton = (o.customClass && o.customClass.cancelButton) || 'dw-btn dw-btn-ghost'; ccp.denyButton = 'dw-btn dw-btn-ghost';
            ccp.closeButton = 'dw-page-x';
            o2.customClass = ccp; o2.position = 'center'; o2.grow = false; o2.width = '100%'; o2.padding = 0; o2.heightAuto = false; o2.backdrop = false; o2.buttonsStyling = false; o2.reverseButtons = false;
            if (o2.showCloseButton === undefined) o2.showCloseButton = true;
            o2.showClass = { popup: 'dw-in-page', backdrop: '', icon: '' }; o2.hideClass = { popup: 'dw-out-page', backdrop: '', icon: '' };
            return orig(o2);
        }
        var sheet = !!(o.showCancelButton || o.showDenyButton) && !o.input && !o.width;
        var cc = Object.assign({}, o.customClass || {});
        cc.popup = 'dw-pop ' + (sheet ? 'dw-sheet' : 'dw-card');
        cc.container = (cc.container ? cc.container + ' ' : '') + (sheet ? 'dw-cont-sheet' : 'dw-cont-card');
        cc.icon = 'dw-ic dw-ic-' + (o.icon === 'warning' && /^#(b91c1c|dc2626|ef4444|991b1b|c0392b)/i.test(String(o.confirmButtonColor || '')) ? 'error' : (o.icon || 'none'));   // تأكيد الحذف: أيقونة حمراء
        cc.title = 'dw-title' + (o.customClass && o.customClass.title ? ' ' + o.customClass.title : ''); cc.htmlContainer = 'dw-text';
        cc.confirmButton = 'dw-btn dw-btn-main' + (/^#(b91c1c|dc2626|ef4444|991b1b|c0392b)/i.test(String(o.confirmButtonColor || '')) ? ' dw-btn-danger' : '') + (o.customClass && o.customClass.confirmButton ? ' ' + o.customClass.confirmButton : ''); cc.cancelButton = (o.customClass && o.customClass.cancelButton) || 'dw-btn dw-btn-ghost'; cc.denyButton = (o.customClass && o.customClass.denyButton) || 'dw-btn dw-btn-deny';
        cc.actions = 'dw-actions';
        o2.customClass = cc;
        if (o.icon && ICMAP[o.icon] && window.AppIcons && !o.iconHtml) o2.iconHtml = AppIcons.svg(ICMAP[o.icon]);
        if (sheet && !o.position) o2.position = 'bottom';
        o2.showClass = { popup: sheet ? 'dw-in-sheet' : 'dw-in-card', backdrop: 'swal2-backdrop-show', icon: '' };
        o2.hideClass = { popup: sheet ? 'dw-out-sheet' : 'dw-out-card', backdrop: 'swal2-backdrop-hide', icon: '' };
        o2.buttonsStyling = false; o2.reverseButtons = false;
        if (sheet) {   // سحب الورقة السفلية للأسفل لإغلاقها (يُعدّ إلغاءً)
            var od2 = o.didOpen;
            o2.didOpen = function (pop) {
                var y0 = 0, dy = 0, on = false;
                pop.addEventListener('touchstart', function (e) { on = e.touches.length === 1 && e.touches[0].clientY - pop.getBoundingClientRect().top <= 90; y0 = e.touches[0].clientY; dy = 0; }, { passive: true });
                pop.addEventListener('touchmove', function (e) { if (!on) return; dy = e.touches[0].clientY - y0; if (dy > 0) { if (e.cancelable) e.preventDefault(); pop.style.transition = 'none'; pop.style.transform = 'translateY(' + dy + 'px)'; } }, { passive: false });
                var end = function () { if (!on) return; on = false; pop.style.transition = ''; if (dy > 80) { try { if (o.showCancelButton) Swal.clickCancel(); else Swal.close(); } catch (er) { /* تجاهل */ } } pop.style.transform = ''; dy = 0; };
                pop.addEventListener('touchend', end, { passive: true }); pop.addEventListener('touchcancel', end, { passive: true });
                if (od2) return od2.apply(this, arguments);
            };
        }
        return orig(o2);
    };
    Swal.__dw = true;
})();

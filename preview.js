/* =====================================================
   معاينة قبل الطباعة (اختيارية): للفواتير وملصقات الباركود.
   تُفعَّل وتُوقَف من الإعدادات (لكل جهاز). تعرض صورة مطابقة للمطبوع مع «طباعة» و«حفظ كملف PDF» و«رجوع».
   كل الصفحات تُمرَّر كصور: { src, wmm, hmm } للصفحة ذات القياس الثابت، أو { src, flow: true } لصفحة A4 تُقسَّم على عدة صفحات.
   ===================================================== */
const PV_LS = 'diwanPreview';
const pvGet = () => { try { return JSON.parse(localStorage.getItem(PV_LS)) || {}; } catch (e) { return {}; } };
const pvPut = o => { try { localStorage.setItem(PV_LS, JSON.stringify(Object.assign(pvGet(), o))); } catch (e) { /* تجاهل */ } };
function pvOn() { return !!pvGet().on; }
// نوع الطباعة الافتراضي (حرارية | عادية A4) وعرض الورق الحراري (576 = 80 ملم | 384 = 58 ملم): من الإعدادات، وعليهما تعتمد معاينة الفاتورة
function pvModeGet() { return pvGet().pm === 'a4' ? 'a4' : 'th'; }
function pvModeSet(m) { pvPut({ pm: m === 'a4' ? 'a4' : 'th' }); }
function pvWidthGet() { return pvGet().pw === 384 ? 384 : 576; }
function pvWidthSet(w) { w = +w === 384 ? 384 : 576; pvPut({ pw: w }); try { if (window.NAT && NAT.setCfg) NAT.setCfg({ paper: w === 576 ? 80 : 58 }); } catch (e) { /* تجاهل */ } }
// وضوح الإيصال الحراري (اختياري، متوقف افتراضياً فيبقى التصميم الحالي كما هو): خط أسمك وأكبر للنصوص الصغيرة وشعار بخط أسود.
// الإعداد مشترك لكل الأجهزة: يحفظه المدير ضمن بيانات الفاتورة (invMeta) في السحابة، فيصل لأجهزة المستخدمين تلقائياً.
function pvClearOn() {
    try {
        const m = typeof getInvMeta === 'function' ? getInvMeta() : {};
        if (m.cl === '1') return true;
        if (pvGet().clear === true && typeof userRole !== 'undefined' && userRole === 'owner') { pvClearSet(true); pvPut({ clear: false }); return true; }   // ترحيل الإعداد القديم (كان محلياً لهذا الجهاز)
    } catch (e) { /* تجاهل */ }
    return false;
}
function pvClearSet(on) {
    if (typeof userRole !== 'undefined' && userRole !== 'owner') return false;
    try { const m = { ...getInvMeta(), cl: on ? '1' : '0' }; lsSet(BILL_LS.meta, JSON.stringify(m)); if (typeof invMetaPush === 'function') invMetaPush(); return true; } catch (e) { return false; }
}
function pvSet(on) { pvPut({ on: !!on }); }
// زر «معاينة حرارية» في شريط الفاتورة: ظاهر افتراضياً ويمكن إيقافه من الإعدادات
function pvBtnOn() { return pvGet().btn !== false; }
function pvBtnSet(on) { pvPut({ btn: !!on }); pvBtnSync(); }
function pvBtnSync() {
    const b = document.getElementById('billThermPvBtn'); if (!b) return;
    if (!b.dataset.ic) { b.innerHTML = (window.AppIcons ? AppIcons.svg('eye') : '') + '<span>معاينة</span>'; b.dataset.ic = '1'; }
    b.classList.toggle('pv-off', !pvBtnOn());
}
function pvLoad(src) {
    return new Promise((ok, no) => {
        if ([...document.scripts].some(x => x.src && x.src.endsWith(src))) return ok();
        const e = document.createElement('script'); e.src = src; e.onload = ok; e.onerror = () => no(new Error('تعذر تحميل الأداة')); document.head.appendChild(e);
    });
}
// صف الإعداد في صفحة الإعدادات (صندوق «بيانات الفاتورة»)
function pvRenderSetting() {
    const host = document.getElementById('pvSetRows'); if (!host) return;
    const sel = (id, t, d, opts, cur) => `<div class="qk-row"><div><b>${t}</b><small>${d}</small></div><select id="${id}" class="dev-sel">${opts.map(o => `<option value="${o[0]}" ${String(cur) === String(o[0]) ? 'selected' : ''}>${o[1]}</option>`).join('')}</select></div>`;
    host.innerHTML = bsSecHtml('نوع الطباعة وعرض الورق', 'dev', 'ptype', sel('pvModeSel', 'نوع الطباعة', 'تعتمد عليه معاينة الفاتورة وخيارات الطباعة.', [['th', 'طابعة حرارية'], ['a4', 'طابعة عادية A4']], pvModeGet()) + sel('pvWidthSel', 'عرض الورق الحراري', 'يُطبَّق على المعاينة وعلى الطباعة الحرارية.', [['576', 'ورق 80 ملم'], ['384', 'ورق 58 ملم']], pvWidthGet())) + bsSecHtml('المعاينة', 'dev', 'prev', `<div class="qk-row"><div><b>معاينة قبل الطباعة</b><small>عرض صورة مطابقة للمطبوع قبل طباعة الفواتير والملصقات، مع إمكانية حفظها كملف PDF.</small></div><label class="setup-sw"><input type="checkbox" id="pvOnSw" ${pvOn() ? 'checked' : ''}><i></i></label></div><div class="qk-row"><div><b>زر معاينة الفاتورة</b><small>زر لعرض شكل الفاتورة دون طباعة حسب نوع الطباعة وعرض الورق المحددين أعلاه، مع إمكانية حفظها كملف PDF.</small></div><label class="setup-sw"><input type="checkbox" id="pvBtnSw" ${pvBtnOn() ? 'checked' : ''}><i></i></label></div>`) + bsSecHtml('وضوح الإيصال الحراري', 'all', 'rcl', `<div class="qk-row"><div><b>تحسين وضوح الإيصال</b><small>يكبّر النصوص الصغيرة ويسمّكها (العنوان والهاتف وتاريخ الصلاحية ومبلغ الحروف وسياسة الإرجاع) ويطبع الشعار بخط أسود. عند الإيقاف يبقى الإيصال بتصميمه الحالي.</small></div><label class="setup-sw"><input type="checkbox" id="pvClSw" ${pvClearOn() ? 'checked' : ''} ${(typeof userRole !== 'undefined' && userRole !== 'owner') ? 'disabled' : ''}><i></i></label></div>`);
    try { if (typeof bsRefresh === 'function') bsRefresh(); } catch (e) { /* تجاهل */ }
    const ok = () => { try { shToast('تم الحفظ ✓'); } catch (x) { /* تجاهل */ } };
    const sm = document.getElementById('pvModeSel'); if (sm) sm.onchange = e => { pvModeSet(e.target.value); ok(); };
    const sx = document.getElementById('pvWidthSel'); if (sx) sx.onchange = e => { pvWidthSet(e.target.value); ok(); };
    const sw = document.getElementById('pvOnSw'); if (sw) sw.onchange = e => { pvSet(e.target.checked); ok(); };
    const sc = document.getElementById('pvClSw'); if (sc) sc.onchange = e => { pvClearSet(e.target.checked); ok(); };
    const sb = document.getElementById('pvBtnSw'); if (sb) sb.onchange = e => { pvBtnSet(e.target.checked); ok(); };
}
// ---------- نافذة المعاينة ----------
// o: { title, images: [...], pdfName, printText }؛ تُرجع وعداً قيمته true إن ضغط المستخدم «طباعة»، وfalse عند الرجوع
function pvShow(o) {
    return new Promise(resolve => {
        const old = document.getElementById('pvOv'); if (old) old.remove();
        const ov = document.createElement('div'); ov.id = 'pvOv'; ov.className = 'pv-ov no-print'; ov.setAttribute('dir', 'rtl'); ov.setAttribute('role', 'dialog'); ov.setAttribute('aria-modal', 'true');
        const ic = n => (window.AppIcons ? AppIcons.svg(n) : '');
        const pages = () => o.images.map((im, i) => `<figure class="pv-pg ${im.flow ? 'flow' : 'fix'}"><img alt="صفحة ${i + 1}" src="${im.src}">${im.cap ? `<figcaption>${escapeHtml(im.cap)}</figcaption>` : (o.images.length > 1 ? `<figcaption>صفحة ${i + 1} من ${o.images.length}</figcaption>` : '')}</figure>`).join('');
        const seg = () => o.widths ? `<div class="pv-seg" role="group" aria-label="عرض الورق">${o.widths.map(w => `<button type="button" class="${w.k === o.width ? 'on' : ''}" data-w="${w.k}">${escapeHtml(w.t)}</button>`).join('')}</div>` : '';
        const sty = () => o.styles ? `<div class="pv-seg" role="group" aria-label="تصميم الإيصال">${o.styles.map(s => `<button type="button" class="${s.k === o.style ? 'on' : ''}" data-s="${s.k}">${escapeHtml(s.t)}</button>`).join('')}</div>` : '';
        ov.innerHTML = `<div class="pv-hd"><b>${escapeHtml(o.title || 'معاينة قبل الطباعة')}</b><button type="button" class="pv-x" aria-label="رجوع">${ic('x')}</button></div>
            <div class="pv-bd">${sty()}${seg()}<div class="pv-pages" id="pvPages">${pages()}</div></div>
            <div class="pv-ft${o.noPrint ? ' np' : ''}">${o.noPrint ? '' : `<button type="button" class="pv-b go">${ic('printer')}<span>${escapeHtml(o.printText || 'طباعة')}</span></button>`}<button type="button" class="pv-b pdf">${ic('file-text')}<span>PDF (حفظ ومشاركة)</span></button><button type="button" class="pv-b no"><span>رجوع</span></button></div>`;
        document.body.appendChild(ov); document.documentElement.classList.add('pv-lock');
        const done = v => { ov.remove(); document.documentElement.classList.remove('pv-lock'); resolve(v); };
        ov.querySelector('.pv-x').onclick = () => done(false);
        ov.querySelector('.pv-b.no').onclick = () => done(false);
        const go = ov.querySelector('.pv-b.go'); if (go) go.onclick = () => done(o.widths ? o.width : true);   // مع اختيار عرض الورق: تُرجع العرض المختار
        ov.querySelector('.pv-b.pdf').onclick = () => pvSavePdf(o);
        ov.querySelectorAll('.pv-seg button[data-s]').forEach(bt => bt.onclick = async () => {   // تبديل تصميم الإيصال (الحالي / العالمي)
        const k = bt.dataset.s; if (k === o.style) return;
        const h = Prog.start('تحديث المعاينة', { text: 'إعادة رسم الإيصال...' });
        try { rcStyleSet(k); o.style = k; o.images = await o.render(o.width); ov.querySelector('#pvPages').innerHTML = pages(); ov.querySelectorAll('.pv-seg button[data-s]').forEach(x => x.classList.toggle('on', x.dataset.s === k)); h.ok('تم التحديث'); }
        catch (e) { h.fail('تعذر التحديث', String(e && e.message || e)); }
    });
    ov.querySelectorAll('.pv-seg button[data-w]').forEach(bt => bt.onclick = async () => {   // تبديل عرض الورق (58 / 80 ملم): تُعاد الصورة بالعرض الجديد
            const w = +bt.dataset.w; if (w === o.width) return;
            const h = Prog.start('تحديث المعاينة', { text: 'إعادة رسم الإيصال...' });
            try { o.images = await o.render(w); o.width = w; ov.querySelector('#pvPages').innerHTML = pages(); ov.querySelectorAll('.pv-seg button').forEach(x => x.classList.toggle('on', +x.dataset.w === w)); h.ok('تم التحديث'); }
            catch (e) { h.fail('تعذر التحديث', String(e && e.message || e)); }
        });
    });
}
const pvBytes = src => { const b = atob(src.split(',')[1]), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };
async function pvSavePdf(o) {
    const h = Prog.start('إنشاء ملف PDF', { text: 'تحميل الأدوات...' });
    try {
        await pvLoad('vendor/pdf-lib.min.js');
        const { PDFDocument } = PDFLib, doc = await PDFDocument.create(), MM = 72 / 25.4;
        for (let i = 0; i < o.images.length; i++) {
            h.set(15 + Math.round(70 * i / o.images.length), 'صفحة ' + (i + 1) + ' من ' + o.images.length + '...');
            const im = o.images[i], img = await doc.embedPng(pvBytes(im.pdf || im.src));
            if (im.flow) {   // ورقة A4 تُقسَّم عند الحاجة (نفس أسلوب مشاركة الفاتورة)
                const W = 595.28, H = 841.89, M = 24, usable = H - 2 * M; let iw = W - 2 * M, ih = img.height * iw / img.width;
                if (ih > usable && ih <= usable * 1.3) { iw = iw * usable / ih; ih = usable; }
                const pages = Math.max(1, Math.ceil(ih / usable - 0.02));
                for (let k = 0; k < pages; k++) { const pg = doc.addPage([W, H]); pg.drawImage(img, { x: (W - iw) / 2, y: H - M - ih + k * usable, width: iw, height: ih }); }
            } else {
                const w = im.wmm * MM, hh = im.hmm * MM, pg = doc.addPage([w, hh]); pg.drawImage(img, { x: 0, y: 0, width: w, height: hh });
            }
        }
        h.set(90, 'حفظ الملف...');
        const bytes = await doc.save(), name = (o.pdfName || 'preview') + '.pdf', blob = new Blob([bytes], { type: 'application/pdf' });
        // في التطبيق: نسخة تُحفظ في الجهاز ثم تُفتح نافذة المشاركة (واتساب وغيره)؛ وفي المتصفح: مشاركة الهاتف أو تنزيل الملف
        let r = '', where = '';
        const mode = o.mode || 'both';   // save: حفظ فقط · share: مشاركة (واتساب وغيره) فقط · both: كلاهما
        if (window.NAT && NAT.is) {
            if (mode !== 'share' && NAT.saveBlob) { try { where = (await NAT.saveBlob(blob, name)) || ''; } catch (e) { where = ''; } if (mode === 'save' && where) r = 'saved'; }
            if (mode !== 'save' && NAT.shareFile) { try { r = (await NAT.shareFile(blob, name, o.title || name)) || ''; } catch (e) { r = ''; } }
        }
        if (!r && mode === 'share') { try { const f = new File([blob], name, { type: 'application/pdf' }); if (navigator.canShare && navigator.canShare({ files: [f] })) { await navigator.share({ files: [f], title: o.title || name }); r = 'shared'; } } catch (e) { if (e && e.name === 'AbortError') r = 'cancelled'; } }
        if (!r) { r = await dlTry(blob, name, 'application/pdf'); if (r === 'saved' && !where) where = window._natSavedPath || ''; }
        if (r === 'failed') h.fail('تعذر حفظ الملف', window._natErr || 'تعذر الحفظ على هذا الجهاز.');
        else if (r === 'blocked') h.fail('تعذر حفظ الملف', 'منع المتصفح التنزيل. أعد المحاولة.');
        else h.ok(where ? 'حُفظ الملف في ' + where : (r === 'cancelled' ? 'أُغلقت نافذة المشاركة' : 'الملف جاهز'));
    } catch (e) { h.fail('تعذر إنشاء الملف', String(e && e.message || e)); }
}
// ---------- مساعدات التصوير ----------
function pvImgOf(src) { return new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => no(new Error('تعذر قراءة الصورة')); i.src = src; }); }
// صفحة الفاتورة كما ستُطبع (A4): تصوير عنصر الفاتورة ولو كانت شاشة البيع تخفيها
// تُنفَّذ اللقطات واحدة بعد الأخرى (كل لقطة تعدّل أنماط الشاشة مؤقتاً فلا يجوز تداخلها)، ونسخة اللقطة الأخيرة تُحفظ 30 ثانية لنفس الفاتورة والبيانات
let _pvCapQ = Promise.resolve(), _pvCapC = null;
function pvSerial(fn) { const p = _pvCapQ.then(fn, fn); _pvCapQ = p.catch(() => { /* تجاهل */ }); return p; }
function pvCaptureBill() {
    return pvSerial(async () => {
        let key = ''; try { key = JSON.stringify(bill) + '|' + JSON.stringify(getInvMeta()); } catch (e) { key = ''; }
        if (key && _pvCapC && _pvCapC.k === key && Date.now() - _pvCapC.t < 30000) return _pvCapC.png;
        const png = await pvCaptureBillRaw(); if (key) _pvCapC = { k: key, t: Date.now(), png }; return png;
    });
}
async function pvCaptureBillRaw() {
    await pvLoad('vendor/html-to-image.js');
    const sheet = document.getElementById('billSheet'); if (!sheet) throw new Error('الفاتورة غير جاهزة');
    const bv = document.getElementById('billView'), pane = document.getElementById('billPane-new'), keep = [bv, pane].map(e => e ? e.style.cssText : '');
    if (!sheet.offsetWidth) {
        if (bv) bv.style.cssText += ';display:block !important;position:fixed !important;left:-12000px !important;top:0 !important;width:820px !important;height:auto !important;overflow:visible !important;';
        if (pane) pane.style.cssText += ';display:block !important;';
    }
    document.body.classList.add('capturing-bill'); document.querySelectorAll('#billPane-new textarea').forEach(t => { try { autoGrow(t); } catch (e) { /* تجاهل */ } });
    await new Promise(r => setTimeout(r, 120));
    try {
        if (!sheet.offsetWidth) throw new Error('تعذر تجهيز صفحة الفاتورة للتصوير');
        return await htmlToImage.toPng(sheet, { pixelRatio: 2.5, backgroundColor: 'white', cacheBust: true, filter: n => !(n.classList && n.classList.contains('no-print')) });
    } finally { document.body.classList.remove('capturing-bill'); if (bv) bv.style.cssText = keep[0]; if (pane) pane.style.cssText = keep[1]; }
}
// معاينة الفاتورة الحالية من شاشة البيع (زر العين): عرض فقط بنوع الطباعة المختار (حرارية أو A4) بلا إصدار ولا طباعة
let _pvPeekBusy = false;
async function pvPeek() {
    if (_pvPeekBusy) return; _pvPeekBusy = true;
    const h = Prog.start('تجهيز المعاينة', { text: 'رسم الفاتورة...' });
    try {
        let images;
        if (pvModeGet() === 'a4') images = [{ src: await pvCaptureBill(), flow: true }];
        else { const w = pvWidthGet(); images = [await pvThermalOf(await pvReceiptPng(w, null), w)]; }
        h.ok('المعاينة جاهزة');
        await pvShow({ title: 'معاينة الفاتورة', images, noPrint: true, pdfName: (typeof bill !== 'undefined' && bill && bill.no ? bill.no : 'invoice') });
    } catch (e) { h.fail('تعذر تجهيز المعاينة', String(e && e.message || e)); }
    finally { _pvPeekBusy = false; }
}
// معاينة فاتورة A4؛ onPrint يُنفَّذ إن ضغط المستخدم «طباعة»
async function pvInvoice(onPrint) {
    const h = Prog.start('تجهيز المعاينة', { text: 'تصوير الفاتورة...' });
    let png;
    try { png = await pvCaptureBill(); h.ok('المعاينة جاهزة'); } catch (e) { h.fail('تعذر تجهيز المعاينة', String(e && e.message || e)); return; }
    const go = await pvShow({ title: 'معاينة الفاتورة', images: [{ src: png, flow: true }], pdfName: (typeof bill !== 'undefined' && bill && bill.no ? bill.no : 'invoice') });
    if (go) onPrint();
}
// صورة الإيصال كما تراها الطابعة الحرارية: أبيض وأسود بعرض منطقة الطباعة (384 نقطة = 48 ملم على ورق 58، أو 576 = 72 ملم على ورق 80)
// الصورة المعروضة تُظهر الورقة كاملة (57.5 أو 79.5 ملم) مع هامشي الطباعة الجانبيين اللذين لا تطبع عليهما الطابعة؛ ونسخة PDF بلا شريطي الهامش
async function pvThermalOf(png, width) {
    const img = await pvImgOf(png), W = width, H = Math.max(1, Math.round(img.height * W / img.width)), P = W === 576 ? 636 : 460, m = (P - W) / 2;
    const mk = band => { const cv = document.createElement('canvas'); cv.width = P; cv.height = H; const x = cv.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, P, H);
        if (band) { x.fillStyle = 'rgb(232,234,238)'; x.fillRect(0, 0, m, H); x.fillRect(P - m, 0, m, H); }
        x.drawImage(img, m, 0, W, H);
        const d = x.getImageData(m, 0, W, H), p = d.data;
        for (let i = 0; i < p.length; i += 4) { const v = p[i] * 0.299 + p[i + 1] * 0.587 + p[i + 2] * 0.114 < 170 ? 0 : 255; p[i] = p[i + 1] = p[i + 2] = v; }
        x.putImageData(d, m, 0); return cv.toDataURL('image/png'); };
    return { src: mk(true), pdf: mk(false), wmm: P / 8, hmm: H / 8, cap: 'الورق ' + (W === 576 ? '80' : '58') + ' ملم · منطقة الطباعة ' + (W / 8) + ' ملم' };
}
// معاينة إيصال حراري (صورة PNG مصوَّرة) أو ملصقات حرارية (لوحات canvas)
// مع مفتاح عرض الورق (58 / 80 ملم) لمعرفة شكل الطباعة بكل قياس؛ ترجع 0 عند الرجوع، أو عرض الورق المختار بالنقاط (384 أو 576) عند الطباعة
async function pvReceiptPng(w, curPng) { return rcStyle() === 'intl' ? rcCapture(w) : (curPng || await pvCaptureBill()); }
async function pvThermalReceipt(png, width, name, noPrint) {
    const render = async w => [await pvThermalOf(await pvReceiptPng(w, png), w)];
    return pvShow({ title: 'معاينة الإيصال', images: await render(width), pdfName: name || 'receipt', width, widths: [{ k: 384, t: 'ورق 58 ملم' }, { k: 576, t: 'ورق 80 ملم' }], render, noPrint: !!noPrint });
}
// زر «معاينة حرارية» في شريط الفاتورة: يفتح تبويب «معاينة الفاتورة» على الوضع الحراري
function pvThermalOpen() { try { readInvoiceFields(); } catch (e) { /* تجاهل */ } prevOpenMode(); }
// معاينة قياسات مختلفة جنباً إلى جنب (بلا زر طباعة): images بتعليق لكل قياس
function pvSizes(images, title) { return pvShow({ title: title || 'معاينة القياسات', images, noPrint: true, pdfName: 'sizes' }); }
function pvThermalCanvases(cvs, name) { return pvShow({ title: 'معاينة الملصقات', images: cvs.map(c => ({ src: c.toDataURL('image/png'), wmm: c.width / 8, hmm: c.height / 8 })), pdfName: name || 'labels' }); }
// صفحات ملصقات A4 كصور (210×297 ملم): html الصفحات + css؛ ترجع المصفوفة أو null عند الفشل
async function pvLabelImages(html, css) {
    const h = Prog.start('تجهيز صفحات الملصقات', { text: 'تصوير صفحات الملصقات...' });
    const host = document.createElement('div'); host.style.cssText = 'position:fixed;left:-12000px;top:0;direction:ltr';
    host.innerHTML = '<style>' + css + '</style>' + html; document.body.appendChild(host);
    try {
        await pvLoad('vendor/html-to-image.js'); try { await document.fonts.ready; } catch (e) { /* تجاهل */ }
        const pgs = [...host.querySelectorAll('.lpg')], images = [];
        for (let i = 0; i < pgs.length; i++) { h.set(10 + Math.round(80 * i / pgs.length), 'صفحة ' + (i + 1) + ' من ' + pgs.length + '...'); images.push({ src: await htmlToImage.toPng(pgs[i], { pixelRatio: 2, backgroundColor: 'white', cacheBust: true }), wmm: 210, hmm: 297 }); }
        h.ok('الصفحات جاهزة');
        return images;
    } catch (e) { h.fail('تعذر تجهيز الصفحات', String(e && e.message || e)); return null; }
    finally { host.remove(); }
}
// معاينة صفحات ملصقات A4
async function pvLabelPages(html, css, name) {
    const images = await pvLabelImages(html, css); if (!images) return false;
    return pvShow({ title: 'معاينة الملصقات', images, pdfName: name || 'labels' });
}

// تهيئة الزر عند التحميل (أيقونة + إظهار/إخفاء حسب الإعداد)
if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", pvBtnSync); else pvBtnSync();

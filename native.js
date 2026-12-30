/* =====================================================
   صيدلية الديوان — جسر تطبيق الأندرويد (Capacitor)
   يعمل فقط داخل تطبيق APK؛ في المتصفح لا يفعل أي شيء.
   الميزات: حفظ الملفات في فولدر Al-Diwan-Pharmacy، قفل البصمة،
   الطباعة الحرارية بالبلوتوث، تذكيرات الصلاحية، ماسح الباركود الأصلي.
   ===================================================== */
(function () {
    'use strict';
    const C = window.Capacitor;
    const IS = !!(C && C.isNativePlatform && C.isNativePlatform());
    const NAT = window.NAT = { is: IS };
    if (!IS) return;
    document.documentElement.classList.add('is-app');

    // في وضع الموقع البعيد (server.url) قد لا تتوفر registerPlugin، فنجرّب عدة طرق للوصول للإضافات الأصلية
    const P = n => {
        try { if (C.Plugins && C.Plugins[n]) return C.Plugins[n]; } catch (e) { /* تجاهل */ }
        try { if (typeof C.registerPlugin === 'function') { const r = C.registerPlugin(n); if (r) return r; } } catch (e) { /* تجاهل */ }
        if (typeof C.nativePromise === 'function') {
            return new Proxy({}, { get: (_, m) => {
                if (m === 'then') return undefined;
                if (m === 'addListener') return (ev, cb) => { let h = null; try { h = C.addListener ? C.addListener(n, ev, cb) : null; } catch (e) { /* تجاهل */ } return Promise.resolve({ remove: () => { try { h && h.remove && h.remove(); } catch (e) { /* تجاهل */ } } }); };
                return o => C.nativePromise(n, m, o || {});
            } });
        }
        return null;
    };
    NAT.plugins = () => ({ DP: !!DP, FS: !!FS, LN: !!LN, BS: !!BS, BIO: !!BIO, TP: !!TP, DU: !!DU, APP: !!APP });
    NAT.ocrOk = () => !!OCR;
    NAT.ocr = img => OCR ? OCR.recognize({ image: img }) : Promise.reject(new Error('قارئ النصوص غير متوفر. حدّث التطبيق من نسخة APK الجديدة.'));
    NAT.bs = () => BS;   // قارئ ML Kit الأصلي (يستعمله السكانر إن توفّر)
    const FS = P('Filesystem'), LN = P('LocalNotifications'), BS = P('BarcodeScanner'),
        BIO = P('BiometricAuthNative'), TP = P('CapacitorThermalPrinter'), DU = P('DiwanUsb'), APP = P('App'), OCR = P('DiwanOcr');
    const KEY = 'diwanNative';
    const cfg = () => { try { return JSON.parse(localStorage.getItem(KEY)) || {}; } catch (e) { return {}; } };
    const setCfg = o => { try { localStorage.setItem(KEY, JSON.stringify(Object.assign(cfg(), o))); } catch (e) { /* تجاهل */ } };
    const ROOT = 'Al-Diwan-Pharmacy';
    NAT.root = ROOT;

    // ---------- 0) الطباعة (window.print لا تعمل داخل WebView الأندرويد) ----------
    const DP = P('DiwanPrint');
    NAT.print = function (title) { if (!DP) return Promise.reject(new Error('إضافة الطباعة غير متوفرة. حدّث التطبيق من نسخة APK الجديدة.')); const c = cfg(); return DP.print({ title: title || document.title || 'Al-Diwan-Pharmacy', paper: c.paperSize || 'A4', orientation: c.orient || 'portrait' }); };
    NAT.printFrame = function (f) {
        if (!DP) return Promise.reject(new Error('إضافة الطباعة غير متوفرة. حدّث التطبيق من نسخة APK الجديدة.'));
        const d = f.contentDocument; const html = '<!doctype html>' + d.documentElement.outerHTML;
        const c = cfg(); return DP.printHtml({ html, base: location.href, title: d.title || 'Al-Diwan-Pharmacy', paper: c.paperSize || 'A4', orientation: c.orient || 'portrait' });
    };
    window.print = function () {
        NAT.print(document.title).catch(e => { try { Swal.fire({ icon: 'error', title: 'تعذرت الطباعة', text: (e && e.message) || String(e), confirmButtonColor: '#0f1c38' }); } catch (x) { /* تجاهل */ } })
            .then(() => { try { window.dispatchEvent(new Event('diwan-afterprint')); } catch (x) { /* تجاهل */ } });
    };

    // ---------- 1) حفظ الملفات تلقائياً ----------
    function subFor(name) {
        const n = String(name).toLowerCase();
        if (/backup|before-/.test(n)) return 'Backups';
        if (/inventory|count|stocktake/.test(n)) return 'Inventory';
        if (/\.pdf$/.test(n) || /invoice/.test(n)) return 'Invoices';
        if (/\.(xlsx|csv)$/.test(n)) return 'Reports';
        return 'Other';
    }
    function blobB64(blob) {
        return new Promise((ok, no) => { const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1] || ''); r.onerror = () => no(r.error); r.readAsDataURL(blob); });
    }
    // يرجع المسار النسبي عند النجاح، وإلا null (فيعود التطبيق للمشاركة المعتادة)
    NAT.saveBlob = async function (blob, filename) {
        if (!FS) return null;
        try {
            const path = ROOT + '/' + subFor(filename) + '/' + filename;
            await FS.writeFile({ path, data: await blobB64(blob), directory: 'DOCUMENTS', recursive: true });
            return 'Documents/' + path;
        } catch (e) { console.warn('NAT.saveBlob', e); window._natErr = String((e && (e.message || e.errorMessage)) || e).slice(0, 140); return null; }
    };

    // مشاركة ملف مباشرة إلى واتساب وغيره (تحتاج إضافة Share في التطبيق؛ إن غابت يعود null فتُستعمل الطرق الأخرى)
    NAT.shareFile = async function (blob, filename, title) {
        const SH = P('Share');
        if (!FS || !SH) return null;
        try {
            const path = 'share/' + filename;
            await FS.writeFile({ path, data: await blobB64(blob), directory: 'CACHE', recursive: true });
            const u = await FS.getUri({ path, directory: 'CACHE' });
            await SH.share({ title: title || filename, files: [u.uri], dialogTitle: 'إرسال الملف' });
            return 'shared';
        } catch (e) { if (/cancel/i.test(String((e && (e.message || e.errorMessage)) || e))) return 'cancelled'; console.warn('NAT.shareFile', e); return null; }
    };

    // قراءة ملف نصي من مجلد النسخ (مثل ملف الصور) ثم ملف .nomedia كي لا تُفهرس محتويات المجلد في معرض الصور
    NAT.readText = async function (rel) {
        if (!FS) return null;
        try { const r = await FS.readFile({ path: ROOT + '/' + rel, directory: 'DOCUMENTS', encoding: 'utf8' }); return typeof r.data === 'string' ? r.data : null; } catch (e) { return null; }
    };
    NAT.nomedia = async function () {
        if (!FS || localStorage.getItem('diwanNomedia') === '1') return;
        try { await FS.writeFile({ path: ROOT + '/Backups/.nomedia', data: 'IA==', directory: 'DOCUMENTS', recursive: true }); localStorage.setItem('diwanNomedia', '1'); } catch (e) { /* تجاهل */ }
    };

    // ---------- زر الرجوع في الهاتف: نعالجه داخل التطبيق بدل الاعتماد على سجل المتصفح ----------
    if (APP && APP.addListener) {
        APP.addListener('backButton', () => {
            try { if (locked) return; if (window.__handleBack && window.__handleBack()) return; } catch (e) { /* تجاهل */ }
            try { if (APP.minimizeApp) APP.minimizeApp(); else APP.exitApp(); } catch (e) { try { APP.exitApp(); } catch (e2) { /* تجاهل */ } }
        });
    }

    // ---------- 2) قفل البصمة ----------
    let locked = false, hiddenAt = 0;
    function lockEl() {
        let el = document.getElementById('natLock');
        if (el) return el;
        el = document.createElement('div'); el.id = 'natLock'; el.setAttribute('dir', 'rtl');
        el.style.cssText = 'position:fixed;inset:0;z-index:2147483000;background:#0f1c38;color:#fff;display:none;flex-direction:column;align-items:center;justify-content:center;gap:18px;font-family:inherit;text-align:center;padding:24px';
        el.innerHTML = '<div style="font-size:3rem">🔒</div><b style="font-size:1.25rem">صيدلية الديوان</b><div style="opacity:.8">التطبيق مقفل. تحقق من هويتك للمتابعة.</div><div id="natErr" style="color:#fecaca;font-size:.8rem;max-width:300px"></div><button type="button" id="natUnlock" style="background:#fff;color:#0f1c38;border:0;border-radius:14px;padding:12px 28px;font-weight:800;font-size:1rem;font-family:inherit">فتح القفل</button>';
        document.body.appendChild(el);
        el.querySelector('#natUnlock').onclick = () => NAT.unlock();
        return el;
    }
    NAT.unlock = async function () {
        if (!BIO) { locked = false; lockEl().style.display = 'none'; return; }
        try {
            await BIO.internalAuthenticate({ reason: 'فتح تطبيق صيدلية الديوان', cancelTitle: 'إلغاء', allowDeviceCredential: true, deviceCredential: true });
            locked = false; lockEl().style.display = 'none';
        } catch (e) {
            const m = String(e && (e.message || e.code) || e), el = lockEl().querySelector('#natErr');
            if (el) el.textContent = /cancel|user_cancel|negative/i.test(m) ? '' : 'تعذر التحقق: ' + m;
        }
    };
    NAT.isLocked = () => !!locked;
    NAT.lockNow = function () {
        if (!cfg().bio) return;
        locked = true; lockEl().style.display = 'flex'; NAT.unlock();
    };
    document.addEventListener('visibilitychange', () => {
        if (document.visibilityState === 'hidden') { hiddenAt = Date.now(); return; }
        if (cfg().bio && hiddenAt && Date.now() - hiddenAt > 30000) NAT.lockNow();
    });
    NAT.setBio = async function (on) {
        if (on && !BIO) { Swal.fire({ icon: 'error', title: 'تعذر تفعيل القفل', text: 'إضافة البصمة غير متوفرة في هذه النسخة.', confirmButtonText: 'حسناً' }); return false; }
        if (on) {
            try {
                const r = await BIO.checkBiometry();
                if (!r.isAvailable && !r.deviceIsSecure) { Swal.fire({ icon: 'info', title: 'غير متاح', text: 'فعّل بصمة الإصبع أو قفل الشاشة في إعدادات الهاتف أولاً.', confirmButtonText: 'حسناً' }); return false; }
                await BIO.internalAuthenticate({ reason: 'تأكيد تفعيل القفل', cancelTitle: 'إلغاء', allowDeviceCredential: true, deviceCredential: true });
            } catch (e) {
                const m = String(e && (e.message || e.code) || e);
                if (!/cancel|negative/i.test(m)) Swal.fire({ icon: 'error', title: 'تعذر تفعيل القفل', text: m, confirmButtonText: 'حسناً' });
                return false;
            }
        }
        setCfg({ bio: !!on }); return true;
    };

    // ---------- 3) الطباعة الحرارية (بلوتوث) ----------
    NAT.printerScan = function () {
        return new Promise(async (ok, no) => {
            if (!TP) return no(new Error('الطابعة غير متاحة'));
            const found = {};
            try {
                const h1 = await TP.addListener('discoverDevices', d => (d.devices || []).forEach(x => { found[x.address] = x; }));
                const h2 = await TP.addListener('discoveryFinish', () => { try { h1.remove(); h2.remove(); } catch (e) { /* */ } ok(Object.values(found)); });
                await TP.startScan();
                setTimeout(() => { try { h1.remove(); h2.remove(); } catch (e) { /* */ } ok(Object.values(found)); }, 12000);
            } catch (e) { no(e); }
        });
    };
    NAT.printerChoose = async function () {
        if (cfg().conn === 'usb') return NAT.usbChoose();
        const h = Prog.start('البحث عن الطابعات', { text: 'جاري البحث عبر البلوتوث...' });
        let list = [];
        try { list = await NAT.printerScan(); h.ok('انتهى البحث'); } catch (e) { h.fail('تعذر البحث', String(e && e.message || e)); return; }
        if (!list.length) { Swal.fire({ icon: 'info', title: 'لم يُعثر على طابعة', text: 'شغّل الطابعة وأقرنها من إعدادات بلوتوث الهاتف، ثم أعد المحاولة.', confirmButtonText: 'حسناً' }); return; }
        const opts = {}; list.forEach(d => { opts[d.address] = (d.name || 'طابعة') + ' — ' + d.address; });
        const r = await Swal.fire({ title: 'اختر الطابعة', input: 'select', inputOptions: opts, showCancelButton: true, confirmButtonText: 'اعتماد', cancelButtonText: 'إلغاء' });
        if (!r.isConfirmed || !r.value) return;
        setCfg({ printer: r.value, printerName: opts[r.value] });
        return r.value;
    };
    // اختيار طابعة USB: الكابل (OTG) موصول بالهاتف والطابعة مشغّلة
    NAT.usbChoose = async function () {
        if (!DU) { Swal.fire({ icon: 'info', title: 'غير متاح', text: 'دعم USB غير موجود في هذه النسخة. حدّث التطبيق من نسخة APK الجديدة.', confirmButtonText: 'حسناً' }); return; }
        const h = Prog.start('البحث عن الطابعات', { text: 'جاري البحث عن طابعة USB...' });
        let list = [], all = null;
        try { const rs = await DU.list(); list = rs.devices || []; all = Array.isArray(rs.all) ? rs.all : null; h.ok('انتهى البحث'); } catch (e) { h.fail('تعذر البحث', String(e && e.message || e)); return; }
        if (!list.length) {
            // تشخيص: ما الذي يراه الهاتف فعلاً على منفذ USB؟ (all غير موجودة في نسخ APK القديمة)
            const CLS = { 1: 'صوت', 2: 'اتصال', 3: 'إدخال (HID)', 7: 'طابعة', 8: 'تخزين', 9: 'موزّع', 10: 'بيانات', 255: 'خاص بالمصنّع' };
            let why = 'وصّل الطابعة بالهاتف بمحوّل OTG وشغّلها، ثم أعد المحاولة.';
            if (all && !all.length) why = 'الهاتف لا يرى أي جهاز على منفذ USB. تحقّق من محوّل OTG والكابل وتشغيل الطابعة، وجرّب فلاشة ذاكرة للتأكد من المحوّل.';
            else if (all) why = 'الهاتف يرى الأجهزة التالية لكن لا يوجد بينها ما يصلح للطباعة:<br>' + all.map(d => '<b dir="ltr">' + escapeHtml(d.name || d.key) + '</b> (' + escapeHtml(d.key) + ') — ' + (d.itf || []).map(f => escapeHtml(CLS[f.cls] || ('صنف ' + f.cls)) + (f.out ? ' (يقبل الإرسال)' : '')).join('، ')).join('<br>');
            Swal.fire({ icon: 'info', title: 'لم يُعثر على طابعة USB', html: '<div style="font-size:.9rem;line-height:1.8">' + why + '</div>', confirmButtonText: 'حسناً' }); return;
        }
        let pick = list[0];
        if (list.length > 1) {
            const opts = {}; list.forEach(d => { opts[d.key] = d.name; });
            const r = await Swal.fire({ title: 'اختر الطابعة', input: 'select', inputOptions: opts, showCancelButton: true, confirmButtonText: 'اعتماد', cancelButtonText: 'إلغاء' });
            if (!r.isConfirmed || !r.value) return;
            pick = list.find(d => d.key === r.value) || list[0];
        }
        setCfg({ usbKey: pick.key, usbName: pick.name });
        return pick.key;
    };
    // البلوتوث يقبل اتصالاً واحداً فعّالاً: نقطع الاتصال بعد كل طباعة (افتراضياً) فتبقى الطابعة متاحة لجهاز آخر
    NAT.autoDisc = () => cfg().autoDisc !== false;
    async function btRelease() { if (cfg().conn === 'usb' || !NAT.autoDisc() || !TP) return; await new Promise(r => setTimeout(r, 700)); try { await TP.disconnect(); } catch (e) { /* قد تكون مقطوعة أصلاً */ } }
    function captureBill() { return window.pvCaptureBill ? pvCaptureBill() : captureBillRaw(); }   // لقطة واحدة موحّدة مع المعاينة (متسلسلة ومخزّنة مؤقتاً)
    async function captureBillRaw() {
        await new Promise((ok, no) => { if (window.htmlToImage) return ok(); const s = document.createElement('script'); s.src = 'vendor/html-to-image.js'; s.onload = ok; s.onerror = () => no(new Error('تعذر تحميل أداة التصوير')); document.head.appendChild(s); });
        const sheet = document.getElementById('billSheet');
        if (!sheet) throw new Error('الفاتورة غير جاهزة');
        const bv = document.getElementById('billView'), pane = document.getElementById('billPane-new'), keep = [bv, pane].map(e => e ? e.style.cssText : '');
        if (!sheet.offsetWidth) {
            if (bv) bv.style.cssText += ';display:block !important;position:fixed !important;left:-12000px !important;top:0 !important;width:820px !important;height:auto !important;overflow:visible !important;';
            if (pane) pane.style.cssText += ';display:block !important;';
        }
        document.body.classList.add('capturing-bill'); await new Promise(r => setTimeout(r, 120));
        try {
            if (!sheet.offsetWidth) throw new Error('تعذر تجهيز صفحة الفاتورة للتصوير');
            return await htmlToImage.toPng(sheet, { pixelRatio: 1.2, backgroundColor: '#ffffff', cacheBust: true, filter: n => !(n.classList && n.classList.contains('no-print')) });
        } finally { document.body.classList.remove('capturing-bill'); if (bv) bv.style.cssText = keep[0]; if (pane) pane.style.cssText = keep[1]; }
    }
    // تحويل صورة الفاتورة إلى أوامر ESC/POS (GS v 0) للإرسال عبر USB: عرض 384 نقطة لورق 58 ملم و576 لورق 80 ملم
    async function pngToEscPos(png, width, receipt) {
        const img = await new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => no(new Error('تعذر قراءة صورة الفاتورة')); i.src = png; });
        const W = width, H = Math.max(1, Math.round(img.height * W / img.width)), cv = document.createElement('canvas'); cv.width = W; cv.height = H;
        const cx = cv.getContext('2d'); cx.fillStyle = '#fff'; cx.fillRect(0, 0, W, H); cx.drawImage(img, 0, 0, W, H);
        const px = cx.getImageData(0, 0, W, H).data, wb = W / 8, out = [0x1B, 0x40, 0x1B, 0x61, 0x01];
        for (let y0 = 0; y0 < H; y0 += 128) {
            const rows = Math.min(128, H - y0);
            out.push(0x1D, 0x76, 0x30, 0x00, wb & 255, wb >> 8, rows & 255, rows >> 8);
            for (let y = y0; y < y0 + rows; y++) for (let bx = 0; bx < wb; bx++) {
                let v = 0;
                for (let k = 0; k < 8; k++) { const i = (y * W + bx * 8 + k) * 4; if (px[i] * 0.299 + px[i + 1] * 0.587 + px[i + 2] * 0.114 < 170) v |= 0x80 >> k; }
                out.push(v);
            }
        }
        if (receipt !== false) out.push(0x1B, 0x64, 0x05, 0x1D, 0x56, 0x42, 0x00);   // تغذية 5 أسطر ثم قص (تتجاهله الطابعات بلا قاطع)؛ الملصقات بلا تغذية إضافية
        const u = Uint8Array.from(out); let bin = '';
        for (let i = 0; i < u.length; i += 8192) bin += String.fromCharCode.apply(null, u.subarray(i, i + 8192));
        return btoa(bin);
    }
    // يتأكد من وجود طابعة محفوظة للطريقة المطلوبة (يفتح نافذة الاختيار عند الحاجة)
    NAT.ensurePrinter = async function (how) {
        if (how === 'bt' || how === 'usb') setCfg({ conn: how });
        const usb = cfg().conn === 'usb';
        if (usb ? !DU : !TP) { Swal.fire({ icon: 'info', title: 'غير متاح', text: 'هذه الطريقة غير متوفرة في هذه النسخة من التطبيق.', confirmButtonText: 'حسناً' }); return null; }
        return (usb ? cfg().usbKey : cfg().printer) || await NAT.printerChoose() || null;
    };
    // يرسل صوراً (PNG) جاهزة بعرض الورق إلى الطابعة الحرارية بلا تغذية أو قص إضافي (للملصقات)
    NAT.printPngs = async function (pngs, o) {
        const usb = cfg().conn === 'usb', addr = usb ? cfg().usbKey : cfg().printer, h = o.h;
        if (!addr) throw new Error('لم تُحدَّد طابعة');
        if (!usb) { try { if (!(await TP.isConnected()).state) await TP.connect({ address: addr }); } catch (e) { await TP.connect({ address: addr }); } }
        try {
            for (let i = 0; i < pngs.length; i++) {
                if (h) h.set(30 + Math.round(60 * i / pngs.length), 'إرسال الدفعة ' + (i + 1) + ' من ' + pngs.length + '...');
                if (usb) await DU.print({ key: addr, data: await pngToEscPos(pngs[i], o.width, false) });
                else { await TP.begin(); await TP.limitWidth({ width: o.width }); await TP.align({ alignment: 'center' }); await TP.image({ image: pngs[i] }); await TP.write(); }
            }
        } finally { await btRelease(); }
    };
    NAT.pngToEscPos = pngToEscPos;
    NAT.printBill = async function (how) {   // how: 'bt' | 'usb' من نافذة طريقة الطباعة؛ بلا قيمة = ما في الإعدادات
        if (how === 'bt' || how === 'usb') setCfg({ conn: how });
        const usb = cfg().conn === 'usb';
        if (usb ? !DU : !TP) return;
        let addr = usb ? cfg().usbKey : cfg().printer;
        if (!addr) addr = await NAT.printerChoose();
        if (!addr) return;
        let h = Prog.start('الطباعة الحرارية', { text: 'تصوير الفاتورة...' });
        try {
            const intl = typeof rcStyle === 'function';
            let png = intl && rcStyle() === 'intl' ? null : await captureBill();
            if (typeof pvOn === 'function' && pvOn()) {   // معاينة قبل الطباعة (اختيارية من الإعدادات)
                h.ok('المعاينة جاهزة');
                const wch = await pvThermalReceipt(png, cfg().paper === 80 ? 576 : 384, (typeof bill !== 'undefined' && bill && bill.no) ? bill.no : 'receipt');
                if (!wch) return;
                setCfg({ paper: wch === 576 ? 80 : 58 });   // يُطبع بالعرض الذي شاهدته في المعاينة
                h = Prog.start('الطباعة الحرارية', { text: 'الاتصال بالطابعة...' });
            }
            if (intl) png = rcStyle() === 'intl' ? await rcCapture(cfg().paper === 80 ? 576 : 384) : (png || await captureBill());   // التصميم المختار (قد يتبدل داخل المعاينة)
            if (usb) {
                h.set(55, 'تجهيز الفاتورة للطابعة...');
                const data = await pngToEscPos(png, cfg().paper === 80 ? 576 : 384);
                h.set(80, 'إرسال الفاتورة عبر USB...');
                await DU.print({ key: addr, data });
                h.ok('تمت الطباعة'); return;
            }
            h.set(45, 'الاتصال بالطابعة...');
            try { if (!(await TP.isConnected()).state) await TP.connect({ address: addr }); } catch (e) { await TP.connect({ address: addr }); }
            h.set(70, 'إرسال الفاتورة...');
            await TP.begin();
            await TP.limitWidth({ width: cfg().paper === 80 ? 576 : 384 });
            await TP.align({ alignment: 'center' });
            await TP.image({ image: png });
            await TP.feedCutPaper({ half: false });
            await TP.write();
            await btRelease();
            h.ok('تمت الطباعة');
        } catch (e) { await btRelease(); h.fail('تعذرت الطباعة', String(e && e.message || e)); }
    };

    // ---------- 4) تذكيرات الصلاحية اليومية ----------
    NAT.refreshReminders = async function () {
        if (!LN) return;
        try {
            await LN.cancel({ notifications: [{ id: 7001 }] });
            if (!cfg().remind) return;
            const perm = await LN.checkPermissions();
            if (perm.display !== 'granted') { const q = await LN.requestPermissions(); if (q.display !== 'granted') return; }
            let ex = 0, soon = 0;
            if (typeof products !== 'undefined' && typeof alertKinds === 'function') products.forEach(p => { const k = alertKinds(p); if (k.expired) ex++; else if (k.m1) soon++; });
            const body = ex || soon ? `منتهية: ${ex} — تنتهي خلال شهر: ${soon}` : 'راجع تنبيهات الصلاحية والمخزون.';
            await LN.schedule({ notifications: [{ id: 7001, title: 'صيدلية الديوان — تنبيه الصلاحية', body, schedule: { on: { hour: 9, minute: 0 }, allowWhileIdle: true } }] });
        } catch (e) { console.warn('reminders', e); }
    };
    NAT.setRemind = async function (on) { setCfg({ remind: !!on }); await NAT.refreshReminders(); return true; };

    // ---------- 5) ماسح الباركود: يبقى ماسح التطبيق المعتاد (فيه مربع اسم المادة ومربع رقم الباركود) ----------

    // ---------- 6) إعدادات التطبيق داخل شاشة الجرد (للمدير) ----------
    function sw(id, on, label) {
        return `<label class="cn-sw"><input type="checkbox" id="${id}" ${on ? 'checked' : ''}><span>${label}</span></label>`;
    }
    // صفحة مستقلة ضمن الإعدادات: بطاقة «إعدادات التطبيق» تفتح نافذة بالخيارات
    NAT.openSettings = function (again) {
        const c = cfg();
        Swal.fire({
            title: '📱 إعدادات التطبيق', showConfirmButton: false, showCloseButton: false,
            html: `<div class="sw-form" style="text-align:right">
                ${sw('natBio', c.bio, 'قفل التطبيق بالبصمة أو قفل الشاشة')}
                ${sw('natRem', c.remind, 'تذكير يومي الساعة 9 صباحاً بالمواد المنتهية والقريبة من الانتهاء')}
                <button type="button" class="icon-btn" id="natPrnSet" style="margin-top:10px;width:100%">🖨️ إعدادات الطباعة</button>
                <p style="font-size:.75rem;color:var(--text-sub);margin-top:10px">تُحفظ الملفات تلقائياً في: Documents/${ROOT}</p></div>`,
            didOpen: () => {
                const g = id => document.getElementById(id);
                g('natBio').onchange = async e => { const ok = await NAT.setBio(e.target.checked); if (!ok) e.target.checked = !e.target.checked; };
                g('natRem').onchange = e => NAT.setRemind(e.target.checked);
                g('natPrnSet').onclick = () => NAT.printSettings();
            }
        });
    };
    // كل ما يتعلق بالطباعة في مكان واحد: الورق الافتراضي للطباعة العادية + الطابعة الحرارية
    NAT.printSettings = function () {
        const c = cfg(), ps = c.paperSize || 'A4', ori = c.orient || 'portrait';
        const opt = (v, t, cur) => `<option value="${v}" ${cur === v ? 'selected' : ''}>${t}</option>`;
        Swal.fire({
            title: '🖨️ إعدادات الطباعة', showConfirmButton: false, showCloseButton: false,
            html: `<div class="sw-form" style="text-align:right">
                <b style="font-size:.84rem">الطباعة العادية (فواتير، تقارير، وصفات، ملصقات)</b>
                <label>حجم الورق الافتراضي<select id="natPaper">${opt('A4', 'A4', ps)}${opt('A5', 'A5', ps)}${opt('LETTER', 'Letter', ps)}${opt('LEGAL', 'Legal', ps)}</select></label>
                <label>اتجاه الورق<select id="natOri">${opt('portrait', 'عمودي', ori)}${opt('landscape', 'أفقي', ori)}</select></label>
                <b style="font-size:.84rem;margin-top:8px;display:block">الطابعة الحرارية (إيصال البيع)</b>
                <label>طريقة الاتصال بالطابعة الحرارية<select id="natConn">${opt('bt', 'بلوتوث', c.conn || 'bt')}${opt('usb', 'USB (كابل OTG)', c.conn || 'bt')}</select></label>
                ${sw('natP80', c.paper === 80, 'عرض ورق الطابعة 80 ملم (الافتراضي 58 ملم)')}
                <button type="button" class="icon-btn" id="natPrn" style="margin-top:6px;width:100%">🖨️ اختيار الطابعة الحرارية${(c.conn === 'usb' ? c.usbName : c.printerName) ? ' — ' + escapeHtml(c.conn === 'usb' ? c.usbName : c.printerName) : ''}</button>
                <button type="button" class="icon-btn" id="natBack" style="margin-top:10px;width:100%">← رجوع</button></div>`,
            didOpen: () => {
                const g = id => document.getElementById(id);
                g('natPaper').onchange = e => setCfg({ paperSize: e.target.value });
                g('natOri').onchange = e => setCfg({ orient: e.target.value });
                g('natConn').onchange = e => { setCfg({ conn: e.target.value }); NAT.printSettings(); };
                g('natP80').onchange = e => { setCfg({ paper: e.target.checked ? 80 : 58 }); try { pvPut({ pw: e.target.checked ? 576 : 384 }); } catch (x) { /* تجاهل */ } };
                g('natPrn').onclick = async () => { await NAT.printerChoose(); NAT.printSettings(); };
                g('natBack').onclick = () => Swal.close();
            }
        });
    };
    NAT.cfg = cfg; NAT.setCfg = setCfg;
    window.natOpenSettings = () => NAT.openSettings();

    // إظهار الحقل الذي يُكتب فيه فوق لوحة المفاتيح
    document.addEventListener('focusin', e => {
        const t = e.target; if (!t || !/^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName)) return;
        setTimeout(() => { try { t.scrollIntoView({ block: 'center', behavior: 'smooth' }); } catch (er) { /* تجاهل */ } }, 350);
    });

    // عند الفتح: قفل ثم تحديث التذكير بعد تحميل البيانات
    document.addEventListener('DOMContentLoaded', () => { if (cfg().bio) NAT.lockNow(); });
    if (document.readyState !== 'loading' && cfg().bio) NAT.lockNow();
    setTimeout(() => NAT.refreshReminders(), 15000);

    // الفتح السريع من أيقونات الشاشة/الاختصارات: pos = شاشة البيع، scan = فاحص المادة (يرسلها الجزء الأصلي بعد جاهزية الصفحة)
    window.dwLaunch = function (t) {
        if (window.__dwT === t && Date.now() - (window.__dwAt || 0) < 4000) return;   // الإطلاق نفسه وصل بطريقتين: ننفذه مرة واحدة
        window.__dwT = t; window.__dwAt = Date.now();
        try { flightLog('dwLaunch', t); } catch (e) { /* تجاهل */ }
        if (window.__dwLoop) return;   // حلقة انتظار واحدة فقط: لا نكرر الإغلاق/الفتح
        window.__dwLoop = true;
        const shownId = id => { const e = document.getElementById(id); return !!e && getComputedStyle(e).display !== 'none'; };
        const already = () => t === 'pos' ? (shownId('p2Ov') || shownId('posOv')) : (shownId('scanView') || shownId('barcodeModal'));
        const clear = () => document.documentElement.classList.remove('dw-go');
        let tries = 0;
        const go = () => {
            tries++;
            const ready = typeof currentView !== 'undefined' && !['splash', 'login', ''].includes(currentView) && typeof products !== 'undefined';
            const locked = !!(NAT.isLocked && NAT.isLocked());
            if (!ready || locked) { if (tries < 150) setTimeout(go, 400); else { window.__dwLoop = false; clear(); } return; }
            window.__dwLoop = false;
            if (already()) { window.__dwDirect = t; try { flightLog('dwLaunch-skip', t); } catch (e) { /* تجاهل */ } setTimeout(clear, 250); return; }   // الشاشة مفتوحة أصلاً: لا نغلقها ونعيد فتحها
            try {
                if (window.__closeAllLayers) window.__closeAllLayers();
                if (t === 'pos' && typeof posOpen === 'function' && can('sell')) { window.__dwDirect = 'pos'; posOpen(); }
                else if (t === 'scan' && typeof scGo === 'function' && can('scan')) { window.__dwDirect = 'scan'; scGo(); }
            } catch (e) { /* تجاهل */ }
            setTimeout(clear, 250);
            window.__dwWant = t;   // الشاشة مطلوبة حتى يخرج المستخدم منها بنفسه
            // حارس: خلال 10 ثوانٍ، وعند كل عودة للتطبيق، إن أُغلقت الشاشة دون قرار من المستخدم (مثلاً تهيئة الصفحة أو إعادة تحميلها) نعيد فتحها
            const keep = () => { if (window.__dwWant !== t) return; if (!already() && !window.__dwNav) { try { flightLog('dwKeep-reopen', t); } catch (e) { /* تجاهل */ } try { if (t === 'pos' && can('sell')) { window.__dwDirect = 'pos'; posOpen(); } else if (t === 'scan' && can('scan')) { window.__dwDirect = 'scan'; scGo(); } } catch (e) { /* تجاهل */ } } };
            let n = 0; const iv = setInterval(() => { keep(); if (++n > 14 || window.__dwWant !== t) clearInterval(iv); }, 700);
            if (!window.__dwVis) { window.__dwVis = true; document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && window.__dwWant) setTimeout(() => { const w = window.__dwWant; if (w === 'pos' ? !(shownId('p2Ov') || shownId('posOv')) : !(shownId('scanView') || shownId('barcodeModal'))) { try { flightLog('dwKeep-resume', w); } catch (e) { /* تجاهل */ } try { if (w === 'pos' && can('sell')) { window.__dwDirect = 'pos'; posOpen(); } else if (w === 'scan' && can('scan')) { window.__dwDirect = 'scan'; scGo(); } } catch (e) { /* تجاهل */ } } }, 400); }); }
        };
        go();
    };
    NAT.exit = () => { try { flightLog('nat-exit'); } catch (e) { /* تجاهل */ } window.__dwWant = ''; window.__dwT = ''; window.__dwAt = 0; try { history.replaceState(null, '', location.pathname); } catch (e) { /* تجاهل */ }   // نمسح وسم الوجهة كي لا تعيد إعادة تحميل الصفحة فتح البيع بعد الخروج منه
        try { if (APP && APP.minimizeApp) APP.minimizeApp(); else if (APP && APP.exitApp) APP.exitApp(); } catch (e) { /* تجاهل */ } };
    // الإغلاق المباشر: إذا فُتح التطبيق من أيقونة البيع/الفاحص فإغلاق الشاشة يخرج من التطبيق بدل الرجوع للرئيسية
    window.addEventListener('load', () => {
        const shown = id => { const e = document.getElementById(id); return !!e && getComputedStyle(e).display !== 'none'; };
        const check = tgt => setTimeout(() => {
            if (window.__dwDirect !== tgt || window.__dwNav) return;
            const open = tgt === 'pos' ? (shown('posOv') || shown('p2Ov')) : (shown('scanView') || shown('barcodeModal'));
            if (!open) { window.__dwDirect = ''; NAT.exit(); }
        }, 350);
        const wrap = (name, tgt) => { const o = window[name]; if (typeof o !== 'function') return; window[name] = function () { const r = o.apply(this, arguments); check(tgt); return r; }; };
        wrap('posClose', 'pos'); wrap('p2Close', 'pos'); wrap('scClose', 'scan'); wrap('closeBarcodeScanner', 'scan');
        const ca = window.__closeAllLayers;
        if (typeof ca === 'function') window.__closeAllLayers = function () { window.__dwNav = true; window.__dwDirect = ''; try { return ca.apply(this, arguments); } finally { setTimeout(() => { window.__dwNav = false; }, 0); } };
    });
    if (window.__dwGo) window.dwLaunch(window.__dwGo);
})();

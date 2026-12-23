/* =====================================================
   استيراد فاتورة المذخر (صورة / PDF) إلى شاشة الوارد — الواجهة
   الفكرة: طبقة تعبئة فقط. القراءة (ML Kit أو طبقة نص PDF) ← تحليل ← مطابقة مع المخزن ← مراجعة ← إضافة بنود إلى مسودة الوارد،
   ثم يحفظ المستخدم بالطريقة المعتادة (puSave0) فلا يتغير أي منطق مخزون/دفعات.
   الذاكرة: لكل مذخر خريطة impMap داخل سجل المذخر في pharmacy_suppliers (نفس صلاحية «المشتريات») وتدخل النسخة الكاملة تلقائياً.
   ===================================================== */
(function () {
    'use strict';
    var C = window.ImpCore, imp = null, fzIdx = null, fzFor = null;
    var $ = function (id) { return document.getElementById(id); };
    var esc = function (s) { return (typeof escapeHtml === 'function') ? escapeHtml(String(s == null ? '' : s)) : String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
    var pName = function (p) { return (typeof dispName === 'function') ? dispName(p) : (p.name || ''); };
    var byId = function (id) { return products.find(function (p) { return p.id === id; }); };
    var supRec = function (name) { var k = puKey(name); return puSuppliers.find(function (s) { return puKey(s.name) === k; }); };
    var fmtExp = function (iso) { return iso ? iso.slice(5, 7) + '/' + iso.slice(0, 4) : ''; };
    var fmtNum = function (n) { return (Number(n) || 0).toLocaleString('en-US'); };

    /* ---------- القارئ ---------- */
    function loadScript(src) {
        return new Promise(function (ok, no) {
            if ([].some.call(document.scripts, function (x) { return x.src && x.src.endsWith(src); })) return ok();
            var e = document.createElement('script'); e.src = src; e.onload = ok; e.onerror = function () { no(new Error('تعذر تحميل أداة القراءة')); }; document.head.appendChild(e);
        });
    }
    function fileToCanvas(file) {
        return new Promise(function (ok, no) {
            var url = URL.createObjectURL(file), im = new Image();
            im.onload = function () {
                var mx = 2400, k = Math.min(1, mx / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement('canvas');
                c.width = Math.round(im.naturalWidth * k); c.height = Math.round(im.naturalHeight * k);
                c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); URL.revokeObjectURL(url); ok(c);
            };
            im.onerror = function () { URL.revokeObjectURL(url); no(new Error('تعذّر فتح الصورة')); };
            im.src = url;
        });
    }
    function ocrCanvas(c) {
        if (!(window.NAT && NAT.ocrOk && NAT.ocrOk())) return Promise.reject(new Error('قراءة الصور متاحة في تطبيق الجوال فقط (بعد تحديث التطبيق). على الحاسوب استعمل ملف PDF رقمي.'));
        return NAT.ocr(c.toDataURL('image/jpeg', 0.92)).then(function (r) { return r.words.map(function (w) { return { t: w.t, l: w.l, r: w.r, t0: w.t0, b: w.b }; }); });
    }
    async function readPdf(file) {
        await loadScript('vendor/pdf.min.js');
        pdfjsLib.GlobalWorkerOptions.workerSrc = 'vendor/pdf.worker.min.js';
        var doc = await pdfjsLib.getDocument({ data: new Uint8Array(await file.arrayBuffer()) }).promise, all = [], PH = 3000;
        for (var n = 1; n <= Math.min(doc.numPages, 10); n++) {
            var pg = await doc.getPage(n), vp = pg.getViewport({ scale: 1 }), tc = await pg.getTextContent();
            var w = C.wordsFromPdfItems(tc.items, n - 1, PH);
            if (w.map(function (x) { return x.t; }).join('').length < 20) {   // صفحة ممسوحة ضوئياً: نرسمها ونقرأها بالقارئ
                var sc = 2, cv = document.createElement('canvas'), v2 = pg.getViewport({ scale: sc });
                cv.width = v2.width; cv.height = v2.height;
                await pg.render({ canvasContext: cv.getContext('2d'), viewport: v2 }).promise;
                w = (await ocrCanvas(cv)).map(function (x) { return { t: x.t, l: x.l, r: x.r, t0: x.t0 + (n - 1) * PH, b: x.b + (n - 1) * PH }; });
            }
            all = all.concat(w);
        }
        return all;
    }

    /* ---------- الأيقونة والشيت ---------- */
    window.impOpen = function () {
        if (typeof pu === 'undefined' || !pu) return;
        puReadFields();
        if (pu.gift) { Swal.fire({ icon: 'info', title: 'غير متاح هنا', text: 'استيراد الفاتورة للوارد العادي فقط.' }); return; }
        var sup = String(pu.supplier || '').trim();
        if (!sup) { Swal.fire({ icon: 'info', title: 'اختر المذخر أولاً', text: 'يحفظ التطبيق ما تعلّمه لكل مذخر على حدة، لذا اكتب اسم المذخر ثم استورد فاتورته.' }); var f = $('puSupplier'); if (f) f.focus(); return; }
        var ov = $('impOv'); if (!ov) { ov = document.createElement('div'); ov.id = 'impOv'; ov.className = 'imp-ov'; document.body.appendChild(ov); }
        ov.innerHTML = '<div class="imp-sheet" role="dialog" aria-label="استيراد فاتورة المذخر"><div class="imp-sh-t">استيراد فاتورة «' + esc(sup) + '»</div>' +
            '<button type="button" class="imp-opt" data-src="cam">تصوير الفاتورة بالكاميرا</button>' +
            '<button type="button" class="imp-opt" data-src="gal">اختيار صورة من المعرض</button>' +
            '<button type="button" class="imp-opt" data-src="pdf">اختيار ملف PDF</button>' +
            '<button type="button" class="imp-opt imp-opt-x" data-src="x">إلغاء</button></div>';
        ov.className = 'imp-ov imp-sheetmode'; ov.style.display = 'flex';
        ov.onclick = function (e) {
            var b = e.target.closest('[data-src]');
            if (!b) { if (e.target === ov) ov.style.display = 'none'; return; }
            var s = b.getAttribute('data-src'); if (s === 'x') { ov.style.display = 'none'; return; }
            pick(s, sup);
        };
    };
    function pick(src, sup) {
        var inp = document.createElement('input'); inp.type = 'file';
        inp.accept = src === 'pdf' ? 'application/pdf' : 'image/*'; if (src === 'cam') inp.setAttribute('capture', 'environment');
        inp.onchange = function () { var f = inp.files && inp.files[0]; if (f) run(f, src === 'pdf', sup); };
        inp.click();
    }
    async function run(file, isPdf, sup) {
        var ov = $('impOv'); if (ov) ov.style.display = 'none';
        var x = (typeof Prog !== 'undefined') ? Prog.start('قراءة الفاتورة') : null;
        try {
            var words = isPdf ? await readPdf(file) : await ocrCanvas(await fileToCanvas(file));
            var res = C.parseLines(words);
            if (!res.rows.length) { if (x) Prog.end(x, 'fail', 'لم أجد مواد في الفاتورة'); Swal.fire({ icon: 'warning', title: 'لم تُقرأ مواد', text: 'تأكد أن الصورة واضحة ومستقيمة وتظهر جدول المواد كاملاً، أو جرّب ملف PDF.' }); return; }
            try { var sg = C.suggestMissing(res); if (sg) { res.rows.push(sg.row); res.unparsed = res.unparsed.filter(function (t) { return t !== sg.text; }); } } catch (e) { /* تجاهل */ }   // سطر ناقص الأرقام: اقتراح للتأكيد من فرق المجموع
            var rec = supRec(sup), map = (rec && rec.impMap) ? JSON.parse(JSON.stringify(rec.impMap)) : {};
            var rows = C.match(res.rows, products, map, { nameOf: pName });
            imp = { sup: sup, rows: rows, map: map, dirty: false, totals: res.totals, unparsed: res.unparsed || [] };
            rows.forEach(function (r) { r.exp = r.expiry || ''; r.skip = false; r.picked = false; });
            if (x) Prog.end(x, 'ok', 'تمت القراءة');
            render();
        } catch (e) { if (x) Prog.end(x, 'fail', 'تعذّرت القراءة'); Swal.fire({ icon: 'error', title: 'تعذّرت قراءة الفاتورة', text: String((e && e.message) || e) }); }
    }

    /* ---------- المراجعة ---------- */
    function rowHtml(r, i) {
        var p = r.pid != null ? byId(r.pid) : null, cls = r.skip ? 'imp-sk' : (r.state === 'green' ? 'imp-g' : r.state === 'yellow' ? 'imp-y' : 'imp-r');
        var nm = p ? pName(p) : r.raw;
        return '<div class="imp-row ' + cls + '" data-i="' + i + '"><div class="imp-top"><i class="imp-dot"></i>' +
            '<button type="button" class="imp-pn" dir="auto" data-act="pick">' + esc(nm) + '</button>' +
            '<button type="button" class="imp-mini" data-act="skip">' + (r.skip ? 'استرجاع' : 'تخطي') + '</button></div>' +
            '<div class="imp-inv">' + esc(r.raw) + '</div>' +
            (r.note ? '<div class="imp-note">' + esc(r.note) + '</div>' : '') +
            '<div class="imp-act">' +
            (!r.skip && r.state === 'yellow' && p ? '<button type="button" class="imp-mini imp-ok" data-act="ok">تأكيد هذه المادة</button>' : '') +
            (!r.skip && r.state === 'red' ? '<button type="button" class="imp-mini imp-ok" data-act="pick">ربط بمادة من المخزن</button>' : '') +
            (!r.skip && r.mem ? '<button type="button" class="imp-mini" data-act="forget">نسيان هذا الربط</button>' : '') + '</div>' +
            '<div class="imp-f"><label><span>الكمية</span><input inputmode="numeric" data-f="qty" value="' + esc(r.qty) + '"></label>' +
            '<label><span>البونص</span><input inputmode="numeric" data-f="bonus" value="' + esc(r.bonus || '') + '"></label>' +
            '<label><span>السعر</span><input inputmode="numeric" data-f="price" value="' + esc(r.price) + '"></label>' +
            '<label><span>الانتهاء</span><input inputmode="numeric" data-f="exp" dir="ltr" placeholder="1228" value="' + esc(fmtExp(r.exp)) + '"></label></div></div>';
    }
    function counts() {
        var g = 0, y = 0, rd = 0, sk = 0, noExp = 0, sum = 0;
        imp.rows.forEach(function (r) {
            sum += (Number(r.qty) || 0) * (Number(r.price) || 0);   // فحص المجموع يشمل كل المواد المقروءة ولو تُخطّيت
            if (r.skip) { sk++; return; }
            if (r.state === 'green') g++; else if (r.state === 'yellow') y++; else rd++;
            if (!r.exp) noExp++;
        });
        return { g: g, y: y, r: rd, sk: sk, noExp: noExp, sum: sum };
    }
    function foot() {
        var c = counts(), t = imp.totals, tot = t ? Math.max.apply(null, t.nums) : 0, ft = $('impFoot'); if (!ft) return;
        var chk = '';
        if (tot > 0) chk = Math.abs(c.sum - tot) <= Math.max(5, tot * 0.002) ? '<span class="imp-okt">المجموع مطابق للفاتورة</span>' : '<span class="imp-bad">مجموع المواد ' + fmtNum(c.sum) + ' والفاتورة ' + fmtNum(tot) + ' — راجع الكميات والأسعار</span>';
        var left = c.y + c.r;
        ft.innerHTML = '<div class="imp-sum"><b>' + c.g + '</b> مؤكدة · <b>' + c.y + '</b> للتأكيد · <b>' + c.r + '</b> غير مربوطة' + (c.sk ? ' · ' + c.sk + ' متخطاة' : '') + (c.noExp ? ' · ' + c.noExp + ' بلا تاريخ' : '') + '</div>' + (chk ? '<div class="imp-chk">' + chk + '</div>' : '') +
            '<button type="button" class="imp-go" data-act="apply"' + (left ? ' disabled' : '') + '>' + (left ? 'أكمل المواد الصفراء والحمراء أو تخطَّها' : 'إضافة إلى الوارد') + '</button>';
    }
    function render() {
        var ov = $('impOv'); if (!ov) return;
        ov.className = 'imp-ov imp-full'; ov.style.display = 'flex';
        ov.innerHTML = '<div class="imp-page"><div class="imp-hd"><button type="button" class="imp-mini" data-act="close">إغلاق</button><b>مراجعة فاتورة «' + esc(imp.sup) + '»</b></div>' +
            '<div class="imp-list" id="impList">' + imp.rows.map(rowHtml).join('') + (imp.unparsed.length ? '<details class="imp-unp"><summary>سطور لم تُفهم (' + imp.unparsed.length + ') — أضفها يدوياً إن كانت مواد</summary>' + imp.unparsed.map(function (t) { return '<div class="imp-inv">' + esc(t) + '</div>'; }).join('') + '</details>' : '') + '</div><div class="imp-foot" id="impFoot"></div></div>';
        foot();
        ov.onclick = onClick; ov.oninput = onInput; ov.onfocusout = onBlur;
    }
    function redo(i) { var el = document.querySelector('#impList .imp-row[data-i="' + i + '"]'); if (el) { el.outerHTML = rowHtml(imp.rows[i], i); } foot(); }
    function idxOf(e) { var rw = e.target.closest('.imp-row'); return rw ? +rw.getAttribute('data-i') : -1; }
    async function onClick(e) {
        var b = e.target.closest('[data-act]'); if (!b) return; var a = b.getAttribute('data-act'), i = idxOf(e), r = imp.rows[i];
        if (a === 'close') { if (await askSure('إغلاق المراجعة؟', 'لن يُضاف شيء إلى الوارد.', 'نعم، أغلق')) { $('impOv').style.display = 'none'; imp = null; } }
        else if (a === 'skip' && r) { r.skip = !r.skip; redo(i); }
        else if (a === 'ok' && r) { r.state = 'green'; r.picked = true; r.note = ''; redo(i); }
        else if (a === 'pick' && r) choose(i);
        else if (a === 'forget' && r) {
            delete imp.map[r.key]; await saveMap();
            var nr = C.match([{ raw: r.raw, qty: r.qty, price: r.price, value: r.value, bonus: r.bonus, expiry: r.exp, pack: r.pack }], products, imp.map, { nameOf: pName })[0];
            r.state = nr.state; r.pid = nr.pid; r.alts = nr.alts; r.note = nr.note; r.mem = false; r.picked = false; redo(i);
        }
        else if (a === 'apply') apply();
    }
    // أرقام لوحة المفاتيح العربية (٠-٩ والفارسية ۰-۹) تُحوَّل لأرقام لاتينية قبل أي معالجة
    function latin(v) { return String(v == null ? '' : v).replace(/[٠-٩]/g, function (c) { return String(c.charCodeAt(0) - 0x660); }).replace(/[۰-۹]/g, function (c) { return String(c.charCodeAt(0) - 0x6F0); }); }
    var expTimer = null;
    function onInput(e) {
        var f = e.target.getAttribute && e.target.getAttribute('data-f'); if (!f) return; var i = idxOf(e), r = imp.rows[i]; if (!r) return;
        if (f === 'exp') {
            var d = latin(e.target.value).replace(/\D/g, ''), iso = C.expParse(d);
            clearTimeout(expTimer);
            if (iso && (d.length === 4 || d.length === 6)) { r.exp = iso; e.target.value = fmtExp(iso); advance(i); foot(); }
            else if (iso && (d.length === 3 || d.length === 5)) { var el = e.target; expTimer = setTimeout(function () { var c = C.expParse(latin(el.value)); if (c && imp && imp.rows[i] === r) { r.exp = c; el.value = fmtExp(c); foot(); } }, 900); }   // 428 ← 04/2028 بعد توقف قصير عن الكتابة
            else if (!d) { r.exp = ''; foot(); }
        } else { r[f] = latin(e.target.value).replace(/[^\d]/g, ''); if (f !== 'bonus') foot(); }
    }
    function onBlur(e) {
        if (!e.target.getAttribute || e.target.getAttribute('data-f') !== 'exp') return;
        var i = idxOf(e), r = imp.rows[i]; if (!r) return; clearTimeout(expTimer); var iso = C.expParse(latin(e.target.value));
        if (iso) { r.exp = iso; e.target.value = fmtExp(iso); } else if (e.target.value.trim()) { e.target.value = fmtExp(r.exp); }
        foot();
    }
    function advance(i) {
        for (var j = i + 1; j < imp.rows.length; j++) if (!imp.rows[j].skip) { var el = document.querySelector('#impList .imp-row[data-i="' + j + '"] [data-f="exp"]'); if (el) { el.focus(); el.scrollIntoView({ block: 'center', behavior: 'smooth' }); } return; }
        if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
    }

    /* ---------- اختيار مادة من المخزن ---------- */
    function searchProducts(q) {
        if (fzFor !== products.length || !fzIdx) { fzIdx = Fuzzy.build(products.filter(function (p) { return !p.arch; }), function (p) { return (p.name || '') + ' ' + (p.brand || '') + ' ' + (p.activeIngredient || ''); }); fzFor = products.length; }
        var s = Fuzzy.search(fzIdx, q, { limit: 8 }); return s && s.items ? s.items.slice(0, 12) : [];
    }
    function choose(i) {
        var r = imp.rows[i], first = (r.alts || []).map(byId).filter(Boolean);
        if (r.pid != null && byId(r.pid) && first.indexOf(byId(r.pid)) < 0) first.unshift(byId(r.pid));
        var list = function (arr) { return arr.map(function (p) { return '<button type="button" class="imp-cand" data-pid="' + p.id + '">' + esc(pName(p)) + '</button>'; }).join('') || '<div class="imp-none">لا نتائج</div>'; };
        Swal.fire({
            title: 'اختر المادة من المخزن', showConfirmButton: false, showCancelButton: true, cancelButtonText: 'إغلاق', showDenyButton: true, denyButtonText: 'مادة جديدة',
            html: '<div class="imp-inv imp-inv-w">' + esc(r.raw) + '</div><input id="impQ" class="imp-q" placeholder="ابحث بالاسم" autocomplete="off"><div id="impC" class="imp-cl">' + list(first) + '</div>',
            didOpen: function () {
                var c = document.getElementById('impC'), q = document.getElementById('impQ');
                q.oninput = function () { c.innerHTML = q.value.trim() ? list(searchProducts(q.value)) : list(first); };
                c.onclick = function (e) {
                    var b = e.target.closest('[data-pid]'); if (!b) return;
                    r.pid = +b.getAttribute('data-pid'); r.state = 'green'; r.picked = true; r.note = ''; r.skip = false; r.mem = false;
                    Swal.close(); redo(i);
                };
            }
        }).then(function (res) { if (res.isDenied) newProduct(i); });
    }
    function newProduct(i) {
        var r = imp.rows[i], ov = $('impOv'); if (typeof openFormModal !== 'function') return;
        ov.style.display = 'none'; openFormModal();
        var f = $('fName'); if (f && !f.value) f.value = C.nameOf(r.raw).replace(/\*.*$/, '').trim();
        var t = setInterval(function () { var m = $('formModal'); if (!m || m.style.display === 'none' || getComputedStyle(m).display === 'none') { clearInterval(t); if (imp) { ov.style.display = 'flex'; Swal.fire({ icon: 'info', title: 'بعد حفظ المادة', text: 'اضغط «ربط بمادة من المخزن» واختر المادة الجديدة.', toast: true, position: 'bottom', showConfirmButton: false, timer: 3500 }); } } }, 500);
    }

    /* ---------- الحفظ ---------- */
    async function saveMap() {
        var rec = supRec(imp.sup);
        if (!rec) { await puUpsertSupplier(imp.sup); rec = supRec(imp.sup); }
        if (!rec) return;
        var ks = Object.keys(imp.map); if (ks.length > 3000) { ks.sort(function (a, b) { return (imp.map[a].ts || 0) - (imp.map[b].ts || 0); }).slice(0, ks.length - 3000).forEach(function (k) { delete imp.map[k]; }); }
        rec.impMap = imp.map; await puSaveSupplierRec(rec);
    }
    async function apply() {
        var rows = imp.rows.filter(function (r) { return !r.skip && r.pid != null && r.state !== 'red'; }), added = 0, learned = false;
        rows.forEach(function (r) {
            var p = byId(r.pid); if (!p) return;
            var q = parseInt(r.qty) || 0, bn = parseInt(r.bonus) || 0, cost = parseInt(r.price) || '';
            if (p.arch) { p.arch = false; saveProductsDelta([{ p: p, dq: 0, dl: 0 }]).then(function (ok) { if (!ok) p.arch = true; }); }
            var ex = pu.items.find(function (it) { return it.pid === r.pid; });
            if (!ex) pu.items.push({ pid: r.pid, name: pName(p), qty: q, bonus: bn || '', cost: cost, expiry: r.exp || '', batch: '', open: false, ropen: hasRetail(p) });
            else {
                ex.bonus = (parseInt(ex.bonus) || 0) + bn || '';
                if (!ex.expiry && r.exp && !puHasX(ex)) { ex.expiry = r.exp; ex.qty = (parseInt(ex.qty) || 0) + q; }
                else if (!r.exp || r.exp === ex.expiry) { if (puHasX(ex)) ex.q0 = (parseInt(ex.q0) || 0) + q; else ex.qty = (parseInt(ex.qty) || 0) + q; }
                else {
                    var b = (ex.xb || []).find(function (x) { return x.expiry === r.exp; });
                    if (b) b.q = (parseInt(b.q) || 0) + q; else { if (!puHasX(ex)) { ex.q0 = ex.qty; ex.xb = []; } ex.xb.push({ q: q, expiry: r.exp, batch: '' }); }
                }
                if (puHasX(ex)) puSyncQty(ex);
            }
            added++;
            if (r.picked || r.mem) { var e = imp.map[r.key]; imp.map[r.key] = { pid: r.pid, n: p.name, c: ((e && e.c) || 0) + 1, ts: Date.now() }; learned = true; }
        });
        $('impOv').style.display = 'none';
        puRenderItems(); puChanged();
        if (learned) { try { await saveMap(); } catch (e) { /* تجاهل: الذاكرة اختيارية */ } }
        imp = null;
        Swal.fire({ icon: 'success', title: 'أُضيفت ' + added + ' مادة إلى الوارد', text: 'راجع البنود ثم احفظ الوارد كالمعتاد.', toast: true, position: 'bottom', showConfirmButton: false, timer: 3500 });
    }
})();

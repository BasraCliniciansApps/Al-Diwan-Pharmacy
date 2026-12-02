// =====================================================================
// حاسبة الجرعات (تجريبي): تخزين القواعد + شاشة إدخال القواعد + شاشة الحساب. المحرك في dose-engine.js
// القاعدة تُربط بالمنتج، ويمكن ربط منتج بقواعد منتج آخر (مرجع حي بعمق واحد). البيانات محلية (IndexedDB عبر BigStore) وتدخل النسخة الكاملة.
// المدير يُدخل ويعتمد؛ غير المدير يرى القواعد المعتمدة فقط. لا قاعدة مطابقة = لا نتيجة، ولا تخمين.
// =====================================================================
(function () {
    'use strict';
    const E = window.DoseEngine, LS = 'diwanDoseRules';
    const $ = id => document.getElementById(id), esc = s => escapeHtml(String(s == null ? '' : s));
    const owner = () => typeof userRole !== 'undefined' && userRole === 'owner';
    const prod = id => (typeof products !== 'undefined' ? products : []).find(p => p.id === id);
    const nameOf = id => { const p = prod(id); return p ? dispName(p) : '#' + id; };
    let qk = null, tb = null, db = null, tab = 'calc', selC = 0, selR = 0, ed = null, pt = { age: '', ageU: 'y', w: '', sex: '' };
    const toast = (t, icon) => { try { Swal.fire({ icon: icon || 'error', title: t, toast: true, position: 'bottom', showConfirmButton: false, timer: 2600 }); } catch (e) { /* تجاهل */ } };

    // ---------- التخزين ----------
    async function load() {
        try { await window.bigReady; } catch (e) { /* تجاهل */ }
        if (db) return db; let d = null; try { d = JSON.parse(lsGet(LS)); } catch (e) { d = null; }
        db = d && d.items ? d : { v: 1, items: {} }; return db;
    }
    function save() { db.upd = new Date().toISOString(); lsSet(LS, JSON.stringify(db)); }
    const item = pid => (db && db.items[pid]) || null;
    function ensure(pid) { return db.items[pid] || (db.items[pid] = { pid, strength: null, linkedTo: null, rules: [], upd: '' }); }
    function dcLog(act, pid, label) { if (!db) return; db.log = db.log || []; db.log.unshift({ at: new Date().toISOString(), user: (typeof userName === 'string' && userName) || 'المدير', pid, act, label: label || '' }); db.log = db.log.slice(0, 200); }
    function touch(it) { it.upd = new Date().toISOString(); }
    function resolve(pid) {
        const it = item(pid); if (!it) return { strength: null, rules: [], srcStrength: null, linked: 0 };
        if (it.linkedTo) { const t = item(it.linkedTo); if (t && !t.linkedTo) return { strength: it.strength, rules: t.rules, srcStrength: t.strength, linked: it.linkedTo }; return { strength: it.strength, rules: [], srcStrength: null, linked: it.linkedTo, broken: true }; }
        return { strength: it.strength, rules: it.rules, srcStrength: null, linked: 0 };
    }
    window.dcExport = () => ({ app: 'diwan-dose', v: 1, exportedAt: new Date().toISOString(), items: db ? Object.values(db.items).map(it => Object.assign({}, it, { name: nameOf(it.pid) })) : [] });
    window.dcImportData = async function (o, opts) {
        await load(); if (!o || o.app !== 'diwan-dose' || !Array.isArray(o.items)) return { ok: false, msg: 'الملف ليس ملف قواعد جرعات' };
        let add = 0, upd = 0, keep = 0, miss = 0; const nn = s => normSearch(String(s || ''));
        o.items.forEach(x => {
            let pid = prod(x.pid) && nn(nameOf(x.pid)) === nn(x.name) ? x.pid : 0;
            if (!pid) { const m = (products || []).filter(p => !p.arch && nn(dispName(p)) === nn(x.name)); if (m.length === 1) pid = m[0].id; else if (prod(x.pid) && !x.name) pid = x.pid; }
            if (!pid) { miss++; return; }
            const cur = item(pid), inc = Object.assign({}, x, { pid }); delete inc.name;
            if (inc.linkedTo) { const lt = prod(inc.linkedTo) && nn(nameOf(inc.linkedTo)) ? inc.linkedTo : 0; inc.linkedTo = lt || null; }
            if (!cur) { db.items[pid] = inc; add++; } else if (String(inc.upd || '') > String(cur.upd || '')) { db.items[pid] = inc; upd++; } else keep++;
        });
        save(); return { ok: true, add, upd, keep, miss };
    };

    // ---------- أدوات عرض ----------
    const ageAr = m => { m = E.num(m); return m >= 12 && m % 12 === 0 ? (m / 12 === 1 ? 'سنة' : m / 12 === 2 ? 'سنتين' : m / 12 + (m / 12 <= 10 ? ' سنوات' : ' سنة')) : (m === 1 ? 'شهر' : m === 2 ? 'شهرين' : E.fmt(m) + (m <= 10 ? ' أشهر' : ' شهراً')); };
    const ageTxt = m => { m = E.num(m); return m >= 12 && m % 12 === 0 ? (m / 12) + ' y' : E.fmt(m) + ' m'; };
    function strText(st) { return E.validStrength(st) ? '<span dir="ltr">' + esc(E.fmt(+st.a) + ' ' + st.au + ' / ' + E.fmt(+st.per) + ' ' + st.pu) + '</span>' : '<span class="dc-no">التركيز غير محدد</span>'; }
    function popTxt(p) {
        p = p || {}; const a = [];
        if (E.has(p.ageMinM) || E.has(p.ageMaxM)) a.push('Age ' + (E.has(p.ageMinM) ? ageTxt(p.ageMinM) : '0') + ' – ' + (E.has(p.ageMaxM) ? '<' + ageTxt(p.ageMaxM) : '∞'));
        if (E.has(p.wMin) || E.has(p.wMax)) a.push('Wt ' + (E.has(p.wMin) ? E.fmt(+p.wMin) : '0') + ' – ' + (E.has(p.wMax) ? '<' + E.fmt(+p.wMax) : '∞') + ' kg');
        if (p.sex === 'M' || p.sex === 'F') a.push(p.sex === 'M' ? 'Male' : 'Female');
        return a.join(' · ') || 'All patients';
    }
    function doseTxt(r) { const d = r.dose, f = E.FREQ_TXT(r.freq); return E.fmt(+d.min) + (E.has(d.max) && +d.max !== +d.min ? '–' + E.fmt(+d.max) : '') + ' ' + d.unit + (d.kind === 'perkg' ? '/kg' : '') + (d.basis === 'day' ? '/day' : ' per dose') + ' · ' + f; }
    const U = { mass: ['mg', 'mcg', 'g', 'IU', 'mEq', 'mmol'], pu: ['mL', 'tab', 'cap', 'sachet', 'supp', 'amp', 'vial', 'drop', 'puff', 'patch'] };
    const sel = (id, opts, cur, extra) => '<select id="' + id + '" class="fu-in dc-in" ' + (extra || '') + '>' + opts.map(o => { const v = Array.isArray(o) ? o[0] : o, l = Array.isArray(o) ? o[1] : o; return '<option value="' + esc(v) + '"' + (String(cur) === String(v) ? ' selected' : '') + '>' + esc(l) + '</option>'; }).join('') + '</select>';
    const inp = (id, val, ph, extra) => '<input id="' + id + '" class="fu-in dc-in" type="text" inputmode="decimal" dir="ltr" autocomplete="off" value="' + esc(val == null ? '' : val) + '" placeholder="' + esc(ph || '') + '" ' + (extra || '') + '>';
    const fld = (label, html, wide) => '<div class="dc-f' + (wide ? ' w2' : '') + '"><label>' + label + '</label>' + html + '</div>';
    const tabsHtml = () => '<div class="cu-seg dc-tabs"><button type="button" class="' + (tab === 'calc' ? 'on' : '') + '" onclick="dcTab(\'calc\')">حساب الجرعة</button>' + (owner() ? '<button type="button" class="' + (tab === 'rules' ? 'on' : '') + '" onclick="dcTab(\'rules\')">إدخال القواعد</button>' : '') + '</div>';
    const SCAN = '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2"/><path d="M8 9v6M11 9v6M14 9v6M17 9v6"/></svg>';

    // ---------- منتقي المادة (بحث بالاسم أو الباركود) ----------
    const pickerHtml = k => '<div class="dc-pick"><div class="dc-pr"><input id="dcQ-' + k + '" class="fu-in" dir="auto" placeholder="ابحث باسم المادة…" autocomplete="off" oninput="dcSearch(\'' + k + '\')"><button type="button" class="dc-sc" onclick="dcScan(\'' + k + '\')" aria-label="مسح الباركود">' + SCAN + '</button></div><div id="dcR-' + k + '" class="dc-res"></div></div>';
    window.dcSearch = function (k) {
        const q = $('dcQ-' + k), box = $('dcR-' + k); if (!q || !box) return; const qn = normSearch(q.value);
        if (!qn) { box.innerHTML = ''; return; }
        const toks = qn.split(' '), found = products.filter(p => !p.arch).map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
        box.innerHTML = found.map(p => '<button type="button" class="dc-row" onclick="dcChoose(\'' + k + '\',' + p.id + ')"><span dir="ltr">' + dispNameHtml(p) + '</span></button>').join('') || '<div class="dc-none">لا نتائج</div>';
    };
    window.dcScan = function (k) {
        openBarcodeScanner(code => { const p = findByBarcode(code); if (!p || p.arch) { toast('لا توجد مادة بهذا الباركود'); return; } window.dcChoose(k, p.id); }, {});
    };
    window.dcChoose = function (k, id) { if (k === 'c') { selC = id; pt = { age: '', ageU: 'y', w: '', sex: '', freqN: '' }; } else { selR = id; ed = null; } render(); };
    window.dcClear = function (k) { if (k === 'c') selC = 0; else { selR = 0; ed = null; } render(); };
    window.dcTab = function (t) { tab = t; ed = null; render(); };

    // ---------- شاشة الحساب ----------
    function bandChips(rules) {
        const seen = new Set(), out = [];
        rules.forEach(r => { const p = r.pop || {}; if (!E.has(p.ageMinM) && !E.has(p.ageMaxM)) return; const k = (p.ageMinM || 0) + '|' + (p.ageMaxM || ''); if (seen.has(k)) return; seen.add(k); out.push([+p.ageMinM || 0, E.has(p.ageMaxM) ? +p.ageMaxM : null]); });
        out.sort((a, b) => a[0] - b[0]);
        return out.length ? '<div class="dc-chips"><span class="dc-cl">الفئات العمرية:</span>' + out.map(b => '<button type="button" class="dc-chip" onclick="dcAgeSet(' + b[0] + ')">' + esc((b[0] ? 'من ' + ageAr(b[0]) : 'حتى') + (b[1] != null ? (b[0] ? ' إلى أقل من ' : ' أقل من ') + ageAr(b[1]) : ' فما فوق')) + '</button>').join('') + '</div>' : '';
    }
    window.dcAgeSet = function (m) { const y = m >= 12 && m % 12 === 0; if ($('dcAge')) { $('dcAge').value = y ? m / 12 : m; $('dcAgeU').value = y ? 'y' : 'm'; } calcRender(); };
    function renderCalc(host) {
        const p = selC && prod(selC); let h = tabsHtml();
        if (!p) { host.innerHTML = h + '<div class="dc-card">' + pickerHtml('c') + '<small class="dc-hint">ابحث عن المادة أو امسح الباركود، ثم أدخل بيانات المريض ليظهر الحساب.</small></div>'; return; }
        const r = resolve(selC), usable = r.rules.filter(x => owner() || x.status === 'verified'), need = E.fieldsNeeded(usable);
        h += '<div class="dc-card"><div class="dc-top"><div class="dc-nm" dir="ltr">' + dispNameHtml(p) + '</div><button type="button" class="dc-x" onclick="dcClear(\'c\')">تغيير</button></div>';
        h += '<div class="dc-sub">التركيز: ' + strText(r.strength) + (r.linked ? ' · القواعد من: <span dir="ltr">' + esc(nameOf(r.linked)) + '</span>' : '') + '</div>';
        if (r.broken) h += '<div class="dc-warn">القواعد المربوطة غير متاحة (المنتج المصدر محذوف القواعد أو مربوط بغيره).</div>';
        if (!usable.length) h += '<div class="dc-warn">' + (r.rules.length ? 'جرعات هذا الدواء لم تُعتمد بعد، فلا يمكن عرضها.' : 'لم تُسجَّل جرعات لهذا الدواء.') + '</div></div>';
        else {
            h += bandChips(usable) + '<div class="dc-grid">';
            if (need.includes('age')) h += fld('العمر', '<div class="dc-two">' + inp('dcAge', pt.age, '0', 'oninput="dcCalc()"') + sel('dcAgeU', [['y', 'سنة'], ['m', 'شهر'], ['w', 'أسبوع'], ['d', 'يوم']], pt.ageU, 'onchange="dcCalc()"') + '</div>');
            if (need.includes('weight')) h += fld('الوزن (كغ)', inp('dcW', pt.w, 'kg', 'oninput="dcCalc()"'));
            const fo = [...new Set([].concat(...usable.filter(x => x.dose && x.dose.basis === 'day').map(x => E.freqOptions(x.freq))))].sort(); if (fo.length) h += fld('عدد المرات يومياً', '<div class="dc-chips" id="dcFq">' + fo.map(n => '<button type="button" class="dc-chip' + (+pt.freqN === n ? ' on' : '') + '" data-n="' + n + '" onclick="dcFreqSet(' + n + ')">' + (n === 1 ? 'مرة' : n === 2 ? 'مرتان' : n + ' مرات') + '</button>').join('') + '</div>', true);
            if (need.includes('sex')) h += fld('الجنس', sel('dcSex', [['', '—'], ['M', 'ذكر'], ['F', 'أنثى']], pt.sex, 'onchange="dcCalc()"'));
            h += '</div><div id="dcRes"></div></div>';
        }
        host.innerHTML = h; if (usable.length) calcRender();
    }
    function readPt() {
        const v = id => ($(id) ? $(id).value : ''); pt = { age: v('dcAge'), ageU: v('dcAgeU') || 'y', w: v('dcW'), sex: v('dcSex'), freqN: pt.freqN || '' };
        const o = {}; if (E.has(pt.age)) o.ageM = E.ageMonths(pt.age, pt.ageU); if (E.has(pt.w)) o.wKg = E.num(pt.w); if (pt.sex) o.sex = pt.sex; if (E.has(pt.freqN)) o.freqN = +pt.freqN; return o;
    }
    const WTXT = { 'draft': 'جرعة غير معتمدة؛ للمراجعة فقط ولا يُصرف بها', 'cap-dose': 'قُيِّدت بالحد الأعلى للجرعة الواحدة', 'cap-day': 'قُلِّصت الجرعة كي لا يتجاوز المجموع اليومي الحد الأعلى', 'rounding': 'التقريب يغيّر الجرعة بأكثر من 10%؛ فكّر بتركيز آخر', 'tiny': 'الجرعة أقل من أصغر كمية قابلة للقياس', 'no-strength': 'تركيز المنتج غير محدد؛ تُعرض الجرعة فقط', 'unit-mismatch': 'القاعدة بوحدة المنتج ومصدرها تركيز مختلف؛ لا يمكن التحويل', 'family': 'وحدة الجرعة لا تتوافق مع وحدة تركيز المنتج' };
    WTXT['cap-adult'] = 'قُيِّدت بجرعة الكبار القصوى'; WTXT['dose-count'] = 'حُدِّد عدد الجرعات اليومية كي لا يتجاوز المجموع الحد الأعلى'; WTXT['unmeasurable'] = 'لا يمكن قياس هذه الجرعة بدقة بهذا التركيز؛ لا يُعرض حجم. اختر تركيزاً آخر أو راجع الصيدلاني'; WTXT['no-cap'] = 'لا يوجد سقف أعلى للجرعة في هذه القاعدة؛ راجع الحد الأقصى للكبار'; WTXT['low-weight'] = 'الوزن أقل من 3 كغ: تأكد أن القاعدة مخصصة لحديثي الولادة والخدّج';
    const WRED = ['no-strength', 'unit-mismatch', 'family', 'unmeasurable'];
    function resCard(x) {
        if (x.notRec) return '<div class="dc-res-c draft"><div class="dc-w red">' + (x.neonate ? 'العمر أقل من شهر: لا تُحسب جرعة لحديثي الولادة هنا.<br>راجع الصيدلاني أو مرجعاً مخصصاً لحديثي الولادة.' : 'غير موصى به لهذه الفئة حسب النشرة؛ لا تُصرف جرعة.') + '</div>' + (x.notes ? '<div class="dc-notes" dir="ltr">' + esc(x.notes) + '</div>' : '') + '</div>';
        const f = E.fmt, ud = x.product ? x.product.unit : x.dose.unit, a = x.product ? x.product.rMin : x.dose.min, b = x.product ? x.product.rMax : x.dose.max;
        let h = '<div class="dc-res-c' + (x.status !== 'verified' ? ' draft' : '') + '"><div class="dc-rh"><b dir="ltr">' + esc(x.label || 'Dose') + '</b>' + (x.route ? '<i dir="ltr">' + esc(x.route) + '</i>' : '') + (x.status !== 'verified' ? '<em>غير معتمدة</em>' : '') + '</div>';
        const f2 = v => String(parseFloat(v.toFixed(2))), ex = x.exact, rng = (u, v1, v2) => (v1 === v2 ? f2(v1) : f2(v1) + '–' + f2(v2)) + ' ' + u;
        const bigTxt = ex && Math.abs(ex.min - a) > 0.004 || ex && Math.abs(ex.max - b) > 0.004 || (ex && !x.product) ? rng(ex.unit, ex.min, ex.max) + (x.product ? ' (' + rng(ud, a, b) + ' تقريباً)' : '') : f(a) + (b !== a ? '–' + f(b) : '') + ' ' + ud;
        h += '<div class="dc-big" dir="ltr">' + esc(bigTxt) + ' <span>× ' + esc(x.freqText.replace('single dose', 'جرعة واحدة').replace(/times?\/day/, 'مرات يومياً').replace(/every (\S+) h/, 'كل $1 ساعة')) + '</span></div>';
        h += '<div class="dc-meta" dir="ltr">Dose: ' + esc(f(x.dose.min) + (x.dose.max !== x.dose.min ? '–' + f(x.dose.max) : '') + ' ' + x.dose.unit) + ' per dose · ' + (x.product && x.product.unit === 'mL' ? 'Daily: ' + esc(f(x.product.rMin * x.freq.min) + (x.product.rMax !== x.product.rMin || x.freq.max !== x.freq.min ? '–' + f(x.product.rMax * x.freq.max) : '') + ' mL') + (x.daily.unit === 'mL' ? '' : ' = ') : 'Daily: ') + (x.product && x.product.unit === 'mL' && x.daily.unit === 'mL' ? '' : esc(f(x.daily.min) + (x.daily.max !== x.daily.min ? '–' + f(x.daily.max) : '') + ' ' + x.daily.unit)) + (x.delivered ? ' · Delivered ≈ ' + esc(f(x.delivered.min) + (x.delivered.max !== x.delivered.min ? '–' + f(x.delivered.max) : '') + ' ' + x.delivered.unit + ' (' + (x.product.devPct || 0) + '% rounding)') : '') + (x.duration ? ' · ' + esc(x.duration) : '') + '</div>';
        if (x.strength && E.validStrength(x.strength)) h += '<div class="dc-conc">حُسبت على تركيز: <b dir="ltr">' + esc(E.fmt(+x.strength.a) + ' ' + x.strength.au + ' / ' + E.fmt(+x.strength.per) + ' ' + x.strength.pu) + '</b><br>تأكد أنه نفس تركيز العبوة (شراب أم قطرات أم فورت).</div>';
        x.warnings.forEach(w => { h += '<div class="dc-w' + (WRED.includes(w.k) ? ' red' : '') + '">' + esc(WTXT[w.k] || w.t) + '</div>'; });
        h += '<details class="dc-how"><summary>كيف حُسبت؟</summary><div dir="ltr">' + x.formula.map(esc).join('<br>') + '</div></details>';
        if (x.notes) h += '<div class="dc-notes" dir="ltr">' + esc(x.notes) + '</div>';
        if (x.ref && (x.ref.src || x.ref.date)) h += '<div class="dc-ref" dir="ltr">Ref: ' + esc([x.ref.src, x.ref.date, x.ref.page].filter(Boolean).join(' · ')) + '</div>';
        return h + '</div>';
    }
    function calcRender() {
        const box = $('dcRes'); if (!box || !selC) return; const r = resolve(selC), o = readPt();
        const res = E.calc({ strength: r.strength, rules: r.rules, srcStrength: r.srcStrength }, o, { onlyVerified: !owner() });
        const NAMES = { age: 'العمر', weight: 'الوزن', sex: 'الجنس', freq: 'عدد المرات يومياً' }; let h = '';
        if (res.errors.length) h = '<div class="dc-warn red">قيمة غير منطقية: ' + res.errors.map(k => NAMES[k] || k).join('، ') + '. راجع الإدخال.</div>';
        else if (res.results.length) h = (res.needs.includes('freq') ? '<div class="dc-hint">اختر عدد المرات يومياً لتظهر الجرعة بالمل.</div>' : '') + res.results.map(resCard).join('');
        else if (res.needs.length) h = '<div class="dc-hint">أدخل ' + res.needs.map(k => NAMES[k] || k).join(' ثم ') + ' لتظهر الجرعة.</div>';
        else h = '<div class="dc-warn red">خارج الجدول: لا توجد جرعة مسجلة لهذه القيمة.<br>راجع الصيدلاني أو النشرة.</div>';
        box.innerHTML = h + '<div class="dc-disc">أداة مساعدة لقرار الصيدلاني؛ تُراجع النتيجة مع المرجع المذكور قبل الصرف.</div>';
    }
    window.dcCalc = calcRender;
    window.dcFreqSet = function (n) { pt.freqN = +pt.freqN === n ? '' : n; document.querySelectorAll('#dcFq .dc-chip').forEach(b => b.classList.toggle('on', +pt.freqN === +b.dataset.n)); calcRender(); };
    // ---------- شاشة إدخال القواعد ----------
    function parseStrength(p) {
        const n = dispName(p).replace(/,/g, ''); let m = /(\d+(?:\.\d+)?)\s*(mg|mcg|µg|ug|g|iu)\s*\/\s*(\d+(?:\.\d+)?)?\s*(ml)/i.exec(n);
        const U1 = u => ({ iu: 'IU', 'µg': 'mcg', ug: 'mcg' }[u.toLowerCase()] || u.toLowerCase());
        if (m) return { a: +m[1], au: U1(m[2]), per: m[3] ? +m[3] : 1, pu: 'mL' };
        m = /(\d+(?:\.\d+)?)\s*(mg|mcg|µg|ug|g|iu)\b/i.exec(n); if (!m) return null;
        const pu = /sachet/i.test(n) ? 'sachet' : /supp/i.test(n) ? 'supp' : /cap/i.test(n) ? 'cap' : /amp|inj|vial/i.test(n) ? (/amp/i.test(n) ? 'amp' : 'vial') : 'tab';
        return { a: +m[1], au: U1(m[2]), per: 1, pu };
    }
    function strengthForm(it, p) {
        const st = it.strength, sug = !st ? parseStrength(p) : null, s = st || sug || { a: '', au: 'mg', per: '', pu: 'mL' };
        return '<div class="dc-sec"><b>تركيز المنتج</b>' + (sug ? '<small class="dc-hint">مقترح من الاسم، تحقق منه ثم احفظ.</small>' : '') + '<div class="dc-grid">' + fld('كمية المادة الفعالة', '<div class="dc-two">' + inp('dcSa', s.a, '120') + sel('dcSau', U.mass, s.au) + '</div>') + fld('لكل', '<div class="dc-two">' + inp('dcSp', s.per, '5') + sel('dcSpu', U.pu, s.pu, 'onchange="dcSplitShow()"') + '</div>') + '</div>'
            + '<div class="dc-tg" id="dcSplitRow"><span>قابلة للتجزئة (نصف حبة)</span><label class="setup-sw"><input type="checkbox" id="dcSplit" ' + (s.split === false ? '' : 'checked') + '><i></i></label></div><button type="button" class="dc-btn main" onclick="dcSaveStrength()">حفظ التركيز</button></div>';
    }
    window.dcSplitShow = function () { const r = $('dcSplitRow'); if (r) r.style.display = $('dcSpu') && $('dcSpu').value === 'tab' ? '' : 'none'; };
    window.dcSaveStrength = function () {
        const st = { a: E.num($('dcSa').value), au: $('dcSau').value, per: E.num($('dcSp').value), pu: $('dcSpu').value };
        if (st.pu === 'tab') st.split = $('dcSplit').checked;
        if (!E.validStrength(st)) { toast('أدخل تركيزاً صحيحاً (كمية ووحدة ولكل كم)'); return; }
        const h = Prog.start('حفظ التركيز', { text: 'جارٍ الحفظ...' }); const it = ensure(selR); it.strength = st; touch(it); save(); h.ok('تم الحفظ'); render();
    };
    function ruleCard(r, i, ro) {
        const bad = E.validateRule(r), v = r.status === 'verified';
        return '<div class="dc-rule' + (v ? ' ok' : '') + '"><div class="dc-rh"><b dir="ltr">' + esc(r.label || 'Rule ' + (i + 1)) + '</b>' + (r.route ? '<i dir="ltr">' + esc(r.route) + '</i>' : '') + '<em class="' + (v ? 'v' : '') + '">' + (v ? 'معتمدة' : 'غير معتمدة') + '</em></div>'
            + '<div class="dc-meta" dir="ltr">' + esc(popTxt(r.pop)).replace(/&lt;/g, '&lt;') + '<br>' + esc(doseTxt(r)) + (r.maxDose && E.has(r.maxDose.amt) ? ' · max dose ' + esc(r.maxDose.amt + ' ' + r.maxDose.unit) : '') + (r.maxDay && E.has(r.maxDay.amt) ? ' · max/day ' + esc(r.maxDay.amt + ' ' + r.maxDay.unit) : '') + '</div>'
            + (r.ref && (r.ref.src || r.ref.date) ? '<div class="dc-ref" dir="ltr">Ref: ' + esc([r.ref.src, r.ref.date, r.ref.page].filter(Boolean).join(' · ')) + '</div>' : '<div class="dc-ref no">لا مرجع مسجّل</div>')
            + (bad.length ? '<div class="dc-w red">' + esc(bad.join('؛ ')) + '</div>' : '')
            + (ro ? '' : '<div class="dc-ra"><div class="dc-tg"><span>اعتماد</span><label class="setup-sw"><input type="checkbox" ' + (v ? 'checked' : '') + ' onchange="dcVerify(' + i + ',this)"><i></i></label></div><button type="button" class="dc-btn" onclick="dcEdit(' + i + ')">تعديل</button><button type="button" class="dc-btn" onclick="dcDup(' + i + ')">نسخ</button><button type="button" class="dc-btn bad" onclick="dcDel(' + i + ')">حذف</button></div>') + '</div>';
    }
    function logHtml() {
        const a = (db.log || []).filter(x => !selR || x.pid === selR).slice(0, 15); if (!a.length) return '';
        return '<div class="dc-card"><details class="dc-adv"><summary>سجل التعديلات (' + a.length + ')</summary>' + a.map(x => '<div class="dc-meta">' + esc(new Date(x.at).toLocaleString('ar-IQ-u-nu-latn')) + ' · ' + esc(x.user) + ' · ' + esc(x.act) + (x.label ? ' · <span dir="ltr">' + esc(x.label) + '</span>' : '') + '</div>').join('') + '</details></div>';
    }
    function renderRules(host) {
        let h = tabsHtml(); const p = selR && prod(selR);
        if (!p) { host.innerHTML = h + '<div class="dc-card">' + pickerHtml('r') + '<small class="dc-hint">اختر المادة (بالاسم أو الباركود) لإدخال قواعدها أو ربطها بقواعد منتج آخر.</small></div>' + toolsHtml(); return; }
        const it = ensure(selR), r = resolve(selR);
        h += '<div class="dc-card"><div class="dc-top"><div class="dc-nm" dir="ltr">' + dispNameHtml(p) + '</div><button type="button" class="dc-x" onclick="dcClear(\'r\')">تغيير</button></div></div>';
        h += '<div class="dc-card">' + strengthForm(it, p) + '</div>';
        if (it.linkedTo) {
            h += '<div class="dc-card"><div class="dc-sec"><b>القواعد مربوطة بمنتج آخر</b><div class="dc-nm" dir="ltr">' + esc(nameOf(it.linkedTo)) + '</div><small class="dc-hint">أي تعديل على قواعد ذلك المنتج ينعكس هنا. التحويل إلى مل/حبات يتم بتركيز هذا المنتج.</small><div class="dc-ra"><button type="button" class="dc-btn" onclick="dcDetach()">فصل ونسخ القواعد</button><button type="button" class="dc-btn bad" onclick="dcUnlink()">إلغاء الربط</button></div></div></div>';
            h += '<div class="dc-card"><b class="dc-t2">القواعد (للقراءة فقط)</b>' + (r.rules.length ? r.rules.map((x, i) => ruleCard(x, i, true)).join('') : '<div class="dc-warn">لا قواعد متاحة من المنتج المصدر.</div>') + '</div>';
        } else {
            h += '<div class="dc-card"><div class="dc-top col"><b class="dc-t2">القواعد (' + it.rules.length + ')</b><div class="dc-btns"><button type="button" class="dc-btn main" onclick="dcQkNew()">جرعة ملغم/كغم</button><button type="button" class="dc-btn main" onclick="dcTbNew()">جدول جرعات</button><button type="button" class="dc-btn" onclick="dcNew()">قاعدة متقدمة</button><button type="button" class="dc-btn" onclick="dcCopyFrom()">نسخ من منتج</button>' + (it.rules.length ? '' : '<button type="button" class="dc-btn wide" onclick="dcLink()">ربط بقواعد منتج آخر</button>') + '</div></div>' + (qk ? qkForm() : '') + (tb ? tbForm() : '') + (ed ? ruleForm() : '') + it.rules.map((x, i) => ruleCard(x, i, false)).join('') + (!it.rules.length && !ed ? '<div class="dc-hint">لا توجد قواعد بعد.</div>' : '') + '</div>';
        }
        h += logHtml(); host.innerHTML = h + toolsHtml(); dcSplitShow();
    }
    function toolsHtml() { return '<div class="dc-card dc-tools"><button type="button" class="dc-btn" onclick="dcExportFile()">تصدير القواعد</button><label class="dc-btn dc-file">استيراد قواعد<input type="file" accept=".json,application/json" onchange="dcImportFile(this)"></label></div>'; }
    window.dcExportFile = async function () { await load(); const n = Object.keys(db.items).length; if (!n) { toast('لا توجد قواعد للتصدير', 'info'); return; } await downloadFile('diwan-dose-rules-' + new Date().toISOString().slice(0, 10) + '.json', JSON.stringify(dcExport(), null, 2), 'application/json'); };
    window.dcImportFile = function (el) {
        const f = el.files && el.files[0]; if (!f) return; const rd = new FileReader();
        rd.onload = async () => { el.value = ''; let o; try { o = JSON.parse(rd.result); } catch (e) { toast('الملف غير صالح'); return; } const h = Prog.start('استيراد القواعد', { text: 'جارٍ الاستيراد...' }); const r = await dcImportData(o); if (!r.ok) { h.fail(r.msg); return; } h.ok('تم الاستيراد'); await Swal.fire({ icon: 'success', title: 'اكتمل الاستيراد', html: 'جديد: <b>' + r.add + '</b> • محدَّث: <b>' + r.upd + '</b> • بقي كما هو (الحالي أحدث): <b>' + r.keep + '</b>' + (r.miss ? '<br>مواد لم تُطابَق بالمخزن: <b>' + r.miss + '</b>' : ''), confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); render(); };
        rd.readAsText(f);
    };



    // ---------- إدخال سريع: ملغم/كغم ----------
    window.dcQkNew = function () { ed = null; tb = null; qk = { dmin: '', dmax: '', basis: 'day', fr: [2, 3] }; render(); };
    function qkRead() { if (!qk || !$('dcQk-dmin')) return; qk.dmin = $('dcQk-dmin').value.trim(); qk.dmax = $('dcQk-dmax').value.trim(); qk.basis = $('dcQk-basis').value; qk.label = ($('dcQk-label') || {}).value; qk.cap = ($('dcQk-cap') || {}).value; }
    function qkForm() {
        const fr = n => '<button type="button" class="dc-chip' + (qk.fr.includes(n) ? ' on' : '') + '" onclick="dcQkFr(' + n + ')">' + (n === 1 ? 'مرة' : n === 2 ? 'مرتان' : n + ' مرات') + '</button>';
        return '<div class="dc-form"><div class="dc-sec"><b>جرعة ملغم/كغم</b><small class="dc-hint">أدخل الجرعة لكل كغم من وزن الطفل.<br>عند الحساب يختار الصيدلاني عدد المرات من بين ما تحدده هنا.<br>تُحسب النتيجة بالمل حسب تركيز الشراب.</small></div><div class="dc-grid">'
            + fld('الجرعة (ملغم/كغم)', '<div class="dc-two">' + inp('dcQk-dmin', qk.dmin, 'مثال: 8') + inp('dcQk-dmax', qk.dmax, 'إلى (اختياري)') + '</div>', true)
            + fld('الجرعة المذكورة هي', sel('dcQk-basis', [['day', 'في اليوم (مقسومة على المرات)'], ['dose', 'في المرة الواحدة']], qk.basis, 'onchange="dcQkHdr()"'), true)
            + fld('عدد المرات المسموح بها', '<div class="dc-chips">' + [1, 2, 3, 4].map(fr).join('') + '</div>', true)
            + fld('أقصى جرعة واحدة (ملغم، سقف الكبار)', inp('dcQk-cap', qk.cap || '', 'مثال: 500'), true)
            + fld('الوصف (English، اختياري)', inp('dcQk-label', qk.label || '', 'e.g. Pneumonia', 'dir="ltr"'), true)
            + '</div><div id="dcQkErr"></div><div class="dc-ra"><button type="button" class="dc-btn main" onclick="dcQkSave()">حفظ (غير معتمد)</button><button type="button" class="dc-btn" onclick="dcQkCancel()">إلغاء</button></div></div>';
    }
    window.dcQkHdr = function () { qkRead(); };
    window.dcQkFr = function (n) { qkRead(); const i = qk.fr.indexOf(n); if (i >= 0) qk.fr.splice(i, 1); else qk.fr.push(n); qk.fr.sort(); render(); };
    window.dcQkCancel = function () { qk = null; render(); };
    window.dcQkSave = function () {
        qkRead(); const box = $('dcQkErr'), fr = qk.fr.slice().sort(), lo = fr[0], hi = fr[fr.length - 1];
        if (!fr.length) { box.innerHTML = '<div class="dc-w red">اختر عدد مرات واحداً على الأقل.</div>'; return; }
        if (fr.length > 1 && fr.some((n, i) => i && n !== fr[i - 1] + 1)) { box.innerHTML = '<div class="dc-w red">اختر أعداداً متتالية (مثل مرتان وثلاث مرات).</div>'; return; }
        const r = { id: blank().id, label: qk.label || 'mg/kg', route: 'PO', status: 'draft', pop: {}, dose: { kind: 'perkg', min: E.has(qk.dmin) ? E.num(qk.dmin) : '', max: E.has(qk.dmax) ? E.num(qk.dmax) : '', unit: 'mg', basis: qk.basis }, freq: { type: 'perday', min: lo, max: hi }, maxDose: E.has(qk.cap) ? { amt: E.num(qk.cap), unit: 'mg' } : null, maxDay: null, duration: '', notes: '', ref: { src: '', date: '', page: '' }, test: null };
        const errs = E.validateRule(r); if (errs.length) { box.innerHTML = '<div class="dc-w red">' + errs.map(esc).join('<br>') + '</div>'; return; }
        if (qk.basis === 'dose' && fr.length > 1) { r.freq = { type: 'perday', min: lo, max: hi }; }
        const it = ensure(selR); it.rules.push(r); dcLog('إضافة جرعة ملغم/كغم', selR, r.label); touch(it); save(); qk = null; toast('حُفظت الجرعة غير معتمدة؛ سجّل المرجع واعتمدها', 'success'); render();
    };

    // ---------- إدخال جدول جرعات (من النشرة) ----------
    const AGE_U = [['m', 'شهر'], ['y', 'سنة'], ['d', 'يوم'], ['w', 'أسبوع']], UN = u => (AGE_U.find(x => x[0] === u) || [0, 'شهر'])[1];
    const newRow = (o) => Object.assign({ fv: '', fu: 'm', tv: '', tu: 'm', dose: '', h1: '', h2: '', notRec: false, open: false, fAuto: true }, o || {});
    window.dcTbNew = function () { ed = null; qk = null; tb = { crit: 'age', unit: 'mL', ftype: 'perday', fmin: 3, fmax: '', h1: '', h2: '', label: '', rows: [newRow({ fv: '0', fAuto: false }), newRow()] }; render(); };
    function tbRead() {
        if (!tb || !$('dcTb-label')) return; const v = id => ($(id) ? $(id).value.trim() : '');
        tb.fmin = v('dcTb-fmin'); tb.fmax = v('dcTb-fmax'); tb.h1 = v('dcTb-h1'); tb.h2 = v('dcTb-h2'); tb.label = v('dcTb-label');
        document.querySelectorAll('#dcTbRows .dc-tbw').forEach(el => {
            const r = tb.rows[+el.dataset.i], g = c => el.querySelector(c); if (!r) return;
            r.fv = g('.fv').value.trim(); if (g('.fv').dataset.m) r.fAuto = false; r.fu = g('.fu') ? g('.fu').dataset.u : r.fu; r.tv = g('.tv').value.trim(); r.tu = g('.tu') ? g('.tu').dataset.u : r.tu;
            r.dose = g('.d').value.trim(); if (g('.h1')) { r.h1 = g('.h1').value.trim(); r.h2 = g('.h2').value.trim(); r.notRec = g('.x').checked; }
        });
        tb.rows.forEach((r, i) => { if (i && r.fAuto) { const q = tb.rows[i - 1]; if (q.tv !== '') { r.fv = q.tv; r.fu = q.tu; } } });
    }
    window.dcTbSync = function () {
        tbRead(); document.querySelectorAll('#dcTbRows .dc-tbw').forEach(el => { const i = +el.dataset.i, r = tb.rows[i]; if (!r || !r.fAuto || i === 0) return; const f = el.querySelector('.fv'), u = el.querySelector('.fu'); f.value = r.fv; if (u) { u.dataset.u = r.fu; u.textContent = UN(r.fu); } });
        const rows = tbRowsOf().filter(r => r.dose !== '' || r.notRec), w = E.checkTable(rows), box = $('dcTbWarn'); if (box) box.innerHTML = w.length ? '<div class="dc-w">' + w.map(esc).join('<br>') + '</div>' : '';
    };
    window.dcTbUnit = function (i, k) { tbRead(); const r = tb.rows[i], f = k === 'f' ? 'fu' : 'tu', o = AGE_U.map(x => x[0]); r[f] = o[(o.indexOf(r[f]) + 1) % o.length]; if (k === 't') { const nx = tb.rows[i + 1]; if (nx && nx.fAuto) nx.fu = r.tu; tb.rows.forEach((q, j) => { if (j > i && q.tv === '') q.tu = r.tu; }); } render(); };
    function tbRowsOf() { tbRead(); let prev = 0; const age = tb.crit === 'age', k = (r, u) => age ? E.ageMonths(1, u) : 1; return tb.rows.map(r => { const o = { from: r.fv === '' ? prev : E.num(r.fv) * k(r, r.fu), to: E.has(r.tv) ? E.num(r.tv) * k(r, r.tu) : '', dose: E.has(r.dose) ? E.num(r.dose) : '', note: r.note, notRec: r.notRec }; if (o.to !== '') prev = o.to; return o; }); }
    function tbRowText(r, age, du) {
        const t = (v, u) => E.fmt(E.num(v)) + ' ' + (age ? UN(u) : 'كغ');
        return { head: 'من ' + (r.fv === '' ? '0' : t(r.fv, r.fu)) + (r.tv === '' ? '' : ' إلى ' + t(r.tv, r.tu)), dose: r.notRec ? 'غير موصى به' : (r.dose === '' ? '' : E.fmt(E.num(r.dose)) + ' ' + du), fq: r.h1 !== '' ? 'كل ' + E.fmt(E.num(r.h1)) + (r.h2 !== '' ? '–' + E.fmt(E.num(r.h2)) : '') + ' ساعة' : '' };
    }
    const chips = (key, opts, cur) => '<div class="dc-chips">' + opts.map(o => '<button type="button" class="dc-chip' + (cur === o[0] ? ' on' : '') + '" onclick="dcTbSet(\'' + key + '\',\'' + o[0] + '\')">' + o[1] + '</button>').join('') + '</div>';
    window.dcTbSet = function (k, v) { tbRead(); tb[k] = v; render(); };
    function tbForm() {
        const age = tb.crit === 'age', du = tb.unit === 'mL' ? 'مل' : tb.unit === 'mg' ? 'ملغم' : 'حبة';
        const cellIn = (cls, id, v, extra) => inp(id, v, '', extra || 'onchange="dcTbSync()"').replace('class="fu-in dc-in"', 'class="fu-in dc-in v ' + cls + '"');
        const rows = tb.rows.map((r, i) => {
            const x = tbRowText(r, age, du), has = r.notRec || r.h1 !== '';
            return '<div class="dc-tbw" data-i="' + i + '"><div class="dc-tb1' + (age ? ' age' : '') + '">'
                + cellIn('fv', 'dcTb-f' + i, r.fv, 'oninput="this.dataset.m=1" onchange="dcTbSync()"') + (age ? '<button type="button" class="dc-uc fu" data-u="' + r.fu + '" onclick="dcTbUnit(' + i + ',\'f\')">' + UN(r.fu) + '</button>' : '')
                + cellIn('tv', 'dcTb-t' + i, r.tv) + (age ? '<button type="button" class="dc-uc tu" data-u="' + r.tu + '" onclick="dcTbUnit(' + i + ',\'t\')">' + UN(r.tu) + '</button>' : '')
                + cellIn('d', 'dcTb-d' + i, r.dose) + '<button type="button" class="dc-more' + (has ? ' on' : '') + '" onclick="dcTbMore(' + i + ')" aria-label="خيارات الصف">' + (r.open ? '▴' : '⋯') + '</button></div>'
                + (has && !r.open ? '<div class="dc-tbn">' + esc([x.dose && r.notRec ? x.dose : '', x.fq].filter(Boolean).join(' · ')) + '</div>' : '')
                + (r.open ? '<div class="dc-tb2"><span>كل</span>' + cellIn('h1', 'dcTb-h' + i, r.h1, '') + '<span>إلى</span>' + cellIn('h2', 'dcTb-hh' + i, r.h2, '') + '<span>ساعة</span><span class="dc-tbsp"></span><span>غير موصى به</span><label class="setup-sw"><input type="checkbox" class="x"' + (r.notRec ? ' checked' : '') + '><i></i></label><button type="button" class="pu-x" onclick="dcTbDel(' + i + ')" aria-label="حذف الصف">✕</button></div>' : '') + '</div>';
        }).join('');
        const fq = tb.ftype === 'perday' ? '<div class="dc-nu"><span>مرات يومياً</span>' + inp('dcTb-fmin', tb.fmin, '3') + '<span>إلى</span>' + inp('dcTb-fmax', tb.fmax, '') + '</div>'
            : tb.ftype === 'everyh' ? '<div class="dc-nu"><span>كل</span>' + inp('dcTb-h1', tb.h1, '8') + '<span>إلى</span>' + inp('dcTb-h2', tb.h2, '') + '<span>ساعة</span></div>' : '<small class="dc-hint">جرعة واحدة فقط بلا تكرار.</small>';
        return '<div class="dc-form"><div class="dc-sec"><b>جدول جرعات</b></div>'
            + '<div class="dc-grid">' + fld('الوصف (English)', inp('dcTb-label', tb.label, 'e.g. Fever / pain', 'dir="ltr"'), true)
            + fld('الجدول حسب', chips('crit', [['age', 'العمر'], ['weight', 'الوزن']], tb.crit)) + fld('وحدة الجرعة', chips('unit', [['mL', 'مل'], ['mg', 'ملغم'], ['tab', 'حبة']], tb.unit))
            + fld('التكرار', chips('ftype', [['perday', 'مرات يومياً'], ['everyh', 'كل ساعات'], ['once', 'مرة واحدة']], tb.ftype) + fq, true) + '</div>'
            + '<details class="dc-adv"' + (tb.rows.length <= 2 && !tb.rows.some(r => r.dose !== '') ? ' open' : '') + '><summary>لصق الجدول من النشرة</summary><textarea id="dcTbPaste" class="fu-in dc-ta" dir="ltr" rows="4" placeholder="3 months - 1 year  1.25&#10;1-2 years  2.5&#10;2-6 years  5"></textarea><div class="dc-ra"><button type="button" class="dc-btn" onclick="dcTbParse()">تحويل إلى صفوف</button></div></details>'
            + '<div class="dc-tbh1' + (age ? ' age' : '') + '"><span>من</span>' + (age ? '<span></span>' : '') + '<span>إلى</span>' + (age ? '<span></span>' : '') + '<span>الجرعة</span><span></span></div><div id="dcTbRows">' + rows + '</div><div id="dcTbWarn"></div><div class="dc-ra"><button type="button" class="dc-btn" onclick="dcTbAdd()">إضافة صف</button></div>'
            + '<div id="dcTbErr"></div><div class="dc-ra"><button type="button" class="dc-btn main" onclick="dcTbSave()">حفظ الجدول (يُحفظ غير معتمد)</button><button type="button" class="dc-btn" onclick="dcTbCancel()">إلغاء</button></div></div>';
    }
    window.dcTbMore = function (i) { tbRead(); tb.rows[i].open = !tb.rows[i].open; render(); };
    window.dcTbAdd = function () { tbRead(); const l = tb.rows[tb.rows.length - 1]; tb.rows.push(newRow({ fu: l ? l.tu : 'm', tu: l ? l.tu : 'm' })); tb.rows.forEach((r, i) => { if (i && r.fAuto) { const q = tb.rows[i - 1]; if (q.tv !== '') { r.fv = q.tv; r.fu = q.tu; } } }); render(); setTimeout(() => { const e = $('dcTb-t' + (tb.rows.length - 1)); if (e) { e.focus(); e.scrollIntoView({ block: 'center' }); } }, 50); };
    window.dcTbDel = async function (i) { tbRead(); const c = await Swal.fire({ icon: 'warning', title: 'حذف هذا الصف؟', showCancelButton: true, confirmButtonText: 'نعم، احذف', cancelButtonText: 'إلغاء' }); if (!c.isConfirmed) return; tb.rows.splice(i, 1); if (!tb.rows.length) tb.rows.push(newRow({ fv: '0', fAuto: false })); render(); };
    window.dcTbCancel = async function () { const c = await Swal.fire({ icon: 'warning', title: 'إلغاء إدخال الجدول؟', text: 'لن يُحفظ ما أُدخل.', showCancelButton: true, confirmButtonText: 'نعم، ألغِ', cancelButtonText: 'رجوع' }); if (!c.isConfirmed) return; tb = null; render(); };
    window.dcTbParse = function () {
        tbRead(); const r = E.parseTable($('dcTbPaste').value), box = $('dcTbErr');
        if (!r.rows.length) { box.innerHTML = '<div class="dc-w red">لم أستطع قراءة أي سطر.</div>'; return; }
        let lu = 'm'; const rows = [];
        r.rows.forEach((x, i) => {
            const prev = rows[i - 1], ex = i === 0 || x.ex, fu = x.fu || (prev && !x.ex ? prev.tu : (x.tu || lu)), tu = x.tu || x.fu || lu;
            const row = newRow({ fv: ex ? String(x.from) : (prev ? prev.tv : '0'), fu: ex ? fu : prev.tu, tv: x.to === '' ? '' : String(x.to), tu, dose: String(x.dose), open: false, fAuto: !ex || (prev && prev.tv !== '' && String(x.from) === prev.tv && fu === prev.tu) });
            lu = x.to === '' ? fu : tu; rows.push(row);
        });
        tb.rows = rows; render(); const bad = r.bad.length ? r.bad : null;
        if (bad) $('dcTbErr').innerHTML = '<div class="dc-w">تعذّرت قراءة الأسطر: ' + bad.join('، ') + '</div>'; else if (r.rows[0].from > 0) $('dcTbErr').innerHTML = '<div class="dc-w">الشريحة الأولى تبدأ من ' + esc(E.fmt(r.rows[0].from)) + '؛ ما دونها خارج الجدول.</div>';
    };
    window.dcTbSave = async function () {
        tbRead(); const box = $('dcTbErr'), age = tb.crit === 'age', cv = (v, u) => v === '' ? '' : (age ? E.ageMonths(E.num(v), u) : E.num(v));
        const rows = tb.rows.map(r => { const o = { from: cv(r.fv, r.fu), to: cv(r.tv, r.tu), dose: r.dose === '' ? '' : E.num(r.dose), note: '', notRec: r.notRec }; if (o.from === '') o.from = 0; if (r.h1 !== '') o.freq = { type: 'everyh', h: E.num(r.h1), hMax: r.h2 !== '' ? E.num(r.h2) : '' }; return o; });
        if (!rows.some(r => r.dose !== '' || r.notRec)) { box.innerHTML = '<div class="dc-w red">أدخل جرعة واحدة على الأقل.</div>'; return; }
        let freq; if (tb.ftype === 'once') freq = { type: 'perday', min: 1, max: 1, once: true }; else if (tb.ftype === 'everyh') { if (!(E.has(tb.h1) && E.num(tb.h1) > 0)) { box.innerHTML = '<div class="dc-w red">حدّد عدد الساعات بين الجرعات.</div>'; return; } freq = { type: 'everyh', h: E.num(tb.h1), hMax: E.has(tb.h2) ? E.num(tb.h2) : '' }; }
        else { const fmin = E.has(tb.fmin) ? E.num(tb.fmin) : 0; if (!(fmin > 0)) { box.innerHTML = '<div class="dc-w red">حدّد عدد المرات يومياً.</div>'; return; } freq = { type: 'perday', min: fmin, max: E.has(tb.fmax) ? E.num(tb.fmax) : fmin }; }
        const t = { crit: tb.crit, ageU: 'm', unit: tb.unit, label: tb.label, freq, rows }, rules = E.tableToRules(t), errs = [];
        rules.forEach((r, i) => E.validateRule(r).forEach(e => errs.push('شريحة ' + (i + 1) + ': ' + e)));
        const warn = E.checkTable(rows.filter(r => r.dose !== '' || r.notRec)); rows.forEach((r, i) => { if (r.dose === '' && !r.notRec) warn.push('الصف ' + (i + 1) + ': بلا جرعة فلن يُحفظ'); });
        if (errs.length) { box.innerHTML = '<div class="dc-w red">' + errs.map(esc).join('<br>') + '</div>'; return; }
        if (warn.length) { const c = await Swal.fire({ icon: 'warning', title: 'راجع الجدول', html: warn.map(esc).join('<br>'), showCancelButton: true, confirmButtonText: 'حفظ رغم ذلك', cancelButtonText: 'رجوع' }); if (!c.isConfirmed) return; }
        const it = ensure(selR); rules.forEach(r => it.rules.push(r)); dcLog('إضافة جدول (' + rules.length + ' شريحة)', selR, tb.label); touch(it); save(); tb = null; toast('أُضيفت ' + rules.length + ' شريحة غير معتمدة؛ سجّل المرجع واعتمدها', 'success'); render();
    };

    // ---------- نموذج القاعدة ----------
    function blank() { return { id: 'r' + Date.now().toString(36) + Math.random().toString(36).slice(2, 5), label: '', route: 'PO', status: 'draft', pop: {}, dose: { kind: 'perkg', min: '', max: '', unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: '', max: '', h: '' }, maxDose: null, maxDay: null, duration: '', notes: '', ref: { src: '', date: '', page: '' }, test: null }; }
    window.dcNew = function () { tb = null; qk = null; ed = { idx: -1, rule: blank() }; render(); };
    window.dcEdit = function (i) { const it = item(selR); ed = { idx: i, rule: JSON.parse(JSON.stringify(it.rules[i])) }; render(); };
    window.dcDup = function (i) { const it = item(selR), c = JSON.parse(JSON.stringify(it.rules[i])); c.id = blank().id; c.status = 'draft'; delete c.verifiedAt; ed = { idx: -1, rule: c }; render(); };
    window.dcCancelEd = async function () { const r = await Swal.fire({ icon: 'warning', title: 'إلغاء التعديل؟', text: 'لن تُحفظ التغييرات.', showCancelButton: true, confirmButtonText: 'نعم، ألغِ', cancelButtonText: 'رجوع', confirmButtonColor: '#0f1c38' }); if (r.isConfirmed) { ed = null; render(); } };
    function ruleForm() {
        const r = ed.rule, p = r.pop || {}, d = r.dose, f = r.freq, ageU = (E.has(p.ageMinM) && +p.ageMinM % 12 === 0 && (!E.has(p.ageMaxM) || +p.ageMaxM % 12 === 0)) || (!E.has(p.ageMinM) && !E.has(p.ageMaxM)) ? 'y' : 'm', cv = m => E.has(m) ? E.fmt(ageU === 'y' ? +m / 12 : +m) : '';
        const ft = f.type || 'perday', cap = (c, id) => '<div class="dc-two">' + inp('dcF-' + id + 'A', c && E.has(c.amt) ? c.amt : '', 'اختياري') + sel('dcF-' + id + 'U', U.mass, (c && c.unit) || d.unit) + '</div>';
        let h = '<div class="dc-form"><div class="dc-sec"><b>' + (ed.idx < 0 ? 'قاعدة جديدة' : 'تعديل القاعدة') + '</b></div><div class="dc-grid">'
            + fld('الاستطباب / الوصف (English)', inp('dcF-label', r.label, 'e.g. Fever / pain, children', 'dir="ltr"'), true)
            + fld('طريق الإعطاء', sel('dcF-route', ['PO', 'IV', 'IM', 'SC', 'PR', 'Topical', 'Inhaled', 'Ophthalmic', 'Otic', 'Other'], r.route || 'PO'))
            + '</div><div class="dc-sec"><b>فئة المريض</b><small class="dc-hint">الحدود: من (مشمول) إلى (غير مشمول). اتركها فارغة إن لم تُقيَّد.</small></div><div class="dc-grid">'
            + fld('العمر: من', '<div class="dc-two">' + inp('dcF-ageMin', cv(p.ageMinM), '') + sel('dcF-ageU', [['y', 'سنة'], ['m', 'شهر']], ageU) + '</div>') + fld('العمر: إلى (أقل من)', inp('dcF-ageMax', cv(p.ageMaxM), ''))
            + fld('الوزن من (كغ)', inp('dcF-wMin', p.wMin, '')) + fld('الوزن إلى (أقل من)', inp('dcF-wMax', p.wMax, ''))
            + fld('الجنس', sel('dcF-sex', [['any', 'الكل'], ['M', 'ذكر'], ['F', 'أنثى']], p.sex || 'any')) + fld('', '')
            + '</div><div class="dc-sec"><b>الجرعة</b></div><div class="dc-grid">'
            + fld('النوع', sel('dcF-kind', [['perkg', 'لكل كغ'], ['fixed', 'جرعة ثابتة']], d.kind)) + fld('الأساس', sel('dcF-basis', [['dose', 'لكل جرعة'], ['day', 'لكل يوم (مقسومة)']], d.basis))
            + fld('الجرعة (من)', inp('dcF-dmin', d.min, '')) + fld('إلى (اختياري)', inp('dcF-dmax', d.max, ''))
            + fld('الوحدة', sel('dcF-dunit', U.mass.concat(U.pu), d.unit), true)
            + '</div><div class="dc-sec"><b>التكرار</b></div><div class="dc-grid">'
            + fld('النوع', sel('dcF-ftype', [['perday', 'مرات يومياً'], ['everyh', 'كل N ساعة']], ft, 'onchange="dcFreqShow()"'), true)
            + '<div class="dc-f dcFp"><label>عدد المرات (من)</label>' + inp('dcF-fmin', f.min, '') + '</div><div class="dc-f dcFp"><label>إلى (اختياري)</label>' + inp('dcF-fmax', f.max, '') + '</div><div class="dc-f dcFh w2"><label>كل كم ساعة</label>' + inp('dcF-fh', f.h, '') + '</div>'
            + '</div><details class="dc-adv"><summary>السقوف والمدة والمرجع (اختياري)</summary><div class="dc-sec"><b>السقوف</b></div><div class="dc-grid">' + fld('أقصى جرعة واحدة', cap(r.maxDose, 'md')) + fld('أقصى جرعة يومية', cap(r.maxDay, 'mdy')) + fld('سقف جرعة الكبار', cap(r.adultMax, 'ad')) + fld('أقصى عدد جرعات يومياً', inp('dcF-mdoses', r.maxDoses, 'اختياري')) + fld('مخصصة لحديثي الولادة (أقل من شهر)', '<label class="setup-sw"><input type="checkbox" id="dcF-neo"' + (r.neonatal ? ' checked' : '') + '><i></i></label>', true)
            + '</div><div class="dc-sec"><b>معلومات إضافية</b></div><div class="dc-grid">' + fld('المدة', inp('dcF-dur', r.duration, 'e.g. 5-7 days', 'dir="ltr"'), true)
            + fld('ملاحظات (English)', '<textarea id="dcF-notes" class="fu-in dc-ta" dir="ltr" rows="2">' + esc(r.notes) + '</textarea>', true)
            + fld('المرجع (اسم المصدر)', inp('dcF-rsrc', r.ref && r.ref.src, 'e.g. UpToDate / Lexicomp', 'dir="ltr"'), true) + fld('تاريخ المراجعة', '<input id="dcF-rdate" class="fu-in dc-in" type="date" value="' + esc(r.ref && r.ref.date) + '">') + fld('الصفحة / الرابط', inp('dcF-rpage', r.ref && r.ref.page, '', 'dir="ltr"'))
            + '</div><div class="dc-sec"><b>مثال تحقق (اختياري)</b><small class="dc-hint">يُحسب عند الحفظ ويُقارن بالناتج المتوقع.</small></div><div class="dc-grid">'
            + fld('الوزن (كغ)', inp('dcF-tw', r.test && r.test.w, '')) + fld('العمر (شهر)', inp('dcF-ta', r.test && r.test.ageM, '')) + fld('الجرعة الواحدة المتوقعة (بوحدة الجرعة)', inp('dcF-te', r.test && r.test.expect, ''), true)
            + '</div></details><div id="dcFErr"></div><div class="dc-ra"><button type="button" class="dc-btn main" onclick="dcSaveRule()">حفظ القاعدة</button><button type="button" class="dc-btn" onclick="dcCancelEd()">إلغاء</button></div></div>';
        setTimeout(dcFreqShow, 0); return h;
    }
    window.dcFreqShow = function () { const t = $('dcF-ftype') ? $('dcF-ftype').value : 'perday'; document.querySelectorAll('#doseBody .dcFp').forEach(e => { e.style.display = t === 'perday' ? '' : 'none'; }); document.querySelectorAll('#doseBody .dcFh').forEach(e => { e.style.display = t === 'everyh' ? '' : 'none'; }); };
    function readForm(old) {
        const v = id => ($(id) ? $(id).value.trim() : ''), n = id => (E.has(v(id)) ? E.num(v(id)) : ''), au = v('dcF-ageU');
        const mo = id => { const x = n(id); return x === '' ? '' : (au === 'y' ? x * 12 : x); };
        const pop = {}; const ps = { ageMinM: mo('dcF-ageMin'), ageMaxM: mo('dcF-ageMax'), wMin: n('dcF-wMin'), wMax: n('dcF-wMax') };
        Object.keys(ps).forEach(k => { if (ps[k] !== '') pop[k] = ps[k]; }); if (v('dcF-sex') === 'M' || v('dcF-sex') === 'F') pop.sex = v('dcF-sex');
        const ft = v('dcF-ftype'), freq = ft === 'everyh' ? { type: 'everyh', h: n('dcF-fh') } : { type: 'perday', min: n('dcF-fmin'), max: n('dcF-fmax') === '' ? n('dcF-fmin') : n('dcF-fmax') };
        const cap = id => (n('dcF-' + id + 'A') === '' ? null : { amt: n('dcF-' + id + 'A'), unit: v('dcF-' + id + 'U') });
        const te = n('dcF-te'), test = te === '' ? null : { w: n('dcF-tw'), ageM: n('dcF-ta'), expect: te };
        return { id: old.id, label: v('dcF-label'), route: v('dcF-route'), status: 'draft', pop, dose: { kind: v('dcF-kind'), min: n('dcF-dmin'), max: n('dcF-dmax'), unit: v('dcF-dunit'), basis: v('dcF-basis') }, freq, maxDose: cap('md'), maxDay: cap('mdy'), adultMax: cap('ad'), maxDoses: n('dcF-mdoses'), neonatal: !!($('dcF-neo') && $('dcF-neo').checked), duration: v('dcF-dur'), notes: v('dcF-notes'), ref: { src: v('dcF-rsrc'), date: v('dcF-rdate'), page: v('dcF-rpage') }, test };
    }
    const core = r => JSON.stringify([r.pop, r.dose, r.freq, r.maxDose, r.maxDay, r.adultMax, r.maxDoses, !!r.neonatal]);
    window.dcSaveRule = async function () {
        const it = ensure(selR), old = ed.rule, r = readForm(old), errs = E.validateRule(r), box = $('dcFErr');
        if (errs.length) { box.innerHTML = '<div class="dc-w red">' + errs.map(esc).join('<br>') + '</div>'; box.scrollIntoView({ block: 'center' }); return; }
        if (r.test) {   // مثال التحقق: الجرعة الواحدة المحسوبة (قبل التحويل لوحدة المنتج) يجب أن تساوي المتوقع
            const pt1 = {}; if (E.has(r.test.w)) pt1.wKg = r.test.w; if (E.has(r.test.ageM)) pt1.ageM = r.test.ageM;
            const m = E.ruleMatch(r, pt1), x = m.ok && !m.miss.length ? E.calcRule(r, pt1, null) : null;
            if (!x) { box.innerHTML = '<div class="dc-w red">مثال التحقق لا يطابق فئة القاعدة أو ينقصه وزن/عمر.</div>'; return; }
            const got = x.dose.max, exp = +r.test.expect;
            if (Math.abs(got - exp) > Math.max(0.01, exp * 0.01)) { box.innerHTML = '<div class="dc-w red">فشل مثال التحقق: الناتج ' + esc(E.fmt(got)) + ' ' + esc(r.dose.unit) + ' والمتوقع ' + esc(E.fmt(exp)) + '. راجع القاعدة.</div>'; return; }
        }
        const prev = ed.idx >= 0 ? it.rules[ed.idx] : null;
        if (prev && prev.status === 'verified' && core(prev) === core(r)) { r.status = 'verified'; r.verifiedAt = prev.verifiedAt; }
        else if (prev && prev.status === 'verified') toast('عُدِّلت قاعدة معتمدة: عادت إلى «مسودة» ويلزم اعتمادها من جديد', 'info');
        const h = Prog.start('حفظ القاعدة', { text: 'جارٍ الحفظ...' });
        if (ed.idx >= 0) it.rules[ed.idx] = r; else it.rules.push(r); dcLog(ed.idx >= 0 ? 'تعديل قاعدة' : 'إضافة قاعدة', selR, r.label); touch(it); save(); ed = null; h.ok('تم الحفظ'); render();
    };
    window.dcVerify = async function (i, el) {
        const it = item(selR), r = it && it.rules[i]; if (!r) return;
        if (!el.checked) { r.status = 'draft'; delete r.verifiedAt; dcLog('إلغاء اعتماد', selR, r.label); touch(it); save(); render(); return; }
        if (!(r.ref && r.ref.src && r.ref.date)) { el.checked = false; const g = await Swal.fire({ icon: 'info', title: 'المرجع مطلوب للاعتماد', text: 'سجّل اسم المرجع وتاريخ المراجعة أولاً.', showCancelButton: true, confirmButtonText: 'تعديل المرجع', cancelButtonText: 'إغلاق' }); if (g.isConfirmed) { dcEdit(i); setTimeout(() => { const e = $('dcF-rsrc'); if (e) { e.scrollIntoView({ block: 'center' }); e.focus(); } }, 150); } return; }
        if (E.validateRule(r).length) { el.checked = false; toast('القاعدة غير صالحة؛ عدّلها أولاً'); return; }
        const c = await Swal.fire({ icon: 'question', title: 'اعتماد القاعدة؟', html: 'تأكد أنك راجعت الأرقام مع المرجع المذكور:<br><b dir="ltr">' + esc(r.ref.src) + ' — ' + esc(r.ref.date) + '</b>', showCancelButton: true, confirmButtonText: 'نعم، اعتمد', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
        if (!c.isConfirmed) { el.checked = false; return; }
        r.status = 'verified'; r.verifiedAt = new Date().toISOString(); dcLog('اعتماد', selR, r.label); touch(it); save(); render();
    };
    window.dcDel = async function (i) {
        const it = item(selR); if (!it || !it.rules[i]) return; const lk = Object.values(db.items).filter(x => x.linkedTo === selR).length;
        const c = await Swal.fire({ icon: 'warning', title: 'حذف هذه القاعدة؟', html: 'لا يمكن التراجع.' + (lk ? '<br><b>' + lk + '</b> منتج مربوط بقواعد هذا المنتج ستتأثر.' : ''), showCancelButton: true, confirmButtonText: 'نعم، احذف', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c' });
        if (!c.isConfirmed) return; dcLog('حذف قاعدة', selR, it.rules[i].label); it.rules.splice(i, 1); touch(it); save(); render();
    };

    window.dcCopyFrom = async function () {
        const it = ensure(selR), id = await lkPick('اختر المنتج الذي يُنسخ جدوله'); if (!id) return; if (id === selR) { toast('اختر منتجاً آخر'); return; }
        const t = item(id); if (!t || !t.rules.length) { toast('لا توجد جرعات مسجلة في المنتج المختار'); return; }
        const rs = t.linkedTo && item(t.linkedTo) ? item(t.linkedTo).rules : t.rules, bad = E.canLink({ rules: rs }, it.strength);
        if (bad.length && !(E.validStrength(it.strength))) { await Swal.fire({ icon: 'error', title: 'لا يمكن النسخ', text: 'حدّد تركيز هذا المنتج أولاً.' }); return; }
        const c = await Swal.fire({ icon: 'question', title: 'نسخ ' + rs.length + ' جرعة؟', html: 'من: <b dir="ltr">' + esc(nameOf(id)) + '</b><br>تُنسخ غير معتمدة، وتُحسب بتركيز هذا المنتج.', showCancelButton: true, confirmButtonText: 'نسخ', cancelButtonText: 'إلغاء' }); if (!c.isConfirmed) return;
        JSON.parse(JSON.stringify(rs)).forEach(r => { r.id = blank().id; r.status = 'draft'; delete r.verifiedAt; if (E.PUNITS.includes(r.dose.unit) && bad.length) return; it.rules.push(r); }); dcLog('نسخ جرعات من منتج آخر', selR, ''); touch(it); save(); toast(bad.length ? 'نُسخت الجرعات؛ ما كان بوحدة المنتج وتركيزه مختلف لم يُنسخ' : 'تم النسخ', 'success'); render();
    };

    // ---------- الربط بين المنتجات ----------
    window.dcLink = async function () {
        const it = ensure(selR); if (it.rules.length) { toast('احذف قواعد هذا المنتج أولاً أو استعمل «فصل ونسخ»'); return; }
        if (Object.values(db.items).some(x => x.linkedTo === selR)) { toast('منتجات أخرى مربوطة بقواعد هذا المنتج، فلا يمكن ربطه بغيره'); return; }
        const id = await lkPick('اختر المنتج الذي تُؤخذ منه القواعد'); if (!id) return;
        if (id === selR) { toast('لا يمكن ربط المنتج بنفسه'); return; }
        const t = item(id); if (!t || t.linkedTo || !t.rules.length) { toast('المنتج المختار لا يملك قواعد خاصة به'); return; }
        const bad = E.canLink(t, it.strength);
        if (bad.length) { await Swal.fire({ icon: 'error', title: 'لا يمكن الربط', html: 'القواعد التالية مكتوبة بوحدة المنتج (مل/حبة) وتركيز المنتجين مختلف:<br><b dir="ltr">' + bad.map(esc).join('<br>') + '</b><br>حوّلها إلى ملغ في المنتج المصدر أولاً.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
        it.linkedTo = id; touch(it); save(); render();
    };
    window.dcUnlink = async function () { const c = await Swal.fire({ icon: 'warning', title: 'إلغاء الربط؟', text: 'ستختفي القواعد المربوطة من هذا المنتج.', showCancelButton: true, confirmButtonText: 'نعم', cancelButtonText: 'رجوع', confirmButtonColor: '#0f1c38' }); if (!c.isConfirmed) return; const it = item(selR); it.linkedTo = null; touch(it); save(); render(); };
    window.dcDetach = function () { const it = item(selR), t = item(it.linkedTo); if (!t) { it.linkedTo = null; save(); render(); return; } it.rules = JSON.parse(JSON.stringify(t.rules)).map(r => Object.assign(r, { id: blank().id })); it.linkedTo = null; touch(it); save(); render(); };

    // ---------- الرسم ----------
    function render() {
        const host = $('doseBody'); if (!host) return; if (!db) { host.innerHTML = '<div class="dc-card">جارٍ التحميل…</div>'; return; }
        if (tab === 'rules' && !owner()) tab = 'calc';
        const y = window.scrollY; if (tab === 'rules') renderRules(host); else renderCalc(host); window.scrollTo(0, y);
    }
    window.dcInit = async function () { await load(); render(); };
    window.dcRender = render;
    window.dcReload = function () { db = null; return dcInit(); };
})();

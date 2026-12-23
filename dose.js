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
        await load(); if (!o || o.app !== 'diwan-dose' || !Array.isArray(o.items)) return { ok: false, msg: 'This is not a dose rules file' };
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
    const ageTxt = m => { m = E.num(m); return m >= 12 && m % 12 === 0 ? (m / 12) + ' y' : E.fmt(m) + ' m'; };
    function strText(st) { return E.validStrength(st) ? '<span dir="ltr">' + esc(E.fmt(+st.a) + ' ' + st.au + ' / ' + E.fmt(+st.per) + ' ' + st.pu) + '</span>' : '<span class="dc-no">Not set</span>'; }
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
    const txt = (id, val, ph, extra) => inp(id, val, ph, extra).replace('inputmode="decimal"', 'inputmode="text"');   // حقول نصية: لوحة مفاتيح عادية (لا لوحة أرقام)
    const fld = (label, html, wide) => '<div class="dc-f' + (wide ? ' w2' : '') + '"><label>' + label + '</label>' + html + '</div>';
    const tabsHtml = () => '<div class="cu-seg dc-tabs"><button type="button" class="' + (tab === 'calc' ? 'on' : '') + '" onclick="dcTab(\'calc\')">Calculate dose</button>' + (owner() ? '<button type="button" class="' + (tab === 'rules' ? 'on' : '') + '" onclick="dcTab(\'rules\')">Enter rules</button>' : '') + '</div>';
    const SCAN = '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2"/><path d="M8 9v6M11 9v6M14 9v6M17 9v6"/></svg>';

    // ---------- منتقي المادة (بحث بالاسم أو الباركود) ----------
    const pickerHtml = k => '<div class="dc-pick"><div class="dc-pr"><input id="dcQ-' + k + '" class="fu-in" dir="auto" placeholder="Search by item name…" autocomplete="off" oninput="dcSearch(\'' + k + '\')"><button type="button" class="dc-sc" onclick="dcScan(\'' + k + '\')" aria-label="Scan barcode">' + SCAN + '</button></div><div id="dcR-' + k + '" class="dc-res"></div></div>';
    window.dcSearch = function (k) {
        const q = $('dcQ-' + k), box = $('dcR-' + k); if (!q || !box) return; const qn = normSearch(q.value);
        if (!qn) { box.innerHTML = ''; return; }
        const toks = qn.split(' '), found = products.filter(p => !p.arch).map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
        box.innerHTML = found.map(p => '<button type="button" class="dc-row" onclick="dcChoose(\'' + k + '\',' + p.id + ')"><span dir="ltr">' + dispNameHtml(p) + '</span></button>').join('') || '<div class="dc-none">No results</div>';
    };
    window.dcScan = function (k) {
        openBarcodeScanner(code => { const p = findByBarcode(code); if (!p || p.arch) { toast('No item with this barcode'); return; } window.dcChoose(k, p.id); }, {});
    };
    window.dcChoose = function (k, id) { if (k === 'c') { selC = id; pt = { age: '', ageU: 'y', w: '', sex: '', freqN: '' }; } else { selR = id; ed = null; } render(); };
    window.dcClear = function (k) { if (k === 'c') selC = 0; else { selR = 0; ed = null; } render(); };
    window.dcTab = function (t) { tab = t; ed = null; render(); };

    // ---------- Calculator screen ----------
    function bandChips(rules) {
        const seen = new Set(), out = [];
        rules.forEach(r => { const p = r.pop || {}; if (!E.has(p.ageMinM) && !E.has(p.ageMaxM)) return; const k = (p.ageMinM || 0) + '|' + (p.ageMaxM || ''); if (seen.has(k)) return; seen.add(k); out.push([+p.ageMinM || 0, E.has(p.ageMaxM) ? +p.ageMaxM : null]); });
        out.sort((a, b) => a[0] - b[0]);
        return out.length ? '<div class="dc-chips"><span class="dc-cl">Age bands:</span>' + out.map(b => '<button type="button" class="dc-chip" onclick="dcAgeSet(' + b[0] + ')">' + esc((b[0] ? ageTxt(b[0]) : '0') + (b[1] != null ? ' to <' + ageTxt(b[1]) : ' and over')) + '</button>').join('') + '</div>' : '';
    }
    window.dcAgeSet = function (m) { const y = m >= 12 && m % 12 === 0; if ($('dcAge')) { $('dcAge').value = y ? m / 12 : m; $('dcAgeU').value = y ? 'y' : 'm'; } calcRender(); };
    function renderCalc(host) {
        host.dir = 'ltr';
        const p = selC && prod(selC); let h = tabsHtml();
        if (!p) { host.innerHTML = h + '<div class="dc-card">' + pickerHtml('c') + '<small class="dc-hint">Search for the item or scan its barcode,<br>then enter the patient data to see the dose.</small></div>'; return; }
        const r = resolve(selC), usable = r.rules.filter(x => owner() || x.status === 'verified'), need = E.fieldsNeeded(usable);
        h += '<div class="dc-card"><div class="dc-top"><div class="dc-nm" dir="ltr">' + dispNameHtml(p) + '</div><button type="button" class="dc-x" onclick="dcClear(\'c\')">Change</button></div>';
        h += '<div class="dc-sub">Strength: ' + strText(r.strength) + (r.linked ? ' · Rules from: <span dir="ltr">' + esc(nameOf(r.linked)) + '</span>' : '') + '</div>';
        if (r.broken) h += '<div class="dc-warn">The linked rules are unavailable (the source product has no rules or is linked to another product).</div>';
        if (!usable.length) h += '<div class="dc-warn">' + (r.rules.length ? 'The doses for this item are not verified yet, so they cannot be shown.' : 'No doses are recorded for this item.') + '</div></div>';
        else {
            h += bandChips(usable) + '<div class="dc-grid">';
            if (need.includes('age')) h += fld('Age', '<div class="dc-two">' + inp('dcAge', pt.age, '0', 'oninput="dcCalc()"') + sel('dcAgeU', [['y', 'years'], ['m', 'months'], ['w', 'weeks'], ['d', 'days']], pt.ageU, 'onchange="dcCalc()"') + '</div>');
            if (need.includes('weight')) h += fld('Weight (kg)', inp('dcW', pt.w, 'kg', 'oninput="dcCalc()"'));
            const fo = [...new Set([].concat(...usable.map(x => E.freqOptions(x.freq))))].sort((a, b) => a - b); if (fo.length) h += fld('Times per day (optional)', '<div class="dc-chips" id="dcFq">' + fo.map(n => '<button type="button" class="dc-chip' + (+pt.freqN === n ? ' on' : '') + '" data-n="' + n + '" onclick="dcFreqSet(' + n + ')">' + n + '×</button>').join('') + '</div>', true);
            if (need.includes('sex')) h += fld('Sex', sel('dcSex', [['', '—'], ['M', 'Male'], ['F', 'Female']], pt.sex, 'onchange="dcCalc()"'));
            h += '</div><div id="dcRes"></div></div>';
        }
        host.innerHTML = h; if (usable.length) calcRender();
    }
    function readPt() {
        const v = id => ($(id) ? $(id).value : ''); pt = { age: v('dcAge'), ageU: v('dcAgeU') || 'y', w: v('dcW'), sex: v('dcSex'), freqN: pt.freqN || '' };
        const o = {}; if (E.has(pt.age)) o.ageM = E.ageMonths(pt.age, pt.ageU); if (E.has(pt.w)) o.wKg = E.num(pt.w); if (pt.sex) o.sex = pt.sex; if (E.has(pt.freqN)) o.freqN = +pt.freqN; return o;
    }
    const WRED = ['no-strength', 'unit-mismatch', 'family', 'unmeasurable'];
    const f2 = v => String(parseFloat(v.toFixed(2))), rngU = (a, b, u) => (a === b ? f2(a) : f2(a) + '–' + f2(b)) + ' ' + u;
    const freqLbl = t => String(t || '').replace(/^1 time\/day$/, 'once a day').replace(/^2 times\/day$/, 'twice a day').replace(/times?\/day/, 'times a day').replace(/every (\S+) h/, 'every $1 h');
    const perDose = x => x.product ? { a: x.product.rMin, b: x.product.rMax, u: x.product.unit } : { a: x.dose.min, b: x.dose.max, u: x.dose.unit };
    function dailyOf(x) { if (x.product && x.freq) return { a: x.product.rMin * x.freq.min, b: x.product.rMax * x.freq.max, u: x.product.unit }; return x.daily ? { a: x.daily.min, b: x.daily.max, u: x.daily.unit } : null; }
    const qtyTxt = (q, mg) => q ? f2(q.v) + ' ' + q.unit + (mg ? ' (' + esc(E.fmt(+mg.amt) + ' ' + mg.unit) + ')' : '') : '';
    // كتلة جرعة واحدة (تحميل أو صيانة): كل التكرارات إن وُجدت، أو سطر واحد؛ ثم الحد الأقصى بالمل
    function blockHtml(b, caps) {
        let h = '';
        if (b.byFreq) {
            h += '<div class="dc-fr">' + b.byFreq.map(r => { const pd = perDose(r), dl = dailyOf(r); return '<div class="dc-frr"><b>' + E.fmt(r.freq.min) + '× / day</b><span dir="ltr">' + esc(rngU(pd.a, pd.b, pd.u)) + ' per dose</span><i dir="ltr">' + (dl ? esc(rngU(dl.a, dl.b, dl.u)) + ' / day' : '') + '</i></div>'; }).join('') + '</div>';
        } else {
            const pd = perDose(b), dl = dailyOf(b);
            h += '<div class="dc-big" dir="ltr">' + esc(rngU(pd.a, pd.b, pd.u)) + ' <span>per dose · ' + esc(freqLbl(b.freqText)) + '</span></div>';
            h += '<div class="dc-meta" dir="ltr">Dose: ' + esc(E.fmt(b.dose.min) + (b.dose.max !== b.dose.min ? '–' + E.fmt(b.dose.max) : '') + ' ' + b.dose.unit) + (dl ? ' · Daily: ' + esc(rngU(dl.a, dl.b, dl.u)) : '') + '</div>';
        }
        const first = b.byFreq ? b.byFreq[0] : b;
        if (caps && caps.day && b.maxDayQty) h += '<div class="dc-meta" dir="ltr">Max per day: <b>' + qtyTxt(b.maxDayQty, caps.day) + '</b></div>';
        if (first.maxDoseQty && caps && caps.dose) h += '<div class="dc-meta" dir="ltr">Max single dose: <b>' + qtyTxt(first.maxDoseQty, caps.dose) + '</b></div>';
        const seen = new Set(); (b.byFreq || [b]).forEach(r => (r.warnings || []).forEach(w => { if (seen.has(w.k + w.t)) return; seen.add(w.k + w.t); h += '<div class="dc-w' + (WRED.includes(w.k) ? ' red' : '') + '">' + esc(w.t) + '</div>'; }));
        return h;
    }
    function resCard(x, rule) {
        if (x.notRec) return '<div class="dc-res-c draft"><div class="dc-w red">' + (x.neonate ? 'Age under one month: no dose is calculated for neonates here.<br>Ask the pharmacist or use a neonatal reference.' : 'Not recommended for this group according to the leaflet; do not dispense a dose.') + '</div>' + (x.notes ? '<div class="dc-notes" dir="ltr">' + esc(x.notes) + '</div>' : '') + '</div>';
        let h = '<div class="dc-res-c' + (x.status !== 'verified' ? ' draft' : '') + '"><div class="dc-rh"><b dir="ltr">' + esc(x.label || 'Dose') + '</b>' + (x.route ? '<i dir="ltr">' + esc(x.route) + '</i>' : '') + (x.status !== 'verified' ? '<em>Unverified</em>' : '') + '</div>';
        const caps = { day: rule && rule.maxDay, dose: rule && rule.maxDose };
        if (x.load) {
            h += '<div class="dc-day"><b>Day 1 · loading dose</b></div>' + blockHtml(x.load, { dose: rule && rule.load && rule.load.maxDose });
            h += '<div class="dc-day"><b>' + (x.days ? 'Day 2 to day ' + x.days : 'Day 2 onward') + ' · maintenance</b></div>';
        }
        h += blockHtml(x, caps);
        const cs = x.byFreq ? null : x.course; if (cs) h += '<div class="dc-course" dir="ltr">Total for ' + cs.days + (cs.days === 1 ? ' day: ' : ' days: ') + '<b>' + esc(rngU(cs.min, cs.max, cs.unit)) + '</b></div>';
        else if (x.byFreq && x.days) h += '<div class="dc-course" dir="ltr">Course: ' + x.days + ' day(s). ' + x.byFreq.map(r => r.course ? E.fmt(r.freq.min) + '×: ' + esc(rngU(r.course.min, r.course.max, r.course.unit)) : '').filter(Boolean).join(' · ') + '</div>';
        if (x.strength && E.validStrength(x.strength)) h += '<div class="dc-conc">Calculated for strength: <b dir="ltr">' + esc(E.fmt(+x.strength.a) + ' ' + x.strength.au + ' / ' + E.fmt(+x.strength.per) + ' ' + x.strength.pu) + '</b><br>Make sure it matches the pack (syrup, drops or forte).</div>';
        h += '<details class="dc-how"><summary>How was it calculated?</summary><div dir="ltr">' + (x.byFreq ? x.byFreq[0] : x).formula.map(esc).join('<br>') + '</div></details>';
        if (x.notes) h += '<div class="dc-notes" dir="ltr">' + esc(x.notes) + '</div>';
        if (x.ref && (x.ref.src || x.ref.date)) h += '<div class="dc-ref" dir="ltr">Ref: ' + esc([x.ref.src, x.ref.date, x.ref.page].filter(Boolean).join(' · ')) + '</div>';
        return h + '</div>';
    }
    function calcRender() {
        const box = $('dcRes'); if (!box || !selC) return; const r = resolve(selC), o = readPt();
        const res = E.calc({ strength: r.strength, rules: r.rules, srcStrength: r.srcStrength }, o, { onlyVerified: !owner(), allFreq: true });
        const NAMES = { age: 'age', weight: 'weight', sex: 'sex', freq: 'times per day' }, byId = {}; r.rules.forEach(x => { byId[x.id] = x; }); let h = '';
        if (res.errors.length) h = '<div class="dc-warn red">Implausible value: ' + res.errors.map(k => NAMES[k] || k).join(', ') + '. Check the input.</div>';
        else if (res.results.length) h = res.results.map(x => resCard(x, byId[x.ruleId])).join('');
        else if (res.needs.length) h = '<div class="dc-hint">Enter ' + res.needs.map(k => NAMES[k] || k).join(' and ') + ' to see the dose.</div>';
        else h = '<div class="dc-warn red">Outside the table: no dose is recorded for this value.<br>Ask the pharmacist or check the leaflet.</div>';
        box.innerHTML = h + '<div class="dc-disc">A decision aid for the pharmacist; check the result against the cited reference before dispensing.</div>';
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
        return '<div class="dc-sec"><b>Product strength</b>' + (sug ? '<small class="dc-hint">Suggested from the name; check, then save.</small>' : '') + '<div class="dc-grid">' + fld('Active amount', '<div class="dc-two">' + inp('dcSa', s.a, '120') + sel('dcSau', U.mass, s.au) + '</div>') + fld('per', '<div class="dc-two">' + inp('dcSp', s.per, '5') + sel('dcSpu', U.pu, s.pu, 'onchange="dcSplitShow()"') + '</div>') + '</div>'
            + '<div class="dc-tg" id="dcSplitRow"><span>Splittable (half tablet)</span><label class="setup-sw"><input type="checkbox" id="dcSplit" ' + (s.split === false ? '' : 'checked') + '><i></i></label></div><button type="button" class="dc-btn main" onclick="dcSaveStrength()">Save strength</button></div>';
    }
    window.dcSplitShow = function () { const r = $('dcSplitRow'); if (r) r.style.display = $('dcSpu') && $('dcSpu').value === 'tab' ? '' : 'none'; };
    window.dcSaveStrength = async function () {
        const st = { a: E.num($('dcSa').value), au: $('dcSau').value, per: E.num($('dcSp').value), pu: $('dcSpu').value };
        if (st.pu === 'tab') st.split = $('dcSplit').checked;
        if (!E.validStrength(st)) { toast('Enter a valid strength (amount, unit and per-volume)'); return; }
        const it = ensure(selR), unitRules = it.rules.filter(r => r.status === 'verified' && r.dose && E.PUNITS.includes(r.dose.unit));
        if (unitRules.length && it.strength && !E.sameConc(it.strength, st)) {   // قواعد معتمدة بوحدة المنتج (مل/حبة) كُتبت لتركيز آخر
            const c = await Swal.fire({ icon: 'warning', title: 'Change the strength?', html: unitRules.length + ' verified rule(s) are written in product units (mL / tablet) for the old strength.<br>They go back to draft and must be verified again.', showCancelButton: true, confirmButtonText: 'Yes, change', cancelButtonText: 'Cancel' });
            if (!c.isConfirmed) return; unitRules.forEach(r => { r.status = 'draft'; delete r.verifiedAt; }); dcLog('Strength changed: rules back to draft', selR, String(unitRules.length));
        }
        const h = Prog.start('Save strength', { text: 'Saving...' }); it.strength = st; touch(it); save(); h.ok('Saved'); render();
    };
    function ruleCard(r, i, ro) {
        const bad = E.validateRule(r), v = r.status === 'verified';
        return '<div class="dc-rule' + (v ? ' ok' : '') + '"><div class="dc-rh"><b dir="ltr">' + esc(r.label || 'Rule ' + (i + 1)) + '</b>' + (r.route ? '<i dir="ltr">' + esc(r.route) + '</i>' : '') + '<em class="' + (v ? 'v' : '') + '">' + (v ? 'Verified' : 'Draft') + '</em></div>'
            + '<div class="dc-meta" dir="ltr">' + esc(popTxt(r.pop)).replace(/&lt;/g, '&lt;') + '<br>' + esc(doseTxt(r)) + (r.maxDose && E.has(r.maxDose.amt) ? ' · max dose ' + esc(r.maxDose.amt + ' ' + r.maxDose.unit) : '') + (r.maxDay && E.has(r.maxDay.amt) ? ' · max/day ' + esc(r.maxDay.amt + ' ' + r.maxDay.unit) : '') + (r.days ? ' · ' + esc(r.days + ' day(s)') : '') + '</div>' + (r.load && r.load.dose ? '<div class="dc-meta" dir="ltr">Loading (day 1): ' + esc(E.fmt(+r.load.dose.min) + (E.has(r.load.dose.max) && +r.load.dose.max !== +r.load.dose.min ? '–' + E.fmt(+r.load.dose.max) : '') + ' mg/kg' + (r.load.dose.basis === 'day' ? '/day' : ' per dose') + ' · ' + E.FREQ_TXT(r.load.freq) + (r.load.maxDose && E.has(r.load.maxDose.amt) ? ' · max ' + r.load.maxDose.amt + ' mg' : '')) + '</div>' : '')
            + (r.ref && (r.ref.src || r.ref.date) ? '<div class="dc-ref" dir="ltr">Ref: ' + esc([r.ref.src, r.ref.date, r.ref.page].filter(Boolean).join(' · ')) + '</div>' : '<div class="dc-ref no">No reference recorded</div>')
            + (bad.length ? '<div class="dc-w red">' + esc(bad.join('؛ ')) + '</div>' : '')
            + (ro ? '' : '<div class="dc-ra rc"><div class="dc-tg"><span>Verify</span><label class="setup-sw"><input type="checkbox" ' + (v ? 'checked' : '') + ' onchange="dcVerify(' + i + ',this)"><i></i></label></div><button type="button" class="dc-btn" onclick="dcEdit(' + i + ')">Edit</button><button type="button" class="dc-btn dc-more2" aria-label="More actions" aria-expanded="false" onclick="dcMenu(' + i + ',this)">⋯</button><div class="dc-mi" hidden><button type="button" class="dc-btn" onclick="dcDup(' + i + ')">Duplicate</button><button type="button" class="dc-btn bad" onclick="dcDel(' + i + ')">Delete</button></div></div>') + '</div>';
    }
    function logHtml() {
        const a = (db.log || []).filter(x => !selR || x.pid === selR).slice(0, 15); if (!a.length) return '';
        return '<div class="dc-card"><details class="dc-adv"><summary>Change log (' + a.length + ')</summary>' + a.map(x => '<div class="dc-meta">' + esc(new Date(x.at).toLocaleString('en-GB')) + ' · ' + esc(x.user) + ' · ' + esc(x.act) + (x.label ? ' · <span dir="ltr">' + esc(x.label) + '</span>' : '') + '</div>').join('') + '</details></div>';
    }
    function renderRules(host) {
        host.dir = 'ltr'; let h = tabsHtml(); const p = selR && prod(selR);
        if (!p) { host.innerHTML = h + '<div class="dc-card">' + pickerHtml('r') + '<small class="dc-hint">Pick an item (name or barcode) to enter its rules or link it to another product\'s rules.</small></div>' + toolsHtml(); return; }
        const it = ensure(selR), r = resolve(selR);
        h += '<div class="dc-card"><div class="dc-top"><div class="dc-nm" dir="ltr">' + dispNameHtml(p) + '</div><button type="button" class="dc-x" onclick="dcClear(\'r\')">Change</button></div></div>';
        h += '<div class="dc-card">' + strengthForm(it, p) + '</div>';
        if (it.linkedTo) {
            h += '<div class="dc-card"><div class="dc-sec"><b>Rules linked to another product</b><div class="dc-nm" dir="ltr">' + esc(nameOf(it.linkedTo)) + '</div><small class="dc-hint">Edits to that product\'s rules apply here. mL/tablet conversion uses this product\'s strength.</small><div class="dc-ra"><button type="button" class="dc-btn" onclick="dcDetach()">Detach &amp; copy rules</button><button type="button" class="dc-btn bad" onclick="dcUnlink()">Unlink</button></div></div></div>';
            h += '<div class="dc-card"><b class="dc-t2">Rules (read-only)</b>' + (r.rules.length ? r.rules.map((x, i) => ruleCard(x, i, true)).join('') : '<div class="dc-warn">No rules available from the source product.</div>') + '</div>';
        } else {
            h += '<div class="dc-card"><div class="dc-top col"><b class="dc-t2">Rules (' + it.rules.length + ')</b><div class="dc-btns"><button type="button" class="dc-btn main" onclick="dcQkNew()">mg/kg dose</button><button type="button" class="dc-btn main" onclick="dcTbNew()">Dose table</button><button type="button" class="dc-btn" onclick="dcNew()">Advanced rule</button><button type="button" class="dc-btn" onclick="dcCopyFrom()">Copy from…</button>' + (it.rules.length ? '' : '<button type="button" class="dc-btn wide" onclick="dcLink()">Link to another product</button>') + '</div></div>' + (qk ? qkForm() : '') + (tb ? tbForm() : '') + (ed ? ruleForm() : '') + it.rules.map((x, i) => ruleCard(x, i, false)).join('') + (!it.rules.length && !ed ? '<div class="dc-hint">No rules yet.</div>' : '') + '</div>';
        }
        h += logHtml(); host.innerHTML = h + toolsHtml(); dcSplitShow();
    }
    function toolsHtml() { return '<div class="dc-card dc-tools"><button type="button" class="dc-btn" onclick="dcExportFile()">Export rules</button><label class="dc-btn dc-file">Import rules<input type="file" accept=".json,application/json" onchange="dcImportFile(this)"></label></div>'; }
    window.dcExportFile = async function () { await load(); const n = Object.keys(db.items).length; if (!n) { toast('No rules to export', 'info'); return; } await downloadFile('diwan-dose-rules-' + new Date().toISOString().slice(0, 10) + '.json', JSON.stringify(dcExport(), null, 2), 'application/json'); };
    window.dcImportFile = function (el) {
        const f = el.files && el.files[0]; if (!f) return; const rd = new FileReader();
        rd.onload = async () => { el.value = ''; let o; try { o = JSON.parse(rd.result); } catch (e) { toast('Invalid file'); return; } const h = Prog.start('Importing rules', { text: 'Importing...' }); const r = await dcImportData(o); if (!r.ok) { h.fail(r.msg); return; } h.ok('Imported'); await Swal.fire({ icon: 'success', title: 'Import complete', html: 'New: <b>' + r.add + '</b> • Updated: <b>' + r.upd + '</b> • Kept (existing is newer): <b>' + r.keep + '</b>' + (r.miss ? '<br>Items not matched to stock: <b>' + r.miss + '</b>' : ''), confirmButtonColor: '#0f1c38', confirmButtonText: 'OK' }); render(); };
        rd.readAsText(f);
    };



    // ---------- إدخال سريع: ملغم/كغم ----------
    window.dcQkNew = function () { ed = null; tb = null; qk = { dmin: '', dmax: '', basis: 'day', fr: [2, 3], capDay: '', days: '', lon: false, lmin: '', lmax: '', lbasis: 'dose', lfr: [1], lcap: '' }; render(); };
    function qkRead() { if (!qk || !$('dcQk-dmin')) return; qk.dmin = $('dcQk-dmin').value.trim(); qk.dmax = $('dcQk-dmax').value.trim(); qk.basis = $('dcQk-basis').value; qk.label = ($('dcQk-label') || {}).value; qk.cap = ($('dcQk-cap') || {}).value;
        qk.capDay = ($('dcQk-capday') || {}).value || ''; qk.days = ($('dcQk-days') || {}).value || ''; qk.lon = !!($('dcQk-lon') && $('dcQk-lon').checked);
        if (qk.lon && $('dcQk-lmin')) { qk.lmin = $('dcQk-lmin').value.trim(); qk.lmax = $('dcQk-lmax').value.trim(); qk.lbasis = $('dcQk-lbasis').value; qk.lcap = $('dcQk-lcap').value; } }
    function qkForm() {
        const fr = n => '<button type="button" class="dc-chip' + (qk.fr.includes(n) ? ' on' : '') + '" onclick="dcQkFr(' + n + ')">' + n + '×/day' + '</button>';
        return '<div class="dc-form"><div class="dc-sec"><b>mg/kg dose</b><small class="dc-hint">Dose per kg of body weight.<br>At calculation time the pharmacist picks the frequency from the options set here.<br>Result is converted to mL using the syrup strength.</small></div><div class="dc-grid">'
            + fld('Dose (mg/kg)', '<div class="dc-two">' + inp('dcQk-dmin', qk.dmin, 'e.g. 8') + inp('dcQk-dmax', qk.dmax, 'To (optional)') + '</div>', true)
            + fld('The stated dose is', sel('dcQk-basis', [['day', 'Per day (divided by frequency)'], ['dose', 'Per dose']], qk.basis, 'onchange="dcQkHdr()"'), true)
            + fld('Allowed frequencies', '<div class="dc-chips">' + [1, 2, 3, 4].map(fr).join('') + '</div>', true)
            + fld('Max single dose (mg)', inp('dcQk-cap', qk.cap || '', 'e.g. 500'))
            + fld('Max per day (mg)', inp('dcQk-capday', qk.capDay || '', 'e.g. 2000'))
            + fld('Duration (days, optional)', inp('dcQk-days', qk.days || '', 'e.g. 5'), true)
            + '<div class="dc-f w2"><div class="dc-tg"><span>Loading dose (day 1)</span><label class="setup-sw"><input type="checkbox" id="dcQk-lon" ' + (qk.lon ? 'checked' : '') + ' onchange="dcQkLoad()"><i></i></label></div></div>'
            + (qk.lon ? fld('Loading dose (mg/kg)', '<div class="dc-two">' + inp('dcQk-lmin', qk.lmin, 'e.g. 10') + inp('dcQk-lmax', qk.lmax, 'To (optional)') + '</div>', true)
                + fld('The loading dose is', sel('dcQk-lbasis', [['dose', 'Per dose'], ['day', 'Per day (divided by frequency)']], qk.lbasis), true)
                + fld('Loading frequencies', '<div class="dc-chips">' + [1, 2, 3, 4].map(n => '<button type="button" class="dc-chip' + (qk.lfr.includes(n) ? ' on' : '') + '" onclick="dcQkLfr(' + n + ')">' + n + '×/day</button>').join('') + '</div>', true)
                + fld('Max loading dose (mg)', inp('dcQk-lcap', qk.lcap || '', 'e.g. 500'), true) : '')
            + fld('Description (optional)', txt('dcQk-label', qk.label || '', 'e.g. Pneumonia', 'dir="ltr"'), true)
            + '</div><div id="dcQkErr"></div><div class="dc-ra bar"><button type="button" class="dc-btn main" onclick="dcQkSave()">Save (as draft)</button><button type="button" class="dc-btn" onclick="dcQkCancel()">Cancel</button></div></div>';
    }
    window.dcQkHdr = function () { qkRead(); };
    window.dcQkLoad = function () { qkRead(); render(); };
    window.dcQkLfr = function (n) { qkRead(); const i = qk.lfr.indexOf(n); if (i >= 0) qk.lfr.splice(i, 1); else qk.lfr.push(n); qk.lfr.sort(); render(); };
    window.dcQkFr = function (n) { qkRead(); const i = qk.fr.indexOf(n); if (i >= 0) qk.fr.splice(i, 1); else qk.fr.push(n); qk.fr.sort(); render(); };
    window.dcQkCancel = function () { qk = null; render(); };
    window.dcQkSave = function () {
        qkRead(); const box = $('dcQkErr'), fr = qk.fr.slice().sort(), lo = fr[0], hi = fr[fr.length - 1];
        if (!fr.length) { box.innerHTML = '<div class="dc-w red">Pick at least one frequency.</div>'; return; }
        if (fr.length > 1 && fr.some((n, i) => i && n !== fr[i - 1] + 1)) { box.innerHTML = '<div class="dc-w red">Pick consecutive counts (e.g. 2 and 3).</div>'; return; }
        const r = { id: blank().id, label: qk.label || 'mg/kg', route: 'PO', status: 'draft', pop: {}, dose: { kind: 'perkg', min: E.has(qk.dmin) ? E.num(qk.dmin) : '', max: E.has(qk.dmax) ? E.num(qk.dmax) : '', unit: 'mg', basis: qk.basis }, freq: { type: 'perday', min: lo, max: hi }, maxDose: E.has(qk.cap) ? { amt: E.num(qk.cap), unit: 'mg' } : null, maxDay: E.has(qk.capDay) ? { amt: E.num(qk.capDay), unit: 'mg' } : null, duration: '', notes: '', ref: { src: '', date: '', page: '' }, test: null };
        if (E.has(qk.days)) r.days = E.num(qk.days);
        if (qk.lon) {
            const lf = qk.lfr.slice().sort(); if (!lf.length) { box.innerHTML = '<div class="dc-w red">Pick at least one loading frequency.</div>'; return; }
            if (lf.length > 1 && lf.some((n, i) => i && n !== lf[i - 1] + 1)) { box.innerHTML = '<div class="dc-w red">Pick consecutive loading counts (e.g. 1 and 2).</div>'; return; }
            r.load = { dose: { kind: 'perkg', min: E.has(qk.lmin) ? E.num(qk.lmin) : '', max: E.has(qk.lmax) ? E.num(qk.lmax) : '', unit: 'mg', basis: qk.lbasis }, freq: { type: 'perday', min: lf[0], max: lf[lf.length - 1] }, maxDose: E.has(qk.lcap) ? { amt: E.num(qk.lcap), unit: 'mg' } : null };
        }
        const errs = E.validateRule(r); if (errs.length) { box.innerHTML = '<div class="dc-w red">' + errs.map(esc).join('<br>') + '</div>'; return; }
        if (qk.basis === 'dose' && fr.length > 1) { r.freq = { type: 'perday', min: lo, max: hi }; }
        const it = ensure(selR); it.rules.push(r); dcLog('Add mg/kg dose', selR, r.label); touch(it); save(); qk = null; toast('Saved as draft; add the reference and verify it', 'success'); render();
    };

    // ---------- Dose table entry (from leaflet) ----------
    const AGE_U = [['m', 'mo'], ['y', 'yr'], ['d', 'day'], ['w', 'wk']], UN = u => (AGE_U.find(x => x[0] === u) || [0, 'mo'])[1];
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
        const t = (v, u) => E.fmt(E.num(v)) + ' ' + (age ? UN(u) : 'kg');
        return { head: (r.fv === '' ? '0' : t(r.fv, r.fu)) + (r.tv === '' ? '+' : ' – ' + t(r.tv, r.tu)), dose: r.notRec ? 'Not recommended' : (r.dose === '' ? '' : E.fmt(E.num(r.dose)) + ' ' + du), fq: r.h1 !== '' ? 'every ' + E.fmt(E.num(r.h1)) + (r.h2 !== '' ? '–' + E.fmt(E.num(r.h2)) : '') + ' h' : '' };
    }
    const chips = (key, opts, cur) => '<div class="dc-chips">' + opts.map(o => '<button type="button" class="dc-chip' + (cur === o[0] ? ' on' : '') + '" onclick="dcTbSet(\'' + key + '\',\'' + o[0] + '\')">' + o[1] + '</button>').join('') + '</div>';
    window.dcTbSet = function (k, v) { tbRead(); tb[k] = v; render(); };
    function tbForm() {
        const age = tb.crit === 'age', du = tb.unit;
        const cellIn = (cls, id, v, extra) => inp(id, v, '', extra || 'onchange="dcTbSync()"').replace('class="fu-in dc-in"', 'class="fu-in dc-in v ' + cls + '"');
        const rows = tb.rows.map((r, i) => {
            const x = tbRowText(r, age, du), has = r.notRec || r.h1 !== '';
            return '<div class="dc-tbw" data-i="' + i + '"><div class="dc-tb1' + (age ? ' age' : '') + '">'
                + cellIn('fv', 'dcTb-f' + i, r.fv, 'oninput="this.dataset.m=1" onchange="dcTbSync()"') + (age ? '<button type="button" class="dc-uc fu" data-u="' + r.fu + '" onclick="dcTbUnit(' + i + ',\'f\')">' + UN(r.fu) + '</button>' : '')
                + cellIn('tv', 'dcTb-t' + i, r.tv) + (age ? '<button type="button" class="dc-uc tu" data-u="' + r.tu + '" onclick="dcTbUnit(' + i + ',\'t\')">' + UN(r.tu) + '</button>' : '')
                + cellIn('d', 'dcTb-d' + i, r.dose) + '<button type="button" class="dc-more' + (has ? ' on' : '') + '" onclick="dcTbMore(' + i + ')" aria-label="Row options">' + (r.open ? '▴' : '⋯') + '</button></div>'
                + (has && !r.open ? '<div class="dc-tbn">' + esc([x.dose && r.notRec ? x.dose : '', x.fq].filter(Boolean).join(' · ')) + '</div>' : '')
                + (r.open ? '<div class="dc-tb2"><span>Every</span>' + cellIn('h1', 'dcTb-h' + i, r.h1, '') + '<span>to</span>' + cellIn('h2', 'dcTb-hh' + i, r.h2, '') + '<span>h</span><span class="dc-tbsp"></span><span>Not recommended</span><label class="setup-sw"><input type="checkbox" class="x"' + (r.notRec ? ' checked' : '') + '><i></i></label><button type="button" class="pu-x" onclick="dcTbDel(' + i + ')" aria-label="Delete row">✕</button></div>' : '') + '</div>';
        }).join('');
        const fq = tb.ftype === 'perday' ? '<div class="dc-nu"><span>Times/day</span>' + inp('dcTb-fmin', tb.fmin, '3') + '<span>to</span>' + inp('dcTb-fmax', tb.fmax, '') + '</div>'
            : tb.ftype === 'everyh' ? '<div class="dc-nu"><span>Every</span>' + inp('dcTb-h1', tb.h1, '8') + '<span>to</span>' + inp('dcTb-h2', tb.h2, '') + '<span>h</span></div>' : '<small class="dc-hint">Single dose, no repeat.</small>';
        return '<div class="dc-form"><div class="dc-sec"><b>Dose table</b></div>'
            + '<div class="dc-grid">' + fld('Description', txt('dcTb-label', tb.label, 'e.g. Fever / pain', 'dir="ltr"'), true)
            + fld('Table by', chips('crit', [['age', 'Age'], ['weight', 'Weight']], tb.crit)) + fld('Dose unit', chips('unit', [['mL', 'mL'], ['mg', 'mg'], ['tab', 'tab']], tb.unit))
            + fld('Frequency', chips('ftype', [['perday', 'Times/day'], ['everyh', 'Every N h'], ['once', 'Once']], tb.ftype) + fq, true) + '</div>'
            + '<details class="dc-adv"' + (tb.rows.length <= 2 && !tb.rows.some(r => r.dose !== '') ? ' open' : '') + '><summary>Paste from leaflet</summary><textarea id="dcTbPaste" class="fu-in dc-ta" dir="ltr" rows="4" placeholder="3 months - 1 year  1.25&#10;1-2 years  2.5&#10;2-6 years  5"></textarea><div class="dc-ra"><button type="button" class="dc-btn" onclick="dcTbParse()">Convert to rows</button></div></details>'
            + '<div class="dc-tbh1' + (age ? ' age' : '') + '"><span>From</span>' + (age ? '<span></span>' : '') + '<span>To</span>' + (age ? '<span></span>' : '') + '<span>Dose ' + du + '</span><span></span></div><div id="dcTbRows">' + rows + '</div><div id="dcTbWarn"></div><div class="dc-ra"><button type="button" class="dc-btn" onclick="dcTbAdd()">Add row</button></div>'
            + '<div id="dcTbErr"></div><div class="dc-ra bar"><button type="button" class="dc-btn main" onclick="dcTbSave()">Save table (as draft)</button><button type="button" class="dc-btn" onclick="dcTbCancel()">Cancel</button></div></div>';
    }
    window.dcTbMore = function (i) { tbRead(); tb.rows[i].open = !tb.rows[i].open; render(); };
    window.dcTbAdd = function () { tbRead(); const l = tb.rows[tb.rows.length - 1]; tb.rows.push(newRow({ fu: l ? l.tu : 'm', tu: l ? l.tu : 'm' })); tb.rows.forEach((r, i) => { if (i && r.fAuto) { const q = tb.rows[i - 1]; if (q.tv !== '') { r.fv = q.tv; r.fu = q.tu; } } }); render(); setTimeout(() => { const e = $('dcTb-t' + (tb.rows.length - 1)); if (e) { e.focus(); e.scrollIntoView({ block: 'center' }); } }, 50); };
    window.dcTbDel = async function (i) { tbRead(); const c = await Swal.fire({ icon: 'warning', title: 'Delete this row?', showCancelButton: true, confirmButtonText: 'Yes, delete', cancelButtonText: 'Cancel' }); if (!c.isConfirmed) return; tb.rows.splice(i, 1); if (!tb.rows.length) tb.rows.push(newRow({ fv: '0', fAuto: false })); render(); };
    window.dcTbCancel = async function () { const c = await Swal.fire({ icon: 'warning', title: 'Discard this table?', text: 'Nothing entered will be saved.', showCancelButton: true, confirmButtonText: 'Yes, discard', cancelButtonText: 'Back' }); if (!c.isConfirmed) return; tb = null; render(); };
    window.dcTbParse = function () {
        tbRead(); const r = E.parseTable($('dcTbPaste').value), box = $('dcTbErr');
        if (!r.rows.length) { box.innerHTML = '<div class="dc-w red">Could not read any line.</div>'; return; }
        let lu = 'm'; const rows = [];
        r.rows.forEach((x, i) => {
            const prev = rows[i - 1], ex = i === 0 || x.ex, fu = x.fu || (prev && !x.ex ? prev.tu : (x.tu || lu)), tu = x.tu || x.fu || lu;
            const row = newRow({ fv: ex ? String(x.from) : (prev ? prev.tv : '0'), fu: ex ? fu : prev.tu, tv: x.to === '' ? '' : String(x.to), tu, dose: String(x.dose), open: false, fAuto: !ex || (prev && prev.tv !== '' && String(x.from) === prev.tv && fu === prev.tu) });
            lu = x.to === '' ? fu : tu; rows.push(row);
        });
        tb.rows = rows; render(); const bad = r.bad.length ? r.bad : null;
        if (bad) $('dcTbErr').innerHTML = '<div class="dc-w">Could not read: ' + bad.join(', ') + '</div>'; else if (r.rows[0].from > 0) $('dcTbErr').innerHTML = '<div class="dc-w">The first band starts at ' + esc(E.fmt(r.rows[0].from)) + '; anything below it is outside the table.</div>';
    };
    window.dcTbSave = async function () {
        tbRead(); const box = $('dcTbErr'), age = tb.crit === 'age', cv = (v, u) => v === '' ? '' : (age ? E.ageMonths(E.num(v), u) : E.num(v));
        const rows = tb.rows.map(r => { const o = { from: cv(r.fv, r.fu), to: cv(r.tv, r.tu), dose: r.dose === '' ? '' : E.num(r.dose), note: '', notRec: r.notRec }; if (o.from === '') o.from = 0; if (r.h1 !== '') o.freq = { type: 'everyh', h: E.num(r.h1), hMax: r.h2 !== '' ? E.num(r.h2) : '' }; return o; });
        if (!rows.some(r => r.dose !== '' || r.notRec)) { box.innerHTML = '<div class="dc-w red">Enter at least one dose.</div>'; return; }
        let freq; if (tb.ftype === 'once') freq = { type: 'perday', min: 1, max: 1, once: true }; else if (tb.ftype === 'everyh') { if (!(E.has(tb.h1) && E.num(tb.h1) > 0)) { box.innerHTML = '<div class="dc-w red">Set the hours between doses.</div>'; return; } freq = { type: 'everyh', h: E.num(tb.h1), hMax: E.has(tb.h2) ? E.num(tb.h2) : '' }; }
        else { const fmin = E.has(tb.fmin) ? E.num(tb.fmin) : 0; if (!(fmin > 0)) { box.innerHTML = '<div class="dc-w red">Set the number of times per day.</div>'; return; } freq = { type: 'perday', min: fmin, max: E.has(tb.fmax) ? E.num(tb.fmax) : fmin }; }
        const t = { crit: tb.crit, ageU: 'm', unit: tb.unit, label: tb.label, freq, rows }, rules = E.tableToRules(t), errs = [];
        rules.forEach((r, i) => E.validateRule(r).forEach(e => errs.push('Band ' + (i + 1) + ': ' + e)));
        const warn = E.checkTable(rows.filter(r => r.dose !== '' || r.notRec)); rows.forEach((r, i) => { if (r.dose === '' && !r.notRec) warn.push('Row ' + (i + 1) + ': no dose, will not be saved'); });
        if (errs.length) { box.innerHTML = '<div class="dc-w red">' + errs.map(esc).join('<br>') + '</div>'; return; }
        if (warn.length) { const c = await Swal.fire({ icon: 'warning', title: 'Review the table', html: warn.map(esc).join('<br>'), showCancelButton: true, confirmButtonText: 'Save anyway', cancelButtonText: 'Back' }); if (!c.isConfirmed) return; }
        const it = ensure(selR); rules.forEach(r => it.rules.push(r)); dcLog('Added dose table (' + rules.length + ' bands)', selR, tb.label); touch(it); save(); tb = null; toast('Added ' + rules.length + ' draft bands; add the reference and verify', 'success'); render();
    };

    // ---------- نموذج القاعدة ----------
    function blank() { return { id: 'r' + Date.now().toString(36) + Math.random().toString(36).slice(2, 5), label: '', route: 'PO', status: 'draft', pop: {}, dose: { kind: 'perkg', min: '', max: '', unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: '', max: '', h: '' }, maxDose: null, maxDay: null, duration: '', notes: '', ref: { src: '', date: '', page: '' }, test: null }; }
    window.dcNew = function () { tb = null; qk = null; ed = { idx: -1, rule: blank() }; render(); };
    window.dcEdit = function (i) { const it = item(selR); ed = { idx: i, rule: JSON.parse(JSON.stringify(it.rules[i])) }; render(); };
    window.dcDup = function (i) { const it = item(selR), c = JSON.parse(JSON.stringify(it.rules[i])); c.id = blank().id; c.status = 'draft'; delete c.verifiedAt; ed = { idx: -1, rule: c }; render(); };
    window.dcCancelEd = async function () { const r = await Swal.fire({ icon: 'warning', title: 'Cancel editing?', text: 'Changes will not be saved.', showCancelButton: true, confirmButtonText: 'Yes, cancel', cancelButtonText: 'Back', confirmButtonColor: '#0f1c38' }); if (r.isConfirmed) { ed = null; render(); } };
    function ruleForm() {
        const r = ed.rule, p = r.pop || {}, d = r.dose, f = r.freq, ageU = (E.has(p.ageMinM) && +p.ageMinM % 12 === 0 && (!E.has(p.ageMaxM) || +p.ageMaxM % 12 === 0)) || (!E.has(p.ageMinM) && !E.has(p.ageMaxM)) ? 'y' : 'm', cv = m => E.has(m) ? E.fmt(ageU === 'y' ? +m / 12 : +m) : '';
        const ft = f.type || 'perday', cap = (c, id) => '<div class="dc-two">' + inp('dcF-' + id + 'A', c && E.has(c.amt) ? c.amt : '', 'optional') + sel('dcF-' + id + 'U', U.mass, (c && c.unit) || d.unit) + '</div>';
        let h = '<div class="dc-form"><div class="dc-sec"><b>' + (ed.idx < 0 ? 'New rule' : 'Edit rule') + '</b></div><div class="dc-grid">'
            + fld('Indication / description', txt('dcF-label', r.label, 'e.g. Fever / pain, children', 'dir="ltr"'), true)
            + fld('Route', sel('dcF-route', ['PO', 'IV', 'IM', 'SC', 'PR', 'Topical', 'Inhaled', 'Ophthalmic', 'Otic', 'Other'], r.route || 'PO'))
            + '</div><div class="dc-sec"><b>Patient group</b><small class="dc-hint">Bounds: from (included) to (excluded). Leave empty for no limit.</small></div><div class="dc-grid">'
            + fld('Age from', '<div class="dc-two">' + inp('dcF-ageMin', cv(p.ageMinM), '') + sel('dcF-ageU', [['y', 'years'], ['m', 'months']], ageU) + '</div>') + fld('Age to (below)', inp('dcF-ageMax', cv(p.ageMaxM), ''))
            + fld('Weight from (kg)', inp('dcF-wMin', p.wMin, '')) + fld('Weight to (below)', inp('dcF-wMax', p.wMax, ''))
            + fld('Sex', sel('dcF-sex', [['any', 'Any'], ['M', 'Male'], ['F', 'Female']], p.sex || 'any')) + fld('', '')
            + '</div><div class="dc-sec"><b>Dose</b></div><div class="dc-grid">'
            + fld('Type', sel('dcF-kind', [['perkg', 'Per kg'], ['fixed', 'Fixed dose']], d.kind)) + fld('Basis', sel('dcF-basis', [['dose', 'Per dose'], ['day', 'Per day (divided)']], d.basis))
            + fld('Dose (from)', inp('dcF-dmin', d.min, '')) + fld('To (optional)', inp('dcF-dmax', d.max, ''))
            + fld('Unit', sel('dcF-dunit', U.mass.concat(U.pu), d.unit), true)
            + '</div><div class="dc-sec"><b>Frequency</b></div><div class="dc-grid">'
            + fld('Type', sel('dcF-ftype', [['perday', 'Times per day'], ['everyh', 'Every N hours']], ft, 'onchange="dcFreqShow()"'), true)
            + '<div class="dc-f dcFp"><label>Times (from)</label>' + inp('dcF-fmin', f.min, '') + '</div><div class="dc-f dcFp"><label>To (optional)</label>' + inp('dcF-fmax', f.max, '') + '</div><div class="dc-f dcFh w2"><label>Every how many hours</label>' + inp('dcF-fh', f.h, '') + '</div>'
            + '</div><details class="dc-adv"><summary>Caps, duration &amp; reference (optional)</summary><div class="dc-sec"><b>Caps</b></div><div class="dc-grid">' + fld('Max single dose', cap(r.maxDose, 'md')) + fld('Max daily dose', cap(r.maxDay, 'mdy')) + fld('Adult dose ceiling', cap(r.adultMax, 'ad')) + fld('Max doses per day', inp('dcF-mdoses', r.maxDoses, 'optional')) + fld('For neonates (under 1 month)', '<label class="setup-sw"><input type="checkbox" id="dcF-neo"' + (r.neonatal ? ' checked' : '') + '><i></i></label>', true)
            + '</div><div class="dc-sec"><b>Additional info</b></div><div class="dc-grid">' + fld('Duration', txt('dcF-dur', r.duration, 'e.g. 5-7 days', 'dir="ltr"'), true)
            + fld('Notes', '<textarea id="dcF-notes" class="fu-in dc-ta" dir="ltr" rows="2">' + esc(r.notes) + '</textarea>', true)
            + fld('Reference (source)', txt('dcF-rsrc', r.ref && r.ref.src, 'e.g. UpToDate / Lexicomp', 'dir="ltr"'), true) + fld('Review date', '<input id="dcF-rdate" class="fu-in dc-in" type="date" value="' + esc(r.ref && r.ref.date) + '">') + fld('Page / link', txt('dcF-rpage', r.ref && r.ref.page, '', 'dir="ltr"'))
            + '</div><div class="dc-sec"><b>Check example (optional)</b><small class="dc-hint">Computed on save and compared to the expected result.</small></div><div class="dc-grid">'
            + fld('Weight (kg)', inp('dcF-tw', r.test && r.test.w, '')) + fld('Age (months)', inp('dcF-ta', r.test && r.test.ageM, '')) + fld('Expected single dose (in dose unit)', inp('dcF-te', r.test && r.test.expect, ''), true)
            + '</div></details><div id="dcFErr"></div><div class="dc-ra bar"><button type="button" class="dc-btn main" onclick="dcSaveRule()">Save rule</button><button type="button" class="dc-btn" onclick="dcCancelEd()">Cancel</button></div></div>';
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
        return { id: old.id, label: v('dcF-label'), route: v('dcF-route'), status: 'draft', pop, dose: { kind: v('dcF-kind'), min: n('dcF-dmin'), max: n('dcF-dmax'), unit: v('dcF-dunit'), basis: v('dcF-basis') }, freq, maxDose: cap('md'), maxDay: cap('mdy'), adultMax: cap('ad'), maxDoses: n('dcF-mdoses'), neonatal: !!($('dcF-neo') && $('dcF-neo').checked), load: old.load || undefined, days: old.days != null && old.days !== '' ? old.days : undefined, duration: v('dcF-dur'), notes: v('dcF-notes'), ref: { src: v('dcF-rsrc'), date: v('dcF-rdate'), page: v('dcF-rpage') }, test };
    }
    const core = r => JSON.stringify([r.pop, r.dose, r.freq, r.maxDose, r.maxDay, r.adultMax, r.maxDoses, r.load || null, r.days != null ? r.days : null, !!r.neonatal, r.route || '', (r.ref && r.ref.src) || '', (r.ref && r.ref.date) || '', (r.ref && r.ref.page) || '']);   // تغيير المسار أو المرجع يلغي الاعتماد
    window.dcSaveRule = async function () {
        const it = ensure(selR), old = ed.rule, r = readForm(old), errs = E.validateRule(r), box = $('dcFErr');
        if (errs.length) { box.innerHTML = '<div class="dc-w red">' + errs.map(esc).join('<br>') + '</div>'; box.scrollIntoView({ block: 'center' }); return; }
        if (r.test) {   // check example: computed single dose must equal expected
            const pt1 = {}; if (E.has(r.test.w)) pt1.wKg = r.test.w; if (E.has(r.test.ageM)) pt1.ageM = r.test.ageM;
            const m = E.ruleMatch(r, pt1), x = m.ok && !m.miss.length ? E.calcRule(r, pt1, null) : null;
            if (!x) { box.innerHTML = '<div class="dc-w red">The check example does not match the rule group or lacks weight/age.</div>'; return; }
            const got = x.dose.max, exp = +r.test.expect;
            if (Math.abs(got - exp) > Math.max(0.01, exp * 0.01)) { box.innerHTML = '<div class="dc-w red">Check example failed: result ' + esc(E.fmt(got)) + ' ' + esc(r.dose.unit) + ' but expected ' + esc(E.fmt(exp)) + '. Review the rule.</div>'; return; }
        }
        const prev = ed.idx >= 0 ? it.rules[ed.idx] : null;
        if (prev && prev.status === 'verified' && core(prev) === core(r)) { r.status = 'verified'; r.verifiedAt = prev.verifiedAt; }
        else if (prev && prev.status === 'verified') toast('Verified rule edited: back to draft, verify again', 'info');
        const h = Prog.start('Save rule', { text: 'Saving...' });
        if (ed.idx >= 0) it.rules[ed.idx] = r; else it.rules.push(r); dcLog(ed.idx >= 0 ? 'Edit rule' : 'Add rule', selR, r.label); touch(it); save(); ed = null; h.ok('Saved'); render();
    };
    window.dcVerify = async function (i, el) {
        const it = item(selR), r = it && it.rules[i]; if (!r) return;
        if (!el.checked) { r.status = 'draft'; delete r.verifiedAt; dcLog('Unverified', selR, r.label); touch(it); save(); render(); return; }
        if (!(r.ref && r.ref.src && r.ref.date)) { el.checked = false; const g = await Swal.fire({ icon: 'info', title: 'Reference required to verify', text: 'Enter the reference name and review date first.', showCancelButton: true, confirmButtonText: 'Edit reference', cancelButtonText: 'Close' }); if (g.isConfirmed) { dcEdit(i); setTimeout(() => { const e = $('dcF-rsrc'); if (e) { e.scrollIntoView({ block: 'center' }); e.focus(); } }, 150); } return; }
        if (E.validateRule(r).length) { el.checked = false; toast('Rule is invalid; fix it first'); return; }
        const c = await Swal.fire({ icon: 'question', title: 'Verify rule?', html: 'Confirm you checked the numbers against the stated reference:<br><b dir="ltr">' + esc(r.ref.src) + ' — ' + esc(r.ref.date) + '</b>', showCancelButton: true, confirmButtonText: 'Yes, verify', cancelButtonText: 'Cancel', confirmButtonColor: '#0f1c38' });
        if (!c.isConfirmed) { el.checked = false; return; }
        r.status = 'verified'; r.verifiedAt = new Date().toISOString(); dcLog('Verify', selR, r.label); touch(it); save(); render();
    };
    window.dcMenu = function (i, b) { const x = b && b.closest('.dc-ra') && b.closest('.dc-ra').querySelector('.dc-mi'); if (!x) return; const open = x.hidden; x.hidden = !open; b.setAttribute('aria-expanded', open ? 'true' : 'false'); };
    if (window.visualViewport && !window.__dcVv) {   // ظهور لوحة المفاتيح: يبقى الحقل المحدد ظاهراً وسط الشاشة
        window.__dcVv = 1;
        visualViewport.addEventListener('resize', () => { const a = document.activeElement; if (a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName) && a.closest && a.closest('#doseBody')) setTimeout(() => { try { a.scrollIntoView({ block: 'center' }); } catch (e) { /* تجاهل */ } }, 120); });
    }
    window.dcDel = async function (i) {
        const it = item(selR); if (!it || !it.rules[i]) return; const lk = Object.values(db.items).filter(x => x.linkedTo === selR).length;
        const c = await Swal.fire({ icon: 'warning', title: 'Delete this rule?', html: 'This cannot be undone.' + (lk ? '<br><b>' + lk + '</b> linked product(s) use this product\'s rules and will be affected.' : ''), showCancelButton: true, confirmButtonText: 'Yes, delete', cancelButtonText: 'Cancel', confirmButtonColor: '#b91c1c' });
        if (!c.isConfirmed) return; dcLog('Delete rule', selR, it.rules[i].label); it.rules.splice(i, 1); touch(it); save(); render();
    };

    window.dcCopyFrom = async function () {
        const it = ensure(selR), id = await lkPick('Pick the product to copy from'); if (!id) return; if (id === selR) { toast('Pick another product'); return; }
        const t = item(id); if (!t || !t.rules.length) { toast('The selected product has no doses'); return; }
        const rs = t.linkedTo && item(t.linkedTo) ? item(t.linkedTo).rules : t.rules, bad = E.canLink({ rules: rs }, it.strength);
        if (bad.length && !(E.validStrength(it.strength))) { await Swal.fire({ icon: 'error', title: 'Cannot copy', text: 'Set this product\'s strength first.' }); return; }
        const c = await Swal.fire({ icon: 'question', title: 'Copy ' + rs.length + ' dose(s)?', html: 'From: <b dir="ltr">' + esc(nameOf(id)) + '</b><br>Copied as drafts; computed with this product\'s strength.', showCancelButton: true, confirmButtonText: 'Duplicate', cancelButtonText: 'Cancel' }); if (!c.isConfirmed) return;
        JSON.parse(JSON.stringify(rs)).forEach(r => { r.id = blank().id; r.status = 'draft'; delete r.verifiedAt; if (E.PUNITS.includes(r.dose.unit) && bad.length) return; it.rules.push(r); }); dcLog('Copied doses from another product', selR, ''); touch(it); save(); toast(bad.length ? 'Copied; rules in product units with a different strength were skipped' : 'Copied', 'success'); render();
    };

    // ---------- الربط بين المنتجات ----------
    window.dcLink = async function () {
        const it = ensure(selR); if (it.rules.length) { toast('Delete this product\'s rules first, or use Detach and copy'); return; }
        if (Object.values(db.items).some(x => x.linkedTo === selR)) { toast('Other products link to this one, so it cannot be linked'); return; }
        const id = await lkPick('Pick the product to take rules from'); if (!id) return;
        if (id === selR) { toast('A product cannot link to itself'); return; }
        const t = item(id); if (!t || t.linkedTo || !t.rules.length) { toast('The selected product has no rules of its own'); return; }
        const bad = E.canLink(t, it.strength);
        if (bad.length) { await Swal.fire({ icon: 'error', title: 'Cannot link', html: 'These rules use product units (mL/tab) and the two strengths differ:<br><b dir="ltr">' + bad.map(esc).join('<br>') + '</b><br>Convert them to mg in the source product first.', confirmButtonColor: '#0f1c38', confirmButtonText: 'OK' }); return; }
        it.linkedTo = id; touch(it); save(); render();
    };
    window.dcUnlink = async function () { const c = await Swal.fire({ icon: 'warning', title: 'Unlink?', text: 'Linked rules will disappear from this product.', showCancelButton: true, confirmButtonText: 'Yes', cancelButtonText: 'Back', confirmButtonColor: '#0f1c38' }); if (!c.isConfirmed) return; const it = item(selR); it.linkedTo = null; touch(it); save(); render(); };
    // القواعد بوحدة المنتج (مل/حبة) المعتمدة على تركيز المصدر: إن اختلف تركيزه عن تركيز هذا المنتج تعود مسودة وتحتاج مراجعة
    window.dcDetach = function () {
        const it = item(selR), t = item(it.linkedTo); if (!t) { it.linkedTo = null; save(); render(); return; }
        let dem = 0; it.rules = JSON.parse(JSON.stringify(t.rules)).map(r => { r.id = blank().id; if (E.PUNITS.includes(r.dose.unit) && !E.sameConc(t.strength, it.strength) && r.status === 'verified') { r.status = 'draft'; delete r.verifiedAt; dem++; } return r; });
        it.linkedTo = null; dcLog('Detach and copy', selR, dem ? dem + ' rule(s) back to draft' : ''); touch(it); save(); if (dem) toast(dem + ' rule(s) are in product units with a different strength: back to draft, verify again', 'info'); render();
    };

    // ---------- الرسم ----------
    function render() {
        const host = $('doseBody'); if (!host) return; if (!db) { host.innerHTML = '<div class="dc-card">Loading…</div>'; return; }
        if (tab === 'rules' && !owner()) tab = 'calc';
        const y = window.scrollY; if (tab === 'rules') renderRules(host); else renderCalc(host); window.scrollTo(0, y);
    }
    window.dcInit = async function () { await load(); render(); };
    window.dcRender = render;
    window.dcReload = function () { db = null; return dcInit(); };
})();

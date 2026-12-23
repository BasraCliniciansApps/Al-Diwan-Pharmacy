// =====================================================================
// محرك حساب الجرعات (دوال نقية بلا واجهة، تعمل في المتصفح وفي node للاختبار).
// القاعدة (rule) تصف جرعة لفئة مرضى؛ والمحرك يطابق المريض ويحسب الجرعة ويحوّلها إلى مل/حبات بتركيز المنتج مع التقريب والسقوف والتحذيرات.
// اتفاقية الحدود: [من، إلى) أي الحد الأدنى مشمول والأعلى غير مشمول (العمر بالأشهر، الوزن كغ، CrCl مل/د).
// =====================================================================
(function (root) {
    'use strict';
    const MASS = { mcg: 1, mg: 1e3, g: 1e6 };                                   // أساسها mcg
    const OPAQUE = ['IU', 'mEq', 'mmol'];                                       // وحدات لا تُحوَّل لغيرها
    const PUNITS = ['mL', 'tab', 'cap', 'sachet', 'supp', 'amp', 'vial', 'drop', 'puff', 'patch'];   // وحدات المنتج
    const DOSE_UNITS = Object.keys(MASS).concat(OPAQUE, PUNITS);
    const LIM = { ageMmax: 1440, wMin: 0.3, wMax: 300, crMax: 400 };
    const fam = u => MASS[u] ? 'mass' : OPAQUE.includes(u) ? u : PUNITS.includes(u) ? 'p:' + u : '';
    const num = v => { const n = typeof v === 'number' ? v : parseFloat(String(v).replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[,\s،]/g, '')); return isFinite(n) ? n : NaN; };
    const has = v => v !== undefined && v !== null && v !== '' && isFinite(num(v));
    const r2 = n => Math.round(n * 100) / 100;
    const fmt = n => { if (!isFinite(n)) return '—'; const a = Math.abs(n); return String(a >= 100 ? Math.round(n * 10) / 10 : a >= 10 ? Math.round(n * 100) / 100 : Math.round(n * 1000) / 1000).replace(/\.0+$/, ''); };
    function toBase(amount, unit) { return MASS[unit] ? amount * MASS[unit] : amount; }
    function sameFam(a, b) { return fam(a) && fam(a) === fam(b); }
    function conv(amount, from, to) { if (from === to) return amount; if (MASS[from] && MASS[to]) return amount * MASS[from] / MASS[to]; return NaN; }
    const ageMonths = (v, unit) => { const n = num(v); if (!isFinite(n)) return NaN; return unit === 'y' ? n * 12 : unit === 'w' ? n * 12 / 52.1775 : unit === 'd' ? n * 12 / 365.25 : n; };

    // ---------- التحقق من المدخلات والقواعد ----------
    function checkPatient(pt) {
        const e = [];
        if (has(pt.ageM) && (num(pt.ageM) < 0 || num(pt.ageM) > LIM.ageMmax)) e.push('age');
        if (has(pt.wKg) && (num(pt.wKg) < LIM.wMin || num(pt.wKg) > LIM.wMax)) e.push('weight');
        if (has(pt.crcl) && (num(pt.crcl) < 0 || num(pt.crcl) > LIM.crMax)) e.push('crcl');
        return e;
    }
    function freqN(f) { if (!f) return null; if (f.type === 'everyh') { const h = num(f.h), hm = has(f.hMax) && num(f.hMax) > h ? num(f.hMax) : h; return h > 0 ? { min: 24 / hm, max: 24 / h } : null; } const a = num(f.min), b = has(f.max) ? num(f.max) : a; return a > 0 && b >= a ? { min: a, max: b } : null; }
    function freqOptions(f) { const r = freqN(f); if (!r || r.min === r.max) return []; const o = []; for (let i = Math.ceil(r.min - 1e-9); i <= Math.floor(r.max + 1e-9) && o.length < 6; i++) o.push(i); return o.length > 1 ? o : []; }
    function validateRule(rule) {
        const e = [], d = rule && rule.dose, p = (rule && rule.pop) || {};
        if (!d || !DOSE_UNITS.includes(d.unit)) e.push('Invalid dose unit');
        if (!d || !(num(d.min) > 0)) e.push('Dose must be greater than zero');
        if (d && has(d.max) && num(d.max) < num(d.min)) e.push('Dose maximum is below the minimum');
        if (d && d.kind === 'perkg' && !(MASS[d.unit] || OPAQUE.includes(d.unit))) e.push('Per-kg dose must use a mass unit (mg, mcg, g)');
        const f = freqN(rule && rule.freq); if (!f) e.push('Invalid frequency');
        [['age', p.ageMinM, p.ageMaxM], ['weight', p.wMin, p.wMax], ['crcl', p.crMin, p.crMax]].forEach(([k, a, b]) => { if (has(a) && has(b) && num(b) <= num(a)) e.push('Illogical group bound (' + k + ')'); });
        ['maxDose', 'maxDay'].forEach(k => { const c = rule[k]; if (c && has(c.amt)) { if (!(num(c.amt) > 0)) e.push('Invalid cap'); else if (d && !sameFam(c.unit, d.unit) && !(d.kind === 'perkg' && sameFam(c.unit, d.unit))) e.push('Cap unit does not match dose unit'); } });
        if (rule && rule.load) { const l = rule.load, ld = l.dose; if (!ld || !(num(ld.min) > 0)) e.push('Loading dose must be greater than zero'); else if (has(ld.max) && num(ld.max) < num(ld.min)) e.push('Loading dose maximum is below the minimum'); if (!freqN(l.freq)) e.push('Invalid loading frequency'); }
        if (rule && has(rule.days) && !(num(rule.days) >= 1 && num(rule.days) <= 365 && Math.floor(num(rule.days)) === num(rule.days))) e.push('Duration must be a whole number of days (1–365)');
        return e;
    }
    function validStrength(s) { return !!(s && num(s.a) > 0 && num(s.per) > 0 && (MASS[s.au] || OPAQUE.includes(s.au)) && PUNITS.includes(s.pu)); }

    // ---------- مطابقة القاعدة ----------
    function ruleMatch(rule, pt) {
        const p = rule.pop || {}, miss = [];
        let ok = true;
        const chk = (key, val, lo, hi) => { if (!has(lo) && !has(hi)) return; if (!has(val)) { if (!miss.includes(key)) miss.push(key); return; } const v = num(val); if (has(lo) && v < num(lo)) ok = false; if (has(hi) && v >= num(hi)) ok = false; };
        chk('age', pt.ageM, p.ageMinM, p.ageMaxM); chk('weight', pt.wKg, p.wMin, p.wMax); chk('crcl', pt.crcl, p.crMin, p.crMax);
        if (rule.dose && rule.dose.kind === 'perkg' && !has(pt.wKg) && !miss.includes('weight')) miss.push('weight');
        if (p.sex === 'M' || p.sex === 'F') { if (!pt.sex) { if (!miss.includes('sex')) miss.push('sex'); } else if (pt.sex !== p.sex) ok = false; }
        return { ok, miss: ok ? miss : [] };
    }

    // ---------- التقريب والتحويل إلى وحدة المنتج ----------
    function stepFor(pu, qty, strength) { if (pu === 'mL') return qty >= 10 ? 0.5 : 0.1; if (pu === 'tab') return (strength && strength.split === false) ? 1 : 0.5; return 1; }
    function floorTo(q, step) { return parseFloat((Math.floor(q / step + 1e-9) * step).toFixed(4)); }
    function roundTo(q, step) { return parseFloat((Math.round(q / step + 1e-9) * step).toFixed(4)); }
    function toProductQty(amount, unit, st) {   // amount بوحدة unit → كمية بوحدة المنتج
        if (PUNITS.includes(unit)) return st && st.pu === unit ? { q: amount, same: true } : { err: 'unit' };
        if (!validStrength(st)) return { err: 'strength' };
        if (!sameFam(unit, st.au)) return { err: 'family' };
        const perUnit = toBase(num(st.a), st.au) / num(st.per);   // كمية الفعّال (أساس) لكل وحدة منتج
        return { q: toBase(amount, unit) / perUnit };
    }
    const FREQ_TXT = f => f.once ? 'single dose' : f.type === 'everyh' ? 'every ' + fmt(num(f.h)) + (has(f.hMax) && num(f.hMax) > num(f.h) ? '–' + fmt(num(f.hMax)) : '') + ' h' : (has(f.max) && num(f.max) !== num(f.min) ? fmt(num(f.min)) + '–' + fmt(num(f.max)) : fmt(num(f.min))) + ' time' + (num(f.max || f.min) === 1 ? '' : 's') + '/day';

    // ---------- حساب قاعدة واحدة ----------
    function sameConc(a, b) { if (!a || !b || a.pu !== b.pu || !sameFam(a.au, b.au)) return false; const x = toBase(num(a.a), a.au) / num(a.per), y = toBase(num(b.a), b.au) / num(b.per); return Math.abs(x - y) <= 1e-9 * Math.max(1, Math.abs(x)); }
    function calcRule(rule, pt, st, srcSt) {
        const d = rule.dose, W = []; const out = { ruleId: rule.id, label: rule.label || '', route: rule.route || '', status: rule.status === 'verified' ? 'verified' : 'draft', ref: rule.ref || null, notes: rule.notes || '', duration: rule.duration || '', warnings: W, formula: [] };
        let fr = freqN(rule.freq), fq = rule.freq; out.freqText = FREQ_TXT(rule.freq);
        if (pt && has(pt.freqN) && fr) { const n = num(pt.freqN); if (n >= fr.min - 1e-9 && n <= fr.max + 1e-9 && fr.min !== fr.max) { fr = { min: n, max: n }; fq = { type: 'perday', min: n, max: n }; out.freqText = FREQ_TXT(fq); out.freqChosen = n; } }
        out.freq = fr; out.freqOpts = freqOptions(rule.freq);
        // 1) الجرعة الخام (بوحدة القاعدة)
        const kg = d.kind === 'perkg' ? num(pt.wKg) : 1, lo = num(d.min) * kg, hi = (has(d.max) ? num(d.max) : num(d.min)) * kg;
        let a = lo, b = hi;
        out.formula.push(d.kind === 'perkg' ? fmt(num(d.min)) + (has(d.max) && num(d.max) !== num(d.min) ? '–' + fmt(num(d.max)) : '') + ' ' + d.unit + '/kg' + (d.basis === 'day' ? '/day' : '') + ' × ' + fmt(kg) + ' kg = ' + fmt(lo) + (hi !== lo ? '–' + fmt(hi) : '') + ' ' + d.unit + (d.basis === 'day' ? '/day' : '') : fmt(num(d.min)) + (has(d.max) && num(d.max) !== num(d.min) ? '–' + fmt(num(d.max)) : '') + ' ' + d.unit + (d.basis === 'day' ? '/day' : ' per dose'));
        // 2) إلى جرعة واحدة
        if (d.basis === 'day') { a = lo / fr.min; b = hi / fr.min; out.formula.push('÷ ' + fmt(fr.min) + ' doses/day = ' + fmt(a) + (b !== a ? '–' + fmt(b) : '') + ' ' + d.unit + ' per dose'); }
        // 3) السقوف
        const capMax = rule.maxDose && has(rule.maxDose.amt) ? rule.maxDose : null, capDay = rule.maxDay && has(rule.maxDay.amt) ? rule.maxDay : null, capAd = rule.adultMax && has(rule.adultMax.amt) ? rule.adultMax : null;
        if (capMax && sameFam(capMax.unit, d.unit)) { const c = conv(num(capMax.amt), capMax.unit, d.unit); if (isFinite(c) && b > c) { b = c; if (a > c) a = c; W.push({ k: 'cap-dose', t: 'Capped at max single dose ' + fmt(num(capMax.amt)) + ' ' + capMax.unit }); } }
        if (capAd && sameFam(capAd.unit, d.unit)) { const c = conv(num(capAd.amt), capAd.unit, d.unit); if (isFinite(c) && b > c) { b = c; if (a > c) a = c; W.push({ k: 'cap-adult', t: 'Capped at the adult dose ' + fmt(num(capAd.amt)) + ' ' + capAd.unit }); } }
        if (d.kind === 'perkg' && !capMax && !capAd && !capDay) W.push({ k: 'no-cap', t: 'No adult ceiling defined for this per-kg rule' });
        if (capDay && sameFam(capDay.unit, d.unit)) {
            const c = conv(num(capDay.amt), capDay.unit, d.unit);
            if (isFinite(c) && b * fr.max > c + 1e-9) {
                const n = Math.floor(c / b + 1e-9);
                if (d.basis !== 'day' && n >= 1) { fr = { min: Math.min(fr.min, n), max: Math.min(fr.max, n) }; out.freqText = fr.min === fr.max ? fmt(fr.max) + ' dose' + (fr.max === 1 ? '' : 's') + '/day max' : FREQ_TXT({ type: 'perday', min: fr.min, max: fr.max }); W.push({ k: 'dose-count', t: 'Limited to ' + n + ' dose(s) per 24 h so the daily total does not exceed ' + fmt(num(capDay.amt)) + ' ' + capDay.unit }); }
                else { const perMax = c / fr.max; if (b > perMax + 1e-9) { b = perMax; if (a > perMax) a = perMax; W.push({ k: 'cap-day', t: 'Limited so the daily total does not exceed ' + fmt(num(capDay.amt)) + ' ' + capDay.unit }); } }
            }
        }
        if (has(rule.maxDoses) && num(rule.maxDoses) >= 1 && fr.max > num(rule.maxDoses)) { const n = Math.floor(num(rule.maxDoses)); fr = { min: Math.min(fr.min, n), max: n }; out.freqText = fmt(n) + ' dose' + (n === 1 ? '' : 's') + '/day max'; W.push({ k: 'dose-count', t: 'No more than ' + n + ' doses per 24 h' }); }
        out.freq = fr; out.strength = st || null;
        if (d.kind === 'perkg' && num(pt.wKg) < 3 && !has(pt.ageM)) W.push({ k: 'low-weight', t: 'Weight under 3 kg: confirm the rule is meant for neonates / premature infants' });
        out.dose = { min: a, max: b, unit: d.unit };
        out.daily = { min: a * fr.min, max: b * fr.max, unit: d.unit };
        // 4) إلى وحدة المنتج + التقريب
        const blocked = srcSt && PUNITS.includes(d.unit) && !sameConc(srcSt, st);   // قاعدة بوحدة المنتج منقولة من منتج بتركيز مختلف: لا تحويل
        const qa = blocked ? { err: 'unit' } : toProductQty(a, d.unit, st), qb = blocked ? { err: 'unit' } : toProductQty(b, d.unit, st);
        if (qa.err || qb.err) { out.product = null; out.productErr = qa.err || qb.err; if (qa.err === 'strength') W.push({ k: 'no-strength', t: 'Concentration not set for this product; showing the dose only' }); else if (qa.err === 'unit') W.push({ k: 'unit-mismatch', t: 'Rule is written in a different product unit; cannot convert' }); else W.push({ k: 'family', t: 'Dose unit is incompatible with the product strength unit' }); }
        else {
            const pu = st && PUNITS.includes(d.unit) ? d.unit : st.pu, step = stepFor(pu, qb.q, st), fixedML = d.kind === 'fixed' && pu === 'mL' && d.unit === 'mL';
            const rnd = q => fixedML ? roundTo(q, 0.05) : floorTo(q, step);
            let ra = rnd(qa.q), rb = rnd(qb.q); if (rb < ra) rb = ra;
            const perUnit = PUNITS.includes(d.unit) ? null : toBase(num(st.a), st.au) / num(st.per);
            const dev = perUnit ? Math.max(Math.abs(ra * perUnit - toBase(a, d.unit)) / toBase(a, d.unit), Math.abs(rb * perUnit - toBase(b, d.unit)) / toBase(b, d.unit)) * 100 : 0;
            out.exact = { unit: pu, min: qa.q, max: qb.q };
            out.product = { unit: pu, min: qa.q, max: qb.q, rMin: ra, rMax: rb, step, devPct: Math.round(dev * 10) / 10 };
            if (ra <= 0 || dev > 15) { out.product = null; out.productErr = 'measure'; W.push({ k: 'unmeasurable', t: ra <= 0 ? 'Dose is below the smallest measurable amount (' + fmt(step) + ' ' + pu + '); no volume is shown' : 'Measurable amount differs from the dose by ' + fmt(dev) + '%; no volume is shown' }); }
            else if (dev > 5) W.push({ k: 'rounding', t: 'Rounding down changes the dose by ' + fmt(dev) + '%; consider a different product strength' });
            if (out.product && perUnit && PUNITS.includes(pu)) { out.delivered = { min: fromBase(ra * perUnit, d.unit), max: fromBase(rb * perUnit, d.unit), unit: d.unit }; }
            if (out.product) out.formula.push('÷ (' + fmt(num(st.a)) + ' ' + st.au + ' / ' + fmt(num(st.per)) + ' ' + st.pu + ') = ' + fmt(qa.q) + (qb.q !== qa.q ? '–' + fmt(qb.q) : '') + ' ' + pu + ' → ' + fmt(ra) + (rb !== ra ? '–' + fmt(rb) : '') + ' ' + pu + ' (rounded down to ' + fmt(step) + ')');
        }
        const mq = cap => { if (!cap || !has(cap.amt) || !validStrength(st)) return null; const q = toProductQty(num(cap.amt), cap.unit, st); if (q.err || !(q.q > 0)) return null; return { unit: st.pu, v: floorTo(q.q, stepFor(st.pu, q.q, st)) }; };   // الحد الأقصى بوحدة المنتج (مل) مقرّباً للأسفل
        out.maxDayQty = mq(rule.maxDay); out.maxDoseQty = mq(rule.maxDose);
        if (out.status !== 'verified') W.unshift({ k: 'draft', t: 'UNVERIFIED rule (draft)' });
        return out;
    }

    // ---------- جداول الجرعات (إدخال سريع) ----------
    const AR = '٠١٢٣٤٥٦٧٨٩', toEn = t => String(t == null ? '' : t).replace(/[٠-٩]/g, c => AR.indexOf(c)).replace(/[۰-۹]/g, c => c.charCodeAt(0) - 0x6F0).replace(/٫/g, '.').replace(/،/g, ' ');
    // نص ملصوق → صفوف {from,to,dose,doseMax}: ٣ أرقام = من،إلى،جرعة؛ ٤ = من،إلى،جرعة من،جرعة إلى؛ رقمان = إلى،جرعة (من = «إلى» السابق)
    function parseTable(text) {
        const rows = [], bad = []; let prev = 0;
        String(text || '').split(/\r?\n/).forEach((ln, i) => {
            const t = toEn(ln).trim(); if (!t) return;
            const UR = /(\d+(?:\.\d+)?)\s*(سنة|سنه|سنوات|سنين|سنتين|y|yr|yrs|years?|شهر|أشهر|اشهر|شهور|m|mo|mos|months?|يوم|أيام|ايام|d|days?|أسبوع|اسبوع|أسابيع|اسابيع|w|wks?|weeks?)?(?![a-z])/gi, M = []; let mm;
            while ((mm = UR.exec(t))) { const w = (mm[2] || '').toLowerCase(); M.push({ n: Number(mm[1]), u: !w ? '' : /^(سن|y)/.test(w) ? 'y' : /^(شهر|أشهر|اشهر|شهور|m)/.test(w) ? 'm' : /^(يوم|أيام|ايام|d)/.test(w) ? 'd' : 'w' }); }
            const nums = M.map(x => x.n), us = M.map(x => x.u); for (let k = us.length - 2; k >= 0; k--) if (!us[k] && us[k + 1] && !(nums.length === 3 && k === 1)) us[k] = us[k + 1];
            const au = us.filter(Boolean).pop() || '', open = /\+|فما فوق|فأكثر|فاكثر|≥|>=|above|over|and up/i.test(t); let r = null;
            if (open && nums.length === 2) { r = { from: nums[0], to: '', dose: nums[1], fu: us[0] || '', ex: true }; }
            else if (nums.length === 2) { r = { from: prev, to: nums[0], dose: nums[1] }; r.tu = us[0] || ''; }
            else if (nums.length === 3) { const mx = us[0] && us[1] && us[0] !== us[1], a = mx ? nums[0] : Math.min(nums[0], nums[1]), b = mx ? nums[1] : Math.max(nums[0], nums[1]); r = { from: a, to: b, dose: nums[2] }; }
            else if (nums.length === 4) { const mx = us[0] && us[1] && us[0] !== us[1], a = mx ? nums[0] : Math.min(nums[0], nums[1]), b = mx ? nums[1] : Math.max(nums[0], nums[1]); r = { from: a, to: b, dose: Math.min(nums[2], nums[3]), doseMax: Math.max(nums[2], nums[3]) }; }
            if (!r) { bad.push(i + 1); return; }
            if (r.doseMax === r.dose) delete r.doseMax; if (au) r.u = au; if (nums.length >= 3) { r.fu = us[0] || ''; r.tu = us[1] || ''; r.ex = true; } rows.push(r); if (r.to !== '') prev = r.to;
        });
        return { rows, bad };
    }
    // فحوص الجدول عند الحفظ: ترتيب، تداخل، فجوة، تناقص الجرعة
    function checkTable(rows) {
        const w = []; const R = (rows || []).filter(r => has(r.dose) || r.notRec);
        for (let i = 0; i < R.length; i++) {
            const r = R[i]; if (has(r.to) && num(r.to) <= num(r.from)) w.push('Row ' + (i + 1) + ': "To" must be greater than "From"');
            if (i) { const q = R[i - 1]; if (has(q.to) && num(r.from) < num(q.to) - 1e-9) w.push('Row ' + (i + 1) + ': overlaps the previous row'); else if (has(q.to) && num(r.from) > num(q.to) + 1e-9) w.push('Row ' + (i + 1) + ': gap from the previous row (' + fmt(num(q.to)) + '–' + fmt(num(r.from)) + ')'); if (!r.notRec && !q.notRec && has(r.dose) && has(q.dose) && num(r.dose) < num(q.dose) - 1e-9) w.push('Row ' + (i + 1) + ': dose is lower than the previous row; check the leaflet'); }
        }
        return w;
    }
    // جدول → قواعد. t = {crit:'weight'|'age', ageU:'m'|'y', unit:'mL'|'mg'…, freq:{min,max}, label, route, rows}
    function tableToRules(t) {
        const out = [], f = t.ageU === 'y' ? 12 : 1;
        (t.rows || []).forEach((r, i) => {
            if (!r.notRec && !has(r.dose)) return;
            const pop = {}, lo = has(r.from) ? num(r.from) : 0, hi = has(r.to) ? num(r.to) : null;
            if (t.crit === 'age') { if (lo > 0) pop.ageMinM = lo * f; else pop.ageMinM = 0; if (hi != null) pop.ageMaxM = hi * f; } else { if (lo > 0) pop.wMin = lo; if (hi != null) pop.wMax = hi; }
            const fr = r.freq && (has(r.freq.min) || has(r.freq.h)) ? r.freq : t.freq;
            out.push({ id: 'r' + Date.now().toString(36) + i + Math.random().toString(36).slice(2, 4), label: t.label || '', route: t.route || 'PO', status: 'draft', pop, dose: { kind: 'fixed', min: has(r.dose) ? num(r.dose) : 1, max: has(r.doseMax) ? num(r.doseMax) : '', unit: t.unit || 'mL', basis: 'dose' }, freq: fr.type === 'everyh' ? { type: 'everyh', h: num(fr.h), hMax: has(fr.hMax) ? num(fr.hMax) : '' } : { type: 'perday', min: num(fr.min), max: has(fr.max) ? num(fr.max) : num(fr.min), once: fr.once ? true : undefined }, notRec: r.notRec ? true : undefined, maxDose: null, maxDay: null, duration: '', notes: r.note || '', ref: t.ref || { src: '', date: '', page: '' }, test: null });
        });
        return out;
    }
    function fromBase(v, unit) { return MASS[unit] ? v / MASS[unit] : v; }

    // جرعة التحميل (اليوم الأول): قاعدة مشتقة من rule.load بنفس مجموعة المرضى والمسار والمرجع
    const loadRuleOf = rule => ({ id: rule.id + '~load', label: 'Loading dose (day 1)', route: rule.route, status: rule.status, pop: {}, dose: Object.assign({ kind: 'perkg', unit: 'mg', basis: 'dose' }, rule.load.dose), freq: rule.load.freq, maxDose: rule.load.maxDose || null, maxDay: null, adultMax: rule.adultMax || null, maxDoses: null, ref: rule.ref });
    // قاعدة بقاعدة: all=true يعرض كل التكرارات الممكنة للقواعد «لكل يوم» بدل طلب اختيار واحد
    function runOne(rule, pt, st, srcSt, all) {
        const opts = freqOptions(rule.freq), chosen = has(pt.freqN) && opts.includes(num(pt.freqN));
        if (all && rule.dose && rule.dose.basis === 'day' && opts.length > 1 && !chosen) { const rows = opts.map(n => calcRule(rule, Object.assign({}, pt, { freqN: n }), st, srcSt)), o = Object.assign({}, rows[0]); o.byFreq = rows; return o; }
        return calcRule(rule, pt, st, srcSt);
    }
    // مجموع الكمية لكل المدة (اختياري): اليوم الأول (تحميل إن وُجد) + بقية الأيام بجرعة الصيانة، كله بوحدة المنتج
    function courseOf(m, l, days) {
        const n = Math.floor(num(days)); if (!(n >= 1) || !m || !m.product || !m.freq) return null;
        const perDay = x => x && x.product && x.freq ? { min: x.product.rMin * x.freq.min, max: x.product.rMax * x.freq.max, u: x.product.unit } : null;
        const rest = perDay(m), d1 = l ? perDay(l.byFreq ? l.byFreq[0] : l) : rest; if (!rest || !d1 || d1.u !== rest.u) return null;
        return { days: n, unit: rest.u, min: d1.min + (n - 1) * rest.min, max: d1.max + (n - 1) * rest.max };
    }

    // ---------- حساب منتج كامل ----------
    // item = { strength, rules } (بعد حلّ الربط)؛ opts.onlyVerified لإخفاء المسودات عن غير المدير
    function calc(item, pt, opts) {
        opts = opts || {}; const res = { results: [], needs: [], errors: checkPatient(pt || {}), skipped: 0 };
        if (res.errors.length) return res;
        (item.rules || []).forEach(rule => {
            if (validateRule(rule).length) { res.skipped++; return; }
            if (opts.onlyVerified && rule.status !== 'verified') { res.skipped++; return; }
            const m = ruleMatch(rule, pt);
            if (m.ok && !m.miss.length && has(pt.ageM) && num(pt.ageM) < 1 && !rule.neonatal) { res.neoBlocked = true; return; }
            if (m.miss.length) m.miss.forEach(k => { if (!res.needs.includes(k)) res.needs.push(k); });
            if (m.ok && !m.miss.length && rule.notRec) { res.results.push({ ruleId: rule.id, notRec: true, label: rule.label || '', status: rule.status === 'verified' ? 'verified' : 'draft', warnings: [], notes: rule.notes || '' }); return; }
            if (!opts.allFreq && m.ok && !m.miss.length && rule.dose && rule.dose.basis === 'day' && freqOptions(rule.freq).length && !(has(pt.freqN) && freqOptions(rule.freq).includes(num(pt.freqN)))) { if (!res.needs.includes('freq')) res.needs.push('freq'); res.freqOpts = freqOptions(rule.freq); return; }
            if (m.ok && !m.miss.length) {
                const main = runOne(rule, pt, item.strength, item.srcStrength, !!opts.allFreq);
                if (rule.load) { const l = runOne(loadRuleOf(rule), pt, item.strength, item.srcStrength, !!opts.allFreq); (l.byFreq || [l]).forEach(x => { x.warnings = x.warnings.filter(w => w.k !== 'draft'); }); main.load = l; }
                if (has(rule.days)) (main.byFreq || [main]).forEach(x => { x.days = Math.floor(num(rule.days)); x.course = courseOf(x, main.load, rule.days); });
                res.results.push(main);
            }
        });
        if (res.neoBlocked && !res.results.length) res.results.push({ ruleId: 'neo', notRec: true, neonate: true, label: '', status: 'verified', warnings: [], notes: '' });
        return res;
    }
    // الحقول التي تحتاجها قواعد المنتج (لعرض خانات الإدخال المناسبة فقط)
    function fieldsNeeded(rules) {
        const s = new Set();
        (rules || []).forEach(r => { const p = r.pop || {}; if (has(p.ageMinM) || has(p.ageMaxM)) s.add('age'); if (has(p.wMin) || has(p.wMax) || (r.dose && r.dose.kind === 'perkg')) s.add('weight'); if (has(p.crMin) || has(p.crMax)) s.add('crcl'); if (p.sex === 'M' || p.sex === 'F') s.add('sex'); });
        return [...s];
    }
    // هل يمكن ربط منتج بقواعد منتج آخر؟ القواعد المكتوبة بوحدة المنتج (مل/حبة) لا تنتقل لمنتج بتركيز مختلف
    function canLink(targetItem, ownStrength) {
        const bad = [], ts = targetItem && targetItem.strength;
        (targetItem && targetItem.rules || []).forEach(r => { if (r.dose && PUNITS.includes(r.dose.unit) && !sameConc(ts, ownStrength)) bad.push(r.label || r.id); });
        return bad;
    }
    // كوكرافت-غولت: العمر بالسنوات، الوزن كغ، الكرياتينين mg/dL (أو µmol/L)
    function crcl(o) {
        const age = num(o.ageY), w = num(o.wKg); let scr = num(o.scr); if (o.scrUnit === 'umol') scr = scr / 88.4;
        if (!(age >= 18 && age <= 120) || !(w >= 20 && w <= 300) || !(scr >= 0.2 && scr <= 20) || (o.sex !== 'M' && o.sex !== 'F')) return NaN;
        const v = (140 - age) * w / (72 * scr) * (o.sex === 'F' ? 0.85 : 1);
        return Math.max(0, Math.round(v * 10) / 10);
    }
    const api = { parseTable, checkTable, tableToRules, freqOptions, sameConc, MASS, OPAQUE, PUNITS, DOSE_UNITS, LIM, fam, num, has, fmt, ageMonths, checkPatient, validateRule, validStrength, ruleMatch, calcRule, calc, fieldsNeeded, canLink, crcl, freqN, FREQ_TXT, r2 };
    if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.DoseEngine = api;
})(typeof window !== 'undefined' ? window : this);

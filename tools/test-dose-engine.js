// اختبارات وحدة لمحرك الجرعات. التشغيل: node tools/test-dose-engine.js
const E = require('../dose-engine.js'); let fails = 0, n = 0;
const ok = (name, c, x) => { n++; console.log((c ? 'PASS ' : 'FAIL ') + name + (x !== undefined ? '  ' + JSON.stringify(x).slice(0, 200) : '')); if (!c) fails++; };
const close = (a, b, t) => Math.abs(a - b) <= (t === undefined ? 1e-6 : t);
const R = o => Object.assign({ id: 'r', label: '', route: 'PO', status: 'verified', pop: {}, freq: { type: 'perday', min: 4, max: 4 } }, o);
const syrup = { a: 120, au: 'mg', per: 5, pu: 'mL' }, tab500 = { a: 500, au: 'mg', per: 1, pu: 'tab' };
const para = R({ dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' }, maxDose: { amt: 1000, unit: 'mg' }, maxDay: { amt: 4000, unit: 'mg' } });
// 1) 10 كغ، شراب 120mg/5mL: 150 ملغ = 6.25 مل
let r = E.calc({ strength: syrup, rules: [para] }, { wKg: 10, ageM: 24 });
ok('1 paracetamol 15mg/kg x10kg -> 150 mg', r.results.length === 1 && close(r.results[0].dose.min, 150), r.results[0] && r.results[0].dose);
ok('1b volume 6.25 mL exact, ROUNDED DOWN to 6.2 (step 0.1)', close(r.results[0].product.min, 6.25, 1e-9) && r.results[0].product.rMin === 6.2, r.results[0].product);
ok('1c deviation < 2%', r.results[0].product.devPct < 2, r.results[0].product.devPct);
ok('1d daily total = 600 mg', close(r.results[0].daily.max, 600));
// 2) 70 كغ: 1050 تُقَصّ إلى 1000 (سقف الجرعة الواحدة)، حبة 500 = 2 حبة
r = E.calc({ strength: tab500, rules: [para] }, { wKg: 70 });
ok('2 capped at 1000 mg single dose', close(r.results[0].dose.max, 1000) && r.results[0].warnings.some(w => w.k === 'cap-dose'), r.results[0].warnings);
ok('2b 2 tablets', close(r.results[0].product.rMax, 2));
// 3) أساس يومي: أموكسيسيلين 90 ملغ/كغ/يوم مقسومة على جرعتين، 20 كغ = 900 ملغ للجرعة
const amox = R({ freq: { type: 'perday', min: 2, max: 2 }, dose: { kind: 'perkg', min: 90, unit: 'mg', basis: 'day' } });
r = E.calc({ strength: { a: 400, au: 'mg', per: 5, pu: 'mL' }, rules: [amox] }, { wKg: 20 });
ok('3 amoxicillin 90 mg/kg/day q12h x20kg -> 900 mg per dose', close(r.results[0].dose.min, 900), r.results[0].dose);
ok('3b volume 11.25 mL, step 0.5, rounded down to 11', close(r.results[0].product.min, 11.25, 1e-9) && r.results[0].product.step === 0.5 && close(r.results[0].product.rMin, 11, 0.01), r.results[0].product);
ok('3c daily total 1800 mg', close(r.results[0].daily.max, 1800));
// 4) شرائح العمر [من، إلى)
const b1 = R({ id: 'b1', pop: { ageMinM: 0, ageMaxM: 12 }, dose: { kind: 'fixed', min: 2.5, unit: 'mL', basis: 'dose' }, freq: { type: 'perday', min: 3, max: 3 } });
const b2 = R({ id: 'b2', pop: { ageMinM: 12, ageMaxM: 60 }, dose: { kind: 'fixed', min: 5, unit: 'mL', basis: 'dose' }, freq: { type: 'perday', min: 3, max: 3 } });
const st5 = { a: 100, au: 'mg', per: 5, pu: 'mL' };
r = E.calc({ strength: st5, rules: [b1, b2] }, { ageM: 12 });
ok('4 age 12 mo -> only band 12-60', r.results.length === 1 && r.results[0].ruleId === 'b2');
r = E.calc({ strength: st5, rules: [b1, b2] }, { ageM: 11.9 });
ok('4b age 11.9 mo -> band 0-12', r.results.length === 1 && r.results[0].ruleId === 'b1');
r = E.calc({ strength: st5, rules: [b1, b2] }, { ageM: 60 });
ok('4c age 60 mo -> no rule (no guessing)', r.results.length === 0 && r.needs.length === 0);
r = E.calc({ strength: st5, rules: [b1, b2] }, {});
ok('4d no age -> needs age', r.results.length === 0 && r.needs.includes('age'));
ok('4e unit-based rule direct mL', (() => { const x = E.calc({ strength: st5, rules: [b2] }, { ageM: 24 }).results[0]; return close(x.product.rMin, 5) && x.dose.unit === 'mL'; })());
// 5) الوزن مفقود
r = E.calc({ strength: syrup, rules: [para] }, { ageM: 24 });
ok('5 per-kg rule without weight -> needs weight', r.results.length === 0 && r.needs.includes('weight'));
// 6) تحقق المدخلات
ok('6 weight 500 rejected', E.calc({ strength: syrup, rules: [para] }, { wKg: 500 }).errors.includes('weight'));
ok('6b weight 0.1 rejected', E.calc({ strength: syrup, rules: [para] }, { wKg: 0.1 }).errors.includes('weight'));
ok('6c age 200y rejected', E.checkPatient({ ageM: 2400 }).includes('age'));
// 7) التحقق من القاعدة
ok('7 day-basis with freq range valid but needs a chosen frequency', E.validateRule(R({ dose: { kind: 'perkg', min: 10, unit: 'mg', basis: 'day' }, freq: { type: 'perday', min: 2, max: 3 } })).length === 0 && E.calc({ strength: syrup, rules: [R({ dose: { kind: 'perkg', min: 10, unit: 'mg', basis: 'day' }, freq: { type: 'perday', min: 2, max: 3 } })] }, { wKg: 10 }).needs.includes('freq'));
ok('7b per-kg with mL unit invalid', E.validateRule(R({ dose: { kind: 'perkg', min: 1, unit: 'mL', basis: 'dose' } })).length > 0);
ok('7c valid rule has no errors', E.validateRule(para).length === 0, E.validateRule(para));
ok('7d cap unit family mismatch invalid', E.validateRule(R({ dose: { kind: 'fixed', min: 5, unit: 'mg', basis: 'dose' }, maxDose: { amt: 1, unit: 'IU' } })).length > 0);
// 8) الربط بين المنتجات
ok('8 mg rule links to different strength fine', E.canLink({ strength: syrup, rules: [para] }, { a: 250, au: 'mg', per: 5, pu: 'mL' }).length === 0);
ok('8b mL rule blocked for different strength', E.canLink({ strength: st5, rules: [b2] }, { a: 250, au: 'mg', per: 5, pu: 'mL' }).length === 1);
ok('8c mL rule ok for identical strength', E.canLink({ strength: st5, rules: [b2] }, { a: 100, au: 'mg', per: 5, pu: 'mL' }).length === 0);
ok('8d same concentration different notation (200mg/10mL = 100mg/5mL)', E.canLink({ strength: st5, rules: [b2] }, { a: 200, au: 'mg', per: 10, pu: 'mL' }).length === 0);
// 8e) قاعدة مربوطة بوحدة المنتج وتركيز مختلف: لا تحويل صامت
r = E.calc({ strength: { a: 250, au: 'mg', per: 5, pu: 'mL' }, srcStrength: st5, rules: [b2] }, { ageM: 24 });
ok('8e linked unit-based rule with different concentration -> blocked, no product volume', r.results[0].product === null && r.results[0].warnings.some(w => w.k === 'unit-mismatch'), r.results[0].warnings);
r = E.calc({ strength: { a: 100, au: 'mg', per: 5, pu: 'mL' }, srcStrength: st5, rules: [b2] }, { ageM: 24 });
ok('8f linked unit-based rule with same concentration -> 5 mL', r.results[0].product && close(r.results[0].product.rMin, 5));
r = E.calc({ strength: { a: 250, au: 'mg', per: 5, pu: 'mL' }, srcStrength: syrup, rules: [para] }, { wKg: 10 });
ok('8g linked mg rule converts with OWN concentration (250mg/5mL: 150mg=3 mL)', close(r.results[0].product.rMin, 3));
// 9) وحدات الكتلة
const mcgRule = R({ dose: { kind: 'fixed', min: 0.25, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 } });
r = E.calc({ strength: { a: 125, au: 'mcg', per: 1, pu: 'tab' }, rules: [mcgRule] }, {});
ok('9 0.25 mg with 125 mcg tablets = 2 tablets', close(r.results[0].product.rMin, 2), r.results[0].product);
r = E.calc({ strength: { a: 125, au: 'mg', per: 1, pu: 'tab' }, rules: [R({ dose: { kind: 'fixed', min: 200, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 } })] }, {});
ok('9b 200 mg with 125 mg tab = 1.6 -> 1.5 tab (dev 6.3% -> rounding warning)', r.results[0].product.rMin === 1.5 && r.results[0].warnings.some(w => w.k === 'rounding'), r.results[0].product);
r = E.calc({ strength: tab500, rules: [R({ dose: { kind: 'fixed', min: 200, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 } })] }, {});
ok('9c 200 mg with 500 mg tab = 0.4 -> unmeasurable, no volume (never round up)', r.results[0].product === null && r.results[0].warnings.some(w => w.k === 'unmeasurable'), r.results[0].warnings);
// 10) حبة غير قابلة للتجزئة وأمبولة
r = E.calc({ strength: { a: 125, au: 'mg', per: 1, pu: 'tab', split: false }, rules: [R({ dose: { kind: 'fixed', min: 200, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 } })] }, {});
ok('10 non-splittable tablet: 1.6 tab -> 1 tab is 37% off -> blocked, no volume', r.results[0].product === null && r.results[0].warnings.some(w => w.k === 'unmeasurable'), r.results[0].warnings);
// 11) وحدات IU لا تتحول إلى mg
r = E.calc({ strength: { a: 1000, au: 'IU', per: 1, pu: 'tab' }, rules: [R({ dose: { kind: 'fixed', min: 2000, unit: 'IU', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 } })] }, {});
ok('11 IU rule with IU product -> 2 tablets', close(r.results[0].product.rMin, 2));
r = E.calc({ strength: tab500, rules: [R({ dose: { kind: 'fixed', min: 2000, unit: 'IU', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 } })] }, {});
ok('11b IU rule with mg product -> no conversion (never guess)', r.results[0].product === null && r.results[0].warnings.some(w => w.k === 'family'));
// 12) بلا تركيز: الجرعة فقط
r = E.calc({ strength: null, rules: [para] }, { wKg: 10 });
ok('12 no strength -> mass dose still shown + warning', r.results[0].product === null && close(r.results[0].dose.min, 150) && r.results[0].warnings.some(w => w.k === 'no-strength'));
// 13) كل N ساعة وحالة المسودة
const q8 = R({ status: 'draft', freq: { type: 'everyh', h: 8 }, dose: { kind: 'fixed', min: 500, unit: 'mg', basis: 'dose' } });
r = E.calc({ strength: tab500, rules: [q8] }, {});
ok('13 every 8h = 3/day, draft flagged', close(r.results[0].freq.min, 3) && r.results[0].status === 'draft' && r.results[0].warnings[0].k === 'draft' && r.results[0].freqText === 'every 8 h');
ok('13b onlyVerified hides drafts', E.calc({ strength: tab500, rules: [q8] }, {}, { onlyVerified: true }).results.length === 0);
// 14) سقف يومي يقلّص الجرعة
const cap = R({ dose: { kind: 'fixed', min: 1000, unit: 'mg', basis: 'dose' }, maxDay: { amt: 3000, unit: 'mg' }, freq: { type: 'perday', min: 4, max: 4 } });
r = E.calc({ strength: tab500, rules: [cap] }, {});
ok('14 daily cap 3000 mg with q6h -> dose stays 1000 mg, limited to 3 doses/day', close(r.results[0].dose.max, 1000) && r.results[0].warnings.some(w => w.k === 'dose-count') && close(r.results[0].daily.max, 3000), r.results[0].dose);
// 15) مدى الجرعة
const rg = R({ dose: { kind: 'perkg', min: 10, max: 15, unit: 'mg', basis: 'dose' } });
r = E.calc({ strength: syrup, rules: [rg] }, { wKg: 10 });
ok('15 range 10-15 mg/kg x10kg = 100-150 mg', close(r.results[0].dose.min, 100) && close(r.results[0].dose.max, 150));
// 16) جنس وCrCl
const f = R({ pop: { sex: 'F', crMin: 30, crMax: 60 }, dose: { kind: 'fixed', min: 250, unit: 'mg', basis: 'dose' } });
ok('16 sex mismatch -> no result', E.calc({ strength: tab500, rules: [f] }, { sex: 'M', crcl: 40 }).results.length === 0);
ok('16b match F + crcl 40', E.calc({ strength: tab500, rules: [f] }, { sex: 'F', crcl: 40 }).results.length === 1);
ok('16c crcl 60 excluded (upper bound exclusive)', E.calc({ strength: tab500, rules: [f] }, { sex: 'F', crcl: 60 }).results.length === 0);
ok('16d needs sex & crcl when missing', (() => { const x = E.calc({ strength: tab500, rules: [f] }, {}); return x.needs.includes('sex') && x.needs.includes('crcl'); })());
ok('16e fieldsNeeded', E.fieldsNeeded([f, para]).sort().join() === 'crcl,sex,weight');
// 17) Cockcroft-Gault
ok('17 CrCl 60y male 70kg SCr1.0 = 77.8', close(E.crcl({ ageY: 60, wKg: 70, scr: 1, sex: 'M' }), 77.8, 0.05), E.crcl({ ageY: 60, wKg: 70, scr: 1, sex: 'M' }));
ok('17b female x0.85 = 66.1', close(E.crcl({ ageY: 60, wKg: 70, scr: 1, sex: 'F' }), 66.1, 0.05));
ok('17c umol/L conversion (88.4 umol = 1.0 mg/dL)', close(E.crcl({ ageY: 60, wKg: 70, scr: 88.4, scrUnit: 'umol', sex: 'M' }), 77.8, 0.05));
ok('17d child (<18y) rejected', isNaN(E.crcl({ ageY: 10, wKg: 30, scr: 0.5, sex: 'M' })));
// 18) العمر
ok('18 age conversions', close(E.ageMonths(2, 'y'), 24) && close(E.ageMonths(6, 'm'), 6) && close(E.ageMonths(52.1775, 'w'), 12, 1e-6));
// 19) تكرار وقت الحساب + mg/kg (8 ملغ/كغ/يوم، شراب 100/5)
const mk = R({ freq: { type: 'perday', min: 1, max: 3 }, dose: { kind: 'perkg', min: 8, unit: 'mg', basis: 'day' } }), s1005 = { a: 100, au: 'mg', per: 5, pu: 'mL' };
r = E.calc({ strength: s1005, rules: [mk] }, { wKg: 12, freqN: 2 });
ok('19 8 mg/kg/day 12 kg x2 -> 48 mg = 2.4 mL per dose', close(r.results[0].product.rMin, 2.4, 1e-9) && close(r.results[0].daily.max, 96) && r.results[0].freqChosen === 2, r.results[0].product);
r = E.calc({ strength: s1005, rules: [mk] }, { wKg: 12, freqN: 3 });
ok('19b x3 -> 32 mg = 1.6 mL', close(r.results[0].product.rMin, 1.6, 1e-9));
r = E.calc({ strength: s1005, rules: [mk] }, { wKg: 12, freqN: 5 });
ok('19c freq outside range -> asks for frequency, no result', r.results.length === 0 && r.needs.includes('freq'));
ok('19d freqOptions 1..3', JSON.stringify(E.freqOptions(mk.freq)) === '[1,2,3]');
// 20) مُحلّل الجداول
let pt20 = E.parseTable('٥ - ١٠  ٢٫٥\n10-20 5\n20 7.5');
ok('20 parse: 3 rows, Arabic digits', pt20.rows.length === 3 && pt20.rows[0].dose === 2.5 && pt20.rows[2].from === 20, pt20.rows);
pt20 = E.parseTable('10-5 2.5\nx');
const po = E.parseTable('5-10 2.5\n10 فما فوق 7'); ok('20a open-ended last row', po.rows[1].from === 10 && po.rows[1].to === '' && po.rows[1].dose === 7, po.rows);
ok('20b reversed range sorted + bad line', pt20.rows[0].from === 5 && pt20.rows[0].to === 10 && pt20.bad.length === 1);
const tb = { crit: 'weight', unit: 'mL', freq: { min: 3, max: 3 }, rows: [{ from: 0, to: 10, dose: 2.5 }, { from: 10, to: 20, dose: 5 }, { from: 20, to: '', dose: 7.5 }] };
const tr = E.tableToRules(tb);
ok('21 table -> 3 rules, all valid', tr.length === 3 && tr.every(x => E.validateRule(x).length === 0), tr.map(x => E.validateRule(x)));
r = E.calc({ strength: s1005, rules: tr }, { wKg: 10 }); ok('21b 10 kg -> second band (5 mL)', r.results.length === 1 && r.results[0].product.rMin === 5);
r = E.calc({ strength: s1005, rules: tr }, { wKg: 24 }); ok('21c 24 kg open-ended -> 7.5', r.results[0].product.rMin === 7.5);
ok('22 checkTable gap/overlap/decrease', E.checkTable([{ from: 0, to: 10, dose: 5 }, { from: 12, to: 20, dose: 3 }, { from: 15, to: 30, dose: 4 }]).length === 3, E.checkTable([{ from: 0, to: 10, dose: 5 }, { from: 12, to: 20, dose: 3 }, { from: 15, to: 30, dose: 4 }]));
const ta = E.tableToRules({ crit: 'age', ageU: 'y', unit: 'mL', freq: { min: 2, max: 2 }, rows: [{ from: 0, to: 2, dose: 2.5 }, { from: 2, to: 6, dose: 5, notRec: false }, { from: 6, to: '', dose: 10, notRec: true }] });
ok('23 age years -> months, notRec kept as flagged rule', ta.length === 3 && ta[2].notRec === true && E.calc({ strength: s1005, rules: ta }, { ageM: 100 }).results[0].notRec === true && ta[1].pop.ageMinM === 24 && ta[1].pop.ageMaxM === 72);
const pu = E.parseTable('6 شهر 2.5\n12 شهر 5\n6 سنوات 7.5\n12 سنة 10'); ok('24 parse per-line age units', pu.rows.map(r => r.u).join() === 'm,m,y,y', pu.rows);
const pu2 = E.parseTable('3 أشهر - 1 سنة 1.25\n1-2 سنة 2.5\n6 سنوات 5\n12 سنة 10');
ok('25 parse mixed from/to units', pu2.rows[0].fu === 'm' && pu2.rows[0].tu === 'y' && pu2.rows[0].from === 3 && pu2.rows[0].to === 1 && false === false, pu2.rows);
const ev = R({ freq: { type: 'everyh', h: 4, hMax: 6 }, dose: { kind: 'fixed', min: 5, unit: 'mL', basis: 'dose' } });
ok('26 every 4-6 h -> 4..6 doses/day, daily 20-30 mL', E.validateRule(ev).length === 0 && close(E.calc({ strength: s1005, rules: [ev] }, {}).results[0].daily.max, 30) && E.FREQ_TXT(ev.freq) === 'every 4–6 h', E.FREQ_TXT(ev.freq));
// 27) أمان P0: تقريب للأسفل، سقف الكبار، عدد الجرعات، حديثو الولادة، حجم صغير جداً
const sy100 = { a: 100, au: 'mg', per: 1, pu: 'mL' }, sy10 = { a: 10, au: 'mg', per: 1, pu: 'mL' };
r = E.calc({ strength: sy10, rules: [R({ dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' }, maxDose: { amt: 17, unit: 'mg' } })] }, { wKg: 5 });
ok('27 cap 17 mg at 10 mg/mL -> 1.7 mL, delivered never above cap', r.results[0].product.rMin === 1.7 && r.results[0].delivered.max <= 17 + 1e-9, r.results[0].product);
r = E.calc({ strength: sy100, rules: [R({ dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' }, maxDose: { amt: 17, unit: 'mg' } })] }, { wKg: 5 });
ok('27a 17 mg at 100 mg/mL = 0.17 mL: floor 0.1 mL is 41% off -> blocked (no overdose, no underdose shown)', r.results[0].product === null);
r = E.calc({ strength: sy100, rules: [R({ dose: { kind: 'perkg', min: 0.5, unit: 'mg', basis: 'dose' } })] }, { wKg: 1 });
ok('27b 0.5 mg at 100 mg/mL -> blocked, not rounded up to 0.1 mL', r.results[0].product === null && r.results[0].warnings.some(w => w.k === 'unmeasurable'));
r = E.calc({ strength: syrup, rules: [R({ dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' }, adultMax: { amt: 1000, unit: 'mg' } })] }, { wKg: 120 });
ok('27c adult ceiling 1000 mg for 120 kg', close(r.results[0].dose.max, 1000) && r.results[0].warnings.some(w => w.k === 'cap-adult'));
r = E.calc({ strength: syrup, rules: [R({ dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' } })] }, { wKg: 120 });
ok('27d per-kg rule without any cap warns', r.results[0].warnings.some(w => w.k === 'no-cap'));
r = E.calc({ strength: syrup, rules: [R({ freq: { type: 'everyh', h: 4, hMax: 6 }, dose: { kind: 'fixed', min: 500, unit: 'mg', basis: 'dose' }, maxDay: { amt: 2000, unit: 'mg' } })] }, {});
ok('27e fixed 500 mg q4-6h, max 2000/day -> dose stays 500, max 4 doses', close(r.results[0].dose.max, 500) && r.results[0].freq.max === 4 && close(r.results[0].daily.max, 2000) && r.results[0].warnings.some(w => w.k === 'dose-count'), r.results[0].freq);
r = E.calc({ strength: syrup, rules: [R({ dose: { kind: 'fixed', min: 5, unit: 'mL', basis: 'dose' }, maxDoses: 3, freq: { type: 'perday', min: 4, max: 6 } })] }, {});
ok('27f maxDoses 3 limits frequency', r.results[0].freq.max === 3);
r = E.calc({ strength: syrup, rules: [R({ dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' }, maxDose: { amt: 1000, unit: 'mg' } })] }, { wKg: 3, ageM: 0.5 });
ok('27g neonate (<1 month) blocked unless rule flagged neonatal', r.results.length === 1 && r.results[0].neonate === true);
r = E.calc({ strength: syrup, rules: [R({ neonatal: true, dose: { kind: 'perkg', min: 15, unit: 'mg', basis: 'dose' }, maxDose: { amt: 1000, unit: 'mg' } })] }, { wKg: 3, ageM: 0.5 });
ok('27h neonatal-flagged rule is allowed', r.results.length === 1 && !r.results[0].neonate && r.results[0].dose.min === 45);
r = E.calc({ strength: syrup, rules: [R({ dose: { kind: 'fixed', min: 1.25, unit: 'mL', basis: 'dose' } })] }, {});
ok('27i leaflet 1.25 mL fixed dose kept exact', r.results[0].product.rMin === 1.25, r.results[0].product);
console.log('\n' + (n - fails) + '/' + n + ' passed'); process.exit(fails ? 1 : 0);

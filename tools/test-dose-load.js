// حاسبة الجرعات: جرعة التحميل لليوم الأول، المدة الاختيارية، الحد الأقصى بالمل، وعرض كل التكرارات (أمثلة من نشرات حقيقية)
const E = require('../dose-engine.js'); let fail = 0;
const ok = (n, c, x) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { fail++; if (x !== undefined) console.log('  ', JSON.stringify(x)); } };
const calc = (item, w, o, extra) => E.calc(item, Object.assign({ wKg: w }, extra || {}), Object.assign({ allFreq: true }, o || {}));
const near = (a, b) => Math.abs(a - b) < 1e-6;
// 1) أزيثروميسين 200/5: تحميل 10 ملغ/كغ، صيانة 5 ملغ/كغ مرة يومياً، 5 أيام
const azi = { strength: { a: 200, au: 'mg', per: 5, pu: 'mL' }, rules: [{ id: 'a', status: 'verified', route: 'PO', pop: {}, dose: { kind: 'perkg', min: 5, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 }, maxDay: { amt: 500, unit: 'mg' }, days: 5, load: { dose: { min: 10, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 1, max: 1 }, maxDose: { amt: 500, unit: 'mg' } } }] };
let r = calc(azi, 15).results[0];
ok('valid rule with load and days', E.validateRule(azi.rules[0]).length === 0);
ok('day 1: 150 mg = 3.75 mL, shown 3.7 mL (rounded down to 0.1)', r.load && near(r.load.product.min, 3.75) && near(r.load.product.rMin, 3.7), r.load && r.load.product);
ok('maintenance: 75 mg = 1.875 mL, shown 1.8 mL', near(r.product.min, 1.875) && near(r.product.rMin, 1.8));
ok('course of 5 days = 3.7 + 4 x 1.8 = 10.9 mL', r.course && r.course.days === 5 && near(r.course.min, 10.9) && near(r.course.max, 10.9), r.course);
ok('max per day in mL: 500 mg = 12.5 mL', r.maxDayQty && r.maxDayQty.unit === 'mL' && near(r.maxDayQty.v, 12.5), r.maxDayQty);
ok('loading draft warning is not duplicated', !r.load.warnings.some(w => w.k === 'draft'));
// 2) سقف جرعة التحميل: وزن 60 كغ يعطي 600 ملغ فيُقيَّد بـ500
r = calc(azi, 60).results[0];
ok('loading dose capped at 500 mg = 12.5 mL with a warning', near(r.load.product.rMax, 12.5) && r.load.warnings.some(w => w.k === 'cap-dose'), r.load.product);
// 3) بدون مدة: لا مجموع؛ بدون تحميل: لا كتلة تحميل
const noDays = JSON.parse(JSON.stringify(azi)); delete noDays.rules[0].days; delete noDays.rules[0].load;
r = calc(noDays, 15).results[0]; ok('no duration: no course, no loading block', !r.course && !r.load && !('days' in r));
// 4) باراسيتامول 120/5: 10–15 ملغ/كغ لكل جرعة، 3–4 مرات، أقصى 2000 ملغ يومياً
const par = { strength: { a: 120, au: 'mg', per: 5, pu: 'mL' }, rules: [{ id: 'p', status: 'verified', route: 'PO', pop: {}, dose: { kind: 'perkg', min: 10, max: 15, unit: 'mg', basis: 'dose' }, freq: { type: 'perday', min: 3, max: 4 }, maxDay: { amt: 2000, unit: 'mg' } }] };
r = calc(par, 12).results[0];
ok('12 kg: 120-180 mg per dose = 5-7.5 mL', near(r.product.rMin, 5) && near(r.product.rMax, 7.5), r.product);
ok('times a day 3-4, daily total 15-30 mL', r.freq.min === 3 && r.freq.max === 4 && near(r.product.rMin * r.freq.min, 15) && near(r.product.rMax * r.freq.max, 30));
ok('max per day 2000 mg = 83 mL (rounded down to 0.5)', r.maxDayQty && near(r.maxDayQty.v, 83), r.maxDayQty);
r = calc(par, 40).results[0];   // 40 كغ: 600 ملغ/جرعة x4 = 2400 > 2000 → تقليص
ok('daily max limits the number of doses (weight 40 kg)', r.warnings.some(w => w.k === 'dose-count' || w.k === 'cap-day'), r.warnings);
// 5) «لكل يوم»: 8 ملغ/كغ/يوم، 12 كغ، 100/5، كل التكرارات 1-3 بلا اختيار
const day = { strength: { a: 100, au: 'mg', per: 5, pu: 'mL' }, rules: [{ id: 'd', status: 'verified', route: 'PO', pop: {}, dose: { kind: 'perkg', min: 8, unit: 'mg', basis: 'day' }, freq: { type: 'perday', min: 1, max: 3 } }] };
let res = calc(day, 12); r = res.results[0];
ok('per-day: all frequencies shown, no need to pick', !res.needs.includes('freq') && r.byFreq && r.byFreq.length === 3);
ok('per-day: 1x = 4.8 mL, 2x = 2.4 mL, 3x = 1.6 mL per dose', near(r.byFreq[0].product.rMin, 4.8) && near(r.byFreq[1].product.rMin, 2.4) && near(r.byFreq[2].product.rMin, 1.6), r.byFreq.map(x => x.product));
res = E.calc(day, { wKg: 12 }, {}); ok('old behaviour without allFreq: asks for the frequency', res.needs.includes('freq') && !res.results.length);
res = calc(day, 12, {}, { freqN: 2 }); ok('choosing a frequency narrows to one row', !res.results[0].byFreq && near(res.results[0].product.rMin, 2.4));
// 6) تحميل «لكل يوم» بتكرارين
const l2 = JSON.parse(JSON.stringify(azi)); l2.rules[0].load = { dose: { min: 10, unit: 'mg', basis: 'day' }, freq: { type: 'perday', min: 1, max: 2 } };
r = calc(l2, 15).results[0]; ok('loading per day with 1-2 frequencies shows both rows', r.load.byFreq && r.load.byFreq.length === 2, r.load);
// 7) صحة المدخلات
const bad = (f) => { const x = JSON.parse(JSON.stringify(azi.rules[0])); f(x); return E.validateRule(x); };
ok('invalid: loading dose zero', bad(x => { x.load.dose.min = 0; }).length > 0); ok('invalid: loading max below min', bad(x => { x.load.dose.max = 5; }).length > 0);
ok('invalid: days 0, 5.5, 400', bad(x => { x.days = 0; }).length > 0 && bad(x => { x.days = 5.5; }).length > 0 && bad(x => { x.days = 400; }).length > 0);
ok('valid: days empty string is ignored', bad(x => { x.days = ''; }).length === 0);
// 8) بلا تركيز: لا حجم ولا مجموع، والجرعة بالملغ تظهر
const ns = JSON.parse(JSON.stringify(azi)); ns.strength = null; r = calc(ns, 15).results[0];
ok('no strength: mg shown, no mL, no course', !r.product && !r.course && r.dose.min === 75 && r.load.dose.min === 150);
// 9) بروفين 100/5 (عمر فقط): الجداول القائمة لا تتأثر، والحد بالمل للجرعة
const bru = { strength: { a: 100, au: 'mg', per: 5, pu: 'mL' }, rules: [{ id: 'b', status: 'verified', route: 'PO', pop: { ageMinM: 12, ageMaxM: 36 }, dose: { kind: 'fixed', min: 2.5, unit: 'mL', basis: 'dose' }, freq: { type: 'perday', min: 3, max: 4 }, maxDay: { amt: 10, unit: 'mL' } }] };
r = E.calc(bru, { ageM: 18 }, { allFreq: true }).results[0]; ok('Brufen 1-2 y: 2.5 mL x 3-4', near(r.product.rMin, 2.5) && r.freq.min === 3 && r.freq.max === 4, r.product);
console.log(fail ? 'FAILED ' + fail : 'dose load: all passed'); process.exit(fail ? 1 : 0);

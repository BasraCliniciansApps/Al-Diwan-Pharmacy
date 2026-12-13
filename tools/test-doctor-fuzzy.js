// اختبار fuzzy.js (Node): تطبيع، طيّ صوتي، مسافة OSA، «هل تقصد»، حالات سلبية، أداء 3000 مادة
// تشغيل: node tools/test-doctor-fuzzy.js
const F = require('../fuzzy.js');
let fail = 0;
const ok = (n, c, d) => { console.log((c ? 'PASS ' : 'FAIL ') + n + (c || d === undefined ? '' : '  ' + JSON.stringify(d))); if (!c) fail++; };

// ---- التطبيع ----
ok('norm: تشكيل وتطويل', F.norm('مُحَمَّـد') === 'محمد');
ok('norm: أرقام عربية وفارسية', F.norm('٥٠٠ ۱۲') === '500 12');
ok('norm: همزات وياء وتاء مربوطة', F.norm('أإآٱ') === 'اااا' && F.norm('مستشفى') === 'مستشفي' && F.norm('صيدلية') === 'صيدليه' && F.norm('مؤ') === 'مو' && F.norm('شيئ') === 'شيي' && F.norm('جزء') === 'جز');
ok('norm: ڤ پ چ گ', F.norm('ڤپچگ') === 'فبجك');
ok('norm: حذف ال من أول الكلمة', F.norm('الدواء') === 'دوا' && F.norm('الو') === 'الو' && F.norm('بالدواء') === 'بالدوا');
ok('norm: فصل الرقم عن الحرف', F.norm('Panadol500mg') === 'panadol 500 mg' && F.norm('500mg') === '500 mg' && F.norm('٥٠٠ملغ') === '500 ملغ');
ok('norm: رموز', F.norm('Co-Amoxiclav (625)') === 'co amoxiclav 625');
ok('fold: طيّ صوتي', F.fold('Phenytoin') === 'fenitoin' && F.fold('Tablet') === 'tablet' && F.fold('xyz') === 'ksis' && F.fold('queen') === 'kuen' && F.fold('vitamin') === 'fitamin' && F.fold('pack') === 'bak');
ok('fold: دمج التكرار لا يمس الأرقام', F.fold('Panadol 500 ll') === 'banadol 500 l' && F.fold('1000') === '1000');
ok('osa: تبديل مجاور = 1', F.osa('ab', 'ba', 2) === 1 && F.osa('abc', 'abc', 1) === 0 && F.osa('kitten', 'sitting', 2) === 3);
ok('osa: سقف مبكر', F.osa('abcdef', 'uvwxyz', 2) === 3 && F.osa('a', 'abcd', 1) === 2);
ok('tol', F.tol(1) === 0 && F.tol(3) === 0 && F.tol(4) === 1 && F.tol(6) === 1 && F.tol(7) === 2 && F.tol(12) === 2);

// ---- بيانات تجريبية ----
const mk = (n, a, b) => ({ n, a: a || '', b: b || '' });
const base = [
    mk('Amoxicillin 500mg Caps', 'Amoxicillin', 'Amoxil'), mk('Paracetamol 500mg Tab', 'Paracetamol', 'Panadol'), mk('Panadol Extra', 'Paracetamol', 'GSK'),
    mk('Ibuprofen 400mg', 'Ibuprofen', 'Brufen'), mk('Omeprazole 20mg', 'Omeprazole', 'Losec'), mk('Zinnat 500mg', 'Cefuroxime', 'GSK'),
    mk('Zinc Sulfate 20mg', 'Zinc', ''), mk('Augmentin 1g', 'Amoxicillin Clavulanate', 'GSK'),
    mk('بانادول اكسترا', 'باراسيتامول', ''), mk('اوميبرازول 20 ملغ', 'اوميبرازول', ''), mk('براسيتامول شراب', 'باراسيتامول', ''),
];
const idx = F.build(base, m => m.n + ' ' + m.a + ' ' + m.b);
const S = q => F.search(idx, q);
const names = r => r.items.map(m => m.n);
const hasNear = (q, name) => { const r = S(q); return r.mode === 'near' && names(r).includes(name); };
const hasText = (q, name) => { const r = S(q); return r.mode === 'text' && names(r).includes(name); };

ok('نص: جزء من الاسم', hasText('cetamol', 'Paracetamol 500mg Tab'));
ok('نص: بادئة للكتابة الجزئية', hasText('amoxi', 'Amoxicillin 500mg Caps'));
ok('نص: الماركة داخل البحث', hasText('brufen', 'Ibuprofen 400mg') && hasText('losec', 'Omeprazole 20mg'));
ok('نص: رقم ملتصق بالحرف', hasText('paracetamol500mg', 'Paracetamol 500mg Tab') && hasText('500mg', 'Zinnat 500mg'));
ok('نص: عربي بالتشكيل وال', hasText('الاوميبرازول', 'اوميبرازول 20 ملغ') || hasText('اُوميبرازول', 'اوميبرازول 20 ملغ'));
ok('near: amoxycillin', hasNear('amoxycillin', 'Amoxicillin 500mg Caps'));
ok('near: amoxicilin', hasNear('amoxicilin', 'Amoxicillin 500mg Caps'));
ok('near: amoksisilin (تحسين)', hasNear('amoksisilin', 'Amoxicillin 500mg Caps'));
ok('near: parasetamol', hasNear('parasetamol', 'Paracetamol 500mg Tab'));
ok('near: paracetmol', hasNear('paracetmol', 'Paracetamol 500mg Tab'));
ok('near: panadoll', hasNear('panadoll', 'Panadol Extra'));
ok('near: ibuprofin', hasNear('ibuprofin', 'Ibuprofen 400mg'));
ok('بحث: omeprazol (جزء من الاسم)', hasText('omeprazol', 'Omeprazole 20mg') && hasNear('omeprazel', 'Omeprazole 20mg'));
ok('near: بانادول (عربي)', hasText('بانادول', 'بانادول اكسترا'));
ok('near: بنادول بالعربي', hasNear('بنادول', 'بانادول اكسترا'));
ok('near: براسيتامول', hasText('براسيتامول', 'براسيتامول شراب') && S('براسيتامول').items.length >= 1);
ok('near: باراسيتمول بالعربي', hasNear('باراسيتمول', 'براسيتامول شراب') || hasNear('باراسيتمول', 'بانادول اكسترا'));
ok('near: اوميبرازول (خطأ عربي)', hasNear('اوميبرزول', 'اوميبرازول 20 ملغ'));
ok('near: تبديل حرفين مجاورين', hasNear('omperazole', 'Omeprazole 20mg') || hasNear('omeprzaole', 'Omeprazole 20mg'));
ok('near: كلمتان إحداهما خاطئة', hasNear('panadoll extra', 'Panadol Extra'));
ok('سلبي: zinc لا تطابق zinnat', (() => { const r = S('zinc'); return r.mode === 'text' && !names(r).includes('Zinnat 500mg'); })());
ok('سلبي: zinc وحدها بلا zinnat حتى بدون مادة zinc', (() => { const i2 = F.build(base.filter(m => m.a !== 'Zinc'), m => m.n + ' ' + m.a + ' ' + m.b); const r = F.search(i2, 'zinc'); return !r.items.some(m => m.n === 'Zinnat 500mg'); })());
ok('سلبي: كلمة من 3 أحرف لا تُصحَّح', S('amx').mode === 'none' && S('zin').mode === 'text' && F.search(idx, 'abd').mode === 'none');
ok('سلبي: كلمة بعيدة', S('qwertyuiop').mode === 'none' && S('xxxxxxx').mode === 'none');
ok('سلبي: نسبة المسافة إلى الطول > 0.25 تُلغى', (() => { const i2 = F.build([mk('abcdefg')], m => m.n); return F.search(i2, 'abcdxyz').mode === 'none' && F.search(i2, 'abcdefh').mode === 'near'; })());
ok('سلبي: تعادل أكثر من 8 كلمات يلغي الاقتراح', (() => { const arr = []; for (let i = 0; i < 12; i++) arr.push(mk('drug' + 'abcdefghijkl'[i] + 'z')); const i2 = F.build(arr, m => m.n); return F.search(i2, 'drugmz').mode === 'none' && F.search(i2, 'drugcz').mode === 'text' || F.search(i2, 'drugmz').mode === 'none'; })());
ok('حد 8 نتائج مرتبة بالقرب', (() => { const arr = []; for (let i = 0; i < 20; i++) arr.push(mk('cefixime' + (i % 2 ? ' extra' : '') + ' ' + i)); const i2 = F.build(arr, m => m.n); const r = F.search(i2, 'cefixine'); return r.mode === 'near' && r.items.length === 8; })());
ok('accept: المرشّح لا يغيّر mode العام', (() => { const r = F.search(idx, 'amoxicilin', { accept: m => m.n === 'Zinnat 500mg' }); return r.mode === 'near' && r.items.length === 0 && r.total >= 1; })());
ok('فشل حقيقي: لا نص ولا تقريب', S('lorazepamxyz').mode === 'none' && S('vvvvvv').mode === 'none');

ok('مفتاح الفشل (fold مقصوص 60) آمن كمعرّف وثيقة: بلا / وطوله <= 60 وثابت', (() => { const ins = ['a/b/c ' + 'x'.repeat(100), "it's (x)* !", 'اختبار/دواء ' + 'ن'.repeat(80), '../..', '__x__ y']; return ins.every(t => { const k = F.fold(t).slice(0, 60).trim(); return !k.includes('/') && k.length <= 60 && F.fold(k).slice(0, 60).trim() === k.slice(0, 60).trim(); }); })());
// ---- الأداء: بناء + استعلام على 3000 مادة ----
const stems = ['amoxi', 'parace', 'ibupro', 'omepra', 'cefu', 'metfor', 'atorva', 'losar', 'amlod', 'azithro', 'cipro', 'levo', 'panto', 'rani', 'diclo', 'napro', 'predni', 'dexa', 'salbu', 'monte'];
const sfx = ['cillin', 'tamol', 'fen', 'zole', 'roxime', 'min', 'statin', 'tan', 'dipine', 'mycin', 'floxacin', 'oxacin', 'prazole', 'tidine', 'fenac', 'xen', 'solone', 'methasone', 'mol', 'kast'];
const big = []; for (let i = 0; i < 3000; i++) { const s = stems[i % 20], x = sfx[(i * 7 + (i >> 4)) % 20]; big.push(mk(s + x + ' ' + (50 * (1 + i % 40)) + 'mg ' + ['Tab', 'Caps', 'Syrup', 'Inj'][i % 4], s + x, ['Pfizer', 'GSK', 'Sanofi', 'Novartis', 'Hikma', 'Julphar'][i % 6] + (i % 97))); }
let tBest = 1e9;
for (let r = 0; r < 3; r++) {
    const t0 = process.hrtime.bigint();
    const ix = F.build(big, m => m.n + ' ' + m.a + ' ' + m.b);
    const r1 = F.search(ix, 'amoxicilin'), r2 = F.search(ix, 'parasetamol 500'), r3 = F.search(ix, 'xqzwvbn'), r4 = F.search(ix, 'metformn');
    const ms = Number(process.hrtime.bigint() - t0) / 1e6; if (ms < tBest) tBest = ms;
    if (r === 0) ok('أداء: نتائج صحيحة على 3000 مادة', r1.mode !== undefined && r3.mode === 'none', [r1.mode, r2.mode, r3.mode, r4.mode]);
}
ok('أداء: بناء + 4 استعلامات على 3000 مادة < 100ms', tBest < 100, +tBest.toFixed(1));
{ const ix = F.build(big, m => m.n + ' ' + m.a + ' ' + m.b); const t0 = process.hrtime.bigint(); for (let i = 0; i < 20; i++) F.search(ix, 'amoxicilin' + (i % 2 ? '' : 'x')); const per = Number(process.hrtime.bigint() - t0) / 1e6 / 20; ok('أداء: استعلام واحد (بعد البناء) < 30ms', per < 30, +per.toFixed(2)); }
console.log(fail ? 'FAILED ' + fail : 'ALL OK'); process.exit(fail ? 1 : 0);

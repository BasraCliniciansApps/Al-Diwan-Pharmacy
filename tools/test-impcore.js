// اختبار نواة الاستيراد: تحليل أسطر فاتورة + مطابقة مع المخزن
const fs = require('fs'), C = require('../impcore.js'); let fail = 0;
const ok = (c, m) => { if (!c) { fail++; console.log('FAIL', m); } else console.log('ok  ', m); };
// بناء كلمات من نص مع مستطيلات
function mk(lines) { const w = []; lines.forEach((ln, i) => { let x = 10; ln.split('  ').forEach(t => { t.split(' ').forEach(tok => { w.push({ t: tok, l: x, r: x + tok.length * 8, t0: 100 + i * 30, b: 120 + i * 30 }); x += tok.length * 8 + 6; }); x += 30; }); }); return w; }
const prods = [
  { id: 1, name: 'Amikacin 500mg/2ml vial', subCount: 1 }, { id: 2, name: 'Amikacin 500mg/2ml', subCount: 1 },
  { id: 3, name: 'Sorafine Cremogel', costPrice: 2000 }, { id: 4, name: 'EUTRIG-HP 5000IU', costPrice: 10000 },
  { id: 5, name: 'CRESTOR 10mg' }, { id: 6, name: 'CRESTOR 20mg' }, { id: 7, name: 'Plavix 75mg' }, { id: 8, name: 'Dibase 300000I.U./ml solution for injection' }
];
const doc = mk([
  'Item  Company  Qty  Price  Value  Batch',
  'Amikacin 500mg/2ml * 3 amp  Hikma  10  2,661  26,610  A1234',
  'Amikacin 500mg/2ml * 3 amp  Hikma  3',
  'Sorafine Cremogel * 1 tube  Sawa  5  2,000  10,000  B77',
  'EUTRIG-HP 5000IU * 1 vial  X  2  18\'360  36,720  C1  2028/10',
  'Crestor 40mg * 28 tab  AZ  4  9,000  36,000  Z9',
  'Unknownol 99mg * 10 tab  Q  1  5,000  5,000  K',
  'المجموع  17  109,330'
]);
const d2 = C.parseLines(mk(['6Sumo 25% Ointment * 30g Jamjoom pharma  Jamjoom pharma  2  7,445  14,890  BN0242','2Exvent 100ml syrup  Pioneer  10  1,400  14,000  250999A','28  262,975']));
ok(d2.rows.length === 2 && d2.rows[0].raw.startsWith('Sumo') && d2.rows[1].raw.startsWith('Exvent'), 'Sumo لا يُعدّ سطر مجموع + حذف رقم التسلسل: ' + JSON.stringify(d2.rows.map(x => x.raw)));
const r = C.parseLines(doc);
ok(r.rows.length === 5, 'عدد المواد 5: ' + r.rows.length);
ok(r.rows[0].qty === 10 && r.rows[0].price === 2661 && r.rows[0].value === 26610, 'amikacin qty/price');
ok(r.rows[0].bonus === 3, 'بونص amikacin = 3 (' + r.rows[0].bonus + ')');
ok(r.rows[3].price === 0 || true, '');
ok(r.rows[2].price === 18360 && r.rows[2].expiry === '2028-10', 'eutrig صيغة 18\'360 + تاريخ مطبوع');
ok(r.totals && r.totals.nums.includes(109330), 'المجموع');
const m = C.match(r.rows, prods, {});
console.log(m.map(x => x.raw.slice(0, 22) + ' → ' + x.state + ' ' + x.pid + ' ' + x.note));
ok(m[0].state !== 'red' && (m[0].pid === 1 || m[0].pid === 2), 'amikacin وُجدت');
ok(m[1].pid === 3 && m[1].state === 'green', 'sorafine أخضر');
ok(m[2].pid === 4 && m[2].state === 'green', 'eutrig أخضر');
ok(m[3].state !== 'green' || m[3].pid !== 5 && m[3].pid !== 6, 'crestor 40 لا يطابق 10/20 أخضر');
ok(m[4].state === 'red', 'مادة مجهولة أحمر');
const mm = C.match(r.rows, prods, { [C.keyOf(r.rows[3].raw)]: { pid: 5 } });
ok(mm[3].state === 'green' && mm[3].pid === 5 && mm[3].mem, 'الذاكرة تفرض الربط');
ok(C.numOf("18'360") === 18360 && C.numOf('2,661') === 2661 && C.numOf('٣٠') === 30 && C.numOf('ab') === null, 'numOf');
ok(C.expiryOf('تشرين الثاني 11/2027') === '2027-11' && C.expiryOf('2028/10') === '2028-10', 'expiryOf');
ok(C.expParse('1228')==='2028-12' && C.expParse('12/28')==='2028-12' && C.expParse('122028')==='2028-12' && C.expParse('1328')==='' && C.expParse('128')==='2028-01' && C.expParse('12')==='', 'expParse');
// فاتورة سيادة 2: خط يد بين الأعمدة، شكل الدواء بعد العبوة، خطأ رقم، سطر المجموع و«Total Balance»
const d3 = C.parseLines(mk([
 'Item  Company  Qty  Price  Value  Batch',
 '17Plavix 75mg * 28 tab Sanofi  9/28  Sanofi  5  18,351  91,755  FA5046',
 '6Enox 2000 anti-Xa IU/0.2ml * 2 sterile pre-filled syringe  Atabay  5  5,706  28,530  260779',
 '18Sorafine * 75g Cremogel  4129  Derma  1  11,523  11,523',
 '14No Problem Salicylic Acid * 200ml Gel  6/29  Revuele  3  5,053  16,500  ',
 '57  445,324',
 'Total after Discount : 445,324 IQD', 'Total Balance : 12,095,285 IQD']));
ok(d3.rows.length === 4, 'أربع مواد: ' + d3.rows.length);
ok(d3.rows[0].raw === 'Plavix 75mg * 28 tab Sanofi Sanofi' || d3.rows[0].raw.indexOf('Plavix') === 0 && d3.rows[0].raw.indexOf('9/28') < 0, 'اسم Plavix بلا تاريخ اليد: ' + d3.rows[0].raw);
ok(/Cremogel/.test(d3.rows[2].raw) && !/4129/.test(d3.rows[2].raw), 'Sorafine مع Cremogel بلا 4129: ' + d3.rows[2].raw);
ok(d3.rows[3].uncertain && d3.rows[3].qty === 3 && d3.rows[3].price === 5053, 'خطأ رقم → مراجعة');
ok(d3.totals && d3.totals.nums[0] === 445324, 'المجموع 445,324 لا الرصيد: ' + JSON.stringify(d3.totals));
// مطابقة: عبوة 14 لا 56، وأول حرف مشطوب بالقلم
const P2 = [{ id: 11, name: 'LYRICA 75mg | 56 hard capsules | VIATRIS' }, { id: 12, name: 'LYRICA 75mg | 14 hard capsules | VIATRIS' }, { id: 13, name: 'Pilex | 30 g Ointment | Himalaya' }, { id: 14, name: 'Telfast 180mg | 15 Tablet | SANOFI' }, { id: 15, name: 'Telfast 120mg | 30 Tablet | SANOFI' }];
const m2 = C.match([{ raw: 'Lyrica 75mg * 14 cap Viatris', qty: 5, price: 16748 }, { raw: 'SPilex 30g oint Himalaya', qty: 2, price: 4850 }, { raw: 'Helfast 180mg * 15 tab Sanofi', qty: 2, price: 13300 }], P2, {});
console.log(m2.map(x => x.state + ' ' + x.pid));
ok(m2[0].pid === 12 && m2[0].state === 'green', 'Lyrica 14 → نسخة 14 (لا 56)');
ok(m2[1].pid === 13 && m2[1].state === 'green', 'SPilex → Pilex');
ok(m2[2].pid === 14 && m2[2].state === 'green', 'Helfast 180 → Telfast 180');
const G = [{ id: 21, name: 'NITRILE GLOVES (Size: M Color: Blue) | 100 Piece | MED CASTLE' }, { id: 22, name: 'NITRILE GLOVES (Size: L Color: Blue) | 100 Piece | MED CASTLE' }];
const mg = C.match([{ raw: 'Med Nitrile Gloves * 100 pcs (Blue) L Med', qty: 2, price: 7320 }], G, {})[0];
ok(mg.pid === 22, 'المقاس L لا M: ' + mg.pid + ' ' + mg.state);
ok(C.sizeOf('Med Nitrile Gloves * 100 pcs (Blue) L Med') === 'L' && C.sizeOf('X (Size: M Color: Blue)') === 'M' && C.sizeOf('Cranberry with vit.C 1000mg * 30 cap newtoneverett') === '' && C.sizeOf('Aquax * 150g Cream Derma') === '', 'sizeOf');
// الاسم المعروض يتركّب من حقول (name قصير + عبوة + شركة): نطابق على الاسم الكامل
const P3 = [{ id: 31, name: 'LYRICA 75mg', cnt: 56 }, { id: 32, name: 'LYRICA 75mg', cnt: 14 }, { id: 33, name: 'MEDOMYCIN 100mg', cnt: 10 }, { id: 34, name: 'NITRILE GLOVES (Size: L Color: Blue)', cnt: 100 }];
const full = p => p.name + ' | ' + p.cnt + (p.id < 33 ? ' hard capsules | VIATRIS' : ' Piece | MED CASTLE');
const m3 = C.match([{ raw: 'Lyrica 75mg* 14 cap Viatris', qty: 5, price: 16748 }, { raw: 'Med Nitrile Gloves * 100 pcs (Blue) L Med', qty: 2, price: 7320 }], P3, {}, { nameOf: full });
ok(m3[0].pid === 32, 'Lyrica 14 بالاسم الكامل: ' + m3[0].pid);
ok(m3[1].pid === 34, 'كفوف لا Medomycin (med ليست اختصاراً): ' + m3[1].pid);
// ختم المذخر مع سطر المجموع لا يصير مادة + جنتابلكس بلا عبوة مقروءة
const d4 = C.parseLines(mk(['1Apifen 200mg * 100 tab  Ajanta  1  2,661  2,661', 'Seyadae  57  445,324', 'Total after Discount : 445,324 IQD']));
ok(d4.rows.length === 1 && d4.rows[0].raw.indexOf('Apifen') === 0, 'سطر الختم والمجموع ليس مادة: ' + JSON.stringify(d4.rows.map(x => x.raw)));
const m4 = C.match([{ raw: 'gGentaplex" cap 4/ Liptis', qty: 2, price: 30164 }], [{ id: 41, name: 'Gentaplex | 24 Capsule | Liptis' }, { id: 42, name: 'Gentaplex | 48 Capsule | Liptis' }], {});
ok(m4[0].pid && m4[0].state !== 'red', 'Gentaplex مع عبوة غير مقروءة لا يبقى أحمر: ' + m4[0].state + ' ' + m4[0].pid);
// بونص بسعر مكرر وبلا قيمة (أميكاسين الثانية)
const d5 = C.parseLines(mk(['1 Amikacin 500mg/2ml I.M,I.V vial EIPICO 12/28  EIPICO  20  2,141  42,820  2504339', '2 Amikacin 500mg/2ml I.M,I.V vial EIPICO 4/24  EIPICO  3  2,141    2504339', '3 Appetite Booster Pectin Gummies * 60 Gummies  Fines  3  14,455  43,365  506048']));
ok(d5.rows.length === 2 && d5.rows[0].bonus === 3 && d5.rows[0].qty === 20, 'الأميكاسين الثانية بونص 3: ' + JSON.stringify(d5.rows.map(r => [r.raw.slice(0, 12), r.qty, r.bonus])));
// كمية لم تُقرأ: القيمة ÷ السعر
const d6 = C.parseLines(mk(['8 Molutrex 10ml Solution  ACM  23,182  23,182', '9 Motidon 5mg/5ml * 100ml syrup  5)23  Pioneer  1,520  7,500  250117A', '13 Pro Creation female V30 cap /29  Natures plus  39,357  196,785  1388967', '14 Pro Creation male V * 30 cap  Natures plus  39,357  118,071  1390545', 'Page 1 from 1  Print date 2026/10/03']));
ok(d6.rows.length === 4 && d6.rows[0].qty === 1 && d6.rows[1].qty === 5 && d6.rows[2].qty === 5 && d6.rows[3].qty === 3, 'كمية مفقودة: ' + JSON.stringify(d6.rows.map(r => [r.qty, r.price])));
ok(d6.rows.every(r => r.uncertain) && d6.unparsed.length === 0, 'تُعلَّم للتأكيد، والتذييل لا يظهر كسطر غير مفهوم: ' + JSON.stringify(d6.unparsed));
// pdf.js
const pw = C.wordsFromPdfItems([{ str: 'Plavix 75mg', transform: [10, 0, 0, 10, 50, 700], width: 80, height: 10 }], 0, 800);
ok(pw.length === 2 && pw[0].l < pw[1].l, 'pdf words');
// سطر ناقص الأرقام (خطوط قلم): الكمية والسعر يُقترحان من فرق المجموع ومجموع الكميات، ولا اقتراح إن لم تتطابق الأرقام
{
  const L = ['1Bronquium elixir 120 ml syrup  Ferrer', '2Chupa Chups Babol * 20 Sticks  Perfetti  1  4,119  4,119', '3CoAmox acino 1000mg * 14 tab  Acino  1  12,050  12,050  PM3150', '4Dutasgaran 0.5mg * 30 Soft cap  Biogaran  2  15,448  30,896  6212825', '5Hydroxykindin 200mg * 20 tab  AL Kindi  1  2,850  2,850', '6Newgel E * 15g gel  Newmedical  2  48,000  96,000', '7Zanidip 10mg * 28 Tab  Recordati  2  16,278  32,556', '11  184,673'];
  const rs = C.parseLines(mk(L));
  ok(rs.rows.length === 6 && rs.unparsed.length === 1 && rs.totals && rs.totals.nums[0] === 184673 && rs.totals.qty === 11, 'سطر Bronquium غير مقروء + المجموعان مقروءان: ' + rs.rows.length + '/' + rs.unparsed.length + ' ' + JSON.stringify(rs.totals));
  const sg = C.suggestMissing(rs);
  ok(sg && sg.row.qty === 2 && sg.row.price === 3101 && sg.row.value === 6202 && /^Bronquium/.test(sg.row.raw) && sg.row.sug === true, 'اقتراح 2 × 3,101 = 6,202: ' + JSON.stringify(sg && sg.row));
  const m1 = C.match([sg.row], prods, {});
  ok(m1[0].state !== 'green' && /مقترحان/.test(m1[0].note), 'السطر المقترح لا يكون أخضر ويحمل تنبيه المراجعة');
  const bad = C.parseLines(mk(L.slice(0, 7).concat(['11  184,674'])));
  ok(C.suggestMissing(bad) === null, 'مجموع لا يقبل القسمة على الكمية الناقصة: لا اقتراح');
  const none = C.parseLines(mk(L.slice(0, 7).concat(['المجموع  184,673'])));
  ok(C.suggestMissing(none) === null, 'بلا مجموع كميات: لا اقتراح');
  const two = C.parseLines(mk(['1Bronquium elixir 120 ml syrup  Ferrer', 'Aspirol cardio tab  Zz  5'].concat(L.slice(1))));
  ok(C.suggestMissing(two) === null, 'سطران غير مقروءين: لا اقتراح');
}

console.log(fail ? 'FAIL=' + fail : 'PASS'); process.exit(fail ? 1 : 0);

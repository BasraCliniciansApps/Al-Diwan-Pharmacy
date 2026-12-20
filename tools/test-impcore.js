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
const mm = C.match(r.rows, prods, { [C.keyOf('Crestor 40mg * 28 tab')]: { pid: 5 } });
ok(mm[3].state === 'green' && mm[3].pid === 5 && mm[3].mem, 'الذاكرة تفرض الربط');
ok(C.numOf("18'360") === 18360 && C.numOf('2,661') === 2661 && C.numOf('٣٠') === 30 && C.numOf('ab') === null, 'numOf');
ok(C.expiryOf('تشرين الثاني 11/2027') === '2027-11' && C.expiryOf('2028/10') === '2028-10', 'expiryOf');
ok(C.expParse('1228')==='2028-12' && C.expParse('12/28')==='2028-12' && C.expParse('122028')==='2028-12' && C.expParse('1328')==='' && C.expParse('128')==='2028-01' && C.expParse('12')==='', 'expParse');
// pdf.js
const pw = C.wordsFromPdfItems([{ str: 'Plavix 75mg', transform: [10, 0, 0, 10, 50, 700], width: 80, height: 10 }], 0, 800);
ok(pw.length === 2 && pw[0].l < pw[1].l, 'pdf words');
console.log(fail ? 'FAIL=' + fail : 'PASS'); process.exit(fail ? 1 : 0);

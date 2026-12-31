// Golden cases for the supplier-invoice import core (lib/core/imp_core.dart):
// the REAL web impcore.js (+ fuzzy.js) under node, and impui.js apply()
// copied below as a standalone function. Synthetic data only, no network.
// Usage: node flutter/tool/gen_imp_golden.js   → flutter/test/golden/imp.json
const fs = require('fs'), path = require('path');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden/imp.json');
const C = require(path.join(ROOT, 'impcore.js')), F = require(path.join(ROOT, 'fuzzy.js'));

const cases = [];
const clone = x => x === undefined ? null : JSON.parse(JSON.stringify(x));
function add(fn, args, f) {
  const inp = clone(args);
  const out = f(...clone(args));
  cases.push({ fn, in: inp, out: clone(out) });
  return out;
}

// words with rectangles from text: two spaces = next column (as tools/test-impcore.js)
function mk(lines) { const w = []; lines.forEach((ln, i) => { let x = 10; ln.split('  ').forEach(t => { t.split(' ').forEach(tok => { w.push({ t: tok, l: x, r: x + tok.length * 8, t0: 100 + i * 30, b: 120 + i * 30 }); x += tok.length * 8 + 6; }); x += 30; }); }); return w; }

// ---------- inputs of tools/test-impcore.js ----------
const prods = [
  { id: 1, name: 'Amikacin 500mg/2ml vial', subCount: 1 }, { id: 2, name: 'Amikacin 500mg/2ml', subCount: 1 },
  { id: 3, name: 'Sorafine Cremogel', costPrice: 2000 }, { id: 4, name: 'EUTRIG-HP 5000IU', costPrice: 10000 },
  { id: 5, name: 'CRESTOR 10mg' }, { id: 6, name: 'CRESTOR 20mg' }, { id: 7, name: 'Plavix 75mg' }, { id: 8, name: 'Dibase 300000I.U./ml solution for injection' }
];
const docLines = [
  'Item  Company  Qty  Price  Value  Batch',
  'Amikacin 500mg/2ml * 3 amp  Hikma  10  2,661  26,610  A1234',
  'Amikacin 500mg/2ml * 3 amp  Hikma  3',
  'Sorafine Cremogel * 1 tube  Sawa  5  2,000  10,000  B77',
  'EUTRIG-HP 5000IU * 1 vial  X  2  18\'360  36,720  C1  2028/10',
  'Crestor 40mg * 28 tab  AZ  4  9,000  36,000  Z9',
  'Unknownol 99mg * 10 tab  Q  1  5,000  5,000  K',
  'المجموع  17  109,330'
];
const doc = mk(docLines);
add('groupLines', [doc], C.groupLines);
const r = add('parseLines', [doc], C.parseLines);
add('parseLines', [mk(['6Sumo 25% Ointment * 30g Jamjoom pharma  Jamjoom pharma  2  7,445  14,890  BN0242', '2Exvent 100ml syrup  Pioneer  10  1,400  14,000  250999A', '28  262,975'])], C.parseLines);
add('match', [r.rows, prods, {}, null], (a, b, c) => C.match(a, b, c));
add('match', [r.rows, prods, { [C.keyOf(r.rows[3].raw)]: { pid: 5 } }, null], (a, b, c) => C.match(a, b, c));
["18'360", '2,661', '٣٠', 'ab', '', null, '1.234', '1’234', '1٬234', '٤٥٬٣٢٠', '12,34', '1,234,567', '0012', '1,2345', ' 77 ', '-5', '5.5', '١٢٣', '12a', '1.234.567', '999999999999999999999', '1234,567']
  .forEach(s => add('numOf', [s], C.numOf));
['تشرين الثاني 11/2027', '2028/10', '2028-1', '2028 . 12', '13/2027', '0/2027', '1/2051', 'exp 05-2030 lot', '2028/13', 'x 3/2026', '20281/10', '', null, '2024/09/2025', 'a12/2027']
  .forEach(s => add('expiryOf', [s], C.expiryOf));
['1228', '12/28', '122028', '1328', '128', '12', '', null, 1228, '١٢٢٨', '01/30', '012030', '112099', '121999', '0028', '928', '92028', '0/28', '12-2028', 'abc', '1228x', '1234567']
  .forEach(s => add('expParse', [s], C.expParse));
const d3w = mk([
  'Item  Company  Qty  Price  Value  Batch',
  '17Plavix 75mg * 28 tab Sanofi  9/28  Sanofi  5  18,351  91,755  FA5046',
  '6Enox 2000 anti-Xa IU/0.2ml * 2 sterile pre-filled syringe  Atabay  5  5,706  28,530  260779',
  '18Sorafine * 75g Cremogel  4129  Derma  1  11,523  11,523',
  '14No Problem Salicylic Acid * 200ml Gel  6/29  Revuele  3  5,053  16,500  ',
  '57  445,324',
  'Total after Discount : 445,324 IQD', 'Total Balance : 12,095,285 IQD']);
add('parseLines', [d3w], C.parseLines);
const P2 = [{ id: 11, name: 'LYRICA 75mg | 56 hard capsules | VIATRIS' }, { id: 12, name: 'LYRICA 75mg | 14 hard capsules | VIATRIS' }, { id: 13, name: 'Pilex | 30 g Ointment | Himalaya' }, { id: 14, name: 'Telfast 180mg | 15 Tablet | SANOFI' }, { id: 15, name: 'Telfast 120mg | 30 Tablet | SANOFI' }];
add('match', [[{ raw: 'Lyrica 75mg * 14 cap Viatris', qty: 5, price: 16748 }, { raw: 'SPilex 30g oint Himalaya', qty: 2, price: 4850 }, { raw: 'Helfast 180mg * 15 tab Sanofi', qty: 2, price: 13300 }], P2, {}, null], (a, b, c) => C.match(a, b, c));
const G = [{ id: 21, name: 'NITRILE GLOVES (Size: M Color: Blue) | 100 Piece | MED CASTLE' }, { id: 22, name: 'NITRILE GLOVES (Size: L Color: Blue) | 100 Piece | MED CASTLE' }];
add('match', [[{ raw: 'Med Nitrile Gloves * 100 pcs (Blue) L Med', qty: 2, price: 7320 }], G, {}, null], (a, b, c) => C.match(a, b, c));
['Med Nitrile Gloves * 100 pcs (Blue) L Med', 'X (Size: M Color: Blue)', 'Cranberry with vit.C 1000mg * 30 cap newtoneverett', 'Aquax * 150g Cream Derma', 'Gloves XL', 'Gloves (Blue) XXL', 'Gloves (Blue)XS pcs', 'size:s', 'SIZE m', 'Gloves M Blue', 'Gloves M Blue Box', 'Gloves M Blue Big Box', 'S', 'Vitamin L', 'gloves l', 'Gloves [Blue] L', '', null, 'mask (kids) M size', 'Shirt XL Cotton']
  .forEach(s => add('sizeOf', [s], C.sizeOf));
const NAMEOF = {
  full: p => p.name + ' | ' + p.cnt + (p.id < 33 ? ' hard capsules | VIATRIS' : ' Piece | MED CASTLE'),
  brand: p => (p.name || '') + ' ' + (p.brand || ''),
};
const P3 = [{ id: 31, name: 'LYRICA 75mg', cnt: 56 }, { id: 32, name: 'LYRICA 75mg', cnt: 14 }, { id: 33, name: 'MEDOMYCIN 100mg', cnt: 10 }, { id: 34, name: 'NITRILE GLOVES (Size: L Color: Blue)', cnt: 100 }];
const matchN = (a, b, c, mode) => C.match(a, b, c, mode ? { nameOf: NAMEOF[mode] } : undefined);
add('match', [[{ raw: 'Lyrica 75mg* 14 cap Viatris', qty: 5, price: 16748 }, { raw: 'Med Nitrile Gloves * 100 pcs (Blue) L Med', qty: 2, price: 7320 }], P3, {}, 'full'], matchN);
add('parseLines', [mk(['1Apifen 200mg * 100 tab  Ajanta  1  2,661  2,661', 'Seyadae  57  445,324', 'Total after Discount : 445,324 IQD'])], C.parseLines);
add('match', [[{ raw: 'gGentaplex" cap 4/ Liptis', qty: 2, price: 30164 }], [{ id: 41, name: 'Gentaplex | 24 Capsule | Liptis' }, { id: 42, name: 'Gentaplex | 48 Capsule | Liptis' }], {}, null], matchN);
add('parseLines', [mk(['1 Amikacin 500mg/2ml I.M,I.V vial EIPICO 12/28  EIPICO  20  2,141  42,820  2504339', '2 Amikacin 500mg/2ml I.M,I.V vial EIPICO 4/24  EIPICO  3  2,141    2504339', '3 Appetite Booster Pectin Gummies * 60 Gummies  Fines  3  14,455  43,365  506048'])], C.parseLines);
add('parseLines', [mk(['8 Molutrex 10ml Solution  ACM  23,182  23,182', '9 Motidon 5mg/5ml * 100ml syrup  5)23  Pioneer  1,520  7,500  250117A', '13 Pro Creation female V30 cap /29  Natures plus  39,357  196,785  1388967', '14 Pro Creation male V * 30 cap  Natures plus  39,357  118,071  1390545', 'Page 1 from 1  Print date 2026/10/03'])], C.parseLines);
add('wordsFromPdfItems', [[{ str: 'Plavix 75mg', transform: [10, 0, 0, 10, 50, 700], width: 80, height: 10 }], 0, 800], C.wordsFromPdfItems);
{
  const L = ['1Bronquium elixir 120 ml syrup  Ferrer', '2Chupa Chups Babol * 20 Sticks  Perfetti  1  4,119  4,119', '3CoAmox acino 1000mg * 14 tab  Acino  1  12,050  12,050  PM3150', '4Dutasgaran 0.5mg * 30 Soft cap  Biogaran  2  15,448  30,896  6212825', '5Hydroxykindin 200mg * 20 tab  AL Kindi  1  2,850  2,850', '6Newgel E * 15g gel  Newmedical  2  48,000  96,000', '7Zanidip 10mg * 28 Tab  Recordati  2  16,278  32,556', '11  184,673'];
  const rs = add('parseLines', [mk(L)], C.parseLines);
  const sg = add('suggestMissing', [rs], C.suggestMissing);
  add('match', [[sg.row], prods, {}, null], matchN);
  add('suggestMissing', [C.parseLines(mk(L.slice(0, 7).concat(['11  184,674'])))], C.suggestMissing);
  add('suggestMissing', [C.parseLines(mk(L.slice(0, 7).concat(['المجموع  184,673'])))], C.suggestMissing);
  add('suggestMissing', [C.parseLines(mk(['1Bronquium elixir 120 ml syrup  Ferrer', 'Aspirol cardio tab  Zz  5'].concat(L.slice(1))))], C.suggestMissing);
  // the second option (count total minus bonuses)
  const withB = C.parseLines(mk(L)); withB.rows[0].bonus = 2; withB.totals.qty = 13;
  add('suggestMissing', [withB], C.suggestMissing);
  const sm = (rows, nums, qty, unparsed) => ({ rows, totals: nums === undefined ? null : { nums, qty }, hasHeader: false, unparsed });
  const R1 = [{ raw: 'A', qty: 2, price: 1000, value: 2000, bonus: 0 }];
  add('suggestMissing', [sm(R1, [5000], 5, ['Item X 3'])], C.suggestMissing);        // 3 × 1000
  add('suggestMissing', [sm(R1, [5000], 5, ['12 Item X'])], C.suggestMissing);       // name loses the serial
  add('suggestMissing', [sm(R1, [2000], 5, ['Item X'])], C.suggestMissing);          // no gap
  add('suggestMissing', [sm(R1, [5000], 2, ['Item X'])], C.suggestMissing);          // no count left
  add('suggestMissing', [sm(R1, [2100], 5, ['Item X'])], C.suggestMissing);          // price < 50
  add('suggestMissing', [sm(R1, [5000], null, ['Item X'])], C.suggestMissing);       // no count total
  add('suggestMissing', [sm(R1, [5000], 5, [])], C.suggestMissing);
  add('suggestMissing', [sm([], [5000], 5, ['Item X'])], C.suggestMissing);
  add('suggestMissing', [sm(R1, undefined, 5, ['Item X'])], C.suggestMissing);
  add('suggestMissing', [null], C.suggestMissing);
  add('suggestMissing', [sm([{ raw: 'A', qty: 2, price: 1000, bonus: 1 }], [5001], 6, ['5Item * 3 tab X'])], C.suggestMissing);
  add('suggestMissing', [sm([{ raw: 'A', qty: 2, price: 1000, bonus: 1 }], [4000], 5, ['Item Y'])], C.suggestMissing); // second option: 5-2-1 = 2
  add('suggestMissing', [sm([{ raw: 'A', qty: 2, price: 1000 }], [3500], 3, ['Item Z'])], C.suggestMissing);  // 1 × 1500
}

// ---------- parseLines: each branch ----------
const PL = lines => add('parseLines', [mk(lines)], C.parseLines);
PL(['المادة  الكمية  السعر  القيمة', 'Panadol extra * 24 tab  GSK  3  1,250  3,750']);           // Arabic header
PL(['Item Qty Price', 'Qty 5 Price 10', 'Brufen 400mg * 30 tab  Abbott  2  3,000  6,000']);       // header with 2 numbers is not a header
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Zinnat 500mg * 10 tab  GSK  1  12,000  12,000', '3  31,000']);   // totals line without words
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Zinnat 500mg * 10 tab  GSK  1  12,000  12,000', '50  60']);      // two small numbers: totQ = 50
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Zinnat 500mg * 10 tab  GSK  1  12,000  12,000', '31,000  12,000  4']);   // three numbers
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'الاجمالي  31,000']);                       // total with words
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Net amount  31,000', 'Sum 2']);
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Total * 2 boxes  5  1,000  5,000']);       // total word with a pack is an item line
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Previous balance  1,000,000', 'رصيد سابق  50,000']);
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Augmentin 1g * 14 tab  GSK  2']);          // bonus: name + count
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Augmentin 1g * 14 tab  GSK  1  9,500']);   // bonus with the price repeated
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Augmentin 1g * 14 tab  GSK  9,500  3']);   // bonus count after the price
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Zinnat 500mg  GSK  4']);                    // another item with a count only: not read
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Printed by salesman 4']);                   // noise
PL(['Augmentin 1g * 14 tab  GSK  2  9,500  19,000', 'Phone 0770 1234567']);
PL(['Mystery line here  7']);                                                                     // no row above: unparsed
PL(['Ventolin inhaler  GSK  3  4,000  12,500']);                                                  // misread digit: best guess (er ≤ 0.12)
PL(['Ventolin inhaler  GSK  3  4,000  15,000']);                                                  // too far: count from value ÷ price? no (15000/4000)
PL(['Ventolin inhaler  GSK  4,000  12,000']);                                                     // count missing: 3
PL(['Ventolin inhaler  GSK  4,000  4,000']);                                                      // price = value → 1
PL(['Ventolin inhaler  GSK  4,000  4,050  12,150']);                                              // two price candidates
PL(['Ventolin inhaler  GSK  7  4,000']);                                                          // two numbers: 7 × 4000
PL(['Ventolin inhaler  GSK  7  40']);                                                             // two numbers, too small
PL(['Ventolin inhaler  GSK  1500  4,000']);                                                       // two numbers, first > 999
PL(['٥ أقراص بنادول  شركة  ٣  ١٬٢٥٠  ٣٬٧٥٠']);                                                    // Arabic-Indic digits, Arabic name
PL(['Cetal syrup  Ali  2  1.250  2.500']);                                                        // dot thousands
PL(['Cetal syrup  Ali  2  1’250  2’500', 'Cetal drops  Ali  1  1\'750  1\'750']);
PL(['Cetal syrup  Ali  12/27  2  1,250  2,500']);                                                 // handwritten date is not in the name
PL(['Ali  Cetal syrup  2  1,250  2,500']);
PL(['2  1,250  2,500  Cetal syrup  Ali']);                                                        // numbers first: name from the rest
PL(['12 Cetal * 100ml syrup  Ali  2  1,250  2,500  2027-08']);                                    // serial with space + printed expiry
PL(['7Cetal * 100 ml syrup  Ali  100  1,250  125,000']);                                          // pack number equal to the count
PL(['Cetal * 6 amp  Ali  6  1,250  7,500']);                                                      // pack 6 = count 6
PL(['ab  2  1,250  2,500']);                                                                      // short name
PL(['2  1,250  2,500']);                                                                          // no name at all
PL(['Cetal syrup  0  1,250  0']);
PL(['Cetal syrup  Ali  2  1,250  2,505']);                                                        // within the 0.5% tolerance
PL(['Cetal syrup  Ali  2  1,250  2,520']);                                                        // outside: guess
PL(['Brufen 400 * 30 tab  Abbott  2  3,000  6,000', 'Seal Stamp  6,000  3,000', 'Total  6,000']);  // stamped totals line dropped
PL(['Brufen 400 * 30 tab  Abbott  2  3,000  6,000', 'Brufen 200 * 30 tab  Abbott  1  2,000  2,000', 'Pharma Stamp  9  6,000', '8,000  3']);
PL(['', '   ', 'Brufen  Abbott  2  3,000  6,000']);
PL(['Brufen 400 * 30 tab  Abbott  2  3,000  6,000  /29', 'Brufen 400 * 30 tab  Abbott  1|28  3']);
add('parseLines', [[]], C.parseLines);
add('parseLines', [null], C.parseLines);
// two lines close together, words out of order, a word without width
add('parseLines', [[
  { t: '6,000', l: 300, r: 340, t0: 101, b: 119 }, { t: 'Brufen', l: 10, r: 60, t0: 100, b: 120 }, { t: '2', l: 200, r: 208, t0: 102, b: 121 },
  { t: '3,000', l: 250, r: 290, t0: 99, b: 118 }, { t: 'tab', l: 70, r: 94, t0: 103, b: 121 }, { t: 'x', l: 5, r: 5, t0: 100, b: 120 },
  { t: 'Zinnat', l: 10, r: 60, t0: 140, b: 160 }, { t: '1', l: 200, r: 208, t0: 141, b: 160 }, { t: '12,000', l: 250, r: 298, t0: 139, b: 159 }, { t: '12,000', l: 300, r: 348, t0: 140, b: 161 },
]], C.parseLines);
add('groupLines', [[{ t: 'a', l: 0, r: 5, t0: 0, b: 0 }, { t: 'b', l: 6, r: 9, t0: 0, b: 0 }, { t: 'c', l: 1, r: 3, t0: 2, b: 2 }, { t: ' ', l: 1, r: 3, t0: 2, b: 2 }, { t: 'd', l: 1, r: 3, t0: 9, b: 9 }]], C.groupLines);
add('groupLines', [mk(['A  B  C', 'D E', '  F'])], C.groupLines);
add('groupLines', [[{ t: 'x', l: 0, r: 5, t0: 10, b: 30 }, { t: 'y', l: 0, r: 5, t0: 22, b: 42 }, { t: 'z', l: 0, r: 5, t0: 34, b: 54 }, { t: 'w', l: 0, r: 5, t0: 60, b: 61 }]], C.groupLines);
add('groupLines', [[]], C.groupLines);

// ---------- names ----------
['Amikacin 500mg/2ml * 3 amp Hikma', '12Plavix 75mg * 28 tab Sanofi', '3 Plavix 75mg * 28 tab', '123Plavix', 'Sorafine *75g Cremogel Derma', 'Cetal *  100 ML syrup', 'دواء * 10 حبة شركة', 'No pack here  at all', '', null, '*12', 'Brufen * 2 * 3 tab', '1 2 Plavix']
  .forEach(s => { add('nameOf', [s], C.nameOf); add('packOf', [s], C.packOf); add('keyOf', [s], C.keyOf); });
['Panadol Extra', 'الباراسيتامول 500 ملغ', 'أموكسيسيلين كبسول', 'Crème Élan 50ml', 'Ibuprofen400mg', 'إيبوبروفين ٤٠٠', 'Ａｍｏｘ', 'ﻻمپ', 'MEDİCAL', 'phyzzicaq', 'constructor 5', 'ۀۂۓ ئؤ', 'گچپڤک', 'x\u0344y', 'Å', '١٢٣ ۴۵۶']
  .forEach(s => { add('keyOf', [s], C.keyOf); add('tokens', [s], C.tokens); });

// ---------- pdf.js items ----------
add('wordsFromPdfItems', [[
  { str: 'Plavix 75mg  * 28 tab', transform: [10, 0, 0, 10, 50, 700], width: 160, height: 10 },
  { str: '  ', transform: [10, 0, 0, 10, 0, 0] }, { str: '' }, null, { str: 'NoWidth', transform: [12, 0, 0, 12, 20, 100] },
  { str: 'NoTransform' }, { str: 'Zero', transform: [1, 0, 0, 0, 5, 5], height: 0 }, { str: 77, transform: [1, 0, 0, 1, 1, 1], width: 10, height: -6 },
], 2, 1000], C.wordsFromPdfItems);
add('wordsFromPdfItems', [[{ str: 'a b', transform: [1, 0, 0, 1, 0, 0], width: 30, height: 9 }], 0, 0], C.wordsFromPdfItems);
add('wordsFromPdfItems', [[{ str: 'x', transform: [1, 0, 0, 1, 3, 3] }], 1, 3000], C.wordsFromPdfItems);
add('wordsFromPdfItems', [null, 0, 800], C.wordsFromPdfItems);
// pdf words through parseLines
add('parseLines', [C.wordsFromPdfItems([
  { str: 'Brufen 400mg * 30 tab', transform: [9, 0, 0, 9, 20, 700], width: 120, height: 9 }, { str: 'Abbott', transform: [9, 0, 0, 9, 160, 700], width: 40, height: 9 },
  { str: '2', transform: [9, 0, 0, 9, 220, 700], width: 6, height: 9 }, { str: '3,000', transform: [9, 0, 0, 9, 250, 700], width: 30, height: 9 }, { str: '6,000', transform: [9, 0, 0, 9, 300, 700], width: 30, height: 9 },
], 0, 800)], C.parseLines);

// ---------- matching ----------
const SP = [
  { id: 101, name: 'Augmentin 1g | 14 Tablet | GSK', costPrice: 9000 },
  { id: 102, name: 'Augmentin 625mg | 14 Tablet | GSK', costPrice: '6500' },
  { id: 103, name: 'Zinnat 500mg | 10 Tablet | GSK', costPrice: 12000 },
  { id: 104, name: 'Zinnat 250mg | 10 Tablet | GSK', costPrice: 0 },
  { id: 105, name: 'Brufen 400mg | 30 Tablet | Abbott', costPrice: 1000 },
  { id: 106, name: 'Brufen Syrup 100ml | Abbott', costPrice: 2000, brand: 'Abbott' },
  { id: 107, name: 'Ventolin Inhaler 100mcg | GSK', arch: true },
  { id: 108, name: 'Cetal 120mg/5ml | 100 ml Syrup | Ali' },
  { id: 109, name: 'Cetal Drops | 15 ml | Ali' },
  { id: 110, name: 'Surgical Mask (Size: M) | 50 Piece' },
  { id: 111, name: 'Surgical Mask (Size: S) | 50 Piece' },
  { id: 112, name: 'Omeprazole 20mg | 14 Capsule' },
  { id: 113, name: 'Omeprazole 40mg | 14 Capsule' },
  { id: 114, name: 'باراسيتامول 500 | 20 قرص' },
  { id: 115, name: '' },
  { id: 116, name: '500 mg' },
  { id: 117, name: 'Fucidin Cream 15g | LEO', costPrice: 'abc' },
  { id: 118, name: 'Fucidin Ointment 15g | LEO' },
  { id: 119, name: 'Constructor kit' },
];
const rowsM = [
  { raw: 'Augmentin 1g * 14 tab GSK', qty: 2, price: 9500, value: 19000, bonus: 1, expiry: '2027-05', pack: { n: 14, u: 'tab' } },   // green
  { raw: 'Augmentin 1g * 14 tab GSK', qty: 2, price: 40000, value: 80000, bonus: 0, expiry: '', pack: null },                      // price ratio > 3 → yellow
  { raw: 'Augmentin 1g * 14 tab GSK', qty: 2, price: 2000, value: 4000, bonus: 0 },                                                 // ratio < 1/3 → yellow
  { raw: 'Augmentin 625mg * 14 tab', qty: 1, price: '6400', value: 6400 },                                                          // string price
  { raw: 'Zinnat * 10 tab GSK', qty: 1, price: 12000 },                                                                             // strength not read: two close → yellow
  { raw: 'Zinnat 750mg * 10 tab', qty: 1, price: 12000 },                                                                           // strength mismatch
  { raw: 'Brufen 400mg 30 tab Abbott', qty: 1, price: 1000, uncertain: true },                                                      // uncertain green → yellow
  { raw: 'Brufen syrup 100ml', qty: 1, price: 2000 },
  { raw: 'Ventolin inhaler 100mcg', qty: 1, price: 4000 },                                                                          // archived: skipped
  { raw: 'Cetal 120mg/5ml * 100ml syr Ali', qty: 3, price: 1250 },
  { raw: 'Cetal drop 15ml', qty: 3, price: 1250 },
  { raw: 'Surgical mask * 50 pcs M', qty: 2, price: 5000 },
  { raw: 'Surgical mask * 50 pcs L', qty: 2, price: 5000 },
  { raw: 'Surgical mask * 50 pcs', qty: 2, price: 5000 },
  { raw: 'Omeprazol 20mg cap', qty: 1, price: 3000 },                                                                               // typo + cap abbreviation
  { raw: 'Omeprazole caps', qty: 1, price: 3000 },
  { raw: 'باراسيتامول ٥٠٠ * ٢٠ قرص', qty: 4, price: 750 },
  { raw: 'Xylophonix 10mg', qty: 1, price: 100 },                                                                                   // nothing
  { raw: 'Fucidin cr 15g', qty: 1, price: 4000 },                                                                                    // cr → cream
  { raw: 'Fucidin oint 15g LEO', qty: 1, price: 4000 },
  { raw: 'Fucidin 15g', qty: 1, price: 4000 },
  { raw: 'Constructor', qty: 1, price: 100 },
  { raw: 'Augmen 1g', qty: 1, price: 9000, sug: true },
  { raw: 'Qwertyuiop', qty: 1, price: 9000, sug: true },
  { raw: 'Brufen 400mg 30 tab Abbott 5 7', qty: 1, price: 1000 },                                                                   // extra numbers
  { raw: 'Brufen 400mg 30 tab Abbott 5' },                                                                                           // no price
  { raw: 'ugmentin 1g 14 tab', qty: 1, price: 9000 },                                                                               // first letter lost
  { raw: 'Br', qty: 1, price: 1 },
  { raw: '', qty: 1, price: 1 },
];
add('match', [rowsM, SP, {}, null], matchN);
add('match', [rowsM, SP, null, 'brand'], matchN);
const memMap = {};
memMap[C.keyOf('Xylophonix 10mg')] = { pid: 103, n: 'Zinnat', c: 2, ts: 1 };
memMap[C.keyOf('Augmentin 1g * 14 tab GSK')] = { pid: 102 };
memMap[C.keyOf('Brufen 400mg 30 tab Abbott')] = { pid: 999 };                       // gone from the stock: ignored
memMap[C.keyOf('Augmen 1g')] = { pid: '105' };                                     // id as text still finds it
add('match', [rowsM, SP, memMap, null], matchN);
add('match', [[], SP, {}, null], matchN);
add('match', [rowsM.slice(0, 3), [], {}, null], matchN);

// score / tokens directly
[['Augmentin 1g * 14 tab GSK', 0], ['Zinnat 500mg', 2], ['Surgical mask L', 9], ['Omeprazol 20 mg cap', 11], ['Fucidin cr', 16], ['Brufen 400mg 30 tab Abbott 5 7', 4], ['tab', 4], ['Constructor kit', 18]]
  .forEach(([raw, i]) => { add('score', [C.tokens(raw.replace(/\*/g, ' ')), SP[i], {}, raw], C.score); add('score', [C.tokens(raw), SP[i], { nm: SP[i].name + ' extra 99' }, raw], C.score); });

// fuzzy primitives
[['amoxicilin', 'amoxicillin', 2], ['abc', 'abd', 0], ['abcd', 'abdc', 1], ['', 'abc', 3], ['', 'abcd', 3], ['kitten', 'sitting', 2], ['kitten', 'sitting', 3], ['ab', 'ba', 1], ['a'.repeat(151), 'a'.repeat(151) + 'b', 2], ['same', 'same', 0], ['abcdef', 'ghijkl', 1]]
  .forEach(([a, b, m]) => add('osa', [a, b, m], F.osa));
[0, 1, 3, 4, 6, 7, 20].forEach(n => add('tol', [n], F.tol));
['Phyzzicaq Vox', 'ckc', 'Amoxx 500MG', 'الاموكسيسيلين', 'Crème brûlée', 'آلام', '', null, 12.5].forEach(s => { add('norm', [s], F.norm); add('fold', [s], F.fold); });

// ---------- impui.js apply() (lines 226-246), standalone ----------
// purchase.js 474-479
const puHasX = it => !!(it.xb && it.xb.length);
function puSyncQty(it) {
  if (!puHasX(it)) { if (it.q0 != null) { it.qty = it.q0; delete it.q0; } delete it.xb; return; }
  it.qty = (parseInt(it.q0) || 0) + it.xb.reduce((s, b) => s + (parseInt(b.q) || 0), 0);
}
const pName = p => (p.name || '') + (p.cnt ? ' | ' + p.cnt : '');
const hasRetail = p => !!p.sub;
function apply(items, map, rows, products, now) {
  const pu = { items }, imp = { rows, map: map || {} }, unarch = [];
  const byId = id => products.find(p => p.id === id);
  const saveProductsDelta = list => { list.forEach(x => unarch.push(x.p.id)); return { then() {} }; };
  // --- body of impui.js apply(), DOM/async parts left out ---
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
    if (r.picked || r.mem) { var e = imp.map[r.key]; imp.map[r.key] = { pid: r.pid, n: p.name, c: ((e && e.c) || 0) + 1, ts: now }; learned = true; }
  });
  return { items: pu.items, map: imp.map, added: added, learned: learned, unarch: unarch };
}
const AP = [{ id: 1, name: 'Augmentin 1g', cnt: 14 }, { id: 2, name: 'Zinnat 500mg', sub: 1 }, { id: 3, name: 'Brufen', arch: true }, { id: 4, cnt: 5 }, { id: '5', name: 'Text id' }];
const NOW = 1767225600000;
const RW = (pid, qty, more) => ({ pid, qty, bonus: 0, price: 1000, exp: '', key: 'k' + pid, state: 'green', ...more });
const AA = (items, map, rows) => add('apply', [items, map, rows, AP, NOW], apply);
AA([], {}, [RW(1, 5, { exp: '2027-05', bonus: 2, price: '9500.7' }), RW(2, 3, { price: 'x' })]);                                   // new lines
AA([{ pid: 1, name: 'A', qty: 5, bonus: '', cost: 9000, expiry: '2027-05', batch: '' }], {}, [RW(1, 3, { exp: '2027-05', bonus: 1 })]);   // same expiry
AA([{ pid: 1, name: 'A', qty: 5, bonus: 2, cost: 9000, expiry: '', batch: '' }], {}, [RW(1, 3, { exp: '2028-01' })]);                    // into an empty expiry
AA([{ pid: 1, name: 'A', qty: '5', bonus: '', cost: 9000, expiry: '2027-05', batch: 'B1' }], {}, [RW(1, 3, { exp: '2028-01', bonus: 4 })]);   // new expiry → q0 + xb
AA([{ pid: 1, name: 'A', qty: 9, q0: 5, xb: [{ q: 4, expiry: '2028-01', batch: '' }], bonus: '', cost: 9000, expiry: '2027-05', batch: '' }], {}, [RW(1, 2, { exp: '2028-01' }), RW(1, 1, { exp: '2027-05' }), RW(1, 6, { exp: '' }), RW(1, 7, { exp: '2029-09' })]);   // existing xb date, main, none, another
AA([{ pid: 1, name: 'A', qty: 9, q0: 5, xb: [{ q: 4, expiry: '2028-01', batch: '' }], bonus: '', cost: 9000, expiry: '', batch: '' }], {}, [RW(1, 2, { exp: '2030-02' })]);   // empty main expiry with batches
AA([{ pid: 1, name: 'A', qty: 5, xb: [], bonus: '', cost: 9000, expiry: '2027-05', batch: '' }], {}, [RW(1, 2, { exp: '2030-02' })]);
AA([], {}, [RW(1, 2, { skip: true }), RW(2, 2, { state: 'red' }), RW(null, 2), RW(77, 2), RW(4, 1), RW('5', 1), RW(5, 1)]);   // filtered rows, missing name, text id
AA([], { k1: { pid: 1, n: 'Augmentin 1g', c: 3, ts: 5 }, other: { pid: 9, c: 1, ts: 1 } }, [RW(1, 1, { picked: true }), RW(2, 1, { mem: true }), RW(1, 1, { mem: true }), RW(4, 1, { picked: true, key: 'k4' })]);   // memory
AA([], { k1: { pid: 1, c: '2' } }, [RW(1, 1, { picked: true })]);
AA([], null, [RW(3, 2), RW(3, 1, { exp: '2027-01' })]);                                                                        // archived item comes back once
AA([{ pid: 2, name: 'Z', qty: 1, bonus: 3, cost: '', expiry: '2027-01', batch: '' }], {}, [RW(2, 0, { bonus: -3 }), RW(2, '4 boxes', { bonus: '2.9' })]);   // bonus to 0 → '', text counts
AA([{ pid: 1, name: 'A', qty: 0, bonus: '', cost: 1, expiry: '', batch: '' }, { pid: 1, name: 'A2', qty: 1, bonus: '', cost: 1, expiry: '', batch: '' }], {}, [RW(1, 1, { exp: '2027-03' }), RW(1, 1, { exp: '2027-04' })]);

fs.mkdirSync(path.dirname(OUT), { recursive: true });
fs.writeFileSync(OUT, JSON.stringify(cases, null, 0) + '\n');
console.log(cases.length + ' cases → ' + path.relative(ROOT, OUT));

// يتحقق أن قيمة المخزن (تلقائي) تشمل الأجزاء السائبة بسعر الجزء، ولا تتجاوز العلب فقط
const fs = require('fs'), vm = require('vm');
const src = fs.readFileSync(__dirname + '/../ledger4.js', 'utf8');
const grab = n => { const i = src.indexOf('function ' + n), j = src.indexOf('\n}\n', i); return src.slice(i, j + 2); };
const ctx = { products: [
  { qty: 3, price: 1000, costPrice: 600 },                                      // علب فقط: 3000 / 1800
  { qty: 2, loose: 5, subCount: 10, price: 5000, costPrice: 3000, subPrice: 600 }, // 10000+3000 / 6000+1500
  { qty: 1, loose: 4, subCount: 4, price: 2000, costPrice: 1000 },               // 2000+2000 / 1000+1000
  { qty: -2, loose: 3, subCount: 0, price: 500, costPrice: 300 },                // سالب يُصفّر، لا عدد أجزاء فلا تحتسب
] , subCountOf: p => { const n = parseInt(p && p.subCount); return n > 1 ? n : 0; } };
vm.createContext(ctx); vm.runInContext(grab('lgStockSaleValue') + grab('lgStockCostValue'), ctx);
const sale = vm.runInContext('lgStockSaleValue()', ctx), cost = vm.runInContext('lgStockCostValue()', ctx);
let fail = 0; const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) fail++; };
ok('sale = 3000 + 13000 + 4000 = 20000 (got ' + sale + ')', sale === 20000);
ok('cost = 1800 + 7500 + 2000 = 11300 (got ' + cost + ')', cost === 11300);
console.log('fail=' + fail); process.exit(fail ? 1 : 0);

// Builds a deterministic synthetic fixture (no real data) and the golden M1 output using the web logic in Node (V8).
// Usage: node tools/desktop/m1_golden.js <outDir>
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const out = process.argv[2] || path.join(__dirname, '../../build/m1');
fs.mkdirSync(out, { recursive: true });
let seed = 12345; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
const pick = a => a[Math.floor(rnd() * a.length)];
const names = ['Panadol', 'Augmentin', 'Brufen', 'Zinnat', 'Vitamin C', 'Cetirizine', 'Omeprazole', 'Amoxil', 'Flagyl', 'Voltaren', 'باراسيتامول', 'ديكلوفيناك', 'أوميبرازول', 'شراب سعال', 'مرهم جلدي'];
const brands = ['GSK', 'Pfizer', 'Hikma', 'Julphar', 'Sanofi', 'سامراء', 'نينوى'];
const forms = ['tablet', 'capsule', 'syrup', 'cream', 'injection', ''];
const FIX_MS = Date.UTC(2026, 11, 17, 9, 0, 0);
const pub = [], stock = {}, cost = {};
for (let i = 1; i <= 1500; i++) {
  const id = 1000 + i, price = (Math.floor(rnd() * 90) + 1) * 250, sc = pick([0, 0, 0, 10, 12, 20]);
  pub.push({ id, name: pick(names) + ' ' + (Math.floor(rnd() * 9) + 1) * 50 + 'mg', brand: pick(brands), meta: pick(['20 tab', '100 ml', '30 g', '10 amp']), form: pick(forms), price, subCount: sc, subPrice: sc ? Math.ceil(price / sc / 250) * 250 : 0, subType: sc ? 'قرص' : '', sellPri: '', barcode: String(6000000000000 + i * 37), barcodes: [String(6000000000000 + i * 37)], department: pick(['الجلدية', 'الباطنية']), category: pick(['مسكنات', 'مضادات حيوية', 'فيتامينات']), activeIngredient: pick(['Paracetamol', 'Ibuprofen', 'Cetirizine']), keywords: '', extraDepartments: [], extraCategories: [], arch: rnd() < 0.04, pricing: i % 3 === 0 ? 'syndicate' : i % 7 === 0 ? 'percent' : i % 11 === 0 ? 'free' : '', noRound: i % 13 === 0, inStock: true, _su: '2026-12-10T10:00:00.000Z' });
  const q = rnd() < 0.12 ? 0 : Math.floor(rnd() * 40), l = sc ? Math.floor(rnd() * sc) : 0, nb = 1 + Math.floor(rnd() * 3), bt = {};
  for (let b = 0; b < nb && q > 0; b++) { const y = 2026 + Math.floor(rnd() * 3), m = 1 + Math.floor(rnd() * 12); bt[`${y}_${String(m).padStart(2, '0')}~${(Math.floor(rnd() * 90) + 1) * 250}`] = { q: Math.floor(q / nb) + (b === 0 ? q % nb : 0), l: b === 0 ? l : 0 }; }
  stock[id] = { id, qty: q, loose: l, counted: rnd() < 0.7, minQty: Math.floor(rnd() * 6), ...(q > 0 ? { bt } : {}), _su: '2026-12-10T10:00:00.000Z' };
  cost[id] = { id, costPrice: Math.round(price * (0.6 + rnd() * 0.3) / 250) * 250, lastPurchase: 0, markupPct: 0, _su: '2026-12-10T10:00:00.000Z' };
}
const ctx = { console, Promise, JSON, Math, Date }; vm.createContext(ctx);
for (const f of ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', '_m1.js', '_m2.js']) vm.runInContext(fs.readFileSync(L + f, 'utf8'), ctx, { filename: f });
vm.runInContext(`__m1FixDate(${FIX_MS})`, ctx);
ctx.__a = JSON.stringify(pub); ctx.__b = JSON.stringify(stock); ctx.__c = JSON.stringify(cost);
const meta = { departments: ['الجلدية', 'الباطنية'], subCategories: ['مسكنات', 'مضادات حيوية', 'فيتامينات'], deptSubs: { 'الجلدية': ['مسكنات'], 'الباطنية': ['مضادات حيوية', 'فيتامينات'] }, taxLegacy: { d: [], c: [] }, lowStockThreshold: 3 };
ctx.__m = JSON.stringify(meta);
vm.runInContext('__m1Set(__a, __b, __c, true)', ctx);
vm.runInContext('__m1Meta(__m)', ctx);
const res = { all: vm.runInContext('__m1All()', ctx), products: vm.runInContext('__m1Products()', ctx), searches: {} };
for (const q of ['', 'para', 'باراسيتامول', 'ديكلوفيناك', 'panadol 50', '6000000000037', 'ام', 'zin']) for (const t of ['all', 'out']) { ctx.__q = q; ctx.__t = t; res.searches[q + '|' + t] = vm.runInContext('__m1Search(__q, __t)', ctx); }
const specs = [
  {}, { tab: 'out' }, { dept: 'الجلدية' }, { dept: 'الباطنية', tab: 'out' }, { inStock: true }, { noCost: true }, { forms: ['Tablet'] }, { brands: ['GSK', 'Pfizer'] },
  { cats: ['مسكنات'] }, { depts: ['الباطنية'], brands: ['Hikma'] }, { dept: 'الجلدية', cats: ['مسكنات'], inStock: true },
  { q: 'para', brands: ['GSK'] }, { q: 'panadol', dept: 'الجلدية' },
  ...['alpha', 'alphaR', 'newest', 'oldest', 'modified', 'qtyLow', 'qtyHigh', 'priceHigh', 'priceLow', 'expiry'].map(sort => ({ sort })),
  { sort: 'priceHigh', dept: 'الباطنية', inStock: true }, { sort: 'alpha', q: 'para' }
];
res.queries = specs.map(s => { ctx.__s = JSON.stringify(s); return { spec: s, ids: vm.runInContext('__m1Query(__s)', ctx) }; });
res.facets = specs.slice(0, 5).map(s => { ctx.__s = JSON.stringify(s); return { spec: s, f: vm.runInContext('__m1Facets(__s)', ctx) }; });
res.sheets = {}; pub.slice(0, 60).forEach(p => { ctx.__i = p.id; res.sheets[p.id] = vm.runInContext('__m1Sheet(__i)', ctx); });
fs.writeFileSync(path.join(out, 'fixture.json'), JSON.stringify({ pub, stock, cost, fixMs: FIX_MS, meta }));
fs.writeFileSync(path.join(out, 'golden.json'), JSON.stringify(res));
const a = JSON.parse(res.all); console.log('products', a.n, 'out', a.out, 'low', a.low, 'exp', a.exp, 'alerts', a.alerts, 'value', a.valueSale, a.valueCost);
console.log('query sizes', res.queries.map(q => JSON.parse(q.ids).length).join(' '));
console.log('search sizes', Object.entries(res.searches).map(([k, v]) => k + ':' + JSON.parse(v).length).join(' '));

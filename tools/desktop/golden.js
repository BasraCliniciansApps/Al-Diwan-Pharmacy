// Generates golden JSON for the finance-logic parity test using Node (V8). Usage: node tools/desktop/golden.js
const fs = require('fs'), vm = require('vm'), path = require('path');
const L = path.join(__dirname, '../../packages/core/assets/logic/');
const ctx = { console, Promise, JSON, Math, Date }; vm.createContext(ctx);
for (const f of ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', '_cases.js', '_m1.js', '_m2.js']) vm.runInContext(fs.readFileSync(L + f, 'utf8'), ctx, { filename: f });
const out = vm.runInContext('__runCases()', ctx);
fs.mkdirSync(path.join(__dirname, '../../apps/desktop/test/golden'), { recursive: true });
fs.writeFileSync(path.join(__dirname, '../../apps/desktop/test/golden/finance_golden.json'), out);
console.log('golden bytes:', out.length);

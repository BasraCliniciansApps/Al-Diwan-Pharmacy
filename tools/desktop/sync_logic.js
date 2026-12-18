// Copies the web logic files from the repo root (source of truth: main) into packages/core/assets/logic, unmodified.
// Usage: node tools/desktop/sync_logic.js [--check]
const fs = require('fs'), path = require('path');
const root = path.join(__dirname, '../..'), dst = path.join(root, 'packages/core/assets/logic');
const FILES = ['seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', 'blink.js', 'unify.js', 'pullrep.js', 'smartpo.js', 'needs.js', 'followups.js', 'catalog.js', 'taxonomy.js', 'count.js', 'labels.js', 'purchase-xlsx.js', 'customers.js'];
let bad = 0;
for (const f of FILES) {
  const a = fs.readFileSync(path.join(root, f)), p = path.join(dst, f);
  const same = fs.existsSync(p) && Buffer.compare(a, fs.readFileSync(p)) === 0;
  if (process.argv.includes('--check')) { if (!same) { console.log('DIFF', f); bad++; } } else if (!same) { fs.copyFileSync(path.join(root, f), p); console.log('updated', f); }
}
if (bad) process.exit(1); console.log(process.argv.includes('--check') ? 'logic files identical to root' : 'done');

// The audit's synthetic data: the sales screen's items (../states.js) and a few
// invoices, purchase lists, one supplier and ledger lines. No real data.
const S = require('../states.js');
const at = d => d + 'T09:00:00.000Z';
const inv = (n, date, x, items) => ({ id: 'e' + n, no: 'INV-1ABC-000' + n, issued: true, cancelled: false, date, issuedAt: at(date), issuedTs: at(date), customer: '', doctor: '', notes: '', discount: '', paid: '', by: 'المدير', byUid: 'u1', _su: n, items, ...x, total: items.reduce((s, i) => s + i.qty * i.price, 0) });
const line = (pid, name, qty, price) => ({ pid, name, qty, price, unit: 'pack' });
const invoices = [
  inv(1, '2026-12-26', {}, [line(1, 'FiSH baby Clean wipes Perfume Free', 2, 3000), line(3, 'Sample Two Dates Syrup', 1, 4500)]),
  inv(2, '2026-12-20', { customer: 'زبون تجريبي', paid: '0' }, [line(2, 'Sample Retail 500mg', 2, 6000)]),
  inv(3, '2026-12-10', { cancelled: true, cancelledAt: at('2026-12-11'), customer: 'زبون تجريبي' }, [line(5, 'Sample Label Price 1g', 1, 7250)]),
];
const list = (n, supplier, date, x, items) => ({ id: 'pu00000' + n, supplier, no: 'A-10' + n, date, createdTs: at(date), by: 'المدير', paid: 0, items, _su: n, ...x });
const purchases = [
  list(1, 'Sample Store', '2026-12-20', { paid: 5000, notes: 'قائمة للفحص', payments: [{ at: '2026-12-21', amount: 5000 }] }, [
    { pid: 1, name: 'FiSH baby Clean wipes Perfume Free', qty: 12, bonus: 2, cost: 2000, expiry: '2029-03', batch: 'B12' },
    { pid: 3, name: 'Sample Two Dates Syrup', qty: 5, cost: 3000, expiry: '2028-09' }]),
  list(2, 'Sample Store', '2026-12-02', {}, [{ pid: 2, name: 'Sample Retail 500mg', qty: 3, cost: 4000 }]),
  list(3, 'مذخر تجريبي', '2026-11-15', {}, [{ pid: 5, name: 'Sample Label Price 1g', qty: 2, cost: 5000 }]),
  // the incoming «الفواتير» tab (29/12): a cancelled list, a cash one, one with its statement and a return
  list(4, 'مذخر تجريبي', '2026-12-15', { seq: 3, cancelled: true, cancelledAt: '2026-12-16' }, [{ pid: 4, name: 'Sample Expired Cream', qty: 4, cost: 1500 }]),
  list(5, 'Sample Store', '2026-12-22', { cash: true, paid: 9000, payments: [{ at: '2026-12-22', amount: 9000 }] }, [{ pid: 2, name: 'Sample Retail 500mg', qty: 3, cost: 3000 }]),
  list(6, 'مذخر تجريبي', '2026-12-24', { seq: 4, stmt: true, returnAmt: 1000, paid: 2000, payments: [{ at: '2026-12-24', amount: 2000 }] }, [
    { pid: 3, name: 'Sample Two Dates Syrup', qty: 2, cost: 3000, expiry: '2028-09', xb: [{ q: 1, expiry: '2029-01', batch: '' }] },
    { pid: 5, name: 'Sample Label Price 1g', qty: 1, bonus: 1, cost: 5000, applied: false }]),
  // «البونص» (30/12): an imported list of bonus only, its sale value typed
  list(7, 'Sample Store', '2026-12-08', { no: 'BONUS-2026-12-08-4411', bonusOnly: true }, [{ pid: 3, name: 'Sample Two Dates Syrup', qty: 0, bonus: 3, cost: 0, bonusSale: 13500 }]),
  // «قائمة بونص (إدخال كامل)» (30/12): a gift list of a representative, in the stock
  list(8, 'مندوب تجريبي', '2026-12-12', { no: 'BONUS-2026-12-12-7720', gift: true, bonusOnly: true }, [
    { pid: 1, name: 'FiSH baby Clean wipes Perfume Free', qty: 0, bonus: 4, cost: 0, expiry: '2029-06', batch: '', prevQty: 10, prevCost: 2000, expAdded: true, applied: true, salePrice: 3000, bonusSale: 12000 }]),
];
// «سجل توحيد الوارد» only (states un_*): lines not linked to the stock, one
// name twice in other letters, one linked to an item that is gone, one to two items
const unifyLists = [
  list(9, 'مذخر تجريبي', '2026-12-24', { no: 'A-109' }, [
    { name: 'Panadol Extra', company: 'GSK', qty: 2, cost: 1250 },
    { name: 'PANADOL extra', company: 'gsk', qty: 1, cost: 1300 },
    { pid: 99, name: 'Augmentin 1g', company: 'GSK', qty: 3, cost: 0 },
    { name: 'Sample Two Dates Syrup', qty: 1, cost: 3200 },
    { pid: 4, name: 'Sample Label Price 1g', qty: 1, cost: 5000 },
    { name: 'Amoxicillin + Clavulanic Acid 457mg/5ml Suspension 70ml', company: 'Julphar', qty: 4, cost: 2750 }])];
// «المناقلة بين الصيدليات» only (states xf_*): two pharmacies, transfers out
// and in, a payment, one in the month before
const xferLedger = [
  { id: 'f1', kind: 'pharm', name: 'صيدلية النور', createdTs: at('2026-11-01'), _su: 40 },
  { id: 'f2', kind: 'pharm', name: 'صيدلية الشفاء', createdTs: at('2026-11-02'), _su: 41 },
  { id: 'x1', kind: 'xfer', pharmacy: 'صيدلية النور', dir: 'out', mode: 'credit', date: '2026-12-10', items: [{ pid: 2, name: 'Sample Retail 500mg', qty: 2, cost: 4000, expiry: '' }], amount: 8000, note: '', stockApplied: true, createdTs: at('2026-12-10'), _su: 42 },
  { id: 'x2', kind: 'xfer', pharmacy: 'صيدلية الشفاء', dir: 'in', mode: 'consign', date: '2026-12-15', items: [{ pid: 3, name: 'Sample Two Dates Syrup', qty: 1, cost: 3000, expiry: '2028-09' }, { pid: 1, name: 'FiSH baby Clean wipes Perfume Free', qty: 2, cost: 2000, expiry: '' }], amount: 7000, note: 'على التصريف لشهر', stockApplied: false, createdTs: at('2026-12-15'), _su: 43 },
  { id: 'p1', kind: 'xpay', pharmacy: 'صيدلية النور', dir: 'recv', amount: 5000, date: '2026-12-18', note: '', createdTs: at('2026-12-18'), _su: 44 },
  { id: 'x3', kind: 'xfer', pharmacy: 'صيدلية النور', dir: 'out', mode: 'cash', date: '2026-11-20', items: [{ pid: 1, name: 'FiSH baby Clean wipes Perfume Free', qty: 3, cost: 2000, expiry: '' }], amount: 6000, note: '', stockApplied: true, createdTs: at('2026-11-20'), _su: 45 }];
// «المنتهي والتالف» only (states ex_*): an expired item taken out of the
// stock this month, three broken ones (one in parts), one damaged in November
const expLedger = [
  { id: 'e1', kind: 'exp', reason: 'منتهي الصلاحية', date: '2026-12-12', items: [{ pid: 4, name: 'Sample Expired Cream', qty: 2, cost: 1500, expiry: '2026-03' }], amount: 3000, note: '', stockApplied: true, createdTs: at('2026-12-12'), _su: 50 },
  { id: 'e2', kind: 'exp', reason: 'كسر', date: '2026-12-20', items: [{ pid: 3, name: 'Sample Two Dates Syrup', qty: 1, cost: 3000, expiry: '2027-02' }, { pid: 2, name: 'Sample Retail 500mg', qty: 3, cost: 400, expiry: '', unit: 'part' }, { pid: 1, name: 'FiSH baby Clean wipes Perfume Free', qty: 1, cost: 2000, expiry: '' }], amount: 6200, note: 'سقطت من الرف', stockApplied: false, createdTs: at('2026-12-20'), _su: 51 },
  { id: 'e3', kind: 'exp', reason: 'تالف', date: '2026-11-08', items: [{ pid: 5, name: 'Sample Label Price 1g', qty: 1, cost: 5000, expiry: '' }], amount: 5000, note: '', stockApplied: true, createdTs: at('2026-11-08'), _su: 52 }];
// «الملخص المالي» with its settings saved (states sm_fin_*): a margin of 40%
// and a stocktake kept for 2025 only, the old margin for all years 30
const finLedger = [
  { id: 'finset', kind: 'finset', margin: 30, byYear: { 2025: { margin: 40, closing: 90000 } }, upd: at('2026-01-02'), _su: 60 }];
// «استيراد فاتورة المذخر» (states im_*, 31/12/2026): the words a phone would
// read from a photographed invoice (as tools/test-impcore.js mk()), one item
// linked by the supplier's memory, and a page with no items
const impMk = lines => { const w = []; lines.forEach((ln, i) => { let x = 10; ln.split('  ').forEach(t => { t.split(' ').forEach(tok => { w.push({ t: tok, l: x, r: x + tok.length * 8, t0: 100 + i * 30, b: 120 + i * 30 }); x += tok.length * 8 + 6; }); x += 30; }); }); return w; };
const impWords = impMk(['Item  Company  Qty  Price  Value  Batch',
  'FiSH baby Clean wipes Perfume Free * 1  Hikma  10  2,000  20,000  A1  2029/03',
  'Sample Retail 500mg * 20 tab  Sawa  4  14,000  56,000  B2',
  'Dates Syrup * 1  Sawa  3  3,000  9,000',
  'Unknownol 99mg * 10 tab  Q  1  5,000  5,000  K',
  'Label Price 1g * 1  Q  2  5,000  10,000  2028/06',
  'Delivery 12 x',
  'المجموع  20  100,000']);
const impNone = impMk(['Page 1 of 1', 'Thank you']);
const impMap = { 'dates syrup|1': { pid: 3, n: 'Sample Two Dates Syrup', c: 2, ts: 1766000000000 } };
const suppliers = [{ id: 's1000000001', name: 'Sample Store', phone: '0000', _su: 1 }];
const ledger = [{ id: 'y1', kind: 'pay', supplier: 'Sample Store', gross: 2000, net: 2000, date: '2026-12-10', ts: at('2026-12-10'), by: 'المدير', _su: 2 },
  // «السجلات» (29/12): a general return with its credit note, an unrecovered one
  // taken off this month, and November closed
  { id: 'r1', kind: 'ret', mode: 'net', listId: '', listNo: '', supplier: 'Sample Store', amount: 1500, reason: 'تالف', cnNo: 'CN-7', cnDate: '2026-12-19', date: '2026-12-18', createdTs: at('2026-12-18'), items: [], _su: 3 },
  { id: 'r2', kind: 'ret', mode: 'unrec', listId: '', listNo: '', supplier: 'مذخر تجريبي', amount: 2500, reason: 'قريب الانتهاء', deductMonth: '2026-12', date: '2026-11-20', createdTs: at('2026-11-20'), items: [], _su: 4 },
  { id: 'close-2026-11', kind: 'close', month: '2026-11', date: '2026-12-01', createdTs: at('2026-12-01'), _su: 5 },
  // «المردود للمذاخر» (29/12): a return on list A-102, its stock taken out, late for its credit note
  { id: 'r3', kind: 'ret', mode: 'net', listId: 'pu000002', listNo: 'A-102', supplier: 'Sample Store', amount: 4000, reason: 'خطأ في الطلبية', note: 'أُرجعت مع المندوب', cnNo: '', cnDate: '', stmt: true, stockOut: true, deductMonth: '', date: '2026-11-25', createdTs: at('2026-11-25'),
    items: [{ pid: 2, name: 'Sample Retail 500mg', qty: 1, cost: 4000, bq: 0 }], _su: 6 },
  // «التسديد والحسابات» (29/12): receipts from the accounts, payments to the suppliers with a discount
  { id: 'v1', kind: 'recv', no: 'R-101', amount: 500000, note: 'دفعة كانون الأول', stmt: true, date: '2026-12-05', createdTs: at('2026-12-05'), _su: 7 },
  { id: 'v2', kind: 'recv', no: 'R-102', amount: 250000, note: '', date: '2026-12-20', createdTs: at('2026-12-20'), _su: 8 },
  { id: 'v3', kind: 'recv', no: 'R-099', amount: 300000, note: '', date: '2026-11-15', createdTs: at('2026-11-15'), _su: 9 },
  { id: 'y2', kind: 'pay', supplier: 'مذخر تجريبي', gross: 102040, pct: 2, disc: 2040, net: 100000, by: 'accounts', no: 'Q-55', note: 'كشف تشرين الثاني', stmt: true, date: '2026-12-12', createdTs: at('2026-12-12'), _su: 10 },
  // «البونص» (30/12): a representative's gift, an old imported request with no date, an imported bonus not linked
  { id: 'q1', kind: 'breq', name: 'Sample Retail 500mg', company: 'Sample Co', qty: 2, sale: 12000, expiry: '2028-06', supplier: 'مذخر تجريبي', listNo: 'A-106', date: '2026-12-14', rep: 'أحمد', received: '', stockAdd: false, pid: 2, createdTs: at('2026-12-14'), _su: 12 },
  { id: 'q2', kind: 'breq', imp: true, name: 'Old Imported Item', company: '', qty: 5, sale: 0, expiry: '', supplier: '', listNo: '', date: '', rep: 'علي', received: '', createdTs: at('2026-10-01'), _su: 13 },
  { id: 'm1', kind: 'bimp', imp: true, name: 'Sample Expired Cream', qty: 1, sale: 1500, supplier: '', rep: 'سامر', linkNo: '', date: '2026-12-03', createdTs: at('2026-12-03'), _su: 14 },
  // «سجل ربط البونص» (30/12): imported bonus not linked, one linked to list A-101, one with no date
  { id: 'm2', kind: 'bimp', imp: true, name: 'Sample Retail 500mg', qty: 2, sale: 9000, expiry: '2028-03', supplier: 'Sample Store', rep: '', linkRid: '', linkNo: '', date: '2026-12-18', createdTs: at('2026-12-18'), _su: 15 },
  { id: 'm3', kind: 'bimp', imp: true, name: 'FiSH baby Clean wipes Perfume Free', qty: 1, sale: 0, supplier: 'Sample Store', rep: '', linkRid: 'pu000001', linkNo: 'A-101', linkSup: 'Sample Store', date: '2026-12-21', createdTs: at('2026-12-21'), _su: 16 },
  { id: 'm4', kind: 'bimp', imp: true, name: 'Old Imported Bonus', qty: 6, sale: 0, supplier: 'مذخر تجريبي', rep: '', linkRid: '', linkNo: '', date: '', createdTs: at('2026-10-02'), _su: 17 },
  { id: 'y3', kind: 'pay', supplier: 'Sample Store', gross: 50000, pct: '', disc: 0, net: 50000, by: 'me', no: '', note: '', stmt: false, date: '2026-11-30', createdTs: at('2026-11-30'), _su: 11 }];
// «المصروفات» (the app's states cx_*): this month's, one of an earlier month, the
// owner's withdrawal, and a deleted one
const costExpenses = [
  { id: 'exa6', date: '2026-10-01', cat: 'إيجار', amount: 750000, note: '', type: '', by: 'المدير', ts: at('2026-10-01'), upd: at('2026-10-01'), _su: 75 },
  { id: 'exa7', date: '2026-11-01', cat: 'إيجار', amount: 750000, note: '', type: '', by: 'المدير', ts: at('2026-11-01'), upd: at('2026-11-01'), _su: 76 },
  { id: 'exa1', date: '2026-12-01', cat: 'إيجار', amount: 750000, note: 'إيجار كانون الأول', type: '', by: 'المدير', ts: at('2026-12-01'), upd: at('2026-12-01'), _su: 70 },
  { id: 'exa2', date: '2026-12-08', cat: 'كهرباء وماء', amount: 85000, note: '', type: '', by: 'المدير', ts: at('2026-12-08'), upd: at('2026-12-08'), _su: 71 },
  { id: 'exa3', date: '2026-12-15', cat: 'سحوبات المالك', amount: 200000, note: 'سحب شخصي', type: '', by: 'المدير', ts: at('2026-12-15'), upd: at('2026-12-15'), _su: 72 },
  { id: 'exa4', date: '2026-11-05', cat: 'صيانة', amount: 40000, note: 'تصليح المكيف', type: 'var', by: 'المدير', ts: at('2026-11-05'), upd: at('2026-11-05'), _su: 73 },
  { id: 'exa5', date: '2026-12-09', cat: 'أخرى', amount: 5000, note: '', type: '', by: 'المدير', del: true, ts: at('2026-12-09'), upd: at('2026-12-10'), _su: 74 }];
const data = { products: S.products, stock: S.stock, cost: S.cost, OWNER: S.OWNER, SELLER: S.SELLER, NOW: S.NOW, invoices, purchases, suppliers, ledger, unifyLists, xferLedger, expLedger, finLedger, costExpenses, impWords, impNone, impMap,
  // w400 is pictured only for the states of the gate (names below)
  sizes: S.sizes, gated: '^(bill_|head_|in_|lg_|hb_|rt_|py_|bn_|gf_|bl_|un_|xf_|ex_|sm_|dt_|pl_|sp_|im_|st_|it_|ie_)' };
module.exports = data;
// node data.js  →  data.json, read by the app's side
if (require.main === module) require('fs').writeFileSync(__dirname + '/data.json', JSON.stringify(data, null, 1) + '\n');

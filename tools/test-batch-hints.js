const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => { const o = {}; userRole = 'owner';
    // 1) تلميح مرتجع بسعر: يرجع للدفعة المسعّرة نفسها لا لدفعة بلا سعر
    const q = { qty: 6, loose: 0, subCount: 0, bt: { '2027_03': { q: 4 } }, _badd: [{ e: '2027-06', pr: 13750, q: 2, l: 0 }] };
    o.hintBatches = getBatches(q);
    // قبل: دفعة 2027-06 بلا سعر. بعد: بالسعر 13750
    // 2) استرجاع الدفعات عند فشل الحفظ
    const P = { id: 990001, name: 'BtRb', price: 15000, qty: 6, loose: 0, subCount: 0, bt: { '2027_03': { q: 4 }, '2027_06~13750': { q: 2 } }, expiryDates: ['2027-03', '2027-06'], expiryDate: '2027-03' };
    const snap = btSnapOf(P); const before = JSON.stringify(P.bt);
    P.qty = 5; P._badd = [{ e: '2027-06', pr: 13750, q: -1 }]; btPrepare({ p: P }); o.mutated = JSON.stringify(P.bt) !== before;
    btBack(P, snap); o.restored = JSON.stringify(P.bt) === before && P.expiryDates.length === 2;
    // 3) إلغاء فاتورة وفشل الحفظ: تعود الدفعات
    products.push(P); P.qty = 5; P.bt = { '2027_03': { q: 4 }, '2027_06~13750': { q: 1 } }; delete P._badd;
    const B = { id: 'tb1', no: 'T1', issued: true, deducted: true, deductedLines: [{ pid: 990001, n: 1, unit: 'pack', exp: '2027-06', pr: 13750 }], items: [], cancelled: false };
    window.writesAllowed = () => true; window.invCanOwn = () => true; window.invFresh = async () => null;
    window.saveProductsDelta = async es => { es.forEach(e => btPrepare(e)); return false; };
    const sw = Swal.fire; Swal.fire = async () => ({ isConfirmed: true }); const fnName = typeof cancelInvoice === 'function' ? 'cancelInvoice' : null; o.fn = fnName;
    if (fnName) { const pre = JSON.stringify(P.bt); await cancelInvoice(B); o.cancelRolledBack = JSON.stringify(P.bt) === pre && P.qty === 5; o.afterBt = P.bt; }
    Swal.fire = sw;
    // 4) حقل السعر في نافذة البيع: دفعة مسعّرة
    const Q = { id: 990002, name: 'PrF', price: 15000, qty: 5, loose: 0, subCount: 0, bt: { '2027_06~13750': { q: 5 } }, expiryDates: ['2027-06'], expiryDate: '2027-06', barcodes: [] }; products.push(Q);
    initBillEditor(); bill = emptyInvoice(); spOpen(990002, {}); await new Promise(r => setTimeout(r, 200));
    const inp = document.querySelector('#spCard .sp-price'); o.priceField = inp ? { ro: inp.readOnly, val: inp.value } : null;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) process.exitCode = 1; };
  ok('return hint keeps batch price (edit invoice)', r.hintBatches.length === 2 && r.hintBatches[1].pr === 13750 && r.hintBatches[0].q === 4);
  ok('btBack restores batches after failed save', r.mutated && r.restored);
  ok('cancel invoice with failed save restores batches', r.cancelRolledBack);
  ok('sale popup shows batch price (readonly) when all rows priced', r.priceField && r.priceField.ro && r.priceField.val === '13750');
  ok('no page errors', !errs.length); await b.close(); })();

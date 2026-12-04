// دورة كاملة: بيع علبة + بيع أجزاء + بيع آجل ثم إلغاء: المخزن يرجع كما كان، والإلغاء المكرر لا يرجّع مرتين
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; window.cloudReady = () => false; window.writesAllowed = () => true;
    window.Swal.fire = () => Promise.resolve({ isConfirmed: true, value: '' });
    window.saveProductsDelta = async (en, op) => { if (op) op.committed = Promise.resolve(); return true; };
    window.renderAll = () => { };
    products.push({ id: 99001, name: 'T1 Pack', price: 1000, qty: 10, loose: 0 }, { id: 99002, name: 'T2 Retail', price: 5000, qty: 5, loose: 0, subCount: 10, subPrice: 500, subType: 'Tablet' });
    const P1 = products.find(x => x.id === 99001), P2 = products.find(x => x.id === 99002);
    const out = {};
    const sell = async (items, paid) => { bill = emptyInvoice(); bill.items = items; bill.customer = 'Z'; bill.paid = paid == null ? '' : String(paid); writeInvoiceFields(); await issueInvoice(false, true); return bill; };
    const b1 = await sell([{ pid: 99001, name: 'T1 Pack', qty: 3, price: 1000, unit: 'pack' }], 1000);
    out.afterSell1 = P1.qty; out.rem1 = invRemaining(b1);
    const b2 = await sell([{ pid: 99002, name: 'T2 Retail', qty: 4, price: 500, unit: 'part', partType: 'Tablet' }]);
    out.afterSell2 = [P2.qty, P2.loose];
    await cancelInvoice(b1); out.afterCancel1 = P1.qty; out.cancelled1 = b1.cancelled;
    await cancelInvoice(b1); out.afterCancel1Again = P1.qty;
    await cancelInvoice(b2); out.afterCancel2 = [P2.qty, P2.loose];
    return out; });
  console.log(JSON.stringify(r));
  const ok = r.afterSell1 === 7 && r.rem1 === 2000 && r.afterSell2[0] === 4 && r.afterSell2[1] === 6 && r.afterCancel1 === 10 && r.cancelled1 && r.afterCancel1Again === 10 && r.afterCancel2[0] === 5 && r.afterCancel2[1] === 0 && !errs.length;
  console.log(ok ? 'PASS sale/cancel cycle restores stock' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

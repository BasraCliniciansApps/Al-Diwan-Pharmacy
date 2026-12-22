// الأمانات: إرجاع جزئي وتسوية بمبلغ جزئية وبمواد (وارد) والتراجع، مع المخزن ومفاتيح عدم التكرار
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; const o = {};
    const keys = []; window.saveProductsDelta = async (l, op) => { keys.push(op && op.key); return true; }; window.writesAllowed = () => true;
    const P = { id: 501, name: 'ALLIENDO', qty: 7, loose: 0, price: 1000 }; products.push(P);
    const rec = { id: 'L1', type: 'loan', person: 'د. عبد الله', rep: 'm', company: 'co', pid: 501, item: 'ALLIENDO', mode: 'amount', qty: 3, loose: 0, amount: 37000, date: '2026-12-01', status: 'open', stockOut: true, cyc: 0 };
    fuAll = [rec]; fuStore && fuStore();
    // إرجاع جزئي: 1 علبة
    await fuLoanDo('L1', { kind: 'return', qty: 1, loose: 0 }); let x = fuAll.find(y => y.id === 'L1');
    o.ret = x.status === 'open' && fuRem(x).qty === 2 && P.qty === 8 && keys.length === 1 && /:ev:/.test(keys[0]);
    // تسوية بمبلغ جزئية: 1 علبة بـ 12000
    await fuLoanDo('L1', { kind: 'cash', qty: 1, loose: 0, amount: 12000 }); x = fuAll.find(y => y.id === 'L1');
    o.cash1 = x.status === 'open' && fuRem(x).qty === 1 && P.qty === 8 && fuEvents(x).length === 2;
    // التسوية الأخيرة بمواد: تُفتح شاشة الوارد بشراء نقدي ووسم الربط
    const prev = pu = { items: [{ pid: 9 }], supplier: 'old' }; fuOpenFlag = false; await fuLoanItems(x, { kind: 'items', qty: 1, loose: 0, note: '' });
    o.items = !!document.getElementById('fuLnOv') && !!document.querySelector('#fuLnBody #puPane-new') && pu.cash === true && pu.supplier === 'co' && pu.fuLoan.id === 'L1' && pu.fuLoan.qty === 1 && document.body.classList.contains('pu-loan');
    const fl = pu.fuLoan; await fuLnClose(true); o.undock = !document.getElementById('fuLnOv') && !!document.querySelector('#purchView #puPane-new') && pu === prev && !document.body.classList.contains('pu-loan');
    pu = { items: [], fuLoan: fl };
    await fuLoanFromPurchase({ id: 'pu9', no: 'AMN-1', fuLoan: pu.fuLoan, items: [] }); x = fuAll.find(y => y.id === 'L1');
    o.done = x.status === 'settled' && fuRem(x).qty === 0 && /مواد/.test(x.settle) && /مبلغ/.test(x.settle) && fuEvents(x)[2].puNo === 'AMN-1';
    await fuLoanFromPurchase({ id: 'pu9', no: 'AMN-1', fuLoan: { id: 'L1', qty: 1, loose: 0 } }); o.once = fuEvents(fuAll.find(y => y.id === 'L1')).length === 3;
    // التراجع: آخر عملية مواد لا تُلغى من هنا
    window.Swal = Object.assign(window.Swal, { fire: async () => ({ isConfirmed: true }) }); await fuLoanUndo('L1'); o.noUndoItems = fuEvents(fuAll.find(y => y.id === 'L1')).length === 3;
    // التراجع عن إرجاع: تُخصم الكمية ثانية
    const rec2 = { id: 'L2', type: 'loan', person: 'p', pid: 501, item: 'ALLIENDO', mode: 'item', qty: 2, loose: 0, date: '2026-12-01', status: 'open', stockOut: true, cyc: 0 }; fuAll.push(rec2);
    P.qty = 5; await fuLoanDo('L2', { kind: 'return', qty: 2, loose: 0 }); let y2 = fuAll.find(y => y.id === 'L2'); o.ret2 = y2.status === 'returned' && P.qty === 7;
    await fuLoanUndo('L2'); y2 = fuAll.find(y => y.id === 'L2'); o.undo = y2.status === 'open' && fuRem(y2).qty === 2 && P.qty === 5 && fuEvents(y2).length === 0;
    // مبلغ فقط بلا كمية: تسوية واحدة تغلق
    fuAll.push({ id: 'L3', type: 'loan', person: 'q', mode: 'amount', qty: 0, loose: 0, amount: 5000, date: '2026-12-01', status: 'open' });
    await fuLoanDo('L3', { kind: 'cash', qty: 0, loose: 0, amount: 5000 }); o.amtOnly = fuAll.find(y => y.id === 'L3').status === 'settled';
    // تفاصيل البطاقة لا تنكسر
    o.html = fuCardHtml(fuAll.find(y => y.id === 'L1')).length > 50;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('partial return restores stock with unique key', r.ret); ok('partial cash settlement keeps record open', r.cash1); ok('items settlement docks purchase pane in dialog (cash, tagged)', r.items); ok('closing restores pane and previous draft', r.undock);
  ok('purchase save closes record as settled', r.done && r.once); ok('items settlement not undoable here', r.noUndoItems); ok('full return then undo re-deducts', r.ret2 && r.undo); ok('amount-only record closes on one settlement', r.amtOnly);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 800 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; window.__invRec = false; currentUser = currentUser || { uid: 'tst' };
    products.push({ id: 777001, name: 'Crestor 20mg', price: 1000, qty: 1, loose: 0 }); const P = products[products.length - 1];
    const snap = { id: 'rt1', no: 'T-9001', issued: true, issuedAt: '2026-11-29', issuedTs: new Date().toISOString(), deducted: true, deductedLines: [], items: [{ pid: 777001, name: 'Crestor 20mg', qty: 1, price: 1000 }], total: 1000 };
    const J = (x) => lsSet('diwanIssuing', JSON.stringify(Object.assign({ v: 1, bill: snap, ents: [{ pid: 777001, dq: -1, dl: 0, tq: 0, tl: 0 }] }, x || {})));
    let calls = 0; window.saveProductsDelta = async () => { calls++; return true; };
    J(); await invRecoverIssuing(); out.c1 = { calls, saved: billAll.some(x => x.id === 'rt1'), cleared: lsGet('diwanIssuing') == null, qty: P.qty };
    // الفاتورة محفوظة والدفتر باقٍ (الإرسال لم يتأكد): يعيد الإرسال مرة بنفس المفتاح ثم يمسح
    calls = 0; J(); window.__invRec = false; await invRecoverIssuing(); out.c2 = { calls, cleared: lsGet('diwanIssuing') == null };
    // الإصدار لا ينتظر سحابة بطيئة
    window.saveProductsDelta = () => new Promise(r => setTimeout(() => r(true), 3000));
    bill = emptyInvoice(); P.qty = 5; bill.items = [{ pid: 777001, name: 'Crestor 20mg', qty: 1, price: 1000, unit: 'pack' }];
    const t0 = performance.now(); await issueInvoice(false, true); out.c3 = { ms: Math.round(performance.now() - t0), issued: bill.issued, inList: billAll.some(x => x.id === bill.id), qtyNow: P.qty, journalDuring: !!lsGet('diwanIssuing') };
    await new Promise(r => setTimeout(r, 3300)); out.c3.journalAfter = lsGet('diwanIssuing') == null;
    // فشل الإرسال: الفاتورة تبقى والدفتر يعيد، وبعد 3 محاولات يتوقف ويعلّم الفاتورة
    window.saveProductsDelta = async () => false; bill = emptyInvoice(); P.qty = 5; bill.items = [{ pid: 777001, name: 'Crestor 20mg', qty: 1, price: 1000, unit: 'pack' }];
    await issueInvoice(false, true); const id = bill.id; await new Promise(r => setTimeout(r, 100));
    out.c4 = { issued: bill.issued, tries1: (JSON.parse(lsGet('diwanIssuing') || '{}')).tries };
    for (let i = 0; i < 4; i++) { window.__invRec = false; await invRecoverIssuing(); }
    out.c4.cleared = lsGet('diwanIssuing') == null; out.c4.flagged = !!(billAll.find(x => x.id === id) || {}).deductFailed;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

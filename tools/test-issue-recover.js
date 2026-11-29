const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 800 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; window.__invRec = false;
    products.push({ id: 777001, name: 'Crestor 20mg', price: 1000, qty: 1, loose: 0 }); const P = products[products.length - 1];
    // حالة 1: انقطاع بعد الخصم وقبل حفظ الفاتورة: الدفتر موجود والفاتورة غير محفوظة
    const snap = { id: 'rt1', no: 'T-9001', issued: true, issuedAt: '2026-11-29', issuedTs: new Date().toISOString(), deducted: true, deductedLines: [], items: [{ pid: 777001, name: 'Crestor 20mg', qty: 1, price: 1000 }], total: 1000 };
    lsSet('diwanIssuing', JSON.stringify({ v: 1, bill: snap, ents: [{ pid: 777001, dq: -1, dl: 0, tq: 0, tl: 0 }] }));
    let calls = []; window.saveProductsDelta = async (ents, op) => { calls.push({ n: ents.length, dq: ents[0].dq, key: op.key }); return true; };
    window.eval && 0; currentUser = currentUser || { uid: 'tst' };
    await invRecoverIssuing();
    out.calls = calls; out.qtyAfter = P.qty; out.saved = billAll.some(x => x.id === 'rt1'); out.journalCleared = lsGet('diwanIssuing') == null;
    // حالة 2: الفاتورة محفوظة أصلاً: لا خصم مكرر
    lsSet('diwanIssuing', JSON.stringify({ v: 1, bill: snap, ents: [{ pid: 777001, dq: -1, dl: 0, tq: 0, tl: 0 }] })); calls.length = 0; window.__invRec = false;
    await invRecoverIssuing(); out.calls2 = calls.length; out.journalCleared2 = lsGet('diwanIssuing') == null;
    // حالة 3: الإصدار نفسه يكتب الدفتر قبل الخصم ويمسحه عند فشل الخصم
    let seen = null; window.saveProductsDelta = async () => { seen = lsGet('diwanIssuing'); return false; };
    bill = emptyInvoice(); P.qty = 5; bill.items = [{ pid: 777001, name: 'Crestor 20mg', qty: 1, price: 1000, unit: 'pack' }];
    try { await issueInvoice(false, true); } catch (e) { out.err = String(e).slice(0, 120); }
    out.journalDuring = !!seen; out.journalAfterFail = lsGet('diwanIssuing') == null; out.qtyAfterFail = P.qty;
    return out; });
  console.log(JSON.stringify(r, null, 1)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

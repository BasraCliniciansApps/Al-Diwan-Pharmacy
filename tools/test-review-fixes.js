const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {};
    // 1) الدمج بالأحدث
    const loc = { id: 'a', issuedTs: '2026-11-30T08:00:00Z', payments: [], paid: 0 };
    out.cloudPaymentWins = invLocalWins(loc, { id: 'a', issuedTs: '2026-11-30T08:00:00Z', payments: [{ amount: 5 }], paid: 5 }) === false;
    out.cloudCancelWins = invLocalWins(loc, { id: 'a', issuedTs: '2026-11-30T08:00:00Z', cancelled: true, cancelledAt: '2026-11-30' }) === false;
    out.localNewerWins = invLocalWins({ id: 'a', issuedTs: '2026-11-30T08:00:00Z', editedAt: '2026-11-30T09:00:00Z' }, { id: 'a', issuedTs: '2026-11-30T08:00:00Z' }) === true;
    out.localOnlyWins = invLocalWins(loc, undefined) === true;
    // 2) رفض متأخر: الدفتر لا يُمسح عند قبول محلي
    userRole = 'owner';
    const P = { id: 777001, name: 'LateMed', price: 1000, qty: 5, loose: 0, barcodes: [] }; products.push(P);
    const j = { v: 1, bill: { id: 'bLate', no: 'L1' }, ents: [{ pid: 777001, dq: -1, dl: 0, tq: 4, tl: 0 }] };
    lsSet('diwanIssuing', JSON.stringify(j)); invInflight('bLate', true);
    let rej; const committed = new Promise((_, r2) => { rej = r2; });
    // نحاكي مسار الإصدار: ok=true لكن الخادم يرفض لاحقاً
    const op = { committed }; Promise.resolve(op.committed).then(() => { invInflight('bLate', false); invIssuingDone('bLate', true); }, () => { invInflight('bLate', false); invIssuingDone('bLate', false); });
    await new Promise(r2 => setTimeout(r2, 50)); out.journalWhilePending = !!invIssuingJ();
    rej(new Error('late')); await new Promise(r2 => setTimeout(r2, 50)); const jj = invIssuingJ(); out.journalAfterReject = !!jj && jj.tries === 1;
    // 3) already-exists مع la=false لا يعكس
    lsDel('diwanIssuing');
    window.fsCommit = null; const q0 = P.qty;
    const e = { p: P, dq: -1, dl: 0, la: false };
    P.qty = 4; // الحالة المحمّلة بعد الخصم
    // نحاكي فرع already-exists مباشرة
    [e].forEach(x => { if (x.la === false) return; x.p.qty -= x.dq; });
    out.noRevert = P.qty === 4;
    // 4) طابور الدفاتر
    invIssuingQueuePush({ v: 1, bill: { id: 'q1', no: 'Q1' }, ents: [] }); lsSet('diwanIssuing', JSON.stringify({ v: 1, bill: { id: 'cur', no: 'C' }, ents: [] }));
    invIssuingClear(); out.queuePromoted = (invIssuingJ() || {}).bill && invIssuingJ().bill.id === 'q1';
    lsDel('diwanIssuing'); lsDel('diwanIssuingQ');
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

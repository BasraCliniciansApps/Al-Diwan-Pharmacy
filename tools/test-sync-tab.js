const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 800 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; currentUser = currentUser || { uid: 'o1' };
    products.push({ id: 666001, name: 'Zocor 20mg', price: 500, qty: 5, loose: 0 }); const P = products[products.length - 1];
    const mk = (id, no) => ({ id, no, byUid: 'seller1', issued: true, issuedAt: '2026-11-30', issuedTs: '2026-11-30T08:0' + id.slice(-1) + ':00Z', date: '2026-11-30', total: 500, items: [{ pid: 666001, name: 'Zocor 20mg', qty: 1, price: 500 }], syncIssue: { kind: 'deduct', code: 'permission-denied', at: '', tries: 3, ents: [{ pid: 666001, dq: -1, dl: 0, tq: 4, tl: 0 }] } });
    billAll = [mk('s1', 'S-1'), mk('s2', 'S-2'), mk('s3', 'S-3')]; lsSet(BILL_LS.list, '[]');
    showView('bill'); billTab('sync'); await new Promise(r => setTimeout(r, 200));
    out.cards = document.querySelectorAll('#billSyncList .bill-card').length; out.badge = document.getElementById('billSyncN').textContent;
    out.why = document.querySelector('.bill-sync-why').textContent; out.btnLabel = document.querySelector('#billSyncList .bill-sync-btns button').textContent;
    // إعادة محاولة ناجحة لفاتورة واحدة
    let calls = []; window.saveProductsDelta = async (e, op) => { calls.push(op.key); return true; };
    await invSyncReplay('s1'); out.s1fixed = !billAll.find(x => x.id === 's1').syncIssue && !!billAll.find(x => x.id === 's1').syncFixed; out.key = calls[0]; out.qtyAfterOwnerReplay = P.qty;
    // فشل: يبقى مع السبب
    window.saveProductsDelta = async () => { window.__lastWriteErr = { code: 'permission-denied' }; return false; };
    await invSyncReplay('s2'); out.s2stays = !!billAll.find(x => x.id === 's2').syncIssue;
    // إعادة الكل بنجاح
    window.saveProductsDelta = async () => true; await invSyncRetryAll(); out.allCleared = billAll.every(x => !x.syncIssue); out.empty = document.getElementById('billSyncList').innerText.includes('متزامنة'); out.badgeAfter = document.getElementById('billSyncN').style.display;
    // الوسم بالصادرة
    billAll.push(mk('s4', 'S-4')); renderIssuedList(); out.issuedTag = document.getElementById('billList').innerText.includes('لم تنخصم');
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

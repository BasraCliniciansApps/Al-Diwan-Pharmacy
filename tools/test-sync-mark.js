// المزامنة اليدوية الناجحة تُسجَّل (آخر مزامنة) + تسوية فواتير المستخدم المحذوفة من جهاز آخر عبر invReconcileOwn
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {};
    // 1) invReconcileOwn
    userRole = 'staff'; window.cloudReady = () => true; window.can = k => k === 'sell' || k === 'customers';   // ليس «فواتيري فقط»
    const mk = (id, uid) => ({ id, no: 'N' + id, issued: true, issuedTs: '2026-12-13T10:00:00.000Z', date: '2026-12-13', byUid: uid, items: [], total: 1 });
    const A = mk('A', 'me'), C = mk('C', 'me');
    localStorage.setItem(BILL_LS.list, JSON.stringify([A, C])); localStorage.setItem(INV_SENT_K, JSON.stringify({ A: invSig(A), C: invSig(C) }));
    window.__actAs = { uid: 'me' };
    window.invOwnCloud = async () => ({ metadata: { fromCache: false }, forEach(fn) { fn({ data: () => C }); } });
    out.n = await invReconcileOwn(); out.list = JSON.parse(localStorage.getItem(BILL_LS.list)).map(x => x.id).join('');
    window.invOwnCloud = async () => ({ metadata: { fromCache: true }, forEach() {} }); out.n2 = await invReconcileOwn();   // من الكاش: لا إزالة
    out.list2 = JSON.parse(localStorage.getItem(BILL_LS.list)).map(x => x.id).join('');
    // 2) syncNow يسجّل النجاح
    isFirebaseReady = true; window.LAN = null; usagePaused = ''; window.usageResume = async () => {}; window.syncLocalRecords = async () => 0;
    try { db = { waitForPendingWrites: async () => {} }; } catch (e) { out.dberr = String(e); } pendingOps = 0; window.puLoad = async () => {}; window.lgLoad = async () => {}; window.loadInvoices = async () => {}; window.invCheckUnsent = async () => {};
    userRole = 'owner'; const old = new Date(Date.now() - 25 * 60000).toISOString(); lastSyncAt = old;
    out.state = [typeof db, isFirebaseReady, typeof syncNow]; await syncNow(); out.marked = lastSyncAt !== old && (Date.now() - Date.parse(lastSyncAt)) < 20000;
    lastSyncAt = old; window.loadInvoices = async () => { throw new Error('fail'); }; await syncNow(); out.notMarkedOnFail = lastSyncAt === old;
    return out; });
  console.log(JSON.stringify(r));
  const ok = r.n === 1 && r.list === 'C' && r.n2 === 0 && r.list2 === 'C' && r.marked && r.notMarkedOnFail && !errs.length;
  console.log(ok ? 'PASS reconcile' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

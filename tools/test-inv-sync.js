// مزامنة الفواتير: حذف ناعم يصل الأجهزة ولا يُحيا، تسديد جهازين بمعرّفات بلا ضياع ولا تكرار، طلب حذف بموافقة المدير
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none';
    // ---- فايرستور وهمي ----
    const cloud = {}, writes = [];
    window.firebase = { firestore: { FieldValue: { arrayUnion: (...a) => ({ _au: a }), increment: n => ({ _inc: n }), serverTimestamp: () => ({ _ts: 1 }) }, Timestamp: { fromMillis: m => m } } };
    const apply = (cur, f) => { const d = Object.assign({}, cur); Object.keys(f).forEach(k => { const v = f[k]; if (v && v._au) { const a = (d[k] || []).slice(); v._au.forEach(x => { if (!a.some(y => JSON.stringify(y) === JSON.stringify(x))) a.push(x); }); d[k] = a; } else if (v && v._inc !== undefined) d[k] = (Number(d[k]) || 0) + v._inc; else if (v && v._ts) d[k] = 1; else d[k] = v; }); return d; };
    let snapCb = null; db = { collection: () => ({ where: () => ({ onSnapshot: (cb) => { snapCb = cb; return () => { snapCb = null; }; } }), doc: id => ({ update: f => { writes.push({ id, f }); if (!cloud[id]) return Promise.reject({ code: 'not-found' }); cloud[id] = apply(cloud[id], f); return Promise.resolve(); }, set: (d) => { cloud[id] = apply({}, d); return Promise.resolve(); }, get: () => Promise.resolve({ exists: !!cloud[id], data: () => cloud[id] }) }) }), waitForPendingWrites: () => Promise.resolve() };
    isFirebaseReady = true; currentUser = { uid: 'mgr' }; window.cloudReady = () => true; window.persistenceOn = true;
    Object.defineProperty(navigator, 'onLine', { value: true, configurable: true });
    localStorage.removeItem(INV_TOMB_K); localStorage.removeItem(INV_PAYQ_K);
    const mk = (id, extra) => Object.assign({ id, no: 'N' + id, issued: true, issuedAt: '2026-12-20', issuedTs: '2026-12-20T10:00:00.000Z', date: '2026-12-20', items: [{ qty: 1, price: 1000 }], paid: 0, payments: [], byUid: 'u1' }, extra || {});
    // 1) تسديد من جهازين بنفس اللحظة: الدفعتان تبقيان والمجموع صحيح
    cloud.A = mk('A'); const pA = invNewPay(300), pB = invNewPay(200);
    await Promise.all([invPayPush('A', pA), invPayPush('A', pB)]);
    o.paySum = cloud.A.paid === 500 && cloud.A.payments.length === 2;
    // لا يعاد إرسال دفعة وصلت: الطابور ينظَّف بلا كتابة جديدة
    invPayQSet([{ id: 'A', pay: pA }]); writes.length = 0; await invPayRetry();
    o.noDup = writes.length === 0 && invPayQ().length === 0 && cloud.A.paid === 500;
    // دفعة لم تصل: تُرسل مرة واحدة فقط
    const pC = invNewPay(100); invPayQSet([{ id: 'A', pay: pC }]); writes.length = 0; await invPayRetry(); await invPayRetry();
    o.retryOnce = cloud.A.paid === 600 && cloud.A.payments.length === 3 && writes.length === 1 && invPayQ().length === 0;
    // 2) دمج دفعة معلّقة مع نسخة السحابة (لا تُفقد ولا تُحسب مرتين)
    const pD = invNewPay(50), cdoc = mk('M', { paid: 100, payments: [{ pid: 'x', amount: 100 }] });
    invPayQSet([{ id: 'M', pay: pD }]); let map = new Map(); invCloudApply(map, cdoc);
    o.mergePend = map.get('M').paid === 150 && map.get('M').payments.length === 2;
    const cdoc2 = mk('M', { paid: 150, payments: [{ pid: 'x', amount: 100 }, pD] }); map = new Map(); invCloudApply(map, cdoc2);
    o.mergeNoDouble = map.get('M').paid === 150 && map.get('M').payments.length === 2; invPayQSet([]);
    // 3) وصول حذف من جهاز آخر: يُزال من كل النسخ ولا يعود
    const X = mk('X'); localStorage.setItem(BILL_LS.list, JSON.stringify([X])); localStorage.setItem(INV_CK, JSON.stringify([X])); billAll = [X]; map = new Map([['X', X]]);
    invCloudApply(map, Object.assign({}, X, { deleted: true, deletedAt: 't' }));
    o.killed = !map.has('X') && !JSON.parse(localStorage.getItem(BILL_LS.list)).length && !JSON.parse(localStorage.getItem(INV_CK)).length && !billAll.length && invTombHas('X');
    localStorage.setItem(BILL_LS.list, JSON.stringify([X])); invReMergeOwn(map); o.noResurrect = !map.has('X');
    cloud.X = mk('X', { deleted: true }); writes.length = 0; await saveInvoiceRecord(X); o.noWrite = writes.length === 0;
    const pl = await pushLocalInvoices().catch(() => -1); o.pushSkips = writes.length === 0;
    // 4) حذف المدير = حذف ناعم (update) لا delete
    userRole = 'owner'; const Y = mk('Y', { cancelled: true }); cloud.Y = Object.assign({}, Y); localStorage.setItem(BILL_LS.list, JSON.stringify([Y])); billAll = [Y];
    window.Swal = Object.assign(window.Swal || {}, { fire: async () => ({ isConfirmed: true }) }); try { billTab = () => {}; } catch (e) { /* تجاهل */ }
    writes.length = 0; await deleteInvoicePermanently('Y', true);
    o.softDel = cloud.Y.deleted === true && writes.length === 1 && writes[0].f.deleted === true && invTombHas('Y') && !billAll.some(x => x.id === 'Y');
    // 5) طلب حذف من مستخدم ثم موافقة المدير
    const Z = mk('Z', { cancelled: true }); cloud.Z = Object.assign({}, Z); userRole = 'seller'; currentUser = { uid: 'u2' };
    await invDelReqPush(Z); o.req = !!cloud.Z.delReq && cloud.Z.delReq.uid === 'u2' && !cloud.Z.deleted;
    userRole = 'owner'; billAll = [Object.assign({}, Z, { delReq: cloud.Z.delReq })]; localStorage.setItem(BILL_LS.list, JSON.stringify(billAll));
    o.bar = invDelReqs().length === 1 && invDelReqBar().includes('1');
    await invDelReqAct('Z', 'ok'); o.approved = cloud.Z.deleted === true && invTombHas('Z');
    // 6) حذف ناعم لفاتورة لم تصل السحابة: لا خطأ
    const Q = mk('Q', { cancelled: true }); const res = await invTombPush(Q); o.notFound = res === 'none';
    // 7) المستمع الحي: تعديل وحذف من جهاز آخر يصلان فوراً؛ وتعديلاتنا المعلّقة لا تُطبّق
    userRole = 'owner'; invTombMap(); localStorage.removeItem(INV_TOMB_K); localStorage.setItem('diwanCur_inv', String(Date.now())); localStorage.removeItem('diwanNoStamp');
    const L1 = mk('L1'), L2 = mk('L2'); billAll = [L1, L2]; localStorage.setItem(BILL_LS.list, '[]'); currentBillTab = 'none';
    o.started = invLiveEnsure() === true && typeof snapCb === 'function';
    const ts = n => ({ toMillis: () => n });
    const chg = (x, pend) => ({ type: 'modified', doc: { metadata: { hasPendingWrites: !!pend }, data: () => x } });
    snapCb({ docChanges: () => [chg(Object.assign({}, L1, { paid: 400, payments: [{ pid: 'q', amount: 400 }], _su: ts(Date.now() + 5000) })), chg(Object.assign({}, L2, { deleted: true, _su: ts(Date.now() + 6000) })), chg(Object.assign({}, mk('L3'), { _su: ts(1) }), true)] });
    await w(700);
    o.liveEdit = (billAll.find(x => x.id === 'L1') || {}).paid === 400; o.liveDel = !billAll.some(x => x.id === 'L2') && invTombHas('L2'); o.livePend = !billAll.some(x => x.id === 'L3');
    o.cursor = +localStorage.getItem('diwanCur_inv') > Date.now() + 4000;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('two-device payments both kept, sum correct', r.paySum); ok('delivered payment not re-sent', r.noDup); ok('undelivered payment sent exactly once', r.retryOnce);
  ok('pending payment merged into cloud copy', r.mergePend); ok('delivered pending payment not double counted', r.mergeNoDouble);
  ok('remote tombstone removes invoice from every local copy', r.killed); ok('tombstoned invoice is not resurrected by local merge', r.noResurrect);
  ok('save and push skip tombstoned invoices', r.noWrite && r.pushSkips); ok('manager delete is a soft delete (update)', r.softDel);
  ok('user delete request then manager approval', r.req && r.bar && r.approved); ok('deleting a never-uploaded invoice does not fail', r.notFound);
  ok('live listener starts after baseline', r.started); ok('live listener applies remote edit and delete', r.liveEdit && r.liveDel); ok('live listener ignores own pending writes', r.livePend); ok('live listener advances cursor', r.cursor);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

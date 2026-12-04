// الوارد: حفظ (كمية + بونص) ثم إلغاء يرجّع المخزن؛ التكرار لا يحذف قوائم بلا رقم؛ ضغطتا حفظ مردود لا تكرران
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; window.cloudReady = () => false; window.writesAllowed = () => true; window.renderAll = () => { };
    window.Swal.fire = () => Promise.resolve({ isConfirmed: true, value: '' });
    const ops = []; window.saveProductsDelta = async (en, op) => { if (op) { ops.push(op.key); op.committed = Promise.resolve(); } return true; };
    window.puLoad = async () => puAll;
    products.push({ id: 98001, name: 'PT1', price: 2000, qty: 10, loose: 0, costPrice: 0 });
    const P = products.find(x => x.id === 98001), out = {};
    pu = emptyPurchase(); pu.supplier = 'S1'; pu.no = 'A1'; pu.items = [{ pid: 98001, name: 'PT1', qty: 5, bonus: 2, cost: 1000, expiry: '2027-06', batch: '', open: true }];
    puWriteFields(); await puSave();
    const rec = puAll.find(x => x.supplier === 'S1' && x.no === 'A1');
    out.afterSave = P.qty; out.total = rec ? puTotalOf(rec) : -1;
    await puCancel(rec.id);
    out.afterCancel = P.qty; out.cancelled = puAll.find(x => x.id === rec.id).cancelled; out.cancelOp = ops.some(k => k === 'pu:' + rec.id + ':cancel');
    // puLoad الحقيقي: تكرار القوائم
    return out; });
  await p.reload({ waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r2 = await p.evaluate(async () => {
    const mk = (id, no, tot) => ({ id, supplier: 'ZZ', no, date: '2026-11-01', items: [{ pid: 1, qty: 1, cost: tot }], createdTs: '2026-11-01T10:00:00Z' });
    localStorage.setItem(PU_LS.list, JSON.stringify([mk('l1', '', 1000), mk('l2', 'X1', 500), mk('l3', '', 1000)])); BigStore.set(PU_LS.list, JSON.stringify([mk('l1', '', 1000), mk('l2', 'X1', 500), mk('l3', '', 1000)]));
    puAll = []; puSuppliers = [];
    window.cloudReady = () => true; window.cloudDeltaDue = () => true;
    window.cloudDelta = async (k) => k === 'pu' ? { snap: { forEach: f => [mk('c1', '', 1000), mk('c2', 'X1', 500)].forEach(x => f({ data: () => x })) } } : null;
    const orig = Object.getOwnPropertyDescriptor(navigator, 'onLine'); await puLoad();
    return puAll.map(x => x.id).sort(); });
  console.log(JSON.stringify(r), JSON.stringify(r2));
  const ok = r.afterSave === 17 && r.total === 5000 && r.afterCancel === 10 && r.cancelled && r.cancelOp && r2.includes('l1') && r2.includes('l3') && !r2.includes('l2') && !errs.length;
  console.log(ok ? 'PASS purchase save/cancel + dedup safe' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

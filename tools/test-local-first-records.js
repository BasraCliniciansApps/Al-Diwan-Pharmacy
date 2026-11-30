const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; window.cloudReady = () => true; Object.defineProperty(navigator, 'onLine', { get: () => true, configurable: true });
    window.Swal.fire = () => Promise.resolve({});
    let slow = true; window.fsSet = () => slow ? new Promise(r => setTimeout(r, 4000)) : Promise.reject(new Error('denied'));
    const t = async f => { const t0 = performance.now(); await f(); return Math.round(performance.now() - t0); };
    db = { collection: () => ({ doc: () => ({}) }) };
    const rec = { id: 'puT1', supplier: 'S', no: '1', date: '2026-11-30', items: [] };
    out.puMs = await t(() => puSaveRecord(rec)); out.puLocal = puAll.some(x => x.id === 'puT1');
    out.lgMs = await t(() => lgSave({ id: 'lgT1', kind: 'pay', amount: 5 })); out.lgLocal = lgAll.some(x => x.id === 'lgT1');
    out.supMs = await t(() => puSaveSupplierRec({ id: 'sT1', name: 'X' }));
    slow = false; localStorage.removeItem('diwanNeedsPush');
    await puSaveRecord({ id: 'puT2', supplier: 'S', no: '2', date: '2026-11-30', items: [] }); await new Promise(r => setTimeout(r, 100));
    out.flagOnFail = localStorage.getItem('diwanNeedsPush') === '1'; out.stillLocal = puAll.some(x => x.id === 'puT2');
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

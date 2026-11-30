const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner';
    // B1: قراءة سحابية قديمة => لا يُعتمد movesWm
    window.__bkCloud = { at: new Date(Date.now() - 60000).toISOString(), colls: {}, docs: {}, moves: [{ id: 'a', data: { ts: '2026-11-30T10:00:00.000Z' } }] };
    out.staleWmIgnored = buildFullBackup().movesWm === '';
    window.__bkCloud = { at: new Date().toISOString(), colls: {}, docs: {}, moves: [{ id: 'a', data: { ts: '2026-11-30T10:00:00.000Z' } }] };
    out.freshWm = buildFullBackup().movesWm === '2026-11-30T10:00:00.000Z'; window.__bkCloud = null;
    // B4: فاتورة غير محلية لكنها موجودة بالسحابة => لا تُضاف ولا يُكتب فوقها
    const realDb = db, written = [];
    db = { collection: n => ({ doc: id => ({ path: n + '/' + id, get: async () => ({ exists: id === 'inv-cloud' }) }) }) };
    window.cloudReady = () => true; Object.defineProperty(navigator, 'onLine', { value: true, configurable: true });
    const plan = [{ c: { coll: 'pharmacy_invoices', label: 'فاتورة', key: 'invoices' }, add: [{ id: 'inv-cloud' }, { id: 'inv-new' }], upd: [], keep: 0, total: 2 }];
    const sk = await bkDropCloudExisting(plan);
    out.b4 = sk === 1 && plan[0].add.length === 1 && plan[0].add[0].id === 'inv-new';
    db = realDb;
    // تحذير الحدود
    const keep = billAll; billAll = new Array(300).fill(0).map((_, i) => ({ id: 'i' + i }));
    out.limited = (buildFullBackup().limited || []).includes('الفواتير'); billAll = keep;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; currentUser = currentUser || { uid: 'x' };
    const sets = []; const mkBatch = () => ({ set: (ref, data, opts) => sets.push({ path: ref.path, data, opts }), commit: async () => { } });
    const realDb = db; db = { collection: n => ({ doc: id => ({ path: n + '/' + id }) }), batch: mkBatch };
    window.fv = () => ({ delete: () => ({ __del: 1 }) });
    // N1: موجود محلياً وبلا نسخة سحابية => لا كتابة إطلاقاً
    cloudPub = []; const P = products[0];
    await bkPushInfoOnly([{ id: P.id }], null, new Set([P.id])); out.n1NoWrite = sets.length === 0;
    // رفض الاسترجاع إذا لم تُحمَّل أصناف السحابة
    let title = ''; window.Swal.fire = async o => { title += ' | ' + (o && o.title || ''); return { isConfirmed: true }; };
    window.requireOnline = () => true; window.bkRefresh = async () => { }; window.pushToCloud = async () => { }; window.downloadFile = async () => { };
    const nm = P.name; await applyBackupData({ app: 'diwan-pharmacy', version: 2, full: true, scope: 'full', exportedAt: new Date().toISOString(), products: [Object.assign({}, P, { name: nm + ' X' })] });
    out.refusedWhenNoCloud = /لم تُحمَّل/.test(title) && products[0].name === nm;
    db = realDb;
    // N2: pending => 'pending'
    const R = { id: 999331, name: 'PendMed', price: 1, qty: 5, loose: 0, barcodes: [] }; products.push(R);
    window.saveProductsDelta = async (ents, op) => { window.__opPending = true; return true; };
    out.n2Pending = (await invIssuingApply({ bill: { id: 'pb', no: '1' }, ents: [{ pid: 999331, dq: -1, dl: 0, tq: 4, tl: 0 }] }, true)) === 'pending';
    window.__opPending = false;
    // N3: تخطّي المفقود: يحدّث الموجود فقط
    lsSet('diwanExpenses', JSON.stringify([{ id: 'e1', amount: 9, upd: '2026-11-01' }]));
    const inc = [{ id: 'e1', amount: 11, upd: '2026-11-20' }, { id: 'e2', amount: 7, upd: '2026-11-02' }];
    window.Swal.fire = async () => ({ isConfirmed: false });   // تخطّي
    await bkRestoreRest({ version: 2, extras: { diwanExpenses: JSON.stringify(inc) } });
    const ex = JSON.parse(lsGet('diwanExpenses')); out.n3SkipAddsNothing = ex.length === 1 && ex[0].amount === 11;
    window.Swal.fire = async () => ({ isConfirmed: true });   // إضافة
    await bkRestoreRest({ version: 2, extras: { diwanExpenses: JSON.stringify(inc) } });
    out.n3AddWorks = JSON.parse(lsGet('diwanExpenses')).length === 2;
    // N4: watermark
    window.__bkCloud = { at: new Date().toISOString(), colls: {}, docs: {}, moves: [{ id: 'a', data: { ts: '2026-11-30T10:00:00.000Z' } }, { id: 'b', data: { ts: '2026-11-30T11:00:00.000Z' } }] };
    out.wm = buildFullBackup().movesWm === '2026-11-30T11:00:00.000Z'; window.__bkCloud = null;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

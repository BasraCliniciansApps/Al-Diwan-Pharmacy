const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; currentUser = currentUser || { uid: 'x' };
    // ---- 1) وضع المعلومات: لا كتابة للمخزون/الكلفة ولا حذف حقول ----
    const sets = [];
    const mkBatch = () => ({ set: (ref, data, opts) => sets.push({ path: ref.path, data, opts }), commit: async () => { } });
    const fake = { collection: n => ({ doc: id => ({ path: n + '/' + id }) }), batch: mkBatch };
    const realDb = db; db = fake; window.fv = () => ({ delete: () => ({ __del: 1 }) });
    const P = products[0]; cloudPub = [Object.assign({}, splitProduct(P).pub, { oldField: 'keep', name: 'OLD NAME' })];
    P.name = 'NEW NAME';
    await bkPushInfoOnly([{ id: P.id }], null);
    out.infoNoStock = sets.every(x => x.path.startsWith('pharmacy_products/')); out.infoMergeFields = !!(sets[0] && sets[0].opts && sets[0].opts.mergeFields && sets[0].opts.mergeFields.includes('name'));
    out.infoNoDelete = !JSON.stringify(sets).includes('"oldField"') ;
    db = realDb;
    // ---- 2) إعادة الحركات بوحدة كلية + استبعاد ما في الملف ----
    const Q = { id: 888111, name: 'RetailMed', price: 1000, qty: 2, loose: 8, subCount: 10, subType: 'tablet', barcodes: [] };
    products.push(Q);
    const moveDocs = [{ id: 'm1', data: () => ({ lines: [{ p: 888111, dq: 0, dl: 5 }] }) }, { id: 'inFile', data: () => ({ lines: [{ p: 888111, dq: -5, dl: 0 }] }) }];
    db = { collection: n => ({ where: () => ({ get: async () => ({ forEach: f => moveDocs.forEach(f) }) }), doc: id => ({ path: n + '/' + id }) }), batch: mkBatch };
    window.requireOnline = () => true; window.bkRefresh = async () => { }; window.pushToCloud = async () => { }; window.downloadFile = async () => { }; window.saveProductsBatch = async () => true; window.bkRestoreRest = async () => '';
    let call = 0; window.Swal.fire = async () => { call++; return call === 1 ? { isDenied: true, isConfirmed: false } : { isConfirmed: true }; };   // أول حوار: «كامل»، ثانٍ: تأكيد
    const bp = JSON.parse(JSON.stringify(Q)); bp.qty = 2; bp.loose = 8;
    await applyBackupData({ app: 'diwan-pharmacy', version: 2, full: true, scope: 'full', exportedAt: '2026-11-30T00:00:00Z', cloudExtras: { moves: [{ id: 'inFile' }] }, products: [bp] });
    const A = products.find(x => x.id === 888111); out.replayUnits = (A.qty * 10 + A.loose) === 2 * 10 + 8 + 5; out.replayNormalized = A.loose < 10 && A.qty === 3 && A.loose === 3;
    db = realDb;
    // ---- 3) النسخة السحابية: رمز فريد + crc + جولة كاملة ----
    const store = {};
    const col = { doc: id => ({ get: async () => ({ exists: !!store[id], data: () => store[id] }), set: async d => { store[id] = d; }, delete: async () => { delete store[id]; } }), orderBy: () => ({ limit: () => ({ get: async () => ({ forEach: f => Object.keys(store).filter(k => store[k].at).forEach(k => f({ ref: { delete: async () => { delete store[k]; } }, data: () => store[k] })) }) }) }) };
    db = { collection: () => col, batch: mkBatch };
    window.cloudReady = () => true; window.bkCloudExtras = async () => { window.__bkCloud = { at: new Date().toISOString(), colls: {}, docs: {}, moves: [] }; };
    const ok = await createCloudBackup(true); const main = store[todayStamp()];
    out.cloudOk = ok === true && main && main.enc === 'gz-b64' && !!main.tok && !!main.crc; out.chunkIds = Object.keys(store).some(k => k.includes('~' + main.tok + '~p0'));
    const json = await cloudBackupJson(main); out.roundTrip = JSON.parse(json).products.length === products.length;
    store[todayStamp() + '~' + main.tok + '~p0'].data = store[todayStamp() + '~' + main.tok + '~p0'].data.slice(0, -4) + 'AAAA';
    try { await cloudBackupJson(main); out.crcCatches = false; } catch (e) { out.crcCatches = true; }
    const t1 = main.tok; await new Promise(r2 => setTimeout(r2, 5)); await createCloudBackup(true); out.oldChunksCleaned = !Object.keys(store).some(k => k.includes('~' + t1 + '~'));
    db = realDb;
    // ---- 4) استكمال الدفتر: رفض الخادم بعد القبول المحلي يُعاد كفشل ----
    const R = { id: 888222, name: 'RecMed', price: 1, qty: 5, loose: 0, barcodes: [] }; products.push(R);
    window.saveProductsDelta = async (ents, op) => { op.committed = Promise.reject(new Error('late')); op.committed.catch(() => { }); return true; };
    const res = await invIssuingApply({ bill: { id: 'rb1', no: '1' }, ents: [{ pid: 888222, dq: -1, dl: 0, tq: 4, tl: 0 }] }, true);
    out.applyLateReject = res === false && R.qty === 5;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

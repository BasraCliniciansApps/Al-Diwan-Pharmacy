const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner';
    lsSet('diwanExpenses', JSON.stringify([{ id: 'e1', amount: 5, upd: '2026-11-01' }])); lsSet('diwanQuick', '{"a":1}');
    const f = buildFullBackup();
    out.schema = f.schema === 3; out.scope = f.scope; out.hasExtras = !!(f.extras && f.extras.diwanExpenses && f.extras.diwanQuick); out.chk = !!f.chk;
    out.valid = validateBackup(JSON.parse(JSON.stringify(f))) === null;
    const t = JSON.parse(JSON.stringify(f)); t.products[0].name = t.products[0].name + 'x'; out.tamperRejected = !!validateBackup(t);
    // gzip + chunk round trip
    const big = JSON.stringify(f).repeat(3); const z = await bkGzB64(big); out.gzRatio = +(z.length / big.length).toFixed(3); out.gzOk = (await bkUnGzB64(z)) === big;
    // restore extras: merge records and keep newer, dose rules merge
    lsSet('diwanExpenses', JSON.stringify([{ id: 'e1', amount: 9, upd: '2026-11-20' }]));
    await bkApplyV3({ extras: { diwanExpenses: JSON.stringify([{ id: 'e1', amount: 5, upd: '2026-11-01' }, { id: 'e2', amount: 7, upd: '2026-11-02' }]), diwanQuick: '{"a":2}' } });
    const ex = JSON.parse(lsGet('diwanExpenses')); out.expMergedNewerKept = ex.find(x => x.id === 'e1').amount === 9 && ex.some(x => x.id === 'e2');
    out.configNotOverwritten = lsGet('diwanQuick') === '{"a":1}'; out.pushFlag = lsGet('diwanNeedsPush') === '1';
    lsSet('diwanDoseRules', JSON.stringify({ v: 1, items: { 1: { pid: 1, upd: '2026-11-10', rules: ['L'] } } }));
    bkApplyExtras({ doseRules: { items: { 1: { pid: 1, upd: '2026-11-01', rules: ['OLD'] }, 2: { pid: 2, upd: '2026-11-05', rules: ['NEW'] } } } });
    const dr = JSON.parse(lsGet('diwanDoseRules')); out.doseMerge = dr.items[1].rules[0] === 'L' && !!dr.items[2];
    // info-only restore keeps current stock
    const P = products[0]; const keepQty = P.qty = 7; const bp = JSON.parse(JSON.stringify(P)); bp.qty = 99; bp.name = P.name + ' RESTORED'; bp.costPrice = 1;
    currentUser = currentUser || { uid: 'x' }; window.requireOnline = () => true; window.bkRefresh = async () => { };
    cloudPub = [Object.assign({}, splitProduct(P).pub)]; let pushStrict = null; window.pushToCloud = async (a, s2) => { pushStrict = s2; };
    window.downloadFile = async () => { }; window.saveProductsBatch = async () => true; window.bkRestoreRest = async () => '';
    window.Swal.fire = async () => ({ isConfirmed: true, isDenied: false });
    await applyBackupData({ app: 'diwan-pharmacy', version: 2, full: true, scope: 'full', exportedAt: new Date().toISOString(), products: [bp] });
    const after = products.find(x => x.id === P.id); out.infoKeepsStock = after.qty === keepQty && after.name.endsWith('RESTORED'); out.strictPush = pushStrict === true;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

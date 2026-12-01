// أمان الاسترجاع: (1) الكامل يُرفض مع مزامنة موقوفة، (2) إلغاء نسخة الأمان يوقف العملية، (3) اسم نسخة الأمان فيه الوقت
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; currentUser = currentUser || { uid: 'x' };
    window.requireOnline = () => true; window.bkRefresh = async () => { }; window.saveProductsBatch = async () => true; window.bkRestoreRest = async () => ''; window.pushToCloud = async () => { };
    out.stampFmt = /^\d{4}-\d{2}-\d{2}-\d{6}$/.test(timeStamp());
    const P = products[0]; cloudPub = [Object.assign({}, splitProduct(P).pub)]; const keep = P.qty = 7, bp = JSON.parse(JSON.stringify(P)); bp.qty = 99;
    const file = { app: 'diwan-pharmacy', version: 2, full: true, scope: 'full', exportedAt: new Date().toISOString(), products: [bp] };
    let names = []; window.downloadFile = async n => { names.push(n); return 'cancelled'; };
    window.__t = []; const mk = seq => { let i = 0; window.Swal.fire = async o => { window.__t.push((o && o.title) || ''); return seq[Math.min(i++, seq.length - 1)]; }; };
    // (1) مزامنة موقوفة
    usagePaused = 'absence'; mk([{ isDenied: true }, { isConfirmed: true }]);
    await applyBackupData(JSON.parse(JSON.stringify(file))); out.pausedRefused = window.__t.includes('لا يمكن الاسترجاع الكامل الآن') && names.length === 0 && products.find(x => x.id === P.id).qty === keep; usagePaused = '';
    // (2) إلغاء نسخة الأمان ثم «إيقاف»
    mk([{ isDenied: true }, { isConfirmed: true }, { isConfirmed: true }]);
    await applyBackupData(JSON.parse(JSON.stringify(file))); out.cancelStops = names.length === 1 && /diwan-before-restore-\d{4}-\d{2}-\d{2}-\d{6}\.json/.test(names[0]) && products.find(x => x.id === P.id).qty === keep;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); process.exit(Object.values(r).every(Boolean) && !errs.length ? 0 : 1); })();

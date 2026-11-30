const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner';
    const P = { id: 888002, name: 'ImgMed 10mg', price: 1000, qty: 2, loose: 0, barcodes: [], barcode: '', img: 'https://x/y.jpg' }; products.push(P);
    window.askSure = async () => true; window.writesAllowed = () => true;
    window.saveProductsDelta = () => new Promise(r => setTimeout(() => r(true), 500));
    out.before = products.length;
    try { await sheetImgDelete(888002); } catch (e) { out.err = String(e); }
    out.after = products.length; out.still = !!products.find(x => x.id === 888002); out.img = P.img;
    return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

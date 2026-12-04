// حفظ نموذج المادة لا يفقد الأرشفة وختم آخر تعديل والإخفاء
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(4000);
  const r = (await p.evaluate(async () => { userRole = 'owner'; currentUser = currentUser || { uid: 'x' }; window.writesAllowed = () => true;
    window.saveSingleProductToCloud = async () => true; window.saveProductsPub = async () => true; window.saveProductsDelta = async () => true;
    const P = { id: 880001, name: 'FormTest', price: 1000, qty: 5, loose: 0, counted: true, arch: true, metaUpdatedAt: 12345, dlim: 9, hidden: true, department: departments[0], category: subCategories[0], brand: 'B', activeIngredient: 'X', expiryDates: ['2028-03'], expiryDate: '2028-03', barcodes: [], barcode: '' };
    products.push(P); openFormModal(880001); await new Promise(r => setTimeout(r, 400));
    await saveFormProduct(); await new Promise(r => setTimeout(r, 400));
    const n = products.find(x => x.id === 880001) || {}; return { arch: n.arch, metaUpdatedAt: n.metaUpdatedAt, dlim: n.dlim, hidden: n.hidden, counted: n.counted, name: n.name }; }));
  console.log(JSON.stringify(r), errs.length ? errs : 'no page errors'); const ok = r.arch === true && r.metaUpdatedAt === 12345 && r.hidden === true && r.counted === true; console.log(ok ? 'PASS form save keeps fields the form does not know' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1);
 })();

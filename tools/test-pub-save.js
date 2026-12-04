// حفظ الحقول العامة لا يكتب رصيد المخزون: جهاز نسخته المحلية قديمة (qty=10) والسحابة فيها 7 (بيع من جهاز آخر)
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; currentUser = currentUser || { uid: 'x' }; isFirebaseReady = true; try { window.__pvOn = false; } catch (e) { }
    window.writesAllowed = () => true;
    const ops = [], mkBatch = () => ({ set: (ref, data, opts) => ops.push({ path: ref.path, data, opts }), update: (ref, data) => ops.push({ path: ref.path, data, upd: 1 }), commit: async () => { } });
    const realDb = db; db = { collection: n => ({ doc: id => ({ path: n + '/' + id }), where: () => ({ get: async () => ({ forEach() { } }) }) }), batch: mkBatch };
    window.fv = () => ({ delete: () => ({ __del: 1 }), increment: n => ({ __inc: n }), arrayUnion: (...a) => a, arrayRemove: (...a) => a });
    const P = { id: 777001, name: 'Test', price: 1000, qty: 10, loose: 0, activeIngredient: 'X', bt: {}, expiryDates: ['2028-03'] };
    products.push(P); const cloud = splitProduct(Object.assign({}, P, { qty: 7 })); cloudPub = [cloud.pub]; stockMap[String(P.id)] = Object.assign({ id: P.id }, cloud.stock);
    P.subGid = 'g1';
    await saveProductsPub([P]);
    const pubOp = ops.find(o => o.path.startsWith('pharmacy_products/')), stockOps = ops.filter(o => o.path.startsWith('pharmacy_stock/'));
    const wroteQty = stockOps.some(o => o.data && ('qty' in o.data) && !(o.data.qty && o.data.qty.__inc !== undefined));
    ops.length = 0; await saveProductsBatch([P]); const oldWroteQty = ops.some(o => o.path.startsWith('pharmacy_stock/') && o.data && o.data.qty === 10);
    db = realDb; products.splice(products.indexOf(P), 1);
    return { pubOnlyChangedField: !!(pubOp && pubOp.opts && pubOp.opts.mergeFields && pubOp.opts.mergeFields.join() === 'subGid'), stockQtyUntouched: !wroteQty, oldPathOverwroteQty: oldWroteQty };
  });
  console.log(JSON.stringify(r), errs.length ? errs : 'no page errors');
  const ok = r.pubOnlyChangedField && r.stockQtyUntouched; console.log(ok ? 'PASS pub-only save never writes stock qty' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1); })();

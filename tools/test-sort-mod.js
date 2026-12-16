// ترتيب «الأحدث تعديلاً»: يظهر في القائمة ويرتّب حسب وقت التعديل المخفي؛ والبيع لا يغيّره
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {};
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; showView('stock');
    o.inSort = !!SORTS.modified; openSortSheet(); await new Promise(r => setTimeout(r, 300)); o.row = [...document.querySelectorAll('.srt-row')].some(x => /الأحدث تعديلاً/.test(x.textContent)); closeSortSheet();
    const a = { id: 1, name: 'A', mt: 100 }, b2 = { id: 2, name: 'B', mt: 300 }, c = { id: 3, name: 'C' };
    o.order = [a, c, b2].sort(SORTS.modified.cmp).map(x => x.name).join('');
    // التعديل يختم الوقت، والبيع لا يختمه (دون سحابة: نختبر منطق الختم فقط)
    const p1 = { id: 991, name: 'S1', qty: 1 }, p2 = { id: 992, name: 'S2', qty: 1 }; products.push(p1, p2); isFirebaseReady = false; Swal.fire = async () => ({});
    try { await saveProductsDelta([{ p: p1, dq: 0, dl: 0 }]); } catch (e) { }
    try { await saveProductsDelta([{ p: p2, dq: -1, dl: 0 }], { key: 'x:sale', kind: 'sale' }); } catch (e) { }
    o.edited = !!p1.mt; o.sale = !!p2.mt; return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('sort defined', r.inSort); ok('row in sort sheet', r.row); ok('orders newest edit first, unedited last', r.order === 'BAC'); ok('edit stamps mt', r.edited); ok('sale does not stamp', !r.sale);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs); await b.close(); })();

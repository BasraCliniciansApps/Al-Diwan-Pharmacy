// تقرير مسحوبات المواد: قراءة فقط، الشراء فقط (بدون بونص/هدية/ملغاة)، حسب الشركة والمواد والسنة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    products.push({ id: 'PL1', name: 'Panadol', brand: 'HALEON', qty: 1, price: 1000 }, { id: 'PL2', name: 'Sensodyne', brand: 'HALEON', qty: 1, price: 1000 }, { id: 'PL3', name: 'Other', brand: 'ACME', qty: 1, price: 1000 }, { id: 'PL4', name: 'NoBrand', qty: 1, price: 1000 });
    const mk = (id, sup, date, no, items, x) => Object.assign({ id, supplier: sup, date, no, items, createdTs: date }, x || {});
    puAll = [mk('a', 'مذخر 1', '2026-02-10', '101', [{ pid: 'PL1', qty: 10, bonus: 2 }, { pid: 'PL3', qty: 5 }]),
      mk('b', 'مذخر 2', '2026-05-01', '202', [{ pid: 'PL1', qty: 20 }, { pid: 'PL2', qty: 7 }, { pid: 'PL4', qty: 9 }]),
      mk('c', 'مذخر 1', '2025-12-30', '99', [{ pid: 'PL1', qty: 100 }]),
      mk('d', 'مذخر 3', '2026-06-01', '303', [{ pid: 'PL1', qty: 500 }], { cancelled: true }),
      mk('e', 'مذخر 3', '2026-06-02', '304', [{ pid: 'PL1', qty: 400 }], { gift: true })];
    const before = JSON.stringify(puAll) + JSON.stringify(products.length);
    puLoad = async () => puAll; if (typeof lgLoad === 'function') lgLoad = async () => []; showView('purch'); puTab('pull'); await w(600);
    o.brands = [...document.querySelectorAll('#pullBrand option')].map(x => x.value).filter(Boolean).join(',');
    o.noNoBrand = !document.getElementById('pullBrand').innerHTML.includes('NoBrand');
    const ysel = document.getElementById('pullYear'); ysel.value = '2026';
    const bs = document.getElementById('pullBrand'); bs.value = 'HALEON'; bs.onchange(); await w(100);
    o.selAll = PULL.sel.size === 2; pullSummary(); o.sum = document.getElementById('pullSum').textContent;
    pullToggleList(); await w(100); o.listRows = document.querySelectorAll('#pullItems .pl-it').length;
    pullPick('PL2', false); o.oneItem = pullRows().length === 2 && pullRows().every(x => x.pid === 'PL1');
    pullAll(true); const rows = pullRows(); o.rows = rows.length; o.total = rows.reduce((s, x) => s + x.qty, 0);
    o.excl = !rows.some(x => x.qty === 500 || x.qty === 400 || x.qty === 100 || x.qty === 9);
    pullShow(); await w(300);
    const rv = document.getElementById('reportViewer'); o.viewer = !!rv; o.txt = rv ? rv.textContent : '';
    o.hasCols = /المذخر/.test(o.txt) && /رقم القائمة/.test(o.txt) && /101/.test(o.txt) && /202/.test(o.txt) && !/\b303\b/.test(o.txt);
    o.unchanged = (JSON.stringify(puAll) + JSON.stringify(products.length)) === before;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r).slice(0, 700)); process.exitCode = 1; } };
  ok('brands listed, items without a brand ignored', r.brands === 'ACME,HALEON' && r.noNoBrand);
  ok('all brand items selected by default; dropdown has a checkbox per item', r.selAll && r.listRows === 2);
  ok('item selection filters rows', r.oneItem);
  ok('purchases only (2026): excludes cancelled, gift, other year, bonus qty', r.rows === 3 && r.total === 37 && r.excl);
  ok('report shows supplier / list no, and excludes cancelled list', r.viewer && r.hasCols);
  ok('report is read-only (no data changed)', r.unchanged);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

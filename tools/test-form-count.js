const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  pg.on('dialog', d => d.accept());
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; userRole = 'owner'; window.Swal.fire = async () => ({ isConfirmed: true }); window.writesAllowed = () => true; window.saveProductsDelta = async () => true;
    products.length = 0; products.push({ id: 996001, name: 'FormCnt One', brand: 'GENERIC', category: 'x', qty: 3, loose: 0, price: 1000, costPrice: 700, counted: true, expiryDates: [] });
    cnEnsureDom(); const l = { id: 'fc1', name: 'L', date: '2026-01-01', apply: true, groups: [], rows: [{ id: 'rr1', gid: '', pid: 996001, unit: 'pack', cnt: '3', price: '1000', ts: 1 }] }; cnLists = [l]; cnStoreLocal();
    openFormModal(996001); await new Promise(r => setTimeout(r, 300));
    o.hasSt = !!document.getElementById('fCnSt'); o.hasP = !!document.getElementById('fCnP');
    document.getElementById('fCnSt').value = '0'; document.getElementById('fCnSt').dispatchEvent(new Event('change'));
    await new Promise(r => setTimeout(r, 400)); { const c = document.querySelector('.swal2-popup .swal2-confirm'); if (c) c.click(); } await new Promise(r => setTimeout(r, 400));   // تأكيد تغيير حالة الجرد
    try { await saveFormProduct(); } catch (e) { o.err = String(e); }
    await new Promise(r => setTimeout(r, 400)); const p = products.find(x => x.id === 996001); o.counted = p && p.counted;
    // تغيير العدد المجرود
    openFormModal(996001); await new Promise(r => setTimeout(r, 300)); const f = document.getElementById('fCnP'); f.value = '5'; f.dispatchEvent(new Event('input'));
    try { await saveFormProduct(); } catch (e) { o.err2 = String(e); }
    await new Promise(r => setTimeout(r, 600)); const p2 = products.find(x => x.id === 996001); o.rowCnt = l.rows.find(x => x.pid === 996001).cnt; o.qty = p2.qty; o.counted2 = p2.counted; return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('form has status select and count field', r.hasSt && r.hasP); ok('choosing «غير مجرودة» is applied', r.counted === false);
  ok('typed count is stored in list row', r.rowCnt === '5'); ok('stock updated to typed count and product counted', r.qty === 5 && r.counted2 === true);
  ok('no errors', !r.err && !r.err2 && !errs.length); await b.close(); })();

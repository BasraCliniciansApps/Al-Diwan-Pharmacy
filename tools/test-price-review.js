const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => { const o = {}; userRole = 'owner';
    window.writesAllowed = () => true; window.lgGuardClosed = async () => true; window.puSaveRecord = async r => { window.__rec = JSON.parse(JSON.stringify(r)); return true; }; window.docOnArrive = () => {}; window.logAction = () => {};
    window.saveProductsDelta = async es => { es.forEach(e => btPrepare(e)); return true; };
    const mk = (id, price) => ({ id, name: 'PR' + id, price, costPrice: 12000, qty: 10, loose: 0, subCount: 0, pricing: 'manual', bt: { '2027_03': { q: 10 } }, expiryDates: ['2027-03'], expiryDate: '2027-03', barcodes: [] });
    const run = async (P, pprice, choose) => {
        products.push(P);
        pu = emptyPurchase(); pu.supplier = 'S'; pu.no = 'N' + P.id; pu.uid = 'u' + P.id; pu.items = [{ pid: P.id, name: P.name, qty: 5, bonus: 0, cost: 12000, expiry: '2027-09', pmode: 'manual', pprice }];
        window.puReadFields = () => {}; window.puRefreshCurrent = () => {}; window.renderAll = () => {};
        const t = setInterval(() => { const m = document.querySelector('.pr-list'); if (m) { clearInterval(t); o['dlg' + P.id] = m.querySelectorAll('.pr-row').length; if (choose === 'replace') document.querySelector('.pr-seg button[data-m=replace]').click(); document.querySelector('.swal2-confirm').click(); } }, 40);
        await puSave0(); clearInterval(t);
        return { price: P.price, qty: P.qty, bt: JSON.parse(JSON.stringify(P.bt)), batches: getBatches(P) };
    };
    // 1) إبقاء: القديم 10 علب بـ 18000 يبقى بسعره، والجديد 5 علب بـ 14000
    o.keep = await run(mk(980001, 18000), 14000, 'keep'); window.__recKeep = window.__rec;
    // 2) استبدال: كل المخزون يتبع السعر الجديد (بلا ختم)
    o.replace = await run(mk(980002, 18000), 14000, 'replace');
    // 3) السعر ما تغيّر: لا نافذة
    o.same = await run(mk(980003, 18000), 18000, 'keep'); o.sameNoDlg = o.dlg980003 === undefined;
    // 4) إلغاء الوارد يرجع السعر
    const P = products.find(x => x.id === 980001); puAll.push(window.__recKeep);
    const t2 = setInterval(() => { const c = document.querySelector('.swal2-confirm'); if (c) { clearInterval(t2); c.click(); } }, 40);
    await puCancel(window.__recKeep.id); clearInterval(t2);
    o.cancel = { price: P.price, qty: P.qty, batches: getBatches(P), prev: window.__recKeep.items[0].prevPrice, dec: window.__recKeep.items[0].prDec };
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  const k = r.keep, rp = r.replace;
  ok('keep: dialog shown once', r.dlg980001 === 1);
  ok('keep: old 10 boxes stamped 18000, new 5 unpriced, qty 15', k.qty === 15 && k.batches.length === 2 && k.batches[0].q === 10 && k.batches[0].pr === 18000 && k.batches[1].q === 5 && !k.batches[1].pr && k.price === 14000);
  ok('replace: no stamping, price 14000, all follow', rp.price === 14000 && rp.qty === 15 && rp.batches.every(x => !x.pr) && rp.batches.reduce((s, x) => s + x.q, 0) === 15);
  ok('same price: no dialog', r.sameNoDlg && r.same.price === 18000);
  ok('record keeps prevPrice 18000 and decision', r.cancel.prev === 18000 && r.cancel.dec === 'keep');
  ok('cancel purchase: price back to 18000, qty 10, old batch kept', r.cancel.price === 18000 && r.cancel.qty === 10 && r.cancel.batches.length === 1 && r.cancel.batches[0].q === 10);
  ok('no page errors', !errs.length); await b.close(); })();

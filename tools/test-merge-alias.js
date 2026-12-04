// الضم: جدول الربط يحوّل سجلات مادة مضمومة إلى الباقية، ولا يحوّل مادة استُرجعت
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    window.cloudReady = () => false;
    products.push({ id: 95002, name: 'KEEP', qty: 5, loose: 0 }, { id: 95004, name: 'RESTORED', qty: 1, loose: 0 });
    lgAll = lgAll.filter(e => e.kind !== 'alias');
    await lgSave({ id: 'alias-95001', kind: 'alias', from: 95001, to: 95002 });
    await lgSave({ id: 'alias-95003', kind: 'alias', from: 95003, to: 95001 });   // سلسلة
    await lgSave({ id: 'alias-95004', kind: 'alias', from: 95004, to: 95002 });   // مادة عادت للمخزن
    puAll.push({ id: 'pa1', supplier: 'S', no: '1', date: '2026-01-01', items: [{ pid: 95001, qty: 2 }, { pid: 95004, qty: 1 }] });
    billAll.push({ id: 'ba1', issued: true, items: [{ pid: 95003, qty: 1 }] });
    const n = aliasHeal();
    const out = { n, pu: puAll.find(x => x.id === 'pa1').items.map(l => l.pid), bill: billAll.find(x => x.id === 'ba1').items[0].pid, again: aliasHeal(), resolve: pidResolve(95003) };
    lgAll = lgAll.filter(e => e.kind !== 'alias'); puAll = puAll.filter(x => x.id !== 'pa1'); billAll = billAll.filter(x => x.id !== 'ba1');
    return out; });
  console.log(JSON.stringify(r));
  const ok = r.n === 2 && r.pu[0] === 95002 && r.pu[1] === 95004 && r.bill === 95002 && r.again === 0 && r.resolve === 95002 && !errs.length;
  console.log(ok ? 'PASS merge alias' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

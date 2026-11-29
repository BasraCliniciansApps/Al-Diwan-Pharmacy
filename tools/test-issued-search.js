const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const mk = (id, no, to, names) => ({ id, no, to, issued: true, issuedAt: '2026-11-29', issuedTs: '2026-11-29T10:0' + id + ':00Z', date: '2026-11-29', total: 5000, items: names.map(n => ({ name: n, qty: 1, price: 1000 })) });
    billAll = [mk(1, 'A-0001', 'أحمد علي', ['Crestor 20mg', 'Panadol']), mk(2, 'A-0002', 'ليلى', ['Augmentin 1g']), mk(3, 'A-0003', 'احمد', ['Panadol Extra'])];
    const set = v => { $b('billListSearch').value = v; renderIssuedList(); return document.querySelectorAll('#billList .bill-card').length; };
    return { all: set(''), crestor: set('crestor'), two: set('panadol extra'), arab: set('احمد'), digit: set('٠٠٠٢'), none: set('zzz'), ordered: set('20mg crestor') }; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

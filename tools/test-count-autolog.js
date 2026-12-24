// الجرد: سجل التغييرات التلقائية + حالة «جارٍ التحديث» قبل أول مزامنة مخزن
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(() => {
    products.push({ id: 98001, name: 'AL1', price: 1000, qty: 5, loose: 0 });
    cnAlMem = [];
    const l = { id: 'AL', name: 'x', apply: true, rows: [{ id: 'a', gid: '', pid: 98001, unit: 'pack', cnt: '5', price: '1000', sq: 5 }], trash: [] };
    cnCur = l;
    products.find(x => x.id === 98001).qty = 3;
    const ch = cnWithMaps(() => cnFollow(l));
    const same = cnWithMaps(() => cnFollow(l));   // لا تغيير ثانٍ: لا سجل
    const log = cnAlGet().slice();
    const html = cnAlHtml(l);
    const was = stockReady; stockReady = false; const h1 = cnStatusHtml(l); stockReady = true; const h2 = cnStatusHtml(l); stockReady = was;
    return { n: ch.length, n2: same.length, log: log.length, a: log[0] && log[0].a, bb: log[0] && log[0].b, v: log[0] && log[0].v, html: html.includes('cn-al'), stale: h1.includes('cn-stale') && h1.includes('cn-wait'), fresh: !h2.includes('cn-stale') }; });
  console.log(JSON.stringify(r));
  const ok = r.n === 1 && r.n2 === 0 && r.log === 1 && r.a === '5' && r.bb === '3' && r.v === -2000 && r.html && r.stale && r.fresh && !errs.length;
  console.log(ok ? 'PASS count auto-log + stale state' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

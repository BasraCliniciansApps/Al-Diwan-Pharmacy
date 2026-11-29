const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3000);
  const r = await p.evaluate(() => { userRole = 'owner'; const t = todayLocalISO(), pr = products.filter(x => !x.arch)[0]; fmAll = [
    { id: 'a1', type: 'miss', item: 'سيرم تجريبي', date: t, ts: t + 'T10:00:00Z', status: 'open', alt: 'none', qty: 1 },
    { id: 'a2', type: 'miss', item: 'سيرم تجريبي', date: t, ts: t + 'T11:00:00Z', status: 'open', phone: '0770', customer: 'علي', alt: 'none', qty: 1 }];
    fmView = 'all'; const h = fmBodyHtml(); return { hasName: h.includes('سيرم تجريبي'), wait: h.includes('ينتظر'), chips: (h.match(/cn-chip/g) || []).length, defAll: fmView }; });
  console.log(JSON.stringify(r), errs.length ? errs : 'no errors'); await b.close(); })();

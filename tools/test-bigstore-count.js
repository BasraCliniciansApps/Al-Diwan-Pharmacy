// نقل قوائم الجرد إلى المخزن الكبير: ترحيل من localStorage، حفظ بعد إعادة التحميل، النسخة الاحتياطية، وعدم فقدان بيانات
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 844 } }), pg = await ctx.newPage(), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  const url = 'http://localhost:8765/admin.html';
  const rows = Array.from({ length: 3000 }, (_, i) => ({ pid: i, name: 'مادة ' + i, qty: i % 7 }));
  const legacy = JSON.stringify([{ id: 'L1', date: '2026-12-01', name: 'قائمة قديمة', rows, upd: '2026-12-01T00:00:00Z' }]);
  await pg.goto(url, { waitUntil: 'domcontentloaded' }); await pg.evaluate(l => { localStorage.setItem('diwanCountLists', l); }, legacy); await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = {};
  r.migrated = await pg.evaluate(async () => { await window.bigReady; await BigStore.flush(); const l = JSON.parse(lsGet('diwanCountLists') || '[]'); return { n: l.length, rows: (l[0] || {}).rows ? l[0].rows.length : 0, ls: localStorage.getItem('diwanCountLists') }; });
  r.t = await pg.evaluate(() => { const t = performance.now(); for (let i = 0; i < 20; i++) cnLocal(); return (performance.now() - t) / 20; });
  r.write = await pg.evaluate(async () => { const l = cnLocal(); l.push({ id: 'L2', date: '2026-12-02', name: 'جديدة', rows: [{ pid: 1, name: 'x', qty: 1 }] }); cnLists = l; cnStoreLocal(); await BigStore.flush(); return { n: cnLocal().length, ls: localStorage.getItem('diwanCountLists') }; });
  await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  r.after = await pg.evaluate(async () => { await window.bigReady; const l = cnLocal(); return { n: l.length, ids: l.map(x => x.id).join(), ls: localStorage.getItem('diwanCountLists') }; });
  r.backup = await pg.evaluate(async () => { try { const o = bkLocalExtras(); return o ? !!o.diwanCountLists : 'na'; } catch (e) { return 'err'; } });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('legacy lists migrated with all rows', r.migrated.n === 1 && r.migrated.rows === 3000); ok('removed from localStorage only after save', r.migrated.ls === null);
  ok('write persists and stays out of localStorage', r.write.n === 2 && r.write.ls === null); ok('survives reload (both lists)', r.after.n === 2 && r.after.ids === 'L1,L2' && r.after.ls === null);
  console.log('cnLocal ms (3000 rows):', r.t.toFixed(2), 'backup:', r.backup); ok('no page errors', !errs.length); if (errs.length) console.log(errs);
  await b.close(); })();

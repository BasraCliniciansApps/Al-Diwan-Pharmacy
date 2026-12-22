// بيانات صفحات الأطباء في المخزن الكبير: ترحيل، قراءة مبكرة آمنة، حفظ يثبت بعد إعادة التحميل، ومسح كاش الصفحة القديمة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 844 } }), pg = await ctx.newPage(), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  const url = 'http://localhost:8765/admin.html'; const items = {}; for (let i = 0; i < 2000; i++) items['p' + i] = { n: 'مادة ' + i, p: 1000 + i };
  await pg.goto(url, { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(2000);
  await pg.evaluate(d => { localStorage.setItem('diwanDocData', JSON.stringify({ cfg: { auto: false, prices: true, qty: false, detect: true, days: 7 }, items: d, av: { x: { m: 1 } }, upd: 5, sig: 's' })); localStorage.setItem('diwanDocPublic', 'x'.repeat(5000)); }, items);
  await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = {};
  r.a = await pg.evaluate(async () => { const d = await docLoad(); await BigStore.flush(); return { n: Object.keys(d.items).length, av: !!d.av.x, ls: localStorage.getItem('diwanDocData'), pub: localStorage.getItem('diwanDocPublic') }; });
  r.b = await pg.evaluate(async () => { docData.av.y = { m: 2 }; docAvPersist(); await BigStore.flush(); return { ls: localStorage.getItem('diwanDocData') }; });
  await pg.reload({ waitUntil: 'domcontentloaded' });   // قراءة مبكرة: docLoad فوراً قبل اكتمال المخزن
  r.c = await pg.evaluate(async () => { const d = await docLoad(); return { n: Object.keys(d.items).length, av: Object.keys(d.av).sort().join(), upd: d.upd }; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('migrated with all 2000 items', r.a.n === 2000 && r.a.av); ok('removed from localStorage after save', r.a.ls === null && r.b.ls === null); ok('old public-page cache removed', r.a.pub === null);
  ok('early docLoad after reload sees full data incl. later edit', r.c.n === 2000 && r.c.av === 'x,y' && r.c.upd === 5); ok('no page errors', !errs.length); if (errs.length) console.log(errs);
  await b.close(); })();

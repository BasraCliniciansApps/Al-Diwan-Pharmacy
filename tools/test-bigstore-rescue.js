// استرداد قوائم الجرد التي كانت في IndexedDB: دمج بلا فقدان، نسخة rescued، ولا تعود القائمة المحذوفة لاحقاً
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 844 } }), pg = await ctx.newPage(), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  const url = 'http://localhost:8765/admin.html';
  await pg.goto(url, { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(2500);
  await pg.evaluate(async () => { await window.bigReady;
    const full = [{ id: 'A', name: 'a', upd: '2026-12-01', rows: [{ pid: 1 }, { pid: 2 }] }, { id: 'B', name: 'b', upd: '2026-12-02', rows: [{ pid: 3 }] }, { id: 'C', name: 'c', upd: '2026-12-03', rows: [] }];
    await new Promise((ok, no) => { const r = indexedDB.open('diwanBig', 1); r.onsuccess = () => { const t = r.result.transaction('kv', 'readwrite'); t.objectStore('kv').put(JSON.stringify(full), 'diwanCountLists'); t.oncomplete = ok; t.onerror = no; }; });
    localStorage.setItem('diwanCountLists', JSON.stringify([{ id: 'A', name: 'a', upd: '2026-12-05', rows: [{ pid: 1 }] }]));   // نسخة جزئية أحدث لقائمة واحدة
  });
  await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { await window.bigReady; const l = cnLocal(); const idb = await new Promise(ok => { const q = indexedDB.open('diwanBig', 1); q.onsuccess = () => { const t = q.result.transaction('kv'), s = t.objectStore('kv'), a = s.get('diwanCountLists'), c = s.get('rescued:diwanCountLists'); t.oncomplete = () => ok({ orig: a.result, saved: !!c.result }); }; });
    return { ids: l.map(x => x.id).sort().join(), aUpd: (l.find(x => x.id === 'A') || {}).upd, ls: !!localStorage.getItem('diwanCountLists'), idb }; });
  await pg.evaluate(() => { const l = cnLocal().filter(x => x.id !== 'B'); localStorage.setItem('diwanCountLists', JSON.stringify(l)); });   // المستخدم يحذف B
  await pg.reload({ waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r2 = await pg.evaluate(async () => { await window.bigReady; return cnLocal().map(x => x.id).sort().join(); });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r), r2); process.exitCode = 1; } };
  ok('all three lists recovered into localStorage', r.ids === 'A,B,C' && r.ls); ok('newer local version of A kept', r.aUpd === '2026-12-05');
  ok('original row removed, rescued copy kept', r.idb.orig === undefined && r.idb.saved); ok('deleted list does not come back', r2 === 'A,C'); ok('no page errors', !errs.length); if (errs.length) console.log(errs);
  await b.close(); })();

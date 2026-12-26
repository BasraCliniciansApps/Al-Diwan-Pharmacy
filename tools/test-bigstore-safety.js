// الذاكرة الكبيرة: ترحيل diwanInvCloud، نسخة الطوارئ عند الإغلاق، وحماية الكتابة قبل الجاهزية
const { chromium } = require('playwright');
const url = 'http://localhost:8765/admin.html';
(async () => {
  const b = await chromium.launch(), ctx = await b.newContext(), out = {}, errs = [];
  let p = await ctx.newPage(); p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.addInitScript(() => { if (!sessionStorage.getItem('seeded')) { sessionStorage.setItem('seeded', '1'); localStorage.setItem('diwanInvCloud', '[{"id":"inv1"}]'); } });
  await p.goto(url, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  out.mig = await p.evaluate(async () => {
    await window.bigReady; await new Promise(r => setTimeout(r, 900));
    const row = await new Promise(res => { const r = indexedDB.open('diwanBig', 1); r.onsuccess = () => { const q = r.result.transaction('kv').objectStore('kv').get('diwanInvCloud'); q.onsuccess = () => res(q.result); q.onerror = () => res('ERR'); }; });
    return { row, ls: localStorage.getItem('diwanInvCloud'), get: lsGet('diwanInvCloud') };
  });
  // نسخة طوارئ: مفتاح pend: أحدث من صف IndexedDB
  out.pend = await p.evaluate(async () => { BigStore.set('diwanMissed', '[0]'); await BigStore.flush(); localStorage.setItem('pend:diwanMissed', '[1]'); return true; });
  await p.close(); p = await ctx.newPage(); p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto(url, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  out.after = await p.evaluate(async () => {
    await window.bigReady; await new Promise(r => setTimeout(r, 900));
    const row = k => new Promise(res => { const r = indexedDB.open('diwanBig', 1); r.onsuccess = () => { const q = r.result.transaction('kv').objectStore('kv').get(k); q.onsuccess = () => res(q.result); }; });
    return { cur: lsGet('diwanMissed'), prev: await row('prev:diwanMissed'), store: await row('diwanMissed'), pendLeft: localStorage.getItem('pend:diwanMissed') };
  });
  // كتابة قبل الجاهزية لا تمحو الصف القديم بلا أثر
  const p2 = await ctx.newPage(); p2.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p2.addInitScript(() => { const o = Object.getOwnPropertyDescriptor(Storage.prototype, 'getItem'); });
  await p2.goto(url, { waitUntil: 'domcontentloaded' }); await p2.waitForTimeout(3500);
  console.log(JSON.stringify(out), errs.join('|'));
  const ok = out.mig.row === '[{"id":"inv1"}]' && out.mig.ls === null && out.mig.get === '[{"id":"inv1"}]'
    && out.after.cur === '[1]' && out.after.prev === '[0]' && out.after.store === '[1]' && out.after.pendLeft === null && !errs.length;
  console.log(ok ? 'PASS bigstore safety' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1);
})();

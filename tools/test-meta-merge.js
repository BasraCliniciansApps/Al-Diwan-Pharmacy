// حفظ الأقسام (metadata) يدمج ولا يمسح حقل scan/learn الذي كتبه جزء آخر؛ ومعالج أخطاء المستمع موجود
const { chromium } = require('playwright'); const fs = require('fs');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(4000);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; currentUser = currentUser || { uid: 'x' }; isFirebaseReady = true; window.writesAllowed = () => true;
    const doc = { scan: { a: 1 }, departments: ['old'] }; let opts = null;
    const realDb = db; db = { collection: n => ({ doc: id => ({ path: n + '/' + id, parent: { id: n }, set: async (d, o) => { opts = o || null; if (o && o.merge) Object.assign(doc, d); else { for (const k in doc) delete doc[k]; Object.assign(doc, d); } } }) }) };
    await pushToCloud(true); db = realDb; return { scan: doc.scan, merge: !!(opts && opts.merge), hasDeps: Array.isArray(doc.departments) && doc.departments[0] !== 'old' };
  });
  const src = fs.readFileSync('data.js', 'utf8'); const hasErr = /metadata listener:/.test(src);
  console.log(JSON.stringify(r), hasErr, errs.length ? errs : 'no page errors'); const ok = r.merge && r.scan && r.scan.a === 1 && r.hasDeps && hasErr; console.log(ok ? 'PASS metadata save merges' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1);
})();

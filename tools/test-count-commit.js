// الجرد: كتابة عدد بسطر قائمة بلا حقل apply (قوائم قديمة) تحدّث المخزن مثل المعتمدة؛ apply=false لا تغيّره
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    window.writesAllowed = () => true; window.saveProductsDelta = async () => true; window.logAction = () => { };
    products.push({ id: 99101, name: 'CC1', price: 1000, qty: 0, loose: 0 }, { id: 99102, name: 'CC2', price: 1000, qty: 0, loose: 0 });
    const mk = (pid, ap) => { const l = { id: 'C' + pid, name: 'x', rows: [{ id: 'r' + pid, gid: '', pid, unit: 'pack', cnt: '1', price: '1000' }], groups: [], trash: [] }; if (ap !== undefined) l.apply = ap; return l; };
    const l1 = mk(99101), l2 = mk(99102, false);
    cnCur = l1; cnCommit('r99101', 'cnt'); await cnQueue;
    cnCur = l2; cnCommit('r99102', 'cnt'); await cnQueue;
    return { a: products.find(x => x.id === 99101).qty, b: products.find(x => x.id === 99102).qty }; });
  console.log(JSON.stringify(r));
  const ok = r.a === 1 && r.b === 0 && !errs.length;
  console.log(ok ? 'PASS count commit' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

// فاتورة لم يتأكد وصولها للسحابة لا تسقط من القائمة المحلية بعد تجاوز 300، وlsSet يرجع false عند امتلاء الذاكرة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; window.cloudReady = () => false;
    const mk = i => ({ id: 'k' + i, no: 'K-' + i, issued: true, issuedAt: '2026-11-29', issuedTs: new Date(2026, 10, 29, 10, 0, i).toISOString(), items: [], total: 1 });
    const list = []; for (let i = 0; i < 305; i++) list.push(mk(i));
    localStorage.setItem(BILL_LS.list, JSON.stringify(list.reverse()));
    const sent = {}; list.slice(0, 300).forEach(x => { sent[x.id] = invSig(x); }); // الأحدث 300 مرسلة، الأقدم 5 لا
    localStorage.setItem(INV_SENT_K, JSON.stringify(sent));
    await saveInvoiceRecord(mk(999));
    const saved = JSON.parse(localStorage.getItem(BILL_LS.list));
    const oldKept = ['k0', 'k1', 'k2', 'k3', 'k4'].filter(id => saved.some(x => x.id === id)).length;
    const orig = Storage.prototype.setItem; Storage.prototype.setItem = function () { throw new Error('QuotaExceededError'); };
    const ret = lsSet('zz', '1'); Storage.prototype.setItem = orig;
    return { oldKept, ret, len: saved.length }; });
  console.log(JSON.stringify(r));
  const ok = r.oldKept === 5 && r.ret === false && !errs.length;
  console.log(ok ? 'PASS unsent kept + lsSet reports failure' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

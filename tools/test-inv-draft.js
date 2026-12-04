// الجرد الشامل: المسودة تُحفظ وتُسترجع وتُمسح بعد التطبيق؛ حذف الباركودات يطلب تأكيداً
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    localStorage.removeItem('diwanInvDraft');
    products.push({ id: 96001, name: 'DR1', price: 1000, qty: 5, loose: 0 });
    invCounts = { 96001: 9 }; invLoose = {}; invRt = {}; invBt = {};
    refreshInvFooter(); await new Promise(r => setTimeout(r, 600));
    const saved = JSON.parse(localStorage.getItem('diwanInvDraft') || 'null');
    invCounts = {}; let asked = 0; window.Swal.fire = () => { asked++; return Promise.resolve({ isConfirmed: true }); };
    window.renderInventory = () => { }; await invDraftOffer();
    const restored = invCounts[96001];
    invDraftClear();
    return { saved: saved && saved.counts['96001'], asked, restored, cleared: localStorage.getItem('diwanInvDraft') === null }; });
  console.log(JSON.stringify(r));
  const ok = r.saved === 9 && r.asked === 1 && r.restored === 9 && r.cleared && !errs.length;
  console.log(ok ? 'PASS inventory draft' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

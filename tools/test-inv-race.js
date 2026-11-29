const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; const rec = { id: 'race1', no: 'R-1', issued: true, issuedAt: '2026-11-29', issuedTs: new Date().toISOString(), items: [], total: 1 };
    // نحاكي: حفظ فاتورة أثناء تحميل القائمة (السحابة بطيئة)
    const orig = window.cloudReady; window.cloudReady = () => true; const od = window.cloudDelta;
    window.cloudDelta = async () => { await new Promise(r => setTimeout(r, 300)); return null; };
    const pr = loadInvoices(0); await new Promise(r => setTimeout(r, 50));
    await saveInvoiceRecord(Object.assign({}, rec)).catch(() => 0);
    await pr; const inList = billAll.some(x => x.id === 'race1');
    window.cloudDelta = od; window.cloudReady = orig; return { inList }; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

// اختبار حجم المستقبل: يولّد فواتير سنوات ويقيس الأماكن البطيئة. التشغيل: python3 -m http.server 8765 ثم NODE_PATH=$(npm root -g) node tools/test-scale.js [عدد_الفواتير]
const { chromium } = require('playwright'); const N = parseInt(process.argv[2]) || 100000;
(async () => {
  const b = await chromium.launch({ args: ['--js-flags=--max-old-space-size=4096'] }), ctx = await b.newContext(), p = await ctx.newPage(); const errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3000);
  const seedMs = await p.evaluate(async N => {
    const t0 = performance.now(), pids = products.filter(x => !x.arch).map(x => x.id).slice(0, 300), day0 = new Date(); const names = ['علي', 'أحمد', 'سارة', 'زينب', 'حسن', 'محمد', 'نور', 'فاطمة', ''];
    const db = await new Promise((ok, no) => { const r = indexedDB.open('diwanInv', 1); r.onupgradeneeded = () => { if (!r.result.objectStoreNames.contains('inv')) r.result.createObjectStore('inv', { keyPath: 'id' }); }; r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
    const per = Math.ceil(N / (365 * 5));
    for (let s = 0; s < N; s += 5000) await new Promise((ok, no) => { const t = db.transaction('inv', 'readwrite'), st = t.objectStore('inv');
      for (let i = s; i < Math.min(N, s + 5000); i++) { const d = new Date(day0 - Math.floor(i / per) * 864e5), iso = d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
        const items = Array.from({ length: 1 + (i % 5) }, (_, k) => ({ pid: pids[(i * 7 + k * 13) % pids.length], name: 'مادة ' + ((i + k) % 300), qty: 1 + (k % 3), price: 5000 + (k * 1250), unit: 'pack' }));
        const c = names[i % names.length]; st.put({ id: 'f' + i, no: i + 1, date: iso, issued: true, cancelled: false, issuedAt: iso, issuedTs: iso + 'T' + String(8 + (i % 12)).padStart(2, '0') + ':' + String(i % 60).padStart(2, '0') + ':00.000Z', items, discount: '', paid: i % 9 === 0 ? 0 : '', customer: c, deducted: true, total: items.reduce((a, x) => a + x.qty * x.price, 0) }); }
      t.oncomplete = ok; t.onerror = () => no(t.error); }); db.close(); return Math.round(performance.now() - t0); }, N);
  console.log('seed', N, 'invoices in', seedMs, 'ms');
  const t1 = Date.now(); await p.reload({ waitUntil: 'domcontentloaded' });
  await p.waitForFunction(() => typeof billAll !== 'undefined' && billAll.length > 1000, null, { timeout: 120000 }).catch(() => { }); const coldMs = Date.now() - t1; await p.waitForTimeout(1500);
  const R = await p.evaluate(async () => {
    userRole = 'owner'; const out = {}, T = (k, f) => { const t = performance.now(); let r; try { r = f(); } catch (e) { r = 'ERR ' + e.message; } out[k] = Math.round(performance.now() - t); return r; };
    out.count = billAll.length; out.boot = window.__invBoot; await InvDB.ready(); out.heapMB = performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1048576) : null;
    T('deadScan', () => deadScan()); T('smartpo_spoSold', () => spoSold({ weeks: 8 })); T('customers_cuGroups', () => cuGroups()); T('ledger_salesByMonth', () => lgSalesByMonth(new Date().getFullYear()));
    T('sort_billAll', () => billAll.slice().sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt))));
    T('sigOf_all(JSON.stringify per inv)', () => billAll.forEach(x => JSON.stringify(x).length));
    const t = performance.now(); await InvDB.save(); out['InvDB.save_noChange'] = Math.round(performance.now() - t);
    const tb = performance.now(); await InvDB.save(); out['InvDB.save_2nd'] = Math.round(performance.now() - tb); const t2 = performance.now(); const rec = { ...billAll[0], id: 'new1', issuedTs: new Date().toISOString() }; try { await saveInvoiceRecord(rec); } catch (e) { out.saveErr = e.message; } out['saveInvoiceRecord(1 sale)'] = Math.round(performance.now() - t2);
    T('billSearch_filter_by_name', () => billAll.filter(x => String(x.customer || '').includes('سارة')).length);
    try { T('desktop_signature', () => billAll.length); } catch (e) { }
    return out; });
  console.log('cold start until billAll loaded (ms):', coldMs); console.log(JSON.stringify(R, null, 1)); console.log(errs.length ? errs : 'no page errors'); await b.close();
})();

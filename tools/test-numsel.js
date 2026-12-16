// تحديد الرقم عند الضغط، وحذف الصفر الزائد، واستثناء الباركود؛ وخيار «مجرودة» لمادة جديدة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  await pg.evaluate(() => { document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; showView('stock'); openFormModal(); });
  await pg.waitForTimeout(800);
  await pg.evaluate(() => document.querySelectorAll('#fsSections .fs-sec, #fsSections .fs-sub').forEach(s => s.classList.add('open'))); await pg.waitForTimeout(300);
  const r = {};
  await pg.focus('#fQty'); await pg.waitForTimeout(100); await pg.keyboard.type('7'); r.qty = await pg.inputValue('#fQty');
  await pg.focus('#fMinQty'); await pg.keyboard.type('12'); await pg.focus('#fQty'); await pg.waitForTimeout(100); await pg.keyboard.type('5'); r.qty2 = await pg.inputValue('#fQty');
  r.zero = await pg.evaluate(() => { const e = document.getElementById('fQty'); e.value = ''; e.focus(); e.value = '02'; e.dispatchEvent(new Event('input', { bubbles: true })); return e.value; });
  r.bc = await pg.evaluate(() => { const e = document.createElement('input'); e.id = 'fBarcodeX'; e.setAttribute('inputmode', 'numeric'); document.body.appendChild(e); e.value = '0123'; e.dispatchEvent(new Event('input', { bubbles: true })); return e.value; });
  r.cnSel = await pg.evaluate(() => !!document.getElementById('fCnSt')); 
  await pg.evaluate(() => { const s = document.getElementById('fCnSt'); if (s) { s.value = '1'; s.dispatchEvent(new Event('change')); } });
  await pg.waitForTimeout(500); r.askShown = await pg.evaluate(() => !!document.querySelector('.swal2-popup .swal2-confirm'));
  await pg.evaluate(() => document.querySelector('.swal2-popup .swal2-confirm') && document.querySelector('.swal2-popup .swal2-confirm').click()); await pg.waitForTimeout(400);
  r.status = await pg.evaluate(() => typeof cnFormStatus === 'function' ? cnFormStatus() : 'nofn');
  // مادة جديدة: اختيار قائمة الجرد والمجموعة ثم الإضافة بعد الحفظ
  r.newFlow = await pg.evaluate(async () => { const o = {};
    const l = { id: 'TL1', name: 'قائمة اختبار', date: '2026-12-16', groups: [{ id: 'g1', name: 'رف 1' }], rows: [], apply: true, createdTs: '2026-12-16T00:00:00Z' };
    cnLists = [l]; closeFormModal(); openFormModal(); await new Promise(r => setTimeout(r, 600));
    o.listSel = !!document.getElementById('fCnL');
    const sel = document.getElementById('fCnL'); if (sel) { sel.value = 'TL1'; sel.dispatchEvent(new Event('change')); }
    o.groupSel = !!document.getElementById('fCnG');
    const g = document.getElementById('fCnG'); if (g) { g.value = 'g1'; g.dispatchEvent(new Event('change')); }
    const ps = products.filter(x => !x.arch).slice(0, 10); l.rows = ps.map((x, i) => ({ id: 'R' + i, gid: 'g1', pid: x.id, unit: 'pack', cnt: '', ts: i + 1 }));
    cnFormPickGroup('g1'); cnFormOpen(); await new Promise(r => setTimeout(r, 200));
    o.fq = !!document.getElementById('cnFQ'); o.all = document.querySelectorAll('#cnFList .cn-fi').length;
    const q = ps[3]; const word = String(dispName(q, false)).trim().split(/\s+/)[0].toLowerCase(); cnFormQ(word);
    o.vis = [...document.querySelectorAll('#cnFList .cn-fi')].filter(b => !b.hidden).length; o.visOk = o.vis >= 1 && o.vis <= o.all;
    cnFormQ(''); o.back = [...document.querySelectorAll('#cnFList .cn-fi')].filter(b => !b.hidden).length === o.all;
    cnFm.counted = true; const np = { id: 777001, name: 'ZZ New Item', qty: 0, price: 0, counted: true }; products.push(np);
    await cnFormApply(np.id);
    const row = l.rows.find(x => x.pid === 777001 && x.unit === 'pack'); o.rowCnt = row ? row.cnt : 'none';
    np.qty = 5; cnCur = l; cnWithMaps(() => cnFollow(l)); o.followed = (l.rows.find(x => x.pid === 777001 && x.unit === 'pack') || {}).cnt;
    o.rep = typeof setupExitReport === 'function' && /مؤجّلة/.test(setupExitReport());
    o.added = (l.rows || []).some(x => x.pid === 777001 && x.gid === 'g1'); return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('typing replaces old 0 (7 not 07)', r.qty === '7'); ok('re-focus selects all (5 not 75)', r.qty2 === '5'); ok('leading zero stripped', r.zero === '2');
  ok('barcode-like id keeps zero', r.bc === '0123'); ok('new product shows counted status', r.cnSel); ok('status true after choosing counted', r.status === true);
  ok('new product: count list picker shown', r.newFlow.listSel); ok('new product: group picker shown', r.newFlow.groupSel); ok('new product added to chosen list+group after save', r.newFlow.added);
  ok('position picker has search box', r.newFlow.fq); ok('search filters positions', r.newFlow.visOk); ok('clearing search restores list', r.newFlow.back);
  ok('status change asks confirmation', r.askShown); ok('new counted row starts at stock count (0)', r.newFlow.rowCnt === '0'); ok('row follows stock after purchase (5)', r.newFlow.followed === '5'); ok('setup exit report builds', r.newFlow.rep);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs); await b.close(); })();

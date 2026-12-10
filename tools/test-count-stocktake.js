const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; userRole = 'owner';
    const mk = (id, name, qty, sc, pri) => ({ id, name, price: 10000, costPrice: 6000, qty, loose: 0, subCount: sc, subPrice: sc ? 1200 : 0, sellPri: pri || 'pack', counted: false });
    products.length = 0; products.push(mk(970001, 'StA', 5, 10, 'pack'), mk(970002, 'StB', 3, 10, 'part'), mk(970003, 'StC', 2, 0), mk(970004, 'StD', 0, 0));
    const l = { id: 'tcn1', name: 'T', date: '2026-01-01', apply: false, groups: [{ id: 'g1', name: 'A' }, { id: 'g2', name: 'B' }], rows: [
      { id: 'r1', gid: 'g1', pid: 970001, unit: 'pack', cnt: '2', price: '10000', ts: 1 }, { id: 'r2', gid: 'g1', pid: 970002, unit: 'pack', cnt: '3', price: '10000', ts: 2 },
      { id: 'r3', gid: 'g2', pid: 970003, unit: 'pack', cnt: '0', price: '10000', ts: 3 }, { id: 'r4', gid: 'g2', pid: 970004, unit: 'pack', cnt: '', price: '10000', ts: 4 }, { id: 'r5', gid: 'g2', pid: 970001, unit: 'part', cnt: '4', price: '1200', ts: 5 }] };
    cnEnsureDom(); cnLists = [l]; cnStoreLocal(); cnCur = l;
    o.valCur = cnValSum(l.rows, 'cur'); o.valParts = cnValSum(l.rows, 'parts'); o.valPrio = cnValSum(l.rows, 'prio');
    const st = cnStatus(l); o.st = [st.total, st.counted, st.left];
    cnListRender(); const heads = [...document.querySelectorAll('.cn-row .cn-n')].map(e => e.textContent.replace(/[▲▼\s]/g, '')); o.nums = heads;
    o.secs = cnSections(l, 'all', { hz: true }).map(s => s.rows.length);
    const x = cnExcelBuild(l, { mode: 'parts', hz: true }); o.xl = !!x;
    cnHubRender(); o.hub = !!document.querySelector('.cn-stat') && document.querySelector('.cn-stat').textContent.includes('حالة الجرد');
    // نموذج المادة
    cnFormLoad(products[0]); document.getElementById('fCnBox') ; o.formBox = !!document.getElementById('fCnBox');
    products.push(mk(970005, 'StE', 1, 0)); cnFormLoad(products[0]); cnFormPickList('tcn1'); cnFormPickGroup('g1'); o.closed = document.querySelectorAll('#fCnBox .cn-fi').length === 0 && !!document.querySelector('#fCnBox .cn-fcur i'); cnFormOpen(); o.drawn = document.getElementById('fCnBox').querySelectorAll('.cn-fi').length;
    cnFm = { pid: 970003, list: 'tcn1', group: 'g1', ref: 970001, below: false, dirty: true, had: true }; cnCur = null; cnFormApply(); o.moved = l.rows.filter(r => r.pid === 970003).map(r => r.gid); o.order = cnProdOrder(l, 'g1');
    cnFormLoad(products.find(x => x.id === 970005)); cnFormPickList('tcn1'); cnFormPickGroup('g1'); cnFormRef(970002); cnFormBelow(false); o.pos = cnFormPos(); cnFormApply(); o.order2 = cnProdOrder(l, 'g1'); o.addedRows = l.rows.filter(r => r.pid === 970005).length;
    { const rr = l.rows.find(x => x.pid === 970002 && x.unit === 'pack'); const v = cnValRow(rr, 'prio', true), u = cnValRow({ ...rr, cnt: '' }, 'parts', true); o.blankV = [v.unit, v.price, u.unit, u.price]; o.blankNone = cnValRow({ ...rr, cnt: '' }, 'parts', false); }
    { const l2 = { rows: [{ id: 'a', pid: 970002, unit: 'pack', cnt: '3', price: '10000' }, { id: 'b', pid: 970002, unit: 'part', cnt: '4', price: '1200' }, { id: 'c', pid: 970001, unit: 'pack', cnt: '1', price: '10000' }] }; const v = cnView(l2.rows, 'prio', false); o.merged = v.map(e => [e.r.pid, e.v.unit, e.v.cnt, e.v.total]); }
    { cnFormLoad(products.find(x => x.id === 970001)); o.hasP = !!document.getElementById('fCnP') && !!document.getElementById('fCnU'); document.getElementById('fCnP').value = '7'; cnFormCnt(); o.cnted = cnFm.counted;
      l.apply = false; cnFormApply(); await new Promise(r => setTimeout(r, 50)); o.rowCnt = l.rows.find(x => x.pid === 970001 && x.unit === 'pack').cnt; }
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('cur total', r.valCur === 2 * 10000 + 3 * 10000 + 0 + 4 * 1200);
  ok('parts total (boxes->parts)', r.valParts === 2 * 10 * 1200 + 3 * 10 * 1200 + 0 + 4 * 1200);
  ok('priority total (only part-priority converted)', r.valPrio === 2 * 10000 + 3 * 10 * 1200 + 4 * 1200);
  ok('status counts', r.st[0] === 4 && r.st[1] === 3 && r.st[2] === 1);
  ok('numbering restarts per group', JSON.stringify(r.nums) === JSON.stringify(['1', '2', '2', '1', '2', '3']));
  ok('hide zero removes zero-count rows', r.secs.join() === '3,2');
  ok('excel builds with options', r.xl); ok('hub shows status box', r.hub); ok('form box exists', r.formBox);
  ok('form lists group items only after tapping the number', r.closed && r.drawn >= 1);
  ok('form moves product above chosen item', r.moved.every(g => g === 'g1') && r.order.join() === '970003,970001,970002');
  ok('form adds product to list at chosen spot', r.addedRows >= 1 && r.pos === 2 && r.order2.join() === '970003,970001,970005,970002');
  ok('blank mode keeps unit/price by mode', r.blankV.join() === 'part,1200,part,1200' && r.blankNone === null);
  ok('converted boxes merge into the part row', JSON.stringify(r.merged) === JSON.stringify([[970002, 'part', 34, 40800], [970001, 'pack', 1, 10000]]));
  ok('count field fixes count in list and marks counted', r.hasP && r.cnted && r.rowCnt === '7');
  ok('no page errors', !errs.length); await b.close(); })();

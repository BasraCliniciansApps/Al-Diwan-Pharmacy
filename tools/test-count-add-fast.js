// إضافة مادة جديدة من البحث إلى قائمة جرد كبيرة بعرض «كل المجموعات»: لا تُرسم الأسطر كلها، ويُعرض مجموعة المادة
const { chromium } = require('playwright');
let fails = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 780 } });
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(2500);
  const r = await pg.evaluate(async () => {
    products.length = 0; for (let i = 1; i <= 1200; i++) products.push({ id: i, name: 'SETTOL Drug ' + i, price: 1000, qty: 3 });
    const groups = []; for (let g = 0; g < 10; g++) groups.push({ id: 'g' + g, name: 'مجموعة ' + g });
    const rows = []; for (let i = 1; i <= 900; i++) rows.push({ id: 'r' + i, gid: 'g' + (i % 10), pid: i, unit: 'pack', cnt: '1', price: 1000, ts: i });
    localStorage.setItem(CN_LS, JSON.stringify([{ id: 'LB', name: 'جرد', date: '2026-11-11', groups, rows }])); window.cnAllowed = () => true; cnEnsureDom(); document.getElementById('cnOv').style.display = 'flex'; cnOpenFlag = true; cnLists = cnLocal(); cnOpenList('LB');
    await new Promise(r => setTimeout(r, 800));
    cnTarget = 'g9'; const t = performance.now(); cnAddProduct(1100); await new Promise(r => setTimeout(r, 50));
    const nr = cnCur.rows.find(x => x.pid === 1100);
    return { ms: performance.now() - t, rowIn: !!(nr && document.getElementById('cnr-' + nr.id)), dom: document.querySelectorAll('#cnList .cn-row').length, sel: [...cnSel], resHidden: document.getElementById('cnRes').style.display === 'none' };
  });
  ok(r.rowIn, 'المادة الجديدة ظاهرة'); ok(r.sel.length === 1 && r.sel[0] === 'g9', 'العرض انتقل إلى مجموعة المادة'); ok(r.dom < 200, 'لم تُرسم كل الأسطر (' + r.dom + ')'); ok(r.resHidden, 'صندوق النتائج مغلق'); ok(r.ms < 600, 'زمن الإضافة معقول (' + Math.round(r.ms) + ' م.ث)');
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

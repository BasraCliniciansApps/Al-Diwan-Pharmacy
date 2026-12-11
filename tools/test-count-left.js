const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 380, height: 780 } });
  let f = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) f++; };
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(1500);
  const r = await pg.evaluate(() => {
    products.length = 0; products.push({ id: 1, name: 'A', price: 1000 }, { id: 2, name: 'B', price: 500 });
    const l = { id: 'L1', name: 'قائمة', date: '2026-12-11', groups: [], rows: [{ id: 'r1', gid: '', pid: 1, unit: 'pack', cnt: 3, ts: 1 }, { id: 'r2', gid: '', pid: 2, unit: 'pack', cnt: '', ts: 2 }] };
    localStorage.setItem(CN_LS, JSON.stringify([l]));
    window.cnAllowed = () => true; cnEnsureDom(); document.getElementById('cnOv').style.display = 'flex'; cnHubRender();
    const had = !!document.querySelector('.cn-stgb');
    cnLeft('L1'); const t = document.getElementById('cnBox').innerText;
    const rows = document.querySelectorAll('.cn-prow').length;
    cnLeftGo('L1', 'r2'); const inList = cnScr === 'list' && !!document.getElementById('cnr-r2');
    return { had, rows, inList, t };
  });
  ok(r.had, 'left box clickable'); ok(r.rows === 1, 'one uncounted'); ok(r.inList, 'opens row in list');
  await b.close(); process.exit(f ? 1 : 0);
})();

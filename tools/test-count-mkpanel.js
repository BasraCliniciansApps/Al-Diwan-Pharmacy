const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 380, height: 780 } });
  let f = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) f++; };
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(1500);
  const r = await pg.evaluate(() => {
    window.cnAllowed = () => true; userRole = 'owner';
    products.length = 0;
    products.push({ id: 1, name: 'A', price: 1300, costPrice: 1000, qty: 10, counted: true, pricing: 'manual' },
                  { id: 2, name: 'B', price: 1500, costPrice: 1000, qty: 10, counted: true, pricing: 'auto' },
                  { id: 3, name: 'C', price: 1000, costPrice: 800, qty: 5 });
    localStorage.setItem(CN_LS, JSON.stringify([{ id: 'L', name: 'ق', date: '2026-12-12', groups: [], rows: [] }]));
    cnEnsureDom(); document.getElementById('cnOv').style.display = 'flex'; cnHubRender();
    const t = document.getElementById('cnBox').innerText;
    userRole = 'user'; cnHubRender(); const t2 = document.getElementById('cnBox').innerText;
    return { t, t2 };
  });
  ok(/هامش الربح للمواد المجرودة/.test(r.t), 'panel shown to owner');
  ok(/40%/.test(r.t), 'overall 40% (28000/... check)'); ok(/30%/.test(r.t), 'ministry 30%'); ok(/50%/.test(r.t), 'free 50% and ministry share 50%');
  ok(!/هامش الربح للمواد المجرودة/.test(r.t2), 'hidden for non-owner');
  await b.close(); process.exit(f ? 1 : 0);
})();

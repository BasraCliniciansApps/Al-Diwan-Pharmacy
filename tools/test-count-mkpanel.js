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
    const t = document.getElementById('cnBox').textContent;
    userRole = 'user'; cnHubRender(); const t2 = document.getElementById('cnBox').textContent;
    return { t, t2 };
  });
  ok(/الربح للمواد المجرودة/.test(r.t), 'panel shown to owner');
  ok(/40%\s*28\.6%/.test(r.t.replace(/\n/g,' ')), 'overall 40% / 28.6%'); ok(/30%\s*23\.1%/.test(r.t.replace(/\n/g,' ')), 'ministry 30% / 23.1%'); ok(/50%\s*33\.3%/.test(r.t.replace(/\n/g,' ')), 'free 50% / 33.3%');
  ok(!/الربح للمواد المجرودة/.test(r.t2), 'hidden for non-owner');
  await b.close(); process.exit(f ? 1 : 0);
})();

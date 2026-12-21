// لوحة الربح: بطاقة «غير مجرودة» تفتح قائمة بالمواد الموجودة بالمخزن غير المجرودة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; const o = {};
    products = [{ id: 'a', name: 'AAA', qty: 3, counted: true }, { id: 'b', name: 'BBB', qty: 2 }, { id: 'c', name: 'CCC', qty: 0, loose: 4 }, { id: 'd', name: 'DDD', qty: 0 }, { id: 'e', name: 'EEE', qty: 5, arch: true }];
    const h = cnMkPanelHtml(); o.tile = /cnUncList\(\)/.test(h) && h.includes('غير مجرودة<b>2');
    cnOpenFlag = true; document.getElementById('cnOv') || document.body.insertAdjacentHTML('beforeend', '<div id="cnOv"><div id="cnBox"></div></div>');
    cnUncList(); const box = document.getElementById('cnBox'); o.rows = box.querySelectorAll('.cn-prow').length === 2 && box.textContent.includes('BBB') && box.textContent.includes('CCC') && !box.textContent.includes('DDD') && !box.textContent.includes('AAA');
    products = products.map(p => Object.assign({}, p, { counted: true })); o.noTile = !/cnUncList\(\)/.test(cnMkPanelHtml());
    let went = ''; window.cnLeftGo = (l, r) => { went = l + '/' + r; }; window.cnLocal = () => [{ id: 'L1', rows: [{ id: 'R9', pid: 'b' }] }]; cnUncOpen('b'); o.goes = went === 'L1/R9'; o.btn = !document.querySelector('#cnBox .cn-pa');
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('tile clickable only when there are uncounted items', r.tile && r.noTile); ok('list shows exactly in-stock uncounted items', r.rows); ok('row opens the item at its place in the count list, no extra button', r.goes && r.btn); ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

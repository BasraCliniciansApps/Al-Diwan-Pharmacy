// قائمة النواقص المفتوحة تتحدّث فوراً بعد تغيير البدائل من بطاقة المادة (دون إغلاقها وفتحها)
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 780 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4000);
  const r = await pg.evaluate(async () => { document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; writesAllowed = () => true; saveProductsPub = async () => true; window.dhAltLinkIds = async (ids, g) => { const gid = g || 'G-T1'; ids.forEach(id => { const p = products.find(x => x.id === id); if (p) p.subGid = gid; }); return true; };
    const mk = (id, n, qty) => ({ id, name: n, price: 3000, qty, loose: 0, costPrice: 1000, expiryDate: '2029-01', expiryDates: ['2029-01'] });
    products.push(mk(97001, 'ALT-A', 0), mk(97002, 'ALT-B', 9));
    const o = {}; ndEnsureDom(); ndOpenFlag = true; ndScr = 'list'; ndEnsureDom();
    const box = document.getElementById('ndBox'); box.innerHTML = '<div id="ndRows">old</div><button id="ndIssueBtn"></button>';
    const before = ndExtras(products.find(x => x.id === 97001), {}); o.noAltBefore = !/nd-alt/.test(before);
    // ربط البدائل من بطاقة المادة (المسار الحقيقي) ثم تحديث القائمة
    altForm = { self: 97001, base: [], cur: [97002] }; await altFormApply({ id: 97001 });
    o.altNow = /nd-alt/.test(ndExtras(products.find(x => x.id === 97001), {}));
    o.redrawn = document.getElementById('ndRows').textContent !== 'old';
    ndOpenFlag = false; document.getElementById('ndRows').textContent = 'keep'; ndRefresh(); o.closedUntouched = document.getElementById('ndRows').textContent === 'keep';
    return o; });
  const bad = Object.entries(r).filter(([k, v]) => !v).map(([k]) => k);
  console.log((bad.length ? 'FAIL ' + bad.join(',') : 'ok ') + JSON.stringify(r)); if (errs.length) console.log(errs);
  console.log('fail=' + (bad.length ? 1 : 0)); await b.close(); process.exit(bad.length ? 1 : 0); })();

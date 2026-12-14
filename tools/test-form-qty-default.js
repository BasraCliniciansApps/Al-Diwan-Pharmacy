// مادة جديدة: لا عدد افتراضي ولا جرد تلقائي، وتصفير أعداد الدفعات يُصفّر العدد العام ولا يعود إلى 5
const { chromium } = require('playwright');
let fails = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 780 } }); const errs = []; pg.on('pageerror', e => errs.push(e.message));
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(2500);
  const r = await pg.evaluate(async () => { const o = {}; const q = () => document.getElementById('fQty'), w = ms => new Promise(r => setTimeout(r, ms));
    openFormModal(); await w(400); o.def = q().value;
    document.getElementById('fName').value = 'ZZ'; addExpiryRow('2027-09'); await w(200); const res = fbtResult(); o.noQty = res.live.length === 0 && res.bt === null;
    // تحرير مادة لها دفعة 5: تصفير العدد لا يعيد 5
    products.push({ id: 987654, name: 'T', brand: 'B', price: 1000, qty: 5, bt: [{ e: '2027-09', q: 5, l: 0 }], department: activeDept }); openFormModal(987654); await w(400);
    o.loaded = q().value; o.ro = q().readOnly; fbtSet(0, 'q', '0'); await w(100); o.afterZero = q().value; const r2 = fbtResult(); o.liveAfter = r2.live.length; o.ro2 = q().readOnly;
    return o; });
  console.log(JSON.stringify(r));
  ok(r.def === '0', 'العدد الافتراضي لمادة جديدة صفر'); ok(r.noQty, 'تاريخ بلا عدد لا يُنشئ دفعة بعدد');
  ok(r.loaded === '5' && r.ro, 'مادة بدفعة 5: العدد يتبع الدفعات'); ok(r.afterZero === '0' && r.liveAfter === 0 && !r.ro2, 'تصفير الدفعة يُصفّر العدد ولا يعود 5');
  ok(errs.length === 0, 'لا أخطاء صفحة ' + errs.join('|'));
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

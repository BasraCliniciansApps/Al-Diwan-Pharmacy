// الإيصال الحراري «العالمي»: يُرسم بعرض منطقة الطباعة، ويظهر في المعاينة مع مفتاح التصميم، والحالي يبقى الافتراضي
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 430, height: 900 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; o.def = rcStyle(); 
    bill = { no: 'INV-1F22-0120', date: '2026-12-14', customer: 'أحمد (تحسس)', doctor: 'د. علي', notes: 'ابنه سنة ونصف يتحسس من بنسلين', discount: '500', paid: '5000', issuedTs: '2026-12-14T09:41:00', items: [
      { pid: 1, name: 'Larius | 100 ml Oral Syrup | PIONEER', qty: 1, price: 3500, exp: '2028-08' }, { pid: 2, name: 'BRUFEN 100mg/5ml | 100 ml Pediatric Syrup | Abbott', qty: 1, price: 6250 }, { pid: 3, name: 'Iotus Classic Pocket Tissue | 10 Piece | Shamsan', qty: 3, price: 250 }] };
    readInvoiceFields = () => {};
    const p576 = await rcCapture(576), p384 = await rcCapture(384);
    const dim = s => new Promise(ok => { const i = new Image(); i.onload = () => ok([i.naturalWidth, i.naturalHeight]); i.src = s; });
    o.d576 = await dim(p576); o.d384 = await dim(p384); o.hostGone = !document.querySelector('.rc-host');
    rcStyleSet('intl'); o.set = rcStyle(); pvThermalReceipt(null, 576, 'x', true); await new Promise(r => setTimeout(r, 1500));
    o.open = !!document.getElementById('pvOv'); o.styleBtns = document.querySelectorAll('#pvOv .pv-seg button[data-s]').length; o.on = (document.querySelector('#pvOv .pv-seg button[data-s].on') || {}).dataset && document.querySelector('#pvOv .pv-seg button[data-s].on').dataset.s;
    return o; });
  await pg.screenshot({ path: '/tmp/rcp-intl.png' });
  const r2 = await pg.evaluate(async () => { const o = {}; document.querySelector('#pvOv .pv-seg button[data-s="cur"]').click(); await new Promise(r => setTimeout(r, 1800)); o.curSaved = rcStyle(); o.imgs = document.querySelectorAll('#pvOv .pv-pg img').length; rcStyleSet('cur'); document.querySelector('#pvOv .pv-b.no').click(); return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify([r, r2])); process.exitCode = 1; } };
  ok('international design is the default now', r.def === 'intl');
  ok('rendered at exact print width (576 / 384 dots)', r.d576[0] === 576 && r.d384[0] === 384 && r.d576[1] > 600);
  ok('temp element removed', r.hostGone);
  ok('preview shows design switch and follows saved style', r.open && r.styleBtns === 2 && r.on === 'intl');
  ok('switching back to current design works', r2.curSaved === 'cur' && r2.imgs === 1);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

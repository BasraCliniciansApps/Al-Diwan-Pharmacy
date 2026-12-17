// زر «معاينة حرارية»: يعرض الإيصال بلا طباعة، ويمكن إيقافه من الإعدادات
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; const btn = document.getElementById('billThermPvBtn');
    o.exists = !!btn; o.onclick = btn && btn.getAttribute('onclick'); o.hasIcon = !!(btn && btn.querySelector('svg')); o.defOn = pvBtnOn();
    o.shownByDefault = !btn.classList.contains('pv-off');
    pvBtnSet(false); o.hiddenOff = btn.classList.contains('pv-off') && !pvBtnOn();
    pvBtnSet(true); o.shownOn = !btn.classList.contains('pv-off');
    pvBtnSet(false); pvSet(true); o.keepOther = pvOn() === true && pvBtnOn() === false; pvSet(false); pvBtnSet(true);
    pvRenderSetting(); o.setRow = !!document.getElementById('pvBtnSw') && document.getElementById('pvBtnSw').checked;
    const sw = document.getElementById('pvBtnSw'); sw.checked = false; sw.dispatchEvent(new Event('change')); o.swOff = !pvBtnOn(); sw.checked = true; sw.dispatchEvent(new Event('change')); o.swOn = pvBtnOn();
    // الزر ينقل لتبويب «معاينة الفاتورة» بالوضع الحراري (التفاصيل في test-bill-prev.js)
    bill = { no: 'T1', items: [{ pid: 1, name: 'x', qty: 1, price: 1000 }] }; readInvoiceFields = () => {};
    pvCaptureBill = async () => { const c = document.createElement('canvas'); c.width = 600; c.height = 900; const x = c.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, 600, 900); return c.toDataURL('image/png'); };
    pvThermalOpen(); await new Promise(r => setTimeout(r, 1500)); o.goes = currentBillTab === 'prev' && prevMode() === 'th';
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('button exists with icon, calls pvThermalOpen', r.exists && r.hasIcon && r.onclick === 'pvThermalOpen()');
  ok('on by default', r.defOn && r.shownByDefault);
  ok('can be hidden and re-shown', r.hiddenOff && r.shownOn);
  ok('does not touch the other preview setting', r.keepOther);
  ok('settings toggle row works', r.setRow && r.swOff && r.swOn);
  ok('button opens the preview tab in thermal mode', r.goes);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

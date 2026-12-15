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
    // معاينة: قائمة فارغة → التنبيه المعتاد، وإلا تُعرض بلا زر طباعة
    let warned = 0; const rp = printInvoice; printInvoice = () => { warned++; }; readInvoiceFields = () => {};
    bill = { items: [] }; await pvThermalOpen(); o.emptyWarn = warned === 1; printInvoice = rp;
    bill = { no: 'T1', items: [{ pid: 1, name: 'x', qty: 1, price: 1000 }] };
    pvCaptureBill = async () => { const c = document.createElement('canvas'); c.width = 600; c.height = 900; const x = c.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, 600, 900); x.fillStyle = 'black'; x.fillRect(20, 20, 300, 40); return c.toDataURL('image/png'); };
    pvThermalOpen(); await new Promise(r => setTimeout(r, 900));
    const ov = document.getElementById('pvOv'); o.open = !!ov; o.noPrintBtn = !!ov && !ov.querySelector('.pv-b.go'); o.hasPdf = !!ov && !!ov.querySelector('.pv-b.pdf'); o.seg = ov ? ov.querySelectorAll('.pv-seg button[data-w]').length : 0;
    o.imgW = ov ? ov.querySelector('.pv-pg img').naturalWidth : 0;
    if (ov) { ov.querySelector('.pv-seg button[data-w="576"]').click(); await new Promise(r => setTimeout(r, 900)); o.imgW80 = document.querySelector('#pvOv .pv-pg img').naturalWidth; ov.querySelector('.pv-b.no').click(); }
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('button exists with icon, calls pvThermalOpen', r.exists && r.hasIcon && r.onclick === 'pvThermalOpen()');
  ok('on by default', r.defOn && r.shownByDefault);
  ok('can be hidden and re-shown', r.hiddenOff && r.shownOn);
  ok('does not touch the other preview setting', r.keepOther);
  ok('settings toggle row works', r.setRow && r.swOff && r.swOn);
  ok('empty bill keeps usual warning', r.emptyWarn);
  ok('preview opens without print button, with PDF and 58/80 toggle', r.open && r.noPrintBtn && r.hasPdf && r.seg === 2);
  ok('paper image: 57.5 mm (460 dots) / 79.5 mm (636 dots)', r.imgW === 460 && r.imgW80 === 636);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

// طباعة USB: محاكاة إضافة DiwanUsb (بلا جهاز حقيقي) والتحقق من أوامر ESC/POS المرسلة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 780 } }), pg = await ctx.newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.addInitScript(() => {
    window.__sent = null;
    const du = { list: async () => ({ devices: [{ key: '1:2', name: 'Xprinter' }] }), print: async o => { window.__sent = o; } };
    window.Capacitor = { isNativePlatform: () => true, Plugins: { DiwanUsb: du } };
  });
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {};
    o.hasDU = NAT.plugins().DU;
    const cv = document.createElement('canvas'); cv.width = 100; cv.height = 40; const c = cv.getContext('2d'); c.fillStyle = '#fff'; c.fillRect(0, 0, 100, 40); c.fillStyle = '#000'; c.fillRect(0, 0, 100, 20);
    const b64 = await NAT.pngToEscPos(cv.toDataURL('image/png'), 384), u = Uint8Array.from(atob(b64), x => x.charCodeAt(0));
    o.head = Array.from(u.slice(0, 13)); o.len = u.length; o.tail = Array.from(u.slice(-7));
    // اختيار الطابعة وحفظها
    NAT.setCfg({ conn: 'usb' }); o.key = await NAT.usbChoose(); o.cfg = NAT.cfg();
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('USB plugin detected', r.hasDU === true);
  // ESC @ ESC a 1 GS v 0 m=0 xL=48 xH=0 yL yH
  ok('header: init, center, raster cmd with 48 bytes/row', r.head.slice(0, 10).join() === [0x1B, 0x40, 0x1B, 0x61, 1, 0x1D, 0x76, 0x30, 0, 48].join());
  const H = Math.round(40 * 384 / 100); ok('height encoded', r.head[11] + r.head[12] * 256 === Math.min(128, H));
  ok('feed + cut at end', r.tail.join() === [0x1B, 0x64, 5, 0x1D, 0x56, 0x42, 0].join());
  ok('payload size = head + rows*48 (+ per-band headers)', r.len > 13 + H * 48 && r.len < 13 + H * 48 + 40 + 10);
  ok('usbChoose saves key + name', r.key === '1:2' && r.cfg.usbKey === '1:2' && r.cfg.usbName === 'Xprinter');
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();
// نافذة طريقة الطباعة (البيع): خياران للحرارية داخل تطبيق الأندرويد، وخيار واحد فقط خارجه
(async () => { const { chromium: c2 } = require('playwright'); const b = await c2.launch(); const res = {};
  for (const native of [true, false]) {
    const ctx = await b.newContext({ viewport: { width: 390, height: 780 } }), pg = await ctx.newPage();
    if (native) await pg.addInitScript(() => { window.Capacitor = { isNativePlatform: () => true, Plugins: { DiwanUsb: {} } }; });
    await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
    res[native] = await pg.evaluate(async () => { setTimeout(() => { window.__t = [...document.querySelectorAll('.p2-pm b')].map(e => e.textContent); Swal.clickCancel(); }, 400); await p2AskMode(); return window.__t; });
    await ctx.close();
  }
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(res)); process.exitCode = 1; } };
  ok('app: PDF, normal, thermal BT, thermal USB', res[true].length === 4 && res[true][3].includes('USB'));
  ok('browser: no USB option', res[false].length === 3 && !res[false].join().includes('USB'));
  await b.close(); })();

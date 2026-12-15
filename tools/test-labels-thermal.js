// ملصقات الباركود على الطابعة الحرارية (رول): محاكاة إضافة USB والتحقق من الصور وأوامر ESC/POS
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 780 } }), pg = await ctx.newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.addInitScript(() => {
    window.__sent = [];
    const du = { list: async () => ({ devices: [{ key: '1:2', name: 'Xprinter' }] }), print: async o => { window.__sent.push(o); } };
    window.Capacitor = { isNativePlatform: () => true, Plugins: { DiwanUsb: du } };
    localStorage.setItem('diwanNative', JSON.stringify({ conn: 'usb', usbKey: '1:2', paper: 80 }));
  });
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {};
    const items = [{ id: 1, name: 'Panadol Extra 500mg | 24 Tablet | GSK', price: 3500, bc: '2000000000015', exp: '12/2027' }, { id: 2, name: 'فيتامين د ثلاثة آلاف وحدة', price: 5000, bc: '6281000123456', exp: '' }];
    lblOpen(items); await new Promise(r => setTimeout(r, 600));
    o.hasTarget = !!document.getElementById('lbTarget');
    const t = document.getElementById('lbTarget'); t.value = 'th'; t.dispatchEvent(new Event('change', { bubbles: true })); await new Promise(r => setTimeout(r, 400));
    o.thShown = !document.getElementById('lbTh').hidden; o.a4Hidden = document.getElementById('lbA4').hidden;
    o.preview = !!document.querySelector('#lbPv img.lbl-thimg') && document.querySelector('#lbPv img').src.startsWith('data:image/png');
    o.cfg = lblCfg().target;
    // أبعاد: ورق 80 ملم (576 نقطة)، ملصق 50×25 → 400×200، ملصق واحد بالصف
    const c = lblCfg(); o.d = lblThDims(c);
    // الطباعة: 5 ملصقات (نسختان لكل مادة + ...)
    lblAskHow = async () => 'usb'; c.copies = 3;
    Swal.close(); await lblPrintThermal(c, items);
    await new Promise(r => setTimeout(r, 800));
    o.sent = window.__sent.map(s => { const u = Uint8Array.from(atob(s.data), x => x.charCodeAt(0)); return { key: s.key, len: u.length, head: Array.from(u.slice(0, 10)), tail: Array.from(u.slice(-4)) }; });
    // 50×15 و 3 بالصف على ورق 58؟ (تحقق من حساب الأعمدة)
    NAT.setCfg({ paper: 58 }); const c2 = lblCfg(); c2.th = Object.assign({}, c2.th, { size: '30x20', cols: 0 }); o.d58 = lblThDims(c2);
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('target select exists in app', r.hasTarget);
  ok('thermal panel shown, A4 hidden, preview image', r.thShown && r.a4Hidden && r.preview && r.cfg === 'th');
  ok('80mm paper: 576 dots, label 400x200, 1 per row', r.d.pd === 576 && r.d.wd === 400 && r.d.hd === 200 && r.d.cols === 1);
  // 6 ملصقات × (200+24 فاصل) = 1344 نقطة + 80 تغذية = 1424 صفاً × 72 بايت
  const rows = 6 * (200 + 24) + 80;
  ok('one USB job with raster header 72 bytes/row', r.sent.length === 1 && r.sent[0].key === '1:2' && r.sent[0].head.slice(0, 10).join() === [0x1B, 0x40, 0x1B, 0x61, 1, 0x1D, 0x76, 0x30, 0, 72].join());
  ok('payload = rows * 72 + band headers, no feed/cut tail', r.sent[0].len === 5 + Math.ceil(rows / 128) * 8 + rows * 72 && r.sent[0].tail.join() !== [0x1D, 0x56, 0x42, 0].join());
  ok('58mm paper with 30x20 labels → 1 per row (48mm wide, gap 2)', r.d58.pd === 384 && r.d58.cols === 1);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

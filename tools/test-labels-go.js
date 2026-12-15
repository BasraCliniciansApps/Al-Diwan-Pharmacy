// زر «طباعة» في نافذة الملصقات: يسأل عن الطريقة (PDF / عادية / حرارية بلوتوث / حرارية USB) ثم تعود النافذة بحالتها
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), ctx = await b.newContext({ viewport: { width: 390, height: 780 } }), pg = await ctx.newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.addInitScript(() => { window.Capacitor = { isNativePlatform: () => true, Plugins: { DiwanUsb: {} } }; });
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}, wait = ms => new Promise(r => setTimeout(r, ms));
    const items = [{ id: 1, name: 'Test Item', price: 1000, bc: '2000000000015' }];
    lblOpen(items); await wait(600);
    const calls = []; const realPdf = lblPdf;
    lblPrint = async c => { calls.push(['normal', c.target]); }; lblPrintThermal = async (c, it, how) => { calls.push(['thermal', c.target, how]); };
    const press = async mode => { p2AskMode = async () => mode; Swal.clickConfirm(); await wait(900); };
    await press('normal'); o.reopenedAfterNormal = Swal.isVisible() && !!document.getElementById('lbSheet');
    await press('thermal'); await press('thermal-usb'); await press('');
    o.calls = calls;
    // PDF مباشر: A4 ثم رول
    let saved = []; window.dlTry = async (blob, name) => { const u = new Uint8Array(await blob.arrayBuffer()); saved.push({ name, head: String.fromCharCode(...u.slice(0, 5)), size: u.length }); return 'downloaded'; };
    await press('pdf'); await wait(3500); o.a4pdf = saved.slice();
    const t = document.getElementById('lbTarget'); t.value = 'th'; t.dispatchEvent(new Event('change', { bubbles: true })); await wait(400);
    await press('pdf'); await wait(3500); o.rollpdf = saved.slice(1);
    o.noPreviewOverlay = !document.getElementById('pvOv');
    // معاينة حقيقية بمقياس الورق + عرض الملصق بكل القياسات (بلا زر طباعة)
    o.thPreviewImg = !!document.querySelector('#lbPv img.lbl-thimg');
    lblThAll(); for (let k = 0; k < 20 && !document.querySelector('#pvOv img'); k++) await wait(500); await wait(500);
    o.sizeImgs = document.querySelectorAll('#pvOv img').length; o.noGo = !document.querySelector('#pvOv .pv-b.go'); o.caps = [...document.querySelectorAll('#pvOv figcaption')].map(x => x.textContent);
    // مشاركة PDF من المعاينة: في التطبيق تُحفظ نسخة ثم تُفتح المشاركة
    let shared = null, kept = null; NAT.shareFile = async (blob, name) => { shared = name; return 'shared'; }; NAT.saveBlob = async (blob, name) => { kept = name; return 'Documents/' + name; };
    document.querySelector('#pvOv .pv-b.pdf').click(); await wait(4500); o.shared = shared; o.kept = kept;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('normal → A4 print, dialog reopens with state', r.calls[0] && r.calls[0].join() === 'normal,a4' && r.reopenedAfterNormal);
  ok('thermal bt / usb → roll layout with the chosen connection', r.calls[1].join() === 'thermal,th,bt' && r.calls[2].join() === 'thermal,th,usb');
  ok('dismissing prints nothing', r.calls.length === 3);
  ok('PDF direct (A4 layout) saves a real PDF', r.a4pdf.length === 1 && r.a4pdf[0].head === '%PDF-' && r.a4pdf[0].size > 1000);
  ok('PDF direct (roll layout) saves a real PDF, no preview', r.rollpdf.length === 1 && r.rollpdf[0].head === '%PDF-' && r.noPreviewOverlay);
  ok('roll preview in dialog is a paper-width strip image', r.thPreviewImg);
  ok('all-sizes view: image per size, no print button', r.sizeImgs >= 5 && r.noGo && r.caps[0].includes('50×25'));
  ok('PDF button in preview saves a copy and opens share', r.shared === 'sizes.pdf' && r.kept === 'sizes.pdf');
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

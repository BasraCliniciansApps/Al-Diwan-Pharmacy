const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; userRole = 'owner';
    const mk = (id, name, extra) => Object.assign({ id, name, price: 1000, qty: 50, loose: 0, subCount: 0, counted: true }, extra || {});
    products.length = 0; products.push(mk(970001, 'Amp', { links: [{ pid: 970002, qty: 1 }, { pid: 970003, qty: 2 }], link: { pid: 970002, qty: 1 } }), mk(970002, 'Syringe'), mk(970003, 'Water'), mk(970004, 'Old', { link: { pid: 970002, qty: 3 } }), mk(970005, 'Arch', { arch: true }));
    o.n = lkListOf(products[0]).map(x => x.p.name + x.qty).join(','); o.legacy = lkListOf(products[3]).map(x => x.p.name + x.qty).join(',');
    // اقتراح بيع بالتلقائي: يضيف الاثنين
    const added = []; window.lkAutoOn = () => true; const ol = window.lkAddLinked; window.lkAddLinked = (l, n) => added.push(l.p.name + n); lkOffer(970001, 2, 'part'); await new Promise(r => setTimeout(r, 700)); o.added = added.join(','); window.lkAddLinked = ol;
    // النموذج
    document.body.insertAdjacentHTML('beforeend', '<div id="fLinkBox"></div>'); lkFormLoad(products[0]); o.rows = document.querySelectorAll('#fLinkBox .alt-chip').length; lkFormQty(1, '4'); const rd = lkFormRead(); o.read = rd.links.map(x => x.pid + ':' + x.qty).join(',') + '|' + rd.link.pid;
    // حفظ
    window.saveProductsDelta = async () => true; const ok = await lkSaveLinks(products[1], [{ pid: 970003, qty: 2 }, { pid: 970002, qty: 9 }].filter(x => x.pid !== 970002)); o.save = ok && products[1].link.pid === 970003 && products[1].links.length === 1;
    window.saveProductsDelta = async () => false; const bad = await lkSaveLinks(products[1], []); o.rollback = !bad && products[1].links.length === 1;
    // وسم المؤرشفة
    o.archTag = productPickHtml(products[4], 'x', '').includes('مؤرشفة') && !productPickHtml(products[1], 'x', '').includes('مؤرشفة'); return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('multiple links listed', r.n === 'Syringe1,Water2');
  ok('legacy single link still works', r.legacy === 'Syringe3');
  ok('sale offer adds all linked items (qty per piece)', r.added === 'Syringe2,Water4');
  ok('form shows rows and reads links + first link', r.rows === 2 && r.read === '970002:1,970003:4|970002');
  ok('save keeps link = first; rollback on failure', r.save && r.rollback);
  ok('archived tag in pick list', r.archTag);
  ok('no page errors', !errs.length); await b.close(); })();

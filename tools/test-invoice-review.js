// إصلاحات مراجعة الفواتير: تسلسل اللقطات، التبويب المخفي، تعليق سلة البيع، طرق الطباعة بعد التعديل، شريط التقدم والصلاحية، الملغاة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 844 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const w = ms => new Promise(r => setTimeout(r, ms)), o = {};
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; showView('bill'); await w(600);
    const mk = (id, extra) => Object.assign({ id, no: 'INV-' + id, date: '2026-12-14', customer: 'أحمد', issued: true, issuedAt: '2026-12-14', issuedTs: '2026-12-14T09:41:00', deducted: false, items: [{ pid: 1, name: 'X', qty: 1, price: 1000 }] }, extra || {});
    billAll = [mk('T1'), mk('T2', { cancelled: true })];
    // 1) ضغط سريع على 58/80: لا تبقى أنماط الشاشة معدّلة
    billOpenSaved('T1'); await w(1500);
    for (let i = 0; i < 4; i++) { document.querySelector('#billPrevBody [data-w="' + (i % 2 ? 384 : 576) + '"]').click(); await w(30); }
    await w(3500);
    o.cleanStyle = !/fixed|-12000/.test(document.getElementById('billView').style.cssText) && !/-12000/.test((document.getElementById('billPane-new') || { style: { cssText: '' } }).style.cssText);
    o.imgAfterRace = !!document.querySelector('#billPrevBody .pv-pg img');
    // 2) التبويب المخفي: لا يُصل إليه
    billListEdit('T1', 'data'); await w(800); try { Swal.close(); } catch (e) { /* */ } await w(300);
    billTab('new'); o.newRedirect = currentBillTab === 'issued';
    billTab('issued'); await w(300); billListEdit('T1', 'items'); await w(1200); o.editNoTab = currentBillTab !== 'new' && !!bill.editing;
    document.querySelector('.p2-btns .cx').click(); await w(800); document.querySelector('.swal2-cancel').click(); await w(400);
    p2EditExit && (window.__ign = 1);
    // 3) عدم ظهور زر «إلغاء الفاتورة» لمن لا يملك الصلاحية
    const sv = invCanOwn; invCanOwn = () => false; p2Render(); o.btnHidden = !document.querySelector('.p2-btns .cx'); invCanOwn = sv; p2Render(); o.btnBack = !!document.querySelector('.p2-btns .cx');
    // طرق الطباعة بعد «حفظ وطباعة»: نتحقق أن الدالة تسأل عن الطريقة
    o.src = p2SaveEdit_.toString().includes('p2AskMode') && p2SaveEdit_.toString().includes('p2PrintBy(mode)');
    p2Close(); try { cancelInvoiceEditNow(); } catch (e) { /* */ } await w(500);
    // 4) سلة بيع غير مصدرة: تُعلَّق قبل فتح فاتورة
    localStorage.removeItem(P2_HELD_KEY); billTab('issued'); await w(200);
    bill = emptyInvoice(); bill.items = [{ pid: 5, name: 'سلة', qty: 2, price: 500 }]; lsSet(BILL_LS.draft, JSON.stringify(bill));
    await billOpenSaved('T1'); await w(1200);
    const held = p2HeldGet(); o.held = held.length === 1 && held[0].bill.items[0].name === 'سلة' && bill.id === 'T1';
    // سلة ممتلئة: يسأل ويمكن الرفض
    localStorage.setItem(P2_HELD_KEY, JSON.stringify(new Array(P2_HELD_MAX).fill(0).map((_, i) => ({ id: 'h' + i, at: 1, tot: 1, bill: { items: [{}] } }))));
    bill = emptyInvoice(); bill.items = [{ pid: 5, name: 'سلة2', qty: 1, price: 500 }];
    const pr = billOpenSaved('T1'); await w(700); o.asks = !!document.querySelector('.swal2-popup') && /سلة بيع غير مصدرة/.test(document.querySelector('.swal2-title').textContent);
    document.querySelector('.swal2-cancel').click(); await pr; await w(300); o.kept = bill.items.length === 1 && bill.items[0].name === 'سلة2';
    localStorage.removeItem(P2_HELD_KEY);
    // 5) الفاتورة الملغاة: لا أزرار طباعة + علامة بالإيصال
    await billOpenSaved('T2'); await w(1500);
    o.cxActs = [...document.querySelectorAll('#billPrevBody .pvt-acts .pv-b')].map(x => x.textContent.trim());
    bill.cancelled = true; o.rcBand = rcHtml(576).includes('rc-cx');
    // الشعار منقّط (صورة PNG مولّدة) وليس icon.jpg
    const lg = await rcLogo(); o.logo = /^data:image\/png/.test(lg);
    // 6) شريط التقدّم عند إلغاء فاتورة
    let progs = []; const sp = Prog.start; Prog.start = function (t) { progs.push(t); return sp.apply(this, arguments); };
    billAll = [mk('T3')]; bill = JSON.parse(JSON.stringify(billAll[0])); const rr = cancelInvoice(bill); await w(700); const cf = document.querySelector('.swal2-confirm'); cf && cf.click(); await rr; await w(500);
    o.prog = progs.some(t => /إلغاء الفاتورة/.test(t)); Prog.start = sp;
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('rapid 58/80 taps leave the screen intact', r.cleanStyle && r.imgAfterRace);
  ok('hidden «new» tab is unreachable (redirects to issued)', r.newRedirect);
  ok('editing opens the POS without switching to the hidden tab', r.editNoTab);
  ok('cancel-invoice button hidden when not permitted, shown otherwise', r.btnHidden && r.btnBack);
  ok('«save and print» in edit asks for the print method', r.src);
  ok('unissued cart is held before opening an invoice', r.held);
  ok('full held list: asks before discarding; declining keeps the cart', r.asks && r.kept);
  ok('cancelled invoice: no print button (PDF save + share only), receipt band, dithered logo', r.cxActs.length === 2 && /PDF/.test(r.cxActs[0]) && !r.cxActs.some(x => x === 'طباعة') && r.rcBand && r.logo);
  ok('cancel shows the progress bar', r.prog);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

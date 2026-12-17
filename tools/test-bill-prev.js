// تبويب «معاينة الفاتورة»: مفتاح A4/حرارية، أزرار كل وضع، فتح الصادرة عليه، مسح الباركود، رقم التسجيل و«إلى شركة»
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 430, height: 900 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}, wait = ms => new Promise(r => setTimeout(r, ms));
    const tabBtn = document.querySelector('#billTabs button[data-tab="prev"]'); o.tab = tabBtn && tabBtn.textContent.trim(); o.newHidden = getComputedStyle(document.querySelector('#billTabs button[data-tab="new"]')).display === 'none'; o.defTab = currentBillTab; const ks = [...document.querySelectorAll('#billTabs button')].map(x => x.dataset.tab); o.order = ks.slice(0, 3).join(',');
    o.toLbl = document.querySelector('#billSheet .bill-to span').textContent.trim();
    // الفاتورة الفارغة
    bill = emptyInvoice(); billTab('prev'); await wait(300); o.empty = !!document.querySelector('#billPrevBody .pvt-empty');
    // رقم التسجيل
    initBillSettings(); await wait(300); imField('addr').value = 'البصرة'; imField('phone').value = '0780 526 1843'; imField('lic').value = 'REG-77'; billSaveMeta(imField('lic'));
    o.line2 = document.getElementById('billPhLine2').textContent;
    const inv = { id: 'T-1', no: 'INV-T-0001', date: '2026-12-14', to: 'شركة النور', customer: 'أحمد', issued: true, issuedAt: '2026-12-14', issuedTs: '2026-12-14T09:41:00', items: [{ pid: 1, name: 'Larius Syrup', qty: 2, price: 3500 }, { pid: 2, name: 'Brufen', qty: 1, price: 6250 }] };
    const h = rcHtml(576); o.rcReg = h.includes('REG-77'); o.rcOrder = (bill = JSON.parse(JSON.stringify(inv)), rcHtml(576)); o.toBeforeCust = o.rcOrder.indexOf('إلى شركة') > 0 && o.rcOrder.indexOf('إلى شركة') < o.rcOrder.indexOf('الزبون'); delete o.rcOrder;
    billAll = [inv]; 
    // فتح من الصادرة ← تبويب المعاينة
    billOpenSaved('T-1'); await wait(1500);
    o.active = currentBillTab; o.paneOn = document.getElementById('billPane-prev').classList.contains('active');
    o.defTh = prevMode() === 'th' && !!document.querySelector('#billPrevBody .pv-pg.fix img'); o.noSwitches = !document.querySelector('#billPrevBody [data-m], #billPrevBody [data-w], #billPrevBody .pv-seg');
    pvModeSet('a4'); await prevRender(); await wait(1500);
    o.a4img = !!document.querySelector('#billPrevBody .pv-pg.flow img'); o.a4btns = [...document.querySelectorAll('#billPrevBody .pvt-acts .pv-b')].map(x => x.textContent.trim()); o.noWidthSeg = !document.querySelector('#billPrevBody [data-w]'); o.noScanInTab = !document.querySelector('#billPrevBody .pvt-scan'); o.modeLbls = [...document.querySelectorAll('#billPrevBody [data-m]')].map(x => x.textContent.trim());
    o.noEditFields = !document.querySelector('#billPrevBody input, #billPrevBody textarea');
    let printed = 0, via = ''; const rp = window.p2PrintBy; p2PrintBy = m => { printed++; via = m; };
    document.querySelectorAll('#billPrevBody .pvt-acts .pv-b')[0].click(); await wait(500); o.a4Opts = [...document.querySelectorAll('.swal2-popup .p2-pm b')].map(x => x.textContent.trim()); document.querySelector('.swal2-popup .p2-pm').click(); await wait(500); o.a4Print = printed === 1 && via === 'normal';
    // الحراري
    pvModeSet('th'); await prevRender(); await wait(1500);
    o.thBtns = [...document.querySelectorAll('#billPrevBody .pvt-acts .pv-b')].map(x => x.textContent.trim()); o.th80First = pvWidthGet() === 576 && !document.querySelector('#billPrevBody [data-s]');
    o.th80 = document.querySelector('#billPrevBody .pv-pg.fix img') ? document.querySelector('#billPrevBody .pv-pg.fix img').naturalWidth : 0;
    pvWidthSet(384); o.natPaper = (window.NAT && NAT.cfg) ? NAT.cfg().paper : 'na'; await prevRender(); await wait(1500); o.thImg = document.querySelector('#billPrevBody .pv-pg img').naturalWidth;
    document.querySelectorAll('#billPrevBody .pvt-acts .pv-b')[0].click(); await wait(500); o.thOpts = [...document.querySelectorAll('.swal2-popup .p2-pm b')].map(x => x.textContent.trim()); document.querySelector('.swal2-popup .p2-pm').click(); await wait(500); o.thPrint = printed === 2 && via === 'thermal';
    o.hasPdf = o.thOpts.some(x => /PDF/.test(x)); o.intl = rcStyle() === 'intl';
    // مسح الباركود
    o.find = !!invFindByNo('inv-t-0001') && !invFindByNo('zzz'); billTab('issued'); await wait(300);
    const ip = document.getElementById('billListSearch'); ip.value = 'INV-T-0001'; billListEnter({ key: 'Enter', target: ip, preventDefault() {} }); await wait(1500); o.enterOpens = currentBillTab === 'prev';
    billTab('issued'); await wait(200); let cb; window.openBarcodeScanner = c => { cb = c; }; billScanInvoice(); cb && cb('INV-T-0001'); await wait(1200); o.scanOpens = currentBillTab === 'prev';
    o.scanBtn = !!document.querySelector('#billListScanBtn svg');
    billTab('issued'); await wait(300); const eye = document.querySelector('#billList [data-bid="T-1"] .bc-b'); o.eye = !!eye && !!eye.querySelector('svg') && !eye.textContent.trim();
    pvModeSet('th'); pvWidthSet(576); eye && eye.click(); await wait(1500); o.eyeGo = currentBillTab === 'prev' && !!document.querySelector('#billPrevBody .pv-pg.fix img');
    // الإعدادات: نوع الطباعة وعرض الورق
    pvRenderSetting(); const sm = document.getElementById('pvModeSel'), sx = document.getElementById('pvWidthSel'); o.setRows = !!sm && !!sx && sm.value === 'th' && sx.value === '576';
    sm.value = 'a4'; sm.dispatchEvent(new Event('change')); sx.value = '384'; sx.dispatchEvent(new Event('change')); o.setSaved = pvModeGet() === 'a4' && pvWidthGet() === 384;
    billOpenSaved('T-1'); await wait(1500); o.followsA4 = !!document.querySelector('#billPrevBody .pv-pg.flow img');
    sm.value = 'th'; sm.dispatchEvent(new Event('change')); sx.value = '576'; sx.dispatchEvent(new Event('change')); billTab('issued'); await wait(200); billOpenSaved('T-1'); await wait(1500); o.followsTh = !!document.querySelector('#billPrevBody .pv-pg.fix img') && document.querySelector('#billPrevBody .pv-pg img').naturalWidth === 636;
    // زر المعاينة الحرارية بشريط الفاتورة ينقل للتبويب
    billTab('new'); await wait(200); pvThermalOpen(); await wait(1500); o.toolbarGo = currentBillTab === 'prev' && prevMode() === 'th';
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('tab «معاينة الفاتورة» is second, after new invoice', /معاينة الفاتورة/.test(r.tab) && r.order === 'new,prev,issued');
  ok('«فاتورة جديدة» tab hidden, default tab is the issued list', r.newHidden && r.defTab === 'issued');
  ok('company label is «إلى شركة:»', r.toLbl === 'إلى شركة:');
  ok('empty bill shows empty message', r.empty);
  ok('registration number beside phone (A4) and on receipt', /هاتف/.test(r.line2) && /رقم التسجيل/.test(r.line2) && r.rcReg);
  ok('receipt prints «إلى شركة» before the customer', r.toBeforeCust);
  ok('opening an issued invoice lands on the preview tab', r.active === 'prev' && r.paneOn);
  ok('opening from issued defaults to the thermal receipt', r.defTh);
  ok('preview has no printer-type or paper-width switches', r.noSwitches);
  ok('settings: print type + paper width rows, saved, and the preview follows them', r.setRows && r.setSaved && r.followsA4 && r.followsTh);
  ok('A4 mode: image, view-only, print + WhatsApp share, no width switch, no scan in tab', r.a4img && r.noEditFields && r.a4btns.length === 2 && /طباعة/.test(r.a4btns[0]) && /واتساب/.test(r.a4btns[1]) && r.noWidthSeg && r.noScanInTab);
  ok('A4 print dialog: normal printer + PDF', r.a4Opts.length === 2 && /عادية/.test(r.a4Opts[0]) && /PDF/.test(r.a4Opts[1]));
  ok('A4 print goes to the normal printer', r.a4Print);
  ok('thermal mode: 80 mm first/default, no design switch, 58→460, 80→636', r.th80First && r.thImg === 460 && r.th80 === 636 && r.intl);
  ok('thermal print dialog: thermal (Windows/bluetooth) + PDF', /حرارية/.test(r.thOpts[0]) && r.hasPdf);
  ok('thermal print goes to thermal printer', r.thPrint && r.hasPdf);
  ok('scan: find by number (case-insensitive)', r.find);
  ok('keyboard scanner Enter opens the invoice', r.enterOpens);
  ok('camera scanner callback opens the invoice', r.scanOpens && r.scanBtn);
  ok('eye button on every issued invoice opens the thermal preview', r.eye && r.eyeGo);
  ok('toolbar thermal button opens preview tab in thermal mode', r.toolbarGo);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

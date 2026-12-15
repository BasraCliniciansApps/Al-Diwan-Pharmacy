// زر «إلغاء الفاتورة» في شاشة تعديل فاتورة صادرة: يلغي الفاتورة نفسها (بتأكيد) ثم ترجع للصادرة فتظهر ملغاة مع حذف
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 844 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const w = ms => new Promise(r => setTimeout(r, ms)), o = {};
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; showView('bill'); await w(600);
    const inv = { id: 'T-9', no: 'INV-T-0009', date: '2026-12-14', customer: 'أحمد', issued: true, issuedAt: '2026-12-14', issuedTs: '2026-12-14T09:41:00', deducted: false, items: [{ name: 'X', qty: 1, price: 1000 }] };
    billAll = [inv]; billTab('issued'); await w(300);
    billListEdit('T-9', 'items'); await w(1500);
    const cx = document.querySelector('.p2-btns .cx'); o.label = cx && cx.textContent.trim(); o.onclick = cx && cx.getAttribute('onclick');
    cx.click(); await w(900); o.title1 = (document.querySelector('.swal2-title') || {}).textContent;
    document.querySelector('.swal2-cancel').click(); await w(600); o.stillEditing = !!bill.editing && !billAll[0].cancelled;   // «رجوع» من التأكيد لا يغيّر شيئاً
    document.querySelector('.p2-btns .cx').click(); await w(900); document.querySelector('.swal2-confirm').click(); await w(2000);
    o.tab = currentBillTab; o.cancelled = !!(billAll.find(x => x.id === 'T-9') || {}).cancelled; o.posClosed = !document.querySelector('#p2Ov.open') && getComputedStyle(document.getElementById('p2Ov')).display === 'none';
    o.card = (document.querySelector('#billList [data-bid="T-9"]') || { className: '' }).className; o.delBtn = !!document.querySelector('#billList [data-bid="T-9"] .bill-danger');
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('edit screen red button is «إلغاء الفاتورة»', r.label === 'إلغاء الفاتورة' && r.onclick === 'p2CancelInvoice()');
  ok('asks for confirmation; going back changes nothing', /إلغاء الفاتورة/.test(r.title1) && r.stillEditing);
  ok('after confirming: invoice is cancelled and we are back on the issued list', r.cancelled && r.tab === 'issued' && r.posClosed);
  ok('cancelled card shows the delete button', /cancelled/.test(r.card) && r.delBtn);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

// وضع التعديل: زر إلغاء بتأكيد، ونافذة بيانات الزبون (المؤشر على الاسم) عند الآجل أو الطباعة
const { chromium } = require('playwright');
let fails = 0; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 780 } }); const errs = []; pg.on('pageerror', e => errs.push(e.message));
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(2500);
  const r = await pg.evaluate(async () => {
    const o = {}; document.getElementById('loginModal').style.display='none'; userRole='owner';
    products.length = 0; products.push({ id: 1, name: 'A', price: 1000, qty: 9 });
    bill = emptyInvoice(); bill.items.push({ pid: 1, name: 'A', qty: 1, price: 1000, unit: 'pack' }); bill.issued = true; bill.no = 'INV-T-1'; bill.to = 'ش'; bill.customer = 'زبون'; bill.doctor = 'د';
    billEditBase = JSON.parse(JSON.stringify(bill)); bill.editing = true; posOpen(); await new Promise(r => setTimeout(r, 400));
    o.cancelBtn = !![...document.querySelectorAll('.p2-btns .pos-big.cx')].find(x => x.textContent.trim() === 'إلغاء الفاتورة');
    // الإلغاء يطلب تأكيداً
    p2CancelEdit(); await new Promise(r => setTimeout(r, 500)); o.confirmShown = Swal.isVisible() && /إلغاء التعديل/.test(document.querySelector('.swal2-popup').textContent);
    Swal.clickCancel(); await new Promise(r => setTimeout(r, 300)); o.stillEditing = bill.editing === true;
    // حفظ وطباعة: نافذة بيانات الزبون حتى لو الحقول كاملة، والمؤشر على الاسم، بلا حقل تاريخ
    const pr = p2AskInfo(false, true, true); await new Promise(r => setTimeout(r, 400));
    o.dlg = !!document.getElementById('p2qCu'); o.focusCu = document.activeElement && document.activeElement.id === 'p2qCu'; o.noDate = !document.getElementById('p2qDt'); Swal.clickCancel(); o.aborted = (await pr) === false;
    // بدون force وبكل الحقول: لا نافذة
    o.skip = (await p2AskInfo(false, false, true)) === true;
    // آجل بلا زبون: النافذة تظهر والمؤشر على الاسم
    bill.customer = ''; const pr2 = p2AskInfo(true, true, false); await new Promise(r => setTimeout(r, 400)); o.focusCu2 = document.activeElement && document.activeElement.id === 'p2qCu'; o.hasDate = !!document.getElementById('p2qDt'); Swal.clickCancel(); await pr2;
    // تأكيد الإلغاء فعلاً يُنهي التعديل
    p2CancelEdit(); await new Promise(r => setTimeout(r, 500)); Swal.clickConfirm(); await new Promise(r => setTimeout(r, 600)); o.exited = !bill.editing && getComputedStyle(document.getElementById('p2Ov')).display === 'none';
    return o;
  });
  console.log(JSON.stringify(r));
  ok(r.cancelBtn, 'زر إلغاء بوضع التعديل'); ok(r.confirmShown, 'الإلغاء يطلب تأكيداً'); ok(r.stillEditing, 'رفض التأكيد يُبقي التعديل');
  ok(r.dlg && r.focusCu, 'نافذة بيانات الزبون والمؤشر على الاسم'); ok(r.noDate, 'لا حقل تاريخ بوضع التعديل'); ok(r.aborted, 'إلغاء النافذة يوقف العملية');
  ok(r.skip, 'بلا force وبحقول كاملة لا نافذة'); ok(r.focusCu2 && r.hasDate, 'الآجل: المؤشر على الاسم مع التاريخ'); ok(r.exited, 'تأكيد الإلغاء يخرج من التعديل');
  ok(errs.length === 0, 'لا أخطاء صفحة ' + errs.join('|'));
  await b.close(); console.log('fails=' + fails); process.exit(fails ? 1 : 0);
})();

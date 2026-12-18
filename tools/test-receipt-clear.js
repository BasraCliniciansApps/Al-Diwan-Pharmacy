// وضوح الإيصال الحراري: إعداد مشترك لكل الأجهزة (يحفظه المدير ضمن invMeta ويصل للمستخدمين)
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 1000, height: 900 } }); let fail = 0;
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4500);
  const r = await pg.evaluate(async () => { document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    bill = emptyInvoice(); Object.assign(bill, { no: 'INV-T', date: '2026-12-16', items: [{ name: 'X 500mg', qty: 1, price: 1000 }] });
    const o = {}, has = () => rcHtml(576, 'x').includes('rc-cl');
    localStorage.removeItem(PV_LS); lsSet(BILL_LS.meta, JSON.stringify({ ...defaultInvMeta() }));
    o.offDefault = pvClearOn() === false && !has();
    // المدير يفعّل: يُحفظ ضمن بيانات الفاتورة (المشتركة)
    o.setOwner = pvClearSet(true) === true; o.inMeta = getInvMeta().cl === '1'; o.htmlOn = has(); o.logoDiff = (await rcLogoClear()) !== (await rcLogo());
    const shared = JSON.parse(JSON.stringify(getInvMeta())); await new Promise(r => setTimeout(r, 1800));   // انتهاء مهلة الرفع المعلّق
    // جهاز مستخدم (غير مدير): يستقبل الإعداد من السحابة ويطبّقه، ولا يستطيع تغييره
    localStorage.removeItem(PV_LS); lsSet(BILL_LS.meta, JSON.stringify({ ...defaultInvMeta() })); userRole = 'seller';
    o.userOffBefore = pvClearOn() === false && !has();
    invMetaImport(shared); o.userGets = pvClearOn() === true && has();
    o.userCantSet = pvClearSet(false) === false && pvClearOn() === true;
    pvRenderSetting(); o.userSwDisabled = !!document.getElementById('pvClSw') && document.getElementById('pvClSw').disabled; o.scopeAll = !!document.querySelector('.bs-sec[data-bs="rcl"] .set-scope.all');
    // حفظ بيانات الفاتورة الأخرى لا يمسح الإعداد
    userRole = 'owner'; billSaveMeta(); o.keptOnSave = getInvMeta().cl === '1';
    // ترحيل الإعداد المحلي القديم عند المدير
    lsSet(BILL_LS.meta, JSON.stringify({ ...defaultInvMeta() })); pvPut({ clear: true }); o.migrated = pvClearOn() === true && getInvMeta().cl === '1' && pvGet().clear === false;
    pvRenderSetting(); o.sw = !!document.getElementById('pvClSw') && !document.getElementById('pvClSw').disabled; o.sum = (document.querySelector('.bs-s[data-s="rcl"]') || {}).textContent || '';
    pvClearSet(false); o.back = !has() && pvClearOn() === false;
    return o; });
  const ok = Object.entries({ offDefault: r.offDefault, setOwner: r.setOwner, inMeta: r.inMeta, htmlOn: r.htmlOn, logoDiff: r.logoDiff, userOffBefore: r.userOffBefore, userGets: r.userGets, userCantSet: r.userCantSet, userSwDisabled: r.userSwDisabled, scopeAll: r.scopeAll, keptOnSave: r.keptOnSave, migrated: r.migrated, sw: r.sw, back: r.back }).filter(([k, v]) => !v).map(([k]) => k);
  if (ok.length || !/تحسين الوضوح/.test(r.sum)) { fail++; console.log('FAIL ' + ok.join(',') + ' ' + JSON.stringify(r)); } else console.log('ok ' + JSON.stringify(r));
  console.log('fail=' + fail); await b.close(); process.exit(fail ? 1 : 0); })();

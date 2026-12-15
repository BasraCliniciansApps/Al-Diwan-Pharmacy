// مزامنة بيانات الفاتورة: المدير يرفع، غير المدير يستلم ويُمنع من التعديل
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; localStorage.removeItem(BILL_LS.meta);
    const sent = []; window.fsSet = (ref, data, opts) => { sent.push({ data, opts }); return Promise.resolve(); };
    db = { collection: () => ({ doc: () => ({}) }) }; isFirebaseReady = true; currentUser = { uid: 'u' };
    Object.defineProperty(navigator, 'onLine', { value: true, configurable: true });
    // مدير: الحفظ يرفع
    userRole = 'owner'; initBillSettings(); await w(200);
    imField('addr').value = 'البصرة'; imField('lic').value = '2712'; billSaveMeta(imField('lic')); await w(1900);
    o.pushed = sent.length === 1 && sent[0].data.invMeta.lic === '2712' && sent[0].data.invMeta.addr === 'البصرة' && sent[0].opts.mergeFields[0] === 'invMeta';
    billExpSet(false); await w(1900); o.pushedExp = sent.length === 2 && sent[1].data.invMeta.exp === '0'; billExpSet(true); await w(1900);
    // مستخدم: يستلم من السحابة، لا يرفع، حقوله للعرض فقط
    userRole = 'seller'; sent.length = 0; localStorage.removeItem(BILL_LS.meta);
    invMetaImport({ addr: 'عنوان السحابة', phone: '0780', lic: '999', exp: '0', ret: 'r', foot: 'f' });
    const m = getInvMeta(); o.imported = m.addr === 'عنوان السحابة' && m.lic === '999' && m.exp === '0';
    initBillSettings(); await w(200); o.ro = imField('lic').readOnly && document.querySelector('.im-ex').disabled && imField('lic').value === '999';
    invMetaPush(); await w(1900); o.noPush = sent.length === 0;
    // أول مرة: لا بيانات بالسحابة والمدير عنده محلي → يرفع
    userRole = 'owner'; sent.length = 0; invMetaSeed(); await w(1900); o.seed = sent.length === 1;
    // تعديل غير مرفوع لا يُستبدل بنسخة السحابة
    imField('addr').value = 'جديد'; billSaveMeta(imField('addr')); invMetaImport({ addr: 'قديم من السحابة' }); o.keep = getInvMeta().addr === 'جديد';
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('owner edits are pushed to cloud (merge invMeta)', r.pushed && r.pushedExp); ok('non-owner receives cloud values', r.imported);
  ok('non-owner fields are read-only and never push', r.ro && r.noPush); ok('first-time seed from owner device', r.seed);
  ok('pending local edit is not overwritten by cloud copy', r.keep);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

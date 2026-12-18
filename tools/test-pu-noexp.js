// الوارد: تنبيه قبل الحفظ للمواد بلا تاريخ نفاذ، مع «بلا تاريخ فعلاً» دائم لكل مادة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const wait = ms => new Promise(r => setTimeout(r, ms)), out = {};
    document.getElementById('loginModal') && (document.getElementById('loginModal').style.display = 'none');
    userRole = 'owner'; window.cloudReady = () => false; window.writesAllowed = () => true; window.renderAll = () => { };
    const pubSaved = []; window.saveProductsDelta = async (en, op) => { if (op) op.committed = Promise.resolve(); return true; }; window.saveProductsPub = async l => { l.forEach(p => pubSaved.push([p.id, !!p.noExp])); return true; };
    window.puLoad = async () => puAll; window.puPriceReview = async () => new Map(); window.puRenderItems = () => { };
    products.push({ id: 98101, name: 'NE1', price: 2000, qty: 0, loose: 0, costPrice: 0 }, { id: 98102, name: 'NE2', price: 3000, qty: 0, loose: 0, costPrice: 0 });
    const mk = no => { pu = emptyPurchase(); pu.supplier = 'S9'; pu.no = no; pu.items = [{ pid: 98101, name: 'NE1', qty: 5, bonus: '', cost: 1000, expiry: '', batch: '', open: false }, { pid: 98102, name: 'NE2', qty: 3, bonus: '', cost: 1500, expiry: '2028-01', batch: '', open: false }]; };
    const wf = () => { puWriteFields(); };
    // 1) بلا تاريخ: النافذة تعرض المادة الناقصة فقط، و«رجوع» لا يحفظ
    mk('N1'); wf(); let pr = puSave0(); await wait(500);
    out.shown = !!document.querySelector('.pu-ne'); out.names = [...document.querySelectorAll('.pu-ne-n')].map(x => x.textContent.trim());
    document.querySelector('.swal2-deny').click(); await pr; await wait(400);
    out.noSaveOnBack = !puAll.some(x => x.no === 'N1'); out.hl = pu.items[0].expAsk === true;
    // 2) حفظ كما هي بدون تفعيل: يحفظ ولا يعلّم المادة
    wf(); pr = puSave0(); await wait(700); out.dlg2 = !!document.querySelector('.swal2-confirm') && !!document.querySelector('.pu-ne'); (document.querySelector('.swal2-confirm') || { click() {} }).click(); await pr; await wait(500);
    out.swalOpen = !!document.querySelector('.swal2-container'); out.err2 = window.__lastErr || '';
    out.savedAsIs = puAll.some(x => x.no === 'N1'); out.notFlagged = !products.find(x => x.id === 98101).noExp;
    // 3) مرة ثانية + تفعيل «بلا تاريخ فعلاً»
    mk('N2'); wf(); pr = puSave0(); await wait(900); out.dlg3 = !!document.querySelector('.pu-ne'); out.swalHtml = (document.querySelector('.swal2-popup') || { textContent: 'none' }).textContent.slice(0, 80); const tg = document.querySelector('.pu-ne [data-ne]'); if (tg) tg.click(); (document.querySelector('.swal2-confirm') || { click() {} }).click(); await Promise.race([pr, wait(3000)]); await wait(300);
    out.swalNow = (document.querySelector('.swal2-popup') || { textContent: 'none' }).textContent.slice(0, 100);
    out.flagged = products.find(x => x.id === 98101).noExp === true && pubSaved.some(x => x[0] === 98101 && x[1] === true);
    // 4) بعد التعليم: لا نافذة
    mk('N3'); wf(); pr = puSave0(); await wait(600); out.noDialogAfterFlag = !document.querySelector('.pu-ne'); await pr; await wait(300); out.saved3 = puAll.some(x => x.no === 'N3');
    // 5) إدخال تاريخ لاحقاً يزيل العلامة
    mk('N4'); pu.items[0].expiry = '2029-02'; wf(); pr = puSave0(); await wait(500); await pr; await wait(300);
    out.cleared = !products.find(x => x.id === 98101).noExp;
    return out; });
  console.log(JSON.stringify(r));
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) process.exitCode = 1; };
  ok('dialog lists only the item without expiry', r.shown && r.names.length === 1 && r.names[0] === 'NE1');
  ok('«back» does not save and highlights the line', r.noSaveOnBack && r.hl);
  ok('«save as is» saves without flagging', r.savedAsIs && r.notFlagged);
  ok('«no expiry for real» flags the product and persists it', r.flagged);
  ok('flagged product is not asked again', r.noDialogAfterFlag && r.saved3);
  ok('entering an expiry later clears the flag', r.cleared);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

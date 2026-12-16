// التحديث اللحظي: تغيّر بيانات الفواتير/الوارد يظهر فوراً بالتبويب المفتوح دون خروج؛ ولا يُعاد الرسم أثناء الكتابة أو وجود نافذة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    loadInvoices = async () => { }; puLoad = async () => puAll; if (typeof lgLoad === 'function') lgLoad = async () => [];
    const mk = (id, c) => ({ id, no: 'INV-' + id, date: '2026-12-15', customer: c, issued: true, issuedAt: '2026-12-15', issuedTs: '2026-12-15T10:0' + id.slice(-1) + ':00', items: [{ pid: 1, name: 'X', qty: 1, price: 1000 }] });
    billAll = [mk('T1', 'احمد القديم'), mk('T2', 'سعد')]; showView('bill'); billTab('issued'); await w(1200);
    o.shown = document.getElementById('billList').textContent.includes('احمد القديم');
    // 1) تغيّر بيانات (كما لو حُفظ من شاشة أخرى) ثم حفظ محلي: يظهر بدون خروج
    billAll[0] = { ...billAll[0], customer: 'احمد الجديد', editedAt: 'x1' }; lsSet('diwanTestKey', '1'); await w(700);
    o.live = document.getElementById('billList').textContent.includes('احمد الجديد') && !document.getElementById('billList').textContent.includes('احمد القديم');
    // 2) إجراء (نقرة) يعدّل الذاكرة بدون حفظ: يظهر
    billAll[1] = { ...billAll[1], customer: 'سعد الجديد', editedAt: 'x2' }; document.body.click(); await w(900);
    o.click = document.getElementById('billList').textContent.includes('سعد الجديد');
    // 3) أثناء الكتابة بحقل البحث: لا يُعاد الرسم، ثم يظهر بعد انتهاء الكتابة
    const q = document.getElementById('billListSearch') || document.querySelector('#billPane-issued input'); q.focus();
    billAll[0] = { ...billAll[0], customer: 'اثناء الكتابة', editedAt: 'x3' }; lsSet('diwanTestKey', '2'); await w(700);
    o.typingHold = !document.getElementById('billList').textContent.includes('اثناء الكتابة');
    q.blur(); await w(1500); o.afterTyping = document.getElementById('billList').textContent.includes('اثناء الكتابة');
    // 4) نافذة Swal مفتوحة: لا يُعاد الرسم، ثم بعد إغلاقها
    Swal.fire({ title: 'x' }); await w(300); billAll[1] = { ...billAll[1], customer: 'خلف النافذة', editedAt: 'x4' }; lsSet('diwanTestKey', '3'); await w(700);
    o.swalHold = !document.getElementById('billList').textContent.includes('خلف النافذة'); Swal.close(); await w(1500);
    o.afterSwal = document.getElementById('billList').textContent.includes('خلف النافذة');
    // 5) بدون تغيير: لا إعادة رسم (لا حلقات)
    let n = 0; const rl = renderIssuedList; renderIssuedList = function () { n++; return rl.apply(this, arguments); };
    lsSet('diwanTestKey', '4'); document.body.click(); await w(1200); o.noLoop = n === 0; renderIssuedList = rl;
    // 6) الوارد: تغيّر سجل يظهر بتبويب السجل
    puAll = [{ id: 'p1', supplier: 'مذخر قديم', date: '2026-12-01', no: '5', items: [{ pid: 1, qty: 1 }], createdTs: '2026-12-01' }];
    showView('purch'); puTab('log'); await w(1200);
    o.puShown = document.getElementById('puPane-log').textContent.includes('مذخر قديم');
    puAll = [{ ...puAll[0], supplier: 'مذخر جديد', editedAt: 'e1' }]; lsSet('diwanTestKey', '5'); await w(700);
    o.puLive = document.getElementById('puPane-log').textContent.includes('مذخر جديد');
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('baseline: list shows data', r.shown); ok('data change after local save appears without leaving the tab', r.live);
  ok('action (click) that changes memory only appears', r.click);
  ok('no re-render while typing in a field; appears after', r.typingHold && r.afterTyping);
  ok('no re-render under an open dialog; appears after it closes', r.swalHold && r.afterSwal);
  ok('no loops when nothing changed', r.noLoop); ok('purchase log pane updates live', r.puShown && r.puLive);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

// التحديث اللحظي للشاشات الكاملة: النواقص (من المخزن) والزبائن (من الفواتير) تتحدّث دون إغلاقها
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3000);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    loadInvoices = async () => { }; puLoad = async () => puAll;
    // الزبائن: فاتورة آجلة جديدة تظهر دون إغلاق الشاشة
    const mk = (id, c, paid) => ({ id, no: 'INV-' + id, date: '2026-12-15', customer: c, issued: true, issuedAt: '2026-12-15', issuedTs: '2026-12-15T10:0' + id.slice(-1) + ':00', items: [{ pid: 1, name: 'X', qty: 1, price: 5000 }], total: 5000, paid: paid || 0, payType: 'debt' });
    billAll = [mk('C1', 'زبون اول')]; await cuOpen(); await w(1800);
    const t0 = document.getElementById('cuOv').textContent; o.cu0 = t0.includes('زبون اول');
    billAll = [mk('C1', 'زبون اول'), mk('C2', 'زبون ثاني جديد')]; document.body.click(); await w(1200);
    o.cuLive = document.getElementById('cuOv').textContent.includes('زبون ثاني جديد'); cuClose(); await w(200);
    // النواقص: صنف ينفد يظهر دون إغلاق الشاشة
    products.push({ id: 987654, name: 'Zzlive Item', brand: 'B', qty: 50, price: 1000, minQty: 10, counted: true });
    await ndOpen(); await w(1800); o.nd0 = !document.getElementById('ndOv').textContent.includes('Zzlive Item');
    const p = products.find(x => x.id === 987654); p.qty = 0; lsSet('diwanTestKey', '1'); await w(1000);
    o.ndLive = document.getElementById('ndOv').textContent.includes('Zzlive Item');
    ndClose(); await w(200);
    // الجرد: تعديل سعر مادة عبر حدث الحفظ يظهر في قائمة الجرد المفتوحة
    const pr = products.find(x => !x.arch && x.id !== 987654); const nm = pr.name;
    cnLists = [{ id: 'T1', name: 'قائمة اختبار', date: '2026-12-16', groups: [], rows: [{ pid: pr.id, qty: 1, gid: '' }], apply: true }]; cnEnsureDom(); document.getElementById('cnOv').style.display = 'flex'; cnOpenFlag = true; cnCur = cnLists[0]; cnListRender(); await w(1500);
    o.cn0 = document.getElementById('cnOv').textContent.includes(nm);
    pr.name = nm + ' ZZEDIT'; document.dispatchEvent(new CustomEvent('diwan:product', { detail: { id: pr.id } })); await w(1000);
    o.cnLive = document.getElementById('cnOv').textContent.includes('ZZEDIT');
    // صفحة الأطباء: قائمة المواد تتحدث بعد حفظ مادة
    const dh = document.createElement('div'); dh.id = 'docHub'; dh.innerHTML = '<div id="docList"></div>'; document.body.appendChild(dh);
    o.docFn = typeof docRenderList === 'function';
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('customers screen shows data initially', r.cu0); ok('customers screen updates live from invoices', r.cuLive);
  ok('needs screen initially without the item', r.nd0); ok('needs screen updates live when stock changes', r.ndLive);
  ok('count list shows item', r.cn0); ok('count list updates after product edit', r.cnLive);
  ok('no page errors', errs.length === 0); if (errs.length) console.log(errs);
  await b.close(); })();

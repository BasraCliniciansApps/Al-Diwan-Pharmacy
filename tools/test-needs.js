const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; userRole = 'owner'; ndRender = () => {}; ndBadge = () => {};
    const today = todayLocalISO(), ago = d => { const t = new Date(Date.now() - d * 864e5); return t.getFullYear() + '-' + String(t.getMonth() + 1).padStart(2, '0') + '-' + String(t.getDate()).padStart(2, '0'); };
    const mk = (id, name, qty, extra) => Object.assign({ id, name, price: 5000, costPrice: 3000, qty, loose: 0, subCount: 0, counted: true, barcodes: [] }, extra || {});
    // A: يُباع 2/يوم ومخزون 5 → ناقصة؛ B: نافدة بلا مبيعات منذ 90 يوماً → راكدة؛ C: يُباع لكن عليها طلب يغطيها؛ D: دفعة منتهية قريباً
    const A = mk(950001, 'NdA', 5), B = mk(950002, 'NdB', 0), C = mk(950003, 'NdC', 3), D = mk(950004, 'NdD', 30, { bt: { '2027_01': { q: 30 } }, expiryDates: ['2027-01'] });
    const bills = [{ id: 'b1', issued: true, date: ago(3), items: [{ pid: 950001, qty: 20, unit: 'pack', price: 5000 }, { pid: 950003, qty: 14, unit: 'pack', price: 5000 }, { pid: 950004, qty: 4, unit: 'pack', price: 5000 }] }];
    products.length = 0; products.push(A, B, C, D); billAll = bills;
    lsSet('diwanNeedState', '{}'); lsSet('diwanNeedOrders', '[]'); lsSet('diwanPoSmart', JSON.stringify({ on: true, weeks: 12, cover: 14, lead: 2, safe: 3, review: 3, dead: 90, deadOn: true }));
    const c = spoCfg(); spoLoadedKey = spoFromAll(c) + '|' + todayLocalISO();   // اعتبار الفواتير محمّلة
    let L = ndList(); o.auto = L.filter(x => x.auto).map(x => x.p.name); o.dead = ndList.dead.map(x => x.p.name);
    o.sugA = L.find(x => x.p.id === 950001).i.sug;
    // C: طلب مفتوح يغطي الحاجة → تختفي
    lsSet('diwanNeedOrders', JSON.stringify([{ id: 'o1', no: 'ط-0001', date: today, status: 'sent', supplier: 'S1', items: [{ pid: 950003, name: 'NdC', qty: 20 }] }]));
    L = ndList(); o.autoAfterOrder = L.filter(x => x.auto).map(x => x.p.name);
    // استلام جزئي: وارد 5 من 20 → partial، والكمية قيد الطلب 15
    ndAfterPurchase({ items: [{ pid: 950003, qty: 5, bonus: 0 }] }); const ord = ndOrders()[0]; o.partial = { st: ord.status, rcv: ord.items[0].rcv, onOrder: ndOnOrder().get(950003) };
    ndAfterPurchase({ items: [{ pid: 950003, qty: 15, bonus: 0 }] }); o.full = ndOrders()[0].status;
    // أبقِ في النواقص: B تدخل
    ndKeep(950002); L = ndList(); o.afterKeep = L.filter(x => x.auto).map(x => x.p.name);
    // D: دفعة تنتهي 2027-01: ما يُباع قبل الانتهاء فقط
    const dd = L.find(x => x.p.name === 'NdD'); o.dInfo = spoRop(D, spoCtx(spoCfg()), 0);
    // طلبات متعددة المذاخر
    products.length = 0; products.push(mk(950010, 'M1', 0, { lastPurchase: { supplier: 'SupX', cost: 100 } }), mk(950011, 'M2', 0, { lastPurchase: { supplier: 'SupY', cost: 100 } }));
    lsSet('diwanNeedState', JSON.stringify({ extra: [950010, 950011] })); lsSet('diwanNeedOrders', '[]'); billAll = [];
    ndSel = new Set([950010, 950011]);
    const t = setInterval(() => { const cf = document.querySelector('.swal2-confirm'); if (cf && document.querySelector('.nd-gl')) { o.groupsShown = document.querySelectorAll('.nd-gl').length; clearInterval(t); cf.click(); } }, 40);
    await ndIssue(); clearInterval(t); o.orders = ndOrders().map(x => x.supplier + ':' + x.items.length);
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('A short (rate>0, stock below ROP); D with near-expiry stock may also show; B (dead) excluded', r.auto.includes('NdA') && !r.auto.includes('NdB') && r.dead.includes('NdB'));
  ok('A suggested qty = ceil(max - avail) > 0', r.sugA > 0);
  ok('C hidden while open order covers it', !r.autoAfterOrder.includes('NdC'));
  ok('partial receipt: status partial, rcv 5, onOrder 15', r.partial.st === 'partial' && r.partial.rcv === 5 && r.partial.onOrder === 15);
  ok('full receipt closes order', r.full === 'received');
  ok('keep puts a dead item back in shortages', r.afterKeep.includes('NdB'));
  ok('near-expiry stock limited to what sells before expiry', r.dInfo.near > 0 && r.dInfo.usable < 30);
  ok('issue splits into one order per supplier', r.groupsShown === 2 && r.orders.length === 2);
  ok('no page errors', !errs.length); await b.close(); })();

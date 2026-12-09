const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await (await b.newContext({ viewport: { width: 390, height: 780 } })).newPage(), errs = [];
  pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}; userRole = 'owner';
    const mk = (id, name, extra) => Object.assign({ id, name, price: 1000, costPrice: 500, qty: 50, loose: 0, subCount: 0, subPrice: 100, counted: false, barcodes: [] }, extra || {});
    products.length = 0; products.push(mk(990001, 'Box10', { subCount: 10, links: [{ pid: 990002, qty: 1 }], link: { pid: 990002, qty: 1 } }), mk(990002, 'Syr', { subCount: 100 }), mk(990003, 'Other'));
    bill = Object.assign(bill || {}, { items: [] });
    posAdd(990003, 'pack', 1); posAdd(990001, 'pack', 1); posAdd(990003, 'part', 1); await new Promise(r => setTimeout(r, 100));
    const q = pid => bill.items.filter(i => i.pid === pid).reduce((s, i) => s + (+i.qty || 0), 0), order = () => bill.items.filter(i => i.pid === 990001 || i.pid === 990003).map(i => i.pid % 10 + (i.unit === 'part' ? 'p' : 'k')).join(',');
    o.start = { syr: q(990002), order: order() };
    const key = () => posGroups().find(g => g.pid === 990001).key;
    posSetUnit(key(), 'part'); await new Promise(r => setTimeout(r, 100)); o.toPart = { syr: q(990002), order: order() };
    posSetUnit(key(), 'pack'); await new Promise(r => setTimeout(r, 100)); o.back = { syr: q(990002), order: order() };
    // شاشة الفاتورة العادية: تبديل الوحدة بنفس الكمية
    bill.items = []; posAdd(990001, 'pack', 2); await new Promise(r => setTimeout(r, 100)); o.inv0 = q(990002);
    const idx = bill.items.findIndex(i => i.pid === 990001); billSetUnit(idx, 'part'); o.inv1 = q(990002); billSetUnit(idx, 'pack'); o.inv2 = q(990002);
    // لا سؤال عن البديل عند تبديل الوحدة
    let asked = 0; window.spAltAsk = () => { asked++; return Promise.resolve(null); };
    bill.items = []; posAdd(990001, 'pack', 1); await new Promise(r => setTimeout(r, 50)); const a0 = asked; posSetUnit(posGroups().find(g => g.pid === 990001).key, 'part'); await new Promise(r => setTimeout(r, 50)); o.alt = { first: a0, afterSwitch: asked };
    // رسالة المرافق لا تغلق نافذة سؤال مفتوحة
    bill.items = []; delete window.spAltAsk; Swal.fire({ title: 'سؤال البديل', showCancelButton: true }); lkOffer(990001, 1, 'pack'); await new Promise(r => setTimeout(r, 700)); o.modalKept = Swal.isVisible() && /سؤال البديل/.test(Swal.getTitle().textContent); Swal.close();
    // الاستبدال: البديل بمكان القديمة
    products.push(Object.assign({}, products[2], { id: 990009, name: 'Alt9' })); bill.items = []; posAdd(990003, 'pack', 1); posAdd(990001, 'pack', 1); posAdd(990002, 'pack', 1);
    const kk = posGroups().find(g => g.pid === 990003).key; posSwap(kk, 990009); await new Promise(r => setTimeout(r, 50)); o.swapOrder = bill.items.map(i => i.pid % 10).join(',');
    // استبدال مادة لها مرافق بمادة أخرى لها نفس المرافق: لا يتضاعف
    products.push(Object.assign({}, products[0], { id: 990010, name: 'Box10b' })); bill.items = []; posAdd(990001, 'pack', 1); await new Promise(r => setTimeout(r, 50)); o.beforeSwap = bill.items.filter(i => i.pid === 990002).reduce((s, i) => s + (+i.qty || 0), 0);
    posSwap(posGroups().find(g => g.pid === 990001).key, 990010); await new Promise(r => setTimeout(r, 80)); o.afterSwap = { syr: bill.items.filter(i => i.pid === 990002).reduce((s, i) => s + (+i.qty || 0), 0), parents: bill.items.filter(i => i.pid === 990001).length, newParent: bill.items.filter(i => i.pid === 990010).length };
    // السيناريو: أ (6 قطع + 6 سرنجات) ثم ب (5 + 5 سرنجات) فاستبدال ب بـ ج: تبقى مرافقات أ
    products.push(mk(990020, 'A6', { subCount: 6, links: [{ pid: 990002, qty: 1 }], link: { pid: 990002, qty: 1 } }), mk(990021, 'B5', { subCount: 5, links: [{ pid: 990002, qty: 1 }], link: { pid: 990002, qty: 1 } }), mk(990022, 'C5', { subCount: 5, links: [{ pid: 990002, qty: 1 }], link: { pid: 990002, qty: 1 } }));
    bill.items = []; posAdd(990020, 'pack', 1); await new Promise(r => setTimeout(r, 50)); posAdd(990021, 'pack', 1); await new Promise(r => setTimeout(r, 50));
    const sy = () => bill.items.filter(i => i.pid === 990002).reduce((s, i) => s + (+i.qty || 0), 0); o.sc0 = sy();
    posSwap(posGroups().find(g => g.pid === 990021).key, 990022); await new Promise(r => setTimeout(r, 80));
    o.sc1 = { syr: sy(), a: bill.items.filter(i => i.pid === 990020).length, b: bill.items.filter(i => i.pid === 990021).length, c: bill.items.filter(i => i.pid === 990022).length };
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('full box adds 10 linked', r.start.syr === 10);
  ok('box -> part: linked becomes 1 (not 11)', r.toPart.syr === 1);
  ok('part -> box: linked back to 10', r.back.syr === 10);
  ok('item keeps its position when switching unit', r.start.order === r.toPart.order.replace('1p', '1k') && r.start.order === r.back.order);
  ok('invoice screen: qty 2 boxes = 20 linked; 2 parts = 2; back = 20', r.inv0 === 20 && r.inv1 === 2 && r.inv2 === 20);
  ok('alternative-expiry question asked on first add only, not on unit switch', r.alt.first >= 1 && r.alt.afterSwitch === r.alt.first);
  ok('linked-items toast does not close an open question dialog', r.modalKept);
  ok('replacement appears in the place of the old item', r.swapOrder.split(',')[0] === '9');
  ok('swap: old item and its linked removed, new linked not doubled', r.beforeSwap === 10 && r.afterSwap.syr === 10 && r.afterSwap.parents === 0 && r.afterSwap.newParent === 1);
  ok('swap with shared linked item keeps the first item linked (6) and adds the new one (5)', r.sc0 === 11 && r.sc1.syr === 11 && r.sc1.a === 1 && r.sc1.b === 0 && r.sc1.c === 1);
  ok('no page errors', !errs.length); await b.close(); })();

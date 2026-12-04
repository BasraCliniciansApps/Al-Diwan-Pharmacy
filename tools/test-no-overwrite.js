// سحابة وهمية: جهاز نسخته المحلية قديمة (qty=10 ودفعة 10) والسحابة فيها 7: لا يجوز لأي حفظ أن يمحو بيع الجهاز الآخر
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(4000);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; currentUser = currentUser || { uid: 'x' }; isFirebaseReady = true; window.writesAllowed = () => true; window.LAN && (LAN.active = () => false);
    const store = {}; const key = ref => ref.path;
    const get = ref => store[key(ref)] || (store[key(ref)] = {});
    const applyVal = (obj, k, v) => { if (v && v.__t === 'inc') obj[k] = (obj[k] || 0) + v.n; else if (v && v.__t === 'del') delete obj[k]; else if (v && v.__t === 'au') obj[k] = Array.from(new Set([...(obj[k] || []), ...v.a])); else if (v && v.__t === 'ar') obj[k] = (obj[k] || []).filter(x => !v.a.includes(x)); else if (v && typeof v === 'object' && !Array.isArray(v) && !v.__t && k === 'bt') { const o = obj[k] || {}; Object.keys(v).forEach(kk => { if (v[kk] && v[kk].__t === 'del') delete o[kk]; else o[kk] = v[kk]; }); obj[k] = o; } else obj[k] = v; };
    const batchOf = () => { const ops = []; return { set(ref, data, opts) { ops.push(() => { const o = get(ref); if (opts && opts.mergeFields) opts.mergeFields.forEach(k => applyVal(o, k, data[k])); else if (opts && opts.merge) Object.keys(data).forEach(k => applyVal(o, k, data[k])); else { Object.keys(o).forEach(k => delete o[k]); Object.keys(data).forEach(k => applyVal(o, k, data[k])); } }); }, update(ref, data) { ops.push(() => { const o = get(ref); Object.keys(data).forEach(k => applyVal(o, k, data[k])); }); }, async commit() { ops.forEach(f => f()); } }; };
    const realDb = db; db = { collection: n => ({ doc: id => ({ path: n + '/' + id }), where: () => ({ get: async () => ({ forEach() { } }) }) }), batch: batchOf };
    window.fv = () => ({ delete: () => ({ __t: 'del' }), increment: n => ({ __t: 'inc', n }), arrayUnion: (...a) => ({ __t: 'au', a }), arrayRemove: (...a) => ({ __t: 'ar', a }) });
    const out = {};
    const setup = (id, cloudQty, hasBt) => {
      const mk = q => ({ id, name: 'T' + id, price: 1000, qty: q, loose: 0, minQty: 5, expiryDates: ['2028-03'], expiryDate: '2028-03', department: departments[0], category: subCategories[0], brand: 'B', activeIngredient: 'X', barcodes: [], barcode: '', counted: true, ...(hasBt ? { bt: { [btKey('2028-03')]: { q } } } : {}) });
      const local = mk(10), cloud = splitProduct(mk(cloudQty)); products.push(local);
      store['pharmacy_products/' + id] = Object.assign({}, cloud.pub); store['pharmacy_stock/' + id] = Object.assign({}, cloud.stock);
      cloudPub = (cloudPub || []).filter(d => String(d.id) !== String(id)); cloudPub.push(Object.assign({}, cloud.pub)); stockMap[String(id)] = Object.assign({}, cloud.stock);
      return local;
    };
    const stockOf = id => store['pharmacy_stock/' + id], pubOf = id => store['pharmacy_products/' + id];
    const form = async (id, mut) => { openFormModal(id); await new Promise(r => setTimeout(r, 300)); mut(); await saveFormProduct(); await new Promise(r => setTimeout(r, 300)); };
    // T1: تعديل السعر فقط على جهاز قديم، بلا دفعات
    setup(910001, 7, false); await form(910001, () => { document.getElementById('fPrice').value = '1500'; });
    out.t1 = { price: pubOf(910001).price, cloudQty: stockOf(910001).qty };
    // T2: نفس الشيء لمادة لها دفعات
    setup(910002, 7, true); await form(910002, () => { document.getElementById('fPrice').value = '1500'; });
    out.t2 = { price: pubOf(910002).price, cloudQty: stockOf(910002).qty, cloudBtQ: Object.values(stockOf(910002).bt || {}).map(x => x.q).join() };
    // T3: تغيير الحد الأدنى فقط
    setup(910003, 7, false); await form(910003, () => { document.getElementById('fMinQty').value = '9'; });
    out.t3 = { minQty: stockOf(910003).minQty, cloudQty: stockOf(910003).qty };
    // T4: تغيير الكمية عمداً 10 -> 12 (فرق +2) والسحابة 7: النتيجة 9
    setup(910004, 7, false); await form(910004, () => { document.getElementById('fQty').value = '12'; });
    out.t4 = { cloudQty: stockOf(910004).qty };
    // T5: الجرد القديم: عدّ 20 والمحلي 10 والسحابة 7 -> 7 + 10 = 17
    setup(910005, 7, false); const P5 = products.find(x => x.id === 910005); invCounts[910005] = 20; window.Swal.fire = async () => ({ isConfirmed: true });
    try { await saveInventory(); } catch (e) { out.t5err = String(e).slice(0, 120); }
    await new Promise(r => setTimeout(r, 400)); out.t5 = { cloudQty: stockOf(910005).qty, localQty: P5.qty };
    // T6: ربط بديل (حقل عام) لمادة لها دفعات: لا تُمسّ الدفعات
    const P6 = setup(910006, 7, true); P6.subGid = 'g9'; await saveProductsPub([P6]); await new Promise(r => setTimeout(r, 300));
    out.t6 = { gid: pubOf(910006).subGid, cloudQty: stockOf(910006).qty, cloudBtQ: Object.values(stockOf(910006).bt || {}).map(x => x.q).join() };
    // T7: أداة تسعير المواد (سعر وكلفة فقط) على جهاز قديم: الكمية في السحابة لا تُمسّ
    const P7 = setup(910007, 7, false); P7.price = 2500; P7.costPrice = 1800; P7.pricing = 'manual'; await saveProductsDelta([{ p: P7, dq: 0, dl: 0, cost: 1800 }]); await new Promise(r => setTimeout(r, 300));
    out.t7 = { price: pubOf(910007).price, cloudQty: stockOf(910007).qty, cost: (stockOf(910007) || {}).costPrice };
    db = realDb; return out; });
  console.log(JSON.stringify(r), errs.length ? errs : 'no page errors');
  const ok = r.t1.price === 1500 && r.t1.cloudQty === 7 && r.t2.price === 1500 && r.t2.cloudQty === 7 && r.t2.cloudBtQ === '7' && r.t3.minQty === 9 && r.t3.cloudQty === 7 && r.t4.cloudQty === 9 && r.t5.cloudQty === 17 && r.t6.gid === 'g9' && r.t6.cloudQty === 7 && r.t6.cloudBtQ === '7' && r.t7.price === 2500 && r.t7.cloudQty === 7;
  console.log(ok ? 'PASS no save overwrites another device\'s stock' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1); })();

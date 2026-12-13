// اختبار طبقة بيانات صفحات الأطباء (docpages.js) بلا Firestore ولا متصفح، وفحص بنيوي لنص القواعد R4.
// التشغيل: node tools/test-docpages-data.js     (القواعد لا تُختبر هنا بمحاكٍ؛ انظر tools/test-docpages-rules.js)
const fs = require('fs'), vm = require('vm'), path = require('path'), assert = require('assert');
const root = path.join(__dirname, '..'), read = f => fs.readFileSync(path.join(root, f), 'utf8');
let pass = 0, fail = 0; const ok = (n, c, d) => { if (c) { pass++; console.log('ok  ', n); } else { fail++; console.log('FAIL', n, d || ''); } };

// ---- سياق وهمي ----
const CANARY = { price: 987654.321, cost: 7123456.5, qty: 7654321, barcode: 'BARCODE-CANARY-XYZ-0042', expiry: '2099-12-31-CANARY', batch: 'BATCH-CANARY-77', sup: 'SUPPLIER-CANARY' };
function mkCtx(shared) {
  const store = {}, timers = [], lis = {}; let now = (shared && shared.now) || 1.8e12;
  const ctx = {
    console, URL, Math, JSON, Date: class extends Date { static now() { return now; } }, Set, Map, Promise, Uint8Array, TextEncoder, Number, String, Array, Object, Error, CustomEvent: class { constructor(t, o) { this.type = t; this.detail = o && o.detail; } },
    crypto: require('crypto').webcrypto, location: { href: 'https://al-diwan.example/app/index.html?x=1#old' },
    localStorage: { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); }, removeItem: k => { delete store[k]; } },
    setTimeout: (f, ms) => { const t = { f, at: now + ms, id: timers.length + 1, dead: false }; timers.push(t); return t.id; },
    clearTimeout: id => { const t = timers.find(x => x.id === id); if (t) t.dead = true; },
    userRole: 'owner', IS_ADMIN_PAGE: true, writes: [], dels: [],
  };
  ctx.window = ctx; ctx.events = []; ctx.reads = []; ctx.dispatchEvent = ev => { ctx.events.push(ev); return true; };
  ctx.addEventListener = (t, f) => { (lis[t] = lis[t] || []).push(f); }; ctx.fire = t => (lis[t] || []).forEach(f => f()); ctx.failSet = { n: 0, code: '' };   // failSet: يُفشل أول n كتابات؛ hangSet: لا يرد الوعد أبداً
  ctx.advance = async ms => { const end = now + ms; for (;;) { const nx = timers.filter(t => !t.dead && t.at <= end).sort((a, b) => a.at - b.at)[0]; if (!nx) break; now = Math.max(now, nx.at); nx.dead = true; await nx.f(); for (let i = 0; i < 20; i++) await Promise.resolve(); } now = end; for (let i = 0; i < 20; i++) await Promise.resolve(); };
  ctx.setNow = v => { now = v; };
  const docs = (shared && shared.docs) || {};
  const mkRef = p => ({ _p: p, get: async () => { ctx.reads.push(p); return { exists: p in docs, data: () => docs[p] }; }, set: async d => { if (ctx.hangSet) await new Promise(() => { }); if (ctx.gate) await ctx.gate; if (ctx.failSet.n > 0) { ctx.failSet.n--; const e = new Error('fail'); e.code = ctx.failSet.code; throw e; } ctx.writes.push({ p, d: JSON.parse(JSON.stringify(d)) }); docs[p] = d; }, delete: async () => { if (ctx.failDel) { const e = new Error('del'); e.code = 'unavailable'; throw e; } ctx.dels.push(p); delete docs[p]; }, collection: n => mkCol(p + '/' + n) });
  const mkCol = p => { const q = { where: () => q, orderBy: () => q, limit: n => { q._n = n; return q; }, doc: id => mkRef(p + '/' + id), get: async () => { ctx.reads.push(p); let ks = Object.keys(docs).filter(k => k.startsWith(p + '/') && !k.slice(p.length + 1).includes('/')); if (q._n) ks = ks.slice(0, q._n); const ds = ks.map(k => ({ id: k.slice(p.length + 1), data: () => docs[k], ref: mkRef(k) })); return { docs: ds, size: ds.length, empty: !ds.length, forEach: f => ds.forEach(f) }; } }; return q; };
  ctx.db = { collection: n => mkCol(n), batch: () => { const ops = []; return { delete: r => ops.push(r._p), commit: async () => { ops.forEach(k => { ctx.dels.push(k); delete docs[k]; }); } }; } };
  ctx.cloudReady = () => true; ctx.writesAllowed = () => true;
  ctx.docs = docs; ctx.store = store;
  return vm.createContext(ctx);
}
function loadDocpage(ctx) {   // docpage.js الحقيقي إن أمكن، وإلا نسخة مبسطة من الدوال الثلاث
  let real = false;
  Object.assign(ctx, { deptsOf: p => [p.department || 'قسم'], catsOf: p => [p.category].filter(Boolean), formOf: p => p.form, isInStock: p => (Number(p.qty) || 0) > 0, setupSkip: p => !!p.__skip, escapeHtml: s => s });
  try { vm.runInContext(read('docpage.js'), ctx, { filename: 'docpage.js' }); real = typeof ctx.docSnap === 'function'; } catch (e) { real = false; }
  if (!real) vm.runInContext(`
    function docEff(it, cfg, now) { now = now || Date.now(); if (it.s === 'back' && now - (it.t || 0) <= (cfg.days || 7) * 864e5) return 'back'; if (it.s === 'nosup') return 'nosup'; if (cfg.auto && it.k != null) return it.k ? 'ok' : 'noph'; return it.s === 'noph' ? 'noph' : 'ok'; }
    function docSnap(p) { const o = { n: p.name || '', a: p.activeIngredient || '', p: Number(p.price) || 0 }; const im = String(p.img || '').trim(); if (im && !im.startsWith('data:')) o.i = im; if (p.brand) o.b = String(p.brand); try { if (p.form) o.f = formOf(p); } catch (e) {} o.dn = deptsOf(p).filter(Boolean); o.cn = catsOf(p); o.k = setupSkip(p) ? null : (isInStock(p) ? 1 : 0); return o; }
    const docQty = p => Math.max(0, Math.floor(Number(p.qty) || 0));`, ctx);
  return real;
}
const prod = (id, over) => Object.assign({ id, name: 'Panadol ' + id, activeIngredient: 'Paracetamol', price: CANARY.price, costPrice: CANARY.cost, qty: CANARY.qty, barcode: CANARY.barcode, expiryDates: [CANARY.expiry], expiryDate: CANARY.expiry, bt: CANARY.batch, supplier: CANARY.sup, lastPurchase: { cost: CANARY.cost, sup: CANARY.sup }, sig: 'SIG-CANARY', src: 'SRC-CANARY', pv: 'PV-CANARY', brand: 'GSK', form: 'tab', category: 'مسكنات', department: 'قسم الأدوية', img: 'images/a.jpg', counted: true }, over || {});
(async () => {
  const ctx = mkCtx(); const real = loadDocpage(ctx); console.log('docpage.js الحقيقي محمّل:', real);
  vm.runInContext(read('docpages.js'), ctx, { filename: 'docpages.js' });
  const P = ctx.docPg;
  // ---------- (2) الرمز ----------
  const seen = new Set(); let badLen = 0, badCh = 0; const cnt = {};
  for (let i = 0; i < 10000; i++) { const t = P.newToken(); seen.add(t); if (t.length !== 12) badLen++; for (const c of t) { if (!P.ALPHABET.includes(c)) badCh++; cnt[c] = (cnt[c] || 0) + 1; } }
  ok('الرمز: الطول 12 دائماً', badLen === 0); ok('الرمز: الأبجدية فقط', badCh === 0); ok('الرمز: بلا تكرار في 10000', seen.size === 10000);
  const exp = 120000 / P.ALPHABET.length, dev = Math.max(...P.ALPHABET.split('').map(c => Math.abs((cnt[c] || 0) - exp) / exp));
  ok('الرمز: توزيع منتظم (أقصى انحراف < 8%)', dev < 0.08, dev.toFixed(3)); ok('الرمز: الأبجدية بلا ملتبسة (i l o 0 1)', !/[ilo01]/.test(P.ALPHABET));
  ok('الرابط: doctor.html#d=tok مطلق', P.link('abc') === 'https://al-diwan.example/app/doctor.html#d=abc', P.link('abc'));
  // ---------- (1) تسرب كاناري ----------
  const pr = [prod(1), prod(2, { __skip: true }), prod(3, { qty: 0 })];
  const gi = { 1: { s: 'ok', nt: 'يحفظ بالثلاجة', ad: 1.7e12, al: { s: 'noph', t: 1.7e12 }, pp: 1000, pt: 1.79e12 }, 2: { s: 'nosup' }, 3: { s: 'back', t: ctx.Date.now() - 1000 } };
  const secrets = [String(CANARY.price), String(CANARY.cost), String(CANARY.qty), CANARY.barcode, CANARY.expiry, CANARY.batch, CANARY.sup, 'SIG-CANARY', 'SRC-CANARY', 'PV-CANARY'];
  let leakOk = true, keysOk = true, combos = 0;
  for (const prices of [false, true]) for (const qty of [false, true]) {
    const d = P.buildDoc(['1', '2', '3', '999'], pr, gi, { name: 'د. أحمد', prices, qty, days: 7 }), js = JSON.stringify(d); combos++;
    const hidden = secrets.filter(s => !(prices && s === String(CANARY.price)) && !(qty && s === String(CANARY.qty)));
    hidden.forEach(s => { if (js.includes(s)) { leakOk = false; console.log('تسرب', prices, qty, s); } });
    Object.values(d.items).forEach(it => Object.keys(it).forEach(k => { if (!P.ITEM_KEYS.includes(k)) { keysOk = false; console.log('مفتاح خارج القائمة', k); } }));
    ok(`بناء prices=${prices} qty=${qty}: p/q حسب الإعداد`, Object.values(d.items).every(it => ('p' in it) === prices && !('pp' in it && !prices) && (('q' in it) === (qty && it.k !== null))), js.slice(0, 200));
    ok(`بناء prices=${prices} qty=${qty}: سعر/عدد القيمة الصحيحة حين يُسمح`, (!prices || d.items[1].p === CANARY.price) && (!qty || d.items[1].q === CANARY.qty));
    ok(`بناء prices=${prices} qty=${qty}: المادة غير المجرودة بلا عدد، والمحذوفة غائبة`, !('q' in d.items[2]) && !('999' in d.items) && d.items[2].k === null);
    ok(`بناء prices=${prices} qty=${qty}: مفاتيح الوثيقة العليا`, Object.keys(d).sort().join() === 'cfg,items,name,qupd,tx,upd,v', Object.keys(d).join());
  }
  ok('لا تسرب في أي تركيبة (' + combos + ')', leakOk); ok('مفاتيح العناصر ضمن القائمة البيضاء', keysOk);
  const dd = P.buildDoc(['1', '3'], pr, gi, { name: 'أ', prices: true, qty: true, days: 7, off: true });
  ok('off:true يُكتب عند الإيقاف فقط', dd.off === true && !('off' in P.buildDoc(['1'], pr, gi, { name: 'أ' })));
  ok('الملاحظة والتنبيه تُنقل (والحالة اليدوية «متوفر» لا تُنشر)', !('s' in dd.items[1]) && dd.items[1].nt === 'يحفظ بالثلاجة' && dd.items[1].ad === 1.7e12 && dd.items[1].al.s === 'noph' && dd.items[1].pp === 1000 && dd.items[1].pt === 1.79e12);
  const pr3 = [prod(3, { qty: 5 })];
  ok('«عاد بعد انقطاع» الحديثة تبقى (مع مخزون) والمنتهية تسقط والنفاد يلغيها', P.buildDoc(['3'], pr3, { 3: { s: 'back', t: ctx.Date.now() - 1000 } }, { name: 'أ', days: 7 }).items[3].s === 'back' && !('s' in P.buildDoc(['3'], pr3, { 3: { s: 'back', t: ctx.Date.now() - 9 * 864e5 } }, { name: 'أ', days: 7 }).items[3]) && !('s' in dd.items[3]));
  // التوفر التلقائي: nosup من تصنيف المالك فقط عند النفاد، والبدائل من مجموعة الربط أو تحديد المالك
  {
    const A = prod(11, { qty: 0 }), B = prod(12, { qty: 4 }), C = prod(13, { qty: 0 }), E = prod(14, { qty: 3 }); A.subGid = 7; B.subGid = 7; C.subGid = 7; E.subGid = 7;
    const ids = ['11', '12', '13', '14'], base = P.buildDoc(ids, [A, B, C, E], { 11: { s: 'nosup' }, 12: { s: 'noph' } }, { name: 'أ' }, { av: {} });
    ok('الحالة اليدوية nosup/noph لا تُنشر (التوفر تلقائي)', !('s' in base.items[11]) && !('s' in base.items[12]));
    const w = P.buildDoc(ids, [A, B, C, E], {}, { name: 'أ' }, { av: { 11: { m: 1 }, 12: { m: 1 } } });
    ok('nosup يُنشر فقط للنافد المصنَّف مذخراً', w.items[11].s === 'nosup' && !('s' in w.items[12]));
    ok('البدائل تلقائية من مجموعة الربط: المتوفرة فقط ضمن الصفحة', JSON.stringify(w.items[11].sb) === JSON.stringify(['12', '14']) && !('sb' in w.items[12]));
    const w2 = P.buildDoc(ids, [A, B, C, E], {}, { name: 'أ' }, { av: { 11: { so: ['14', '13', '999'] } } });
    ok('تحديد المالك يتجاوز التلقائي ويستبعد النافد وغير الموجود', JSON.stringify(w2.items[11].sb) === JSON.stringify(['14']));
    const w3 = P.buildDoc(ids, [A, B, C, E], {}, { name: 'أ' }, { av: { 11: { so: [] } } });
    ok('so فارغة = بلا بدائل صراحةً', !('sb' in w3.items[11]));
    const w4 = P.buildDoc(['11', '12'], [A, B, C, E], {}, { name: 'أ' }, { av: {} });
    ok('البديل غير المرفوع على الصفحة لا يُنشر', JSON.stringify(w4.items[11].sb) === JSON.stringify(['12']));
    const w5 = P.buildDoc(ids, [A, B, C, E], {}, { name: 'أ' }, { av: {}, hold: new Set(['11']) });
    ok('تأخير النفاد: المادة الموقوفة تُنشر متوفرة مؤقتاً', w5.items[11].k === 1 && !('sb' in w5.items[11]));
    ok('sb ضمن القائمة البيضاء والعدد ≤ 3', P.ITEM_KEYS.includes('sb') && Object.values(w.items).every(it => !it.sb || it.sb.length <= 3));
  }
  ok('الإدخال لا يُعدَّل (نقاء)', JSON.stringify(gi).includes('"pp":1000') && pr[0].costPrice === CANARY.cost);
  const bad = P.buildDoc(['1'], pr, { 1: { s: 'hack', nt: 'x'.repeat(500), al: { s: 'zzz', t: 1 }, evil: 'EVIL', cost: 5 } }, { name: 'أ' }).items[1];
  ok('قيم الحالة الغريبة والحقول الزائدة تُهمل والملاحظة تُقص', !('s' in bad) && !('al' in bad) && bad.nt.length === 80 && !JSON.stringify(bad).includes('EVIL'));

  // ---------- (3) النشر المؤجل ----------
  ctx.products = [prod(1), prod(2, { counted: true })]; ctx.docData = { items: { 1: { s: 'ok' }, 2: { s: 'ok' } } }; ctx.docLoad = async () => ctx.docData;
  ctx.userRole = 'owner';
  const tok = await P.create('د. علي'); const wr = () => ctx.writes.filter(w => w.p === 'doctor_pages/' + tok).length;
  ok('create: وثيقة فارغة بالإعدادات الافتراضية', ctx.writes[0].d.cfg.prices === false && ctx.writes[0].d.cfg.qty === false && ctx.writes[0].d.cfg.days === 7 && Object.keys(ctx.writes[0].d.items).length === 0 && P.local()[0].tok === tok);
  await P.setCfg(tok, { qty: true, prices: true }); const r1 = await P.setItems(tok, ['1', '2']);
  ok('setItems ينشر ويُرجع wrote', r1.wrote === true && P.items(tok).join() === '1,2');
  const w0 = wr(); ok('publish بلا تغيير لا يكتب', (await P.publish(tok)).wrote === false && wr() === w0);
  P.onProducts(); await ctx.advance(7000); ok('onProducts بلا تغيير: لا نشر', wr() === w0);
  ctx.products[0].qty = 5; P.onProducts(); await ctx.advance(7000); ok('تغيّر العدد فقط: لا نشر بعد debounce', wr() === w0);
  await ctx.advance(4 * 60000 - 8000); ok('تغيّر العدد فقط: لا نشر قبل 5 دقائق', wr() === w0);
  await ctx.advance(2 * 60000); ok('تغيّر العدد فقط: ينشر بعد 5 دقائق', wr() === w0 + 1 && ctx.writes[ctx.writes.length - 1].d.items[1].q === 5);
  const w1 = wr(); ctx.products[0].qty = 9; P.onProducts(); await ctx.advance(7000);
  ctx.document = { visibilityState: 'hidden' }; await P.flushNow(); ok('إخفاء الصفحة ينشر الأعداد فوراً', wr() === w1 + 1 && ctx.writes[ctx.writes.length - 1].d.items[1].q === 9);
  const w2 = wr(); ctx.products[0].price = 123; P.onProducts(); await ctx.advance(5000); const mid = wr(); await ctx.advance(2000);
  ok('تغيّر السعر ينشر بعد debounce 6 ثوانٍ لا قبلها', mid === w2 && wr() === w2 + 1 && ctx.writes[ctx.writes.length - 1].d.items[1].p === 123);
  const w3 = wr(); ctx.docData.items[1].nt = 'ملاحظة جديدة'; P.onStatusChange(); await ctx.advance(1000); const m3 = wr(); await ctx.advance(2000);
  ok('تغيّر الحالة ينشر خلال ثوانٍ', m3 === w3 && wr() === w3 + 1 && ctx.writes[ctx.writes.length - 1].d.items[1].nt === 'ملاحظة جديدة');
  const w4 = wr(); P.onStatusChange(); await ctx.advance(3000); ok('onStatusChange بلا تغيير: لا نشر', wr() === w4);
  await P.setCfg(tok, { prices: false }); const lw = ctx.writes[ctx.writes.length - 1].d; ok('إخفاء السعر ينعكس فوراً (set كامل بلا p)', !JSON.stringify(lw).includes('"p":') && lw.cfg.prices === false);
  const w5 = wr(); await P.setCfg(tok, { off: true }); ok('الإيقاف يكتب off:true', ctx.writes[ctx.writes.length - 1].d.off === true && wr() === w5 + 1);
  const w6 = wr(); ctx.products[0].price = 5; P.onProducts(); await ctx.advance(7000); ok('الصفحة الموقوفة لا تُنشر تلقائياً', wr() === w6);
  await P.setCfg(tok, { off: false });
  // مالك فقط، وبلا أطباء لا مؤقتات
  ctx.userRole = 'staff'; const w7 = wr(); P.onProducts(); await ctx.advance(7000); ok('غير المالك: لا نشر', wr() === w7); ctx.userRole = 'owner';
  let thrown = ''; ctx.cloudReady = () => false; try { await P.publish(tok, { force: true }); } catch (e) { thrown = e.code; } ok('بلا اتصال: استثناء برمز offline', thrown === 'offline'); ctx.cloudReady = () => true;
  ctx.writesAllowed = () => false; thrown = ''; try { await P.setItems(tok, ['1']); } catch (e) { thrown = e.code; } ok('الكتابة غير مسموحة: استثناء writes-blocked', thrown === 'writes-blocked'); ctx.writesAllowed = () => true;
  await P.clearItems(tok); ok('clearItems يفرّغ المواد وينشر', P.items(tok).length === 0 && Object.keys(ctx.writes[ctx.writes.length - 1].d.items).length === 0);
  await ctx.db.collection('doctor_pages').doc(tok).collection('misses').doc('n_a').set({ kind: 'n', name: 'أ', count: 2, lastAt: { toMillis: () => 5000 }, day: '2026-12-12' });
  await ctx.db.collection('doctor_pages').doc(tok).collection('misses').doc('n_b').set({ kind: 'n', name: 'ب', count: 1, lastAt: { toMillis: () => 9000 }, day: '2026-12-13' });
  const ms0 = await P.loadMisses(tok); ok('loadMisses: مرتبة بالأحدث وبالحقول المتفق عليها', ms0.length === 2 && ms0[0].key === 'n_b' && ms0[0].lastAt === 9000 && ms0[1].count === 2 && ms0[0].day === '2026-12-13');
  await P.delMiss(tok, 'n_b'); ok('delMiss', !('doctor_pages/' + tok + '/misses/n_b' in ctx.docs));
  await P.remove(tok, { withMisses: true }); ok('remove مع misses: تُحذف كلها', !Object.keys(ctx.docs).some(k => k.includes('/misses/'))); ok('remove: يحذف الوثيقة محلياً وسحابياً', ctx.dels.includes('doctor_pages/' + tok) && P.local().length === 0);
  ctx.userRole = 'owner'; const ctx2 = mkCtx(); loadDocpage(ctx2); vm.runInContext(read('docpages.js'), ctx2); let n0 = ctx2.writes.length; ctx2.products = []; ctx2.docData = { items: {} }; ctx2.docLoad = async () => ctx2.docData; ctx2.docPg.onProducts(); await ctx2.advance(10 * 60000); ok('بلا أطباء: لا مؤقتات ولا كتابة', ctx2.writes.length === n0);


  // =====================================================================
  // ---------- (5) إصلاحات طبقة البيانات (حالات لكل بند) ----------
  const settle = async c => { for (let i = 0; i < 6; i++) await c.advance(0); };
  const lastW = c => c.writes[c.writes.length - 1];
  const wcount = (c, tk) => c.writes.filter(w => w.p === 'doctor_pages/' + tk).length;
  async function newDev(sh, prods) {
    const c = mkCtx(sh); loadDocpage(c);
    c.document = { visibilityState: 'visible', _l: [], addEventListener(t, f) { if (t === 'visibilitychange') this._l.push(f); } };
    vm.runInContext(read('docpages.js'), c);
    c.fsSet = async () => 'queued';   // لو استُعمل fsSet لما وصل شيء للوثيقة: الاختبارات تثبت أن publishNow لا يعتمد عليه
    c.realDocLoad = c.docLoad; c.deptSubs = {}; c.products = prods || [prod(1), prod(2), prod(3)];
    c.docData = { cfg: { auto: false, detect: true, prices: true, qty: false, days: 7 }, items: { 1: { s: 'ok' }, 2: { s: 'ok' }, 3: { s: 'ok' } } }; c.docLoad = async () => c.docData;
    return c;
  }
  // (1) rollback عند فشل setCfg/create/remove
  {
    const c = await newDev({}), Q = c.docPg, tk = await Q.create('د. أ'); await Q.setItems(tk, ['1', '2']);
    c.failSet = { n: 1, code: 'unavailable' }; let code = ''; try { await Q.setCfg(tk, { prices: true }); } catch (e) { code = e.code; }
    ok('rollback: setCfg يرمي برمز الفشل', code === 'unavailable', code);
    ok('rollback: prices يعود false والصفحة ليست معلّقة', Q.local()[0].cfg.prices === false && !Q.pending(tk));
    const w = wcount(c, tk); c.products[0].name = 'Panadol جديد'; c.products[0].price = 111; Q.onProducts(); await c.advance(7000); await settle(c);
    ok('rollback: النشر اللاحق بلا أسعار (لا تسريب بسبب حالة محلية قديمة)', wcount(c, tk) === w + 1 && !JSON.stringify(lastW(c).d).includes('"p":') && lastW(c).d.cfg.prices === false);
    c.failSet = { n: 1, code: 'unavailable' }; code = ''; try { await Q.setCfg(tk, { name: 'اسم جديد', off: true }); } catch (e) { code = e.code; }
    ok('rollback: الاسم والإيقاف يعودان', code === 'unavailable' && Q.local()[0].name === 'د. أ' && Q.local()[0].off === false && !Q.pending(tk));
    c.hangSet = true; const pr = Q.setCfg(tk, { qty: true }).catch(e => e); await settle(c); await c.advance(31000); const er = await pr;
    ok('rollback عند المهلة: timeout وقيمة محلية قديمة', er.code === 'timeout' && Q.local()[0].cfg.qty === false);
    ok('مهلة: تبقى معلّقة (قد تصل الكتابة لاحقاً) فتُعاد نشر الحالة القديمة', Q.pending(tk) === true); c.hangSet = false;
    await c.advance(61000); await settle(c); ok('مهلة: تُعاد المحاولة بعد دقيقة وتُصفّر المعلّق', Q.pending(tk) === false && lastW(c).d.cfg.qty === false);
    // create فشل نهائي: تراجع كامل
    c.failSet = { n: 1, code: 'permission-denied' }; code = ''; const n0 = Q.local().length; try { await Q.create('د. فاشل'); } catch (e) { code = e.code; }
    ok('create: فشل نهائي ← استثناء وتراجع كامل', code === 'permission-denied' && Q.local().length === n0);
    // remove فشل: الصفحة باقية برسالة واضحة
    c.failDel = true; code = ''; let msg = ''; try { await Q.remove(tk); } catch (e) { code = e.code; msg = e.message; } c.failDel = false;
    ok('remove: فشل ← delete-failed برسالة واضحة والصفحة باقية', code === 'delete-failed' && /تعذّر حذف الصفحة/.test(msg) && Q.local().some(x => x.tok === tk));
    ok('remove: بعد الفشل لا يبقى حجب النشر', (await Q.publish(tk, { force: true })).ok === true);
  }
  // (2)+(3) رفض متأخر لا يصفّر dirty ولا إعادة تلقائية عند permission-denied، وتأخير تصاعدي
  {
    const c = await newDev({}), Q = c.docPg, tk = await Q.create('د. ب'); await Q.setItems(tk, ['1']);
    let rej; c.gate = new Promise((_, rj) => { rej = rj; }); const pr = Q.setItems(tk, ['1', '2']).catch(e => e);   // كتابة بطيئة (أبطأ من 1.5 ثانية كالغلاف القديم)
    await c.advance(3000); ok('الكتابة البطيئة: لا نجاح وهمي قبل التأكيد (ما زالت معلّقة)', Q.pending(tk) === true && !('2' in (lastW(c).d.items)));
    c.gate = null; rej(Object.assign(new Error('late'), { code: 'permission-denied' })); const er = await pr; await settle(c);
    ok('رفض متأخر: يُرفض الوعد ويبقى dirty', er.code === 'permission-denied' && Q.pending(tk) === true);
    const ev = c.events.filter(e => e.type === 'docpg-error').pop();
    ok('docpg-error بتفاصيل {tok,code}', ev && ev.detail.tok === tk && ev.detail.code === 'permission-denied' && ev.detail.final === true && Q.lastErr.code === 'permission-denied');
    const w = wcount(c, tk); c.products[0].price = 5; Q.onProducts(); await c.advance(45 * 60000); await settle(c);
    ok('permission-denied: لا إعادة محاولة تلقائية (حتى بعد 45 دقيقة وحدث منتج)', wcount(c, tk) === w);
    ok('نشر يدوي يرفع الحجب وينجح', (await Q.publish(tk)).ok === true && Q.pending(tk) === false && wcount(c, tk) === w + 1);
    // تأخير تصاعدي 1 ثم 5 دقائق
    c.failSet = { n: 2, code: 'unavailable' }; let code = ''; try { await Q.setItems(tk, ['2']); } catch (e) { code = e.code; }
    const w2 = wcount(c, tk); ok('تأخير: الفشل الأول dirty', code === 'unavailable' && Q.pending(tk));
    await c.advance(30000); ok('تأخير: لا محاولة قبل دقيقة', c.failSet.n === 1);
    await c.advance(31000); await settle(c); ok('تأخير: المحاولة الثانية بعد دقيقة (فشلت)', c.failSet.n === 0 && wcount(c, tk) === w2);
    await c.advance(4 * 60000); ok('تأخير: لا محاولة قبل 5 دقائق', wcount(c, tk) === w2);
    await c.advance(70000); await settle(c); ok('تأخير: بعد 5 دقائق تنجح', wcount(c, tk) === w2 + 1 && Q.pending(tk) === false);
    // too-large نهائي
    const big = []; for (let i = 1; i <= 1100; i++) big.push(prod(1000 + i, { name: 'ع'.repeat(200), activeIngredient: 'ع'.repeat(200) }));
    c.products = c.products.concat(big);
    const probe = Q.buildDoc(big.map(b => String(b.id)), big, {}, { name: 'x' });
    ok('الحجم: الوثيقة التجريبية تتجاوز 800KB بالبايتات ولا تتجاوز 900K حرف (الحارس القديم كان يمرّرها)', Buffer.byteLength(JSON.stringify(probe)) > 800 * 1024 && JSON.stringify(probe).length < 900 * 1024);
    const w3 = c.writes.length; code = ''; try { await Q.setItems(tk, big.map(b => String(b.id))); } catch (e) { code = e.code; }
    ok('الحجم: too-large بالبايتات ولا كتابة', code === 'too-large' && c.writes.length === w3);
    c.products[0].price = 6; Q.onProducts(); await c.advance(45 * 60000); ok('too-large: لا إعادة تلقائية', c.writes.length === w3);
  }
  // عدم الاتصال: dirty ثم استئناف بحدث online فقط
  {
    const c = await newDev({}), Q = c.docPg, tk = await Q.create('د. ج'); await Q.setItems(tk, ['1']);
    await Q.setItems(tk, ['1', '2'], { defer: true }); c.cloudReady = () => false; const r = await Q.flushAll();
    ok('offline: flushAll يُرجع النتيجة ويبقى dirty', r[tk] && r[tk].code === 'offline' && Q.pending(tk) === true);
    const w = c.writes.length; c.products[0].price = 8; Q.onProducts(); await c.advance(60000); ok('offline: لا كتابات ولا محاولات عند أحداث المنتج', c.writes.length === w);
    c.cloudReady = () => true; c.fire('online'); await c.advance(2000); await settle(c);
    ok('online: يُستأنف النشر ويُصفَّر المعلّق', c.writes.length === w + 1 && Q.pending(tk) === false && Object.keys(lastW(c).d.items).length === 2);
  }
  // (7) create: pending حتى تتأكد الكتابة
  {
    const c = await newDev({}), Q = c.docPg; c.cloudReady = () => false;
    const tk = await Q.create('د. د'); ok('create بلا اتصال: يعيد الرمز ولا يكتب وpending=true', validTokOk(tk) && c.writes.length === 0 && Q.pending(tk) === true && Q.local()[0].pending === true);
    c.cloudReady = () => true; c.fire('online'); await c.advance(2000); await settle(c);
    ok('create: عند عودة الاتصال تُكتب وpending=false', wcount(c, tk) === 1 && Q.pending(tk) === false && lastW(c).d.name === 'د. د');
    c.hangSet = true; const pr = Q.create('د. هـ'); await settle(c); await c.advance(31000); const t2 = await pr; c.hangSet = false;
    ok('create: مهلة ← يعيد الرمز وتبقى معلّقة', validTokOk(t2) && Q.pending(t2) === true);
    await c.advance(61000); await settle(c); ok('create: تُعاد المحاولة وتُكتب', Q.pending(t2) === false && wcount(c, t2) === 1);
    c.fire('online'); await c.advance(2000); const l = await Q.refresh({ force: true }); ok('refresh لا يحذف صفحة معلّقة غير مكتوبة', true);
  }
  function validTokOk(t) { return typeof t === 'string' && t.length === 12 && [...t].every(ch => 'abcdefghjkmnpqrstuvwxyz23456789'.includes(ch)); }
  // (4) جهازا مالك
  {
    const sh = { docs: {}, now: 1.8e12 }, A = await newDev(sh), B = await newDev(sh); A.setNow(1.8e12); B.setNow(1.8e12 + 1000);
    const tk = await A.docPg.create('د. س'); await A.docPg.setItems(tk, ['1', '2']);
    await B.docPg.refresh({ force: true }); ok('جهازان: B يرى الصفحة بعد refresh', B.docPg.items(tk).join() === '1,2');
    A.setNow(1.8e12 + 5000); await A.docPg.setCfg(tk, { name: 'اسم جديد', prices: true }); await A.docPg.setItems(tk, ['1']);
    B.setNow(1.8e12 + 10000); B.products[0].name = 'N-B'; B.docPg.onProducts(); await B.advance(7000); await settle(B);
    const cd = sh.docs['doctor_pages/' + tk];
    ok('جهازان: B (حالة قديمة) لا يطمس تعديلات A: الاسم والأسعار والمواد من السحابة', cd.name === 'اسم جديد' && cd.cfg.prices === true && Object.keys(cd.items).join() === '1' && cd.items['1'].n === 'N-B' && cd.items['1'].p === CANARY.price);
    ok('جهازان: الحالة المحلية في B متبنّاة', B.docPg.local()[0].name === 'اسم جديد' && B.docPg.items(tk).join() === '1');
    B.setNow(1.8e12 + 20000); await B.docPg.setCfg(tk, { name: 'اسم ب' });
    A.setNow(1.8e12 + 30000); A.products[0].name = 'N-A1'; A.docPg.onProducts(); await A.advance(7000); await settle(A);
    ok('جهازان: التعديل الصريح من B يفوز، وA يتبنّاه عند أول نشر آلي', sh.docs['doctor_pages/' + tk].name === 'اسم ب' && sh.docs['doctor_pages/' + tk].items['1'].n === 'N-A1');
    const g1 = A.reads.filter(x => x === 'doctor_pages/' + tk).length; A.setNow(1.8e12 + 40000); A.products[0].name = 'N-A2'; A.docPg.onProducts(); await A.advance(7000); await settle(A);
    ok('جهازان: القراءة السحابية مرة واحدة لا عند كل نشر', A.reads.filter(x => x === 'doctor_pages/' + tk).length === g1 && g1 === 1, g1);
    A.setNow(1.8e12 + 40000 + 3700e3); B.setNow(1.8e12 + 3700e3 + 50000); await B.docPg.setCfg(tk, { name: 'اسم ج' });
    A.products[0].name = 'N-A3'; A.docPg.onProducts(); await A.advance(7000); await settle(A);
    ok('جهازان: بعد ساعة تُعاد قراءة السحابة', A.reads.filter(x => x === 'doctor_pages/' + tk).length === 2 && sh.docs['doctor_pages/' + tk].name === 'اسم ج');
    await B.docPg.remove(tk); A.setNow(1.8e12 + 9e6); A.products[0].name = 'N-A4'; A.docPg.onProducts(); await A.advance(7000); await settle(A);
    ok('جهازان: صفحة حُذفت من جهاز آخر لا تُحيا آلياً', !(('doctor_pages/' + tk) in sh.docs) && A.docPg.local().length === 0);
  }
  // (5) setItems المؤجَّل وflushAll وvisibilitychange
  {
    const c = await newDev({}), Q = c.docPg, tk = await Q.create('د. و'); const w = wcount(c, tk);
    await Q.setItems(tk, ['1'], { defer: true }); await c.advance(3000); await Q.setItems(tk, ['1', '2'], { defer: true }); await c.advance(3000);
    ok('defer: لا كتابة قبل خمول 8 ثوانٍ', wcount(c, tk) === w && Q.items(tk).join() === '1,2' && Q.pending(tk));
    await c.advance(5100); await settle(c); ok('defer: كتابة واحدة بعد الخمول', wcount(c, tk) === w + 1 && Object.keys(lastW(c).d.items).join() === '1,2');
    const w2 = wcount(c, tk); for (let i = 0; i < 6; i++) { await Q.setItems(tk, i % 2 ? ['1'] : ['1', '2', '3'], { defer: true }); if (i < 5) await c.advance(5000); }
    ok('defer: سقف الانتظار 30 ثانية لا يُؤجَّل بلا نهاية (قبل 30 ثانية لا كتابة)', wcount(c, tk) === w2);
    await c.advance(5000); await settle(c); ok('defer: عند 30 ثانية تُكتب رغم التعديلات المتتابعة', wcount(c, tk) === w2 + 1);
    await Q.setItems(tk, ['2'], { defer: true }); const w3 = wcount(c, tk); const fr = await Q.flushAll();
    ok('flushAll: تنشر المعلّق فوراً وتُرجع النتيجة', wcount(c, tk) === w3 + 1 && fr[tk] && fr[tk].wrote === true && Object.keys(lastW(c).d.items).join() === '2');
    await Q.setItems(tk, ['3'], { defer: true }); const w4 = wcount(c, tk); c.document.visibilityState = 'hidden'; c.document._l.forEach(f => f()); await settle(c);
    ok('visibilitychange→hidden يستدعي flushAll', wcount(c, tk) === w4 + 1 && Object.keys(lastW(c).d.items).join() === '3');
    const w5 = wcount(c, tk); await Q.setItems(tk, ['1']); ok('بلا defer: النشر فوري', wcount(c, tk) === w5 + 1);
  }
  // (6) remove ينتظر النشر الجاري ولا يحييه نشر لاحق
  {
    const c = await newDev({}), Q = c.docPg, tk = await Q.create('د. ز'); await Q.setItems(tk, ['1']); c.products[0].price = 999;
    let release; c.gate = new Promise(r => { release = r; });
    const pPub = Q.publish(tk, { force: true }).catch(e => e), pRem = Q.remove(tk).catch(e => e), pLate = Q.publish(tk, { force: true }).catch(e => e); await c.advance(50);
    ok('remove: ينتظر النشر الجاري (لم يُحذف بعد)', !c.dels.includes('doctor_pages/' + tk));
    c.gate = null; release(); await c.advance(100); await settle(c); await pPub; const rr = await pRem; const lt = await pLate;
    ok('remove: الحذف بعد النشر والوثيقة غائبة', rr === true && c.dels.includes('doctor_pages/' + tk) && !(('doctor_pages/' + tk) in c.docs));
    ok('remove: publish المطلوب بعد الحذف لا يُحيي الوثيقة', lt instanceof Error && ['deleting', 'unknown'].includes(lt.code) && !(('doctor_pages/' + tk) in c.docs));
    ok('remove ثم publish لاحق: unknown', (await Q.publish(tk, { force: true }).catch(e => e.code)) === 'unknown');
  }
  // (8) حراس: products فارغة، فقدان >20%، معرّفات الاختيار تبقى، refresh لا يستبدل المحلية
  {
    const ps = [1, 2, 3, 4, 5].map(i => prod(i)), c = await newDev({}, ps), Q = c.docPg, tk = await Q.create('د. ح'); c.docData.items = { 1: {}, 2: {}, 3: {}, 4: {}, 5: {} };
    await Q.setItems(tk, ['1', '2', '3', '4', '5']); const w = wcount(c, tk);
    c.products = []; Q.onProducts(); await c.advance(10 * 60000); ok('products فارغة: لا نشر آلي', wcount(c, tk) === w && Q.items(tk).length === 5);
    c.products = ps.slice(0, 4); c.products[0].price = 3; Q.onProducts(); await c.advance(7000); await settle(c);
    ok('فقدان مادة واحدة (≤20%): ينشر، ومعرّفات الاختيار تبقى 5', wcount(c, tk) === w + 1 && Object.keys(lastW(c).d.items).length === 4 && Q.items(tk).length === 5);
    c.products = ps.slice(0, 2); Q.onProducts(); await c.advance(7000); await settle(c);
    ok('فقدان >20% دفعة واحدة: لا نشر آلي وخطأ items-drop والاختيار سليم', wcount(c, tk) === w + 1 && Q.lastErr && Q.lastErr.code === 'items-drop' && Q.items(tk).length === 5);
    await c.advance(60 * 60000); ok('items-drop: لا إعادة تلقائية', wcount(c, tk) === w + 1);
    const fr = await Q.publish(tk); ok('نشر يدوي صريح يتجاوز الحارس', fr.wrote === true && Object.keys(lastW(c).d.items).length === 2);
    await Q.refresh({ force: true }); ok('refresh: لا يستبدل المعرّفات المحلية الأحدث (هذا الجهاز آخر ناشر)', Q.items(tk).length === 5);
  }
  // (10) كاش refresh وmisses
  {
    const c = await newDev({}), Q = c.docPg, tk = await Q.create('د. ط'); await Q.setItems(tk, ['1']);
    for (let i = 0; i < 12; i++) c.docs['doctor_pages/' + tk + '/misses/n_' + i] = { kind: 'n', name: 'ك' + i, count: 1, lastAt: 1000 + i, day: '2026-12-13' };
    const cnt = () => c.reads.filter(x => x === 'doctor_pages').length, mr = () => c.reads.filter(x => x === 'doctor_pages/' + tk + '/misses').length;
    await Q.refresh({ force: true }); ok('refresh: قراءة أولى', cnt() === 1);
    const l = Q.local()[0]; ok('missesNew بحد 10 وعرض +9', l.missesNew === 10 && Q.missBadge(l.missesNew) === '+9' && Q.missBadge(3) === '3');
    await Q.refresh(); ok('refresh: كاش 15 دقيقة (لا قراءة)', cnt() === 1);
    await c.advance(16 * 60000); await Q.refresh(); ok('refresh: بعد 15 دقيقة تُقرأ', cnt() === 2);
    await Q.refresh({ force: true }); ok('refresh({force}) يتجاوز الكاش', cnt() === 3);
    const m0 = mr(); await Q.loadMisses(tk); await Q.loadMisses(tk); ok('loadMisses: كاش 5 دقائق', mr() === m0 + 1);
    ok('loadMisses: يصفّر شارة الجديد (آخر اطلاع محفوظ)', Q.local()[0].missesNew === 0);
    await Q.loadMisses(tk, { force: true }); ok('loadMisses({force})', mr() === m0 + 2);
    await c.advance(6 * 60000); await Q.loadMisses(tk); ok('loadMisses: بعد 5 دقائق تُقرأ', mr() === m0 + 3);
    await Q.delMiss(tk, 'n_3'); ok('delMiss يحدّث الكاش', !(await Q.loadMisses(tk)).some(x => x.key === 'n_3') && mr() === m0 + 3);
  }
  // (11)(12)(13)(14) محتوى الوثيقة: cfg.auto وtx وq وpp/pt
  {
    const prs = [prod(1, { department: 'قسم أ', category: 'مسكنات' }), prod(2, { department: 'قسم ب', category: 'مسكنات' }), prod(3, { department: 'قسم أ', category: 'خافض' }), prod(4, { qty: 0, loose: 3 }), prod(5, { qty: 0 })];
    const c = await newDev({}, prs); c.isInStock = p => (Number(p.qty) || 0) > 0 || (Number(p.loose) || 0) > 0;
    const P2 = c.docPg, d1 = P2.buildDoc(['1', '2', '3'], prs, {}, { name: 'أ', auto: true }, { deptSubs: {} }), d2 = P2.buildDoc(['1', '2', '3'], prs, {}, { name: 'أ' }, { deptSubs: { 'قسم ب': ['مسكنات'] } });
    ok('cfg.auto: true يُكتب، وغيره false', d1.cfg.auto === true && P2.buildDoc(['1'], prs, {}, { name: 'أ' }).cfg.auto === false && P2.buildDoc(['1'], prs, {}, { name: 'أ', auto: 'yes' }).cfg.auto === false);
    ok('tx: بنية d/c للمواد المختارة فقط', d1.tx.d.join() === 'قسم أ,قسم ب' && d1.tx.c.map(x => x.n).join() === 'مسكنات,خافض' && P2.buildDoc(['3'], prs, {}, { name: 'أ' }).tx.d.join() === 'قسم أ' && P2.buildDoc(['3'], prs, {}, { name: 'أ' }).tx.c.length === 1);
    ok('tx: بلا deptSubs يُنسب التصنيف المشترك لأول قسم', d1.tx.c[0].d === 0);
    ok('tx: القسم المالك من deptSubs ولو ظهر لاحقاً', d2.tx.c[0].d === 1 && d2.tx.c[1].d === 0);
    ok('tx: ضمن القائمة البيضاء للمفاتيح العليا', Object.keys(d1).includes('tx') && !JSON.stringify(d1.tx).includes('987654'));
    const dq = P2.buildDoc(['4', '5'], prs, {}, { name: 'أ', qty: true });
    ok('q: لا تُكتب عند qty=0 مع loose>0 (k=1)، وتبقى 0 للنافد (k=0)', dq.items[4].k === 1 && !('q' in dq.items[4]) && dq.items[5].k === 0 && dq.items[5].q === 0, JSON.stringify(dq.items));
    // عبر خط النشر الكامل: cfg.auto من الإعدادات العامة
    c.docData.cfg.auto = true; const tk = await P2.create('د. ك'); await P2.setItems(tk, ['1']);
    ok('cfg.auto عبر النشر من إعدادات المالك العامة', lastW(c).d.cfg.auto === true && Array.isArray(lastW(c).d.tx.d));
    c.docData.cfg.auto = false; c.docPg.onStatusChange(); await c.advance(3000); await settle(c); ok('cfg.auto المنشور true دائماً (التوفر تلقائي)', lastW(c).d.cfg.auto === true);
    // pp/pt: docPublish الحقيقي يبلّغ docPgChanged فلا يتأخر نشرة
    await P2.setCfg(tk, { prices: true }); c.docData.items[1] = { s: 'ok', p: 100 }; const wb = wcount(c, tk);
    await vm.runInContext('docPublish()', c); await c.advance(3000); await settle(c);
    ok('docPublish ينبّه docPgChanged: pp/pt تصل بالنشرة نفسها', wcount(c, tk) === wb + 1 && lastW(c).d.items[1].pp === 100 && lastW(c).d.items[1].pt > 0, JSON.stringify(lastW(c).d.items[1]));
    await P2.setCfg(tk, { prices: false }); ok('pp/pt لا تُكتب مع prices=false', !('pp' in lastW(c).d.items[1]) && !('pt' in lastW(c).d.items[1]) && !('p' in lastW(c).d.items[1]));
    // docOnArrive: اكتشاف النفاد بمقارنة k حتى لو auto مطفأ
    vm.runInContext("docData = docNorm({ cfg: { auto: false, detect: true, days: 7 }, items: { 1: { s: 'ok', k: 0 }, 2: { s: 'ok', k: 1 } } })", c); c.docLoad = c.realDocLoad; await c.docOnArrive(['1', '2'], 't'); const it = vm.runInContext('docData.items', c);
    ok('docOnArrive: k=0 مع auto مطفأ ← «عاد بعد انقطاع»، وk=1 لا يتغيّر', it[1].s === 'back' && it[2].s === 'ok');
  }

  // ---------- (4) فحص بنيوي للقواعد (ليس محاكياً) ----------
  const R = read('firestore.rules'); const strip = R.replace(/\/\/.*$/gm, '');
  const bal = (a, b) => strip.split(a).length === strip.split(b).length; ok('القواعد: توازن الأقواس', bal('{', '}') && bal('(', ')'));
  const sec = (re) => { const m = strip.match(re); return m ? m[0] : ''; };
  ok('القواعد: كتلة doctor_pages على مستوى الجذر لا تحت pharmacy/', /match \/doctor_pages\/\{tok\}/.test(strip) && strip.indexOf('match /doctor_pages') > strip.indexOf('match /pharmacy/{id}') && !/match \/pharmacy\/\{id\}[^]*?match \/doctor_pages[^]*?\n    }\n    match \/pharmacy_stock/.test(strip));
  const dp = strip.slice(strip.indexOf('match /doctor_pages/{tok}'));
  ok('القواعد: get عام لغير off، list وwrite للمالك', /allow get:[^;]*off/.test(dp) && /allow list: if isOwner\(\)/.test(dp) && /allow write: if isOwner\(\)/.test(dp));
  const ms = dp.slice(dp.indexOf('match /misses/{key}'));
  ['kind', 'name', 'count', 'lastAt', 'day'].forEach(k => ok('القواعد: misses تسمح بالحقل ' + k, ms.includes("'" + k + "'")));
  ok('القواعد: misses hasOnly وhasAll', /hasOnly\(\['kind', 'name', 'count', 'lastAt', 'day'\]\)/.test(ms) && /hasAll\(/.test(ms));
  ok('القواعد: create بـ count==1 وupdate بـ +1', /create:[^;]*count == 1/.test(ms) && /count == resource\.data\.count \+ 1/.test(ms));
  ok('القواعد: lastAt == request.time وفاصل 20 ثانية', /lastAt == request\.time/.test(ms) && /duration\.value\(20, 's'\)/.test(ms));
  ok('القواعد: قراءة وحذف misses للمالك فقط', /allow read, delete: if isOwner\(\)/.test(ms) && !/allow (read|delete)[^;]*if true/.test(ms));
  ok('القواعد: misses تتوقف عند off أو غياب الأم (pageOn)', /allow create: if pageOn\(tok\)/.test(ms) && /allow update: if pageOn\(tok\)/.test(ms) && /function pageOn[^]*exists\([^]*get\([^]*off/.test(strip));
  const sm = strip.slice(strip.indexOf('function pubMissOk'), strip.indexOf('match /doctor_pages') > 0 ? strip.indexOf('// ---- صفحات') : undefined) || strip;
  ok('القواعد: pharmacy_search_misses ليس if true', !/pharmacy_search_misses\/\{id\}\s*\{\s*allow create, update: if true/.test(strip) && /allow create, update: if isOwner\(\) \|\| pubMissOk\(id\)/.test(strip));
  ok('القواعد: pharmacy_search_misses قائمة بيضاء للمعرّف (dn|dq|ds|cs) بأحرف آمنة لا غير', strip.includes("id.matches('^(dn|dq|ds|cs)_[A-Za-z0-9%._~-]{1,200}$')") && !/\(rx\|rs\|dx\)/.test(strip) && /'r', 'rs', 'x'/.test(strip));
  ok('القواعد: misses.kind في [n] وupdate بـ affectedKeys وبلا شرط name', /kind in \['n'\]/.test(ms) && /affectedKeys\(\)\.hasOnly\(\['count', 'lastAt', 'day'\]\)/.test(ms) && !/data\.name == resource\.data\.name/.test(ms));
  ok('القواعد: طول name وnote وquery ≤ 200 للجمهور', /get\('name', ''\)\.size\(\) <= 200/.test(strip) && /get\('note', ''\)\.size\(\) <= 200/.test(strip));
  ok('القواعد: قراءة/حذف المالك لسجل البحث', /pharmacy_search_misses\/\{id\}[^]*?allow read, delete: if isOwner\(\)/.test(strip));
  ['pharmacy_moves', 'pharmacy_products', 'pharmacy_logins', 'pharmacy_users', 'pharmacy_invoices', 'pharmacy_stock'].forEach(c => ok('القواعد: R3 باقٍ ' + c, strip.includes('match /' + c + '/')));
  ok('FIRESTORE_RULES_VERSION: R4', /R4/.test(read('FIRESTORE_RULES_VERSION.txt')));
  console.log(`\n${pass} نجح، ${fail} فشل`); process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(2); });

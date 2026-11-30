const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; const realDb = db; currentUser = currentUser || { uid: 'u1' };
    window.requireOnline = () => true; window.bkRefresh = async () => { }; window.pushToCloud = async () => { }; window.downloadFile = async () => { };
    window.fv = () => ({ delete: () => ({ __del: 1 }), increment: n => ({ inc: n }), arrayUnion: () => 0, arrayRemove: () => 0 });
    // ---- بوابة السحابة الفارغة/غير المحمّلة، والجهاز فارغ ----
    const sets = []; let serverEmpty = false, titles = [];
    const mk = () => ({ collection: n => ({ doc: id => ({ path: n + '/' + id, get: async () => ({ exists: false }) }), limit: () => ({ get: async () => ({ empty: serverEmpty }) }) }), batch: () => ({ set: (r, d) => sets.push(r.path), update: () => { }, commit: async () => { } }) });
    db = mk(); const savedProducts = products; products = []; cloudPub = [];
    window.Swal.fire = async o => { titles.push(o && o.title || ''); return { isConfirmed: true, isDenied: false }; };
    const file = { app: 'diwan-pharmacy', version: 2, full: true, scope: 'full', exportedAt: new Date().toISOString(), products: [{ id: 880001, name: 'GateMed', price: 1, qty: 77, loose: 0, barcodes: [] }] };
    serverEmpty = false; await applyBackupData(file);
    out.gateNonEmptyRefuses = titles.some(t => /لا يمكن المتابعة/.test(t)) && sets.length === 0;
    titles = []; serverEmpty = true; await applyBackupData(file);   // وضع المعلومات (confirm) والسحابة فارغة => يطلب الكامل
    out.gateEmptyInfoAsksFull = titles.some(t => /السحابة فارغة/.test(t)) && sets.length === 0;
    products = savedProducts;
    // ---- bkDropCloudExisting: الفشل يترك السجل، والأحدث بالسحابة يُترك ----
    const opts = [];
    db = { collection: () => ({ doc: id => ({ get: async o => { opts.push(o && o.source); if (id === 'bad') throw new Error('x'); if (id === 'newer') return { exists: true, data: () => ({ editedAt: '2026-12-01' }) }; if (id === 'older') return { exists: true, data: () => ({ editedAt: '2026-01-01' }) }; return { exists: false }; } }) }) };
    window.cloudReady = () => true; Object.defineProperty(navigator, 'onLine', { value: true, configurable: true });
    const plan = [{ c: { coll: 'pharmacy_purchases', label: 'وارد', key: 'purchases', ts: r => String(r.editedAt || '') }, add: [{ id: 'bad' }, { id: 'ok' }], upd: [{ id: 'newer', editedAt: '2026-06-01' }, { id: 'older', editedAt: '2026-06-01' }], keep: 0, total: 4 }];
    const sk = await bkDropCloudExisting(plan);
    out.dropRules = sk === 2 && plan[0].add.map(x => x.id).join() === 'ok' && plan[0].upd.map(x => x.id).join() === 'older' && window.__bkUnverified === 1 && opts.every(o => o === 'server');
    // ---- B6: شريحة 0 مسجّلة، شريحة 1 لا ----
    const batches = [];
    db = { collection: n => ({ doc: id => ({ path: n + '/' + id, get: async () => ({ exists: id.endsWith('#0'), metadata: {} }) }) }), batch: () => { const b = { w: [], set(r) { this.w.push(r.path); }, update() { }, async commit() { batches.push(this.w); } }; return b; } };
    isFirebaseReady = true; currentUser = currentUser || { uid: 'u1' };
    const ps = []; for (let i = 0; i < 20; i++) ps.push({ id: 990000 + i, name: 'B6_' + i, price: 1, qty: 10, loose: 0, barcodes: [] });
    products.push(...ps); ps.forEach(q => { stockMap[String(q.id)] = { qty: 10, loose: 0 }; });
    const ents = ps.map(q => { q.qty = 9; return { p: q, dq: -1, dl: 0 }; });   // الأثر مطبَّق محلياً
    const op = { key: 'b6test:sale', kind: 'sale', inv: 'x', no: '1' };
    const ok = await saveProductsDelta(ents, op);
    const moveWrites = batches.flat().filter(x => x.startsWith('pharmacy_moves/'));
    out.b6 = ok === true && batches.length === 1 && moveWrites.join() === 'pharmacy_moves/b6test:sale#1' && ps.slice(0, 15).every(q => q.qty === 10) && ps.slice(15).every(q => q.qty === 9);
    out.b6OpFlag = op.already === false || op.already === undefined;
    products = products.filter(q => q.id < 990000);
    // ---- B6: قراءة الشريحة 1 تنتهي مهلتها ثم يرفض الخادم كتابتها لأنها مسجّلة: لا انعكاس مزدوج ----
    let g1 = 0;
    db = { collection: n => ({ doc: id => ({ path: n + '/' + id, get: async () => { if (id.endsWith('#1')) { g1++; if (g1 === 1) return new Promise(() => { }); return { exists: true, metadata: {} }; } return { exists: id.endsWith('#0'), metadata: {} }; } }) }), batch: () => { const b = { w: [], set(r) { this.w.push(r.path); }, update() { }, async commit() { if (this.w.some(x => x.endsWith('#1'))) { const e = new Error('denied'); e.code = 'permission-denied'; throw e; } } }; return b; } };
    const ps2 = []; for (let i = 0; i < 20; i++) ps2.push({ id: 991000 + i, name: 'B6b_' + i, price: 1, qty: 10, loose: 0, barcodes: [] });
    products.push(...ps2); ps2.forEach(q => { stockMap[String(q.id)] = { qty: 10, loose: 0 }; });
    const ents2 = ps2.map(q => { q.qty = 9; return { p: q, dq: -1, dl: 0 }; });
    const op2 = { key: 'b6dbl:sale', kind: 'sale', inv: 'x', no: '1', retry: false };
    const ok2 = await saveProductsDelta(ents2, op2);
    out.b6NoDoubleRevert = ok2 === true && op2.already === true && ps2.every(q => q.qty === 10);
    products = products.filter(q => q.id < 991000);
    // ---- مجموعة فارغة بالسحابة: لا قراءات تحقق لكل سجل ----
    let docGets = 0;
    db = { collection: () => ({ limit: () => ({ get: async () => ({ empty: true }) }), doc: () => ({ get: async () => { docGets++; return { exists: false }; } }) }) };
    const plan2 = [{ c: { coll: 'pharmacy_purchases', label: 'وارد', key: 'purchases', ts: r => '' }, add: [{ id: 'a' }, { id: 'b' }], upd: [], keep: 0, total: 2 }];
    await bkDropCloudExisting(plan2); out.emptySkipsReads = docGets === 0 && plan2[0].add.length === 2;
    out.labelsArabic = BK_LOCAL_KEYS.every(k => /[\u0600-\u06FF]/.test(bkLbl(k)));
    // ---- حركات الاسترجاع: العدّ الحقيقي ----
    const mk2 = n => Array.from({ length: n }, (_, i) => ({ id: 'mv' + i, data: { key: 'k' + i } }));
    const mkDb = (batchFn, setFn) => ({ collection: () => ({ doc: id => ({ path: 'pharmacy_moves/' + id, set: d => setFn(id, d) }) }), batch: () => { const b = { w: [], set(r) { this.w.push(r.path); }, commit() { return batchFn(this.w); } }; return b; } });
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    db = mkDb(async () => { await sleep(100); }, async () => { }); let m1 = await bkRestoreMoves(mk2(10)); out.mvOk = m1.n === 10 && !m1.bad && !m1.queued;
    db = mkDb(async w => { const e = new Error('x'); e.code = 'permission-denied'; throw e; }, async (id) => { if (['mv3', 'mv7'].includes(id)) { const e = new Error('x'); e.code = 'permission-denied'; throw e; } });
    m1 = await bkRestoreMoves(mk2(10)); out.mvSingles = m1.n === 8 && m1.bad === 2 && !m1.stop;
    db = mkDb(async () => { const e = new Error('q'); e.code = 'resource-exhausted'; throw e; }, async () => { throw new Error('should not be called'); });
    m1 = await bkRestoreMoves(mk2(10)); out.mvQuota = m1.bad === 10 && m1.n === 0 && m1.stop === 'resource-exhausted';
    db = mkDb(() => new Promise((_, rej) => setTimeout(() => { const e = new Error('slowrej'); e.code = 'permission-denied'; rej(e); }, 7000)), async () => { });   // رفض بطيء بعد المهلة: يُحصى مرفوضاً لا ناجحاً
    m1 = await bkRestoreMoves(mk2(10)); out.mvSlowReject = m1.n === 10 && m1.bad === 0;
    // عدّ ناقص عند الحصة أثناء الكتابات المنفردة + عزل الدفعة البطيئة المرفوضة + رمز مجهول يوقف
    db = mkDb(async () => { const e = new Error('x'); e.code = 'permission-denied'; throw e; }, async id => { if (id === 'mv3') { const e = new Error('q'); e.code = 'resource-exhausted'; throw e; } });
    m1 = await bkRestoreMoves(mk2(10)); out.mvCountComplete = m1.n === 3 && m1.bad === 7 && m1.n + m1.bad + m1.queued === 10 && m1.stop === 'resource-exhausted';
    db = mkDb(() => new Promise((_, rej) => setTimeout(() => { const e = new Error('r'); e.code = 'permission-denied'; rej(e); }, 7000)), async id => { if (id === 'mv3') { const e = new Error('r'); e.code = 'permission-denied'; throw e; } });
    m1 = await bkRestoreMoves(mk2(10)); out.mvSlowIsolates = m1.n === 9 && m1.bad === 1 && !m1.queued;
    db = mkDb(async () => { const e = new Error('u'); e.code = 'unauthenticated'; throw e; }, async () => { throw new Error('no'); });
    m1 = await bkRestoreMoves(mk2(10)); out.mvUnknownStops = m1.bad === 10 && m1.stop === 'unauthenticated';
    db = mkDb(async () => { }, async () => { }); db.batch = () => { throw new Error('sync'); };
    m1 = await bkRestoreMoves(mk2(3)); out.mvSyncThrow = m1.n === 3 && m1.bad === 0;
    // حدّ الجهاز: يُرفع بعد تأكيد المستخدم
    localStorage.setItem('diwanUsage', JSON.stringify({ d: usageDayKey(), w: 2990, r: 0, p: '' })); _usMem = null; localStorage.removeItem('diwanBonus');
    window.Swal.fire = async o => { return { isConfirmed: true, isDenied: true }; }; db = mk(); cloudPub = [{ id: 1 }]; serverEmpty = false;
    try { await applyBackupData(file); } catch (e) { /* قد يفشل بعد الحوار بسبب المحاكاة */ }
    out.usageGranted = usageBonus('w') > 0; localStorage.removeItem('diwanBonus'); localStorage.removeItem('diwanUsage'); _usMem = null;
    // ---- الحدود: عدّ الخادم يغلب التقدير المحلي ----
    window.__bkCloud = { at: new Date().toISOString(), colls: {}, docs: {}, moves: [], truncated: [], cnt: { invoices: 500, purchases: 3, ledger: 1 } };
    const ba = billAll; billAll = new Array(300).fill({ id: 1 }); out.limitedServer = bkLimited().includes('الفواتير');
    window.__bkCloud.cnt.invoices = 300; out.notLimitedWhenEqual = !bkLimited().includes('الفواتير'); billAll = ba; window.__bkCloud = null;
    db = realDb; return out; });
  console.log(JSON.stringify(r)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

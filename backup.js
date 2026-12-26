// ============================================================================
// النسخة الاحتياطية الكاملة (v2): الأصناف + المخزون + الوارد + المذاخر + الفواتير + السجلات + الإعدادات
// ============================================================================
const BK_LS = 'diwanLastFullBackup';
const BK_REMIND_DAYS = 7;

function bkInvExtras() {   // إعدادات الفواتير المحلية (ترقيم، معلومات، توقيع، ختم)
    const o = {};
    ['meta', 'seq', 'sig', 'stamp'].forEach(k => { const v = lsGet(BILL_LS[k]); if (v !== null && v !== undefined) o[k] = v; });
    return o;
}
async function bkRefresh() { return withForceCloud(bkRefresh0, true); }
async function bkRefresh0() {   // نقرأ أحدث نسخة من السحابة قبل التصدير حتى لا يفوت شيء
    progTick(0, 3, 'قراءة الوارد من السحابة...');
    try { if (typeof puLoad === 'function') await puLoad(); } catch (e) { /* تجاهل */ }
    progTick(1, 3, 'قراءة الفواتير من السحابة...');
    try { if (typeof loadInvoices === 'function') await loadInvoices(); } catch (e) { /* تجاهل */ }
    progTick(2, 3, 'قراءة السجلات من السحابة...');
    try { if (typeof lgLoad === 'function') await lgLoad(); } catch (e) { /* تجاهل */ }
    progTick(3, 3, 'قراءة المصروفات والمتابعات والمستخدمين...');
    try { await bkCloudExtras(); } catch (e) { /* تجاهل */ }
}
// ---- النسخة v3: ما كان خارج النسخة (محلي + مستندات سحابية) ----
const BK_LOCAL_KEYS = ['diwanStockSnaps', 'diwanExpenses', 'diwanExpCats', 'diwanFollowups', 'diwanFuDays', 'diwanCountLists', 'diwanMissed', 'diwanMissedAlias', 'diwanNeedState', 'diwanNeedOrders', 'diwanNeedNo', 'diwanTaxCustom', 'diwanTaxRv', 'diwanQuick', 'diwanPoSmart', 'diwanLabelCfg', 'diwanLblSeq', 'diwanPuWindow', 'diwanIssuing', 'diwanIssuingQ', 'diwanNdwManual', 'diwanNdOpen', 'diwanNdZero', 'diwanNdwSet', 'diwanNdwSup', 'diwanNdwPer', 'diwanCapPct', 'diwanOverDays', 'diwanNdCounted', 'diwanMissedTrials', 'diwanLinkAuto', 'diwanRetDays', 'diwanDeadDays', 'diwanTrashDays', 'diwanSubRej', 'diwanSumView', 'diwanLgOpts', 'diwanDocData', 'diwanYrCalc', 'diwanYrAdj', 'diwanMkCfg', 'diwan_qi_names', 'diwanDocShareTpl', 'diwanSgOn', 'diwanSgAlert', 'diwanSgOwn', 'diwanSgLog', 'diwanPreview', 'diwanBillDirect', 'diwanP2Calc', 'diwanP2AutoCam', 'diwanStockSort'];
const BK_REC_KEYS = { diwanExpenses: 'upd', diwanFollowups: 'upd', diwanCountLists: 'upd', diwanMissed: 'upd' };   // قوائم سجلات تُدمج بالمعرّف والأحدث
function bkHash(str) { let h = 2166136261; for (let i = 0; i < str.length; i++) { h ^= str.charCodeAt(i); h = Math.imul(h, 16777619); } return (h >>> 0).toString(16) + ':' + str.length; }
function bkLocalExtras() {   // نصوص خام كما هي في التخزين المحلي
    const o = {}; BK_LOCAL_KEYS.forEach(k => { try { const v = lsGet(k); if (v !== null && v !== undefined && v !== '') o[k] = v; } catch (e) { /* تجاهل */ } });
    try { if (typeof scExport === 'function') o.scan = JSON.stringify(scExport()); } catch (e) { /* تجاهل */ }
    return o;
}
const BK_LBL = { diwanStockSnaps: 'لقطات المخزن', diwanExpenses: 'المصروفات', diwanFollowups: 'المتابعات', diwanCountLists: 'قوائم الجرد', diwanMissed: 'الطلبات غير المتوفرة', diwanExpCats: 'فئات المصروفات', diwanFuDays: 'أيام المتابعة', diwanMissedAlias: 'مرادفات الطلبات غير المتوفرة', diwanNeedState: 'حالة الاحتياجات', diwanNeedOrders: 'طلبيات الاحتياجات', diwanNeedNo: 'ترقيم الاحتياجات', diwanTaxCustom: 'تصنيفات الضريبة المخصصة', diwanTaxRv: 'مراجعة الضريبة', diwanQuick: 'الأزرار السريعة', diwanPoSmart: 'إعدادات الطلبية الذكية', diwanLabelCfg: 'إعدادات الملصقات', diwanLblSeq: 'ترقيم الملصقات', diwanPuWindow: 'نافذة الوارد', diwanIssuing: 'سجل الإصدار', diwanIssuingQ: 'طابور الإصدار', scan: 'بيانات المسح', pharmacy_expenses: 'المصروفات', pharmacy_followups: 'المتابعات', pharmacy_missed: 'الطلبات غير المتوفرة', pharmacy_counts: 'قوائم الجرد', pharmacy_search_misses: 'سجل البحث الفاشل', doctor_pages: 'صفحات الأطباء', pharmacy_moves: 'حركات المخزون', pharmacy_users: 'المستخدمون' };
Object.assign(BK_LBL, { diwanYrCalc: 'إعدادات حساب السنة', diwanYrAdj: 'تسويات المصروفات', diwanMkCfg: 'إعدادات هامش الربح', diwan_qi_names: 'أسماء الجرد السريع', diwanDocShareTpl: 'نص مشاركة صفحة الطبيب', diwanSgOn: 'منع البيع فوق المتوفر', diwanSgAlert: 'حدّ تنبيه المخزون عند البيع', diwanSgOwn: 'تجاوز المدير لمنع البيع', diwanSgLog: 'سجل منع البيع', diwanPreview: 'إعدادات المعاينة', diwanBillDirect: 'الطباعة المباشرة للفاتورة', diwanP2Calc: 'حاسبة شاشة البيع', diwanP2AutoCam: 'الكاميرا التلقائية في شاشة البيع', diwanStockSort: 'ترتيب المخزن' });
const bkLbl = k => BK_LBL[k] || String(k).replace('pharmacy_', '').replace('diwan', '');
const BK_CLOUD_COLLS = ['pharmacy_users', 'pharmacy_expenses', 'pharmacy_followups', 'pharmacy_missed', 'pharmacy_counts', 'pharmacy_search_misses', 'doctor_pages'];
const BK_CLOUD_DOCS = ['pharmacy/doctor', 'pharmacy/taxreview'];
async function bkCloudExtras() {   // قراءة من السحابة عند التصدير اليدوي (وبعد المحاولة تبقى الذاكرة لما بعدها)
    if (!cloudReady() || !navigator.onLine || !(typeof userRole !== 'undefined' && userRole === 'owner')) return;
    const out = { at: '', colls: {}, docs: {}, moves: [], truncated: [], cnt: {} };
    for (const c of BK_CLOUD_COLLS) { try { const sn = await db.collection(c).limit(3000).get(); out.colls[c] = sn.docs.map(d => ({ id: d.id, data: JSON.parse(JSON.stringify(d.data() || {})) })); if (sn.size >= 3000) out.truncated.push(c); } catch (e) { /* مجموعة غير متاحة */ } }
    for (const p of BK_CLOUD_DOCS) { try { const [c, id] = p.split('/'); const d = await db.collection(c).doc(id).get(); if (d.exists) out.docs[p] = JSON.parse(JSON.stringify(d.data() || {})); } catch (e) { /* تجاهل */ } }
    try { const sn = await db.collection('pharmacy_moves').orderBy('ts', 'desc').limit(3000).get(); out.moves = sn.docs.map(d => ({ id: d.id, data: JSON.parse(JSON.stringify(d.data() || {})) })); if (sn.size >= 3000) out.truncated.push('pharmacy_moves'); } catch (e) { /* تجاهل */ }
    try {   // عدّ الخادم عبر واجهة REST (مكتبة compat لا تدعم count): قراءة واحدة تقريباً لكل ألف مستند
        const tok = await firebase.auth().currentUser.getIdToken(), pid = firebase.app().options.projectId;
        for (const [k, c] of [['invoices', 'pharmacy_invoices'], ['purchases', 'pharmacy_purchases'], ['ledger', 'pharmacy_ledger']]) {
            try {
                const ctl = new AbortController(), tm = setTimeout(() => ctl.abort(), 6000);
                const rs = await fetch('https://firestore.googleapis.com/v1/projects/' + pid + '/databases/(default)/documents:runAggregationQuery', { method: 'POST', signal: ctl.signal, headers: { 'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json' }, body: JSON.stringify({ structuredAggregationQuery: { structuredQuery: { from: [{ collectionId: c }] }, aggregations: [{ alias: 'n', count: {} }] } }) });
                clearTimeout(tm); const j = await rs.json(); const v = j && j[0] && j[0].result && j[0].result.aggregateFields && j[0].result.aggregateFields.n; if (v && v.integerValue !== undefined) out.cnt[k] = Number(v.integerValue);
            } catch (e) { /* نقدّر محلياً */ }
        }
    } catch (e) { /* العدّ غير متاح: نقدّر محلياً */ }
    out.at = new Date().toISOString();   // يُختم بعد انتهاء كل القراءات (نافذة الحداثة تُقاس من هنا)
    window.__bkCloud = out;
}
function bkLimited() {   // دقيق إن توفّر عدّ الخادم (يُقرأ مع النسخة)، وإلا نقدّر بحدّ التحميل
    const cnt = (window.__bkCloud && window.__bkCloud.cnt) || {};
    return [['invoices', 300, 'الفواتير', typeof billAll !== 'undefined' ? billAll : []], ['purchases', 1000, 'الوارد', typeof puAll !== 'undefined' ? puAll : []], ['ledger', 3000, 'السجل المالي', typeof lgAll !== 'undefined' ? lgAll : []]]
        .filter(x => cnt[x[0]] !== undefined ? cnt[x[0]] > x[3].length : x[3].length >= x[1]).map(x => x[2]);
}
function buildFullBackup() {
    const base = buildBackupObject();
    return Object.assign(base, {
        version: 2, full: true, schema: 3,
        scope: (typeof userRole !== 'undefined' && userRole === 'owner') ? 'full' : 'partial',   // غير المدير ينسخ ما يراه فقط: لا يصلح لاسترجاع المخزون
        role: typeof userRole !== 'undefined' ? userRole : '',
        chk: bkHash(JSON.stringify(products)),
        extras: bkLocalExtras(),
        cloudExtras: window.__bkCloud || null,
        purchases: typeof puAll !== 'undefined' ? puAll : [],
        suppliers: typeof puSuppliers !== 'undefined' ? puSuppliers : [],
        invoices: typeof billAll !== 'undefined' ? billAll : [],
        ledger: typeof lgAll !== 'undefined' ? lgAll : [],
        trash: lsJson(LS_TRASH, []),
        invoiceSettings: bkInvExtras(),
        doseRules: (function () { try { return JSON.parse(lsGet('diwanDoseRules') || 'null'); } catch (e) { return null; } })(),
        limited: bkLimited(),   // مجموعات اقتُطع تحميلها: قد تكون الأقدم خارج النسخة
        counts: { products: products.length, purchases: (typeof puAll !== 'undefined' ? puAll : []).length, suppliers: (typeof puSuppliers !== 'undefined' ? puSuppliers : []).length, invoices: (typeof billAll !== 'undefined' ? billAll : []).length, ledger: (typeof lgAll !== 'undefined' ? lgAll : []).length }
    });
}
function bkCountsLine(c) {
    return `${c.products || 0} صنف • ${c.purchases || 0} وارد • ${c.suppliers || 0} مذخر • ${c.invoices || 0} فاتورة • ${c.ledger || 0} سجل`;
}
async function exportFullBackup() {
    const h = Prog.start('تجهيز النسخة الكاملة', { text: 'بدء...' });
    try {
        if (cloudReady() && navigator.onLine) { h.span(0, 60); await bkRefresh(); }
        h.set(65, 'جمع البيانات...'); h.span(65, 100);
        const data = buildFullBackup();
        h.set(80, 'تحويل الملف...');
        await downloadFile(`diwan-full-backup-${todayStamp()}.json`, JSON.stringify(data), 'application/json');
        lsPut(BK_LS, Date.now());
        bkRenderReminder();
        h.ok('النسخة جاهزة — ' + bkCountsLine(data.counts) + (data.limited && data.limited.length ? ' — تنبيه: بلغ حدّ التحميل في ' + data.limited.join('، ') + '، فقد لا تشمل النسخة السجلات الأقدم' : ''));
    } catch (e) { h.fail('تعذر إنشاء النسخة', e.message || String(e)); }
}

// ---------- الدمج الآمن: لا نستبدل سجلاً أحدث ----------
const BK_COLS = [
    { key: 'purchases', label: 'وارد', coll: 'pharmacy_purchases', ts: r => String(r.editedAt || r.cancelledAt || r.createdTs || '') },
    { key: 'suppliers', label: 'مذخر', coll: 'pharmacy_suppliers', ts: () => '' },
    { key: 'invoices', label: 'فاتورة', coll: 'pharmacy_invoices', ts: r => String(r.editedAt || r.cancelledAt || r.issuedTs || '') },
    { key: 'ledger', label: 'سجل', coll: 'pharmacy_ledger', ts: r => String(r.upd || '') }
];
function bkCurrent(key) {
    return key === 'purchases' ? puAll : key === 'suppliers' ? puSuppliers : key === 'invoices' ? billAll : lgAll;
}
function bkPlan(data) {   // لكل مجموعة: ما سيُضاف وما سيُحدَّث وما يبقى لأنه أحدث
    return BK_COLS.map(c => {
        const arr = Array.isArray(data[c.key]) ? data[c.key].filter(x => x && x.id) : [];
        const cur = new Map((bkCurrent(c.key) || []).map(x => [x.id, x]));
        const add = [], upd = []; let keep = 0;
        arr.forEach(x => {
            const e = cur.get(x.id);
            if (!e) add.push(x);
            else if (c.ts(x) > c.ts(e)) upd.push(x);
            else keep++;
        });
        return { c, total: arr.length, add, upd, keep };
    });
}
async function bkDropCloudExisting(plan) {   // سجل غير موجود محلياً قد يكون في السحابة (التحميل المحلي محدود): لا نكتب فوق نسخة السحابة. القراءة من الخادم، وعند فشلها يُترك السجل (لا نخاطر بالكتابة فوقه)
    window.__bkUnverified = 0;
    if (!cloudReady() || !navigator.onLine) return 0;
    const all = plan.reduce((s, p) => s + p.add.length + p.upd.length, 0); let done = 0, skipped = 0;
    for (const p of plan) {
        if (!p.add.length && !p.upd.length) continue;
        let empty = false; try { const t = await db.collection(p.c.coll).limit(1).get({ source: 'server' }); empty = t.empty; } catch (e) { /* نتابع بالتحقق لكل سجل */ }
        if (empty) continue;   // مجموعة فارغة في السحابة: لا حاجة لقراءة كل سجل (توفير حصة)
        for (const kind of ['add', 'upd']) {
            const keep = [];
            for (let i = 0; i < p[kind].length; i += 20) {
                const part = p[kind].slice(i, i + 20);
                const res = await Promise.all(part.map(x => db.collection(p.c.coll).doc(String(x.id)).get({ source: 'server' }).then(d => d, () => null)));
                part.forEach((x, k) => {
                    const d = res[k];
                    if (d === null) { skipped++; window.__bkUnverified++; return; }   // تعذر التحقق: يُترك
                    if (d.exists) {
                        if (kind === 'add') { skipped++; return; }   // موجود بالسحابة ولم يصل محلياً: السحابة هي المرجع
                        if (p.c.ts(d.data() || {}) >= p.c.ts(x)) { skipped++; return; }   // نسخة السحابة أحدث أو مساوية
                    }
                    keep.push(x);
                });
                done += part.length; try { progTick(done, all, 'التحقق من السحابة: ' + fmtNum(done) + ' من ' + fmtNum(all)); } catch (e) { /* تجاهل */ }
            }
            p[kind] = keep;
        }
    }
    return skipped;
}
async function bkApplyPlan(plan) {
    try { window.__bkSkippedCloud = await bkDropCloudExisting(plan); } catch (e) { window.__bkSkippedCloud = 0; }
    const totalItems = plan.reduce((s, p) => s + p.add.length + p.upd.length, 0); let doneItems = 0;
    for (const p of plan) {
        const items = p.add.concat(p.upd); if (!items.length) continue;
        const map = new Map((bkCurrent(p.c.key) || []).map(x => [x.id, x]));
        items.forEach(x => map.set(x.id, x));
        const merged = [...map.values()];
        if (p.c.key === 'purchases') { puAll = merged.sort((a, b) => String(b.date).localeCompare(String(a.date)) || String(b.createdTs).localeCompare(String(a.createdTs))); lsSet(PU_LS.list, JSON.stringify(puAll)); }
        else if (p.c.key === 'suppliers') { puSuppliers = merged; lsSet(PU_LS.sup, JSON.stringify(puSuppliers)); }
        else if (p.c.key === 'invoices') { billAll = merged.sort((a, b) => String(b.issuedTs || b.issuedAt).localeCompare(String(a.issuedTs || a.issuedAt))); lsSet(BILL_LS.list, JSON.stringify(billAll.slice(0, 300))); try { invDbSave(); } catch (e) { /* تجاهل */ } }
        else { lgAll = merged; lsSet(LG_LS.list, JSON.stringify(lgAll)); }
        if (cloudReady()) {
            for (let i = 0; i < items.length; i += 20) {
                await Promise.all(items.slice(i, i + 20).map(x => fsSet(db.collection(p.c.coll).doc(String(x.id)), JSON.parse(JSON.stringify(x)))));
                doneItems += Math.min(20, items.length - i);
                progTick(doneItems, totalItems, 'رفع ' + p.c.label + ': ' + fmtNum(doneItems) + ' من ' + fmtNum(totalItems));
            }
        }
    }
}
function bkMergeRecs(cur, inc, tk, addMissing) {   // دمج قوائم سجلات: المفقود يُضاف، والأحدث (بحقل tk) يستبدل
    const m = new Map(cur.filter(x => x && x.id !== undefined).map(x => [x.id, x])); let n = 0;
    inc.forEach(x => { if (!x || x.id === undefined) return; const e = m.get(x.id); if (!e && addMissing === false) return; if (!e || String(x[tk] || x.ts || '') > String(e[tk] || e.ts || '')) { m.set(x.id, x); n++; } });
    return { list: [...m.values()], n };
}
async function bkRestoreMoves(mm) {   // يكتب الحركات المفقودة ويعدّ المؤكَّد والمعلَّق والمرفوض فعلاً (بلا نوافذ خطأ متكررة ولا تعليق)
    let n = 0, bad = 0, stop = ''; const slow = [];
    const RULE_CODES = ['permission-denied', 'invalid-argument', 'failed-precondition', 'out-of-range', ''];   // رفض خاص بمستند: نعزله. غير ذلك (حصة، اتصال، مصادقة) يوقف الحلقة
    const stopCode = c => c && RULE_CODES.indexOf(c) < 0;
    const tryW = async (mk, ms, part) => {   // mk: دالة تبني الكتابة وتشغّلها (الاستثناء المتزامن يصير رفضاً)
        const pend = Promise.resolve().then(mk).then(() => ({ ok: 1 }), e => ({ e })), r = await Promise.race([pend, new Promise(res => setTimeout(() => res({ slow: 1 }), ms))]);
        if (r.slow) slow.push({ pend, part });
        return r;
    };
    const single = x => tryW(() => db.collection('pharmacy_moves').doc(x.id).set(x.data), 4000, [x]);
    const singles = async (part, rest) => {   // rest: ما بعد هذه الشريحة (يُحسب مرفوضاً إن توقفنا)
        for (let k = 0; k < part.length; k++) {
            const r2 = await single(part[k]);
            if (r2.ok) n++;
            else if (!r2.slow) { bad++; const c2 = (r2.e && r2.e.code) || ''; if (stopCode(c2)) { stop = c2; bad += (part.length - k - 1) + rest; return; } }
            if (k % 20 === 19) { try { progTick(n + bad, mm.length, 'استرجاع حركات المخزون: ' + fmtNum(n + bad) + ' من ' + fmtNum(mm.length)); } catch (e) { /* تجاهل */ } }
        }
    };
    for (let i = 0; i < mm.length && !stop; i += 400) {
        const part = mm.slice(i, i + 400);
        const r = await tryW(() => { const b = db.batch(); part.forEach(x => b.set(db.collection('pharmacy_moves').doc(x.id), x.data)); return b.commit(); }, 6000, part);
        if (r.ok) n += part.length;
        else if (!r.slow) {
            const code = (r.e && r.e.code) || '';
            if (stopCode(code)) { stop = code; bad += mm.length - i; break; }   // لا فائدة من كتابات منفردة
            await singles(part, mm.length - i - part.length);   // رفض الدفعة (غالباً حركة واحدة مخالفة): نعزل كل حركة
        }
        try { progTick(Math.min(i + 400, mm.length), mm.length, 'استرجاع حركات المخزون: ' + fmtNum(Math.min(i + 400, mm.length)) + ' من ' + fmtNum(mm.length)); } catch (e) { /* تجاهل */ }
    }
    let res = null; const first = slow.slice(); if (first.length) { try { res = await Promise.race([Promise.all(first.map(x => x.pend)), new Promise(r => setTimeout(() => r(null), 15000))]); } catch (e) { res = null; } }
    let queued = 0;
    for (let k = 0; k < first.length; k++) {
        const x = first[k], v = res && res[k];
        if (!v) queued += x.part.length;   // لم يصل رد بعد 15 ثانية: تبقى في الطابور
        else if (v.ok) n += x.part.length;
        else if (stopCode((v.e && v.e.code) || '')) { bad += x.part.length; if (!stop) stop = v.e.code; }
        else if (x.part.length > 1) { await singles(x.part, 0); }   // دفعة بطيئة رُفضت بالقواعد: نعزل المخالفة ونحفظ الصالح
        else bad += 1;
    }
    // الكتابات المنفردة التي تأخرت أثناء العزل
    const late = slow.slice(first.length); if (late.length) { let r2 = null; try { r2 = await Promise.race([Promise.all(late.map(x => x.pend)), new Promise(r => setTimeout(() => r(null), 10000))]); } catch (e) { r2 = null; } late.forEach((x, k) => { const v = r2 && r2[k]; if (!v) queued += 1; else if (v.ok) n++; else bad++; }); }
    return { n, queued, bad, stop };
}
async function bkApplyV3(data, addMissing, consented) {   // يرجع نصاً ملخصاً (addMissing=false: لا نضيف سجلات غير موجودة حالياً، نحدّث الموجود فقط)
    const rep = [];
    const ex = data.extras || {};
    BK_LOCAL_KEYS.forEach(k => {
        if (ex[k] === undefined) return;
        if (k === 'diwanIssuing' || k === 'diwanIssuingQ') return;   // سجلات الإصدار المعلّقة تُحفظ للمرجع فقط ولا تُستعاد (قد تضاعف خصماً أُرسل فعلاً)
        try {
            const cur = lsGet(k);
            if (BK_REC_KEYS[k]) {
                const inc = JSON.parse(ex[k]) || []; let c = []; try { c = JSON.parse(cur || '[]') || []; } catch (e) { c = []; }
                const r = bkMergeRecs(Array.isArray(c) ? c : [], Array.isArray(inc) ? inc : [], BK_REC_KEYS[k], addMissing); if (r.n) { lsSet(k, JSON.stringify(r.list)); rep.push(bkLbl(k) + ': +' + r.n); }
            } else if (cur === null || cur === undefined || cur === '') { lsSet(k, ex[k]); rep.push(bkLbl(k)); }   // إعدادات وحالات: لا نستبدل الموجود
        } catch (e) { /* تجاهل */ }
    });
    try { if (ex.scan && typeof scImport === 'function') { const cur = localStorage.getItem('diwanScan'); if (!cur) scImport(JSON.parse(ex.scan)); } } catch (e) { /* تجاهل */ }
    const ce = data.cloudExtras;
    if (ce && addMissing !== false && cloudReady() && navigator.onLine && typeof userRole !== 'undefined' && userRole === 'owner') {
        // مستندات سحابية مفقودة: نحسبها أولاً ثم نسأل (قد تشمل ما حُذف عمداً). المستخدمون لا يُستعادون تلقائياً أبداً (صلاحيات)، وحركات المخزون تُضاف بصمت (تمنع تكرار الخصم)
        const strip = d => { const o = Object.assign({}, d); delete o._su; delete o._u; return o; };   // الأختام تُعاد من fsSet بقيم صحيحة
        window.__bkMissFail = [];
        const missing = async (coll, list) => {   // نسأل عن معرّفات الملف فقط (قراءات بقدر الموجود لا بقدر حجم المجموعة)
            if (!Array.isArray(list) || !list.length) return [];
            const ids = list.filter(x => x && x.id && !String(x.id).includes('/')).map(x => String(x.id)), have = new Set();
            try {
                const FP = firebase.firestore.FieldPath.documentId(), groups = [];
                for (let i = 0; i < ids.length; i += 10) groups.push(ids.slice(i, i + 10));
                for (let i = 0; i < groups.length; i += 4) {
                    await Promise.all(groups.slice(i, i + 4).map(g => db.collection(coll).where(FP, 'in', g).get({ source: 'server' }).then(sn => sn.forEach(d => have.add(d.id)))));
                    try { progTick(Math.min((i + 4) * 10, ids.length), ids.length, 'فحص ' + bkLbl(coll) + ': ' + fmtNum(Math.min((i + 4) * 10, ids.length)) + ' من ' + fmtNum(ids.length)); } catch (e) { /* تجاهل */ }
                }
            } catch (e) { window.__bkMissFail.push(bkLbl(coll)); return []; }   // تعذر التحقق: لا نضيف شيئاً، ونُبلغ المستخدم
            return list.filter(x => x && x.id && !String(x.id).includes('/') && !have.has(String(x.id)));
        };
        const plan = {}; let total = 0;
        for (const c of Object.keys(ce.colls || {})) { if (c === 'pharmacy_users' || c === 'doctor_pages') continue; try { const m = await missing(c, ce.colls[c]); if (m.length) { plan[c] = m; total += m.length; } } catch (e) { /* تجاهل */ } }
        let go = false;
        if (total && consented) go = true;   // سبق للمستخدم الموافقة على إضافة المفقود في الحوار الأول
        else if (total) {
            const lines = Object.keys(plan).map(c => bkLbl(c) + ': ' + plan[c].length).join('، ');
            try { const r = await Swal.fire({ icon: 'question', title: 'مستندات سحابية مفقودة', html: '<div style="text-align:right;line-height:1.9;font-size:0.92rem;">' + escapeHtml(lines) + '<br><span style="color:#64748b;">قد تتضمن عناصر حُذفت عمداً بعد تاريخ النسخة. هل تُضاف؟</span></div>', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'إضافتها', cancelButtonText: 'تخطّي' }); go = !!r.isConfirmed; } catch (e) { go = false; }
        }
        if (go) {
            for (const c of Object.keys(plan)) {
                const items = plan[c]; let n = 0;
                for (let i = 0; i < items.length; i += 20) { try { await Promise.all(items.slice(i, i + 20).map(x => fsSet(db.collection(c).doc(x.id), strip(x.data)))); n += Math.min(20, items.length - i); } catch (e) { break; } }
                if (n) rep.push(bkLbl(c) + ' (السحابة): +' + n);
            }
        }
        try {   // الحركات: المفقود فقط، بصمت
            const mm = await missing('pharmacy_moves', ce.moves || []);
            if (mm.length) {
                const r = await bkRestoreMoves(mm);
                if (r.n) rep.push('حركات مخزون: +' + r.n);
                if (r.queued) rep.push('حركات مخزون ما زالت في الطابور (العدد: ' + fmtNum(r.queued) + ') وستُرسل عند توفر الاتصال أو الحصة، بشرط بقاء التطبيق مفتوحاً');
                if (r.bad) rep.push('تعذّر استرجاع حركات مخزون (العدد: ' + fmtNum(r.bad) + ')' + (r.stop ? ' (' + (r.stop === 'resource-exhausted' ? 'انتهت الحصة اليومية للخطة المجانية' : 'تعذّر الاتصال بالخادم') + ')' : ' (رُفضت من القواعد)'));
            }
        } catch (e) { /* تجاهل */ }
        if (window.__bkMissFail && window.__bkMissFail.length) rep.push('تعذّر فحص السحابة لـ: ' + window.__bkMissFail.join('، ') + ' فلم تُضف');
        if ((ce.colls || {}).pharmacy_users && ce.colls.pharmacy_users.length) rep.push('المستخدمون محفوظون في الملف ولا يُستعادون تلقائياً');
        if ((ce.colls || {}).doctor_pages && ce.colls.doctor_pages.length) rep.push('صفحات الأطباء محفوظة في الملف ولا تُستعاد تلقائياً (لئلا تعود صفحة حذفتها عمداً بنفس الرابط والأسعار)');
        for (const p of Object.keys(ce.docs || {})) { try { const [c, id] = p.split('/'); const d = await db.collection(c).doc(id).get(); if (!d.exists) { await db.collection(c).doc(id).set(ce.docs[p]); rep.push(p); } } catch (e) { /* تجاهل */ } }
    }
    try { lsSet('diwanNeedsPush', '1'); } catch (e) { /* تجاهل */ }   // تُقارَن السجلات المحلية وتُرفع للسحابة تلقائياً
    return rep.join('، ');
}
function bkApplyExtras(data) {
    try {   // قواعد الجرعات: دمج بالأحدث لكل مادة (لا نتجاهل النسخة إن كان المحلي غير فارغ)
        if (data.doseRules && data.doseRules.items) {
            let cur = null; try { cur = JSON.parse(lsGet('diwanDoseRules') || 'null'); } catch (e) { cur = null; }
            if (!cur || !cur.items) cur = { v: 1, items: {} };
            let n = 0; Object.keys(data.doseRules.items).forEach(pid => { const inc = data.doseRules.items[pid], e = cur.items[pid]; if (!e || String(inc.upd || '') > String(e.upd || '')) { cur.items[pid] = inc; n++; } });
            if (n) { cur.upd = new Date().toISOString(); lsSet('diwanDoseRules', JSON.stringify(cur)); if (typeof dcReload === 'function') dcReload(); }
        }
    } catch (e) { /* تجاهل */ }
    const s = data.invoiceSettings; if (!s || typeof s !== 'object') return;
    if (s.seq !== undefined) { const a = parseInt(lsGet(BILL_LS.seq)) || 0, b = parseInt(s.seq) || 0; if (b > a) lsSet(BILL_LS.seq, String(s.seq)); }
    ['meta', 'sig', 'stamp'].forEach(k => { if (s[k] && !lsGet(BILL_LS[k])) lsSet(BILL_LS[k], s[k]); });
}
// تُستدعى من applyBackupData بعد استرجاع الأصناف (للنسخ الكاملة فقط)
async function bkRestoreRest(data) {
    if (!data || data.version < 2) return '';
    const plan = bkPlan(data);
    // السجلات الموجودة في الملف وغير الموجودة حالياً قد تكون محذوفة عمداً بعد تاريخ النسخة: نسأل مرة واحدة (التحديث لما هو موجود فقط لا يحتاج سؤالاً)
    const lines = plan.filter(p => p.add.length).map(p => p.c.label + ': ' + p.add.length);
    const ex = data.extras || {};
    Object.keys(BK_REC_KEYS).forEach(k => {
        if (ex[k] === undefined) return;
        try { const inc = JSON.parse(ex[k]) || [], cur = new Set((JSON.parse(lsGet(k) || '[]') || []).map(x => x && x.id)); const n = inc.filter(x => x && x.id !== undefined && !cur.has(x.id)).length; if (n) lines.push(bkLbl(k) + ': ' + n); } catch (e) { /* تجاهل */ }
    });
    let addMissing = true;
    if (lines.length) {
        try { const r = await Swal.fire({ icon: 'question', title: 'سجلات غير موجودة حالياً', html: '<div style="text-align:right;line-height:1.9;font-size:0.92rem;">' + escapeHtml(lines.join('، ')) + '<br><span style="color:#64748b;">قد تتضمن عناصر حُذفت عمداً بعد تاريخ النسخة، وتشمل أيضاً مستندات السحابة المفقودة. «تخطّي» يحدّث الموجود فقط ولا يُضيف شيئاً.</span></div>', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'إضافتها', cancelButtonText: 'تخطّي' }); addMissing = !!r.isConfirmed; } catch (e) { addMissing = false; }
    }
    if (!addMissing) plan.forEach(p => { p.add = []; });
    await bkApplyPlan(plan);
    bkApplyExtras(data);
    let v3 = ''; try { v3 = await bkApplyV3(data, addMissing, addMissing && lines.length > 0); } catch (e) { /* تجاهل */ }
    const tr = (data.cloudExtras && data.cloudExtras.truncated) || [];
    const lim = data.limited || [];
    const sk = window.__bkSkippedCloud || 0;
    return (v3 ? 'إضافات النسخة: ' + v3 + '\n' : '') + (tr.length ? 'تنبيه: بلغت قراءة ' + tr.map(x => bkLbl(x)).join('، ') + ' حدّها عند التصدير فقد لا تكون كاملة.\n' : '') + (sk ? 'تُرك ' + sk + ' سجلاً لأن نسخة السحابة موجودة أو أحدث أو تعذر التحقق منها' + (window.__bkUnverified ? ' (تعذر التحقق من ' + window.__bkUnverified + ')' : '') + '.\n' : '') + (lim.length ? 'تنبيه: بلغ حدّ التحميل في ' + lim.join('، ') + ' عند التصدير، فقد لا تحتوي النسخة السجلات الأقدم.\n' : '') + plan.filter(p => p.total).map(p => `${p.c.label}: +${p.add.length} جديد، ${p.upd.length} محدَّث، ${p.keep} بقي كما هو`).join('\n');
}
function bkPreviewHtml(data) {
    if (!data || data.version < 2) return '';
    const rows = bkPlan(data).filter(p => p.total).map(p => `${p.c.label}: <b>${p.add.length}</b> جديد، <b>${p.upd.length}</b> أحدث من الحالي، ${p.keep} موجود/أحدث (يُترك)`).join('<br>');
    return `<hr style="margin:8px 0;border:none;border-top:1px solid #e2e8f0;"><b>باقي السجلات:</b><br>${rows}<br><span style="color:#64748b;">لا يُستبدل أي سجل أحدث من نسخته في الملف، ولا يُحذف شيء.</span>`;
}

// ---------- تذكير الصفحة الرئيسية ----------
function bkLast() {
    const t = Number(lsJson(BK_LS, 0)) || 0;
    return t;
}
function bkRenderReminder() {
    const el = document.getElementById('bkReminder'); if (!el) return;
    if (!(typeof IS_ADMIN_PAGE !== 'undefined' && IS_ADMIN_PAGE)) { el.innerHTML = ''; return; }
    const last = bkLast(), days = last ? Math.floor((Date.now() - last) / 864e5) : null;
    if (last && days < BK_REMIND_DAYS) { el.innerHTML = `<div class="bk-rem ok">💾 آخر نسخة كاملة: ${escapeHtml(fmtDate(last))}</div>`; return; }
    const txt = last ? `مضى ${days} يوماً على آخر نسخة كاملة (${escapeHtml(fmtDate(last))})` : 'لم تُحمَّل نسخة كاملة بعد';
    el.innerHTML = `<div class="bk-rem warn"><span>⚠️ ${txt}</span><button type="button" onclick="exportFullBackup()">تحميل الآن</button></div>`;
}
document.addEventListener('DOMContentLoaded', () => { bkRenderReminder(); setInterval(bkRenderReminder, 600000); });

// ---------- استيراد السجل التاريخي (وارد/مردود/تسديد/...) من الإكسل: لا يمس المخزن أبداً ----------
async function applyHistoryImport(data) {
    const plan = bkPlan(data).filter(p => p.total);
    // السجلات المستوردة سابقاً لا تُستبدل؛ يُكمَّل فقط رقم «ت» الشهري الناقص عندها، وأما حركات السجل فتبقى كما هي
    plan.forEach(pl => {
        if (pl.c.key === 'purchases') {
            const cur = new Map((puAll || []).map(x => [x.id, x]));
            pl.upd = []; pl.fill = 0;
            (data.purchases || []).forEach(x => { const e = cur.get(x && x.id); if (e && x.seq && !e.seq) { pl.upd.push({ ...e, seq: x.seq }); pl.fill++; } });
            pl.keep = Math.max(pl.total - pl.add.length - pl.upd.length, 0);
        } else { pl.keep += pl.upd.length; pl.upd = []; }
    });
    const rows = plan.map(p => `${p.c.label}: <b>${p.add.length}</b> جديد${p.fill ? '، ' + p.fill + ' يُضاف لها رقم «ت»' : ''}، ${p.keep} موجود بحاله`).join('<br>');
    const nAdd = plan.reduce((s, p) => s + p.add.length + p.upd.length, 0);
    const ok = await Swal.fire({ title: 'استيراد السجل التاريخي؟', icon: 'question', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، استورد', cancelButtonText: 'إلغاء',
        html: `<div style="text-align:right;line-height:1.9;font-size:.92rem">${rows}<br><span style="color:#64748b">لا يتغير المخزن ولا كميات الأصناف ولا أسعارها. لا يُستبدل أي سجل موجود. تُنزَّل نسخة احتياطية كاملة قبل الاستيراد.</span></div>` });
    if (!ok.isConfirmed) return;
    if (!nAdd) { Swal.fire({ icon: 'info', title: 'لا جديد للاستيراد', text: 'كل هذه السجلات موجودة أصلاً ولا ينقصها رقم «ت».', confirmButtonColor: '#0f1c38' }); return; }
    const h = Prog.start('استيراد السجل التاريخي', { text: 'نسخة احتياطية قبل الاستيراد...' });
    try {
        h.span(0, 15); await downloadFile(`diwan-before-history-import-${timeStamp()}.json`, JSON.stringify(buildFullBackup()), 'application/json');
        h.set(15, 'رفع السجلات...'); h.span(15, 95);
        await bkApplyPlan(plan);
        h.set(96, 'تحديث السجل...');
        if (typeof lgLoad === 'function') { try { await lgLoad(); } catch (e) { /* تجاهل */ } }
        renderAll(); h.ok('تم استيراد ' + fmtNum(nAdd) + ' سجل');
        Swal.fire({ icon: 'success', title: 'تم استيراد السجل', text: plan.filter(p => p.add.length || p.upd.length).map(p => `${p.c.label}: +${p.add.length}` + (p.fill ? ` (ترقيم ${p.fill})` : '')).join('\n'), confirmButtonColor: '#0f1c38' });
    } catch (e) { h.fail('تعذر الاستيراد', e.message || String(e)); Swal.fire({ icon: 'error', title: 'تعذر الاستيراد', text: e.message || String(e), confirmButtonColor: '#0f1c38' }); }
}

// ---------- استبدال الوارد والمردود والبونص المستورد من الإكسل: لا يمس ما أدخلته بالتطبيق ولا المخزن ----------
const bkIsImpPu = r => !!r && (r.imp === true || /^pimp-/.test(String(r.id)));
const bkIsImpRet = e => !!e && e.kind === 'ret' && (e.imp === true || /^limp-/.test(String(e.id))) && e.mode !== 'unrec';
const bkIsImpBonus = e => !!e && e.kind === 'bimp' && e.imp === true && !e.linkRid;
async function applyHistoryReplace(data) {
    const keyOf = r => puKey(r.supplier) + '|' + String(r.no).trim();
    const lkOf = e => { const p = String(e.listKey || '').split('|'); return p.length > 1 ? puKey(p[0]) + '|' + p.slice(1).join('|').trim() : ''; };
    const delPu = puAll.filter(bkIsImpPu), keepPu = puAll.filter(r => !bkIsImpPu(r));
    const delLg = lgAll.filter(e => bkIsImpRet(e) || bkIsImpBonus(e));
    const keepKeys = new Set(keepPu.map(keyOf));
    const incomingPu = (data.purchases || []).filter(r => r && r.id);
    const newPu = incomingPu.filter(r => !keepKeys.has(keyOf(r)));
    const skipKeys = new Set(incomingPu.filter(r => keepKeys.has(keyOf(r))).map(keyOf));
    const newLg = (data.ledger || []).filter(e => e && e.id && !(lkOf(e) && skipKeys.has(lkOf(e))));
    const nRet = newLg.filter(e => e.kind === 'ret').length, nBon = newLg.filter(e => e.kind === 'bimp').length;
    const ok = await Swal.fire({ title: 'استبدال الوارد المستورد؟', icon: 'warning', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: 'نعم، استبدل', cancelButtonText: 'إلغاء',
        html: `<div style="text-align:right;line-height:1.9;font-size:.92rem"><b>يُحذف (المستورد سابقاً من الإكسل فقط):</b><br>• ${fmtNum(delPu.length)} قائمة وارد بموادها<br>• ${fmtNum(delLg.filter(bkIsImpRet).length)} مردود<br>• ${fmtNum(delLg.filter(bkIsImpBonus).length)} سطر بونص غير مربوط<br><b>يُضاف:</b><br>• ${fmtNum(newPu.length)} قائمة وارد<br>• ${fmtNum(nRet)} مردود<br>• ${fmtNum(nBon)} سطر بونص<br><span style="color:#166534">محمي ولا يُمس: ${fmtNum(keepPu.length)} قائمة أدخلتها بالتطبيق${skipKeys.size ? ' (' + fmtNum(skipKeys.size) + ' منها موجودة أيضاً بالملف فتُتخطى)' : ''}، مع مردوداتها وبونصها.</span><br><span style="color:#64748b">لا يتغير المخزن ولا الباركود. تُنزَّل نسخة احتياطية كاملة قبل التنفيذ.</span></div>` });
    if (!ok.isConfirmed) return;
    const h = Prog.start('استبدال الوارد المستورد', { text: 'نسخة احتياطية قبل التنفيذ...' });
    try {
        h.span(0, 10); await downloadFile(`diwan-before-replace-${timeStamp()}.json`, JSON.stringify(buildFullBackup()), 'application/json');
        h.set(10, 'حذف القديم...'); h.span(10, 45);
        if (cloudReady()) {
            const all = delPu.map(x => ['pharmacy_purchases', x.id]).concat(delLg.map(x => ['pharmacy_ledger', x.id])); let d = 0;
            for (let i = 0; i < all.length; i += 20) {
                await Promise.all(all.slice(i, i + 20).map(([c, id]) => fsWrite(db.collection(c).doc(String(id)).delete())));
                d += Math.min(20, all.length - i); progTick(d, all.length, 'حذف القديم: ' + fmtNum(d) + ' من ' + fmtNum(all.length));
            }
        }
        const dl = new Set(delLg.map(x => x.id));
        puAll = keepPu; lsSet(PU_LS.list, JSON.stringify(puAll));
        lgAll = lgAll.filter(e => !dl.has(e.id)); lsSet(LG_LS.list, JSON.stringify(lgAll));
        h.set(45, 'رفع الجديد...'); h.span(45, 96);
        await bkApplyPlan(bkPlan({ purchases: newPu, suppliers: data.suppliers || [], ledger: newLg }).filter(p => p.total));
        h.set(97, 'تحديث السجل...');
        if (typeof lgLoad === 'function') { try { await lgLoad(); } catch (e) { /* تجاهل */ } }
        renderAll(); h.ok('تم الاستبدال');
        Swal.fire({ icon: 'success', title: 'تم الاستبدال', text: `${fmtNum(newPu.length)} قائمة، ${fmtNum(nRet)} مردود، ${fmtNum(nBon)} بونص`, confirmButtonColor: '#0f1c38' });
    } catch (e) { h.fail('تعذر الاستبدال', e.message || String(e)); Swal.fire({ icon: 'error', title: 'تعذر الاستبدال', text: (e.message || String(e)) + ' — يمكنك إعادة المحاولة بأمان.', confirmButtonColor: '#0f1c38' }); }
}


// ---------- استيراد «آخر شراء» للمواد التي بلا وارد: من ملفات الإكسل القديمة، سجل فقط (لا يمس المخزن) ----------
const lbCo = s => String(s || '').toLowerCase().replace(/[^a-z0-9؀-ۿ]/g, '');
const lbPk = (n, c) => lbCo(n) + '|' + lbCo(c);
async function applyLastBuyImport(data) {
    const map = (data.map || []).filter(m => m && (m.pid != null || m.pn) && m.date);
    const have = new Set();
    (puAll || []).forEach(r => { if (!r.cancelled) (r.items || []).forEach(it => { if (it.pid != null) have.add(String(it.pid)); }); });
    const byKey = new Map(map.map(m => [m.pid != null ? String(m.pid) : lbPk(m.pn, m.pc), m]));
    const rows = []; let noInflow = 0;
    products.forEach(p => {
        if (have.has(String(p.id))) return; noInflow++;
        const m = byKey.get(String(p.id)) || byKey.get(lbPk(p.name, p.brand || p.company)); if (!m) return;
        rows.push({ p, pn: p.name, l: m, on: m.conf === 'H', dup: false });
    });
    const rk = r => r.l.conf === 'H' ? 0 : (r.l.conf === 'L' ? 1 : 2);
    rows.sort((a, b) => (rk(a) - rk(b)) || a.pn.localeCompare(b.pn));
    if (!rows.length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد للتعبئة', text: 'كل المواد لها وارد، أو لا يوجد لها شراء مدقَّق في ملفات الإكسل.', confirmButtonColor: '#0f1c38' }); return; }
    const E = escapeHtml;
    const full = p => { try { return typeof dispName === 'function' ? dispName(p) : p.name; } catch (e) { return p.name; } };
    const rowHtml = (r, i) => `<label class="lb-r"><input type="checkbox" class="lb-c" data-i="${i}" ${r.on ? 'checked' : ''} onchange="lbCount()"><div class="lb-b"><div class="lb-n" dir="ltr">${E(full(r.p))}</div>${r.p.activeIngredient ? `<div class="lb-a" dir="ltr">${E(r.p.activeIngredient)}</div>` : ''}<div class="lb-x" dir="ltr">← ${E(r.l.xn)}${r.l.xc ? ' | ' + E(r.l.xc) : ''}${r.l.conf === 'H' ? '' : (r.l.conf === 'Q' ? ' ؟' : ' ≈')}</div><div class="lb-d">${E(r.l.supplier)} · ${E(r.l.date)} · ${fmtNum(r.l.qty)} × ${fmtNum(r.l.cost)}</div></div></label>`;
    let ov = document.getElementById('lbOv');
    if (!ov) { ov = document.createElement('div'); ov.id = 'lbOv'; ov.className = 'cn-ov no-print'; ov.setAttribute('dir', 'rtl'); document.body.appendChild(ov); }
    ov.innerHTML = `<style>.lb-r{display:flex;gap:12px;align-items:flex-start;padding:12px 14px;border-bottom:2px solid #cbd5e1;cursor:pointer;background:#fff}.lb-r:nth-child(even){background:#f8fafc}.lb-b{flex:1;min-width:0;line-height:1.6;text-align:right}.lb-n{font-size:.9rem;font-weight:800;color:#0f1c38;text-align:right}.lb-a{font-size:.78rem;color:#475569;text-align:right}.lb-x{font-size:.8rem;color:#b45309;font-weight:700;text-align:right}.lb-d{font-size:.76rem;color:#64748b}.lb-r input.lb-c:not(#a):not(#b){-webkit-appearance:checkbox;appearance:auto;width:24px;height:24px;min-width:24px;margin:2px 0 0;border-radius:4px;background:#fff;border:revert;box-shadow:none;position:static;accent-color:#0f1c38;cursor:pointer}.lb-r input.lb-c:not(#a):not(#b)::after,.lb-r input.lb-c:not(#a):not(#b)::before{content:none;display:none}.lb-sum{padding:10px 14px;font-size:.84rem;line-height:1.8;background:#fff;border-bottom:1px solid #e2e8f0}.lb-sum span{color:#64748b;display:block}</style>
    <div class="cn-box"><div class="cn-head"><b>${pgIc('lb')}تعبئة آخر شراء</b></div>
    <div class="cn-body" style="padding:0"><div class="lb-sum">مواد بلا وارد: <b>${fmtNum(noInflow)}</b> · لها شراء: <b>${fmtNum(rows.length)}</b> (مؤكَّد ${fmtNum(rows.filter(r => r.on).length)} · محتمل ${fmtNum(rows.filter(r => r.l.conf === 'L').length)} · تخمين ${fmtNum(rows.filter(r => r.l.conf === 'Q').length)}) · بلا شراء في الملفات: ${fmtNum(noInflow - rows.length)}<span>≈ مطابقة محتملة، ؟ تخمين: حدّد المربع فقط إذا كانت المادة هي نفسها. يُسجَّل كل سطر في قائمته الأصلية وبتاريخها بلا تغيير في المخزن.</span></div><div id="lbList">${rows.map(rowHtml).join('')}</div></div>
    <div class="cn-foot"><button type="button" class="bill-tb-btn" id="lbCancel">إلغاء</button><button type="button" class="bill-tb-btn" id="lbOk" style="background:#0f1c38;color:#fff;flex:1"></button></div></div>`;
    const lbCount = () => { const n = ov.querySelectorAll('.lb-c:checked').length; ov.querySelector('#lbOk').textContent = 'استورد المحدد (' + fmtNum(n) + ')'; };
    window.lbCount = lbCount; lbCount();
    ov.style.display = 'flex'; document.documentElement.classList.add('lk'); document.body.classList.add('ov-open');
    window.lbClose = () => { ov.style.display = 'none'; document.documentElement.classList.remove('lk'); document.body.classList.remove('ov-open'); };
    const picked = await new Promise(res => {
        ov.querySelector('#lbOk').onclick = () => res([...ov.querySelectorAll('.lb-c:checked')].map(c => +c.dataset.i));
        ov.querySelector('#lbCancel').onclick = async () => {
            const c = await Swal.fire({ title: 'إلغاء التعبئة؟', text: 'لن يُسجَّل أي شيء.', icon: 'question', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، إلغاء', cancelButtonText: 'رجوع' });
            if (c.isConfirmed) res(null);
        };
        window.lbBack = () => ov.querySelector('#lbCancel').click();
    });
    window.lbClose();
    if (!picked || !picked.length) return;
    const sel = picked.map(i => rows[i]);
    const recs = new Map();
    sel.forEach(r => {
        const l = r.l, rid = 'pimp-lb-' + puKey(l.supplier).replace(/\s+/g, '') + '-' + String(l.no).replace(/\W/g, '') + '-' + l.date;
        let rec = recs.get(rid);
        if (!rec) {
            const ex = (puAll || []).find(x => x.id === rid);
            rec = ex ? { ...ex, items: [...(ex.items || [])] } : { id: rid, stmt: true, useEntry: false, supplier: l.supplier, no: String(l.no), date: l.date, items: [], returnAmt: 0, paid: 0, payments: [], notes: 'مستورد من ملفات الإكسل (سجل تاريخي، لم يُغيّر المخزن)', cancelled: false, createdTs: l.date + 'T00:00:00.000Z', imp: true };
            recs.set(rid, rec);
        }
        if (!rec.items.some(it => String(it.pid) === String(r.p.id)))
            rec.items.push({ pid: r.p.id, name: r.pn, qty: l.qty, bonus: l.bonus || 0, cost: l.cost, company: l.xc || '', expiry: l.expiry || '', batch: '', applied: false });
    });
    const sups = [...new Set([...recs.values()].map(r => r.supplier))].filter(s => !(puSuppliers || []).some(x => puKey(x.name) === puKey(s)))
        .map(s => ({ id: 'simp-' + puKey(s).replace(/\s+/g, '').slice(0, 20), name: s, phone: '' }));
    const h = Prog.start('تعبئة آخر شراء', { text: 'نسخة احتياطية قبل الاستيراد...' });
    try {
        h.span(0, 15); await downloadFile(`diwan-before-lastbuy-${timeStamp()}.json`, JSON.stringify(buildFullBackup()), 'application/json');
        h.set(15, 'رفع السجلات...'); h.span(15, 95);
        await bkApplyPlan(bkPlan({ purchases: [...recs.values()], suppliers: sups }).filter(p => p.total));
        h.set(96, 'تحديث السجل...');
        if (typeof lgLoad === 'function') { try { await lgLoad(); } catch (e) { /* تجاهل */ } }
        renderAll(); h.ok('تمت التعبئة');
        Swal.fire({ icon: 'success', title: 'تمت التعبئة', text: `${fmtNum(sel.length)} مادة في ${fmtNum(recs.size)} قائمة وارد بتواريخها الأصلية`, confirmButtonColor: '#0f1c38' });
    } catch (e) { h.fail('تعذر الاستيراد', e.message || String(e)); Swal.fire({ icon: 'error', title: 'تعذر الاستيراد', text: (e.message || String(e)) + ' — يمكنك إعادة المحاولة بأمان.', confirmButtonColor: '#0f1c38' }); }
}

// ---------- تصحيح: أسعار بيع البونص المستوردة من الإكسل (يملأ bonusSale الناقص فقط، لا يمس المخزن) ----------
async function applyBonusPatch(data) {
    const nz = s => String(s || '').toLowerCase().replace(/[^a-z0-9\u0600-\u06ff]/g, '');
    const sums = new Map();
    (data.patch || []).forEach(x => { const k = x.id + '|' + nz(x.name); sums.set(k, (sums.get(k) || 0) + (Number(x.sale) || 0)); });
    const upd = new Map(); let n = 0;
    (puAll || []).forEach(r => (r.items || []).forEach(it => {
        const k = r.id + '|' + nz(it.name);
        if (sums.has(k) && !(Number(it.bonusSale) > 0)) { it.bonusSale = sums.get(k); upd.set(r.id, r); n++; sums.delete(k); }
    }));
    if (!n) { Swal.fire({ icon: 'info', title: 'لا شيء للتصحيح', text: 'أسعار البونص مضافة أصلاً أو السجلات غير موجودة.', confirmButtonColor: '#0f1c38' }); return; }
    const ok = await Swal.fire({ title: 'إضافة أسعار بيع البونص؟', icon: 'question', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، طبّق', cancelButtonText: 'إلغاء',
        html: `<div style="text-align:right;line-height:1.9;font-size:.92rem">سيتم تعبئة سعر البيع لـ <b>${n}</b> مادة بونص في <b>${upd.size}</b> قائمة وارد.<br><span style="color:#64748b">لا يتغير المخزن ولا الكميات ولا أسعار المواد.</span></div>` });
    if (!ok.isConfirmed) return;
    const h = Prog.start('إضافة أسعار البونص', { text: 'حفظ ' + upd.size + ' قائمة...', indeterminate: false });
    try { let i = 0; for (const r of upd.values()) { await puSaveRecord(r); h.tick(++i, upd.size); } renderAll(); if (typeof lgRenderBonus === 'function') lgRenderBonus(); h.ok('تمت تعبئة ' + n + ' مادة'); }
    catch (e) { h.fail('تعذر الحفظ', e.message || String(e)); }
}

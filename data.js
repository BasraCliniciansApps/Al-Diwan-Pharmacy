// ============================================================================
// 1. إعدادات FIREBASE (ضع بيانات مشروعك المجاني هنا)
// ============================================================================
const firebaseConfig = {
  apiKey: "AIzaSyDimxdd2vaKdOFw-IDYfWaivslosGMFVh4",
  authDomain: "al-d1-pharmacy.firebaseapp.com",
  projectId: "al-d1-pharmacy",
  storageBucket: "al-d1-pharmacy.firebasestorage.app",
  messagingSenderId: "670194103463",
  appId: "1:670194103463:web:ab22898112c5a5b9a69782",
  measurementId: "G-MHG8XCN3M8"
};

// ============================================================================
// 2. الأقسام والتصنيفات الافتراضية (قابلة للتعديل من داخل التطبيق)
// ============================================================================
const defaultDepartments = ["قسم الجلدية"];

const defaultSubCategories = [
    "واقيات الشمس",
    "العناية بالشعر والشامبو",
    "غسولات وعلاجات حب الشباب",
    "المرطبات والترميم",
    "التفتيح والتقشير",
    "المضادات الموضعية (بكتيريا/فطريات/طفيليات)",
    "الكورتيزونات والمراهم الموضعية",
    "الأدوية الفموية والشرابات"
];

// (الأصناف الافتراضية في ملف seed.js)

// ============================================================================
// 4. منطق التطبيق، المزامنة الفورية مع Firebase، وإدارة الجلسة الدائمة
// ============================================================================
let products = JSON.parse(localStorage.getItem('diwanProducts')) || defaultProducts;
let departments = JSON.parse(localStorage.getItem('diwanDepts')) || defaultDepartments;
let subCategories = JSON.parse(localStorage.getItem('diwanSubCats')) || defaultSubCategories;
// ربط التصنيفات الفرعية بالأقسام + علامة «قديم» للأقسام والتصنيفات التي كانت قبل تحميل التصنيف الجاهز (تُخفى تلقائياً حين لا تبقى مادة مرتبطة بها)
let deptSubs = {}, taxLegacy = { d: [], c: [] };
try { deptSubs = JSON.parse(localStorage.getItem('diwanDeptSubs')) || {}; const tl = JSON.parse(localStorage.getItem('diwanTaxLegacy')); if (tl && Array.isArray(tl.d) && Array.isArray(tl.c)) taxLegacy = tl; } catch (e) { /* تجاهل */ }
function taxUsed(field, extra) { const u = new Set(); products.forEach(p => { if (p[field]) u.add(p[field]); extrasOf(p[extra]).forEach(x => u.add(x)); }); return u; }
function deptList() { const u = taxUsed('department', 'extraDepartments'); const l = departments.filter(d => !taxLegacy.d.includes(d) || u.has(d)); return l.length ? l : departments.slice(); }   // القديم الفارغ يختفي
function subsFor(dept, keep) {   // تصنيفات القسم المختار + ما أضفته بلا قسم؛ والقديم يظهر فقط إن كانت مادتك عليه
    const assigned = new Set(); Object.values(deptSubs).forEach(a => (a || []).forEach(c => assigned.add(c)));
    const own = (deptSubs[dept] || []).filter(c => subCategories.includes(c));
    let l = own.length ? own.concat(subCategories.filter(c => !assigned.has(c) && !taxLegacy.c.includes(c))) : subCategories.filter(c => !assigned.has(c));
    if (keep && subCategories.includes(keep) && !l.includes(keep)) l = l.concat(keep);
    return l.length ? l : subCategories.slice();
}


// حد تنبيه الكمية القليلة العام (يمكن تخصيصه لكل صنف من نموذج الصنف)
const DEFAULT_SUB_TYPES = ['Strip', 'Tablet', 'Vial', 'Ampoule'];
let subTypes = [];   // قائمة الأنواع القديمة أُلغيت: حجم الجزء يُحسب تلقائياً من العبوة ÷ عدد الأجزاء
let subTypesOld = (() => { try { const a = JSON.parse(localStorage.getItem('diwanSubTypes')); return Array.isArray(a) && a.length ? a : DEFAULT_SUB_TYPES.slice(); } catch (e) { return DEFAULT_SUB_TYPES.slice(); } })();
let lowStockThreshold = parseInt(localStorage.getItem('diwanLowThreshold'));
if (isNaN(lowStockThreshold)) lowStockThreshold = 2;
let alertMonths = (() => { try { const a = JSON.parse(localStorage.getItem('diwanAlertMonths')); return Array.isArray(a) && a.length === 3 && a.every(n => n > 0) ? a : [1, 3, 6]; } catch (e) { return [1, 3, 6]; } })();

// ---------------- التسعير حسب كتاب نقابة الصيادلة + سعر الصرف ----------------
const DEFAULT_PRICING = { rate: 1500, bookNo: '1181', bookDate: '2019-07-29', round: 250, boundary: 'upper',
    brackets: [{ max: 5, pct: 40 }, { max: 15, pct: 30 }, { max: 25, pct: 20 }, { max: 50, pct: 15 }, { max: null, pct: 10 }] };
function normPricingCfg(c) {
    const out = JSON.parse(JSON.stringify(DEFAULT_PRICING));
    if (!c || typeof c !== 'object') return out;
    if (c.rate > 0) out.rate = Number(c.rate);
    if (typeof c.bookNo === 'string') out.bookNo = c.bookNo;
    if (typeof c.bookDate === 'string') out.bookDate = c.bookDate;
    if (c.round >= 0) out.round = Number(c.round);
    if (c.boundary === 'lower' || c.boundary === 'upper') out.boundary = c.boundary;
    if (Array.isArray(c.brackets) && c.brackets.length >= 2) {
        const b = c.brackets.map((x, k, a) => ({ max: k === a.length - 1 ? null : Number(x.max), pct: Number(x.pct) }));
        const ok = b.every((x, k) => x.pct >= 0 && (k === b.length - 1 || (x.max > 0 && (k === 0 || x.max > b[k - 1].max))));
        if (ok) out.brackets = b;
    }
    return out;
}
let pricingCfg = (() => { try { return normPricingCfg(JSON.parse(localStorage.getItem('diwanPricing'))); } catch (e) { return normPricingCfg(null); } })();
function syndCalc(cost) {   // سعر البيع = سعر المذخر + نسبة الشريحة (الشريحة تُحدَّد بسعر المذخر بالدولار)
    cost = Number(cost) || 0;
    if (!(cost > 0)) return null;
    const usd = cost / pricingCfg.rate;
    const u2 = Math.round(usd * 100) / 100;   // المقارنة بالدولار المعروض (سنتين) حتى 5.0006$ تُعدّ 5.00$
    const br = pricingCfg.brackets.find(b => b.max === null || (pricingCfg.boundary === 'lower' ? u2 <= b.max : u2 < b.max)) || pricingCfg.brackets[pricingCfg.brackets.length - 1];
    let price = cost * (1 + br.pct / 100);
    const step = pricingCfg.round || 0;
    if (step > 0) { price = Math.round(price / step) * step; if (price <= cost) price = (Math.floor(cost / step) + 1) * step; }   // لا يُباع بأقل من الكلفة أبداً بسبب التقريب
    return { usd, pct: br.pct, price };
}
function markupCalc(cost, pct) {   // سعر البيع = سعر الشراء + نسبة مئوية يدخلها الصيدلي
    cost = Number(cost) || 0; pct = Number(pct);
    if (!(cost > 0) || !(pct >= 0)) return 0;
    let price = cost * (1 + pct / 100);
    const step = pricingCfg.round || 0;
    if (step > 0) { price = Math.round(price / step) * step; if (price <= cost) price = (Math.floor(cost / step) + 1) * step; }   // لا يُباع بأقل من الكلفة أبداً بسبب التقريب
    return price;
}
function markupHintHtml(cost, pct) {
    if (!(Number(cost) > 0)) return 'أدخل سعر الشراء لتُحسب الإضافة.';
    if (!(Number(pct) >= 0) || pct === '' || pct === null || pct === undefined) return 'أدخل نسبة الإضافة (%).';
    return `سعر الشراء ${fmtNum(cost)} + ${Number(pct)}% ← <b>${fmtNum(markupCalc(cost, pct))} د.ع</b>`;
}
function syndPrice(cost) { const r = syndCalc(cost); return r ? r.price : 0; }
function syndBookText() {
    const d = pricingCfg.bookDate ? pricingCfg.bookDate.split('-').reverse().map(x => String(parseInt(x))).join('/') : '';
    return 'كتاب نقابة الصيادلة' + (pricingCfg.bookNo ? ' رقم ' + pricingCfg.bookNo : '') + (d ? ' بتاريخ ' + d : '');
}
function syndHintHtml(cost) {
    const r = syndCalc(cost);
    if (!r) return 'أدخل سعر الشراء (سعر المذخر) ليُحسب السعر تلقائياً.';
    return `سعر المذخر ${fmtNum(cost)} د.ع ≈ $${r.usd.toFixed(2)} ← نسبة ${r.pct}% ← <b>${fmtNum(r.price)} د.ع</b><br><small>${escapeHtml(syndBookText())} · الصرف ${fmtNum(pricingCfg.rate)}</small>`;
}
function pricingInfoHtml(p) {
    const price = Number(p.price) || 0, cost = Number(p.costPrice) || 0, owner = userRole === 'owner';
    const mode = p.pricing === 'syndicate' ? 'كتاب النقابة' : p.pricing === 'percent' ? 'نسبة إضافة' : p.pricing === 'free' ? 'يدوي' : 'تسعيرة وزارة الصحة (الملصق)';
    const short = p.pricing === 'syndicate' ? 'النقابة' : p.pricing === 'percent' ? 'نسبة' : p.pricing === 'free' ? 'يدوي' : 'وزارة الصحة';
    let formula = '';
    if (p.pricing === 'syndicate') { const r = syndCalc(p.costPrice); if (r) formula = 'سعر المذخر ' + fmtNum(p.costPrice) + ' + ' + r.pct + '٪ = ' + fmtNum(p.price); }
    else if (p.pricing === 'percent') formula = 'سعر الشراء ' + fmtNum(p.costPrice) + ' + ' + (Number(p.markupPct) || 0) + '٪ = ' + fmtNum(p.price);
    const row = (k, v, cls) => `<div class="pcd-r"><span>${k}</span><b class="${cls || ''}">${v}</b></div>`;
    let rows = row('طريقة التسعير', mode) + (formula ? `<div class="pcd-f">${formula}</div>` : '') + row('سعر البيع', price > 0 ? fmtNum(price) + ' د.ع' : 'غير مسعّر', price > 0 ? '' : 'bad');
    if (owner) {
        rows += row('سعر الشراء', cost > 0 ? fmtNum(cost) + ' د.ع' : 'غير مسجّل');
        if (price > 0 && cost > 0) { const pf = price - cost, pc = pf / price * 100; rows += row('الربح', fmtNum(pf) + ' د.ع (' + pc.toFixed(1) + '٪)', pf < 0 ? 'bad' : 'good'); }
    }
    if (hasRetail(p)) {
        const sp = Number(p.subPrice) || (typeof subPriceCalc === 'function' ? subPriceCalc(price, subCountOf(p)) : 0);
        rows += row('البيع بالتجزئة', fmtNum(subCountOf(p)) + ' ' + escapeHtml(subTypeOf(p) || 'جزء') + ' بالعبوة · سعر الجزء ' + (sp > 0 ? fmtNum(sp) : '—'));
    }
    let bt = '';
    try { const L = p.bt ? getBatches(p).filter(b => b.e || b.pr) : []; if (L.some(b => b.pr)) bt = '<div class="pcd-h">أسعار الدفعات</div>' + L.map(b => row(escapeHtml(b.e || 'بدون تاريخ') + ' · ' + btFmt(b, p), b.pr ? fmtNum(b.pr) + ' د.ع' : 'سعر المادة', b.pr ? 'good' : '')).join(''); } catch (e) { bt = ''; }
    const head = `<span>💰 التسعير</span><small>${price > 0 ? fmtNum(price) + ' د.ع · ' : ''}${short}</small>`;
    return `<details class="pcd"><summary>${head}</summary><div class="pcd-b">${rows}${bt}<button type="button" class="icon-btn pcd-edit" onclick="const i=${p.id};closeSheet();catPrice(i).then(()=>{try{openSheet(i)}catch(e){}})">💲 تسعير سريع</button></div></details>`;
}

const ALL_DEPTS = '__all__';
const ALL_DEPTS_LABEL = 'كل الأقسام';
let activeDept = ALL_DEPTS;   // تفتح الصفحة على كل الأصناف من كل الأقسام
let mainTab = 'all';
// فلاتر متعددة الاختيار (تُدار من نافذة التصفية)
const filCats = new Set();
const filDepts = new Set();
const filBrands = new Set();
const filForms = new Set();
let filInStock = false, filNoCost = false;
function clearFilterState() { filCats.clear(); filDepts.clear(); filBrands.clear(); filForms.clear(); filInStock = false; filNoCost = false; }

// رقم واتساب الصيدلية (مع مفتاح العراق 964 بدون الصفر الأول) ويوزر صفحة الانستغرام:
const PHARMACY_WHATSAPP = "9647805261843"; 
const PHARMACY_INSTAGRAM = "ald1_pharmacy"; 

let currentOpenId = null;
let db = null;
let auth = null;
let isFirebaseReady = false;
let currentUser = null;

// دالة إصلاح انقلاب الأرقام والوحدات تلقائياً
function fixMetaOrder(metaStr) {
    if (!metaStr) return '';
    let fixed = metaStr.replace(/^(Tablets|Capsules|Capsule|Drops|Syrup|ml|g)\s*\|\s*([A-Za-z\s]+)\s+(\d+)$/i, '$3 $1 | $2');
    fixed = fixed.replace(/^(Syrup|Drops|Solution|Cream|Gel|Ointment)\s*\|\s*(\d+\s*(?:ml|g))$/i, '$2 | $1');
    return fixed;
}

// تنظيف أي بيانات مخزنة مسبقاً في المتصفح
products = products.map(p => ({
    ...p,
    department: p.department || "قسم الجلدية",
    meta: fixMetaOrder(p.meta)
}));

// ============================================================================
// وضع الصفحة: 'admin' (الصيدلي) أو 'customer' (الزبائن، الافتراضي)
// بيانات المخزون الحساسة (الكمية، الحد الأدنى، الصلاحية) تُحفظ في مجموعة خاصة بالصيدلي
// ============================================================================
const IS_ADMIN_PAGE = window.APP_MODE === 'admin';
const STOCK_FIELDS = ['qty', 'loose', 'counted', 'bt', 'minQty', 'expiryDate', 'expiryDates', 'costPrice', 'lastPurchase', 'markupPct'];
let cloudPub = [];          // الأصناف العامة كما تصل من السحابة
let setupMode = false;       // وضع التأسيس: المواد غير المجرودة لا تتأثر بالوارد والبيع والمردود (علامة في pharmacy_stock/_setup)
function setupSkip(p) { return setupMode && !!p && p.counted !== true; }   // true = لا تغيّر كمية هذه المادة تلقائياً
let stockReady = false;     // وصلت أول لقطة مخزون (من الكاش أو السحابة)
let stockMap = {};          // بيانات المخزون الخاصة (للصيدلي فقط)
let unsubStock = null;
// التكلفة (سعر الشراء وآخر وارد ونسبة الربح) تُحفظ في مجموعة pharmacy_cost المقفلة على المدير بعد «فصل التكلفة»
const OWNER_UID = 'VrZUN6AMvTPMklvhlZcwKlqJciY2';
let userRole = 'staff', userPerms = {}, userName = '';   // الدور: owner أو staff (بصلاحيات userPerms)
const LAN_LOCKED_PERMS = ['stockEdit', 'newItem', 'purchases', 'scanDel'];   // مع المزامنة المحلية: التعديل للمدير فقط
function can(p) {
    if (!p || userRole === 'owner') return true;
    try { if (LAN_LOCKED_PERMS.indexOf(p) >= 0 && (localStorage.getItem('diwanLanMode') === 'lan' || localStorage.getItem('diwanWaMode') === '1')) return false; } catch (e) { /* تجاهل */ }
    return !!(userPerms && userPerms[p]);
}
const COST_FIELDS = ['costPrice', 'lastPurchase', 'markupPct'];
let costMap = {};           // بيانات التكلفة (للمدير فقط)
let costSplitOn = false;    // هل فُصلت التكلفة؟ (علامة في pharmacy_cost/_meta)
let unsubCost = null;

function splitProduct(p) {
    const full = JSON.parse(JSON.stringify(p));
    const pub = {};
    const stock = { id: full.id }, cost = costSplitOn ? { id: full.id } : null;
    Object.keys(full).forEach(k => {
        if (cost && COST_FIELDS.includes(k)) cost[k] = full[k];
        else if (STOCK_FIELDS.includes(k)) stock[k] = full[k];
        else pub[k] = full[k];
    });
    pub.inStock = !full.arch && ((parseInt(full.qty) || 0) > 0 || (parseInt(full.loose) || 0) > 0);
    if (userRole === 'owner' && typeof scLimitFor === 'function') { const v = scLimitFor(full); if (v !== undefined) pub.dlim = v; }   // حد الخصم للبائعين (بدون كشف الكلفة)
    return { pub, stock, cost };
}
// هل الصنف متوفر؟ (يعمل في الصفحتين)
function isInStock(p) {
    if (p.arch) return false;   // مادة مؤرشفة = غير متوفرة (تعود بإدخالها في فاتورة وارد)
    if (p.qty !== undefined && p.qty !== null) return (parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0;
    return p.inStock === true;
}
function normalizeStockFields(o) {   // يُصلح الأجزاء المفتوحة والكميات بعد دمج تغييرات أجهزة مختلفة
    if (o.qty === undefined) return o;
    let q = parseInt(o.qty) || 0, l = parseInt(o.loose) || 0;
    const sc = parseInt(o.subCount) || 0;
    if (sc >= 2) { let tot = q * sc + l; if (tot < 0) tot = 0; q = Math.floor(tot / sc); l = tot % sc; }
    else { if (q < 0) q = 0; l = 0; }
    o.qty = q; if (sc >= 2 || o.loose !== undefined) o.loose = l;
    return o;
}
function rebuildProducts() {
    const merged = cloudPub.map(d => {
        const s = stockMap[String(d.id)];
        const c = costMap[String(d.id)];
        const o = { ...d, ...(s || {}), ...(c || {}) };
        delete o._su;   // ختم المزامنة الموفِّرة لا يدخل في بيانات المادة
        o.meta = fixMetaOrder(o.meta);
        return normalizeStockFields(o);
    });
    products = merged.sort((a, b) => b.id - a.id);
    try { if (typeof docOnProducts === 'function') docOnProducts(); } catch (e) { /* تجاهل */ }
}
function writeProductBatch(batch, p) {
    const { pub, stock, cost } = splitProduct(p);
    batch.set(db.collection('pharmacy_products').doc(String(p.id)), pub);
    batch.set(db.collection('pharmacy_stock').doc(String(p.id)), stock);
    if (cost) batch.set(db.collection('pharmacy_cost').doc(String(p.id)), cost);
}
// دمج إعادة البناء: المراقبات الثلاثة (مواد/مخزون/كلفة) كانت كلٌّ منها تعيد دمج وترتيب وحفظ ورسم كل المواد؛ الآن تُنفَّذ مرة واحدة بعد 150 ملّي ثانية
let _rbTimer = 0, _rbShare = false;
function scheduleRebuild(share) {
    if (share) _rbShare = true;
    if (_rbTimer) return;
    _rbTimer = setTimeout(() => {
        _rbTimer = 0; const sh = _rbShare; _rbShare = false;
        rebuildProducts(); try { if (window.SU && SU.on()) SU.rebuilt(); } catch (e) { /* تجاهل */ } saveLocal(); renderAll();
        try { if (typeof cnLiveSync === 'function') cnLiveSync(); } catch (e) { /* تجاهل */ }
        try { if (typeof formsAdoptOthers === 'function') formsAdoptOthers(); } catch (e) { /* تجاهل */ }
        if (sh) checkSharedProductUrl();
    }, 150);
}
function startStockListener() {
    if (!IS_ADMIN_PAGE || unsubStock || !db) return;
    if (window.SU && SU.on()) { SU.startStock(); return; }   // المزامنة الموفِّرة: استماع بالتغييرات فقط
    unsubStock = db.collection('pharmacy_stock').onSnapshot(snap => {
        const m = {};
        let sm = false;
        snap.forEach(doc => { if (doc.id === '_setup') sm = !!(doc.data() || {}).on; else m[doc.id] = doc.data(); });
        stockMap = m; setupMode = sm; stockReady = true;
        if (cloudPub.length) scheduleRebuild();
    }, err => { stockReady = true; console.warn('Stock listener:', err.message); if (unsubStock) { try { unsubStock(); } catch (e) { /* تجاهل */ } } unsubStock = null; setTimeout(() => { if (currentUser) startStockListener(); }, 4000); });   // إعادة التشغيل إن انقطع
}
function startCostListener() {
    if (!IS_ADMIN_PAGE || unsubCost || !db) return;
    if (window.SU && SU.on()) { SU.startCost(); return; }
    unsubCost = db.collection('pharmacy_cost').onSnapshot(snap => {
        const m = {}; let on = false;
        snap.forEach(doc => { if (doc.id === '_meta') on = !!(doc.data() || {}).on; else m[doc.id] = doc.data(); });
        costMap = m; costSplitOn = on;
        if (cloudPub.length) scheduleRebuild();
    }, err => {
        console.warn('Cost listener:', err.message); if (unsubCost) { try { unsubCost(); } catch (e) { /* تجاهل */ } } unsubCost = null;
        if (err && err.code === 'permission-denied') costSplitOn = false;   // لا صلاحية لقراءة الكلفة (مستخدم عادي): تبقى الكلفة في مكانها القديم
        else setTimeout(() => { if (currentUser) startCostListener(); }, 4000);   // انقطاع عابر: نعيد التشغيل ونُبقي وضع الفصل كما هو حتى لا تُكتب الكلفة في مستند المخزون بالخطأ
    });
}
function syncStockLocal(list) {   // بعد نجاح الحفظ نحدّث نسخة المخزون محلياً فوراً (لا ننتظر المراقب)
    (list || []).forEach(p => { const sp = splitProduct(p); stockMap[String(p.id)] = sp.stock; if (sp.cost) costMap[String(p.id)] = sp.cost; });
}
function stopStockListener() {
    try { if (window.SU) SU.stopPrivate(); } catch (e) { /* تجاهل */ }
    if (unsubStock) { unsubStock(); unsubStock = null; }
    if (unsubCost) { unsubCost(); unsubCost = null; }
    stockMap = {}; costMap = {}; costSplitOn = false; setupMode = false; stockReady = false;
}

// مؤشر المزامنة: نقطة صغيرة بدون كلمات (أخضر متزامن، برتقالي جارٍ الحفظ، أحمر خطأ، رمادي بدون إنترنت/محلي)
let syncState = 'ok';
function setSyncText(txt) {
    const s = String(txt || '');
    const state = /جاري/.test(s) ? 'busy' : /خطأ|فشل/.test(s) ? 'err' : /إنترنت/.test(s) ? 'off' : /محلي/.test(s) ? 'local' : 'ok';
    if (isFirebaseReady && (state === 'ok' || state === 'busy')) return syncRefresh();   // الحالة الحقيقية من العدّادات
    syncState = state;
    document.querySelectorAll('.sync-dot').forEach(d => { d.dataset.state = state; d.title = s.replace(/^[^\u0600-\u06FF]+/, ''); });
}

// ============================================================================
// الحفظ بدون إنترنت والمزامنة التلقائية (تخزين Firestore المحلي)
// الكتابة تُحفظ على الجهاز فوراً وتُرسل للسحابة لوحدها عند رجوع الاتصال، حتى بعد إغلاق التطبيق.
// ============================================================================
let persistenceOn = false;      // هل التخزين المحلي للكتابات مفعّل؟
let pendingOps = 0;             // عدد عمليات الكتابة التي لم تصل للسحابة بعد (في هذه الجلسة)
let startupPending = false;     // كتابات من جلسة سابقة ما زالت بانتظار الإرسال
let syncErrMsg = '';
let lastSyncAt = (() => { try { return localStorage.getItem('diwanLastSync') || ''; } catch (e) { return ''; } })();
function fv() { try { return (window.firebase && firebase.firestore && firebase.firestore.FieldValue) || null; } catch (e) { return null; } }
function writesAllowed() { if (window.LAN && LAN.active() && !window.__pvOn) return true; if (window.__pvOn) { try { Swal.fire({ icon: 'info', title: 'وضع المعاينة', text: 'العمليات معطّلة أثناء معاينة صفحة المستخدم.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); } catch (e) { /* تجاهل */ } return false; } if (navigator.onLine || persistenceOn) return true; return requireOnline(); }
function markSynced() { lastSyncAt = new Date().toISOString(); try { localStorage.setItem('diwanLastSync', lastSyncAt); } catch (e) { /* تجاهل */ } }
function syncRefresh() {
    let state, txt;
    if (!isFirebaseReady) { state = 'local'; txt = 'محلي'; }
    else if (usagePaused === 'wa') { state = 'busy'; txt = 'وضع واتساب' + (window.WA ? ' — مبيعات لم تُرسل: ' + WA.pendingCount() : ''); }
    else if (usagePaused) { state = 'off'; txt = usagePaused === 'cap' ? 'الإرسال متوقف: بلغ الحد اليومي لهذا الجهاز' : usagePaused === 'lan' ? 'المزامنة عبر الحاسوب مفعّلة' + (window.LAN && !window.diwanDesktop ? ' — بانتظار الإرسال: ' + (LAN._ls.get('diwanLanOut', []).length) : '') : 'الإرسال متوقف بانتظار موافقتك'; }
    else if (!navigator.onLine) { state = 'off'; txt = 'بدون إنترنت' + (pendingOps ? ' — ' + pendingOps + ' بانتظار الإرسال' : '') + ' (يُحفظ على الجهاز وسيُرسل عند الاتصال)'; }
    else if (pendingOps > 0 || startupPending) { state = 'busy'; txt = 'جاري الإرسال للسحابة' + (pendingOps ? ' (' + pendingOps + ')' : '') + '...'; }
    else if (syncErrMsg) { state = 'err'; txt = 'خطأ في الحفظ: ' + syncErrMsg; }
    else if (window.INV_UNSENT && window.INV_UNSENT.length) { state = 'err'; txt = window.INV_UNSENT.length + ' فاتورة لم تصل للسحابة'; }
    else { state = 'ok'; txt = 'متزامن'; }
    if (usagePaused === 'lan' && window.LAN && !window.diwanDesktop && LAN.err && LAN.err()) { state = 'err'; txt = 'الحاسوب غير متصل: ' + LAN.err(); }
    syncState = state;
    if (window.__ssOpen && typeof ssLive === 'function') { try { ssLive(); } catch (e) { /* تجاهل */ } }
    document.querySelectorAll('.sync-dot').forEach(d => { d.dataset.state = state; d.dataset.pend = (pendingOps || startupPending) ? '1' : '0'; d.title = txt + ' — اضغط للتفاصيل'; });
}
// رسائل الحفظ: انتهاء الحصة المجانية (resource-exhausted) وانتهاء المهلة ليسا فشلاً: التغيير محفوظ على الجهاز ويُرسل لوحده
const QUOTA_MSG = 'انتهت الحصة اليومية المجانية لخدمة السحابة، وتتجدد الساعة 11 صباحاً بتوقيت بغداد. التغيير محفوظ على هذا الجهاز وسيُرسل تلقائياً بعد التجدد.';
const QUEUED_MSG = 'حُفظ على هذا الجهاز وسيُرسل تلقائياً عند توفر الخدمة';
function isQuotaErr(e) { return !!e && (e.code === 'resource-exhausted' || /resource-exhausted|quota/i.test(String(e.message || ''))); }
function isTimeoutErr(e) { return !!e && (e.code === 'deadline-exceeded' || e.code === 'unavailable' || e.isTimeout === true || /مهلة|timeout|timed out|unavailable/i.test(String(e.message || ''))); }
function asyncWriteFailed(e) {
    if (isQuotaErr(e)) { syncErrMsg = ''; syncRefresh(); try { Swal.fire({ icon: 'info', title: 'الحصة المجانية منتهية', text: QUOTA_MSG, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); } catch (x) { /* تجاهل */ } return; }
    if (isTimeoutErr(e)) { syncErrMsg = ''; syncRefresh(); try { Swal.fire({ icon: 'info', title: QUEUED_MSG, toast: true, position: 'bottom', showConfirmButton: false, timer: 3500 }); } catch (x) { /* تجاهل */ } return; }
    syncErrMsg = (e && e.message) || 'فشل الكتابة'; syncRefresh();
    try { localStorage.setItem('diwanNeedsPush', '1'); } catch (x) { /* تجاهل */ }   // رفض متأخر: تُعاد مقارنة السجلات المحلية ورفع ما لم يصل
    try { Swal.fire({ icon: 'error', title: 'تعذّر إرسال بعض التغييرات للسحابة', text: syncErrMsg, confirmButtonColor: '#0f1c38' }); } catch (x) { /* تجاهل */ }
}
// ننتظر تأكيد السحابة إن كان الاتصال سريعاً، وإلا نعتبرها «في الطابور» ونكمل بدون تعليق الشاشة
const pendMeta = new Map(); let pendSeq = 0;
function oldestPend() { let o = null; pendMeta.forEach(v => { if (!o || v.t < o.t) o = v; }); return o ? { min: Math.floor((Date.now() - o.t) / 60000), src: o.src } : null; }
async function fsWrite(promise) {
    const pid = ++pendSeq; let psrc = window.__wLast || ''; try { const fr = (new Error().stack || '').split('\n').slice(2).map(x => x.trim()).filter(x => x && !/progsave\.js/.test(x))[0]; if (fr) psrc += ' | ' + fr.replace(/^at\s+/, '').replace(/https?:\/\/[^\s)]*\//g, '').slice(0, 70); } catch (e) { /* تجاهل */ }
    pendMeta.set(pid, { t: Date.now(), src: psrc });
    pendingOps++; syncRefresh();
    const settle = ok => { pendMeta.delete(pid); pendingOps = Math.max(0, pendingOps - 1); if (ok) { syncErrMsg = ''; markSynced(); } syncRefresh(); };
    promise.then(() => settle(true), () => settle(false));
    if (!navigator.onLine) { promise.catch(asyncWriteFailed); return 'queued'; }
    const r = await Promise.race([promise.then(() => 'ok'), new Promise(res => setTimeout(() => res('slow'), window.__fsWait != null ? window.__fsWait : 1500))]);
    if (r === 'slow') promise.catch(asyncWriteFailed);
    return r;
}
function fsCommit(batch) { return fsWrite(batch.commit()); }
// ===== ساعة موثوقة: فرق الوقت بين الجهاز وخادم الموقع (من ترويسة Date) يُحفظ ويُستعمل لختم «آخر تعديل» =====
let clockOff = 0; try { clockOff = +localStorage.getItem('diwanClockOff') || 0; } catch (e) { clockOff = 0; }
function trustedNow() { return Date.now() + clockOff; }
function trustedISO() { return new Date(trustedNow()).toISOString(); }
async function syncClock() {
    try {
        if (!navigator.onLine) return;
        const t0 = Date.now(), r = await fetch('./sw.js?_ck=' + t0, { method: 'HEAD', cache: 'no-store' }), t1 = Date.now();
        const srv = Date.parse(r.headers.get('date') || ''); if (!srv || t1 - t0 > 8000) return;
        clockOff = Math.round(srv + 500 - (t0 + t1) / 2);   // الترويسة بدقة ثانية: نضيف نصف ثانية للتعويض
        if (Math.abs(clockOff) < 1500) clockOff = 0;   // فرق صغير: نتجاهله
        try { localStorage.setItem('diwanClockOff', String(clockOff)); } catch (e) { /* تجاهل */ }
    } catch (e) { /* تجاهل */ }
}
setTimeout(syncClock, 3000); setInterval(syncClock, 6 * 3600e3); window.addEventListener('online', () => setTimeout(syncClock, 1500));
// السجلات المتزامنة تُختم بوقت آخر تعديل الموثوق (_u): أساس المزامنة التدريجية (يُجلب بعد المؤشر فقط)
const DELTA_COLLS = { pharmacy_purchases: 1, pharmacy_suppliers: 1, pharmacy_ledger: 1, pharmacy_invoices: 1, pharmacy_expenses: 1, pharmacy_counts: 1, pharmacy_followups: 1, pharmacy_missed: 1 };
// _su = وقت الخادم عند وصول الكتابة فعلاً (حتى الكتابات المؤجلة دون إنترنت تأخذ وقتها عند الوصول)، فلا يفوت أي جهاز سجلاً متأخراً
// علامة «بلا ختم» قد تبقى من وقت كانت القواعد القديمة ترفض حقل _su، فتكتب هذه الجهاز بلا ختم ولا يلتقط غيره تغييراته إلا بالتحديث الكامل.
// نمسحها عند كل بدء تشغيل لنعيد محاولة الختم؛ فإن رُفض ثانية تُضبط من جديد (والكتابة تنجح بلا ختم كما كانت).
// لقطة صفحة الطبيب القديمة (بلا رمز): كاش يُعاد تنزيله من الشبكة عند الحاجة، ولا تستعمله الصفحات الجديدة (مفاتيحها تحمل الرمز).
try { localStorage.removeItem('diwanDocPublic'); } catch (e) { /* تجاهل */ }
try { if (localStorage.getItem('diwanNoStamp') === '1') localStorage.removeItem('diwanNoStamp'); } catch (e) { /* تجاهل */ }
function fsSet(ref, data, opts) {
    let out = data, stamped = false;
    try {
        if (data && typeof data === 'object' && !Array.isArray(data) && ref && ref.parent && DELTA_COLLS[ref.parent.id]) {
            data._u = trustedISO();
            if (localStorage.getItem('diwanNoStamp') !== '1' && fv() && firebase.firestore.FieldValue.serverTimestamp) { out = Object.assign({}, data, { _su: firebase.firestore.FieldValue.serverTimestamp() }); stamped = true; }
        }
    } catch (e) { out = data; stamped = false; }
    let pr = opts ? ref.set(out, opts) : ref.set(out);
    if (stamped) pr = pr.catch(e => {   // قواعد Firestore ترفض الحقل الإضافي: نكتب بدونه، ولا نوقف الختم إلا إذا نجحت الكتابة بدونه (أي أن الختم هو سبب الرفض فعلاً)
        if (e && e.code === 'permission-denied') return (opts ? ref.set(data, opts) : ref.set(data)).then(() => { try { localStorage.setItem('diwanNoStamp', '1'); } catch (x) { /* تجاهل */ } });
        throw e;
    });
    return fsWrite(pr);
}
// المزامنة التدريجية: يجلب السجلات المتغيرة بعد المؤشر فقط؛ قراءة كاملة عند الحاجة (أول مرة، يومياً، أو بطلب «مزامنة الآن»/النسخ الاحتياطي)
// يرجع null إذا لا حاجة للقراءة الآن، وإلا {snap, full}. الحذف لا ينتقل بالتدريجي فيلتقطه التحديث الكامل اليومي.
// هل سيجري cloudDelta قراءة من السحابة الآن؟ (بلا أثر جانبي): تتجنب الشاشات إعادة بناء القوائم الكبيرة وكتابتها في التخزين المحلي إن لم يحن موعد القراءة
function cloudDeltaDue(key, ttlMin, haveLocal) {
    if (window.__forceCloud > 0 || window.__forceFull > 0) return true;
    let lastTry = 0, stampOK = true; try { lastTry = +localStorage.getItem('diwanLd_' + key) || 0; stampOK = localStorage.getItem('diwanNoStamp') !== '1'; } catch (e) { /* تجاهل */ }
    return !(haveLocal && Date.now() - lastTry < (stampOK ? ttlMin : 60) * 60000);
}
// قراءة مجموعة كاملة على صفحات (500 لكل صفحة) بدل limit ثابت: لا تُقطع المجموعة عند 1000 سجل. للقراءة فقط، لا تغيّر أي بيانات
async function fsGetAllPaged(coll, size) {
    size = size || 500; const docs = []; let last = null;
    for (let i = 0; i < 200; i++) {
        let q = db.collection(coll).limit(size); if (last) q = q.startAfter(last);
        const s = await q.get(); s.forEach(x => docs.push(x));
        if (s.size < size) break; last = s.docs[s.docs.length - 1];
    }
    return { docs, size: docs.length, empty: !docs.length, forEach: f => docs.forEach(f) };
}
async function cloudDelta(key, coll, haveLocal, ttlMin, fullHours, fullQuery, paged) {
    const g = k => { try { return localStorage.getItem(k); } catch (e) { return null; } }, st = (k, v) => { try { localStorage.setItem(k, String(v)); } catch (e) { /* تجاهل */ } };
    const now = Date.now(), force = window.__forceCloud > 0, stampOK = g('diwanNoStamp') !== '1';
    const lastTry = +g('diwanLd_' + key) || 0, lastFull = +g('diwanFull_' + key) || 0, cur = +g('diwanCur_' + key) || 0;
    if (!force && haveLocal && now - lastTry < (stampOK ? ttlMin : 60) * 60000) return null;
    st('diwanLd_' + key, now);
    const full = window.__forceFull > 0 || !haveLocal || !stampOK || !cur || now - lastFull > fullHours * 3600e3;
    const startMs = trustedNow();
    try {
        const q = full ? fullQuery(db.collection(coll)) : db.collection(coll).where('_su', '>', firebase.firestore.Timestamp.fromMillis(Math.max(0, cur - 120000))).limit(1000);
        const snap = (full && paged) ? await fsGetAllPaged(coll) : await q.get();
        let mx = 0; snap.forEach(d => { const x = d.data(), t = x && x._su && x._su.toMillis ? x._su.toMillis() : 0; if (t > mx) mx = t; });
        if (full) { st('diwanFull_' + key, now); st('diwanCur_' + key, Math.max(mx, startMs - 300000)); }
        else if (mx > cur) st('diwanCur_' + key, mx);
        return { snap, full };
    } catch (e) { try { localStorage.removeItem('diwanLd_' + key); } catch (x) { /* تجاهل */ } throw e; }
}
function checkPending() {   // كتابات قديمة من جلسة سابقة؟
    if (!db || !isFirebaseReady || typeof db.waitForPendingWrites !== 'function') return;
    const t = setTimeout(() => { startupPending = true; syncRefresh(); }, 600);
    db.waitForPendingWrites().then(() => { clearTimeout(t); if (startupPending) markSynced(); startupPending = false; syncRefresh(); }).catch(() => clearTimeout(t));
}
async function hardRefresh() {   // تحديث كامل: مسح الكاش وإلغاء الخدمة المؤقتة ثم إعادة التحميل (البيانات المحفوظة لا تُمسح)
    try { if (window.caches) for (const k of await caches.keys()) await caches.delete(k); } catch (e) { /* تجاهل */ }
    try { if (navigator.serviceWorker) for (const r of await navigator.serviceWorker.getRegistrations()) await r.unregister(); } catch (e) { /* تجاهل */ }
    location.reload();
}
async function syncNow() {
    if (!isFirebaseReady || !db) return;
    if (window.LAN && LAN.mode() === 'wa') { Swal.fire({ icon: 'info', title: 'وضع واتساب مفعّل', text: 'هذا الجهاز لا يتصل بالسحابة. أوقف الوضع من نافذة «المبيعات عبر واتساب» للعودة.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    if (window.LAN && LAN.mode() === 'lan') { Swal.fire({ icon: 'info', title: 'المزامنة عبر الحاسوب مفعّلة', text: 'أوقفها من الإعدادات للعودة إلى السحابة.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    if (usagePaused === 'cap') { const c = await Swal.fire({ icon: 'warning', title: 'استئناف الإرسال؟', text: 'بلغ هذا الجهاز حدّه اليومي. الاستئناف قد يستهلك من الحصة المجانية.', showCancelButton: true, confirmButtonText: 'استئناف', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' }); if (!c.isConfirmed) return; }
    const h = Prog.start('مزامنة مع السحابة', { text: 'جاري الاتصال...' });
    if (usagePaused === 'cap') usageGrant(5000, 500);   // الاستئناف اليدوي يمنح سماحاً إضافياً لليوم، وإلا يتوقف فوراً من جديد
    await usageResume();
    let n = 0;
    h.set(null, 'رفع السجلات المحفوظة محلياً...');
    window.__forceCloud++; let loadOk = true;
    try { if (typeof syncLocalRecords === 'function') n = await syncLocalRecords(false); } catch (e) { window.__forceCloud = Math.max(0, window.__forceCloud - 1); h.fail('تعذرت المزامنة', e && e.message); return; }
    try { if (typeof invCheckUnsent === 'function') await invCheckUnsent(); } catch (e) { /* تجاهل */ }
    h.set(null, 'تحديث السجلات من السحابة...');
    try {   // جلب الجديد فقط من الواردات والدفتر والفواتير والمصروفات والجرد (تجاوز مدة الانتظار)
        const jobs = [];
        if (typeof puLoad === 'function' && can('purchases')) jobs.push(puLoad());
        if (typeof lgLoad === 'function' && can('purchases')) jobs.push(lgLoad());
        if (typeof loadInvoices === 'function' && can('sell')) jobs.push(loadInvoices());
        if (typeof invReconcileOwn === 'function' && can('sell')) jobs.push(invReconcileOwn());   // حذف المدير للفواتير يصل لجهاز المستخدم
        const res = await Promise.allSettled(jobs); loadOk = res.every(x => x.status === 'fulfilled');
    } catch (e) { loadOk = false; }
    window.__forceCloud = Math.max(0, window.__forceCloud - 1);
    checkPending();
    // نجاح المزامنة اليدوية يُسجَّل: لا عمليات معلّقة ووصل الجلب من السحابة (كان المؤشر يبقى «قبل 25 دقيقة» رغم نجاحها)
    try { const drained = await Promise.race([db.waitForPendingWrites().then(() => true), new Promise(r => setTimeout(() => r(false), 8000))]); if (drained && loadOk && !pendingOps && navigator.onLine) markSynced(); } catch (e) { /* تجاهل */ }
    syncRefresh();
    h.ok(n ? 'رُفع ' + n + ' سجل محفوظ محلياً' : 'تمت المزامنة — كل شيء محدّث');
}
function syncAgo(iso) {   // «قبل كذا» بدل التاريخ الكامل
    const t = Date.parse(iso); if (!t) return '';
    const m = Math.max(0, Math.round((Date.now() - t) / 60000));
    const un = (n, one, two, few, many) => n === 1 ? one : n === 2 ? two : n <= 10 ? 'قبل ' + n + ' ' + few : 'قبل ' + n + ' ' + many;
    if (m < 1) return 'قبل لحظات';
    if (m < 60) return un(m, 'قبل دقيقة', 'قبل دقيقتين', 'دقائق', 'دقيقة');
    const h = Math.round(m / 60); if (h < 24) return un(h, 'قبل ساعة', 'قبل ساعتين', 'ساعات', 'ساعة');
    const d = Math.round(h / 24); return un(d, 'قبل يوم', 'قبل يومين', 'أيام', 'يوماً');
}
const opsTxt = n => n === 1 ? 'عملية واحدة' : n === 2 ? 'عمليتان' : n <= 10 ? n + ' عمليات' : n + ' عملية';
// حالة المزامنة كقيم (تُستعمل للعرض الأول وللتحديث الحي أثناء فتح النافذة)
function ssState() {
    const online = navigator.onLine, native = !!(window.Capacitor && Capacitor.isNativePlatform && Capacitor.isNativePlatform());
    const dups = (typeof billDuplicateNumbers === 'function') ? billDuplicateNumbers() : [];
    const lan = usagePaused === 'lan', lanErr = (lan && window.LAN && !window.diwanDesktop && LAN.err) ? LAN.err() : '';
    const outN = (lan && window.LAN && !window.diwanDesktop) ? (LAN._ls.get('diwanLanOut', []).length) : 0;
    const pend = lan ? outN : (pendingOps || 0);
    const ago = lastSyncAt ? syncAgo(lastSyncAt) : '';
    // الحالة الرئيسية: جملة واحدة بلون واحد
    let tone = 'ok', head = 'متزامن', sub = ago ? 'آخر مزامنة ناجحة ' + ago : 'لا توجد مزامنة مسجّلة بعد';
    if (lan) {
        if (window.diwanDesktop) { head = 'المزامنة عبر الحاسوب'; sub = 'هذا البرنامج يستقبل عمليات الهواتف على الشبكة'; tone = 'lan'; }
        else if (lanErr) { tone = 'err'; head = 'الحاسوب غير متصل'; sub = escapeHtml(String(lanErr)); }
        else { tone = 'lan'; head = 'متصل بالحاسوب'; sub = pend ? opsTxt(pend) + ' بانتظار الإرسال إليه' : 'كل العمليات وصلت إلى الحاسوب'; }
    } else if (usagePaused === 'wa') { const n = window.WA ? WA.pendingCount() : 0; tone = n ? 'busy' : 'lan'; head = 'وضع واتساب'; sub = n ? opsTxt(n) + ' لم تُرسل إلى المدير بعد' : 'لا توجد مبيعات بانتظار الإرسال'; }
    else if (!isFirebaseReady) { tone = 'warn'; head = 'محلي فقط'; sub = 'لا يوجد اتصال بالسحابة'; }
    else if (usagePaused) { tone = 'warn'; head = 'الإرسال متوقف'; sub = usagePaused === 'cap' ? 'بلغ هذا الجهاز الحد اليومي' : 'بانتظار موافقتك'; }
    else if (!online) { tone = 'err'; head = 'بدون إنترنت'; sub = 'تُحفظ العمليات على الجهاز وتُرسل عند عودة الاتصال' + (pend ? ' (' + opsTxt(pend) + ' بانتظار الإرسال)' : ''); }
    else if (syncErrMsg) { tone = 'err'; head = 'تعذّر الحفظ'; sub = escapeHtml(syncErrMsg); }
    else if (window.INV_UNSENT && window.INV_UNSENT.length) { tone = 'err'; head = 'فواتير لم تصل'; sub = fmtNum(window.INV_UNSENT.length) + ' فاتورة محفوظة على هذا الجهاز فقط'; }
    else if (pend > 0 || startupPending) { tone = 'busy'; head = 'جارٍ الإرسال'; const op = pend ? oldestPend() : null; sub = pend ? opsTxt(pend) + ' بانتظار الإرسال' + (op && op.min >= 2 ? '<br>مضى ' + op.min + ' دقيقة دون تأكيد من السحابة. جرّب «إعادة تشغيل الاتصال».' + (op.src ? '<br><span dir="ltr">' + escapeHtml(op.src) + (/pharmacy\/doctor/.test(op.src) && window.__docKB ? ' | ' + window.__docKB + ' KB' : '') + (/pharmacy\/doctor/.test(op.src) && window.__docDiag ? '<br>' + escapeHtml(window.__docDiag) : '') + '</span>' : '') : '') : 'عمليات من جلسة سابقة بانتظار الإرسال'; }
    return { tone, head, sub, dups, native };
}
let ssTimer = null;
function ssLive() {   // يحدّث بطاقة الحالة والعدّادات والنافذة مفتوحة دون إعادة فتحها
    const hero = document.querySelector('.ss-wrap .ss-hero'); if (!hero) return;
    const S = ssState();
    hero.className = 'ss-hero ss-' + S.tone;
    const b = hero.querySelector('b'), sm = hero.querySelector('small');
    if (b && b.textContent !== S.head) b.textContent = S.head;
    if (sm && sm.innerHTML !== S.sub) sm.innerHTML = S.sub;
    const u = usageGet(), cw = usageCap('w'), cr = usageCap('r');
    const bars = document.querySelectorAll('.ss-wrap .ss-use');
    [[u.w, cw], [u.r, cr]].forEach(([n, cap], i) => { const el = bars[i]; if (!el) return; const t = el.querySelector('.ss-ut b'), f = el.querySelector('.ss-bar i'); if (t) t.textContent = n + ' من ' + cap; if (f) { const pc = Math.min(100, Math.round(n / Math.max(1, cap) * 100)); f.style.width = pc + '%'; f.className = pc >= 90 ? 'hi' : pc >= 70 ? 'mid' : ''; } });
}
async function appVersionTxt() {   // رقم نسخة التطبيق (من كاش الخدمة، وإلا من sw.js)
    let ver = '';
    try { const ks = await caches.keys(); const n = ks.map(k => (/^diwan-v(\d+)/.exec(k) || [])[1]).filter(Boolean).map(Number).sort((a, b) => b - a)[0]; if (n) ver = String(n); } catch (e) { /* تجاهل */ }
    if (!ver) { try { const t = await (await fetch('sw.js', { cache: 'no-store' })).text(); ver = (/diwan-v(\d+)/.exec(t) || [])[1] || ''; } catch (e) { /* تجاهل */ } }
    return ver;
}
function syncTopClose() { const v = document.getElementById('syncView'); if (v) v.classList.remove('sync-top'); window.__syncTop = false; window.__ssOpen = false; clearInterval(ssTimer); }
function syncTopOpen() {
    const v = document.getElementById('syncView'); if (!v) return;
    if (!document.getElementById('syncTopX')) { const b = document.createElement('button'); b.type = 'button'; b.id = 'syncTopX'; b.className = 'sync-top-x'; b.textContent = '✕ إغلاق'; b.onclick = syncTopClose; v.appendChild(b); }
    v.classList.add('sync-top'); window.__syncTop = true;
}
function showSyncStatus(opts) {
    if (!IS_ADMIN_PAGE) return;
    const top = !!(opts && opts.top);
    const { tone, head, sub, dups, native } = ssState();
    const u = usageGet(), cw = usageCap('w'), cr = usageCap('r');
    const bar = (label, n, cap) => { const pc = Math.min(100, Math.round(n / Math.max(1, cap) * 100)); return `<div class="ss-use"><div class="ss-ut"><span>${label}</span><b>${n} من ${cap}</b></div><div class="ss-bar"><i class="${pc >= 90 ? 'hi' : pc >= 70 ? 'mid' : ''}" style="width:${pc}%"></i></div></div>`; };
    const nearCap = u.w / Math.max(1, cw) >= .7 || u.r / Math.max(1, cr) >= .7;
    const SRC = { pharmacy_products: 'المواد', pharmacy_stock: 'المخزون', pharmacy_cost: 'التكلفة', pharmacy_purchases: 'الواردات', pharmacy_suppliers: 'المذاخر', pharmacy_ledger: 'الدفتر', pharmacy_invoices: 'الفواتير', pharmacy_expenses: 'المصروفات', pharmacy_counts: 'الجرد', pharmacy_followups: 'المتابعات', pharmacy_moves: 'الحركات', pharmacy_log: 'السجل', pharmacy_backups: 'النسخ الاحتياطية', pharmacy_users: 'المستخدمون', pharmacy: 'الإعدادات', pharmacy_tomb: 'المحذوفات', pharmacy_search_misses: 'طلبات الأطباء', doctor_pages: 'صفحات الأطباء' };
    const topBy = (t) => { const m = usageBy()[t] || {}; return Object.keys(m).sort((a, b) => m[b] - m[a]).slice(0, 5).map(k => `<span>${escapeHtml(SRC[k] || k)}: <b>${fmtNum(m[k])}</b></span>`).join(' · '); };
    const byHtml = (topBy('r') || topBy('w')) ? `<div class="ss-note ss-by">${topBy('r') ? '<div>أكثر القراءات: ' + topBy('r') + '</div>' : ''}${topBy('c') ? '<div>منها قراءة كاملة بعد غياب (فتح بارد): ' + topBy('c') + '</div>' : ''}${topBy('w') ? '<div>أكثر الكتابات: ' + topBy('w') + '</div>' : ''}</div>` : '';
    const capHtml = userRole === 'owner' ? `<div class="ss-cap"><label for="ssCapR">الحد اليومي للقراءات</label><input id="ssCapR" type="number" inputmode="numeric" min="1000" step="1000" value="${cr}" onchange="usageSetCap('r', this.value)"><label for="ssCapW">الحد اليومي للكتابات</label><input id="ssCapW" type="number" inputmode="numeric" min="1000" step="500" value="${cw}" onchange="usageSetCap('w', this.value)"></div><div class="ss-note">حصة Firebase المجانية للمشروع كله 50,000 قراءة و20,000 كتابة يومياً، وهي مشتركة بين كل الأجهزة. يُفضّل أن يكون مجموع حدود الأجهزة أقل منها.</div>` : '';
    const tech = '<div id="ssStore" class="ss-note">جاري فحص مساحة التخزين...</div>' + bar('الكتابات اليوم (هذا الجهاز)', u.w, cw) + bar('القراءات اليوم (هذا الجهاز)', u.r, cr) + byHtml + capHtml + (typeof suPanelHtml === 'function' ? suPanelHtml() : '') +
        (!native && !persistenceOn ? '<div class="ss-note">الحفظ دون إنترنت غير مدعوم في هذا المتصفح، فلا تُحفظ العمليات إن انقطع الاتصال.</div>' : '');
    const html = `<div class="ss-wrap">
        <div class="ss-hero ss-${tone}"><span class="ss-dot"></span><div class="ss-ht"><b>${head}</b><small>${sub}</small></div></div>` +
        (typeof invUnsentHtml === 'function' ? invUnsentHtml() : '') + (typeof invPayWarnHtml === 'function' ? invPayWarnHtml() : '') +
        (dups.length ? `<div class="ss-warn">أرقام فواتير مكررة (أُصدرت من أجهزة مختلفة بدون إنترنت):<br>${dups.map(escapeHtml).join('، ')}</div>` : '') +
        (window.WA ? '<h5 class="ss-h">📲 التبادل عبر واتساب</h5><div id="waHostSs" class="wa-host">' + WA.hostHtml() + '</div>' : '') +
        `<details class="ss-det" ${nearCap ? 'open' : ''}><summary>تفاصيل تقنية</summary>${tech}<div class="ds-bk-b"><button type="button" onclick="flightShow()">سجل النوافذ والماسح</button></div></details><div class="ss-note" id="ssVer"></div></div>`;
    const waM = usagePaused === 'wa';
    const host = document.getElementById('syncBody'); if (!host) return;
    const wasOpen = !!(host.querySelector('.ss-det') && host.querySelector('.ss-det').open);   // تبقى «تفاصيل تقنية» مفتوحة عند إعادة الرسم
    const acts = `<div class="ss-acts"><button type="button" class="dw-btn dw-btn-main" onclick="ssGo()">${waM ? '📲 إرسال المبيعات' : '🔄 مزامنة الآن'}</button><button type="button" class="dw-btn dw-btn-ghost" onclick="netCycle()">إعادة تشغيل الاتصال</button><button type="button" class="dw-btn dw-btn-ghost" onclick="hardRefresh()">⟳ تحديث التطبيق</button></div>`;
    host.innerHTML = (wasOpen ? html.replace('<details class="ss-det" ', '<details class="ss-det" open ') : html) + acts;
    if (top) syncTopOpen(); else if (window.__syncTop) syncTopClose();
    if (!top && (typeof currentView === 'undefined' || currentView !== 'sync')) showView('sync');   // صفحة كاملة بترويسة التطبيق (لا نافذة منبثقة)
    window.__ssOpen = true; clearInterval(ssTimer);
    ssTimer = setInterval(() => { if (currentView !== 'sync' && !window.__syncTop) { clearInterval(ssTimer); window.__ssOpen = false; return; } ssLive(); }, 1500);
    if (window.BigStore) BigStore.diag().then(d => {
        const el = document.getElementById('ssStore'); if (!el) return; const nat = !!(window.Capacitor && Capacitor.isNativePlatform && Capacitor.isNativePlatform()), mb = n => (n / 1048576).toFixed(1), ratio = d.quota ? d.usage / d.quota : 0, lsr = d.lsBytes / d.lsLimit, w = [];
        if (d.persisted === false && !nat) w.push('التخزين غير محمي من المسح التلقائي؛ ثبّت التطبيق على الشاشة الرئيسية.');
        if (ratio > .8) w.push('مساحة المتصفح شبه ممتلئة.'); if (lsr > .7) w.push('الذاكرة الصغيرة (localStorage) شبه ممتلئة.'); if (d.failed) w.push('تعذّر استعمال مخزن القوائم الكبيرة، وتُحفظ في الذاكرة الصغيرة.');
        el.innerHTML = '<div>مساحة التخزين: <b>' + mb(d.usage) + '</b> من <b>' + mb(d.quota) + '</b> ميغابايت</div><div>الذاكرة الصغيرة: <b>' + mb(d.lsBytes) + '</b> من 5 ملايين حرف</div>' + (d.top || []).map(t => '<div dir="ltr">' + t[0] + ' : <b>' + (t[1] / 1e3).toFixed(0) + '</b> K</div>').join('') + (nat ? '' : '<div>الحماية من المسح: <b>' + (d.persisted === true ? 'مفعّلة' : d.persisted === false ? 'غير مفعّلة' : 'غير معروفة') + '</b></div>') + w.map(x => '<div class="ss-warn">' + x + '</div>').join('');
    }).catch(() => { });
    try { const L = JSON.parse(localStorage.getItem('diwanBootLog') || '[]'), el = document.getElementById('ssStore'), hm = performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1048576) : 0;
        if (el && (L.length || hm)) setTimeout(() => { const e2 = document.getElementById('ssStore'); if (!e2 || e2.querySelector('.ss-boot')) return; const sec = n => (n / 1000).toFixed(1), l = L[0]; e2.insertAdjacentHTML('beforeend', '<div class="ss-boot">آخر تحميل للفواتير: <b>' + (l ? fmtNum(l.n) + ' فاتورة خلال ' + sec(l.loadMs + l.sigMs) + ' ثانية' : '—') + '</b>' + (L.length > 1 ? ' • المتوسط: <b>' + sec(L.reduce((a, x) => a + x.loadMs + x.sigMs, 0) / L.length) + '</b> ثانية' : '') + (hm ? ' • ذاكرة التطبيق: <b>' + hm + '</b> ميغابايت' : '') + '</div>'); }, 400); } catch (e) { /* تجاهل */ }
    appVersionTxt().then(v => { const el = document.getElementById('ssVer'); if (el) el.textContent = 'رقم نسخة التطبيق: ' + (v || 'غير معروف'); }).catch(() => { });
}
async function netCycle() {
    if (!isFirebaseReady || !db) return;
    const h = Prog.start('إعادة تشغيل الاتصال', { text: 'جاري قطع الاتصال...' });
    try {
        await db.disableNetwork(); h.set(null, 'جاري إعادة الاتصال...');
        if (usagePaused === 'cap' || usagePaused === 'lan' || usagePaused === 'wa') { await db.enableNetwork(); h.fail('الاتصال موقوف عمداً', 'السبب: وضع الإيقاف الحالي. غيّره من صفحة الحالة.'); return; }
        await usageResume(); h.set(null, 'بانتظار تأكيد السحابة...');
        await Promise.race([db.waitForPendingWrites(), new Promise((_, rej) => setTimeout(() => rej(new Error('مهلة')), 20000))]);
        markSynced(); syncRefresh(); h.ok('وصلت كل العمليات إلى السحابة');
    } catch (e) {
        if (e && /INTERNAL ASSERTION/i.test(e.message || '')) {   // حالة داخلية تالفة في مكتبة Firestore: لا علاج إلا بإعادة تشغيل التطبيق
            const op = oldestPend(), onlyDoc = op && /pharmacy\/doctor/.test(op.src || '') && pendMeta.size === 1;
            if (onlyDoc) { try { localStorage.setItem('diwanClearQ', '1'); } catch (x) { /* تجاهل */ } }   // العالق وثيقة صفحة الطبيب فقط وتُعاد توليدها تلقائياً: نمسح الطابور
            h.fail('حالة الاتصال تالفة', 'سيُعاد تشغيل التطبيق الآن لإصلاحها.'); setTimeout(() => location.reload(), 1500); return;
        }
        syncRefresh(); h.fail('لم تؤكد السحابة الاستلام بعد', (e && e.message === 'مهلة') ? 'تحقق من الإنترنت، أو أن الحصة اليومية للخدمة لم تنتهِ (تتجدد 11 صباحاً بتوقيت بغداد).' : (e && e.message)); }
}
function ssGo() { if (usagePaused === 'wa' && window.WA) WA.exportSales(); else syncNow(); }
document.addEventListener('click', e => { if (IS_ADMIN_PAGE && e.target && e.target.closest && e.target.closest('.brand-logo')) showSyncStatus({ top: !!e.target.closest('#p2Ov, .p2-ov, .pos-ov, .cn-ov, .lg-ov, [id$="Ov"]') }); });   // داخل النوافذ الكاملة (البيع السريع...) تُفتح شاشة المزامنة فوقها

// ===== بوّابة القراءة من السحابة: القراءات الكاملة (واردات، دفتر، فواتير...) تُجرى مرة كل مدة بدل كل فتح شاشة =====
// التخزين المحلي هو المرجع، والسحابة تُقرأ فقط عند انتهاء المدة أو طلب مزامنة يدوي أو إذا كانت النسخة المحلية فارغة.
window.__forceCloud = 0;
function cloudClaim(key, ttlMin, haveLocal) {
    if (window.__forceCloud || !haveLocal) { try { localStorage.setItem('diwanLd_' + key, String(Date.now())); } catch (e) { /* تجاهل */ } return true; }
    let t = 0; try { t = +localStorage.getItem('diwanLd_' + key) || 0; } catch (e) { /* تجاهل */ }
    if (Date.now() - t < ttlMin * 60000) return false;
    try { localStorage.setItem('diwanLd_' + key, String(Date.now())); } catch (e) { /* تجاهل */ }
    return true;
}
function cloudRelease(key) { try { localStorage.removeItem('diwanLd_' + key); } catch (e) { /* تجاهل */ } }
async function withForceCloud(fn, full) { window.__forceCloud++; if (full) window.__forceFull = (window.__forceFull || 0) + 1; try { return await fn(); } finally { window.__forceCloud = Math.max(0, window.__forceCloud - 1); if (full) window.__forceFull = Math.max(0, (window.__forceFull || 1) - 1); } }

// ===== عدّاد استهلاك محلي + حد يومي لكل جهاز (تقريبي): يمنع حرق الحصة المجانية =====
// عند بلوغ الحد يُقطع الاتصال بالسحابة (الكتابات تبقى محفوظة على الجهاز وتُرسل عند الاستئناف).
const USAGE_DEFAULT = { w: 3000, r: 25000 };
let usagePaused = '';            // سبب التوقف: '' | 'cap' | 'absence'
function usageDayKey() { return new Date(Date.now() - 8 * 3600e3).toISOString().slice(0, 10); }   // تتجدد الحصة منتصف الليل بتوقيت المحيط الهادئ
function usageGet() {
    let u = null; try { u = JSON.parse(localStorage.getItem('diwanUsage') || 'null'); } catch (e) { /* تجاهل */ }
    const k = usageDayKey();
    if (!u || u.d !== k) u = { d: k, w: 0, r: 0, p: '' };
    return u;
}
function usageBonus(t) { try { const b = JSON.parse(localStorage.getItem('diwanBonus') || 'null'); return b && b.d === usageDayKey() ? (b[t] || 0) : 0; } catch (e) { return 0; } }
function usageGrant(r, w) { try { const k = usageDayKey(), b = JSON.parse(localStorage.getItem('diwanBonus') || 'null'); const x = b && b.d === k ? b : { d: k, r: 0, w: 0 }; x.r += r; x.w += w; localStorage.setItem('diwanBonus', JSON.stringify(x)); } catch (e) { /* تجاهل */ } }   // سماح إضافي لليوم الحالي فقط عند الاستئناف اليدوي
function usageCap(t) { let v = 0; try { v = parseInt(localStorage.getItem('diwanCap_' + t), 10); } catch (e) { /* تجاهل */ } return (v > 0 ? v : USAGE_DEFAULT[t]) + usageBonus(t); }
let _usSaveAt = 0, _usMem = null;
let _usBy = null, _usBySave = 0;
function usageBy() {   // تفصيل الاستهلاك اليومي حسب المصدر (اسم المجموعة)
    const k = usageDayKey();
    if (!_usBy || _usBy.d !== k) { try { _usBy = JSON.parse(localStorage.getItem('diwanUsageBy') || 'null'); } catch (e) { _usBy = null; } if (!_usBy || _usBy.d !== k) _usBy = { d: k, r: {}, w: {} }; }
    return _usBy;
}
function usageSetCap(t, v) {
    const n = Math.round(Number(v)); if (!(n >= 1000)) { Swal.fire({ icon: 'warning', title: 'قيمة غير صالحة', text: 'أدخل رقماً لا يقل عن 1000.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    try { localStorage.setItem('diwanCap_' + t, String(n)); } catch (e) { /* تجاهل */ }
    const u = usageGet(); if (usagePaused === 'cap' && u.r < usageCap('r') && u.w < usageCap('w')) usageResume();
    showSyncStatus();
}
function usageAdd(t, n, src, cold) {
    if (!n) return;
    try { const by = usageBy(), m = by[t] || (by[t] = {}), s = src || 'أخرى'; m[s] = (m[s] || 0) + n; if (cold) { const c = by.c || (by.c = {}); c[s] = (c[s] || 0) + n; } if (Date.now() - _usBySave > 3000) { _usBySave = Date.now(); localStorage.setItem('diwanUsageBy', JSON.stringify(by)); } } catch (e) { /* تجاهل */ }
    const u = _usMem && _usMem.d === usageDayKey() ? _usMem : (_usMem = usageGet());
    u[t] += n;
    if (t === 'w') { window.__abDirty = 1; if (typeof abDirty === 'function') abDirty(); }   // تغيّرت البيانات: تُحفظ نسخة تلقائية بعد قليل
    if (Date.now() - _usSaveAt > 2000) { _usSaveAt = Date.now(); try { localStorage.setItem('diwanUsage', JSON.stringify(u)); } catch (e) { /* تجاهل */ } }
    if (!usagePaused && u[t] >= usageCap(t)) usagePause('cap', t);
}
async function usagePause(why, t) {
    usagePaused = why;
    try { if (db) await db.disableNetwork(); } catch (e) { /* تجاهل */ }
    const u = usageGet(); u.p = why; try { localStorage.setItem('diwanUsage', JSON.stringify(u)); } catch (e) { /* تجاهل */ }
    syncRefresh();
    if (why === 'cap') { try { Swal.fire({ icon: 'warning', title: 'بلغ هذا الجهاز حدّه اليومي', html: 'تم إيقاف الإرسال والاستقبال مؤقتاً لحماية الحصة المجانية.<br>يستمر العمل على الجهاز، وتبقى التعديلات محفوظة وتُرسل عند الاستئناف.<br>الاستئناف تلقائي مع تجدد الحصة، أو يدوياً من «حالة المزامنة».', confirmButtonText: 'حسناً', confirmButtonColor: '#0f1c38' }); } catch (e) { /* تجاهل */ } }
}
async function usageResume() {
    usagePaused = ''; const u = usageGet(); u.p = ''; try { localStorage.setItem('diwanUsage', JSON.stringify(u)); } catch (e) { /* تجاهل */ }
    try { if (db) await db.enableNetwork(); } catch (e) { /* تجاهل */ }
    syncRefresh();
}
function installUsage() {
    if (window.__usInstalled || !window.firebase || !firebase.firestore) return;
    window.__usInstalled = true;
    const F = firebase.firestore;
    const wrapW = (proto, names, per) => { if (!proto) return; names.forEach(n => { const o = proto[n]; if (typeof o !== 'function') return; proto[n] = function () { try { per.call(this, n, arguments); } catch (e) { /* تجاهل */ } return o.apply(this, arguments); }; }); };
    wrapW(F.DocumentReference && F.DocumentReference.prototype, ['set', 'update', 'delete'], function (n) { window.__wLast = n + ' ' + (this.parent ? this.parent.id : '') + '/' + (this.id || ''); usageAdd('w', 1, this.parent && this.parent.id); });
    wrapW(F.CollectionReference && F.CollectionReference.prototype, ['add'], () => usageAdd('w', 1));
    const WB = F.WriteBatch && F.WriteBatch.prototype;
    wrapW(WB, ['set', 'update', 'delete'], function (n, a) { this.__n = (this.__n || 0) + 1; const c = (a && a[0] && a[0].parent && a[0].parent.id) || 'أخرى'; this.__c = this.__c || {}; this.__c[c] = (this.__c[c] || 0) + 1; });
    wrapW(WB, ['commit'], function () { const c = this.__c || {}, ks = Object.keys(c); window.__wLast = 'commit ' + ks.map(k => k + ':' + c[k]).join(', '); if (ks.length) ks.forEach(k => usageAdd('w', c[k], k)); else usageAdd('w', this.__n || 1); this.__n = 0; this.__c = {}; });
    // القراءات «الباردة»: بعد غياب أكثر من 25 دقيقة (تطبيق بالخلفية أو شاشة مقفلة) يعيد Firestore قراءة كل مستندات المستمع من الخادم
    // ويفوترها كلها، بينما docChanges() تعدّ المتغيّر فقط قياساً بالكاش. فنحتسب أول لقطة من الخادم بعد الغياب بحجمها الكامل.
    const COLD_MS = 25 * 60000, AK = 'diwanAlive'; let coldEpoch = 0, startCold = false;
    try { const last = +localStorage.getItem(AK) || 0; startCold = !last || Date.now() - last > COLD_MS; } catch (e) { startCold = true; }
    if (startCold) coldEpoch = 1;
    let aliveAt = Date.now(); const coldSeen = {};
    const beat = () => { aliveAt = Date.now(); try { localStorage.setItem(AK, String(aliveAt)); } catch (e) { /* تجاهل */ } };
    beat(); setInterval(beat, 30000);
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') { try { localStorage.setItem('diwanUsageBy', JSON.stringify(usageBy())); localStorage.setItem('diwanUsage', JSON.stringify(_usMem || usageGet())); } catch (e) { /* تجاهل */ } } });   // حفظ العدّاد عند إخفاء الصفحة (يُحفظ كل 3 ثوانٍ فقط خلال العمل)
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') { if (Date.now() - aliveAt > COLD_MS) coldEpoch++; beat(); } });
    const isCold = src => { const s = coldSeen[src] === undefined ? (startCold ? 0 : coldEpoch) : coldSeen[src]; coldSeen[src] = coldEpoch; return s < coldEpoch; };
    const srcOf = s => (s.docs && s.docs[0] && s.docs[0].ref && s.docs[0].ref.parent && s.docs[0].ref.parent.id) || (s.ref && s.ref.parent && s.ref.parent.id) || (s.query && s.query._query && s.query._query.path && s.query._query.path.canonicalString && s.query._query.path.canonicalString()) || 'أخرى';
    const cnt = (s, live) => { try { if (s && !(s.metadata && s.metadata.fromCache)) { const src = srcOf(s);
        if (live && typeof s.docChanges === 'function') { const cold = isCold(src); usageAdd('r', cold ? Math.max(1, s.size || 0) : Math.max(1, s.docChanges().length), src, cold); }
        else usageAdd('r', typeof s.size === 'number' ? Math.max(1, s.size) : 1, src); } } catch (e) { /* تجاهل */ } };
    const wrapSnap = proto => {
        if (!proto || typeof proto.onSnapshot !== 'function') return; const o = proto.onSnapshot;
        proto.onSnapshot = function () {
            const a = Array.prototype.slice.call(arguments); const i = a.findIndex(x => typeof x === 'function');
            if (i >= 0) { const f = a[i]; a[i] = function (s) { cnt(s, true); return f.apply(this, arguments); }; }
            else { const k = a.findIndex(x => x && typeof x === 'object' && typeof x.next === 'function'); if (k >= 0) { const ob = a[k]; a[k] = { next: function (s) { cnt(s, true); return ob.next.apply(ob, arguments); }, error: ob.error && ob.error.bind(ob), complete: ob.complete && ob.complete.bind(ob) }; } }
            return o.apply(this, a);
        };
    };
    setInterval(() => { if (usagePaused === 'cap') { const u = usageGet(); if (u.w < usageCap('w') && u.r < usageCap('r')) usageResume(); } }, 600000);   // استئناف تلقائي عند تجدد الحصة
    wrapSnap(F.Query && F.Query.prototype); wrapSnap(F.DocumentReference && F.DocumentReference.prototype);
    [F.Query && F.Query.prototype, F.DocumentReference && F.DocumentReference.prototype].forEach(proto => { if (!proto || typeof proto.get !== 'function') return; const o = proto.get; proto.get = function () { const r = o.apply(this, arguments); try { if (r && r.then) r.then(x => cnt(x, false), () => { }); } catch (e) { /* تجاهل */ } return r; }; });
}
// غياب طويل: قد توجد كتابات كثيرة معلّقة، فلا تُرسل تلقائياً قبل موافقة المستخدم
async function usageAbsenceGuard() {
    try {
        const u = usageGet();
        if (u.p === 'cap') { usagePaused = 'cap'; try { await db.disableNetwork(); } catch (e) { /* تجاهل */ } syncRefresh(); return; }
        if (localStorage.getItem('diwanWaMode') === '1') { usagePaused = 'wa'; try { await db.disableNetwork(); } catch (e) { /* تجاهل */ } syncRefresh(); return; }   // وضع واتساب: لا اتصال بالسحابة
        if (localStorage.getItem('diwanLanMode') === 'lan') { usagePaused = 'lan'; try { await db.disableNetwork(); } catch (e) { /* تجاهل */ } syncRefresh(); return; }   // المزامنة عبر الحاسوب مفعّلة: لا اتصال بالسحابة
        if (!lastSyncAt || recvOnly()) return;
        const hrs = (Date.now() - new Date(lastSyncAt).getTime()) / 3600e3;
        if (hrs < 24) return;
        await db.disableNetwork(); usagePaused = 'absence'; syncRefresh();
        let snz = 0; try { snz = parseInt(localStorage.getItem('diwanAbsSnooze')) || 0; } catch (e) { /* تجاهل */ }
        if (Date.now() - snz < 24 * 3600e3) return;   // اختار «لاحقاً» خلال آخر 24 ساعة: يبقى الإرسال موقوفاً دون إعادة السؤال
        const days = Math.floor(hrs / 24);
        const r = await Swal.fire({ icon: 'question', title: 'غياب عن السحابة منذ ' + (days === 1 ? 'يوم واحد' : days === 2 ? 'يومين' : days + (days > 10 ? ' يوماً' : ' أيام')), html: 'قد توجد تعديلات محفوظة على هذا الجهاز بانتظار الإرسال.<br>أُوقف الإرسال مؤقتاً حتى لا تُرسل دفعة واحدة تستهلك الحصة المجانية.', showCancelButton: true, confirmButtonText: 'إرسال الآن', cancelButtonText: 'لاحقاً', confirmButtonColor: '#0f1c38', allowOutsideClick: false });
        if (r.isConfirmed) { await usageResume(); markSynced(); } else { try { localStorage.setItem('diwanAbsSnooze', String(Date.now())); } catch (e) { /* تجاهل */ } }
    } catch (e) { /* تجاهل */ }
}

// ===== وضع «الاستقبال فقط» لبرنامج الحاسبة: تُقرأ البيانات من السحابة ولا يُكتب إليها شيء =====
function recvOnly() { try { return !!(window.diwanDesktop && window.diwanDesktop.isDesktop) && localStorage.getItem('diwanRecvOnly') !== '0'; } catch (e) { return false; } }
let _roToastAt = 0;
function installRecvOnly() {
    if (window.__roInstalled || !window.firebase || !firebase.firestore) return;
    window.__roInstalled = true;
    // الإشعار يظهر فقط إن كان الصيدلي هو من ضغط أو كتب قبل لحظات (محاولة حفظ مقصودة)؛ المحاولات الخلفية (مزامنة، صيانة، تعلّم البحث) ترفض بصمت
    let _lastGesture = 0; ['pointerdown', 'keydown'].forEach(ev => document.addEventListener(ev, () => { _lastGesture = Date.now(); }, true));
    const F = firebase.firestore, deny = () => {
        if (Date.now() - _lastGesture < 1500 && Date.now() - _roToastAt > 6000) { _roToastAt = Date.now(); try { Swal.fire({ icon: 'info', title: 'الحاسبة في وضع الاستقبال فقط', text: 'لا يمكن حفظ تعديلات من هذا البرنامج. أجرِ التعديل من الهاتف أو أوقف الوضع من الصفحة الرئيسية.', toast: true, position: 'bottom', showConfirmButton: false, timer: 3500 }); } catch (e) { /* تجاهل */ } }
        const err = new Error('وضع الاستقبال فقط: الكتابة إلى السحابة معطّلة في هذا البرنامج'); err.code = 'receive-only'; return Promise.reject(err);
    };
    const wrap = (proto, names) => { if (!proto) return; names.forEach(n => { const o = proto[n]; if (typeof o !== 'function') return; proto[n] = function () { return recvOnly() ? deny() : o.apply(this, arguments); }; }); };
    wrap(F.DocumentReference && F.DocumentReference.prototype, ['set', 'update', 'delete']);
    wrap(F.CollectionReference && F.CollectionReference.prototype, ['add']);
    wrap(F.WriteBatch && F.WriteBatch.prototype, ['commit']);
    if (F.Firestore && F.Firestore.prototype && F.Firestore.prototype.runTransaction) { const o = F.Firestore.prototype.runTransaction; F.Firestore.prototype.runTransaction = function () { if (recvOnly()) return deny(); return o.apply(this, arguments); }; }
}

let _prodLegacyOn = false;
function startProductsLegacy() {   // النمط الكامل القديم: مستمع على كل مستندات pharmacy_products (يُعاد قراءتها كلها بعد كل غياب طويل)
    if (_prodLegacyOn || !db) return; _prodLegacyOn = true;
    db.collection('pharmacy_products').onSnapshot(snapshot => {
        if (!snapshot.empty) {
            cloudPub = [];
            snapshot.forEach(doc => { cloudPub.push(doc.data()); });
            scheduleRebuild(true);   // ✅ إعادة البناء مرة واحدة، ثم يُفتح المنتج المشارك إن وُجد
            setSyncText("☁️ متزامن");
        }
    }, err => {
        console.error("Cloud Sync Error:", err);
        setSyncText("⚠️ خطأ مزامنة");
    });
}
function initSu() {   // المزامنة الموفِّرة للقراءات (susync.js)
    if (window.SU || typeof makeSu !== 'function' || !IS_ADMIN_PAGE) return;
    const F = firebase.firestore;
    window.SU = makeSu({
        db: () => db, F, ls: localStorage, now: () => trustedNow(), uid: () => (currentUser && currentUser.uid) || '',
        products: () => products, STOCK_FIELDS, COST_FIELDS,
        getStock: () => stockMap, getCost: () => costMap,
        setPub: a => { cloudPub = a; }, setStockReady: () => { stockReady = true; }, isStockReady: () => stockReady,
        setSetupMode: v => { setupMode = !!v; }, setCostSplit: v => { costSplitOn = !!v; },
        rebuild: share => { if (cloudPub.length) scheduleRebuild(share); },
        legacyStart: kind => { if (kind === 'pub') startProductsLegacy(); else if (kind === 'stock') startStockListener(); else startCostListener(); },
        prog: t => (typeof Prog !== 'undefined' ? Prog.start(t, { text: 'جاري التحميل...' }) : null),
        grantWrites: n => usageGrant(0, n), log: (...a) => console.warn(...a),
        onFlagChange: on => { try { Swal.fire({ icon: 'info', title: on ? 'فُعّلت المزامنة الموفِّرة للقراءات' : 'أُوقفت المزامنة الموفِّرة للقراءات', text: 'أغلق التطبيق وافتحه من جديد ليُطبَّق التغيير.', toast: true, position: 'bottom', showConfirmButton: false, timer: 5000 }); } catch (e) { /* تجاهل */ } }
    });
    SU.installStamp(F);
    // مطابقة كاملة كل 48 ساعة تعالج أي مستند فاته الختم (جهاز بنسخة قديمة مثلاً) أو حذفٌ لم يُسجَّل
    const recon = () => { try { if (SU.needRecon() && navigator.onLine && !usagePaused && document.visibilityState === 'visible') { const h = Prog.start('تحديث الأصناف الدوري', { text: 'جاري القراءة من السحابة...' }); SU.reconcile(h).catch(() => h.fail('تعذر التحديث')); } } catch (e) { /* تجاهل */ } };
    try { if (!localStorage.getItem('diwanSuFix947')) { localStorage.setItem('diwanSuFix947', '1'); localStorage.setItem('diwanSuFull', '0'); } } catch (e) { /* تجاهل */ }   // مرة واحدة: مطابقة كاملة تُرجع أي مادة اختفت بسبب خلل الحذف الوهمي
    setTimeout(recon, 20000); setInterval(recon, 6 * 3600e3);
}
async function initFirebase() {
    if (!firebaseConfig.apiKey || firebaseConfig.apiKey === "PUT_YOUR_API_KEY_HERE") {
        setSyncText("💾 محلي");
        setTimeout(() => { if (typeof onAdminAuth === 'function') onAdminAuth(null); }, 400);
        return;
    }
    try {
        if (!firebase.apps.length) {
            firebase.initializeApp(firebaseConfig);
        }
        auth = firebase.auth();
        db = firebase.firestore();
        try { db.settings({ experimentalAutoDetectLongPolling: true, merge: true }); } catch (e) { console.warn('settings:', e && e.message); }   // شبكات/مزوّدات تعطّل قناة البث فتعلق الكتابات: يتحول تلقائياً إلى الاستعلام الدوري
        isFirebaseReady = true;
        installUsage();
        try { initSu(); } catch (e) { console.warn('SU:', e && e.message); }
        if (recvOnly()) {
            installRecvOnly();
            try { if (localStorage.getItem('diwanRecvClean') !== '1') { await db.clearPersistence(); localStorage.setItem('diwanRecvClean', '1'); } } catch (e) { console.warn('clearPersistence:', e && e.code); }   // مسح طابور الكتابات القديم العالق مرة واحدة
        }
        try { if (localStorage.getItem('diwanClearQ') === '1') { localStorage.removeItem('diwanClearQ'); await db.clearPersistence(); } } catch (e) { console.warn('clearQ:', e && e.code); }   // مسح طابور الكتابات العالق (يُطلب من إعادة تشغيل الاتصال)
        try { await db.enablePersistence({ synchronizeTabs: true }); persistenceOn = true; } catch (e) { persistenceOn = false; console.warn('Offline persistence:', e && e.code); }
        syncRefresh();
        usageAbsenceGuard();

        // الفرض الصارم لبقاء تسجيل الدخول دائماً
        await auth.setPersistence(firebase.auth.Auth.Persistence.LOCAL);

        if (IS_ADMIN_PAGE) auth.onAuthStateChanged(async (user) => {
            currentUser = user;
            const authBtn = document.getElementById('authBtn');
            if (user) {
                if (typeof resolveRole === 'function' && !(await resolveRole(user))) return;   // مستخدم غير مسموح: خرج تلقائياً
                document.body.classList.add('admin-mode');
                if (typeof applyRoleUI === 'function') applyRoleUI();
                authBtn.innerHTML = ICONS.lock;
                authBtn.title = 'خروج الصيدلي';
                
                // فحص ما إذا كانت قاعدة منتجات السحابة فارغة لرفع الـ 166 منتجاً لأول مرة
                try {
                    const snap = await db.collection('pharmacy_products').limit(1).get({ source: 'server' });   // من الخادم فقط: نسخة الكاش الفارغة (جهاز جديد أو شبكة ضعيفة) لا تعني أن السحابة فارغة، وإلا رُفعت المواد الافتراضية فوق البيانات الحقيقية
                    if (snap.empty && products.length > 0 && navigator.onLine && userRole === 'owner') pushToCloud(false);
                } catch (e) { /* بدون اتصال: نكمل من النسخة المحلية */ }
                if (can('stockView') || can('sell')) startStockListener();
                if (userRole === 'owner' || can('scanCost')) startCostListener();
                try { if (window.SU) SU.afterAuth(); } catch (e) { /* تجاهل */ }
                checkPending();
                if (userRole === 'owner') setTimeout(() => { if (typeof syncLocalRecords === 'function') syncLocalRecords(true).catch(() => {}); }, 4000);
                if (userRole === 'owner') setTimeout(autoMaintenance, 9000);   // نسخة احتياطية أسبوعية + تنظيف السلة والسجل
            } else {
                document.body.classList.remove('admin-mode', 'role-staff');
                userRole = 'staff'; userPerms = {}; userName = '';
                authBtn.innerHTML = ICONS.user;
                authBtn.title = 'دخول الصيدلي';
                stopStockListener();
                if (cloudPub.length) { rebuildProducts(); renderAll(); }
            }
            if (currentOpenId) openSheet(currentOpenId);
            if (typeof onAdminAuth === 'function') onAdminAuth(user);
        });

        // 1. مراقبة الأقسام والتصنيفات من السحابة
        db.collection('pharmacy').doc('metadata').onSnapshot(doc => {
            if (doc.exists) {
                const data = doc.data();
                if (data.departments) departments = data.departments;
                if (data.subCategories) subCategories = data.subCategories;
                if (data.deptSubs && typeof data.deptSubs === 'object') deptSubs = data.deptSubs;
                if (data.taxLegacy && Array.isArray(data.taxLegacy.d) && Array.isArray(data.taxLegacy.c)) taxLegacy = data.taxLegacy;
                if (data.learn && typeof learnImport === 'function') learnImport(data.learn, learnPending());
                if (data.scan && typeof scImport === 'function') scImport(data.scan);
                if (data.invMeta && typeof invMetaImport === 'function') invMetaImport(data.invMeta); else if (!data.invMeta && typeof invMetaSeed === 'function') invMetaSeed();
                if (typeof data.lowStockThreshold === 'number') lowStockThreshold = data.lowStockThreshold;
                if (Array.isArray(data.alertMonths) && data.alertMonths.length === 3) alertMonths = data.alertMonths;
                if (data.pricingCfg) pricingCfg = normPricingCfg(data.pricingCfg);
                /* قائمة الأنواع القديمة مُلغاة */
                if (data.formCfg && typeof formCfgImport === 'function') formCfgImport(data.formCfg);
                saveLocal();
                renderAll();
            }
        }, err => { console.warn('metadata listener:', err && err.message); try { setSyncText('⚠️ تعذّرت مزامنة الأقسام'); } catch (e) { /* تجاهل */ } });

        // 2. مراقبة المنتجات والصور من السحابة (تحديث فوري لكل الأجهزة)
        if (window.SU && SU.on()) SU.startProducts(); else startProductsLegacy();
    } catch (e) {
        console.warn("Firebase Error:", e);
    }
}

// نسخة المواد الكاملة على الجهاز: تُكتب بعد ثانية من آخر تغيير (بدل كل حفظ)، وفوراً عند إغلاق الصفحة أو إخفائها حتى لا يضيع شيء
let _plTimer = 0, _plLast = '';
function flushProductsLocal() {
    if (_plTimer) { clearTimeout(_plTimer); _plTimer = 0; }
    let js = ''; try { js = JSON.stringify(products); } catch (e) { return; }
    if (js === _plLast && localStorage.getItem('diwanProducts') != null) return;   // لم يتغير شيء منذ آخر حفظ ناجح: لا نعيد كتابة ~1.3 ميغا بالذاكرتين
    let mp = Promise.resolve(false); try { if (window.BigStore) mp = BigStore.mirror('diwanProducts', js); } catch (e) { /* تجاهل */ }   // نسخة احتياطية في IndexedDB تنجو من امتلاء localStorage
    try { localStorage.setItem('diwanProducts', js); _plLast = js; try { if (window.SU) SU.commit(); } catch (e2) { /* تجاهل */ } }
    catch (e) {   // ذاكرة ممتلئة: نقرأ من السحابة، ولا نمسح النسخة المحلية القديمة إلا بعد التأكد أن النسخة الاحتياطية (IndexedDB) حُفظت
        try { if (window.SU) SU.invalidate(); } catch (e2) { /* تجاهل */ }
        Promise.resolve(mp).then(ok => { if (ok) { try { localStorage.removeItem('diwanProducts'); } catch (e3) { /* تجاهل */ } } }).catch(() => { });
    }
}
// استرجاع المواد من النسخة الاحتياطية إذا غابت من localStorage (امتلأت الذاكرة أو مُسحت): يعمل التطبيق دون إنترنت ويصحّحه الفرق من السحابة لاحقاً
window.addEventListener('load', async function productsRestore() {   // بعد تحميل كل الملفات (bigstore.js يُحمَّل بعد data.js)
    try {
        if (localStorage.getItem('diwanProducts') || !window.BigStore) return; await window.bigReady;
        const js = await BigStore.mirrorGet('diwanProducts'); if (!js || (typeof products !== 'undefined' && products !== defaultProducts && products.length > defaultProducts.length)) return;
        const arr = JSON.parse(js); if (!Array.isArray(arr) || !arr.length) return;
        products = arr; try { renderAll(); } catch (e) { /* تجاهل */ }
    } catch (e) { /* تجاهل */ }
});
function saveProductsLocalSoon() { if (_plTimer) clearTimeout(_plTimer); _plTimer = setTimeout(flushProductsLocal, 1000); }
['pagehide', 'beforeunload'].forEach(ev => window.addEventListener(ev, () => { if (_plTimer) flushProductsLocal(); }));
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden' && _plTimer) flushProductsLocal(); });
// ختم «آخر تعديل للمعلومات والأسعار» لكل مادة (metaUpdatedAt): يتغيّر فقط عند تعديل الاسم أو السعر أو الباركود أو القسم أو الصورة...
// ولا يتأثر أبداً بالبيع أو الجرد أو الكميات (حقول المخزون مستثناة من البصمة). يُستعمل عند استيراد ملفات واتساب حتى لا تغلب نسخة أقدم نسخة أحدث.
const _msSig = new Map(), _msMu = new Map();
function stampMeta() {
    try {
        const now = Date.now();
        for (let i = 0; i < products.length; i++) {
            const p = products[i], o = {};
            for (const k in p) { if (k.charAt(0) === '_' || k === 'metaUpdatedAt' || k === 'inStock' || k === 'dlim' || STOCK_FIELDS.indexOf(k) >= 0) continue; o[k] = p[k]; }
            const sig = JSON.stringify(o), prevSig = _msSig.get(p.id);
            if (prevSig === undefined) { _msSig.set(p.id, sig); _msMu.set(p.id, p.metaUpdatedAt); continue; }
            if (prevSig !== sig) {
                // تغيّرت المعلومات: إن جاء الختم معها (من السحابة أو من ملف) نقبله، وإلا فهو تعديل محلي فنختمه بالوقت الحالي
                if (!window.__waImporting && p.metaUpdatedAt === _msMu.get(p.id)) p.metaUpdatedAt = now;   // أثناء استيراد ملف لا نختم (يحمل ختمه)
                _msSig.set(p.id, sig); _msMu.set(p.id, p.metaUpdatedAt);
            } else if (p.metaUpdatedAt !== _msMu.get(p.id)) _msMu.set(p.id, p.metaUpdatedAt);
        }
    } catch (e) { /* تجاهل */ }
    // ختم آخر تعديل للإعدادات العامة (أقسام وأنواع وتسعير...) لحماية الأحدث من ملف أقدم
    try {
        const I = window.LAN && window.LAN._i;
        if (I && I.cfgNow) {
            const cs = JSON.stringify(I.cfgNow());
            if (window.__cfgSig === undefined) window.__cfgSig = cs;
            else if (window.__cfgSig !== cs) { window.__cfgSig = cs; if (!window.__waImporting) localStorage.setItem('diwanCfgAt', String(Date.now())); }
        }
    } catch (e) { /* تجاهل */ }
}
function saveLocal() {
    try { stampMeta(); } catch (e) { /* تجاهل */ }
    let lsBad = false;   // كل مفتاح يُكتب على حدة: فشل واحد لا يوقف الباقي ولا يمسح نسخة المواد
    const put1 = (k, f) => { try { localStorage.setItem(k, f()); } catch (e) { lsBad = true; } };
    put1('diwanDepts', () => JSON.stringify(departments));
    put1('diwanSubCats', () => JSON.stringify(subCategories));
    put1('diwanDeptSubs', () => JSON.stringify(deptSubs));
    put1('diwanTaxLegacy', () => JSON.stringify(taxLegacy));
    put1('diwanLowThreshold', () => String(lowStockThreshold));
    put1('diwanAlertMonths', () => JSON.stringify(alertMonths));
    put1('diwanPricing', () => JSON.stringify(pricingCfg));
    put1('diwanSubTypes', () => JSON.stringify(subTypes));
    if (typeof formCfg !== 'undefined') put1('diwanFormCfg', () => JSON.stringify(formCfg));
    saveProductsLocalSoon();   // نسخة المواد لها مسارها الخاص (IndexedDB أولاً ثم localStorage)
    if (lsBad) { try { if (window.SU) SU.invalidate(); } catch (e2) { /* تجاهل */ } }
}

// 2. دالة حفظ المنتج الواحد في Firebase (خفيفة وسريعة جداً لأنها تحفظ الرابط فقط)
async function saveSingleProductToCloud(product) {
    saveLocal();
    if (isFirebaseReady && currentUser && !writesAllowed()) return false;
    
    if (!isFirebaseReady || !currentUser) {
        await Swal.fire({
            icon: 'error',
            title: 'أنت غير مسجل الدخول!',
            text: 'اضغط على أيقونة الصيدلي (👤) في الأعلى وسجل الدخول أولاً ليتم الحفظ في الإنترنت.',
            confirmButtonColor: '#0f1c38',
            confirmButtonText: 'حسناً'
        });
        return false;
    }
    setSyncText("⏳ جاري الحفظ...");
    
    try {
        const wb = db.batch();
        writeProductBatch(wb, product);
        await fsCommit(wb);
        syncStockLocal([product]);
        setSyncText("☁️ تم الحفظ");
        return true;
    } catch (err) {
        setSyncText("❌ فشل الحفظ");
        await Swal.fire({
            icon: 'error',
            title: 'خطأ في السحابة',
            text: err.message,
            confirmButtonColor: '#0f1c38'
        });
        return false;
    }
}
// دالة حفظ الأقسام والتصنيفات (أو الرفع التأسيسي الأول)
async function pushToCloud(onlyMetadata = false, strict = false) {
    saveLocal();
    if (isFirebaseReady && currentUser && !writesAllowed()) return;
    if (isFirebaseReady && currentUser) {
        setSyncText("⏳ جاري الحفظ...");
        try {
            await fsSet(db.collection('pharmacy').doc('metadata'), {
                departments,
                subCategories,
                deptSubs,
                taxLegacy,
                learn: typeof learnExport === 'function' ? learnExport() : {},
                lowStockThreshold,
                alertMonths,
                pricingCfg,
                subTypes,
                formCfg: typeof formCfg !== 'undefined' ? formCfg : null,
                updatedAt: new Date().toISOString()
            }, { merge: true });   // دمج: لا يمسح حقولاً كتبتها أجزاء أخرى (المسح الضوئي مثلاً)

            if (!onlyMetadata) {
                const PO = Prog.open('جاري رفع الأصناف للسحابة');
                try {
                    for (let i = 0; i < products.length; i += 20) {
                        const batch = db.batch();
                        const chunk = products.slice(i, i + 20);
                        chunk.forEach(p => {
                            writeProductBatch(batch, p);
                        });
                        await fsCommit(batch);
                        progTick(Math.min(i + 20, products.length), products.length, 'رُفع ' + fmtNum(Math.min(i + 20, products.length)) + ' من ' + fmtNum(products.length) + ' صنف');
                    }
                    Prog.end(PO, 'ok', 'تم رفع ' + fmtNum(products.length) + ' صنف');
                } catch (e) { Prog.end(PO, 'fail', 'فشل الرفع', e && e.message); throw e; }
            }

            setSyncText("☁️ تم الحفظ");
        } catch (err) {
            setSyncText("❌ خطأ");
            askNotice("خطأ في الحفظ السحابي", err.message, "error");
            if (strict) throw err;   // الاسترجاع: لا نعرض «تم» إذا فشل الرفع
        }
    }
}

// ============================================================================
// 5. تسجيل الدخول الآمن عبر Firebase
// ============================================================================
function handleAuthClick() {
    if (!isFirebaseReady) {
        return Swal.fire({
            icon: 'warning',
            title: 'تنبيه',
            text: 'يرجى وضع مفاتيح firebaseConfig أولاً لتفعيل الحماية السحابية.',
            confirmButtonColor: '#0f1c38',
            confirmButtonText: 'حسناً'
        });
    }

    if (currentUser) {
        Swal.fire({
            title: 'تسجيل الخروج؟',
            text: "هل أنت متأكد أنك تود تسجيل الخروج من وضع الصيدلي؟",
            icon: 'question',
            showCancelButton: true,
            confirmButtonColor: '#0f1c38',
            cancelButtonColor: '#64748b',
            confirmButtonText: 'نعم، تسجيل خروج',
            cancelButtonText: 'إلغاء'
        }).then((result) => {
            if (result.isConfirmed) {
                auth.signOut();
                Swal.fire({
                    icon: 'success',
                    title: 'تم تسجيل الخروج بنجاح',
                    toast: true,
                    position: 'bottom',
                    showConfirmButton: false,
                    timer: 2000
                });
            }
        });
    } else {
        document.getElementById('loginError').style.display = 'none';
        document.getElementById('loginModal').style.display = 'flex';
    }
}

function closeLoginModal() {
    document.getElementById('loginModal').style.display = 'none';
}

async function performLogin() {
    const email = document.getElementById('loginEmail').value.trim();
    const pass = document.getElementById('loginPass').value;
    const errBox = document.getElementById('loginError');
    const btn = document.getElementById('loginSubmitBtn');

    if (!email || !pass) {
        errBox.innerText = "يرجى إدخال البريد الإلكتروني وكلمة المرور";
        errBox.style.display = 'block';
        return;
    }

    btn.innerText = "جاري التحقق...";
    errBox.style.display = 'none';
    const PO = Prog.open('جاري تسجيل الدخول');
    try {
        await auth.signInWithEmailAndPassword(email, pass);
        Prog.end(PO, 'ok', 'تم تسجيل الدخول');
        closeLoginModal();
    } catch (e) {
        const net = e && (e.code === 'auth/network-request-failed' || !navigator.onLine);
        Prog.end(PO, 'fail', net ? 'لا يوجد اتصال' : 'فشل تسجيل الدخول');
        errBox.innerText = net ? "تعذّر الاتصال بالإنترنت، تحقّق من الشبكة ثم أعد المحاولة" : "بيانات الدخول غير صحيحة أو الحساب غير مسجل";
        errBox.style.display = 'block';
    } finally {
        btn.innerText = "تسجيل الدخول";
    }
}

// ============================================================================
// 6. إدارة الأقسام الكبرى والتصنيفات الفرعية
// ============================================================================
function openCategoryManager() {
    if (window.__shRetClear) window.__shRetClear();
    renderManagerLists();
    const lowInput = document.getElementById('lowThresholdInput');
    if (lowInput) lowInput.value = lowStockThreshold;
    alertMonths.forEach((m, i) => { const el = document.getElementById('alertM' + (i + 1)); if (el) el.value = m; });
    fillPricingForm();
    { const w = document.getElementById('puWindowInput'); if (w && typeof puWindowMonths === 'function') w.value = puWindowMonths(); }
    loadAiSettingsToForm();
    setupSettingsAccordion();
    document.getElementById('catModal').style.display = 'flex';
}
// أقسام الإعدادات قابلة للطي (مطويّة افتراضياً)
function setupSettingsAccordion() {
    document.querySelectorAll('#catModal .cat-manager-box').forEach(box => {
        if (box.dataset.acc) return; box.dataset.acc = '1';
        const h = box.querySelector('h4'); if (!h) return;
        const body = document.createElement('div'); body.className = 'cmb-body';
        while (h.nextSibling) body.appendChild(h.nextSibling);
        box.appendChild(body);
        h.classList.add('cmb-head'); h.setAttribute('role', 'button'); h.tabIndex = 0;
        h.innerHTML = '<span>' + h.innerHTML + '</span><i class="cmb-chev">▾</i>';
        const tog = () => { box.classList.toggle('open'); try { if (window.__mlStale) renderManagerLists(); } catch (e) { /* تجاهل */ } };
        h.addEventListener('click', tog);
        h.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); tog(); } });
    });
}
function openSettingsSection(id) { setupSettingsAccordion(); const b = document.getElementById(id); if (b) b.classList.add('open'); try { if (window.__mlStale) renderManagerLists(); } catch (e) { /* تجاهل */ } }

function closeCategoryManager() {
    document.getElementById('catModal').style.display = 'none';
    document.getElementById('catModal').style.zIndex = '';
}

function renderManagerLists(force) {
    const deptContainer = document.getElementById('deptListManager');
    // قائمتا الأقسام والتصنيفات ضخمتان (مئات العناصر بأزرارها) وتقعان داخل أقسام مطوية: لا نرسمهما إلا حين تُعرضان (كان الرسم يؤخّر فتح الإعدادات)
    { const vis = el => !!(el && el.getClientRects().length); if (!force && !vis(deptContainer) && !vis(document.getElementById('subCatListManager'))) { window.__mlStale = true; return; } window.__mlStale = false; }
    // عدّاد المواد لكل قسم/تصنيف بمرور واحد على المواد (كان يمرّ على كل المواد لكل عنصر قديم: بطء دخول الإعدادات)
    const cntMap = { department: new Map(), category: new Map() }, dUsed = new Set(), cUsed = new Set();
    products.forEach(p => {
        [['department', 'extraDepartments', dUsed], ['category', 'extraCategories', cUsed]].forEach(([f, ex, used]) => {
            const names = new Set(); if (p[f]) names.add(p[f]); extrasOf(p[ex]).forEach(x => names.add(x));
            names.forEach(n => { used.add(n); cntMap[f].set(n, (cntMap[f].get(n) || 0) + 1); });
        });
    });
    const cnt = (f, ex, n) => cntMap[f].get(n) || 0;
    deptContainer.innerHTML = departments.map((d, i) => `
        <div class="manager-item">
            <span class="tm-go" onclick="taxMembers('dept',${i})" role="button" tabindex="0">${escapeHtml(d)}${taxLegacy.d.includes(d) ? ` <em class="tg warn">قديم${dUsed.has(d) ? ' — ' + cnt('department', 'extraDepartments', d) + ' مادة' : ' — فارغ (مخفي)'}</em>` : ''}</span>
            <div style="display:flex; gap:6px;">
                <button class="icon-btn mi-edit" aria-label="تعديل الاسم" onclick="renameDepartment(${i})">✏️<span class="mi-t"> تعديل الاسم</span></button>
                <button class="icon-btn mi-del" aria-label="حذف" style="background:#fee2e2; color:#b91c1c; border-color:#fecaca;" onclick="deleteManagerItem('dept', ${i})">🗑️</button>
            </div>
        </div>
    `).join('');

    const subContainer = document.getElementById('subCatListManager');
    const ownerOf = c => Object.keys(deptSubs).find(d => (deptSubs[d] || []).includes(c)) || '';
    subContainer.innerHTML = subCategories.map((c, i) => `
        <div class="manager-item">
            <span class="tm-go" onclick="taxMembers('cat',${i})" role="button" tabindex="0">${escapeHtml(c)}${ownerOf(c) ? ` <small style="color:var(--text-sub)">${escapeHtml(ownerOf(c))}</small>` : ''}${taxLegacy.c.includes(c) ? ` <em class="tg warn">قديم${cUsed.has(c) ? ' — ' + cnt('category', 'extraCategories', c) + ' مادة' : ' — فارغ (مخفي)'}</em>` : ''}</span>
            <div style="display:flex; gap:6px;">
                <button class="icon-btn mi-edit" aria-label="نقل إلى قسم" onclick="moveSubCategory(${i})">📂<span class="mi-t"> نقل</span></button>
                <button class="icon-btn mi-edit" aria-label="تعديل الاسم" onclick="renameSubCategory(${i})">✏️<span class="mi-t"> تعديل الاسم</span></button>
                <button class="icon-btn mi-del" aria-label="حذف" style="background:#fee2e2; color:#b91c1c; border-color:#fecaca;" onclick="deleteManagerItem('cat', ${i})">🗑️</button>
            </div>
        </div>
    `).join('');

    { const sel = document.getElementById('newSubCatDept'); if (sel) { const v = sel.value; sel.innerHTML = '<option value="">بدون قسم</option>' + departments.map(d => `<option value="${escapeHtml(d)}">${escapeHtml(d)}</option>`).join(''); sel.value = departments.includes(v) ? v : ''; } }
    if (typeof renderFormManager === 'function') renderFormManager();
    if (typeof renderPartManager === 'function') renderPartManager();
}

function escTab(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

function getTabTitle() { return 'جميع الأصناف'; }

// الشريط السفلي (التبويبات) أُلغي: لا يُعرض ويبقى التبويب الحالي «الكل»
function renderBottomNav() {
    const nav = document.querySelector('.bottom-nav');
    if (nav) { nav.innerHTML = ''; nav.style.display = 'none'; }
    document.body.classList.add('no-bnav'); mainTab = 'all';
}

async function renameDepartment(index) {
    const oldName = departments[index];
    const newName = await askText('تعديل اسم القسم الرئيسي', 'الاسم الجديد', oldName);
    if (newName && newName.trim() && newName.trim() !== oldName) {
        const clean = newName.trim();
        if (departments.includes(clean)) { askNotice('الاسم موجود', 'يوجد قسم بهذا الاسم مسبقاً.', 'info'); return; }
        departments[index] = clean;
        if (deptSubs[oldName]) { deptSubs[clean] = deptSubs[oldName]; delete deptSubs[oldName]; }
        taxLegacy.d = taxLegacy.d.map(x => x === oldName ? clean : x);
        const touched = [];
        products.forEach(p => {
            let hit = false;
            if (p.department === oldName) { p.department = clean; hit = true; }
            if (extrasOf(p.extraDepartments).includes(oldName)) { p.extraDepartments = p.extraDepartments.map(x => x === oldName ? clean : x); hit = true; }
            if (hit) touched.push(p);
        });
        if (activeDept === oldName) activeDept = clean;
        await pushToCloud(true);
        if (touched.length) await saveProductsDelta(touched.map(p => ({ p, dq: 0, dl: 0 })));
        renderManagerLists();
        renderAll();
    }
}

function addDepartment() {
    const val = document.getElementById('newDeptInput').value.trim();
    if (val && !departments.includes(val)) {
        departments.push(val);
        document.getElementById('newDeptInput').value = '';
        pushToCloud(true);
        renderManagerLists();
        renderAll();
    }
}

async function renameSubCategory(index) {
    const oldName = subCategories[index];
    const newName = await askText('تعديل اسم التصنيف الفرعي', 'الاسم الجديد', oldName);
    if (newName && newName.trim() && newName.trim() !== oldName) {
        const clean = newName.trim();
        if (subCategories.includes(clean)) { askNotice('التصنيف موجود', 'هذا التصنيف موجود مسبقاً.', 'info'); return; }
        subCategories[index] = clean;
        Object.keys(deptSubs).forEach(d => { deptSubs[d] = (deptSubs[d] || []).map(x => x === oldName ? clean : x); });
        taxLegacy.c = taxLegacy.c.map(x => x === oldName ? clean : x);
        const touched = [];
        products.forEach(p => {
            let hit = false;
            if (p.category === oldName) { p.category = clean; hit = true; }
            if (extrasOf(p.extraCategories).includes(oldName)) { p.extraCategories = p.extraCategories.map(x => x === oldName ? clean : x); hit = true; }
            if (hit) touched.push(p);
        });
        if (filCats.has(oldName)) { filCats.delete(oldName); filCats.add(clean); }
        await pushToCloud(true);
        if (touched.length) await saveProductsDelta(touched.map(p => ({ p, dq: 0, dl: 0 })));
        renderManagerLists();
        renderAll();
    }
}

async function moveSubCategory(index) {   // نقل تصنيف فرعي إلى قسم رئيسي آخر (أو ربط تصنيف غير مرتبط)
    const c = subCategories[index]; if (!c) return;
    const cur = Object.keys(deptSubs).find(d => (deptSubs[d] || []).includes(c)) || '';
    const opts = { '': 'بدون قسم' }; departments.forEach(d => { opts[d] = d; });
    const r = await Swal.fire({ title: 'نقل التصنيف إلى قسم', text: c, input: 'select', inputOptions: opts, inputValue: cur, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نقل', cancelButtonText: 'إلغاء' });
    if (!r.isConfirmed) return;
    const nd = r.value || '';
    if (nd === cur) return;
    const mv = cur && nd ? products.filter(p => p.category === c && p.department === cur) : [];
    if (mv.length) {
        const ok = await askSure('نقل المواد أيضاً؟', 'سيُنقل ' + fmtNum(mv.length) + ' مادة تصنيفها «' + c + '» من «' + cur + '» إلى «' + nd + '».', 'نعم، انقل');
        if (!ok) return;
    }
    Object.keys(deptSubs).forEach(d => { deptSubs[d] = (deptSubs[d] || []).filter(x => x !== c); });
    if (nd) deptSubs[nd] = (deptSubs[nd] || []).concat(c);
    mv.forEach(p => { p.department = nd; });
    await pushToCloud(true);   // القوائم فقط، ثم المواد المتأثرة وحدها (بدل رفع كل الأصناف)
    if (mv.length) await saveProductsDelta(mv.map(p => ({ p, dq: 0, dl: 0 })));
    renderManagerLists();
    renderAll();
    Swal.fire({ icon: 'success', title: nd ? 'نُقل إلى «' + nd + '»' : 'أُزيل ارتباطه بالقسم', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
}

function addSubCategory() {
    const val = document.getElementById('newSubCatInput').value.trim();
    if (val && subCategories.includes(val)) { askNotice('التصنيف موجود', 'هذا التصنيف موجود مسبقاً.', 'info'); return; }
    if (val && !subCategories.includes(val)) {
        subCategories.push(val);
        const sd = (document.getElementById('newSubCatDept') || {}).value;
        if (sd) deptSubs[sd] = (deptSubs[sd] || []).concat(val);
        document.getElementById('newSubCatInput').value = '';
        pushToCloud(true);
        renderManagerLists();
        renderAll();
    }
}

// ============================================================================
// 7. العرض والفلترة
// ============================================================================
// ---- بحث ذكي: يتجاهل التشكيل وفروق الهمزات/التاء المربوطة، ويتحمل الأخطاء الإملائية البسيطة ----
function normSearch(s) {
    return String(s === null || s === undefined ? '' : s)
        .toLowerCase()
        .normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
        .replace(/[\u064B-\u065F\u0670\u0640]/g, '')
        .replace(/[٠-٩]/g, c => String('٠١٢٣٤٥٦٧٨٩'.indexOf(c)))
        .replace(/[أإآٱ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')
        .replace(/[^a-z0-9\u0600-\u06FF]+/g, ' ')
        .replace(/(^| )ال(?=\S{3,})/g, '$1')   // حذف "ال" التعريف من أول الكلمة
        .trim();
}

let SEARCH_IDX = new WeakMap();
// قاعدة الأدوية المرجعية المحلية (drugdb.js): أسماء عربية وكلمات استطباب للبحث، تُحمَّل بعد فتح التطبيق وتُخزَّن بالجهاز
let drugDbP = null;
function drugDbLoad() {
    if (window.DRUGDB) return Promise.resolve(window.DRUGDB);
    if (!drugDbP) drugDbP = new Promise(res => { const s = document.createElement('script'); s.src = 'drugdb.js'; s.onload = () => { const s2 = document.createElement('script'); s2.src = 'drugdb_local.js'; const fin = () => { drugDbMerge(); SEARCH_IDX = new WeakMap(); res(window.DRUGDB || null); try { if (typeof renderAll === 'function') renderAll(); } catch (e) { /* تجاهل */ } }; s2.onload = fin; s2.onerror = fin; document.head.appendChild(s2); }; s.onerror = () => { drugDbP = null; res(null); }; document.head.appendChild(s); });
    return drugDbP;
}
// دمج القاموس المحلي (drugdb_local.js) فوق القاعدة المصرية: مواده الفعالة تتقدّم، وكلماته المفتاحية تدخل البحث
function drugDbMerge() {
    const D = window.DRUGDB, L = window.DRUGDB_LOCAL; if (!D || !L || D.lk) return;
    D.lk = L.k || {};
    Object.keys(L.m || {}).forEach(k => { D.m[k] = L.m[k]; });
}
function drugDbExtra(p) {   // أسماء عربية + كلمات المرض/الاستطباب لهذا الصنف إن وُجد بالقاعدة
    const D = window.DRUGDB; if (!D || !D.a || typeof dhBaseKey !== 'function') return '';
    const k = dhBaseKey(p.name); if (!k) return '';
    const t = D.t && D.t[k] !== undefined ? D.tg[D.t[k]] : '';
    return (D.a[k] || '') + ' ' + t + ' ' + ((D.lk && D.lk[k]) || '');
}
function searchIndexOf(p) {
    let x = SEARCH_IDX.get(p);
    if (!x) {
        const all = normSearch(`${p.name} ${p.brand} ${p.details} ${p.meta} ${catsOf(p).join(' ')} ${p.keywords || ''} ${p.activeIngredient || ''} ${barcodesOf(p).join(' ')} ${drugDbExtra(p)}`);
        x = { name: normSearch(p.name), all, words: all.split(' ').filter(Boolean) };
        SEARCH_IDX.set(p, x);
    }
    return x;
}

// مسافة التحرير (Levenshtein) مع حد أعلى للتوقف المبكر
function editDistanceWithin(a, b, max) {
    if (Math.abs(a.length - b.length) > max) return max + 1;
    let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
    for (let i = 1; i <= a.length; i++) {
        const cur = [i];
        let rowMin = i;
        for (let j = 1; j <= b.length; j++) {
            cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
            if (cur[j] < rowMin) rowMin = cur[j];
        }
        if (rowMin > max) return max + 1;
        prev = cur;
    }
    return prev[b.length];
}

// 0 = لا يطابق، 2 = يطابق نصاً، 1 = يطابق بخطأ إملائي بسيط
function tokenMatchScore(tok, x) {
    if (x.all.includes(tok)) return 2;
    if (tok.length < 5) return 0;
    const max = tok.length >= 8 ? 2 : 1;
    for (const w of x.words) {
        if (w.length >= 3 && editDistanceWithin(tok, w, max) <= max) return 1;
    }
    return 0;
}

// يعيد درجة الصنف (0 = لا يطابق). كل كلمات البحث يجب أن تتطابق.
function searchScore(p, qNorm, qTokens) {
    if (!qTokens.length) return 1;
    const x = searchIndexOf(p);
    let score = 0;
    for (const t of qTokens) {
        const s = tokenMatchScore(t, x);
        if (!s) return 0;
        score += s;
    }
    if (x.name === qNorm) score += 8;
    else if (x.name.startsWith(qNorm)) score += 5;
    else if (x.name.includes(qNorm)) score += 3;
    return score;
}

// ---- أقسام/تصنيفات/تبويبات متعددة للصنف الواحد ----
// الحقول القديمة department/category/type تبقى "الأساسية"، والإضافية تُخزَّن في مصفوفات منفصلة
function extrasOf(v) { return Array.isArray(v) ? v.filter(x => typeof x === 'string' && x) : []; }
function deptsOf(p) { return [p.department || 'قسم الجلدية'].concat(extrasOf(p.extraDepartments)); }
function catsOf(p) { return [p.category].concat(extrasOf(p.extraCategories)).filter(Boolean); }

// الأشكال الدوائية: id / الاسم المعروض / لون الشارة / كلمات التعرّف التلقائي (بالترتيب: الأدق أولاً)
const FORM_GROUPS = ['Oral Solid', 'Oral Liquid', 'Injectables', 'Topical', 'Eye / Ear / Nose', 'Inhalation', 'Rectal & Vaginal', 'Oral Care', 'Dressings & Supplies', 'Antiseptics & Sanitizers', 'Pads & Diapers', 'Other'];
// لون الشارة لكل مجموعة: يُطبَّق على الأشكال المضافة وعلى أي شكل نُقل إلى مجموعة أخرى
const GROUP_CLS = { 'Oral Solid': 'badge-oral', 'Oral Liquid': 'badge-syrup', 'Injectables': 'badge-inj', 'Topical': 'badge-cream', 'Eye / Ear / Nose': 'badge-syrup', 'Inhalation': 'badge-spray', 'Rectal & Vaginal': 'badge-oint', 'Oral Care': 'badge-gel', 'Dressings & Supplies': 'badge-gel', 'Antiseptics & Sanitizers': 'badge-wash', 'Pads & Diapers': 'badge-other', 'Other': 'badge-other' };
const groupCls = g => GROUP_CLS[g] || 'badge-other';
const mkForm = (id, txt, cls, g, re) => ({ id, txt, cls, g, re: re || null });
// الترتيب مهم للاكتشاف التلقائي (الأول المطابق يفوز): الأخص قبل الأعم. وما بلا نمط يُختار يدوياً فقط.
const FORMS = [
    mkForm('efferpowder', 'Effervescent Powder', 'badge-syrup', 'Oral Solid', /effervescent[^,]*(powder|granules?|sachets?)|(powder|granules?|sachets?)[^,]*effervescent|fizz\w*\s*(powder|granules?)|فوار[^,]*(بودرة|مسحوق|اكياس|أكياس)/),
    mkForm('capsr', 'Extended-release Capsule', 'badge-oral', 'Oral Solid', /(\bretard\b|\bxr\b|\bsr\b|\bmr\b|\bxl\b|\bcr\b|extended[\s-]?release|prolonged|slow[\s-]?release|بطيئ)[^,]*(capsules?|\bcaps?\b|كبسول)|(capsules?|\bcaps?\b|كبسول)[^,]*(\bretard\b|\bxr\b|\bsr\b|\bmr\b|\bxl\b|extended[\s-]?release|prolonged|slow[\s-]?release|بطيئ)/),
    mkForm('vaginsert', 'Vaginal Insert', 'badge-oint', 'Rectal & Vaginal', /(fitting|tighten\w*)\s*insert\w*|vaginal\s*inserts?/i),
    mkForm('ovule', 'Vaginal Ovule', 'badge-oint', 'Rectal & Vaginal', /\bovules?\b|\bovula\b|بيوض/),
    mkForm('vagsupp', 'Vaginal Suppository (Pessary)', 'badge-oint', 'Rectal & Vaginal', /pessar(y|ies)|vaginal\s*(suppositor\w*|capsules?|inserts?|pessar\w*)|vag\s*supp|تحميلة مهبلية/),
    mkForm('vagtab', 'Vaginal Tablet', 'badge-oint', 'Rectal & Vaginal', /vaginal\s*tab(let)?s?|vag\s*tabs?|حبة مهبلية/),
    mkForm('vagcream', 'Vaginal Cream', 'badge-cream', 'Rectal & Vaginal', /vaginal\s*(cream|gel)|كريم مهبلي/),
    mkForm('douche', 'Vaginal Wash', 'badge-wash', 'Rectal & Vaginal', /vaginal\s*(douche|wash)|intimate\s*(wash|cleanser)|غسول مهبلي|douche/),
    mkForm('razor', 'Razor / Shaving', 'badge-other', 'Other', /^(?!.*(surgical|scalpel|cream|foam|gel|lotion|after|مشرط)).*(razors?\b|shavers?\b|gillette|\bblades?\b|shaving|شفرة حلاقة|ماكينة حلاقة|مكينة حلاقة)/),
    mkForm('maternitypad', 'Maternity Pad', 'badge-other', 'Pads & Diapers', /maternity\s*(pads?|napkins?)|postpartum\s*pads?|فوطة?\s*(نفاس|ولادة)/i),
    mkForm('breastpad', 'Breast Pad', 'badge-other', 'Pads & Diapers', /breast\s*pads?|nursing\s*pads?|nipple\s*(pads?|covers?)|lactation\s*pads?/i),
    mkForm('underpad', 'Underpad / Bed Pad', 'badge-other', 'Pads & Diapers', /under-?\s*pads?|bed\s*pads?|bed\s*protector/i),
    mkForm('adultpants', 'Adult Pull-up Pants', 'badge-other', 'Pads & Diapers', /adult[^,]*(pull-?\s*ups?|pants|underwear|briefs?\s*pants)|pull-?\s*ups?[^,]*adult|كيلوت[^,]*(بالغين|مسنين)/i),
    mkForm('adultdiaper', 'Adult Diaper / Pad', 'badge-other', 'Pads & Diapers', /adult[^,]*(diapers?|pads?|briefs?)|incontinence|(حفاض|حفاظ)[^,]*(بالغين|مسنين|كبار)/i),
    mkForm('sanpad', 'Sanitary Pad / Liner', 'badge-other', 'Pads & Diapers', /sanitary\s*(pads?|napkins?|towels?)|panty\s*liners?|period\s*pads?|فوط\s*(صحية|نسائية)/i),
    mkForm('babydiaper', 'Baby Diaper', 'badge-other', 'Pads & Diapers', /diapers?|pampers|huggies|molfix|nappy|nappies|حفاض|حفاظ/i),
    mkForm('condom', 'Condom', 'badge-other', 'Other', /condoms?|واقي\s*ذكري|عازل\s*ذكري/i),
    mkForm('alcoholswab', 'Alcohol Swabs', 'badge-wash', 'Antiseptics & Sanitizers', /alcohol\s*(swabs?|pads?|prep)|isopropyl[^,]*(swabs?|pads?)|swabs?[^,]*alcohol/),
    mkForm('antisepticwipes', 'Antiseptic Wipes', 'badge-wash', 'Antiseptics & Sanitizers', /(disinfect|antiseptic|sanit)\w*[^,]*wipes?|wipes?[^,]*(disinfect|antiseptic|alcohol)/),
    mkForm('handsan', 'Hand Sanitizer', 'badge-wash', 'Antiseptics & Sanitizers', /hand\s*(sanitizer|sanitiser|rub)|sanitizer|sanitiser|معقم (ايدي|أيدي)/),
    mkForm('disinfspray', 'Disinfectant Spray', 'badge-spray', 'Antiseptics & Sanitizers', /disinfect\w*[^,]*spray|spray[^,]*disinfect|surface\s*spray/),
    mkForm('surgscrub', 'Surgical Scrub', 'badge-wash', 'Antiseptics & Sanitizers', /surgical\s*scrub|hibiscrub|scrub\s*(brush|solution)\b/),
    mkForm('povidone', 'Povidone-Iodine', 'badge-wash', 'Antiseptics & Sanitizers', /povidone|betadine|\biodine\b|بيتادين/),
    mkForm('chlorhex', 'Chlorhexidine', 'badge-wash', 'Antiseptics & Sanitizers', /^(?!.*mouth).*chlorhexidine/),
    mkForm('peroxide', 'Hydrogen Peroxide', 'badge-wash', 'Antiseptics & Sanitizers', /hydrogen\s*peroxide|h2o2|بيروكسيد/),
    mkForm('salinewash', 'Saline Wound Wash', 'badge-spray', 'Antiseptics & Sanitizers', /saline[^,]*(wash|spray|irrigat)|wound\s*wash/),
    mkForm('medalcohol', 'Medical Alcohol', 'badge-wash', 'Antiseptics & Sanitizers', /(medical|ethyl|surgical|rubbing)\s*alcohol|isopropyl|ethanol|كحول طبي|^alcohol\b/),
    mkForm('antiseptic', 'Antiseptic / Disinfectant', 'badge-wash', 'Antiseptics & Sanitizers', /^(?!.*(cream|ointment|lozenge|mouth|throat|drops|shampoo|soap)).*(antiseptic|disinfectant|dettol|savlon|cetrimide|مطهر)/),
    mkForm('waterproofdress', 'Waterproof Dressing', 'badge-gel', 'Dressings & Supplies', /water-?proof[^,]*(dressing|plaster|bandage|film)|(dressing|plaster|bandage)[^,]*water-?proof|ضماد[^,]*ماء/),
    mkForm('hydrocolloid', 'Hydrocolloid Dressing', 'badge-gel', 'Dressings & Supplies', /hydrocolloid/),
    mkForm('foamdress', 'Foam Dressing', 'badge-gel', 'Dressings & Supplies', /foam\s*dressing|silicone\s*foam|alginate/),
    mkForm('tulle', 'Tulle / Paraffin Gauze', 'badge-gel', 'Dressings & Supplies', /tulle|paraffin\s*gauze|jelonet|burn\s*dressing/),
    mkForm('wounddress', 'Wound Dressing', 'badge-gel', 'Dressings & Supplies', /dressing|wound\s*care|ضماد/),
    mkForm('plaster', 'Adhesive Plaster / Band-Aid', 'badge-gel', 'Dressings & Supplies', /^(?!.*(nasal|pain|medicated|joint|hot|cold)).*(band-?aid|adhesive\s*(bandage|strips?)|\bplasters?\b|بلاستر)/),
    mkForm('surgtape', 'Surgical / Medical Tape', 'badge-gel', 'Dressings & Supplies', /surgical\s*tape|medical\s*tape|micropore|paper\s*tape|zinc\s*oxide\s*tape|لاصق طبي/),
    mkForm('gauze', 'Gauze / Swabs', 'badge-gel', 'Dressings & Supplies', /gauze|swabs?\b|شاش/),
    mkForm('bandage', 'Elastic / Crepe Bandage', 'badge-gel', 'Dressings & Supplies', /elastic\s*bandage|crepe|bandage|ضماد ضاغط|رباط/),
    mkForm('cottonbuds', 'Cotton Buds / Swabs', 'badge-other', 'Dressings & Supplies', /cotton\s*(buds?|swabs?|sticks?|tips?|applicators?)|q-?\s*tips?|ear\s*(buds?|swabs?|picks?)|swab\s*sticks?|أعواد\s*(ال)?قطن|عيدان\s*(ال)?قطن/i),
    mkForm('cotton', 'Cotton', 'badge-gel', 'Dressings & Supplies', /cotton|قطن/),
    mkForm('gloves', 'Gloves', 'badge-other', 'Dressings & Supplies', /gloves?\b|قفاز/),
    mkForm('syringe', 'Syringe / Needle', 'badge-inj', 'Dressings & Supplies', /\bsyringes?\b(?!.*(pre-?filled))|\bneedles?\b|محقنة|محاقن|إبرة/),
    mkForm('suture', 'Suture', 'badge-other', 'Dressings & Supplies', /suture|catgut|vicryl|خيط جراحي|خيوط جراحية/),
    mkForm('scalpel', 'Scalpel / Surgical Blade', 'badge-other', 'Dressings & Supplies', /scalpel|surgical\s*blade|مشرط/),
    mkForm('mask', 'Surgical Mask', 'badge-other', 'Dressings & Supplies', /\bmasks?\b|كمامة|كمامات/),
    mkForm('catheter', 'Catheter / Bag', 'badge-other', 'Dressings & Supplies', /catheter|foley|urine\s*bag|colostomy|قسطرة/),
    mkForm('whitestrips', 'Whitening Strips', 'badge-gel', 'Oral Care', /whiten\w*[^,]*strips?|strips?[^,]*whiten|teeth\s*strips?|tooth\s*strips?|شرائط تبييض/),
    mkForm('breathstrips', 'Breath Strips', 'badge-gel', 'Oral Care', /breath[^,]*(strips?|film)|(strips?|film)[^,]*breath|fresh[^,]*strips?|mint[^,]*strips?|oral\s*strips?|mouth\s*strips?|شرائط (رائحة|معطر)/),
    mkForm('interdental', 'Interdental Brush', 'badge-other', 'Oral Care', /interdental|inter-dental|inter-?\s*d[a-z]{2,6}al|l-?\s*shaped[^,]*brush|inter-?\s*d[a-z]{2,6}al|l-?\s*shaped[^,]*brush|فرش(اة)? بين الاسنان|فرش(اة)? بين الأسنان/),
    mkForm('etoothbrush', 'Electric Toothbrush', 'badge-other', 'Oral Care', /(electric|sonic|rechargeable|power|smart)\s*tooth\s*brush|tooth\s*brush\s*(electric|sonic)|فرشاة\s*(اسنان\s*|أسنان\s*)?كهربائي/),
    mkForm('lipbalm', 'Lip Balm / Stick', 'badge-oint', 'Topical', /lip\s*(balm|care|stick|gloss|salve|butter|therap\w*|moistur\w*|mask|scrub|treatment|defen[cs]e|protect\w*|repair|shield|spf|sun\w*|conditioner|plump\w*)|lipstick|lip\s*protector|مرطب شفاه|بلسم شفاه|احمر شفاه|أحمر شفاه/),
    mkForm('serum', 'Serum', 'badge-gel', 'Topical', /\bserum\b|سيروم/),
    mkForm('toothpaste', 'Toothpaste', 'badge-oint', 'Oral Care', /tooth\s*paste|toothpaste|dentifrice|معجون اسنان|معجون أسنان/),
    mkForm('tonguecl', 'Tongue Scraper / Brush', 'badge-other', 'Oral Care', /tongue\s*(scraper|cleaner|brush)|منظف\s*(ال)?لسان|مكشطة\s*(ال)?لسان/i),
    mkForm('toothbrush', 'Toothbrush', 'badge-other', 'Oral Care', /tooth\s*brush|toothbrush|interdental|فرشاة اسنان|فرشاة أسنان|فرشاة/),
    mkForm('toothpick', 'Toothpick', 'badge-other', 'Oral Care', /tooth\s*picks?|dental\s*picks?|خلة اسنان|خلة أسنان|عيدان اسنان|عيدان أسنان/i),
    mkForm('floss', 'Dental Floss', 'badge-other', 'Oral Care', /floss|خيط اسنان|خيط أسنان/),
    mkForm('chewgum', 'Gum', 'badge-oral', 'Oral Care', /^(?!.*(nicotine|nicorette|nicotinell|medicated|toothpaste|mouth\s*wash|gel|cream|spray)).*(chewing\s*gum|(?<!xanthan )(?<!guar )(?<!acacia )(?<!gellan )(?<!arabic )\bgum\b(?!\s*(care|health|protect|disease|problems?|guard|expert|therapy|repair|rescue|resin)))|(^|\s)علكة?(\s|$)/i),
    mkForm('gummy', 'Gummies', 'badge-oral', 'Oral Solid', /gumm|gumies|gumi\b|gummi|gelly\s*bears?|jelly\s*bears?|gummy\s*bears?|pectin|chewies|جمي|جمّي|غمي|علك مطاطي|علكات/),
    mkForm('lollipop', 'Lollipop', 'badge-oral', 'Oral Solid', /loll[iy]pops?|مصاصة/),
    mkForm('oralvial', 'Oral Vial / Drinkable Ampoule', 'badge-syrup', 'Oral Liquid', /oral\s*(vial|ampoule|amp)\b|drinkable/),
    mkForm('stickpack', 'Stick Pack', 'badge-syrup', 'Oral Solid', /stick\s*pack/),
    mkForm('softchew', 'Soft Chew', 'badge-oral', 'Oral Solid', /soft\s*chew/),
    mkForm('jelly', 'Jelly', 'badge-gel', 'Topical', /^(?!.*(oral|vitamin|gumm|sachet|stick|drink)).*(\bjelly\b|jellies|petroleum|vaseline|فازلين)/),
    mkForm('lozenge', 'Lozenge / Pastille', 'badge-oral', 'Oral Solid', /lozenge|pastille|لوزنج|اقراص مص|أقراص مص/),
    mkForm('effer', 'Effervescent Tablet', 'badge-oral', 'Oral Solid', /effervescent|fizz|فوار|فوّار/),
    mkForm('chew', 'Chewable Tablet', 'badge-oral', 'Oral Solid', /chewable|chew tab|للمضغ/),
    mkForm('odt', 'Orally Disintegrating Tablet (ODT)', 'badge-oral', 'Oral Solid', /\bodt\b|orodispers|oro-dispers|dispersible|تذوب/),
    mkForm('subl', 'Sublingual Tablet', 'badge-oral', 'Oral Solid', /sublingual|تحت اللسان/),
    mkForm('enteric', 'Enteric-coated Tablet', 'badge-oral', 'Oral Solid', /enteric|gastro-?resistant|معوي/),
    mkForm('sr', 'Extended-release Tablet (SR/XR/MR)', 'badge-oral', 'Oral Solid', /\b(xr|sr|mr|xl|retard)\b|extended[\s-]?release|prolonged|slow release|بطيئ/),
    mkForm('softgel', 'Softgel Capsule', 'badge-oral', 'Oral Solid', /soft\s*gel|softgel|soft capsule|رخوة/),
    mkForm('capsule', 'Capsule', 'badge-oral', 'Oral Solid', /capsule|\bcaps?\b|كبسول/),
    mkForm('coated', 'Film-coated Tablet', 'badge-oral', 'Oral Solid', /film[\s-]?coated|\bfc\b|مغلف/),
    mkForm('oral', 'Tablet', 'badge-oral', 'Oral Solid', /tablet|capsule|\btab\b|\bcap\b|\bcaps\b|film coated|اقراص|أقراص|كبسول/),
    mkForm('powder', 'Powder', 'badge-syrup', 'Oral Solid'),
    mkForm('granules', 'Granules', 'badge-syrup', 'Oral Solid'),
    mkForm('sachet', 'Sachet', 'badge-syrup', 'Oral Solid', /sachet|granule|\bpowder\b|بودرة|اكياس|أكياس|ساشيه|ساشت/),
    mkForm('gum', 'Medicated Chewing Gum', 'badge-oral', 'Oral Solid'),
    mkForm('eyedrop', 'Eye / Ear / Nasal Drops', 'badge-syrup', 'Eye / Ear / Nose', /eye\s*drop|ear\s*drop|nasal\s*drop|ophthalmic|otic|قطرة عين|قطرات عين|قطرة اذن|قطرة أذن|قطرة انف|قطرة أنف/),
    mkForm('nasalspray', 'Nasal Spray', 'badge-spray', 'Eye / Ear / Nose', /nasal\s*spray|بخاخ انف|بخاخ أنف/),
    mkForm('eyeonly', 'Eye Drops', 'badge-syrup', 'Eye / Ear / Nose'),
    mkForm('eyeoint', 'Eye Ointment', 'badge-oint', 'Eye / Ear / Nose'),
    mkForm('eyegel', 'Eye Gel', 'badge-gel', 'Eye / Ear / Nose'),
    mkForm('eardrop', 'Ear Drops', 'badge-syrup', 'Eye / Ear / Nose'),
    mkForm('nasaldrop', 'Nasal Drops', 'badge-syrup', 'Eye / Ear / Nose'),
    mkForm('nasalwash', 'Nasal Wash', 'badge-wash', 'Eye / Ear / Nose'),
    mkForm('inject', 'Injection / Ampoule', 'badge-inj', 'Injectables', /inject|\binj\b|ampoule|ampule|\bvial\b|syringe|حقنة|حقن|امبول|أمبول|فايل/),
    mkForm('im', 'IM Injection', 'badge-inj', 'Injectables'),
    mkForm('iv', 'IV Injection', 'badge-inj', 'Injectables'),
    mkForm('sc', 'SC Injection', 'badge-inj', 'Injectables'),
    mkForm('vial', 'Vial', 'badge-inj', 'Injectables'),
    mkForm('ampoule', 'Ampoule', 'badge-inj', 'Injectables'),
    mkForm('powdervial', 'Powder for Injection (Vial)', 'badge-inj', 'Injectables'),
    mkForm('pen', 'Pen / Prefilled Syringe', 'badge-inj', 'Injectables'),
    mkForm('cartridge', 'Cartridge', 'badge-inj', 'Injectables'),
    mkForm('infusion', 'IV Infusion Solution', 'badge-inj', 'Injectables', /^(?!.*(nasal|nose|spray|wash|eye|drops|irrigat|ampou?le|\bamp\b|vial|tablet|capsule)).*(sodium\s*chloride|normal\s*saline|saline|dextrose|glucose\s*\d|ringer|lactated|hartmann|plasma-?lyte|mannitol|infusion|iv\s*(fluid|solution)|مغذي|محلول\s*(وريدي|ملحي))/i),
    mkForm('depot', 'Depot Injection', 'badge-inj', 'Injectables'),
    mkForm('enema', 'Enema', 'badge-oint', 'Rectal & Vaginal', /enema|حقنة شرجية/),
    mkForm('supp', 'Suppository', 'badge-oint', 'Rectal & Vaginal', /suppositor|\bsupp\b|pessar|تحميل|تحاميل/),
    mkForm('patch', 'Patch', 'badge-gel', 'Topical', /\bpatch|plaster|لصق/),
    mkForm('nebsusp', 'Nebulizer Suspension', 'badge-spray', 'Inhalation', /nebuli[sz]er\s*suspension|nebuli[sz]ation\s*suspension|respules?\s*suspension|معلق\s*(للاستنشاق|نيبولايزر)/i),
    mkForm('inhaler', 'Inhaler / Nebulizer', 'badge-spray', 'Inhalation', /inhaler|nebul|respules|استنشاق|نيبول/),
    mkForm('mdi', 'MDI Inhaler', 'badge-spray', 'Inhalation'),
    mkForm('dpi', 'DPI (Powder Inhaler)', 'badge-spray', 'Inhalation'),
    mkForm('nebsol', 'Nebulizer Solution', 'badge-spray', 'Inhalation'),
    mkForm('inhcap', 'Inhalation Capsule', 'badge-spray', 'Inhalation'),
    mkForm('mouth', 'Mouthwash', 'badge-wash', 'Oral Care', /mouth\s*wash|mouthwash|mouth\s*rinse|gargle|غسول فم/),
    mkForm('foam', 'Foam', 'badge-wash', 'Topical', /\bfoam\b|mousse|رغوة|موس/),
    mkForm('paste', 'Paste', 'badge-oint', 'Topical', /\bpaste\b|معجون/),
    mkForm('oil', 'Oil', 'badge-oint', 'Topical', /\boil\b|زيت/),
    mkForm('susp', 'Suspension', 'badge-syrup', 'Oral Liquid', /suspension|معلق/),
    mkForm('syrup', 'Syrup / Drops', 'badge-syrup', 'Oral Liquid', /syrup|suspension|drops?\b|elixir|شراب|قطرة|قطرات/),
    mkForm('oralsoln', 'Oral Solution', 'badge-syrup', 'Oral Liquid'),
    mkForm('oraldrop', 'Oral Drops', 'badge-syrup', 'Oral Liquid'),
    mkForm('elixir', 'Elixir', 'badge-syrup', 'Oral Liquid'),
    mkForm('emulsion', 'Emulsion', 'badge-syrup', 'Oral Liquid'),
    mkForm('oint', 'Ointment', 'badge-oint', 'Topical', /ointment|مرهم/),
    mkForm('gel', 'Gel', 'badge-gel', 'Topical', /\bgel\b|emulgel|جل/),
    mkForm('shampoo', 'Medicated Shampoo', 'badge-wash', 'Topical', /shampoo|شامبو/),
    mkForm('wash', 'Wash / Soap', 'badge-wash', 'Topical', /shampoo|wash|cleanser|soap|\bbar\b|غسول|شامبو|صابون/),
    mkForm('lotion', 'Lotion', 'badge-spray', 'Topical', /\blotion\b|لوشن/),
    mkForm('spray', 'Solution / Spray', 'badge-spray', 'Topical', /spray|solution|lotion|serum|محلول|بخاخ|لوشن|سيروم/),
    mkForm('topsoln', 'Topical Solution', 'badge-spray', 'Topical'),
    mkForm('topspray', 'Topical Spray', 'badge-spray', 'Topical'),
    mkForm('medsoap', 'Medicated Soap', 'badge-wash', 'Topical'),
    mkForm('toppowder', 'Topical Powder', 'badge-syrup', 'Topical'),
    mkForm('paint', 'Paint', 'badge-oint', 'Topical'),
    mkForm('cream', 'Cream', 'badge-cream', 'Topical', /cream|كريم/),
    mkForm('gargle', 'Gargle', 'badge-wash', 'Other'),
    mkForm('oralgel', 'Oral Gel', 'badge-gel', 'Other'),
    mkForm('buccal', 'Buccal Patch', 'badge-gel', 'Other'),
    mkForm('implant', 'Implant', 'badge-other', 'Other'),
    mkForm('iud', 'IUD', 'badge-other', 'Other'),
    mkForm('ring', 'Vaginal Ring', 'badge-other', 'Other'),
    mkForm('lens', 'Contact Lenses / Solution', 'badge-other', 'Other', /contact lens|lens[^,]*(solution|disinfect)|multi-?purpose\s*solution|عدسات/),
        mkForm('diag', 'Diagnostic (Strips / Kits)', 'badge-other', 'Other', /test\s*strips?|glucose|ketone|urine\s*strips?|diagnostic|شرائط (فحص|سكر|اختبار)/),
    mkForm('device', 'Device / Supply', 'badge-other', 'Other'),
    mkForm('other', 'Other', 'badge-other', '')
];
function getFormBadge(item) {
    if (item.form === 'none') return { txt: '', cls: '' };   // «بدون شكل دوائي» (مستلزمات): لا شارة ولا شكل
    if (item.form === 'other' && item.formOther) { const k = String(item.formOther).trim().toLowerCase(), cf = FORMS.find(x => x.custom && x.oth && String(x.txt).trim().toLowerCase() === k); return { txt: String(item.formOther), cls: cf ? cf.cls : 'badge-other' }; }
    if (item.form) { const f = FORMS.find(x => x.id === item.form); if (f) return { txt: f.txt, cls: f.cls }; }
    const str = `${item.name} ${item.meta}`.toLowerCase();
    const f = FORMS.find(x => x.re && x.re.test(str));
    return f ? { txt: f.txt, cls: f.cls } : { txt: 'كريم (Cream)', cls: 'badge-cream' };   // الافتراضي القديم
}
function onFormChange() {
    const w = document.getElementById('fFormOtherWrap'), v = document.getElementById('fForm'); if (w && v) w.style.display = v.value === 'other' ? '' : 'none';
    const gs = document.getElementById('fFormOtherGroup');   // قسم الشكل الجديد: يُختار من أقسام الأشكال الدوائية
    if (gs && v && v.value === 'other') { const keep = gs.value || 'Other'; gs.innerHTML = FORM_GROUPS.map(g => `<option value="${escapeHtml(g)}">${escapeHtml(g)}</option>`).join(''); gs.value = FORM_GROUPS.includes(keep) ? keep : 'Other'; }
}
// قيمة القائمة لمادة محفوظة: شكل «Other» بنص يطابق شكلاً مضافاً يُختار من قائمة الأقسام
function formSelValueFor(p) {
    if (p.form === 'other' && p.formOther) { const k = String(p.formOther).trim().toLowerCase(), f = FORMS.find(x => x.custom && x.oth && String(x.txt).trim().toLowerCase() === k); if (f) return f.id; }
    return p.form || '';
}
function customFormNames() { const s = new Set(); (typeof products !== 'undefined' ? products : []).forEach(p => { if (p.form === 'other' && p.formOther && String(p.formOther).trim()) s.add(String(p.formOther).trim()); }); return [...s].sort((a, b) => a.localeCompare(b)); }
function fillFormSelect() {
    const el = document.getElementById('fForm');
    if (el && !el.options.length) el.innerHTML = '<option value="">تلقائي (حسب الاسم والعبوة)</option><option value="none">بدون شكل دوائي</option>' + FORM_GROUPS.map(g => `<optgroup label="${g}">${FORMS.filter(f => f.g === g && !f.hidden).map(f => `<option value="${f.id}">${f.txt}</option>`).join('')}</optgroup>`).join('') + FORMS.filter(f => !f.g).map(f => `<option value="${f.id}">${f.id === 'other' ? 'Other — إضافة شكل جديد' : f.txt}</option>`).join('');
    if (el) {   // الأشكال التي أضفتها سابقاً (تُستخرج تلقائياً من المواد) تظهر في مجموعة مستقلة قبل «Other»
        const old = el.querySelector('#fFormCustom'); if (old) old.remove();
        const names = customFormNames().filter(n => !FORMS.some(f => String(f.txt).trim().toLowerCase() === n.toLowerCase()));
        if (names.length) { const og = document.createElement('optgroup'); og.id = 'fFormCustom'; og.label = 'أشكال مضافة'; og.innerHTML = names.map(n => `<option value="cf:${escapeHtml(n)}">${escapeHtml(n)}</option>`).join(''); const oth = [...el.options].find(o => o.value === 'other'); el.insertBefore(og, oth || null); }
    }
}
function formSelRead() {   // قيمة القائمة -> الحقول المحفوظة (شكل مضاف سابقاً أو «Other» مع نص جديد)
    const v = (document.getElementById('fForm') || {}).value || '';
    if (v.indexOf('cf:') === 0) return { form: 'other', formOther: v.slice(3) };
    if (v === 'other') {
        const t = ((document.getElementById('fFormOther') || {}).value || '').trim(), gs = document.getElementById('fFormOtherGroup');
        if (t && gs) { (window._pendingFormGroup = window._pendingFormGroup || {})[t.toLowerCase()] = gs.value || 'Other'; setTimeout(() => { try { formsAdoptOthers(); } catch (e) { /* تجاهل */ } }, 800); }
        return { form: 'other', formOther: t };
    }
    const fe = FORMS.find(x => x.id === v); if (fe && fe.oth) return { form: 'other', formOther: fe.txt };   // شكل مضاف بـ Other: تبقى المادة بنفس صيغتها القديمة
    return { form: v, formOther: '' };
}

function renderDepartmentsBar() {
    const bar = document.getElementById('departmentsBar');
    const dl = deptList();
    if (activeDept !== ALL_DEPTS && !dl.includes(activeDept)) activeDept = ALL_DEPTS;
    if (!bar) return;
    bar.innerHTML = `<button class="dept-chip ${activeDept === ALL_DEPTS ? 'active' : ''}" onclick="selectDepartment('${ALL_DEPTS}')">🗂️ ${ALL_DEPTS_LABEL}</button>` +
        dl.map(d => `
        <button class="dept-chip ${activeDept === d ? 'active' : ''}" onclick="selectDepartment(this.dataset.d)" data-d="${escapeHtml(d)}">
            🏥 ${escapeHtml(d)}
        </button>
    `).join('');
}

function selectDepartment(d) {
    activeDept = d;
    clearFilterState();
    renderAll();
}

function setMainTab(tab) {
    mainTab = tab;
    clearFilterState();
    renderAll();   // الشريط السفلي يُعاد رسمه ويحدّد التبويب النشط تلقائياً
}

function getBaseFilteredByTab() {
    return products.filter(p => {
        if (p.arch) return false;   // المؤرشفة تخرج من قوائم المخزن والجرد والزبائن
        const matchDept = activeDept === ALL_DEPTS || deptsOf(p).includes(activeDept);
        if (!matchDept) return false;
        if (mainTab === 'out') return !isInStock(p);
        return true;
    });
}

// ---------------- نافذة التصفية الموحدة ----------------
function brandOf(p) { return (p.brand || 'GENERIC').trim(); }
function formOf(p) { return getFormBadge(p).txt; }
// الاسم المعروض الموحّد: «الاسم التجاري والتركيز  العبوة  الشكل الدوائي | الشركة»؛ وعند البيع بالجزء: «الاسم  الشكل الدوائي  حجم الجزء | الشركة».
// الشكل الدوائي يُؤخذ فقط إن حُدِّد صراحةً في المادة (لا نخمّنه). الحقول الفارغة تُتخطّى.
function dispForm(p) {
    if (!p || !p.form) return '';
    if (p.form === 'other') return String(p.formOther || '').trim();
    const f = FORMS.find(x => x.id === p.form); return f ? String(f.txt || '').replace(/\s*\(.*$/, '').trim() : '';
}
// سطر «حجم العبوة | الشكل الدوائي» (مثل: 30 | Film-coated Tablet). إن كان حقل العبوة القديم يحوي «|» أو الشكل نفسه نعرضه كما هو دون تكرار.
function packLine(p) {
    const m = fixMetaOrder(p.meta || '').trim(), f = dispForm(p);
    if (!f || m.includes('|') || m.toLowerCase().includes(f.toLowerCase())) return m;
    return m ? m + ' | ' + f : f;
}
function dispParts(p, part) {
    // ثلاث مجموعات: «الاسم والتركيز | حجم العبوة (أو حجم الجزء عند البيع بالجزء) والشكل الدوائي | الشركة»
    const asPart = !!part && hasRetail(p);
    return { name: String(p.name || '').trim(), mid: [asPart ? subSizeOf(p) : fixMetaOrder(p.meta || '').trim(), dispForm(p)].filter(Boolean), brand: String(p.brand || '').trim() };
}
function dispName(p, part) { const d = dispParts(p, part); return [d.name, d.mid.join(' '), d.brand].filter(Boolean).join(' | '); }
function dispNameHtml(p, part) {
    const d = dispParts(p, part), sep = ' <span class="dn-sep">|</span> ';
    return [d.name ? '<bdi>' + escapeHtml(d.name) + '</bdi>' : '', d.mid.length ? d.mid.map(x => '<bdi>' + escapeHtml(x) + '</bdi>').join(' ') : '', d.brand ? '<bdi>' + escapeHtml(d.brand) + '</bdi>' : ''].filter(Boolean).join(sep);
}
function activeFilterCount() { return filCats.size + filDepts.size + filBrands.size + filForms.size + (filInStock ? 1 : 0) + (filNoCost ? 1 : 0); }

// الأصناف بعد تطبيق القسم/التبويب والفلاتر والبحث (مرتبة بالأقرب أولاً عند البحث)
function getFiltered(skipFilters) {
    const qNorm = normSearch(document.getElementById('searchInput').value);
    const qTokens = qNorm ? qNorm.split(' ') : [];
    const scored = [];
    getBaseFilteredByTab().forEach(p => {
        if (!skipFilters) {
            if ((filCats.size || filDepts.size) && !tfMatch({ d: filDepts, c: filCats }, deptsOf(p), catsOf(p))) return;
            if (filBrands.size && !filBrands.has(brandOf(p))) return;
            if (filForms.size && !filForms.has(formOf(p))) return;
            if (filInStock && !isInStock(p)) return;
            if (filNoCost && userRole === 'owner' && Number(p.costPrice) > 0) return;
        }
        const s = searchScore(p, qNorm, qTokens);
        if (s > 0) scored.push([p, s]);
    });
    if (qTokens.length) scored.sort((a, b) => b[1] - a[1]);
    const out = scored.map(x => x[0]);
    if (!qTokens.length && stockSort) { const f = SORTS[stockSort]; if (f) out.sort(f.cmp); }
    return out;
}
// ترتيب قائمة المخزن (زر الترتيب بجانب البحث)
const _sn = v => parseFloat(v) || 0;
const SORTS = {
    alpha: { t: 'أبجدي (أ - ي)', cmp: (a, b) => String(a.name || '').localeCompare(String(b.name || ''), 'ar') },
    alphaR: { t: 'أبجدي عكسي (ي - أ)', cmp: (a, b) => String(b.name || '').localeCompare(String(a.name || ''), 'ar') },
    newest: { t: 'الأحدث إضافة', cmp: (a, b) => _sn(b.id) - _sn(a.id) },
    oldest: { t: 'الأقدم إضافة', cmp: (a, b) => _sn(a.id) - _sn(b.id) },
    modified: { t: 'الأحدث تعديلاً', cmp: (a, b) => _sn(b.mt) - _sn(a.mt) || _sn(b.id) - _sn(a.id) },
    qtyLow: { t: 'الأقل كمية', cmp: (a, b) => _sn(a.qty) - _sn(b.qty) },
    qtyHigh: { t: 'الأكثر كمية', cmp: (a, b) => _sn(b.qty) - _sn(a.qty) },
    priceHigh: { t: 'الأعلى سعراً', cmp: (a, b) => _sn(b.price) - _sn(a.price) },
    priceLow: { t: 'الأقل سعراً', cmp: (a, b) => _sn(a.price) - _sn(b.price) },
    expiry: { t: 'الأقرب نفاذاً', cmp: (a, b) => { const x = getProductExpiryDates(a)[0] || '9999', y = getProductExpiryDates(b)[0] || '9999'; return x.localeCompare(y); } }
};
let stockSort = ''; try { stockSort = localStorage.getItem('diwanStockSort') || ''; if (!SORTS[stockSort]) stockSort = ''; } catch (e) { /* تجاهل */ }
function sortBtnMark() { const b = document.getElementById('sortBtn'); if (b) b.classList.toggle('on', !!stockSort); }
function setStockSort(k) { stockSort = SORTS[k] ? k : ''; try { localStorage.setItem('diwanStockSort', stockSort); } catch (e) { /* تجاهل */ } sortBtnMark(); renderAll(); }
const SORT_GROUPS = [['الاسم', ['alpha', 'alphaR']], ['التاريخ', ['newest', 'oldest', 'modified']], ['الكمية', ['qtyLow', 'qtyHigh']], ['السعر', ['priceHigh', 'priceLow']], ['الصلاحية', ['expiry']]];
function closeSortSheet() { const e = document.getElementById('sortSheetWrap'); if (!e) return; e.classList.remove('open'); setTimeout(() => e.remove(), 200); }
function openSortSheet() {
    closeSortSheet();
    const chk = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';
    const row = k => `<button type="button" class="srt-row ${stockSort === k ? 'on' : ''}" data-k="${k}"><span>${SORTS[k].t}</span><i>${stockSort === k ? chk : ''}</i></button>`;
    const w = document.createElement('div'); w.id = 'sortSheetWrap'; w.className = 'srt-wrap';
    w.innerHTML = `<div class="srt-bd"></div><div class="srt-sheet" role="dialog" aria-label="ترتيب المواد"><div class="srt-grab"></div>
        <div class="srt-head"><b>ترتيب المواد</b><button type="button" class="srt-x" aria-label="إغلاق">✕</button></div>
        <div class="srt-body">${SORT_GROUPS.map(([g, ks]) => `<div class="srt-gt">${g}</div><div class="srt-card">${ks.map(row).join('')}</div>`).join('')}
        <div class="srt-card srt-def">${stockSort ? `<button type="button" class="srt-row" data-k="">إلغاء الترتيب (الافتراضي)</button>` : ''}</div></div></div>`;
    document.body.appendChild(w);
    w.querySelector('.srt-bd').onclick = w.querySelector('.srt-x').onclick = closeSortSheet;
    w.querySelectorAll('.srt-row').forEach(r => r.onclick = () => { setStockSort(r.dataset.k); closeSortSheet(); });
    requestAnimationFrame(() => w.classList.add('open'));
}
setTimeout(sortBtnMark, 0);

function renderFilterChips() {
    const wrap = document.getElementById('activeFilters');
    const btn = document.getElementById('filterBtnCount');
    const n = activeFilterCount();
    if (btn) { btn.innerText = n; btn.style.display = n ? 'flex' : 'none'; if (btn.parentNode) btn.parentNode.classList.toggle('on', n > 0); }
    if (!wrap) return;
    if (!(filBrands.size + filForms.size + (filInStock ? 1 : 0) + (filNoCost ? 1 : 0))) { wrap.innerHTML = ''; wrap.style.display = 'none'; return; }
    const chip = (kind, v) => `<button type="button" class="af-chip" onclick="removeFilter('${kind}', this.dataset.v)" data-v="${escapeHtml(v)}"><span>${escapeHtml(v)}</span><b>✕</b></button>`;
    wrap.innerHTML = [...filBrands].map(v => chip('brand', v)).join('') + [...filForms].map(v => chip('form', v)).join('') +
        (filInStock ? `<button type="button" class="af-chip" onclick="removeFilter('stock')"><span>متوفر فقط</span><b>✕</b></button>` : '') +
        (filNoCost ? `<button type="button" class="af-chip" onclick="removeFilter('nocost')"><span>بلا سعر شراء</span><b>✕</b></button>` : '') +
        `<button type="button" class="af-clear" onclick="resetFilters()">مسح الكل</button>`;
    wrap.style.display = 'flex';
}
function removeFilter(kind, v) {
    if (kind === 'cat') filCats.delete(v); else if (kind === 'brand') filBrands.delete(v); else if (kind === 'form') filForms.delete(v); else if (kind === 'nocost') filNoCost = false; else filInStock = false;
    renderAll(); if (isFilterSheetOpen()) renderFilterSheet();
}
function resetFilters() { clearFilterState(); renderAll(); if (isFilterSheetOpen()) renderFilterSheet(); }
function isFilterSheetOpen() { const s = document.getElementById('filterSheet'); return !!(s && s.classList.contains('open')); }
function toggleFilter(kind, v) {
    const set = kind === 'cat' ? filCats : kind === 'brand' ? filBrands : filForms;
    if (set.has(v)) set.delete(v); else set.add(v);
    renderAll(); renderFilterSheet();
}
function toggleNoCostFilter() { filNoCost = !filNoCost; renderAll(); renderFilterSheet(); }
function toggleInStockFilter() { filInStock = !filInStock; renderAll(); renderFilterSheet(); }
// شجرة الأقسام والتصنيفات لفلتر taxfilter.js (المخزن وإعدادات الطبيب)
function tfAdminTree() {
    const used = new Set(), placed = new Set(); products.forEach(p => catsOf(p).forEach(c => used.add(c)));
    const tree = deptList().map(dp => { const cats = (deptSubs[dp] || []).filter(c => subCategories.includes(c) && (!taxLegacy.c.includes(c) || used.has(c))); cats.forEach(c => placed.add(c)); return { k: dp, n: dp, cats: cats.map(c => ({ k: c, n: c })) }; });
    const orph = [...used].filter(c => !placed.has(c)); if (orph.length) tree.push({ k: '__other', n: 'تصنيفات أخرى', virtual: true, cats: orph.map(c => ({ k: c, n: c })) });
    return tree;
}
function tfAdminCounter(list) {
    const dm = new Map(), cm = new Map(); list.forEach(p => { deptsOf(p).forEach(k => dm.set(k, (dm.get(k) || 0) + 1)); catsOf(p).forEach(k => cm.set(k, (cm.get(k) || 0) + 1)); });
    return (kind, k) => (kind === 'd' ? dm : cm).get(k) || 0;
}
let fsTreeCfg = null;
function fsMountTree() {
    const host = document.getElementById('fsTree'); if (!host) return;
    fsTreeCfg = fsTreeCfg || { open: new Set(), q: '' };
    Object.assign(fsTreeCfg, { noFoot: true, tree: tfAdminTree(), sel: { d: filDepts, c: filCats }, count: tfAdminCounter(getBaseFilteredByTab()), onChange() { renderAll(); fsUpdateFoot(); }, onDone() { closeFilterSheet(); } });
    tfMount(host, fsTreeCfg);
}
function fsUpdateFoot() {
    const a = document.querySelector('#filterContent .fs-apply'); if (a) a.textContent = 'عرض ' + getFiltered().length + ' صنف';
    const c = document.querySelector('#filterContent .fs-foot .icon-btn'); if (c) c.disabled = !activeFilterCount();
}
let ddOpen = '';                       // القائمة المنسدلة المفتوحة حالياً في نافذة التصفية
const ddQuery = { cat: '', brand: '', form: '' };
function openFilterSheet() {
    ddOpen = ''; ddQuery.cat = ddQuery.brand = ddQuery.form = '';
    renderFilterSheet();
    document.getElementById('filterBackdrop').classList.add('open');
    document.getElementById('filterSheet').classList.add('open');
}
function closeFilterSheet() {
    document.getElementById('filterBackdrop').classList.remove('open');
    document.getElementById('filterSheet').classList.remove('open');
}
function toggleDD(kind) { ddOpen = ddOpen === kind ? '' : kind; if (ddQuery[kind] != null) ddQuery[kind] = ''; renderFilterSheet(); }
function onDDSearch(kind, v) { ddQuery[kind] = v; renderFilterSheet(kind); }
function renderFilterSheet(focusKind) {
    const box = document.getElementById('filterContent');
    if (!box) return;
    const oldBody = box.querySelector('.fs-body');
    const scroll = oldBody ? oldBody.scrollTop : 0;
    const base = getBaseFilteredByTab();
    const count = (arr, fn) => { const m = new Map(); arr.forEach(p => { const ks = fn(p); (Array.isArray(ks) ? ks : [ks]).forEach(k => m.set(k, (m.get(k) || 0) + 1)); }); return m; };
    const lists = {
        cat: [...count(base, catsOf)].filter(([k]) => k).sort((a, b) => subCategories.indexOf(a[0]) - subCategories.indexOf(b[0])),
        brand: [...count(base, brandOf)].sort((a, b) => a[0].localeCompare(b[0])),
        form: [...count(base, formOf)].filter(e => e[0]).sort((a, b) => b[1] - a[1])
    };
    const sets = { cat: filCats, brand: filBrands, form: filForms };
    const titles = { cat: 'التصنيف', brand: 'الشركة', form: 'الشكل الدوائي' };
    const dd = kind => {
        const items = lists[kind], set = sets[kind];
        if (!items.length) return '';
        const open = ddOpen === kind;
        const q = ddQuery[kind].trim().toLowerCase();
        const shown = q ? items.filter(([k]) => k.toLowerCase().includes(q)) : items;
        const summary = set.size === 0 ? 'الكل' : set.size === 1 ? [...set][0] : set.size + ' مختارة';
        return `<div class="fs-dd ${open ? 'open' : ''}">
            <button type="button" class="fs-dd-trigger ${set.size ? 'has' : ''}" onclick="toggleDD('${kind}')" aria-expanded="${open}">
                <span class="fs-dd-title">${titles[kind]}</span><em dir="auto">${escapeHtml(summary)}</em><i>▾</i>
            </button>
            ${open ? `<div class="fs-dd-panel">
                ${items.length > 8 ? `<input type="search" class="fs-search" data-kind="${kind}" placeholder="ابحث..." value="${escapeHtml(ddQuery[kind])}" oninput="onDDSearch('${kind}', this.value)">` : ''}
                <div class="fs-dd-list">${shown.map(([name, n]) => `
                    <label class="fs-dd-row ${set.has(name) ? 'on' : ''}"><input type="checkbox" ${set.has(name) ? 'checked' : ''} data-v="${escapeHtml(name)}" onchange="toggleFilter('${kind}', this.dataset.v)"><span ${kind === 'brand' ? 'dir="ltr"' : ''}>${escapeHtml(name)}</span><b>${n}</b></label>`).join('') || '<div class="fs-none">لا نتائج</div>'}</div>
            </div>` : ''}
        </div>`;
    };
    const total = getFiltered().length;
    box.innerHTML = `
        <div class="fs-head"><h3>تصفية الأصناف</h3><button type="button" class="fs-x" onclick="closeFilterSheet()" aria-label="إغلاق">✕</button></div>
        <div class="fs-body">
            <button type="button" class="fs-switch ${filInStock ? 'on' : ''}" onclick="toggleInStockFilter()"><span>المتوفر فقط</span><i></i></button>
            ${userRole === 'owner' ? `<button type="button" class="fs-switch ${filNoCost ? 'on' : ''}" onclick="toggleNoCostFilter()"><span>بلا سعر شراء</span><i></i></button>` : ''}
            ${lists.form.length ? `<div class="fs-sec">${dd('form')}</div>` : ''}
            <div class="fs-sec"><div class="fs-dd ${ddOpen === 'tree' ? 'open' : ''}">
                <button type="button" class="fs-dd-trigger ${filDepts.size + filCats.size ? 'has' : ''}" onclick="toggleDD('tree')" aria-expanded="${ddOpen === 'tree'}">
                    <span class="fs-dd-title">الأقسام والتصنيفات</span><em dir="auto">${filDepts.size + filCats.size ? (filDepts.size + filCats.size) + ' مختارة' : 'الكل'}</em><i>▾</i>
                </button>
                ${ddOpen === 'tree' ? '<div class="fs-dd-panel"><div id="fsTree" class="fs-tree"></div></div>' : ''}
            </div></div>
            ${lists.brand.length ? `<div class="fs-sec">${dd('brand')}</div>` : ''}
        </div>
        <div class="fs-foot">
            <button type="button" class="icon-btn" onclick="resetFilters()" ${activeFilterCount() ? '' : 'disabled'}>مسح الكل</button>
            <button type="button" class="icon-btn primary-btn fs-apply" onclick="closeFilterSheet()">عرض ${total} صنف</button>
        </div>`;
    fsMountTree();
    const nb = box.querySelector('.fs-body'); if (nb) nb.scrollTop = scroll;
    if (focusKind) { const i = box.querySelector('.fs-search[data-kind="' + focusKind + '"]'); if (i) { i.focus(); const l = i.value.length; try { i.setSelectionRange(l, l); } catch (e) {} } }
}

function handleSearch() {
    const q = document.getElementById('searchInput').value;
    document.getElementById('clearSearchBtn').style.display = q.length > 0 ? 'flex' : 'none';
    renderAll();
    scheduleMissCheck(q);   // تسجيل البحث الفاشل (بعد توقف المستخدم عن الكتابة)
}

function clearSearch() {
    document.getElementById('searchInput').value = '';
    document.getElementById('clearSearchBtn').style.display = 'none';
    renderAll();
}

function productCardHtml(p, tagHtml) {
    const badge = getFormBadge(p);
        const dotCls = isInStock(p) ? ((IS_ADMIN_PAGE && isLowStock(p)) ? 'status-dot low' : 'status-dot') : 'status-dot out';
 const cleanMeta = escapeHtml(packLine(p));
        return `
            <div class="bento-card" onclick="openSheet(${p.id})">
                <div class="bento-img-wrap">
                    <span class="${dotCls}" id="qd_${p.id}" style="top:10px; right:10px;"></span>
                    ${badge.txt ? `<span class="form-badge ${badge.cls} bento-badge-top">${escapeHtml(badge.txt)}</span>` : ''}${tagHtml || ''}
                    <img src="${escapeHtml(p.img || '')}" alt="" loading="lazy" decoding="async" onload="this.classList.add('loaded')" onerror="this.src='data:image/svg+xml;utf8,<svg xmlns=%22http://www.w3.org/2000/svg%22 width=%2248%22 height=%2248%22 viewBox=%220 0 24 24%22 fill=%22none%22 stroke=%22%2394a3b8%22 stroke-width=%221.5%22><rect x=%223%22 y=%223%22 width=%2218%22 height=%2218%22 rx=%224%22/><circle cx=%228.5%22 cy=%228.5%22 r=%221.5%22/><path d=%22M21 15l-5-5L5 21%22/></svg>'">
                </div>
                <div class="bento-body">
                    <div class="bento-brand">${escapeHtml(p.brand)}</div>
                    <div class="bento-title">${escapeHtml(p.name)}</div>
                    <div class="bento-price" style="font-weight: 900; color: #b45309; font-size: 0.9rem; margin-bottom: 5px;">${p.price ? fmtNum(p.price) + ' د.ع' : (IS_ADMIN_PAGE ? '0 د.ع' : '')}</div>
                    <div class="bento-sub" dir="ltr">&lrm;${cleanMeta}</div>
                    ${(!IS_ADMIN_PAGE || !can('stockEdit')) ? '' : `<div class="quick-qty" onclick="event.stopPropagation()">
                        <button type="button" aria-label="إنقاص الكمية" onclick="quickQty(${p.id}, -1, event)">−</button>
                        <span class="qs-num" id="qs_${p.id}"${hasRetail(p) ? ` onclick="openCountDialog(${p.id})" title="تعديل العلب والأجزاء" style="cursor:pointer;text-decoration:underline dotted"` : ''}>${qtyShort(p)}</span>
                        <button type="button" aria-label="زيادة الكمية" onclick="quickQty(${p.id}, 1, event)">+</button>
                    </div>`}
                </div>
            </div>
        `;
}

function renderAll() {
    renderBottomNav();
    renderDepartmentsBar();
    renderFilterChips();
    updateExpiryBadge(); // تحديث عداد جرس الصلاحية للصيدلي

    const tabTitle = getTabTitle();
    document.getElementById('sectionLabel').innerText = `${activeDept === ALL_DEPTS ? ALL_DEPTS_LABEL : activeDept} • ${tabTitle}`;

    const filtered = getFiltered();
    // نفس البحث والتصفية والترتيب = تحديث للبيانات فقط (حفظ تعديل، كمية...): نبقى على نفس الموضع ولا نعود لأول القائمة
    const _sig = JSON.stringify([document.getElementById('searchInput').value, [...filCats], [...filDepts], [...filBrands], [...filForms], filInStock, filNoCost, mainTab, activeDept, stockSort]);
    const _box = document.getElementById('itemsContainer');
    const _same = window.__rsig === _sig && _box && _box.children.length > 1;
    const keepY = _same ? window.scrollY : 0, keepN = _same ? _box.querySelectorAll(':scope > :not(.lz-sentinel)').length : 0;
    window.__rsig = _sig;

    document.getElementById('countLabel').innerText = `${filtered.length} صنف`;
    const container = document.getElementById('itemsContainer');

    if (!filtered.length) {
        const rawQ = document.getElementById('searchInput').value.trim();
        const outTab = mainTab === 'out' && !rawQ;
        container.innerHTML = `<div class="empty-state empty-wide">
            <div class="empty-ico">${outTab ? '🎉' : '🔎'}</div>
            <div>${outTab ? (IS_ADMIN_PAGE ? 'لا توجد نواقص الآن' : 'كل الأصناف متوفرة حالياً') : rawQ ? 'لا توجد نتائج لـ «' + escapeHtml(rawQ) + '»' : activeFilterCount() ? 'لا توجد أصناف تطابق الفلاتر المختارة' : 'لا توجد أصناف هنا بعد'}</div>
            ${rawQ ? '<button type="button" class="empty-btn" onclick="clearSearch()">مسح البحث</button>' : (activeFilterCount() ? '<button type="button" class="empty-btn" onclick="resetFilters()">مسح الفلاتر</button>' : '')}
        </div>`;
        return;
    }

    lazyFill(container, filtered, p => productCardHtml(p), 48, 'div', keepN);
    if (keepY > 0) window.scrollTo({ top: keepY, behavior: 'instant' });
}
// عرض تدريجي: تُرسم أول دفعة فقط، وتُضاف البقية عند الاقتراب من نهاية القائمة (يمنع تجمّد الصفحة مع آلاف الأصناف)
function lazyFill(container, list, htmlFn, size, kind, initial) {
    if (container.__lz) { container.__lz.disconnect(); container.__lz = null; }
    size = size || 48;
    let n = Math.min(Math.max(size, initial || 0), list.length);
    const head = list.slice(0, n).map(htmlFn).join('');
    if (kind === 'tbody') { container.innerHTML = head; } else { container.innerHTML = head; }
    if (n >= list.length) return;
    const s = document.createElement(kind === 'tbody' ? 'tr' : 'div'); s.className = 'lz-sentinel';
    if (kind === 'tbody') { s.innerHTML = '<td colspan="9" style="height:1px;padding:0;border:0"></td>'; } else { s.style.cssText = 'grid-column:1/-1;height:1px;pointer-events:none'; }
    container.appendChild(s);
    const io = new IntersectionObserver(es => {
        if (!es.some(e => e.isIntersecting)) return;
        const part = list.slice(n, n + size); n += part.length;
        s.insertAdjacentHTML('beforebegin', part.map(htmlFn).join(''));
        if (n >= list.length) { io.disconnect(); s.remove(); container.__lz = null; } else { io.unobserve(s); io.observe(s); }
    }, { rootMargin: '900px 0px' });
    io.observe(s); container.__lz = io;
}
// أيقونات المشاركة: واتساب وانستغرام (مساران رسميان من Simple Icons)
const SHARE_WA_SVG = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" width="22" height="22"><path d="M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z"/></svg>';
const SHARE_IG_SVG = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" width="22" height="22"><path d="M7.0301.084c-1.2768.0602-2.1487.264-2.911.5634-.7888.3075-1.4575.72-2.1228 1.3877-.6652.6677-1.075 1.3368-1.3802 2.127-.2954.7638-.4956 1.6365-.552 2.914-.0564 1.2775-.0689 1.6882-.0626 4.947.0062 3.2586.0206 3.6671.0825 4.9473.061 1.2765.264 2.1482.5635 2.9107.308.7889.72 1.4573 1.388 2.1228.6679.6655 1.3365 1.0743 2.1285 1.38.7632.295 1.6361.4961 2.9134.552 1.2773.056 1.6884.069 4.9462.0627 3.2578-.0062 3.668-.0207 4.9478-.0814 1.28-.0607 2.147-.2652 2.9098-.5633.7889-.3086 1.4578-.72 2.1228-1.3881.665-.6682 1.0745-1.3378 1.3795-2.1284.2957-.7632.4966-1.636.552-2.9124.056-1.2809.0692-1.6898.063-4.948-.0063-3.2583-.021-3.6668-.0817-4.9465-.0607-1.2797-.264-2.1487-.5633-2.9117-.3084-.7889-.72-1.4568-1.3876-2.1228C21.2982 1.33 20.628.9208 19.8378.6165 19.074.321 18.2017.1197 16.9244.0645 15.6471.0093 15.236-.005 11.977.0014 8.718.0076 8.31.0215 7.0301.0839m.1402 21.6932c-1.17-.0509-1.8053-.2453-2.2287-.408-.5606-.216-.96-.4771-1.3819-.895-.422-.4178-.6811-.8186-.9-1.378-.1644-.4234-.3624-1.058-.4171-2.228-.0595-1.2645-.072-1.6442-.079-4.848-.007-3.2037.0053-3.583.0607-4.848.05-1.169.2456-1.805.408-2.2282.216-.5613.4762-.96.895-1.3816.4188-.4217.8184-.6814 1.3783-.9003.423-.1651 1.0575-.3614 2.227-.4171 1.2655-.06 1.6447-.072 4.848-.079 3.2033-.007 3.5835.005 4.8495.0608 1.169.0508 1.8053.2445 2.228.408.5608.216.96.4754 1.3816.895.4217.4194.6816.8176.9005 1.3787.1653.4217.3617 1.056.4169 2.2263.0602 1.2655.0739 1.645.0796 4.848.0058 3.203-.0055 3.5834-.061 4.848-.051 1.17-.245 1.8055-.408 2.2294-.216.5604-.4763.96-.8954 1.3814-.419.4215-.8181.6811-1.3783.9-.4224.1649-1.0577.3617-2.2262.4174-1.2656.0595-1.6448.072-4.8493.079-3.2045.007-3.5825-.006-4.848-.0608M16.953 5.5864A1.44 1.44 0 1 0 18.39 4.144a1.44 1.44 0 0 0-1.437 1.4424M5.8385 12.012c.0067 3.4032 2.7706 6.1557 6.173 6.1493 3.4026-.0065 6.157-2.7701 6.1506-6.1733-.0065-3.4032-2.771-6.1565-6.174-6.1498-3.403.0067-6.156 2.771-6.1496 6.1738M8 12.0077a4 4 0 1 1 4.008 3.9921A3.9996 3.9996 0 0 1 8 12.0077"/></svg>';
function openSheet(id) {
    const p = products.find(x => x.id === id);
    if (!p) return;
    currentOpenId = id;
    const badge = getFormBadge(p);
    const cleanMeta = escapeHtml(packLine(p));
    const formattedPrice = p.price ? fmtNum(p.price) : 0;
    const priceTxt = '';
    const priceNum = p.price ? formattedPrice : (IS_ADMIN_PAGE ? '0' : '');
    const priceHtml = priceNum !== '' ? `<div class="sheet-price"><bdi>${priceNum}</bdi> <small>د.ع</small></div>` : '';
    const stockTag = isInStock(p)
        ? `<span class="form-badge" style="background:#dcfce7; color:#15803d;">متوفر${IS_ADMIN_PAGE ? ' (' + ((parseInt(p.loose) || 0) > 0 && hasRetail(p) ? (parseInt(p.qty) || 0) + ' + ' + (parseInt(p.loose) || 0) : (p.qty || 0)) + ')' : ''}${priceTxt}</span>`
        : `<span class="form-badge" style="background:#fee2e2; color:#b91c1c;">${IS_ADMIN_PAGE ? 'نافذ (0)' : 'غير متوفر'}${priceTxt}</span>`;

    // سطر تاريخ النفاذ داخل لوحة الصيدلي فقط
    const btList = p.bt ? getBatches(p).filter(b => b.e) : null;
    const expDates = btList ? [...new Set(btList.map(b => b.e).concat(btDateOnly(p)))].sort() : getProductExpiryDates(p);
    const btCnt = {}; (btList || []).forEach(b => { (btCnt[b.e] = btCnt[b.e] || []).push(btFmt(b, p) + (b.pr ? ' (' + fmtNum(b.pr) + ' د.ع)' : '')); });
    const expiryInfo = expDates.length
        ? `<div class="sab-line"><span class="sab-k">📅 ${expDates.length > 1 ? 'تواريخ النفاذ' : 'تاريخ النفاذ'}</span><span class="sab-v">${expDates.map(dt => {
            const st = getExpiryStatus(dt);
            return `<span style="display:inline-block; margin:0 0 3px 4px; padding:2px 9px; border-radius:6px; background:${st ? st.bg : '#f1f5f9'}; color:${st ? st.color : '#334155'};"><bdi dir="ltr">${escapeHtml(dt)}</bdi>${btCnt[dt] ? ' × <bdi>' + btCnt[dt].join(' + ') + '</bdi>' : ''}</span>`;
        }).join('')}</span></div>`
        : `<div class="sab-line sab-muted"><span class="sab-k">📅 تاريخ النفاذ</span><span class="sab-v">غير محدد</span></div>`;

    const lowInfo = isLowStock(p)
        ? `<div class="sab-low">⚠️ كمية قليلة</div>`
        : '';
    const retailInfo = hasRetail(p)
        ? `<div class="sheet-section" style="font-size:0.84rem; font-weight:700;">🧩 تُباع بالتجزئة: <b><bdi>${escapeHtml(subTypeOf(p))}</bdi></b> بسعر <b><bdi>${fmtMoney(subPriceOf(p))} د.ع</bdi></b> <span style="color:var(--text-sub); font-weight:600;">(العبوة = ${subCountOf(p)} ${escapeHtml(subTypeOf(p))})</span></div>` : '';
    const altHtml = buildAlternativesHtml(p);
    const activeLine = p.activeIngredient
        ? `<p dir="ltr" class="sheet-active">${escapeHtml(p.activeIngredient)}</p>`
        : '';

    document.getElementById('sheetContent').innerHTML = `
        <div class="sheet-top"><button type="button" class="sh-back" onclick="closeSheet()"><i>›</i> رجوع</button>${IS_ADMIN_PAGE && typeof catMergeStart === 'function' && (userRole === 'owner' || (typeof can === 'function' && can('stockEdit'))) ? `<button type="button" class="cat-btn cat-merge sheet-merge" onclick="catMergeStart(${p.id})" title="ضم لمادة أخرى" aria-label="ضم لمادة أخرى">⇄</button>` : ''}</div>
        <div class="sheet-header">
            <div class="sheet-img-box${p.img ? '' : ' noimg'}" onclick="${IS_ADMIN_PAGE ? `sheetImgTap(${p.id})` : `zoomImage(this.dataset.img)`}" data-img="${escapeHtml(p.img || '')}">${IS_ADMIN_PAGE ? `<span class="img-edit-tag">${p.img ? '🔍' : '📷'}</span>` : ''}
                ${p.img ? `<img src="${escapeHtml(p.img)}" alt="" onerror="this.parentNode.classList.add('noimg');this.remove()">` : ''}
            </div>
            <div class="sheet-title-area">
                <div class="sheet-brand">${escapeHtml(p.brand)}</div>
                <div class="sheet-name sel-ok" dir="ltr" style="text-align:right;">${escapeHtml(p.name)}</div>
                ${priceHtml}
                <div class="sheet-badges">
                    ${stockTag}
                    ${badge.txt ? `<span class="form-badge ${badge.cls}">${escapeHtml(badge.txt)}</span>` : ''}
                </div>
            </div>
        </div>

        <div class="sheet-section">
            <h4>التركيب والاستخدام الطبي</h4>
            ${activeLine}
            ${p.details ? `<p>${escapeHtml(p.details)}</p>` : ''}
            <h4 style="margin-top:10px;">العبوة | الشكل الدوائي</h4>
            <p dir="ltr" class="sheet-pack">&lrm;${cleanMeta}</p>
        </div>

        ${(!IS_ADMIN_PAGE || !can('stockEdit')) ? '' : `<div class="sheet-admin-box">
            <div class="sab-head">⚙️ تحكم الصيدلي المباشر</div>
            <div class="sab-qty">
                <div class="sab-qk">الكمية${lowInfo}</div>
                <div class="admin-row"><div class="qty-control-lg">
                    <button type="button" aria-label="إنقاص الكمية" onclick="updateItemQty(${p.id}, -1)">&minus;</button>
                    <span style="font-weight:800; min-width:28px; text-align:center;${hasRetail(p) ? 'cursor:pointer;text-decoration:underline dotted;' : ''}" ${hasRetail(p) ? `onclick="openCountDialog(${p.id})" title="تعديل العلب والأجزاء"` : ''}>${stockLabel(p)}${hasRetail(p) ? ' ✎' : ''}</span>
                    <button type="button" aria-label="زيادة الكمية" onclick="updateItemQty(${p.id}, 1)">+</button>
                </div></div>
            </div>
            ${expiryInfo}${pricingInfoHtml(p)}${typeof lastPurchaseHtml === 'function' ? lastPurchaseHtml(p) : ''}
            <div class="act-grid">
                <button class="icon-btn" onclick="window.__sheetRet = ${p.id}; closeSheet(); openFormModal(${p.id});">✏️ تعديل الصنف</button>
                ${typeof lgxOpen === 'function' ? `<button class="icon-btn" onclick="closeSheet(); showView('purch'); puTab('exp'); lgxOpen('exp',{pid:${p.id}});">🗑️ منتهي / تالف</button>
                <button class="icon-btn" onclick="closeSheet(); showView('purch'); puTab('xfer'); lgxOpen('xfer',{pid:${p.id}});">🔁 مناقلة</button>
                <button class="icon-btn" onclick="closeSheet(); showView('purch'); puTab('ret'); lgOpenReturn({pid:${p.id}});">↩️ إرجاع لمذخر</button>` : ''}
                <button class="icon-btn act-del" onclick="deleteItem(${p.id})">🗑️ حذف الصنف</button>
            </div>
        </div>`}

        ${retailInfo}
        ${altHtml}

        <!-- أزرار مشاركة المنتج إلى واتساب أو دايركت انستغرام -->
        ${IS_ADMIN_PAGE ? '' : `<div class="share-row">
            <button class="share-btn share-wa" onclick="shareProduct(${p.id}, 'whatsapp')">
                ${SHARE_WA_SVG} <span>مشاركة واتساب</span>
            </button>
            <button class="share-btn share-ig" onclick="shareProduct(${p.id}, 'instagram')">
                ${SHARE_IG_SVG} <span>دايركت انستغرام</span>
            </button>
        </div>`}
    `;

    document.getElementById('sheetBackdrop').classList.add('open');
    document.getElementById('bottomSheet').classList.add('open');
}

function closeSheet() {
    document.getElementById('sheetBackdrop').classList.remove('open');
    document.getElementById('bottomSheet').classList.remove('open');
    currentOpenId = null;
    // تنظيف الرابط في الأعلى بعد إغلاق نافذة الدواء
    if (window.location.search.includes('product=')) {
        window.history.replaceState({}, document.title, window.location.pathname);
    }
}

function updateItemQty(id, delta) {
    if (!writesAllowed()) return;
    const p = products.find(x => x.id === id);
    if (!p) return;
    const oldQty = parseInt(p.qty) || 0;
    p.qty = Math.max(0, oldQty + delta);
    saveProductsDelta([{ p, dq: p.qty - oldQty, dl: 0, mark: true }]);
    logAction('qty', p, [{ f: 'الكمية', from: String(oldQty), to: String(p.qty) }]);
    renderAll();
    openSheet(id);
}

function populateModalSelects() {
    refreshActiveDatalist();
    document.getElementById('fDepartment').innerHTML = deptList().map(d => `<option value="${escapeHtml(d)}">${escapeHtml(d)}</option>`).join('');
    refreshCatSelect();
}
function refreshCatSelect(keep) {   // تصنيفات القسم المختار فقط. keep = قيمة المادة الحالية (تبقى حتى لو قديمة)
    const ds = document.getElementById('fDepartment'), cs = document.getElementById('fCategory'); if (!cs) return;
    const prev = cs.value;
    cs.innerHTML = subsFor(ds ? ds.value : '', keep).map(c => `<option value="${escapeHtml(c)}">${escapeHtml(c)}</option>`).join('');
    const want = keep !== undefined && keep !== '' ? keep : prev;
    if (want && [...cs.options].some(o => o.value === want)) cs.value = want;
}
function onDeptChanged() { refreshCatSelect(); refreshExtraChips('dept'); refreshExtraChips('cat'); }

// ---- الاختيار المتعدد في نموذج الصنف ----
// القسم والتصنيف: قائمة منسدلة واحدة (بحث + إضافة + تعديل + حذف). التبويبات: شرائح بسيطة.
const EXTRA_KINDS = {
    dept: { box: 'fExtraDepts', primary: 'fDepartment', combo: true,  list: () => departments,   noun: 'قسم',    placeholder: 'اختر أقساماً إضافية...' },
    cat:  { box: 'fExtraCats',  primary: 'fCategory',   combo: true,  list: () => subCategories, noun: 'تصنيف',  placeholder: 'اختر تصنيفات إضافية...' }
};
const extraSel = { dept: new Set(), cat: new Set() };
const xcState = { dept: { open: false, q: '' }, cat: { open: false, q: '' } };

function primaryOf(kind) { return (document.getElementById(EXTRA_KINDS[kind].primary) || {}).value || ''; }

function getExtraSelection(kind) {
    const k = EXTRA_KINDS[kind];
    if (k.combo) {
        const prim = primaryOf(kind);
        return k.list().filter(x => extraSel[kind].has(x) && x !== prim);
    }
    const box = document.getElementById(k.box);
    if (!box) return [];
    return Array.from(box.querySelectorAll('input[type=checkbox]:checked')).map(i => i.value);
}

function renderXcTags(kind) {
    const el = document.getElementById('xcTags_' + kind);
    if (!el) return;
    const sel = getExtraSelection(kind);
    el.innerHTML = (sel.length
        ? sel.map(n => `<span class="xc-tag">${escapeHtml(n)}</span>`).join('')
        : `<span class="xc-ph">${EXTRA_KINDS[kind].placeholder}</span>`) + '<span class="xc-caret">▾</span>';
}

function renderExtraCombo(kind) {
    const k = EXTRA_KINDS[kind];
    const box = document.getElementById(k.box);
    if (!box) return;
    const prim = primaryOf(kind);
    const q = xcState[kind].q;
    const items = k.list().map((name, i) => ({ name, i })).filter(o => o.name !== prim);
    box.innerHTML = `
        <button type="button" class="xc-trigger" id="xcTags_${kind}" onclick="toggleXc('${kind}')"></button>
        <div class="xc-panel" id="xcPanel_${kind}" ${xcState[kind].open ? '' : 'hidden'}>
            <input type="search" class="xc-search" id="xcSearch_${kind}" placeholder="🔍 ابحث..." value="${escapeHtml(q)}" oninput="filterXc('${kind}', this.value)">
            <div class="xc-list">
                ${items.map(o => `
                    <div class="xc-item" data-name="${escapeHtml(o.name.toLowerCase())}">
                        <label class="xc-check"><input type="checkbox" ${extraSel[kind].has(o.name) ? 'checked' : ''} onchange="toggleXcOpt('${kind}', ${o.i}, this.checked)"><span>${escapeHtml(o.name)}</span></label>
                        <button type="button" class="xc-mini" title="تعديل الاسم" onclick="xcRename('${kind}', ${o.i})">✏️</button>
                        <button type="button" class="xc-mini xc-del" title="حذف" onclick="xcDelete('${kind}', ${o.i})">🗑️</button>
                    </div>`).join('') || '<div class="xc-empty">لا توجد خيارات أخرى</div>'}
                <div class="xc-empty" id="xcNone_${kind}" hidden>لا توجد نتائج</div>
            </div>
            <div class="xc-add">
                <input type="text" id="xcNew_${kind}" placeholder="➕ ${k.noun} جديد..." onkeydown="if(event.key==='Enter'){event.preventDefault();xcAdd('${kind}');}">
                <button type="button" onclick="xcAdd('${kind}')">إضافة</button>
            </div>
        </div>`;
    renderXcTags(kind);
    if (q) filterXc(kind, q);
}

function toggleXc(kind) {
    xcState[kind].open = !xcState[kind].open;
    const p = document.getElementById('xcPanel_' + kind);
    if (p) p.hidden = !xcState[kind].open;
}

function filterXc(kind, text) {
    const q = String(text || '').trim().toLowerCase();
    xcState[kind].q = text || '';
    const box = document.getElementById(EXTRA_KINDS[kind].box);
    if (!box) return;
    let shown = 0;
    box.querySelectorAll('.xc-item').forEach(it => {
        const ok = !q || (it.dataset.name || '').includes(q);
        it.style.display = ok ? '' : 'none';
        if (ok) shown++;
    });
    const none = document.getElementById('xcNone_' + kind);
    if (none) none.hidden = shown > 0 || !box.querySelector('.xc-item');
}

function toggleXcOpt(kind, index, checked) {
    const name = EXTRA_KINDS[kind].list()[index];
    if (name === undefined) return;
    if (checked) extraSel[kind].add(name); else extraSel[kind].delete(name);
    renderXcTags(kind);
}

// إعادة بناء قوائم الاختيار في النموذج مع الاحتفاظ بالقيم الأساسية
function repopulateFormSelects(keepDept, keepCat) {
    populateModalSelects();
    const dsel = document.getElementById('fDepartment'), csel = document.getElementById('fCategory');
    if (dsel) { if (departments.includes(keepDept) && ![...dsel.options].some(o => o.value === keepDept)) dsel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(keepDept)}">${escapeHtml(keepDept)}</option>`); dsel.value = departments.includes(keepDept) ? keepDept : deptList()[0]; }
    if (csel) { refreshCatSelect(keepCat); if (!subCategories.includes(keepCat)) csel.value = csel.options[0] ? csel.options[0].value : ''; }
    ['dept', 'cat'].forEach(k => {
        extraSel[k] = new Set(Array.from(extraSel[k]).filter(x => EXTRA_KINDS[k].list().includes(x)));
        renderExtraCombo(k);
    });
}

function xcAdd(kind) {
    const inp = document.getElementById('xcNew_' + kind);
    const val = ((inp && inp.value) || '').trim();
    if (!val) return;
    const list = EXTRA_KINDS[kind].list();
    const keepD = primaryOf('dept'), keepC = primaryOf('cat');
    if (list.includes(val)) { extraSel[kind].add(val); }
    else { list.push(val); extraSel[kind].add(val); if (kind === 'cat' && keepD && deptSubs[keepD]) deptSubs[keepD].push(val); pushToCloud(true); }
    renderManagerLists();
    repopulateFormSelects(keepD, keepC);
    renderAll();
    const again = document.getElementById('xcNew_' + kind);
    if (again) again.value = '';
}

async function xcRename(kind, index) {
    const list = EXTRA_KINDS[kind].list();
    const old = list[index];
    const keepD = primaryOf('dept'), keepC = primaryOf('cat');
    if (kind === 'dept') await renameDepartment(index); else await renameSubCategory(index);   // التسمية غير متزامنة (نافذة إدخال): ننتظرها وإلا لا يرى النموذج الاسم الجديد
    const now = list[index];
    if (now !== old) {
        if (extraSel[kind].has(old)) { extraSel[kind].delete(old); extraSel[kind].add(now); }
    }
    repopulateFormSelects(keepD === old ? now : keepD, keepC === old ? now : keepC);
}

// حذف قسم/تصنيف: الأصناف التي كان أساسياً لها تنتقل لأول خيار إضافي لها، وإلا لأول عنصر متبقٍ
let _rmTouched = [];   // المواد التي تغيّرت بسبب آخر حذف لعنصر قائمة (لحفظها وحدها بدل رفع كل الأصناف)
async function removeListItem(kind, index) {
    const list = EXTRA_KINDS[kind].list();
    const name = list[index];
    if (name === undefined) return false;
    if ((kind === 'dept' ? taxLegacy.d : taxLegacy.c).includes(name)) {   // القديم: لا يُحذف نهائياً وفيه مواد
        const n = products.filter(p => kind === 'dept' ? (p.department === name || extrasOf(p.extraDepartments).includes(name)) : (p.category === name || extrasOf(p.extraCategories).includes(name))).length;
        if (n > 0) { await Swal.fire({ icon: 'info', title: 'لا يمكن حذفه الآن', text: 'فيه ' + n + ' مادة مربوطة بـ«' + name + '». انقلها لقسم/تصنيف جديد أولاً، وبعدها يُحذف أو يختفي لوحده.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return false; }
    }
    if (list.length <= 1) {
        await Swal.fire({ icon: 'info', title: 'لا يمكن الحذف', text: 'يجب أن يبقى ' + EXTRA_KINDS[kind].noun + ' واحد على الأقل.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        return false;
    }
    const field = kind === 'dept' ? 'department' : 'category';
    const extra = kind === 'dept' ? 'extraDepartments' : 'extraCategories';
    const fallback = list.find(x => x !== name);
    const affected = products.filter(p => p[field] === name || extrasOf(p[extra]).includes(name));
    const moved = products.filter(p => p[field] === name && !extrasOf(p[extra]).some(x => x !== name && list.includes(x)));
    const r = await Swal.fire({
        icon: 'warning',
        title: 'حذف ' + EXTRA_KINDS[kind].noun + ' «' + name + '»؟',
        html: `<div style="font-size:0.9rem; line-height:1.8;">${affected.length ? `يؤثر على ${affected.length} صنف. ${moved.length ? `${moved.length} منها ستنتقل إلى «${escapeHtml(fallback)}».` : ''} لن يُحذف أي صنف.` : 'لا توجد أصناف مرتبطة به.'}</div>`,
        showCancelButton: true,
        confirmButtonText: 'حذف',
        cancelButtonText: 'إلغاء',
        confirmButtonColor: '#b91c1c'
    });
    if (!r.isConfirmed) return false;
    _rmTouched = [];
    products.forEach(p => {
        const ex = extrasOf(p[extra]).filter(x => x !== name);
        if (p[field] === name) {
            const next = ex.find(x => x !== name && list.includes(x));
            p[field] = next || fallback;
            p[extra] = ex.filter(x => x !== p[field]);
            _rmTouched.push(p);
        } else if (extrasOf(p[extra]).length) {
            if (extrasOf(p[extra]).length !== ex.length) _rmTouched.push(p);
            p[extra] = ex;
        }
    });
    list.splice(index, 1);
    if (kind === 'cat') { Object.keys(deptSubs).forEach(d => { deptSubs[d] = (deptSubs[d] || []).filter(x => x !== name); }); taxLegacy.c = taxLegacy.c.filter(x => x !== name); }
    if (kind === 'dept') { delete deptSubs[name]; taxLegacy.d = taxLegacy.d.filter(x => x !== name); }
    if (kind === 'cat') filCats.delete(name);
    if (kind === 'dept') filDepts.delete(name);
    if (kind === 'dept' && activeDept === name) activeDept = ALL_DEPTS;
    return true;
}

async function xcDelete(kind, index) {
    const old = EXTRA_KINDS[kind].list()[index];
    const keepD = primaryOf('dept'), keepC = primaryOf('cat');
    if (!(await removeListItem(kind, index))) return;
    extraSel[kind].delete(old);
    const touched = _rmTouched.slice(); await pushToCloud(true); if (touched.length) await saveProductsPub(touched);   // القوائم ثم المواد المتأثرة وحدها
    renderManagerLists();
    repopulateFormSelects(keepD, keepC);
    renderAll();
}

// من نافذة الإعدادات
async function deleteManagerItem(kind, index) {
    if (!(await removeListItem(kind, index))) return;
    const touched = _rmTouched.slice(); await pushToCloud(true); if (touched.length) await saveProductsPub(touched);
    renderManagerLists();
    renderAll();
}

function renderExtraChips(kind, selected) {
    const k = EXTRA_KINDS[kind];
    if (k.combo) {
        extraSel[kind] = new Set(selected || []);
        xcState[kind] = { open: false, q: '' };
        renderExtraCombo(kind);
        return;
    }
    const box = document.getElementById(k.box);
    if (!box) return;
    const prim = primaryOf(kind);
    const sel = new Set(selected || []);
    const opts = k.options().filter(o => o[0] !== prim);
    box.innerHTML = opts.map(o => `<label class="chip-opt"><input type="checkbox" value="${escapeHtml(o[0])}" ${sel.has(o[0]) ? 'checked' : ''}><span>${escapeHtml(o[1])}</span></label>`).join('');
    box.parentElement.style.display = opts.length ? '' : 'none';
}

// عند تغيير الخيار الأساسي: نعيد الرسم مع الإبقاء على ما اختير سابقاً
function refreshExtraChips(kind) {
    const kinds = kind ? [kind] : Object.keys(EXTRA_KINDS);
    kinds.forEach(k => {
        if (EXTRA_KINDS[k].combo) renderExtraCombo(k);
        else renderExtraChips(k, getExtraSelection(k));
    });
}

function setExtraSelections(p) {
    renderExtraChips('dept', p ? extrasOf(p.extraDepartments) : []);
    renderExtraChips('cat', p ? extrasOf(p.extraCategories) : []);
}

function openFormModal(id = null) {
    populateModalSelects();
    const modal = document.getElementById('formModal');
    if (id) {
        const p = products.find(x => x.id === id);
        document.getElementById('formModalTitle').innerText = '✏️ تعديل بيانات الصنف';
        document.getElementById('editId').value = p.id;
        document.getElementById('fDepartment').value = p.department || deptList()[0];
        if (document.getElementById('fDepartment').value !== (p.department || '')) { const o = document.createElement('option'); o.value = o.textContent = p.department || ''; document.getElementById('fDepartment').appendChild(o); document.getElementById('fDepartment').value = p.department || ''; }
        refreshCatSelect(p.category);
        document.getElementById('fCategory').value = p.category;
        fillFormSelect(); if (document.getElementById('fForm')) document.getElementById('fForm').value = (p.form === 'other' && p.formOther && [...document.getElementById('fForm').options].some(o => o.value === 'cf:' + p.formOther)) ? 'cf:' + p.formOther : formSelValueFor(p); if (document.getElementById('fFormOther')) document.getElementById('fFormOther').value = p.formOther || ''; onFormChange();
        if (document.getElementById('fActive')) document.getElementById('fActive').value = p.activeIngredient || '';
        if (document.getElementById('fMinQty')) document.getElementById('fMinQty').value = (p.minQty === null || p.minQty === undefined) ? '' : p.minQty;
        document.getElementById('fBrand').value = p.brand;
        document.getElementById('fName').value = p.name;
        document.getElementById('fDetails').value = p.details;
        document.getElementById('fMeta').value = fixMetaOrder(p.meta);
        document.getElementById('fQty').value = p.qty;
        document.getElementById('fImg').value = p.img || '';
        if (typeof lkFormLoad === 'function') lkFormLoad(p);
        if (typeof altFormLoad === 'function') altFormLoad(p);
        if (typeof cnFormLoad === 'function') cnFormLoad(p);
        if (document.getElementById('fPrice')) document.getElementById('fPrice').value = p.price || 0;
        if (document.getElementById('fCost')) document.getElementById('fCost').value = p.costPrice || '';
        fillRetailForm(p);
        if (document.getElementById('fKeywords')) document.getElementById('fKeywords').value = p.keywords || '';
        if (document.getElementById('fBarcode')) document.getElementById('fBarcode').value = '';
        formBarcodes = barcodesOf(p); renderBarcodeChips();
        fbtLoad(p);
        setExtraSelections(p);
        { const pm = document.getElementById('fPriceMode'); if (pm) pm.value = (p.pricing === 'syndicate' || p.pricing === 'percent' || p.pricing === 'free') ? p.pricing : 'manual'; const mk = document.getElementById('fMarkup'); if (mk) mk.value = p.markupPct != null ? p.markupPct : ''; }
    } else {
        document.getElementById('formModalTitle').innerText = '➕ إضافة صنف جديد';
        document.getElementById('editId').value = '';
        document.getElementById('fDepartment').value = activeDept === ALL_DEPTS ? (deptList()[0] || '') : activeDept; refreshCatSelect('');
        fillFormSelect(); if (document.getElementById('fForm')) document.getElementById('fForm').value = ''; if (document.getElementById('fFormOther')) document.getElementById('fFormOther').value = ''; onFormChange();
        if (document.getElementById('fActive')) document.getElementById('fActive').value = '';
        if (document.getElementById('fMinQty')) document.getElementById('fMinQty').value = '';
        if (document.getElementById('scanStatus')) document.getElementById('scanStatus').innerText = '';
        document.getElementById('fBrand').value = '';
        document.getElementById('fName').value = '';
        document.getElementById('fDetails').value = '';
        document.getElementById('fMeta').value = '';
        document.getElementById('fQty').value = 0;   // مادة جديدة: بلا عدد افتراضي (كان 5 فيُنسب للدفعة ويُعدّ جرداً دون قصد)
        document.getElementById('fImg').value = '';
        if (typeof lkFormLoad === 'function') lkFormLoad(null);
        if (typeof altFormLoad === 'function') altFormLoad(null);
        if (typeof cnFormLoad === 'function') cnFormLoad(null);
        if (document.getElementById('fPrice')) document.getElementById('fPrice').value = 0;
        if (document.getElementById('fCost')) document.getElementById('fCost').value = '';   // لا يبقى سعر شراء المادة السابقة
        fillRetailForm(null);
        if (document.getElementById('fKeywords')) document.getElementById('fKeywords').value = '';
        if (document.getElementById('fBarcode')) document.getElementById('fBarcode').value = '';
        formBarcodes = []; renderBarcodeChips();
        fbtLoad(null);
        setExtraSelections(null);
        { const pm = document.getElementById('fPriceMode'); if (pm) pm.value = 'manual'; const mk = document.getElementById('fMarkup'); if (mk) mk.value = ''; }
    }
    onPriceModeChange(true);
    refreshScanEngineLabel();
    modal.style.display = 'flex';
    formSnapshot = formSerialize();
}
// نافذة تأكيد موحّدة للإلغاء والحذف: تُرجع true عند التأكيد
async function askText(title, label, value) {   // نافذة إدخال نصي بنمط التطبيق (بدل نافذة المتصفح)؛ ترجع النص أو null
    const r = await Swal.fire({ title, input: 'text', inputLabel: label || '', inputValue: value || '', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء',
        inputValidator: v => (String(v || '').trim() ? undefined : 'اكتب الاسم أولاً') });
    return r.isConfirmed ? String(r.value || '').trim() : null;
}
function askNotice(title, text, icon) { return Swal.fire({ icon: icon || 'warning', title, text: text || '', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); }
async function askSure(title, text, btn) {
    const r = await Swal.fire({ icon: 'warning', title, text: text || '', showCancelButton: true, confirmButtonColor: '#b91c1c', confirmButtonText: btn || 'نعم', cancelButtonText: 'رجوع', reverseButtons: true });
    return !!r.isConfirmed;
}
function onPriceModeChange(initial) {
    const pm = document.getElementById('fPriceMode'), pr = document.getElementById('fPrice'), hint = document.getElementById('fPriceHint'), cost = document.getElementById('fCost');
    if (!pm || !pr) return;
    const syn = pm.value === 'syndicate', per = pm.value === 'percent';
    const mkw = document.getElementById('fMarkupWrap'), mk = document.getElementById('fMarkup');
    if (mkw) mkw.style.display = per ? '' : 'none';
    pr.readOnly = syn || per;
    if (hint) { hint.innerHTML = syn ? syndHintHtml(cost && cost.value) : per ? markupHintHtml(cost && cost.value, mk && mk.value)   : pm.value === 'free' ? 'اكتب سعر البيع.' : 'اكتب السعر المطبوع على ملصق الوزارة.'; hint.style.display = ''; }
    if (syn && cost && Number(cost.value) > 0) { pr.value = syndPrice(cost.value); if (typeof retailAutoPrice === 'function') retailAutoPrice(true); }
    if (per && cost && Number(cost.value) > 0 && mk && mk.value !== '' && Number(mk.value) >= 0) { pr.value = markupCalc(cost.value, mk.value); if (typeof retailAutoPrice === 'function') retailAutoPrice(true); }
}
let formSnapshot = '';
function formSerialize() {
    const parts = [];
    document.querySelectorAll('#formModal input, #formModal select, #formModal textarea').forEach(el => { if (el.type === 'file') return; parts.push((el.id || el.name || '') + '=' + (el.type === 'checkbox' ? el.checked : el.value)); });
    return parts.join('|') + '|bc=' + JSON.stringify(formBarcodes || []);
}
async function requestCloseForm() {   // إغلاق ذكي: يسأل إن كانت هناك تعديلات غير محفوظة
    const m = document.getElementById('formModal');
    if (!m || m.style.display === 'none' || !m.style.display) return;
    if (formSerialize() === formSnapshot) { closeFormModal(); return; }
    const isEdit = !!document.getElementById('editId').value;
    const r = await Swal.fire({ icon: 'question', title: 'توجد تعديلات غير محفوظة', text: isEdit ? 'ماذا تريد أن تفعل بتعديلات الصنف؟' : 'ماذا تريد أن تفعل بالصنف الجديد؟', showCancelButton: true, showDenyButton: true, confirmButtonText: isEdit ? '💾 حفظ التعديل' : '💾 حفظ الصنف', denyButtonText: 'تجاهل وإغلاق', cancelButtonText: 'متابعة التحرير', confirmButtonColor: '#0f1c38', denyButtonColor: '#b91c1c', reverseButtons: false });
    if (r.isConfirmed) saveFormProduct();
    else if (r.isDenied) closeFormModal();
}

function closeFormModal() {
    document.getElementById('formModal').style.display = 'none';
    const r = window.__sheetRet; window.__sheetRet = null;   // فُتح التعديل من ورقة المادة: نعود إليها
    if (r && products.some(x => x.id === r)) setTimeout(() => { try { openSheet(r); } catch (e) { /* تجاهل */ } }, 0);
    try { if (typeof currentView !== 'undefined' && currentView === 'home' && typeof refreshHome === 'function') refreshHome(); } catch (e) { /* تجاهل */ }
}

// 1. دالة رفع الصورة مباشرة داخل مجلد (images) في مستودع GitHub
async function uploadImgBase64(event) {
    const file = event.target.files[0];
    if (!file) return;

    if (!file.type.startsWith('image/')) {
        return Swal.fire({
            icon: 'warning',
            title: 'صيغة غير مدعومة',
            text: 'يرجى اختيار صورة صحيحة!',
            confirmButtonColor: '#0f1c38'
        });
    }

    // بيانات مستودع صيدلية الديوان على GitHub
    const GITHUB_USERNAME = "BasraCliniciansApps";
    const GITHUB_REPO = "Al-Diwan-Pharmacy";
    const GITHUB_BRANCH = "main";
    const IMAGES_FOLDER = "images"; // 📁 اسم الفولدر المخصص للصور لمنع الهوسة

    // جلب المفتاح من ذاكرة الهاتف
    let githubToken = localStorage.getItem('diwan_gh_token');
    if (!githubToken) {
        const { value: tokenInput } = await Swal.fire({
            title: 'إعداد مفتاح GitHub (لأول مرة فقط)',
            text: 'الصق مفتاح التوكن (الذي يبدأ بـ ghp_) ليتم حفظه في جهازك بأمان لرفع الصور:',
            input: 'text',
            inputPlaceholder: 'ghp_...',
            confirmButtonColor: '#0f1c38',
            confirmButtonText: 'حفظ المفتاح ومتابعة الرفع',
            showCancelButton: true,
            cancelButtonText: 'إلغاء'
        });

        if (!tokenInput || !tokenInput.trim()) {
            event.target.value = "";
            return;
        }
        githubToken = tokenInput.trim();
        localStorage.setItem('diwan_gh_token', githubToken);
    }

    const imgInput = document.getElementById('fImg');
    imgInput.value = "⏳ جاري رفع الصورة إلى مجلد الصور...";
    const PH = Prog.start('رفع الصورة', { text: 'تصغير الصورة...', indeterminate: false });

    const reader = new FileReader();
    reader.onload = function(e) {
        const img = new Image();
        img.onload = async function() {
            const canvas = document.createElement('canvas');
            const max = 600;
            let w = img.width, h = img.height;
            if (w > h && w > max) { h *= max / w; w = max; }
            else if (h > max) { w *= max / h; h = max; }
            canvas.width = w; canvas.height = h;
            const cx = canvas.getContext('2d'); cx.fillStyle = '#ffffff'; cx.fillRect(0, 0, w, h);   // الشفافية تصير بيضاء بدل السوداء
            cx.drawImage(img, 0, 0, w, h);

            const base64Content = canvas.toDataURL('image/jpeg', 0.82).split(',')[1];
            const fileName = `med_${Date.now()}.jpg`;
            
            // المسار الكامل داخل فولدر الصور: images/med_123456.jpg
            const filePath = `${IMAGES_FOLDER}/${fileName}`;

            try {
                // تُحفظ الصورة على الجهاز فوراً (تظهر بدون نت) ثم تُرفع إلى GitHub بالخلفية مع إعادة المحاولة
                const rawUrl = `https://raw.githubusercontent.com/${GITHUB_USERNAME}/${GITHUB_REPO}/${GITHUB_BRANCH}/${filePath}`;
                PH.set(40, 'حفظ الصورة على الجهاز...');
                const blob = await (await fetch('data:image/jpeg;base64,' + base64Content)).blob();
                await ImgStore.localPut(rawUrl, blob);
                await ImgStore.enqueue(filePath, base64Content);
                imgInput.value = rawUrl;
                PH.ok('تم حفظ الصورة (ترفع إلى الإنترنت بالخلفية) — اضغط «حفظ» لتثبيتها في المادة');
            } catch (err) {
                imgInput.value = "";
                PH.fail('تعذر رفع الصورة إلى GitHub', 'السبب: ' + err.message);
            }
        };
        img.src = e.target.result;
    };
    reader.readAsDataURL(file);
}

// 3. دالة زر "حفظ" داخل نافذة إضافة/تعديل الصنف
async function saveFormProduct() {
    if (!writesAllowed()) return;
    {   // المادة التي تُباع بالتجزئة (عدد الأجزاء > 1) لا تُحفظ دون تحديد حجم الجزء
        const sc = parseInt((document.getElementById('fSubCount') || {}).value) || 0, st = document.getElementById('fSubType');
        if (sc > 1 && st && !st.value) { try { partAutoSize(); } catch (e) { /* تجاهل */ } }
        if (sc > 1 && st && !st.value) {
            if (typeof fsMark === 'function') fsMark('fSubType');
            return Swal.fire({ icon: 'warning', title: 'حدّد حجم الجزء', text: 'هذه المادة تُباع بالتجزئة، فيلزم اختيار حجم الجزء (مثل 8) قبل الحفظ. يُحسب تلقائياً إذا كانت العبوة رقماً.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        }
    }
    const imgVal = document.getElementById('fImg').value.trim();
    if (imgVal.includes("⏳")) {
        return Swal.fire({
            icon: 'info',
            title: 'انتظر لحظة...',
            text: 'جاري رفع الصورة إلى GitHub، انتظر ثانية حتى يظهر الرابط ثم اضغط حفظ.',
            confirmButtonColor: '#0f1c38'
        });
    }

    const nameVal = document.getElementById('fName').value.trim();
    if (!nameVal) {
        return Swal.fire({
            icon: 'warning',
            title: 'تنبيه',
            text: 'يرجى إدخال اسم الصنف أولاً!',
            confirmButtonColor: '#0f1c38'
        });
    }

    if (document.getElementById('fPriceMode') && document.getElementById('fPriceMode').value === 'syndicate' && !(parseFloat(document.getElementById('fCost').value) > 0)) {
        return Swal.fire({ icon: 'warning', title: 'أدخل سعر الشراء', text: 'التسعير حسب كتاب النقابة يحتاج سعر الشراء (سعر المذخر) لحساب سعر البيع.', confirmButtonColor: '#0f1c38' });
    }
    const isPer = document.getElementById('fPriceMode') && document.getElementById('fPriceMode').value === 'percent';
    if (isPer) {
        const c = parseFloat(document.getElementById('fCost').value), m = parseFloat((document.getElementById('fMarkup') || {}).value);
        if (!(c > 0) || !(m >= 0)) return Swal.fire({ icon: 'warning', title: 'أدخل سعر الشراء ونسبة الإضافة', text: 'التسعير بنسبة مئوية يحتاج سعر الشراء ونسبة الإضافة (%) لحساب سعر البيع.', confirmButtonColor: '#0f1c38' });
        document.getElementById('fPrice').value = markupCalc(c, m);
    }
    const fbt = fbtResult(), expiryDates = fbt.dates;
    const pendingBc = cleanBarcode((document.getElementById('fBarcode') || {}).value);
    if (pendingBc && !formBarcodes.includes(pendingBc)) formBarcodes.push(pendingBc);
    const editId = document.getElementById('editId').value;
    try { formNormLoose(); } catch (e) { /* تجاهل */ }
    const obj = {
        id: editId ? parseInt(editId) : Date.now(),
        department: document.getElementById('fDepartment').value,
        category: document.getElementById('fCategory').value,
        extraDepartments: getExtraSelection('dept').filter(x => x !== document.getElementById('fDepartment').value),
        extraCategories: getExtraSelection('cat').filter(x => x !== document.getElementById('fCategory').value),
        form: document.getElementById('fForm') ? formSelRead().form : '',
        formOther: document.getElementById('fForm') ? formSelRead().formOther : '',
        activeIngredient: document.getElementById('fActive') ? document.getElementById('fActive').value.trim() : '',
        minQty: (document.getElementById('fMinQty') && document.getElementById('fMinQty').value !== '') ? (parseInt(document.getElementById('fMinQty').value) || 0) : null,
        brand: document.getElementById('fBrand').value.trim() || 'GENERIC',
        name: nameVal,
        details: document.getElementById('fDetails').value.trim(),
        meta: fixMetaOrder(document.getElementById('fMeta').value.trim()),
        qty: parseInt(document.getElementById('fQty').value) || 0,
        ...((() => { const o = editId ? products.find(x => x.id === parseInt(editId)) : null, q = parseInt(document.getElementById('fQty').value) || 0, l = parseInt((document.getElementById('fLoose') || {}).value) || 0;
            return (o && o.counted) || (o ? (q !== (parseInt(o.qty) || 0) || l !== (parseInt(o.loose) || 0)) : (q > 0 || l > 0)) ? { counted: true } : {}; })()),
        price: document.getElementById('fPrice') ? (parseFloat(document.getElementById('fPrice').value) || 0) : 0,
        costPrice: document.getElementById('fCost') ? (parseFloat(document.getElementById('fCost').value) || 0) : 0,
        pricing: (document.getElementById('fPriceMode') && document.getElementById('fPriceMode').value) || 'manual',
        ...(isPer ? { markupPct: parseFloat(document.getElementById('fMarkup').value) } : { markupPct: null }),
        ...readRetailForm(),
        ...(typeof lkFormRead === 'function' ? lkFormRead() : {}),
        ...((() => { const o = editId ? products.find(x => x.id === parseInt(editId)) : null; return o && o.lastPurchase ? { lastPurchase: o.lastPurchase } : {}; })()),
        ...((() => { const o = editId ? products.find(x => x.id === parseInt(editId)) : null; return o && o.subGid ? { subGid: o.subGid } : {}; })()),
        expiryDates: expiryDates,
        expiryDate: expiryDates[0] || '',   // الأقرب نفاذاً (للتوافق مع الأكواد القديمة)
        ...(fbt.bt ? { bt: fbt.bt } : {}),
        keywords: document.getElementById('fKeywords') ? document.getElementById('fKeywords').value.trim() : '',
        barcode: formBarcodes[0] || '',
        barcodes: formBarcodes.slice(),
        img: imgVal
      
    };

    try { if (userRole === 'owner' || can('stockEdit')) obj.mt = Date.now(); } catch (e) { /* تجاهل */ }   // وقت آخر تعديل (مخفي)
    let wantCounted = null;
    { const cs = typeof cnFormStatus === 'function' ? cnFormStatus() : null; wantCounted = cs; if (cs === true) obj.counted = true; else if (cs === false) obj.counted = false; }
    let oldProduct = null;
    if (editId) {
        const idx = products.findIndex(x => x.id === parseInt(editId));
        if (idx > -1) {
            oldProduct = JSON.parse(JSON.stringify(products[idx]));
            ['arch', 'metaUpdatedAt', 'hidden'].forEach(k => { if (oldProduct[k] !== undefined && obj[k] === undefined) obj[k] = oldProduct[k]; });   // حقول لا يعرفها النموذج: تبقى كما هي (الأرشفة وختم آخر تعديل)
            products[idx] = obj;
        }
    } else {
        products.unshift(obj);
    }
    
    closeFormModal();
    renderAll();
    try { document.dispatchEvent(new CustomEvent('diwan:product', { detail: { id: obj.id } })); } catch (e) { /* تجاهل */ }   // إشعار لحظي لكل الشاشات المفتوحة

    const success = oldProduct ? await saveFormEdit(obj, oldProduct) : await saveSingleProductToCloud(obj);
    if (typeof onProductSaved === 'function') onProductSaved(obj);
    if (success && typeof altFormApply === 'function') await altFormApply(obj);   // البدائل المحددة بالنموذج
    if (success && wantCounted !== null) {   // تحقق: العلامة التي اخترتها يجب أن تكون ثابتة على المادة بعد الحفظ
        const mine = products.find(x => x.id === obj.id);
        if (!mine || (mine.counted === true) !== (wantCounted === true)) { Swal.fire({ icon: 'warning', title: 'لم تثبت حالة الجرد', text: 'حُفظت المادة لكن حالة «' + (wantCounted ? 'مجرودة' : 'غير مجرودة') + '» لم تثبت. افتح المادة وتأكد منها.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); }
    }
    if (typeof cnFormApply === 'function') { try { await cnFormApply(obj.id); } catch (e) { /* تجاهل */ } }   // مجموعة المادة وتسلسلها في قائمة الجرد
    try { document.dispatchEvent(new CustomEvent('diwan:product', { detail: { id: obj.id, late: true } })); } catch (e) { /* تجاهل */ }   // بعد كل خطوات الحفظ (البدائل/الجرد/السحابة): تحديث الشاشات المفتوحة خلف البطاقة
    if (success) {
        logAction(oldProduct ? 'edit' : 'add', obj, oldProduct ? diffProduct(oldProduct, obj) : []);
        Swal.fire({
            icon: 'success',
            title: 'تم حفظ الصنف وصورته بنجاح!',
            toast: true,
            position: 'bottom',
            showConfirmButton: false,
            timer: 2000
        });
    }
}
// حفظ تعديل مادة من النموذج بلا مسح لأي كمية: الحقول العامة وحدها إن لم يتغيّر شيء من حقول المخزون، وإلا الفرق (+/-) عن النسخة التي فتحها النموذج
async function saveFormEdit(obj, old) {
    try {
        if ((window.LAN && LAN.active()) || !(userRole === 'owner' || can('stockEdit'))) return saveSingleProductToCloud(obj);   // مسارات خاصة: تبقى كما كانت
        const nz = v => (v === undefined || v === null || v === '') ? 0 : v, bl = p => JSON.stringify(getBatches(p).map(b => [b.e, parseInt(b.q) || 0, parseInt(b.l) || 0, +b.pr || 0]).sort());   // مقارنة بالمعنى لا بالشكل (null و0 و«غير موجود» سواء؛ الدفعات المشتقة من الكمية والتاريخ كالمخزّنة)
        const diff = { qty: () => (parseInt(obj.qty) || 0) !== (parseInt(old.qty) || 0), loose: () => (parseInt(obj.loose) || 0) !== (parseInt(old.loose) || 0), counted: () => !!obj.counted !== !!old.counted, bt: () => bl(obj) !== bl(old), minQty: () => nz(obj.minQty) !== nz(old.minQty), expiryDate: () => false, expiryDates: () => JSON.stringify(getProductExpiryDates(obj)) !== JSON.stringify(getProductExpiryDates(old)), costPrice: () => nz(obj.costPrice) !== nz(old.costPrice), lastPurchase: () => JSON.stringify(obj.lastPurchase || null) !== JSON.stringify(old.lastPurchase || null), markupPct: () => nz(obj.markupPct) !== nz(old.markupPct) };
        const chg = STOCK_FIELDS.filter(k => diff[k]());
        if (!chg.length) return saveProductsPub([obj]);
        const d = deltaFromSnap(obj, old), set = {};
        if (chg.includes('minQty')) set.minQty = obj.minQty;
        if (chg.includes('markupPct') && !costSplitOn) set.markupPct = obj.markupPct;
        d.set = set;
        if (obj.counted === true && old.counted !== true) d.mark = true;
        if (obj.counted !== true && old.counted === true) d.unmark = true;   // «غير مجرودة» من بطاقة التعديل
        if (chg.includes('bt')) d.btSet = true;
        return saveProductsDelta([d]);
    } catch (err) { console.warn('saveFormEdit:', err && err.message); return saveSingleProductToCloud(obj); }
}
// دالة الحذف المصححة
function deleteItem(id) {
    if (!writesAllowed()) return;
    Swal.fire({
        title: 'هل أنت متأكد؟',
        text: "سينتقل الصنف إلى «سلة المحذوفات» ويمكنك استعادته خلال 30 يوماً.",
        icon: 'error',
        showCancelButton: true,
        confirmButtonColor: '#ef4444',
        cancelButtonColor: '#64748b',
        confirmButtonText: 'نعم، احذف!',
        cancelButtonText: 'إلغاء'
    }).then(async (result) => {
        if (result.isConfirmed) {
            const doomed = products.find(x => x.id === id);
            if (doomed) { await moveToTrash(doomed); logAction('delete', doomed, []); }
            products = products.filter(x => x.id !== id);
            saveLocal();
            
            if (isFirebaseReady && currentUser) {
                try {
                    const delB = db.batch();
                    delB.delete(db.collection('pharmacy_products').doc(id.toString()));
                    delB.delete(db.collection('pharmacy_stock').doc(id.toString()));
                    if (costSplitOn) delB.delete(db.collection('pharmacy_cost').doc(id.toString()));
                    await fsCommit(delB);
                } catch (e) {
                    console.warn("Delete Cloud Error:", e);
                }
            }
            
            closeSheet();
            renderAll();
            
            Swal.fire({
                icon: 'success',
                title: 'تم الحذف بنجاح',
                toast: true,
                position: 'bottom',
                showConfirmButton: false,
                timer: 2000
            });
        }
    });
}

function zoomImage(src, pid) {
    if (!src) return;
    document.getElementById('zoomImg').src = src;
    const bar = document.getElementById('zoomBar'); if (bar) bar.style.display = (pid && IS_ADMIN_PAGE) ? 'flex' : 'none';
    window.__zoomPid = pid || 0;
    document.getElementById('zoomModal').style.display = 'flex';
}
// ============================================================================
// 8. نظام مراقبة تواريخ النفاذ (قبل 6 أشهر وقبل 3 أشهر) - خاص بالصيدلي
// ============================================================================
// كل تواريخ نفاذ المنتج (يدعم الصيغة القديمة: تاريخ واحد فقط)
function getProductExpiryDates(p) {
    const arr = (Array.isArray(p.expiryDates) && p.expiryDates.length) ? p.expiryDates : (p.expiryDate ? [p.expiryDate] : []);
    return [...new Set(arr.filter(Boolean))].sort();   // الأقرب أولاً (YYYY-MM)
}

// ============================================================================
// الدفعات (Batches): لكل مادة قائمة {تاريخ النفاذ: {q: علب، l: أجزاء}} تُخزَّن في p.bt بمفتاح YYYY_MM (و none = بدون تاريخ)
// الكمية الكلية p.qty / p.loose هي المرجع دائماً؛ getBatches تُطابق الدفعات معها (النقص من الأقرب نفاذاً، والزيادة لدفعة «بدون تاريخ»)
// مواد بلا p.bt (القديمة) تبقى كما هي حتى تُجرد بالدفعات أو يدخل لها وارد
// ============================================================================
// الدفعة = تاريخ النفاذ + سعر البيع الخاص بها (اختياري): نفس التاريخ بسعرين = دفعتان. المفتاح: 2027_03 أو 2027_03~13750
function btKey(e, pr) { const b = e ? String(e).replace(/-/g, '_') : 'none', n = Math.round(Number(pr) || 0); return n > 0 ? b + '~' + n : b; }
function btDate(k) { const b = String(k).split('~')[0]; return b === 'none' ? '' : b.replace(/_/g, '-'); }
function btPr(k, ent) { const m = /~(\d+)$/.exec(String(k)); return m ? parseInt(m[1]) : Math.round(Number(ent && ent.pr) || 0); }
// سعر الجزء لدفعة لها سعر بيع خاص: إن كان للمادة سعر جزء مكتوب يدوياً فهو لكل الدفعات؛ وإلا يُحسب من سعر الدفعة
function btPartPrice(p, pr) {
    const sc = btSc(p), sp = parseFloat(p && p.subPrice) || 0;
    if (!(pr > 0)) return subPriceOf(p);
    if (sp > 0) {
        const ms = subManualState(p), pk = parseFloat(p.price) || 0, auto = sp === subPriceCalc(pk, sc) || sp === Math.round(pk / sc);
        if (ms !== undefined ? ms : !auto) return sp;
    }
    return subPriceCalc(pr, sc) || 0;
}
function btSc(p) { const s = parseInt(p.subCount) || 0; return s >= 2 ? s : 1; }
function getBatches(p, o) {
    o = o || {};
    const sc = btSc(p), unitsOf = (q, l) => (parseInt(q) || 0) * sc + (sc > 1 ? (parseInt(l) || 0) : 0);
    const target = unitsOf(p.qty, p.loose);
    let list = [];
    if (p.bt && typeof p.bt === 'object') {
        const um = {}; Object.keys(p.bt).forEach(k => { const b = p.bt[k] || {}; um[k] = unitsOf(b.q, b.l); });
        if (Array.isArray(p._badd)) p._badd.forEach(h => { const k = btKey(h.e, h.pr); um[k] = Math.max(0, (um[k] || 0) + (parseInt(h.q) || 0) * sc + (sc > 1 ? (parseInt(h.l) || 0) : (parseInt(h.l) || 0) * 0)); });   // تلميحات معلّقة (وارد/فاتورة) بالوحدات
        Object.keys(um).forEach(k => { if (um[k] > 0) list.push({ e: btDate(k), u: um[k], pr: btPr(k, p.bt[k]) }); });
    } else {
        const ds = getProductExpiryDates(p);
        return target > 0 ? [{ e: ds.length === 1 ? ds[0] : '', q: parseInt(p.qty) || 0, l: sc > 1 ? (parseInt(p.loose) || 0) : 0, legacy: ds.length > 1 ? ds : null }] : [];
    }
    list.sort((a, b) => (a.e ? 0 : 1) - (b.e ? 0 : 1) || String(a.e).localeCompare(String(b.e)) || (a.pr || 0) - (b.pr || 0));
    let tot = list.reduce((s, b) => s + b.u, 0);
    if (tot > target) { let ex = tot - target; for (const b of list) { const t = Math.min(b.u, ex); b.u -= t; ex -= t; if (!ex) break; } }
    else if (tot < target) { const sur = target - tot; let b = o.surplusTo ? list.find(x => x.e === o.surplusTo) : null; if (!b) b = list.find(x => !x.e); if (!b && !o.surplusTo) { const dated = list.filter(x => x.e); if (dated.length === 1) b = dated[0]; }   /* دفعة مؤرّخة وحيدة تأخذ الزيادة */ if (!b) { b = { e: o.surplusTo || '', u: 0 }; list.push(b); list.sort((a, c) => (a.e ? 0 : 1) - (c.e ? 0 : 1) || String(a.e).localeCompare(String(c.e)) || (a.pr || 0) - (c.pr || 0)); } b.u += sur; }
    return list.filter(b => b.u > 0).map(b => ({ e: b.e, q: Math.floor(b.u / sc), l: b.u % sc, ...(b.pr > 0 ? { pr: b.pr } : {}) }));   // pr = سعر بيع العبوة الخاص بهذه الدفعة (تسعيرة وزارة مختلفة)
}
// تاريخ بلا عدد يُحفظ كدفعة {q:0,l:0,d:1} (علامة d) حتى لا يضيع؛ وتزول العلامة تلقائياً عندما يدخل للتاريخ عدد
function btFromArr(arr) { const m = {}; (arr || []).forEach(b => { const q = parseInt(b.q) || 0, l = parseInt(b.l) || 0, dOnly = q <= 0 && l <= 0; if (dOnly && !(b.d && b.e)) return; const pr = dOnly ? 0 : Math.round(Number(b.pr) || 0), k = btKey(b.e, pr); if (m[k]) { m[k].q += q; m[k].l += l; if (m[k].q > 0 || m[k].l > 0) delete m[k].d; } else m[k] = dOnly ? { q: 0, l: 0, d: 1 } : { q, l, ...(pr > 0 ? { pr } : {}) }; }); return m; }
function btDateOnly(p) { return p && p.bt && typeof p.bt === 'object' ? Object.keys(p.bt).filter(k => k !== 'none' && p.bt[k] && p.bt[k].d && !((parseInt(p.bt[k].q) || 0) > 0 || (parseInt(p.bt[k].l) || 0) > 0)).map(btDate) : []; }
function btDateRows(dates) { return (dates || []).filter(Boolean).map(e => ({ e, q: 0, l: 0, d: 1 })); }
function btApply(p, arr) {   // يضبط p.bt ويشتق منه تواريخ النفاذ (ليبقى باقي النظام متوافقاً)
    p.bt = btFromArr(arr);
    const ds = [...new Set(Object.keys(p.bt).map(btDate).filter(Boolean))].sort();
    p.expiryDates = ds; p.expiryDate = ds[0] || '';
}
function btFmt(b, p) { const sc = btSc(p); return (b.q ? b.q + ' علبة' : '') + (b.q && b.l ? ' + ' : '') + (b.l ? b.l + ' ' + (p.subType || 'جزء') : '') || '0'; }
// لقطة الدفعات والتواريخ قبل الحفظ، وعكسها عند فشل الحفظ (حتى لا يبقى مجموع الدفعات مخالفاً لكمية المادة)
function btSnapOf(p) { return { bt: p.bt ? JSON.parse(JSON.stringify(p.bt)) : p.bt, ed: Array.isArray(p.expiryDates) ? p.expiryDates.slice() : p.expiryDates, ex: p.expiryDate }; }
function btBack(p, s) { if (!p || !s) return; if (s.bt === undefined) delete p.bt; else p.bt = s.bt; p.expiryDates = s.ed; p.expiryDate = s.ex; }
// تجهيز إدخال الحفظ: يحدّث دفعات المادة حسب تغيّر الكمية، ويحمل تلميحات الوارد p._badd = [{e, q, l}] (قد تكون سالبة)
function noDateUnits(p) { if (!p || !p.bt || typeof p.bt !== 'object') return 0; const sc = btSc(p); let u = 0; Object.keys(p.bt).forEach(k => { if (!btDate(k)) { const b = p.bt[k] || {}; u += (parseInt(b.q) || 0) * sc + (sc > 1 ? (parseInt(b.l) || 0) : 0); } }); return u; }
function btPrepare(e) {
    const p = e.p, cur = stockMap[String(p.id)] || {};
    const hint = Array.isArray(p._badd) && p._badd.length ? p._badd : null;
    delete p._badd;
    if (!p.bt && !hint && !e.btSet) return;
    if (p.bt) p.bt = JSON.parse(JSON.stringify(p.bt));   // نسخة مستقلة عن stockMap: حذف دفعة يجب أن يُرسَل للسحابة
    if (!p.bt) { const base = getBatches({ qty: cur.qty, loose: cur.loose, subCount: p.subCount, expiryDates: cur.expiryDates, expiryDate: cur.expiryDate }); p.bt = btFromArr(base.concat(base.length ? [] : btDateRows(getProductExpiryDates({ expiryDates: cur.expiryDates, expiryDate: cur.expiryDate })))); }   // تواريخ المادة الصفرية (بلا أعداد) لا تضيع عند أول وارد
    if (hint) { const sc = btSc(p); hint.forEach(h => { const k = btKey(h.e, h.pr), b = p.bt[k] || (p.bt[k] = { q: 0, l: 0, ...(btPr(k) > 0 ? { pr: btPr(k) } : {}) }); const u = Math.max(0, (parseInt(b.q) || 0) * sc + (sc > 1 ? (parseInt(b.l) || 0) : 0) + (parseInt(h.q) || 0) * sc + (sc > 1 ? (parseInt(h.l) || 0) : 0)); b.q = Math.floor(u / sc); b.l = sc > 1 ? u % sc : 0; if (u > 0) delete b.d; }); }
    (e.expRemove || []).forEach(d => { Object.keys(p.bt).forEach(k => { if (btDate(k) === d) delete p.bt[k]; }); });   // حذف تاريخ = كل دفعاته
    const ndBefore = noDateUnits(p);
    const arr = getBatches(p, { surplusTo: (e.expAdd || [])[0] });
    const keep = btDateRows(btDateOnly(p).concat(e.expAdd || [])).filter(x => !arr.some(a => a.e === x.e));   // التواريخ التي بلا أعداد تبقى كما هي
    btApply(p, arr.concat(keep));
    if (noDateUnits(p) > ndBefore) e.btNoDate = true;   // الزيادة نزلت في دفعة بلا تاريخ نفاذ ← ينبَّه المستخدم
    e.btOut = true;
}
// ---- محرر الدفعات داخل نموذج الصنف: كل صف = تاريخ نفاذ + عدد العلب (+ أجزاء إن كانت المادة تتجزأ) ----
let formBt = [];
function fbtSc() { return Math.max(parseInt((document.getElementById('fSubCount') || {}).value) || 0, 1) >= 2 ? parseInt(document.getElementById('fSubCount').value) : 1; }
function fbtUnits(b, sc) { return (parseInt(b.q) || 0) * sc + (sc > 1 ? (parseInt(b.l) || 0) : 0); }
function fbtTotals() { const sc = fbtSc(), u = formBt.reduce((a, b) => a + fbtUnits(b, sc), 0); return { u, q: Math.floor(u / sc), l: sc > 1 ? u % sc : 0, sc }; }
function fbtSync() {
    const t = fbtTotals(), on = t.u > 0, q = document.getElementById('fQty'), l = document.getElementById('fLoose');
    // العدد العام يتبع مجموع الدفعات ما دامت لها أعداد؛ وإذا صُفّرت كلها يعود صفراً (وإلا بقيت القيمة القديمة مخفية وأُعيدت للدفعة عند الحفظ)
    if (q) { if (on) { q.value = t.q; q.dataset.fbtAuto = '1'; } else if (q.dataset.fbtAuto === '1') { q.value = 0; delete q.dataset.fbtAuto; } q.readOnly = on; }
    if (l && t.sc > 1) { if (on) { l.value = t.l; l.dataset.fbtAuto = '1'; } else if (l.dataset.fbtAuto === '1') { l.value = 0; delete l.dataset.fbtAuto; } l.readOnly = on; } else if (l) l.readOnly = false;
    const tot = document.getElementById('fbtTot'); if (tot) tot.innerHTML = on ? 'المجموع: <b>' + t.q + '</b> علبة' + (t.sc > 1 ? ' + <b>' + t.l + '</b> جزء' : '') : 'أدخل عدد العلب لكل تاريخ، أو اترك العدد العام بالأعلى إن لم تكن للمادة تواريخ';
}
function fbtRender() {
    const wrap = document.getElementById('expiryDatesWrap'); if (!wrap) return;
    const sc = fbtSc();
    wrap.innerHTML = '<small class="fbt-hint">اترك «سعر هذه الدفعة» فارغاً لتُباع بسعر المادة. اكتبه فقط إذا كان سعر ملصق الدفعة مختلفاً.</small>' + formBt.map((b, i) => `<div class="expiry-row fbt-row">
        <input type="month" dir="ltr" class="expiry-input" value="${escapeHtml(b.e || '')}" onchange="fbtSet(${i}, 'e', this.value)" aria-label="تاريخ النفاذ">
        <label><span>علب</span><input type="number" inputmode="numeric" min="0" value="${parseInt(b.q) || 0}" onchange="fbtSet(${i}, 'q', this.value)"></label>
        ${sc > 1 ? `<label><span>أجزاء</span><input type="number" inputmode="numeric" min="0" value="${parseInt(b.l) || 0}" onchange="fbtSet(${i}, 'l', this.value)"></label>` : ''}
        <button type="button" class="icon-btn expiry-remove" onclick="fbtDel(${i})" title="حذف هذه الدفعة">✕</button>
        <label class="fbt-pr"><span>سعر هذه الدفعة (اختياري)</span><input type="number" inputmode="numeric" min="0" value="${b.pr > 0 ? b.pr : ''}" placeholder="مثال: 13750" onchange="fbtSet(${i}, 'pr', this.value)"></label></div>`).join('') + '<div id="fbtTot" class="fbt-tot"></div>';
    fbtSync();
}
function fbtSet(i, f, v) { if (!formBt[i]) return; formBt[i][f] = f === 'e' ? v : Math.max(0, parseInt(v) || 0); if (f === 'pr') return; fbtSync(); }
function fbtDel(i) { formBt.splice(i, 1); fbtRender(); }
function addExpiryRow(value = '') { formBt.push({ e: value || '', q: 0, l: 0 }); fbtRender(); }
function fbtAddDate(d) {   // تاريخ مقروء (من الذكاء الاصطناعي): يأخذ الكمية غير الموزّعة إن وُجدت
    if (!d || formBt.some(b => b.e === d)) return;
    const rest = Math.max((parseInt((document.getElementById('fQty') || {}).value) || 0) - fbtTotals().q, 0);
    const empty = formBt.find(b => !b.e && !fbtUnits(b, fbtSc()));
    if (empty) { empty.e = d; empty.q = rest; } else formBt.push({ e: d, q: rest, l: 0 });
    fbtRender();
}
function fbtLoad(p) {
    formBt = []; ['fQty', 'fLoose'].forEach(id => { const e = document.getElementById(id); if (e) delete e.dataset.fbtAuto; });
    if (p) {
        getBatches(p).forEach(b => { if (b.legacy) b.legacy.forEach(d => formBt.push({ e: d, q: 0, l: 0 })); else formBt.push({ e: b.e, q: b.q, l: b.l, ...(b.pr ? { pr: b.pr } : {}) }); });
        getProductExpiryDates(p).forEach(d => { if (!formBt.some(b => b.e === d)) formBt.push({ e: d, q: 0, l: 0 }); });   // تواريخ بلا أعداد تظهر في المحرر ولا تضيع عند الحفظ
    }   // مادة بتواريخ متعددة بلا توزيع: صف لكل تاريخ لتوزّع عليه
    const sc = document.getElementById('fSubCount'); if (sc && !sc.dataset.fbt) { sc.dataset.fbt = '1'; sc.addEventListener('input', () => { fbtRender(); }); }
    fbtRender();
}
function setExpiryDatesInForm(dates) { formBt = (dates || []).filter(Boolean).map(e => ({ e, q: 0, l: 0 })); fbtRender(); }
function getExpiryDatesFromForm() { return [...new Set(formBt.map(b => b.e).filter(Boolean))].sort(); }
// نتيجة المحرر عند الحفظ: دفعات بأعدادها (أو null إذا ما كان فيها أعداد فتبقى المادة بالنمط القديم)
function fbtResult() {
    const sc = fbtSc(), rows = formBt.map(b => ({ ...b }));
    const qty = parseInt((document.getElementById('fQty') || {}).value) || 0;
    const tot = rows.reduce((a, b) => a + fbtUnits(b, sc), 0);
    const dated = rows.filter(b => b.e);
    if (!tot && qty > 0 && dated.length === 1) { dated[0].q = qty; dated[0].l = sc > 1 ? (parseInt((document.getElementById('fLoose') || {}).value) || 0) : 0; }   // تاريخ واحد بلا عدد: كل الكمية له
    const live = rows.filter(b => fbtUnits(b, sc) > 0);
    const dates = [...new Set(rows.map(b => b.e).filter(Boolean))].sort();
    return { bt: live.length ? btFromArr(live.concat(btDateRows(dates).filter(x => !live.some(b => b.e === x.e)))) : null, dates, live };
}

function getExpiryStatus(expiryDateStr) {
    if (!expiryDateStr) return null; // الصيغة قادمة كـ "YYYY-MM"
    
    const today = new Date();
    today.setHours(0, 0, 0, 0);

    // تثبيت اليوم على أنه الأول من الشهر الحالي (اليوم 01)
    const [year, month] = expiryDateStr.split('-');
    if (!year || !month) return null;
    
    // إنشاء تاريخ لليوم الأول من الشهر المختار
    const exp = new Date(parseInt(year), parseInt(month) - 1, 1);
    if (isNaN(exp.getTime())) return null;

    const diffDays = Math.ceil((exp - today) / (1000 * 60 * 60 * 24));

    if (diffDays <= 0) {
        return { level: 'expired', days: diffDays, label: 'منتهي الصلاحية!', bg: '#fee2e2', color: '#991b1b', border: '#f87171' };
    } else if (diffDays <= 90) { // أقل من 3 أشهر
        return { level: '3m', days: diffDays, label: `أقل من 3 أشهر`, bg: '#ffedd5', color: '#c2410c', border: '#fb923c' };
    } else if (diffDays <= 180) { // بين 3 إلى 6 أشهر
        return { level: '6m', days: diffDays, label: `أقل من 6 أشهر`, bg: '#fef9c3', color: '#854d0e', border: '#facc15' };
    }
    return null; 
}

function hasUnits(p) { return (parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0; }   // تنبيهات النفاذ تخص المواد الموجودة فعلاً بالمخزن فقط
function getExpiringProducts() {
    const list = [];
    products.forEach(p => {
        if (p.arch || !hasUnits(p)) return;
        [...new Set(p.bt ? getBatches(p).map(b => b.e).filter(Boolean) : getProductExpiryDates(p))].forEach(date => {
            const status = getExpiryStatus(date);
            if (status) list.push({ product: p, status, date });
        });
    });
    return list.sort((a, b) => a.status.days - b.status.days);   // الأقرب للانتهاء أولاً
}

function updateExpiryBadge() {
    const badge = document.getElementById('expiryBadgeCount');
    if (!badge) return;
    const total = getExpiringProducts().length + getLowStockProducts().length;
    if (total > 0) {
        badge.innerText = total;
        badge.style.display = 'flex';
    } else {
        badge.style.display = 'none';
    }
}

function closeExpiryModal() {
    document.getElementById('expiryModal').style.display = 'none';
}

// ============================================================================
// 9. مشاركة رابط مباشر للمنتج (Deep Link) إلى واتساب أو دايركت إنستغرام
// ============================================================================
async function shareProduct(id, platform) {
    const p = products.find(x => x.id === id);
    if (!p) return;

    // توليد الرابط المباشر الذي يفتح هذا المنتج تحديداً عند النقر عليه
    const baseUrl = window.location.origin + window.location.pathname;
    const productLink = `${baseUrl}?product=${p.id}`;

    const msg = `🏥 *صيدلية الديوان*\n💊 *${p.name}*\n🔗 اضغط على الرابط لعرض المنتج:\n${productLink}`;

    const go = (u) => { const w = window.open(u, '_blank'); if (!w) location.href = u; };
    if (platform === 'whatsapp') {
        // بدون رقم: يفتح واتساب قائمة جهات الاتصال لاختيار الزبون (الرقم السابق كان رقم الصيدلية نفسها)
        go(`https://wa.me/?text=${encodeURIComponent(msg)}`);
    } else if (platform === 'instagram') {
        // إنستغرام لا يدعم نصاً جاهزاً في الرابط: ننسخ الرسالة ثم نفتح صندوق الرسائل ليختار الصيدلاني الزبون ويلصق
        let ok = false;
        try { await navigator.clipboard.writeText(msg); ok = true; } catch (e) { /* نجرب الطريقة البديلة */ }
        if (!ok) {
            try { const ta = document.createElement('textarea'); ta.value = msg; ta.style.cssText = 'position:fixed;opacity:0;top:0;left:0'; document.body.appendChild(ta); ta.focus(); ta.select(); ok = document.execCommand('copy'); ta.remove(); } catch (e) { ok = false; }
        }
        const r = await Swal.fire({
            icon: ok ? 'success' : 'warning',
            title: ok ? 'تم نسخ رابط المنتج' : 'تعذر النسخ التلقائي',
            text: ok ? 'سيُفتح صندوق رسائل إنستغرام: اختر الزبون ثم اضغط مطولاً في حقل الرسالة واختر «لصق».' : 'سيُفتح إنستغرام، وعليك نسخ رابط المنتج يدوياً: ' + productLink,
            showCancelButton: true, cancelButtonText: 'إلغاء',
            confirmButtonColor: '#0f1c38', confirmButtonText: 'فتح إنستغرام'
        });
        if (r.isConfirmed) go('https://www.instagram.com/direct/inbox/');
    }
}

// دالة تفحص الرابط عند فتح الموقع: إذا كان يحتوي على (?product=ID) تفتح بطاقة الدواء فوراً
function checkSharedProductUrl() {
    const params = new URLSearchParams(window.location.search);
    const sharedId = params.get('product');
    if (sharedId) {
        const idNum = parseInt(sharedId);
        const found = products.find(x => x.id === idNum);
        if (found && currentOpenId !== idNum) {
            openSheet(idNum);
        }
    }
}

window.onload = function() {
    renderAll();
    initFirebase();
    checkSharedProductUrl();
    setTimeout(updateConnectionBadge, 1500);
};

// ============================================================================
// 9. مسح العبوة بالكاميرا (قراءة الاسم والتركيز والشكل الدوائي والصلاحية)
// ============================================================================
let tesseractPromise = null;

function loadTesseract() {
    if (window.Tesseract) return Promise.resolve();
    if (!tesseractPromise) {
        tesseractPromise = new Promise((resolve, reject) => {
            const s = document.createElement('script');
            s.src = 'https://cdn.jsdelivr.net/npm/tesseract.js@5.1.1/dist/tesseract.min.js';
            s.onload = resolve;
            s.onerror = () => {
                tesseractPromise = null;
                reject(new Error('تعذر تحميل مكتبة القراءة. تأكد من اتصال الإنترنت وحاول مرة أخرى.'));
            };
            document.head.appendChild(s);
        });
    }
    return tesseractPromise;
}

function escapeHtml(str) {
    return String(str).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

// تصغير الصورة وتحسين التباين لرفع دقة القراءة
function prepareImageForOcr(file) {
    return new Promise((resolve, reject) => {
        const url = URL.createObjectURL(file);
        const img = new Image();
        img.onload = () => {
            const maxSide = 1800;
            const scale = Math.min(1, maxSide / Math.max(img.width, img.height));
            const canvas = document.createElement('canvas');
            canvas.width = Math.round(img.width * scale);
            canvas.height = Math.round(img.height * scale);
            const ctx = canvas.getContext('2d');
            ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
            const imgData = ctx.getImageData(0, 0, canvas.width, canvas.height);
            const px = imgData.data;
            for (let i = 0; i < px.length; i += 4) {
                const g = 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];
                const v = Math.max(0, Math.min(255, (g - 128) * 1.35 + 128));
                px[i] = px[i + 1] = px[i + 2] = v;
            }
            ctx.putImageData(imgData, 0, 0);
            URL.revokeObjectURL(url);
            resolve(canvas);
        };
        img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('تعذر فتح الصورة.')); };
        img.src = url;
    });
}

const SCAN_FORMS = [
    [/\btablets?\b|\btabs?\b/i, 'Tablets'],
    [/\bcapsules?\b|\bcaps\b/i, 'Capsules'],
    [/\bsyrup\b/i, 'Syrup'],
    [/\bsuspension\b/i, 'Suspension'],
    [/\bdrops?\b/i, 'Drops'],
    [/\bointment\b/i, 'Ointment'],
    [/\bcream\b/i, 'Cream'],
    [/\bgel\b/i, 'Gel'],
    [/\blotion\b/i, 'Lotion'],
    [/\bshampoo\b/i, 'Shampoo'],
    [/\bserum\b/i, 'Serum'],
    [/\bspray\b/i, 'Spray'],
    [/\bsolution\b/i, 'Solution'],
    [/\bcleanser\b|\bwash\b/i, 'Wash'],
    [/\bsoap\b/i, 'Soap'],
    [/\binjection\b|\bampoules?\b|\bvials?\b/i, 'Injection'],
    [/\bsachets?\b/i, 'Sachets'],
    [/\bsuppositor(?:y|ies)\b/i, 'Suppositories']
];

function normalizeUnit(num, unit) {
    const n = num.replace(',', '.');
    const u = unit.toLowerCase().replace('µg', 'mcg').replace('gm', 'g');
    return u === '%' ? `${n}%` : `${n} ${u === 'iu' ? 'IU' : u}`;
}

function parseExpiryFromText(text) {
    const lead = '(?:exp(?:iry)?|use\\s*before|best\\s*before)\\.?\\s*(?:date)?\\s*[:\\-]?\\s*';
    let m = text.match(new RegExp(lead + '(\\d{1,2})\\s*[\\/\\-. ]\\s*(\\d{4}|\\d{2})\\b', 'i'));
    let month, year;
    if (m) { month = parseInt(m[1]); year = parseInt(m[2]); }
    else {
        m = text.match(new RegExp(lead + '(\\d{4})\\s*[\\/\\-. ]\\s*(\\d{1,2})\\b', 'i'));
        if (m) { year = parseInt(m[1]); month = parseInt(m[2]); }
    }
    if (!month) return '';
    if (year < 100) year += 2000;
    if (month < 1 || month > 12 || year < 2020 || year > 2045) return '';
    return `${year}-${String(month).padStart(2, '0')}`;
}

function toTitleIfAllCaps(s) {
    if (s !== s.toUpperCase()) return s;
    return s.split(/\s+/).map(w => /\d/.test(w) || w.length <= 2 ? w : w.charAt(0) + w.slice(1).toLowerCase()).join(' ');
}

// استخراج الحقول من النص المقروء (lines اختياري: أسطر مع ارتفاع الخط لمعرفة أكبر نص = الاسم التجاري)
function parseProductText(text, lines) {
    const clean = (text || '').replace(/[|_]/g, ' ');

    // --- التركيز (potency) ---
    let potency = '';
    const compound = clean.match(/(\d+(?:[.,]\d+)?)\s?(mg|mcg|µg|g|iu)\s?\/\s?(\d+(?:[.,]\d+)?)?\s?(ml|g)\b/i);
    if (compound) {
        potency = `${normalizeUnit(compound[1], compound[2])}/${compound[3] ? compound[3] + ' ' : ''}${compound[4].toLowerCase()}`;
    } else {
        const found = [];
        const re = /(\d+(?:[.,]\d+)?)\s?(mg|mcg|µg|iu|%)/gi;
        let m;
        while ((m = re.exec(clean)) !== null) {
            const v = normalizeUnit(m[1], m[2]);
            if (!found.includes(v)) found.push(v);
        }
        potency = found.slice(0, 3).join(' / ');
    }

    // --- العبوة والشكل ---
    let form = '';
    for (const [re, name] of SCAN_FORMS) { if (re.test(clean)) { form = name; break; } }

    // التركيز بالغرام (1 g) للأقراص والكبسول والحقن فقط، لأن g في الكريمات تعني حجم العبوة
    if (!potency && /^(Tablets|Capsules|Sachets|Injection|Suppositories)$/.test(form)) {
        const g = clean.match(/(\d+(?:[.,]\d+)?)\s?g\b/i);
        if (g) potency = normalizeUnit(g[1], 'g');
    }

    let pack = '';
    const count = clean.match(/(\d{1,4})\s*(?:film[-\s]?coated\s+|coated\s+|chewable\s+|effervescent\s+)?(tablets?|capsules?|caps|sachets?|ampoules?|vials?|suppositor(?:y|ies))\b/i);
    const countAfter = !count && clean.match(/\b(tablets?|capsules?|caps|sachets?|ampoules?|vials?|suppositor(?:y|ies))\s*[x×:\-]?\s*(\d{1,4})\b/i);
    if (count) {
        pack = `${count[1]} ${count[2].charAt(0).toUpperCase() + count[2].slice(1).toLowerCase()}`;
    } else if (countAfter) {
        pack = `${countAfter[2]} ${countAfter[1].charAt(0).toUpperCase() + countAfter[1].slice(1).toLowerCase()}`;
    } else {
        const vol = clean.replace(compound ? compound[0] : '', ' ').match(/(\d+(?:[.,]\d+)?)\s?(ml|g)\b/i);
        if (vol) pack = normalizeUnit(vol[1], vol[2]);
    }
    let meta = '';
    if (count || countAfter) meta = pack;
    else meta = [pack, form].filter(Boolean).join(' | ');

    // --- الاسم التجاري: أكبر سطر نصي ---
    let name = '';
    const candidates = (lines || [])
        .map(l => ({ text: (l.text || '').replace(/\s+/g, ' ').trim(), h: l.bbox ? (l.bbox.y1 - l.bbox.y0) : 0, conf: l.confidence || 0 }))
        .filter(l => {
            const letters = (l.text.match(/[A-Za-z]/g) || []).length;
            return letters >= 3 && letters / l.text.length >= 0.6 && l.conf >= 40;
        });
    if (candidates.length) {
        candidates.sort((a, b) => b.h - a.h);
        name = candidates[0].text;
    } else {
        const first = clean.split('\n').map(s => s.trim()).find(s => (s.match(/[A-Za-z]/g) || []).length >= 3);
        name = first || '';
    }
    name = name
        .replace(/(\d+(?:[.,]\d+)?)\s?(mg|mcg|µg|iu|ml|g|%)\b.*$/i, '')
        .replace(/[^A-Za-z0-9 .+\-&()]/g, ' ')
        .replace(/\s+/g, ' ').trim();
    name = toTitleIfAllCaps(name);

    // --- الشركة: مطابقة مع الشركات الموجودة عندك ---
    let brand = '';
    const upper = clean.toUpperCase();
    const brands = [...new Set((typeof products !== 'undefined' ? products : []).map(p => (p.brand || '').trim()).filter(b => b && b !== 'GENERIC'))];
    brand = brands.find(b => upper.includes(b.toUpperCase())) || '';

    return { name, potency, meta, form, brand, expiry: parseExpiryFromText(clean) };
}

async function scanWithOcr(event) {
    const input = event.target;
    const file = input.files && input.files[0];
    if (!file) return;
    const status = document.getElementById('scanStatus');
    const setStatus = (t) => { if (status) status.innerText = t; };

    const h = Prog.start('قراءة العبوة (مسح عادي)', { text: 'تجهيز الصورة...', indeterminate: false });
    try {
        setStatus('⏳ جاري تجهيز الصورة...');
        const canvas = await prepareImageForOcr(file);

        setStatus('⏳ تحميل أداة القراءة (أول مرة فقط)...'); h.set(8, 'تحميل أداة القراءة (أول مرة فقط، قد تأخذ وقت)...');
        await loadTesseract();

        setStatus('⏳ جاري القراءة... 0%'); h.set(20, 'جاري القراءة...');
        const result = await Tesseract.recognize(canvas, 'eng', {
            logger: m => {
                if (m.status === 'recognizing text') { setStatus(`⏳ جاري القراءة... ${Math.round(m.progress * 100)}%`); h.set(20 + 75 * m.progress, 'جاري القراءة...'); }
            }
        });
        const data = result.data || {};
        const parsed = parseProductText(data.text || '', data.lines || []);
        setStatus(''); h.ok('تمت القراءة');

        const fullName = [parsed.name, parsed.potency].filter(Boolean).join(' ');
        const rows = [
            ['الاسم والتركيز', fullName],
            ['العبوة / الشكل', parsed.meta],
            ['الشركة', parsed.brand],
            ['تاريخ النفاذ', parsed.expiry]
        ];

        if (!rows.some(r => r[1])) {
            await Swal.fire({
                icon: 'warning',
                title: 'لم أتمكن من قراءة نص واضح',
                html: '<div style="font-size:0.9rem; line-height:1.7;">جرّب صورة أقرب، بإضاءة جيدة، والعبوة مسطحة وغير لامعة، مع إظهار الاسم بوضوح.</div>',
                confirmButtonColor: '#0f1c38',
                confirmButtonText: 'حسناً'
            });
            return;
        }

        const html = `
            <div style="text-align:right; font-size:0.9rem;">
                ${rows.map(([k, v]) => `
                    <div style="display:flex; justify-content:space-between; gap:10px; padding:7px 0; border-bottom:1px solid var(--border);">
                        <b>${k}</b>
                        <span dir="ltr" style="color:${v ? 'var(--text-main)' : 'var(--text-sub)'};">${v ? escapeHtml(v) : 'لم يُقرأ'}</span>
                    </div>`).join('')}
                <p style="margin-top:12px; color:#b91c1c; font-weight:700; font-size:0.82rem;">راجع التركيز بدقة قبل الحفظ (مثل 5 mg أو 50 mg).</p>
                <details style="margin-top:8px; font-size:0.78rem; color:var(--text-sub);">
                    <summary>النص الذي قرأه التطبيق</summary>
                    <pre dir="ltr" style="white-space:pre-wrap; text-align:left; margin-top:6px;">${escapeHtml((data.text || '').trim())}</pre>
                </details>
            </div>`;

        const choice = await Swal.fire({
            title: 'نتيجة المسح',
            html,
            showCancelButton: true,
            confirmButtonText: 'تعبئة الحقول',
            cancelButtonText: 'إلغاء',
            confirmButtonColor: '#0f1c38'
        });

        if (choice.isConfirmed) {
            if (fullName) document.getElementById('fName').value = fullName;
            if (parsed.meta) document.getElementById('fMeta').value = parsed.meta;
            if (parsed.brand) document.getElementById('fBrand').value = parsed.brand;
            if (parsed.expiry) fbtAddDate(parsed.expiry);
        }
    } catch (err) {
        setStatus(''); h.fail('تعذر المسح', err.message || String(err));
        Swal.fire({ icon: 'error', title: 'تعذر المسح', text: err.message || String(err), confirmButtonColor: '#0f1c38' });
    } finally {
        input.value = ''; // للسماح باختيار نفس الصورة مرة أخرى
    }
}

// ============================================================================
// 10. العمل بدون إنترنت: التصفح يعمل دائماً، أما الحفظ في السحابة فيحتاج اتصالاً
// ============================================================================
function requireOnline() {
    if (navigator.onLine) return true;
    Swal.fire({
        icon: 'warning',
        title: 'لا يوجد اتصال بالإنترنت',
        text: 'التصفح والبحث يعملان بدون إنترنت، لكن الإضافة والتعديل والحذف تحتاج اتصالاً حتى تُحفظ في السحابة.',
        confirmButtonColor: '#0f1c38',
        confirmButtonText: 'حسناً'
    });
    return false;
}

function updateConnectionBadge() { syncRefresh(); }
window.addEventListener('offline', updateConnectionBadge);
window.addEventListener('online', () => {
    syncRefresh(); checkPending();
    try { if (typeof syncLocalRecords === 'function') syncLocalRecords(true).catch(() => {}); } catch (e) { /* تجاهل */ }
});

// ============================================================================
// 11. تنبيه الكمية القليلة
// ============================================================================
function getMinQty(p) {
    const v = parseInt(p.minQty);
    return isNaN(v) ? lowStockThreshold : v;   // حد الصنف إن وُجد، وإلا الحد العام من الإعدادات
}

function isLowStock(p) {
    if (p.arch) return false;
    const q = parseInt(p.qty) || 0;
    return q > 0 && q <= getMinQty(p);
}

function getLowStockProducts() {
    return products.filter(isLowStock).sort((a, b) => (parseInt(a.qty) || 0) - (parseInt(b.qty) || 0));
}

function buildLowStockSection() {
    const list = getLowStockProducts();
    const title = '<div class="alert-title">📉 كمية قليلة</div>';
    if (!list.length) {
        return title + `<div style="text-align:center; padding:18px; color:#15803d; font-weight:700;">✅ لا توجد أصناف وصلت للحد الأدنى.</div>`;
    }
    return title + list.map(p => `
        <div onclick="closeExpiryModal(); openSheet(${p.id});" style="cursor:pointer; padding:10px 12px; border-radius:10px; background:#fff7ed; border:1px solid #fdba74; display:flex; justify-content:space-between; align-items:center; gap:8px;">
            <div>
                <div style="font-weight:800; font-size:0.88rem; color:#0f172a;" dir="ltr">${escapeHtml(p.name)}</div>
                <div style="font-size:0.75rem; color:#475569;">الشركة: ${escapeHtml(p.brand || '')}</div>
            </div>
            <div style="text-align:left; flex-shrink:0;">
                <div style="font-size:0.78rem; font-weight:800; color:#c2410c;">الكمية: ${p.qty}</div>
                <div style="font-size:.75rem; font-weight:700; color:#334155;">الحد: ${getMinQty(p)}</div>
            </div>
        </div>
    `).join('');
}

function fillPricingForm() {
    const set = (id, v) => { const el = document.getElementById(id); if (el) el.value = v; };
    set('pcBoundary', pricingCfg.boundary); set('pcRate', pricingCfg.rate); set('pcBookNo', pricingCfg.bookNo); set('pcBookDate', pricingCfg.bookDate); set('pcRound', pricingCfg.round);
    const box = document.getElementById('pcRows'); if (!box) return;
    box.innerHTML = pricingCfg.brackets.map((b, i, a) => {
        const prev = i > 0 ? a[i - 1].max : null;
        const label = i === 0 ? 'أقل من' : (b.max === null ? 'أكثر من ' + prev : 'من ' + prev + ' إلى');
        return `<div class="pc-row"><span class="pc-l">${label}</span>${b.max === null ? '<span></span><span class="pc-fix">$</span>' : `<input type="number" id="pcMax${i}" min="1" value="${b.max}"><span class="pc-fix">$</span>`}<span class="pc-l">نسبة</span><input type="number" id="pcPct${i}" min="0" value="${b.pct}"><span class="pc-fix">%</span></div>`;
    }).join('');
}
async function savePricingSettings(quiet) {
    const g = id => parseFloat(document.getElementById(id) && document.getElementById(id).value);
    const n = pricingCfg.brackets.length;
    const next = { rate: g('pcRate'), bookNo: (document.getElementById('pcBookNo').value || '').trim(), bookDate: document.getElementById('pcBookDate').value, round: g('pcRound') || 0, boundary: (document.getElementById('pcBoundary') || {}).value === 'lower' ? 'lower' : 'upper',
        brackets: pricingCfg.brackets.map((b, i) => ({ max: i === n - 1 ? null : g('pcMax' + i), pct: g('pcPct' + i) })) };
    const bad = !(next.rate > 0) || next.brackets.some((b, i) => isNaN(b.pct) || b.pct < 0 || (i < n - 1 && !(b.max > 0)) || (i > 0 && i < n - 1 && !(b.max > next.brackets[i - 1].max)));
    if (bad && quiet) return false;
    if (bad) { Swal.fire({ icon: 'warning', title: 'تحقق من القيم', text: 'سعر الصرف رقم موجب، وحدود الشرائح تصاعدية، والنسب أرقام صحيحة.', confirmButtonColor: '#0f1c38' }); return; }
    pricingCfg = normPricingCfg(next);
    saveLocal();
    pushToCloud(true);
    if (quiet) return true;   // حفظ تلقائي: لا يعيد التسعير ولا يعيد رسم النموذج (زر «تطبيق الأسعار على المواد» يفعل ذلك)
    fillPricingForm();
    await repriceAll();
}
async function repriceAll(silentIfNone) {   // يعيد تسعير كل المواد المعتمدة على كتاب النقابة
    const list = products.filter(p => p.pricing === 'syndicate' && Number(p.costPrice) > 0 || p.pricing === 'percent' && Number(p.costPrice) > 0 && p.markupPct != null).map(p => ({ p, old: Number(p.price) || 0, np: p.pricing === 'percent' ? markupCalc(p.costPrice, p.markupPct) : syndPrice(p.costPrice) })).filter(x => x.np > 0 && x.np !== x.old);
    if (!list.length) { Swal.fire({ icon: 'success', title: 'تم حفظ إعدادات التسعير', text: 'لا توجد مواد تغيّر سعرها.', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 }); return; }
    const r = await Swal.fire({ icon: 'question', title: 'إعادة تسعير ' + list.length + ' مادة؟', html: '<div style="text-align:right;max-height:220px;overflow:auto;font-size:.85rem">' + list.slice(0, 30).map(x => '• <b dir="ltr">' + escapeHtml(x.p.name) + '</b>: ' + fmtNum(x.old) + ' ← ' + fmtNum(x.np)).join('<br>') + (list.length > 30 ? '<br>...' : '') + '</div>', showCancelButton: true, confirmButtonText: 'تطبيق الأسعار الجديدة', cancelButtonText: 'لاحقاً' });
    if (!r.isConfirmed) return;
    list.forEach(x => { x.p.price = x.np; });
    const h = Prog.start('إعادة التسعير', { text: 'حفظ ' + fmtNum(list.length) + ' مادة...' });
    const ok = await saveProductsDelta(list.map(x => ({ p: x.p, dq: 0, dl: 0 })));
    if (!ok) { list.forEach(x => { x.p.price = x.old; }); renderAll(); h.fail('لم تُحفظ الأسعار', 'رجعت الأسعار القديمة'); return; }
    h.ok('أُعيد تسعير ' + fmtNum(list.length) + ' مادة');
    list.forEach(x => logAction('edit', x.p, [{ f: 'السعر (إعادة تسعير النقابة)', from: String(x.old), to: String(x.np) }]));
    renderAll();
}

function saveAlertMonths() {
    const a = ['alertM1', 'alertM2', 'alertM3'].map(id => parseInt(document.getElementById(id).value));
    if (a.some(n => isNaN(n) || n < 1) || !(a[0] < a[1] && a[1] < a[2])) {
        Swal.fire({ icon: 'warning', title: 'أدخل ثلاث مدد بالأشهر مرتبة تصاعدياً (مثال 1 ثم 3 ثم 6)', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        return;
    }
    alertMonths = a;
    pushToCloud(true);
    if (typeof refreshHome === 'function') refreshHome();
    Swal.fire({ icon: 'success', title: 'تم حفظ مدد التنبيه', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
}

function saveLowThreshold() {
    const v = parseInt(document.getElementById('lowThresholdInput').value);
    if (isNaN(v) || v < 0) {
        Swal.fire({ icon: 'warning', title: 'أدخل رقماً صحيحاً (0 أو أكثر)', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        return;
    }
    lowStockThreshold = v;
    pushToCloud(true);
    renderAll();
    Swal.fire({ icon: 'success', title: 'تم حفظ حد التنبيه', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
}

// ============================================================================
// 12. البدائل بنفس المادة الفعالة
// ============================================================================
function ingredientKey(str) {
    return (str || '')
        .toLowerCase()
        .replace(/\d+(?:[.,]\d+)?\s*(?:mg|mcg|g|ml|iu|%)/g, ' ')   // نتجاهل التركيز لو كُتب بالخطأ
        .split(/[+,\/،&]|\band\b/)
        .map(s => s.replace(/\s+/g, ' ').trim())
        .filter(Boolean)
        .sort()
        .join('+');
}

function getAlternatives(p) {
    const key = ingredientKey(p.activeIngredient);
    if (!key) return [];
    return products
        .filter(x => x.id !== p.id && ingredientKey(x.activeIngredient) === key)
        .sort((a, b) => {
            const sa = isInStock(a) ? 0 : 1;
            const sb = isInStock(b) ? 0 : 1;
            if (sa !== sb) return sa - sb;                                  // المتوفر أولاً
            return (Number(a.price) || 1e12) - (Number(b.price) || 1e12);   // ثم الأرخص
        });
}

function buildAlternativesHtml(p) {
    const alts = getAlternatives(p);
    if (!alts.length) return '';
    return `
        <div class="sheet-section alt-section">
            <h4>بدائل بنفس المادة الفعالة (${alts.length})</h4>
            <div class="alt-list">
                ${alts.map(a => {
                    const inStock = isInStock(a);
                    const price = a.price ? fmtNum(a.price) + ' د.ع' : '';
                    return `
                    <div class="alt-item ${inStock ? '' : 'alt-out'}" onclick="openSheet(${a.id}); document.getElementById('bottomSheet').scrollTop = 0;">
                        <span class="alt-dot ${inStock ? '' : 'out'}"></span>
                        <div class="alt-main">
                            <div class="alt-name" dir="ltr">${escapeHtml(a.name)}</div>
                            <div class="alt-sub">${escapeHtml(a.brand || '')}${price ? ' | ' + price : ''}${inStock ? '' : ' | نافذ'}</div>
                        </div>
                        <div class="alt-meta" dir="ltr">${escapeHtml(fixMetaOrder(a.meta))}</div>
                    </div>`;
                }).join('')}
            </div>
        </div>`;
}

// قائمة اقتراحات المواد الفعالة المكتوبة سابقاً (لتوحيد الكتابة)
function refreshActiveDatalist() {
    const dl = document.getElementById('activeList');
    if (!dl) return;
    const seen = new Map();
    products.forEach(p => {
        const v = (p.activeIngredient || '').trim();
        if (v && !seen.has(v.toLowerCase())) seen.set(v.toLowerCase(), v);
    });
    dl.innerHTML = [...seen.values()].sort().map(v => `<option value="${escapeHtml(v)}"></option>`).join('');
}

// حفظ عدة أصناف دفعة واحدة في السحابة
async function saveProductsBatch(list) {
    try { (list || []).forEach(partNorm); } catch (e) { /* تجاهل */ }
    saveLocal();
    if (!isFirebaseReady || !currentUser) {
        await Swal.fire({ icon: 'error', title: 'أنت غير مسجل الدخول!', text: 'سجّل دخول الصيدلي أولاً ليتم الحفظ في الإنترنت.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        return false;
    }
    if (!writesAllowed()) return false;
    setSyncText('⏳ جاري الحفظ...');
    const PO = list.length > 30 ? Prog.open('جاري الحفظ في السحابة') : null;
    try {
        for (let i = 0; i < list.length; i += 20) {
            const batch = db.batch();
            list.slice(i, i + 20).forEach(p => {
                writeProductBatch(batch, p);
            });
            await fsCommit(batch);
            progTick(Math.min(i + 20, list.length), list.length, 'حُفظ ' + fmtNum(Math.min(i + 20, list.length)) + ' من ' + fmtNum(list.length));
        }
        syncStockLocal(list);
        setSyncText('☁️ تم الحفظ');
        Prog.end(PO, 'ok', 'تم حفظ ' + fmtNum(list.length) + ' مادة');
        return true;
    } catch (err) {
        Prog.end(PO, 'quiet');
        setSyncText('❌ فشل الحفظ');
        await Swal.fire({ icon: 'error', title: 'خطأ في السحابة', text: err.message, confirmButtonColor: '#0f1c38' });
        return false;
    }
}

// حفظ تعديلات الحقول العامة فقط (اسم، مادة فعالة، شركة، تصنيف، بدائل...): يكتب الحقول المتغيرة وحدها ولا يلمس رصيد المخزون، فلا يمحو بيع جهاز آخر
async function saveProductsPub(list) { return saveProductsDelta((list || []).filter(Boolean).map(p => ({ p, dq: 0, dl: 0, pubOnly: true }))); }
// حفظ تغييرات المخزون كـ«فروقات» (increment) بدل الأرقام النهائية، حتى لا يضيع تغيير جهاز بتغيير جهاز آخر
function deltaFromSnap(p, s) {
    const d = { p, dq: (parseInt(p.qty) || 0) - (parseInt(s.qty) || 0), dl: (parseInt(p.loose) || 0) - (parseInt(s.loose) || 0) };
    const a = getProductExpiryDates({ expiryDates: s.expiryDates, expiryDate: s.expiryDate }), b = getProductExpiryDates(p);
    d.expAdd = b.filter(x => !a.includes(x)); d.expRemove = a.filter(x => !b.includes(x)); d.expChanged = !!(d.expAdd.length || d.expRemove.length);
    if ((s.costPrice || 0) !== (p.costPrice || 0)) d.cost = p.costPrice || 0;
    if (JSON.stringify(s.lastPurchase || null) !== JSON.stringify(p.lastPurchase || null)) { d.lastSet = true; d.last = p.lastPurchase || null; }
    return d;
}
// op (اختياري): { key, kind, inv, no } يسجّل «حركة» بمعرّف ثابت داخل نفس الدفعة؛ إن كانت مسجّلة مسبقاً (من جهاز آخر أو محاولة سابقة) تُرفض الدفعة كلها فلا تتكرر الكمية
function pubDiff(pub, base, F) {   // الحقول التي تغيّرت عن نسخة السحابة (والمحذوفة بـ delete)
    const data = {}, fields = [];
    Object.keys(pub).forEach(k => { if (JSON.stringify(pub[k]) !== JSON.stringify(base[k])) { data[k] = pub[k]; fields.push(k); } });
    Object.keys(base).forEach(k => { if (k !== '_su' && !(k in pub)) { data[k] = F.delete(); fields.push(k); } });
    return fields.length ? { data, fields } : null;
}
async function saveProductsDelta(entries, op) {
    if (op) op.already = false;
    entries = (entries || []).filter(Boolean);
    // جرد أو ضبط كمية يدوي (بلا مفتاح): نعطيه مفتاح حركة حقيقياً فيُسجَّل في pharmacy_moves بالدفعة نفسها ويتشاركه الملف والسحابة (للأمام فقط)
    const op0 = op;
    if ((!op || !op.key) && !window.__waImporting && entries.some(e => e.dq || e.dl || e.mark || e.unmark) && (userRole === 'owner' || can('stockEdit') || can('invList'))) {
        op = Object.assign({}, op || {}, { key: 'c' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7), kind: (op && op.kind) || 'count', gen: true });
    }
    try { if (window.WA && !window.__waImporting) WA.noteCount(entries); } catch (e) { /* تجاهل */ }   // وقت الجرد: لتجاهل مبيعات أقدم منه عند الاستيراد
    try { if (window.WA && WA.tapStock) WA.tapStock(entries, op); } catch (e) { /* تجاهل */ }   // سجل تبادل واتساب الموازي للسحابة
    if (window.LAN && LAN.active() && entries.some(e => e.dq || e.dl || (op0 && op0.key))) return LAN.captureStock(entries, op0);   // المزامنة عبر الحاسوب: تُرسل العملية للحاسوب بدل السحابة
    // وقت آخر تعديل (حقل مخفي mt لا يُعرض): كل تعديل بيانات ما عدا البيع وإلغاؤه وتعديله، ولا العمليات الجماعية (أكثر من 25 مادة)
    try { if (!window.__waImporting && (userRole === 'owner' || can('stockEdit')) && entries.length <= 25 && !(op0 && ['sale', 'edit', 'cancel'].includes(op0.kind))) { const _t = Date.now(); entries.forEach(e => { if (e && e.p) e.p.mt = _t; }); } } catch (e) { /* تجاهل */ }
    entries.forEach(e => { if (!e.pubOnly) btPrepare(e); });   // تعديل الحقول العامة وحدها لا يمسّ الدفعات
    try { entries.forEach(e => { partNorm(e.p); subManualNorm(e.p); }); } catch (e) { /* تجاهل */ }
    saveLocal();
    if (window.__waImporting && typeof recvOnly === 'function' && recvOnly()) {
        // الحاسبة (وضع الاستقبال فقط) لا تكتب في السحابة: عند استيراد ملف واتساب تُطبَّق الحركة محلياً فقط،
        // وإن كان مفتاحها مسجلاً في السحابة فهي وصلت أصلاً مع بيانات السحابة فتُتخطى ولا تتضاعف
        let inCloud = false;
        if (op && op.key && !op.gen && db && navigator.onLine) { try { const d = await Promise.race([db.collection('pharmacy_moves').doc(op.key + (entries.length > 15 ? '#0' : '')).get(), new Promise(res => setTimeout(() => res(null), 3000))]); inCloud = !!(d && d.exists); } catch (e) { /* تعذّرت القراءة: نطبّق محلياً */ } }
        if (inCloud) { entries.forEach(e => { e.p.qty = (parseInt(e.p.qty) || 0) - (e.dq || 0); e.p.loose = (parseInt(e.p.loose) || 0) - (e.dl || 0); }); if (op) op.already = true; }
        saveLocal(); try { syncStockLocal(entries.map(e => e.p)); } catch (e) { /* تجاهل */ }
        return true;
    }
    if (!isFirebaseReady || !currentUser) {
        await Swal.fire({ icon: 'error', title: 'أنت غير مسجل الدخول!', text: 'سجّل دخول الصيدلي أولاً ليتم الحفظ في الإنترنت.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        return false;
    }
    if (!writesAllowed()) return false;
    const F = fv();
    setSyncText('⏳ جاري الحفظ...');
    const PO = entries.length > 30 ? Prog.open('جاري الحفظ في السحابة') : null;
    try {
        let useMoves = !!(op && op.key && F);
        try { const off = +localStorage.getItem('diwanMovesOff') || 0; if (off && Date.now() - off < 3600000) useMoves = false; } catch (e) { /* تجاهل */ }
        const nChunks = Math.ceil(entries.length / 15), commits = [], doneSlices = new Set(); let pendSlices = false;
        const cpm = new Map((cloudPub || []).map(d => [String(d.id), d]));   // آخر نسخة عامة للمواد من السحابة (أساس المقارنة)
        if (useMoves && !op.gen) {   // (المفتاح المُولَّد حديثاً لا يمكن أن يكون موجوداً فنتخطى الفحص) نسخة firebase compat لا تدعم batch.create: نتحقق من وجود سجل العملية قبل الكتابة (المدير فقط يقرأ السجل، وغيره يتخطى الفحص)
            try {   // نفحص كل شريحة بمفتاحها: شريحة سُجّلت سابقاً لا تُكرَّر، وشريحة لم تُسجَّل (فشل جزئي سابق) تُكمَّل
                const ids = []; for (let k = 0; k < nChunks; k++) ids.push(op.key + (nChunks > 1 ? '#' + k : ''));
                const rs = await Promise.all(ids.map(id => Promise.race([db.collection('pharmacy_moves').doc(id).get(), new Promise(res => setTimeout(() => res(null), 2000))]).catch(() => null)));
                rs.forEach((d0, k) => { if (d0 && d0.exists) { doneSlices.add(k); if (d0.metadata && d0.metadata.hasPendingWrites) pendSlices = true; } });
                if (doneSlices.size === nChunks) { const ae = new Error('already-exists'); ae.code = 'already-exists'; ae.pending = pendSlices; throw ae; }   // pending: السجل موجود في الطابور المحلي فقط (إرسالنا الأصلي لم يُؤكَّد بعد)
                if (doneSlices.size) entries.forEach((e, n) => { if (doneSlices.has(Math.floor(n / 15)) && e.la !== false) { e._rv = true; e.p.qty = (parseInt(e.p.qty) || 0) - (e.dq || 0); e.p.loose = (parseInt(e.p.loose) || 0) - (e.dl || 0); } });   // أثر الشرائح المسجَّلة سابقاً يُلغى محلياً (موجود في السحابة)
                if (doneSlices.size) saveLocal();
            }
            catch (e0) { if (e0 && e0.code === 'already-exists') throw e0; }
        }
        for (let i = 0; i < entries.length; i += 15) {
            if (doneSlices.has(i / 15)) continue;   // هذه الشريحة مسجّلة في السحابة
            const slice = entries.slice(i, i + 15);
            const build = (withMove) => {
            const batch = db.batch();
            slice.forEach(e => {
                if (e.mark && (can('stockEdit') || can('invList'))) e.p.counted = true;   // ضبط العدد يدوياً = المادة صارت مجرودة
                if (e.unmark && can('stockEdit')) e.p.counted = false;   // التراجع عن اعتماد الرصيد
                const { pub, stock, cost } = splitProduct(e.p);
                if (can('stockEdit')) {   // نكتب الحقول المتغيرة فقط عن آخر نسخة من السحابة: جهاز بنسخة قديمة لا يمسح تعديلات جهاز آخر
                    const _b = F && cpm.get(String(e.p.id)), _fl = _b ? pubDiff(pub, _b, F) : null;
                    if (!_b || !F) batch.set(db.collection('pharmacy_products').doc(String(e.p.id)), pub);
                    else if (_fl) batch.set(db.collection('pharmacy_products').doc(String(e.p.id)), _fl.data, { mergeFields: _fl.fields });
                }
                else if (can('invList') && e.priceFields) { const pu = { inStock: pub.inStock }; ['price', 'pricing', 'markupPct', 'subPrice', 'subManual'].forEach(k => { if (pub[k] !== undefined) pu[k] = pub[k]; }); batch.update(db.collection('pharmacy_products').doc(String(e.p.id)), pu); }   // قوائم الجرد: الأسعار فقط
                else batch.update(db.collection('pharmacy_products').doc(String(e.p.id)), { inStock: pub.inStock });   // البائع يحدّث حالة التوفر فقط
                if (e.pubOnly) return;   // لا كتابة في مستندي المخزون والكلفة: الكميات والدفعات والأسعار الشرائية كما هي في السحابة
                const ref = db.collection('pharmacy_stock').doc(String(e.p.id));
                const cur = stockMap[String(e.p.id)];
                if (cost && userRole === 'owner') batch.set(db.collection('pharmacy_cost').doc(String(e.p.id)), cost, { merge: true });
                if (!F || !cur) {
                    if (userRole !== 'owner' && !can('stockEdit') && !can('invList') && F) { const u3 = {}; if (e.dq) u3.qty = F.increment(e.dq); if (e.dl) u3.loose = F.increment(e.dl); if (Object.keys(u3).length) batch.update(ref, u3); return; }
                    batch.set(ref, stock); return;
                }
                const _priv = userRole === 'owner' || can('stockEdit') || can('invList');
                if (!_priv) {   // البائع: تعديل نسبي للكمية فقط (بلا id ولا كتابة مطلقة)، وهو ما تسمح به القواعد
                    const u2 = {}; if (e.dq) u2.qty = F.increment(e.dq); if (e.dl) u2.loose = F.increment(e.dl);
                    if (Object.keys(u2).length) batch.update(ref, u2);
                    return;
                }
                const u = { id: e.p.id };
                if (e.dq) u.qty = F.increment(e.dq);
                if (e.dl) u.loose = F.increment(e.dl);
                if (e.mark && (can('stockEdit') || can('invList'))) u.counted = true;
                if (e.unmark && can('stockEdit')) u.counted = false;
                if (e.set && _priv) Object.keys(e.set).forEach(k => { const v = e.set[k]; u[k] = (v === undefined || v === null) ? F.delete() : v; });   // إعدادات عدّلها المستخدم صراحة (الحد الأدنى، نسبة الإضافة): تُكتب كما هي
                if (!costSplitOn) { if (e.cost !== undefined) { u.costPrice = e.cost; if (e.p.markupPct !== undefined && !(e.set && 'markupPct' in e.set)) u.markupPct = e.p.markupPct === null ? F.delete() : e.p.markupPct; } if (e.lastSet) u.lastPurchase = e.last; }   // نسبة الإضافة تنتقل مع تعديل الكلفة (مشتقّة منها)
                const _canBt = userRole === 'owner' || can('stockEdit') || can('invList');   // البائع تسمح له القواعد بتغيير qty/loose فقط، فلا نكتب الدفعات والتواريخ
                if (e.btOut && _canBt) {
                    const dts = getProductExpiryDates(e.p); u.expiryDates = dts; u.expiryDate = dts[0] || '';
                    const bm = {}; Object.keys(e.p.bt || {}).forEach(k => { const x = e.p.bt[k]; bm[k] = { q: x.q, l: x.l, d: x.d ? 1 : F.delete(), pr: x.pr > 0 ? x.pr : F.delete() }; }); Object.keys(cur.bt || {}).forEach(k => { if (!bm[k]) bm[k] = F.delete(); });
                    u.bt = bm;
                } else if (e.expChanged && _canBt) {
                    if (e.expAdd.length && !e.expRemove.length && Array.isArray(cur.expiryDates)) u.expiryDates = F.arrayUnion(...e.expAdd);
                    else if (e.expRemove.length && !e.expAdd.length && Array.isArray(cur.expiryDates)) u.expiryDates = F.arrayRemove(...e.expRemove);
                    else u.expiryDates = getProductExpiryDates(e.p);
                    u.expiryDate = getProductExpiryDates(e.p)[0] || '';
                }
                batch.set(ref, u, { merge: true });
            });
            if (withMove) batch.set(db.collection('pharmacy_moves').doc(op.key + (nChunks > 1 ? '#' + (i / 15) : '')), { key: op.key, kind: op.kind || '', inv: op.inv || '', no: op.no || '', by: userName || (userRole === 'owner' ? 'المدير' : ''), uid: currentUser.uid, ts: trustedISO(), lines: slice.map(e => ({ p: e.p.id, dq: e.dq || 0, dl: e.dl || 0, q: parseInt(e.p.qty) || 0, l: parseInt(e.p.loose) || 0, countedQty: parseInt(e.p.qty) || 0, systemQtyAtCount: (parseInt(e.p.qty) || 0) - (e.dq || 0) })) });
            return batch;
            };
            try { const _b1 = build(useMoves), _p1 = _b1.commit(); await fsWrite(_p1); commits.push(_p1); }
            catch (e1) {
                if (useMoves && e1 && e1.code === 'permission-denied') {
                    // رفض الإذن قد يعني أن الحركة موجودة أصلاً (القواعد تمنع تعديلها): تحقق قبل أن نكتب بلا سجل حتى لا يتضاعف الخصم
                    let _known = false;
                    try { const d1 = await db.collection('pharmacy_moves').doc(op.key + (nChunks > 1 ? '#' + (i / 15) : '')).get(); _known = true; if (d1 && d1.exists) { const ae = new Error('already-exists'); ae.code = 'already-exists'; throw ae; } } catch (e2) { if (e2 && e2.code === 'already-exists') throw e2; }
                    if (op.retry && !_known) throw e1;   // إعادة إرسال لا نستطيع التحقق فيها من وجود العملية (البائع لا يقرأ حركات المخزون): لا نكتب بلا سجل حتى لا يتضاعف الخصم
                    useMoves = false; try { localStorage.setItem('diwanMovesOff', String(Date.now())); } catch (x) { /* تجاهل */ } try { console.warn('سجل حركات المخزون متوقف ساعة بسبب رفض الإذن'); Swal.fire({ icon: 'warning', title: 'سجل حركات المخزون متوقف مؤقتاً', text: 'رُفضت كتابة سجل الحركة بسبب الصلاحيات، فتُحفظ الكميات دون سجل لمدة ساعة. حدّث التطبيق أو راجع المدير.', toast: true, position: 'bottom', showConfirmButton: false, timer: 6000 }); } catch (x) { /* تجاهل */ } const _p2 = build(false).commit(); await fsWrite(_p2); commits.push(_p2); }   // قواعد حركات المخزون لم تُنشر بعد: نكمل بدونها
                else throw e1;
            }
            progTick(Math.min(i + 15, entries.length), entries.length, 'حُفظ ' + fmtNum(Math.min(i + 15, entries.length)) + ' من ' + fmtNum(entries.length));
        }
        if (op) { op.committed = Promise.all(commits); op.committed.catch(() => { /* يعالجه المستدعي إن انتظره */ }); }   // يتحقق عند تأكيد الخادم فعلاً (قد يتأخر بلا اتصال): تستعمله الفاتورة لتأخير مسح دفتر الإصدار
        syncStockLocal(entries.map(e => e.p));
        setSyncText('☁️ تم الحفظ');
        Prog.end(PO, 'ok', 'تم حفظ ' + fmtNum(entries.length) + ' مادة');
        if (typeof puCoverLines === 'function' && (can('stockEdit') || can('invList'))) puCoverLines(entries.filter(e => e.mark).map(e => e.p.id));
        return true;
    } catch (err) {
        Prog.end(PO, 'quiet');
        setSyncText('❌ فشل الحفظ');
        if (op && err && err.code === 'already-exists') {   // هذه العملية سُجّلت سابقاً: لا نكررها، ونلغي أثرها المحلي ليتطابق مع السحابة
            entries.forEach(e => { if (e.la === false || e._rv) return; e.p.qty = (parseInt(e.p.qty) || 0) - (e.dq || 0); e.p.loose = (parseInt(e.p.loose) || 0) - (e.dl || 0); });   // la=false: الأثر المحلي لم يُطبَّق من المستدعي (تعافٍ) فلا يُعكس
            saveLocal(); setSyncText('☁️ تم الحفظ'); Prog.end(PO, 'quiet'); if (op) op.already = true; if (op) op.pending = !!err.pending; return true;
        }
        const code = err && err.code || '';
        window.__lastWriteErr = { code: code || (err && err.message) || 'error', at: Date.now() };   // لسبب الفشل في تبويب «لم تُزامن»
        if (code === 'receive-only') return false;   // سبق عرض إشعار وضع الاستقبال
        const why = code === 'permission-denied' ? 'لا تملك صلاحية هذه العملية على هذه المادة. راجع المدير لتفعيل صلاحية البيع، أو حدّث التطبيق.' : code === 'not-found' ? 'المادة غير موجودة في مخزون السحابة. يجب أن يضيفها المدير أولاً.' : err.message;
        const names = entries.slice(0, 4).map(e => e.p && e.p.name).filter(Boolean).join('، ');
        try { console.warn('saveProductsDelta', code, err && err.message, entries.map(e => ({ id: e.p && e.p.id, hasStock: !!stockMap[String(e.p && e.p.id)], bt: !!e.btOut, dq: e.dq, dl: e.dl, role: userRole }))); } catch (x) { /* تجاهل */ }
        if (!window.__quietWriteErr) await Swal.fire({ icon: 'error', title: 'خطأ في السحابة', html: escapeHtml(why) + (names ? '<br><small>المواد: ' + escapeHtml(names) + '</small>' : '') + '<br><small dir="ltr">' + escapeHtml(code || '') + '</small>', confirmButtonColor: '#0f1c38' });
        return false;
    }
}

// ---------- نافذة إكمال المواد الفعالة للأصناف القديمة ----------
function openIngredientModal() {
    refreshActiveDatalist();
    const missing = products.filter(p => !(p.activeIngredient || '').trim());
    document.getElementById('ingSummary').innerText = missing.length
        ? `${missing.length} صنف بدون مادة فعالة من أصل ${products.length}. اكتب المادة الفعالة فقط (بدون التركيز)، وللمركّب افصل بـ +`
        : 'كل الأصناف لها مادة فعالة ✅';
    document.getElementById('ingFilter').value = '';
    document.getElementById('ingListContainer').innerHTML = missing.map(p => `
        <div class="ing-row" data-name="${escapeHtml((p.name + ' ' + (p.brand || '')).toLowerCase())}">
            <div class="ing-name">
                <span dir="ltr">${escapeHtml(p.name)}</span>
                <small dir="ltr">${escapeHtml(p.brand || '')} | ${escapeHtml(fixMetaOrder(p.meta))}</small>
            </div>
            <input type="text" class="ing-input" data-id="${p.id}" list="activeList" dir="ltr" placeholder="مثال: Tretinoin">
        </div>
    `).join('');
    document.getElementById('ingModal').style.display = 'flex';
}

function closeIngredientModal() {
    document.getElementById('ingModal').style.display = 'none';
}

function filterIngredientRows() {
    const q = document.getElementById('ingFilter').value.toLowerCase().trim();
    document.querySelectorAll('#ingListContainer .ing-row').forEach(row => {
        row.style.display = row.dataset.name.includes(q) ? '' : 'none';
    });
}

async function saveIngredients() {
    if (!writesAllowed()) return;
    const changed = [];
    document.querySelectorAll('#ingListContainer .ing-input').forEach(inp => {
        const v = inp.value.trim();
        if (!v) return;
        const p = products.find(x => x.id === parseInt(inp.dataset.id));
        if (p) { p.activeIngredient = v; changed.push(p); }
    });
    if (!changed.length) { closeIngredientModal(); return; }
    const ok = await saveProductsPub(changed);
    if (ok) {
        closeIngredientModal();
        renderAll();
        Swal.fire({ icon: 'success', title: `تم حفظ المادة الفعالة لـ ${changed.length} صنف`, toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    }
}

// ============================================================================
// 13. سجل البحث الفاشل (ما يبحث عنه الزبائن ولا يجدونه)
// ============================================================================
const MISS_KEY = 'diwanSearchMisses';
const missSeenThisSession = new Set();
let missTimer = null;
let currentMissList = [];

function normalizeQuery(q) {
    return (q || '').toLowerCase().replace(/\s+/g, ' ').trim();
}

function loadLocalMisses() {
    try { return JSON.parse(localStorage.getItem(MISS_KEY)) || {}; } catch (e) { return {}; }
}

function saveLocalMisses(obj) {
    const keys = Object.keys(obj);
    if (keys.length > 200) {   // نحتفظ بآخر 200 عملية بحث فقط
        keys.sort((a, b) => (obj[a].last || '').localeCompare(obj[b].last || ''))
            .slice(0, keys.length - 200)
            .forEach(k => delete obj[k]);
    }
    try { localStorage.setItem(MISS_KEY, JSON.stringify(obj)); } catch (e) { /* ذاكرة ممتلئة */ }
}

function productSearchText(p) {
    return `${p.name} ${p.brand} ${p.details} ${p.meta} ${catsOf(p).join(' ')} ${p.keywords || ''} ${p.activeIngredient || ''}`.toLowerCase();
}

function scheduleMissCheck(rawQuery) {
    clearTimeout(missTimer);
    const q = normalizeQuery(rawQuery);
    if (q.length < 2 || missSeenThisSession.has(q)) return;
    missTimer = setTimeout(() => {
        const qn = normSearch(q), qt = qn ? qn.split(' ') : [];
        if (products.some(p => searchScore(p, qn, qt) > 0)) return;   // وُجد في أي قسم: ليس بحثاً فاشلاً
        missSeenThisSession.add(q);
        recordFailedSearch(q);
    }, 1800);
}

function recordFailedSearch(q) {
    const misses = loadLocalMisses();
    const entry = misses[q] || { count: 0, last: '' };
    entry.count += 1;
    entry.last = new Date().toISOString();
    misses[q] = entry;
    saveLocalMisses(misses);

    // محاولة تسجيله في السحابة (تنجح فقط إذا سمحت قواعد Firestore بذلك)
    if (isFirebaseReady && db && navigator.onLine) {
        try {
            // معرّف آمن لقواعد R4: بادئة cs_ ثم نص مرمَّز بلا علامات اقتباس أو أقواس (يُدرج المالك المعرّف في onclick؛ معرّف فيه ' يسبب XSS مخزناً)
            const safeId = s => encodeURIComponent(s).replace(/[!'()*]/g, c => '%' + c.charCodeAt(0).toString(16).toUpperCase());
            db.collection('pharmacy_search_misses').doc('cs_' + safeId(q).slice(0, 196)).set({
                query: q,
                count: firebase.firestore.FieldValue.increment(1),
                lastAt: entry.last
            }, { merge: true }).catch(() => {});
        } catch (e) { /* تجاهل */ }
    }
}

async function openMissModal() {
    document.getElementById('missModal').style.display = 'flex';
    const box = document.getElementById('missListContainer');
    box.innerHTML = '<div class="miss-empty">⏳ جاري التحميل...</div>';

    const merged = {};
    Object.entries(loadLocalMisses()).forEach(([q, v]) => { merged[q] = { query: q, count: v.count || 0, last: v.last || '', cloudId: null }; });

    if (isFirebaseReady && currentUser && navigator.onLine) {
        try {
            const snap = await db.collection('pharmacy_search_misses').orderBy('count', 'desc').limit(200).get();
            snap.forEach(doc => {
                const d = doc.data();
                if (!d.query) return;
                const q = normalizeQuery(d.query);
                const prev = merged[q];
                merged[q] = {
                    query: q,
                    count: Math.max(d.count || 0, prev ? prev.count : 0),   // نتجنب العد المزدوج لبحث هذا الجهاز
                    last: (d.lastAt || '') > (prev ? prev.last : '') ? (d.lastAt || '') : (prev ? prev.last : ''),
                    cloudId: doc.id
                };
            });
        } catch (e) { /* القواعد لا تسمح بالقراءة: نعرض السجل المحلي فقط */ }
    }

    currentMissList = Object.values(merged).sort((a, b) => b.count - a.count || (b.last || '').localeCompare(a.last || ''));
    renderMissList();
}

function renderMissList() {
    const box = document.getElementById('missListContainer');
    if (!currentMissList.length) {
        box.innerHTML = '<div class="miss-empty">لا توجد عمليات بحث فاشلة مسجّلة بعد.<br><small>يُسجَّل هنا أي اسم يُبحث عنه ولا يوجد في أي قسم.</small></div>';
        return;
    }
    box.innerHTML = currentMissList.map(m => `
        <div class="miss-row">
            <span class="miss-q" dir="auto">${escapeHtml(m.query)}</span>
            <span class="miss-count">${m.count}×</span>
            <span class="miss-date">${m.last ? fmtDate(m.last) : ''}</span>
        </div>
    `).join('');
}

function closeMissModal() {
    document.getElementById('missModal').style.display = 'none';
}

async function copyMissList() {
    if (!currentMissList.length) return;
    const text = currentMissList.map(m => `${m.query} (${m.count})`).join('\n');
    try {
        await navigator.clipboard.writeText(text);
        Swal.fire({ icon: 'success', title: 'تم نسخ القائمة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 });
    } catch (e) {
        Swal.fire({ icon: 'error', title: 'تعذر النسخ', text: 'انسخ القائمة يدوياً.', confirmButtonColor: '#0f1c38' });
    }
}

async function clearMissList() {
    const res = await Swal.fire({
        title: 'مسح سجل البحث الفاشل؟',
        text: 'سيُحذف السجل من هذا الجهاز ومن السحابة (إن كان مسجلاً دخولك).',
        icon: 'warning',
        showCancelButton: true,
        confirmButtonColor: '#ef4444',
        confirmButtonText: 'نعم، امسح',
        cancelButtonText: 'إلغاء'
    });
    if (!res.isConfirmed) return;
    localStorage.removeItem(MISS_KEY);
    missSeenThisSession.clear();
    const cloudIds = currentMissList.filter(m => m.cloudId).map(m => m.cloudId);
    if (cloudIds.length && isFirebaseReady && currentUser && navigator.onLine) {
        const PO = Prog.open('جاري مسح السجل من السحابة');
        try {
            for (let i = 0; i < cloudIds.length; i += 400) {
                const batch = db.batch();
                cloudIds.slice(i, i + 400).forEach(id => batch.delete(db.collection('pharmacy_search_misses').doc(id)));
                await batch.commit();
                progTick(Math.min(i + 400, cloudIds.length), cloudIds.length, 'مُسح ' + fmtNum(Math.min(i + 400, cloudIds.length)) + ' من ' + fmtNum(cloudIds.length));
            }
            Prog.end(PO, 'ok', 'تم مسح السجل');
        } catch (e) { console.warn('Clear misses error:', e); Prog.end(PO, 'fail', 'تعذّر مسح السجل من السحابة', e && e.message); }
    }
    currentMissList = [];
    renderMissList();
}

// ============================================================================
// 14. النسخ الاحتياطي (تصدير / استرجاع)
// ============================================================================
function buildBackupObject() {
    return {
        app: 'diwan-pharmacy',
        version: 1,
        exportedAt: trustedISO(),   // ساعة موثوقة (مصحّحة بفرق الخادم) لتُقارَن بحركات المخزون
        movesWm: (window.__bkCloud && (Date.now() - Date.parse(window.__bkCloud.at || 0)) < 8000 && (window.__bkCloud.moves || []).reduce((m, x) => { const t = String((x.data && x.data.ts) || ''); return t > m ? t : m; }, '')) || '',   // أحدث حركة مضمَّنة (تُعتمد فقط إن كانت قراءة السحابة حديثة، وإلا يُستعمل exportedAt حتى لا يُخصم المبيع مرتين)
        departments,
        subCategories,
        deptSubs,
        taxLegacy,
        learn: typeof learnExport === 'function' ? learnExport() : {},
        scan: typeof scExport === 'function' ? scExport() : {},
        lowStockThreshold,
        alertMonths,
        pricingCfg,
        subTypes,
        formCfg: typeof formCfg !== 'undefined' ? formCfg : null,
        products
    };
}

function todayStamp() {   // تاريخ اليوم المحلي (وليس UTC): بين 12 و3 ليلاً بتوقيت بغداد كان يعطي تاريخ الأمس
    const n = new Date(), p = v => String(v).padStart(2, '0');
    return n.getFullYear() + '-' + p(n.getMonth() + 1) + '-' + p(n.getDate());
}
function timeStamp() {   // تاريخ + ساعة لأسماء نسخ الأمان كي لا تُكتب فوق بعضها
    const n = new Date(), p = x => String(x).padStart(2, '0');
    return todayStamp() + '-' + p(n.getHours()) + p(n.getMinutes()) + p(n.getSeconds());
}

function fmtBytes(n) { return n < 1024 ? n + ' بايت' : n < 1048576 ? (n / 1024).toFixed(0) + ' ك.ب' : (n / 1048576).toFixed(1) + ' م.ب'; }
// يحاول الحفظ/المشاركة؛ يرجع 'shared' | 'downloaded' | 'cancelled' | 'blocked' (المتصفح منع لأن الضغطة انتهت صلاحيتها بعد الانتظار)
async function dlTry(blob, filename, mime) {
    if (window.NAT && NAT.is) {   // داخل التطبيق: الحفظ في Documents، وإن فشل (مثل ملف بنفس الاسم) يُعاد باسم بوقت، ثم المشاركة؛ والتنزيل عبر المتصفح لا يعمل داخل التطبيق فيُبلَّغ بالفشل
        let sp = await NAT.saveBlob(blob, filename);
        if (!sp) { const t = new Date(), z = n => String(n).padStart(2, '0'); sp = await NAT.saveBlob(blob, filename.replace(/(\.[^.\/]*)?$/, '_' + z(t.getHours()) + z(t.getMinutes()) + z(t.getSeconds()) + '$1')); }
        if (sp) { window._natSavedPath = sp; return 'saved'; }
        if (NAT.shareFile) { const sh = await NAT.shareFile(blob, filename, filename); if (sh) return sh === 'cancelled' ? 'cancelled' : 'shared'; }
        return 'failed';
    }
    const isMobile = /iPhone|iPad|Android/i.test(navigator.userAgent);
    if (isMobile && navigator.canShare && navigator.share) {
        try {
            const file = new File([blob], filename, { type: mime });
            if (navigator.canShare({ files: [file] })) { await navigator.share({ files: [file], title: filename }); return 'shared'; }
        } catch (e) {
            if (e && e.name === 'AbortError') return 'cancelled';   // أغلق المستخدم القائمة
            if (e && e.name === 'NotAllowedError') return 'blocked';
        }
    }
    try {
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a'); a.href = url; a.download = filename;
        document.body.appendChild(a); a.click(); a.remove();
        setTimeout(() => URL.revokeObjectURL(url), 60000);
        return isMobile && /iPhone|iPad/i.test(navigator.userAgent) ? 'blocked' : 'downloaded';
    } catch (e) { return 'blocked'; }
}
async function downloadFile(filename, content, mime) {
    const PO = Prog.open('جاري تجهيز الملف', { text: filename });
    try {
        PO.h.text_('تجهيز الملف...');
        const blob = new Blob([content], { type: mime });
        const size = fmtBytes(blob.size);
        let r = await dlTry(blob, filename, mime);
        if (r === 'blocked') {   // ضغطة جديدة من المستخدم تسمح بالحفظ
            Prog.end(PO, 'quiet');
            const _rd = await Swal.fire({ icon: 'success', title: 'الملف جاهز', html: `<div style="line-height:1.9;font-size:.92rem"><b dir="ltr">${escapeHtml(filename)}</b><br>الحجم: ${size}<br><small style="color:#64748b">اضغط «حفظ الملف» وبعدها اختر «حفظ في الملفات» أو أرسله لنفسك.</small></div>`, showCancelButton: true, confirmButtonText: '💾 حفظ الملف', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
                preConfirm: async () => { const x = await dlTry(blob, filename, mime); if (x === 'blocked') { try { window.open(URL.createObjectURL(blob), '_blank'); } catch (e) { /* تجاهل */ } } return true; } });
            return _rd && _rd.isConfirmed ? 'downloaded' : 'cancelled';
        }
        if (r === 'cancelled') { Prog.end(PO, 'quiet'); return 'cancelled'; }
        if (r === 'failed') {   // لا يبقى الفشل صامتاً: رسالة بالسبب
            const why = String(window._natErr || '').trim();
            Prog.end(PO, 'fail', 'تعذر حفظ الملف', why);
            await Swal.fire({ icon: 'error', title: 'تعذر حفظ الملف على هذا الجهاز', html: 'لم يُحفظ الملف ولم تُفتح نافذة المشاركة.' + (why ? '<br>السبب: <bdi dir="ltr">' + escapeHtml(why) + '</bdi>' : '') + '<br>تأكد من توفر مساحة في الجهاز ثم أعد المحاولة.' });
            return 'failed';
        }
        Prog.end(PO, 'ok', (r === 'saved' ? 'تم الحفظ في ' + window._natSavedPath : r === 'shared' ? 'تمت المشاركة' : 'تم التنزيل') + ' — ' + filename + ' (' + size + ')');
        return r;
    } catch (e) { Prog.end(PO, 'fail', 'تعذر تجهيز الملف', e && e.message); throw e; }
}

function exportBackupJson() {
    downloadFile(`diwan-backup-${todayStamp()}.json`, JSON.stringify(buildBackupObject(), null, 2), 'application/json');
}

function csvCell(v) {
    const s = String(v === null || v === undefined ? '' : v);
    return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
}

function exportCsv() {
    const headers = ['القسم', 'التصنيف', 'الشركة', 'الاسم التجاري', 'المادة الفعالة', 'العبوة', 'السعر', 'الكمية', 'حد التنبيه', 'تواريخ النفاذ', 'الكلمات المفتاحية', 'الوصف'];
    const rows = products.map(p => [
        deptsOf(p).join(' + '), catsOf(p).join(' + '), p.brand || '', p.name || '', p.activeIngredient || '',
        fixMetaOrder(p.meta), p.price || 0, p.qty || 0,
        isNaN(parseInt(p.minQty)) ? '' : p.minQty,
        getProductExpiryDates(p).join(' ; '),
        p.keywords || '', p.details || ''
    ]);
    const csv = '\uFEFF' + [headers, ...rows].map(r => r.map(csvCell).join(',')).join('\r\n');   // BOM ليقرأ Excel العربية صحيحة
    downloadFile(`diwan-products-${todayStamp()}.csv`, csv, 'text/csv;charset=utf-8');
}

function validateBackup(data) {
    if (!data || typeof data !== 'object' || !Array.isArray(data.products)) return 'الملف ليس نسخة احتياطية لهذا التطبيق.';
    if (data.importMeta && (data.importMeta.kind === 'history-import' || data.importMeta.kind === 'history-replace' || data.importMeta.kind === 'bonus-sale-patch' || data.importMeta.kind === 'last-buy')) return null;   // استيراد سجلات بلا أصناف
    if (data.products.length === 0) return 'النسخة الاحتياطية لا تحتوي أي أصناف.';
    const bad = data.products.find(p => !p || typeof p !== 'object' || p.id === undefined || p.id === null || !p.name);
    if (bad) return 'بعض الأصناف في الملف ناقصة (بدون رقم أو اسم).';
    if (data.chk && typeof bkHash === 'function' && bkHash(JSON.stringify(data.products)) !== data.chk) return 'الملف تالف أو عُدِّل بعد تصديره (فشل فحص السلامة). لا يمكن استرجاعه.';
    return null;
}

async function restoreBackup(event) {
    const input = event.target;
    const file = input.files && input.files[0];
    if (!file) return;
    try {
        if (!currentUser) {
            await Swal.fire({ icon: 'error', title: 'سجّل دخول الصيدلي أولاً', text: 'الاسترجاع يكتب في السحابة، لذلك يحتاج تسجيل الدخول.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
            return;
        }
        if (!requireOnline()) return;

        let data;
        const rh = Prog.start('قراءة الملف', { text: file.name + ' (' + fmtBytes(file.size) + ')' });
        try { data = JSON.parse(await file.text()); rh.ok('تمت قراءة الملف'); } catch (e) { data = null; rh.fail('تعذر قراءة الملف', 'الملف تالف أو ليس نسخة احتياطية'); }
        const problem = validateBackup(data);
        if (problem) {
            await Swal.fire({ icon: 'error', title: 'ملف غير صالح', text: problem, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
            return;
        }

        await applyBackupData(data);
        try { if (window.ImgStore) await ImgStore.restoreAuto(); } catch (e) { /* تجاهل */ }
    } catch (err) {
        Swal.fire({ icon: 'error', title: 'تعذر الاسترجاع', text: err.message || String(err), confirmButtonColor: '#0f1c38' });
    } finally {
        input.value = '';
    }
}

// رفع بيانات الأصناف العامة فقط (pharmacy_products) بدمج الحقول المتغيّرة؛ المخزون والكلفة تبقى كما هي في السحابة
async function bkPushInfoOnly(list, PH, existingIds) {
    const F = fv(), cpm = new Map((cloudPub || []).map(d => [String(d.id), d]));
    const withTimeout = (pr, ms) => Promise.race([pr, new Promise((_, rej) => setTimeout(() => rej(new Error('لم يصل تأكيد الخادم في الوقت المحدد؛ قد تُنفَّذ الكتابة لاحقاً من الطابور المحلي. تحقق من الاتصال ثم أعد المحاولة إن لزم')), ms))]);
    for (let i = 0; i < list.length; i += 20) {
        const batch = db.batch(); let any = false;
        list.slice(i, i + 20).forEach(bp => {
            const p = products.find(x => x.id === bp.id); if (!p) return;
            const { pub, stock, cost } = splitProduct(p), base = cpm.get(String(p.id)), ref = db.collection('pharmacy_products').doc(String(p.id));
            if (!base && existingIds && existingIds.has(p.id)) return;   // موجود محلياً لكن نسخته السحابية غير محمّلة: لا نكتب شيئاً (لا مخزون ولا غيره)
            if (!base) { batch.set(ref, pub); batch.set(db.collection('pharmacy_stock').doc(String(p.id)), stock); if (cost) batch.set(db.collection('pharmacy_cost').doc(String(p.id)), cost); any = true; return; }   // صنف جديد كلياً: يُكتب كاملاً
            const fl = F ? pubDiff(pub, base, F) : null;
            if (fl) {   // لا نحذف حقولاً من السحابة: نكتب المتغيّر الموجود في النسخة فقط (نسخة قديمة قد لا تحمل حقولاً أحدث)
                const fields = fl.fields.filter(k => k in pub), data = {}; fields.forEach(k => { data[k] = pub[k]; });
                if (fields.length) { batch.set(ref, data, { mergeFields: fields }); any = true; }
            } else if (!F) { batch.set(ref, pub); any = true; }
        });
        if (any) await withTimeout(batch.commit(), 60000);   // تأكيد فعلي من الخادم (لا نكتفي بقبول محلي)
        if (PH) PH.set(12 + Math.round(58 * Math.min(i + 20, list.length) / list.length), 'رُفع ' + fmtNum(Math.min(i + 20, list.length)) + ' من ' + fmtNum(list.length));
    }
}
async function applyBackupData(data) {
    let PH = null;
    try {
        if (!currentUser) {
            await Swal.fire({ icon: 'error', title: 'سجّل دخول الصيدلي أولاً', text: 'الاسترجاع يكتب في السحابة، لذلك يحتاج تسجيل الدخول.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
            return;
        }
        if (!requireOnline()) return;
        if (typeof bkRefresh === 'function' && data.version >= 2) await bkRefresh();
        if (data.importMeta && data.importMeta.kind === 'history-import') { await applyHistoryImport(data); return; }
        if (data.importMeta && data.importMeta.kind === 'history-replace') { await applyHistoryReplace(data); return; }
        if (data.importMeta && data.importMeta.kind === 'bonus-sale-patch') { await applyBonusPatch(data); return; }
        if (data.importMeta && data.importMeta.kind === 'last-buy') { await applyLastBuyImport(data); return; }
        const existingIds = new Set(products.map(p => p.id));
        const replaced = data.products.filter(p => existingIds.has(p.id)).length;
        const added = data.products.length - replaced;
        const when = data.exportedAt ? fmtDate(data.exportedAt) : 'غير معروف';

        const isImp = !!(data.importMeta && data.importMeta.kind);
        const ok = await Swal.fire({
            title: isImp ? 'استيراد أصناف جديدة؟' : 'استرجاع النسخة الاحتياطية؟',
            html: isImp ? `<div style="text-align:right; line-height:1.9; font-size:0.92rem;">
                أصناف جديدة ستُضاف: <b>${added}</b><br>
                أصناف موجودة سيُستبدل بها: <b>${replaced}</b><br>
                أصناف رُبطت بأصناف موجودة ولن تتكرر: <b>${Number(data.importMeta.linked) || 0}</b><br>
                <span style="color:#64748b;">تدخل الأصناف بالكمية صفر وبدون سعر بيع، ضمن «قسم غير مصنّف». قبل الاستيراد تُنزَّل نسخة احتياطية كاملة تلقائياً.</span>
            </div>` : `<div style="text-align:right; line-height:1.9; font-size:0.92rem;">
                تاريخ النسخة: <b>${escapeHtml(when)}</b><br>
                أصناف جديدة ستُضاف: <b>${added}</b><br>
                أصناف موجودة ستُستبدل بنسختها القديمة: <b>${replaced}</b><br>
                <span style="color:#64748b;">لن يُحذف أي صنف موجود حالياً غير موجود في النسخة. والصور لا تتأثر (هي محفوظة في GitHub).</span>
                <hr style="margin:8px 0;border:none;border-top:1px solid #e2e8f0;">
                <b>الخيار الموصى به:</b> «بيانات الأصناف والأسعار»: يُرجع بيانات الأصناف مع إبقاء المخزون والكلفة والدفعات الحالية كما هي. وتُعرض السجلات (فواتير، وارد، دفتر، مصروفات…) الموجودة في الملف وغير الموجودة حالياً لتختار إضافتها أو تخطيها.<br>
                <b>الاسترجاع الكامل</b> يستبدل الكميات بكميات النسخة ثم يُعيد تطبيق حركات المخزون المسجّلة بعد تاريخ النسخة.
                ${typeof bkPreviewHtml === 'function' ? bkPreviewHtml(data) : ''}
            </div>`,
            icon: 'question',
            showCancelButton: true,
            showDenyButton: !isImp,
            confirmButtonColor: '#0f1c38',
            denyButtonColor: '#b45309',
            confirmButtonText: isImp ? 'نعم، استرجع' : 'بيانات الأصناف والأسعار (موصى به)',
            denyButtonText: 'استرجاع كامل مع المخزون',
            cancelButtonText: 'إلغاء'
        });
        if (!ok.isConfirmed && !ok.isDenied) return;
        if (!isImp && !(cloudPub && cloudPub.length)) {   // أصناف السحابة غير محمّلة: نتحقق من الخادم مباشرة (حتى لو كان الجهاز نفسه فارغاً)
            const chk = await Swal.fire({ icon: 'warning', title: 'أصناف السحابة غير محمّلة', html: '<div style="text-align:right;line-height:1.9;font-size:0.92rem;">لم تُحمَّل أصناف السحابة أو أنها فارغة. يمكن التحقق من الخادم مباشرة قبل المتابعة حتى لا تُكتب بيانات قديمة فوق الحالية.</div>', showCancelButton: true, confirmButtonText: 'تحقق من الخادم', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', reverseButtons: true });
            if (!chk.isConfirmed) return;
            let empty = false; try { const sn = await db.collection('pharmacy_products').limit(1).get({ source: 'server' }); empty = sn.empty; } catch (e) { /* لا نتابع عند تعذر التحقق */ }
            if (!empty) { await Swal.fire({ icon: 'info', title: 'لا يمكن المتابعة', text: 'تعذر التحقق من خلو السحابة، أو أن فيها أصنافاً لم تُحمَّل بعد. أعد المحاولة بعد اكتمال التحميل.', confirmButtonColor: '#0f1c38' }); return; }
            if (!ok.isDenied) { await Swal.fire({ icon: 'info', title: 'السحابة فارغة', text: 'السحابة خالية من الأصناف، ولا تكفي نسخة «الأصناف والأسعار» لإعادة بنائها لأنها لا تكتب المخزون من الملف. اختر «استرجاع كامل مع المخزون».', confirmButtonColor: '#0f1c38' }); return; }
        }
        const stockMode = !isImp && ok.isDenied;   // true = استرجاع المخزون والكلفة من النسخة
        if (stockMode) {
            if (data.scope === 'partial') { await Swal.fire({ icon: 'error', title: 'هذه النسخة جزئية', text: 'صُدِّرت من حساب بلا صلاحية كاملة، فلا تصلح لاسترجاع المخزون. استعمل خيار «بيانات الأصناف والأسعار».', confirmButtonColor: '#0f1c38' }); return; }
            const noStock = data.products.filter(p => p && p.qty === undefined).length;
            if (noStock > data.products.length * 0.5) { await Swal.fire({ icon: 'error', title: 'النسخة لا تحمل حقول المخزون', text: 'أكثر من نصف الأصناف بلا كمية، فاسترجاعها سيصفّر المخزون. استعمل «بيانات الأصناف والأسعار».', confirmButtonColor: '#0f1c38' }); return; }
            const c2 = await Swal.fire({ icon: 'warning', title: 'تأكيد الاسترجاع الكامل', html: '<div style="text-align:right;line-height:1.9;font-size:0.92rem;">ستُستبدل كميات وكلفة ودفعات كل الأصناف بما في النسخة، ثم تُعاد حركات المخزون اللاحقة لتاريخها.<br>قبل ذلك تُنزَّل نسخة أمان من وضعك الحالي.</div>', showCancelButton: true, confirmButtonColor: '#b45309', confirmButtonText: 'نعم، استرجاع كامل', cancelButtonText: 'إلغاء', reverseButtons: true });
            if (!c2.isConfirmed) return;
        }
        const ceN = (data.cloudExtras && data.cloudExtras.colls) ? Object.keys(data.cloudExtras.colls).reduce((t, k) => t + (k === 'pharmacy_users' ? 0 : (data.cloudExtras.colls[k] || []).length), 0) + ((data.cloudExtras.moves || []).length) : 0;
        const estW = (isImp || stockMode ? 3 : 1) * Math.max(data.products.length, stockMode ? products.length : 0) + ['purchases', 'invoices', 'ledger', 'suppliers'].reduce((t, k) => t + (Array.isArray(data[k]) ? data[k].length : 0), 0) + ceN;   // تقدير الكتابات (حصة الخطة المجانية 20 ألفاً يومياً؛ يُضاف نحو الضعف للقراءات)
        const _us = usageGet(), _room = usageCap('w') - _us.w, _needGrant = (estW + 300) > _room;   // حدّ الجهاز اليومي للكتابة قد ينقطع به الاسترجاع في منتصفه
        if (estW > 12000 || _needGrant) {
            const q = await Swal.fire({ icon: 'warning', title: isImp ? 'استيراد كبير' : 'استرجاع كبير', html: '<div style="text-align:right;line-height:1.9;font-size:0.92rem;">يُقدَّر أن يحتاج هذا ' + (isImp ? 'الاستيراد' : 'الاسترجاع') + ' نحو <b>' + fmtNum(estW) + '</b> عملية كتابة، إضافة إلى قراءات للتحقق. الحد اليومي في الخطة المجانية 20 ألف كتابة و50 ألف قراءة، مشتركة مع عمل الصيدلية.' + (_needGrant ? '<br>الحد اليومي لهذا الجهاز <b>' + fmtNum(usageCap('w')) + '</b> كتابة، والمتبقي منه <b>' + fmtNum(Math.max(0, _room)) + '</b>. عند المتابعة يُرفع حد هذا الجهاز لهذا اليوم بمقدار ما يلزم ليكتمل ' + (isImp ? 'الاستيراد' : 'الاسترجاع') + ' ولا يتوقف في منتصفه.' : '') + '</div>', showCancelButton: true, confirmButtonText: 'متابعة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', reverseButtons: true });
            if (!q.isConfirmed) return;
            if (_needGrant) { usageGrant(Math.ceil(estW * 2), estW + 300 - Math.max(0, _room)); if (usagePaused === 'cap') await usageResume(); }
        }
        if (stockMode && (usagePaused || recvOnly() || pendingOps > 0 || startupPending)) {   // الاسترجاع الكامل يعيد حركات ما بعد النسخة من السحابة: يحتاج مزامنة فعّالة ولا شيء معلّق
            await Swal.fire({ icon: 'warning', title: 'لا يمكن الاسترجاع الكامل الآن', text: 'المزامنة موقوفة أو فيها عمليات لم تصل للسحابة. انتظر حتى تظهر الحالة «متزامن» ثم أعد المحاولة.' });
            return;
        }
        PH = Prog.start(isImp ? 'استيراد الأصناف' : 'استرجاع النسخة الاحتياطية', { text: 'بدء...' });
        if (typeof buildFullBackup === 'function') {   // نسخة أمان تلقائية قبل أي استيراد أو استرجاع (لا يكتب فوقها النسخ التلقائية)
            PH.span(0, 10);
            const _sf = await downloadFile(`diwan-before-${isImp ? 'import' : 'restore'}-${timeStamp()}.json`, JSON.stringify(buildFullBackup()), 'application/json');
            if (_sf === 'cancelled') {   // لم تُحفظ نسخة الأمان: لا نكمل إلا بتأكيد صريح
                const go = await Swal.fire({ icon: 'warning', title: 'لم تُحفظ نسخة الأمان', text: 'لا يمكن التراجع عن الاسترجاع بدونها. الأفضل إيقاف العملية وإعادتها وحفظ الملف.', showCancelButton: true, confirmButtonText: 'إيقاف الاسترجاع', cancelButtonText: 'متابعة بدون نسخة أمان', reverseButtons: true });
                if (go.isConfirmed || go.isDismissed && go.dismiss !== Swal.DismissReason.cancel) { Prog.end(PH, 'quiet'); return; }
            }
        }
        PH.set(10, 'تجهيز البيانات...');

        const byId = new Map(products.map(p => [p.id, p]));
        const keepKeys = [...new Set([].concat(STOCK_FIELDS, COST_FIELDS, ['counted', 'loose', 'qty']))];
        let replayed = 0;
        if (!isImp && !stockMode) {   // معلومات وأسعار فقط: المخزون والكلفة والدفعات الحالية تبقى
            data.products.forEach(bp => { const c = byId.get(bp.id); if (!c) { byId.set(bp.id, bp); return; } const m = Object.assign({}, bp); keepKeys.forEach(k => { if (k in c) m[k] = c[k]; else delete m[k]; }); byId.set(bp.id, m); });
        } else if (stockMode) {   // كامل: كميات النسخة ثم حركات ما بعدها
            data.products.forEach(bp => { const c = byId.get(bp.id); if (c && bp.qty === undefined) { const m = Object.assign({}, bp); keepKeys.forEach(k => { if (k in c) m[k] = c[k]; else delete m[k]; }); byId.set(bp.id, m); } else byId.set(bp.id, bp); });   // صنف بلا كمية في الملف: يبقى مخزونه الحالي
            try {
                const inFile = new Set(((data.cloudExtras && data.cloudExtras.moves) || []).map(x => x.id));   // حركات موجودة في الملف نفسه كانت محسوبة في كميات النسخة
                const sn = await db.collection('pharmacy_moves').where('ts', '>', String(data.movesWm || data.exportedAt || '')).get({ source: 'server' });
                const sum = new Map(); sn.forEach(d => { if (inFile.has(d.id)) return; (d.data().lines || []).forEach(l => { const a = sum.get(String(l.p)) || { q: 0, l: 0 }; a.q += l.dq || 0; a.l += l.dl || 0; sum.set(String(l.p), a); }); });
                const byStr = new Map([...byId.values()].map(x => [String(x.id), x]));
                sum.forEach((a, pid) => {
                    const p = byStr.get(pid); if (!p || !(a.q || a.l)) return;
                    const sc = hasRetail(p) ? subCountOf(p) : 0;
                    if (sc > 1) { const tot = Math.max(0, (parseInt(p.qty) || 0) * sc + (parseInt(p.loose) || 0) + a.q * sc + a.l); p.qty = Math.floor(tot / sc); p.loose = tot % sc; }   // بالوحدة الكلية ثم تطبيع علب/أجزاء
                    else { p.qty = Math.max(0, (parseInt(p.qty) || 0) + a.q + a.l); p.loose = 0; }
                    replayed++;
                });
            } catch (e) { Prog.end(PH, 'quiet'); await Swal.fire({ icon: 'error', title: 'تعذّر قراءة حركات المخزون اللاحقة', text: 'أُوقف الاسترجاع ولم يتغيّر شيء. تأكد من الاتصال بالإنترنت وأعد المحاولة.' }); return; }
        } else data.products.forEach(bp => { const c = byId.get(bp.id); if (!c) { byId.set(bp.id, bp); return; } const m = Object.assign({}, bp); keepKeys.forEach(k => { if (k in c) m[k] = c[k]; else delete m[k]; }); byId.set(bp.id, m); });   // استيراد أصناف: الموجود يأخذ معلومات الملف ويحتفظ بمخزونه وكلفته ودفعاته (لا يُصفَّر)
        products = [...byId.values()].sort((a, b) => b.id - a.id);

        if (Array.isArray(data.departments)) departments = [...new Set([...departments, ...data.departments])];
        if (Array.isArray(data.subCategories)) subCategories = [...new Set([...subCategories, ...data.subCategories])];
        if (data.deptSubs && typeof data.deptSubs === 'object') deptSubs = { ...deptSubs, ...data.deptSubs };
        if (data.taxLegacy && Array.isArray(data.taxLegacy.d)) taxLegacy = { d: [...new Set([...taxLegacy.d, ...data.taxLegacy.d])], c: [...new Set([...taxLegacy.c, ...(data.taxLegacy.c || [])])] };
        if (data.learn && typeof learnImport === 'function') learnImport(data.learn, true);
        if (typeof data.lowStockThreshold === 'number') lowStockThreshold = data.lowStockThreshold;
                if (Array.isArray(data.alertMonths) && data.alertMonths.length === 3) alertMonths = data.alertMonths;
        if (data.pricingCfg) pricingCfg = normPricingCfg(data.pricingCfg);
        /* قائمة الأنواع القديمة مُلغاة */
        if (data.formCfg && typeof formCfgImport === 'function') formCfgImport(data.formCfg);

        if (isImp) {   // الاستيراد: نكتب الأصناف الجديدة فقط ونُظهر أي خطأ من السحابة بوضوح
            PH.set(12, 'حفظ الإعدادات...'); await pushToCloud(true);
            PH.span(15, 90);
            const okSave = await saveProductsBatch(data.products.map(bp => byId.get(bp.id) || bp));   // المدموج (الموجود يحتفظ بمخزونه)
            if (!okSave) {
                const bad = new Set(data.products.map(p => p.id));
                products = products.filter(p => !bad.has(p.id) || existingIds.has(p.id));
                saveLocal(); renderAll();
                if (PH) PH.fail('لم يُحفظ الاستيراد', 'لم تُحفظ الأصناف في السحابة ولم يتغير شيء في أصنافك');
                await Swal.fire({ icon: 'error', title: 'لم يُحفظ الاستيراد', text: 'لم تُحفظ الأصناف في السحابة، ولم يتغير شيء في أصنافك. أرسل نص الخطأ الظاهر قبل هذه النافذة.', confirmButtonColor: '#0f1c38' });
                return;
            }
        } else if (!stockMode) { PH.span(12, 70); await pushToCloud(true, true); await bkPushInfoOnly(data.products, PH, existingIds); }   // معلومات وأسعار: حقول الصنف العامة فقط، لا يُكتب المخزون ولا الكلفة إطلاقاً
        else { PH.span(12, 70); await pushToCloud(false, true); try { syncStockLocal(products); } catch (e) { /* تجاهل */ } }
        let restRep = '';
        PH.span(70, 98);
        if (typeof bkRestoreRest === 'function') restRep = await bkRestoreRest(data);
        renderAll();
        if (replayed) { try { await Swal.fire({ icon: 'info', title: 'راجع الدفعات وتواريخ الصلاحية', text: 'أُعيدت حركات المخزون على الكميات الكلية فقط، لعدد ' + replayed + ' صنف. قد لا تطابق الدفعات وتواريخ الصلاحية الكمية الكلية، فراجعها من الجرد للأصناف المتأثرة.', confirmButtonColor: '#0f1c38' }); } catch (e) { /* تجاهل */ } }
        PH.set && PH.set(99, 'التحقق من وصول الكتابات للخادم...');
        let queued = false; try { queued = await Promise.race([db.waitForPendingWrites().then(() => false), new Promise(r => setTimeout(() => r(true), 20000))]); } catch (e) { /* تجاهل */ }   // هل وصلت الكتابات للخادم فعلاً؟
        if (queued) { try { lsSet('diwanNeedsPush', '1'); } catch (e) { /* تجاهل */ } restRep = (restRep ? restRep + '\n' : '') + 'تنبيه: بعض الكتابات ما زالت في الطابور المحلي وستُرسل تلقائياً عند توفر الاتصال والحصة.'; }
        PH.ok((isImp ? 'تم الاستيراد' : 'تم الاسترجاع') + ' — ' + fmtNum(data.products.length) + ' صنف' + (replayed ? ' + ' + fmtNum(replayed) + ' صنف أُعيد تطبيق حركاته' : ''));
        Swal.fire({ icon: 'success', title: isImp ? 'تم الاستيراد' : 'تم الاسترجاع', text: `${data.products.length} صنف` + (restRep ? '\n' + restRep : ''), confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
    } catch (err) {
        if (PH) PH.fail('تعذر الاسترجاع', err.message || String(err));
        Swal.fire({ icon: 'error', title: 'تعذر الاسترجاع', text: err.message || String(err), confirmButtonColor: '#0f1c38' });
    }
}

// ============================================================================
// 15. مسح العبوة بالذكاء الصناعي: Gemini API أو Firebase AI Logic (مع رجوع احتياطي للقارئ العادي)
// ============================================================================
// ---- إعدادات Firebase AI Logic (تُضبط مرة واحدة هنا، وليست أسراراً) ----
const AI_DEFAULT_MODEL = 'gemini-3.8-flash';
const AI_TIMEOUT_MS = 90000;
// كل المحركات مجانية 100%: Gemini (باقة AI Studio المجانية) + Groq/OpenRouter (:free فقط) + Tesseract محلي. لا Firebase ولا بحث جوجل (يحتاجان فوترة)
const AI_ENGINES = { auto: 'تلقائي ذكي (مجاني)', gemini: 'Gemini مجاني (صور + نص)', openai: 'Groq / OpenRouter مجاني (نص فقط)', local: 'قراءة عادية بدون إنترنت (Tesseract)' };
const GEMINI_FREE_RE = /^gemini-\d+(\.\d+)?-flash(-lite)?$/;   // Flash فقط (لا Pro ولا preview)
const GROQ_DEFAULT_MODEL = 'llama-3.3-70b-versatile';
// إعدادات المحرك تُحفظ على هذا الجهاز فقط (لا تُرفع للسحابة ولا تدخل النسخة الاحتياطية)
const AI_LS = { engine: 'diwanAiEngine', key: 'diwanGeminiKey', gModel: 'diwanGeminiModel', fModel: 'diwanFbAiModel', web: 'diwanAiWebSearch', oaiProv: 'diwanOaiProv', oaiKey: 'diwanOaiKey', oaiModel: 'diwanOaiModel', oaiBase: 'diwanOaiBase' };
const OAI_PRESETS = { groq: 'https://api.groq.com/openai/v1', openrouter: 'https://openrouter.ai/api/v1' };
function oaiProv() { const p = aiGet('oaiProv', 'groq'); return OAI_PRESETS[p] ? p : 'groq'; }
function oaiBase() { return OAI_PRESETS[oaiProv()]; }

function aiGet(k, d) {
    const def = (d === undefined) ? '' : d;
    try {
        const v = localStorage.getItem(AI_LS[k]);
        return (v === null || v === undefined) ? def : v;
    } catch (err) { return def; }
}
function aiSet(k, v) {
    try { localStorage.setItem(AI_LS[k], v); return true; } catch (err) { return false; }
}
function aiVal(id) { const el = document.getElementById(id); return el ? String(el.value || '').trim() : ''; }
function aiSetVal(id, v) { const el = document.getElementById(id); if (el) el.value = v; }
function getAiEngine() { const eng = aiGet('engine', 'auto'); return AI_ENGINES[eng] ? eng : 'auto'; }
const aiHasGemini = () => !!cleanAiKey(aiGet('key'));
const aiHasOai = () => !!cleanAiKey(aiGet('oaiKey'));
function cleanAiModel(v) { return String(v || '').trim().replace(/^models\//, '').replace(/[^A-Za-z0-9._\-]/g, ''); }
function cleanAiKey(v) { return String(v || '').replace(/\s+/g, ''); }

// ---------------------------------------------------------------------------
// أخطاء مفهومة بالعربية
// ---------------------------------------------------------------------------
async function aiHttpError(res) {
    let msg = '';
    try { const j = await res.json(); msg = (j && j.error && j.error.message) || ''; } catch (err) { /* لا يوجد جسم */ }
    const e = new Error(msg || ('HTTP ' + res.status));
    e.status = res.status;
    return e;
}

function friendlyAiError(err) {
    const raw = String((err && err.message) || err || '');
    const low = raw.toLowerCase();
    const st = err && err.status;
    if (err && (err.name === 'AbortError' || err.name === 'TimeoutError')) return 'لم يصل رد من جوجل خلال 90 ثانية (الإنترنت يعمل لكن النموذج بطيء أو محجوب). جرّب نموذجاً أسرع مثل gemini-2.5-flash-lite من «جلب القائمة».';
    if (/dynamically imported module|importing a module script failed|error loading dynamically/.test(low)) return 'تعذر تحميل مكتبة Firebase AI Logic. تحقق من الإنترنت ومن رقم النسخة FIREBASE_MODULAR_VERSION في data.js.';
    if (st === 429 || /quota|rate.?limit|resource.?exhausted|\b429\b/.test(low)) return 'انتهت الحصة المجانية الحالية أو الطلبات كثيرة. انتظر قليلاً أو جرّب نموذجاً آخر (مثل Flash-Lite).';
    if (isBusyAiError(err)) return 'نماذج جوجل مزدحمة الآن (جرّبنا عدة محاولات ونماذج بديلة). أعد المحاولة بعد دقائق.';
    if (/api key not valid|api_key_invalid|api key expired/.test(low) || (st === 400 && /api key/.test(low))) return 'مفتاح Gemini API غير صحيح أو منتهي.';
    if (/app.?check/.test(low)) return 'رفض Firebase الطلب بسبب App Check. أضف APP_CHECK_SITE_KEY في data.js وتأكد من تسجيل التطبيق في App Check.';
    if (st === 404 || /not found|not_found|is not supported for/.test(low)) return 'اسم النموذج غير صحيح أو غير متاح لحسابك. اختره من قائمة «جلب القائمة».';
    if (st === 403 || /permission|forbidden|\b403\b/.test(low)) return 'الوصول مرفوض (403). في Firebase تحقق من تفعيل AI Logic وApp Check، وفي Gemini تحقق من قيود المفتاح.';
    if (st === 413 || /too large|\b413\b/.test(low)) return 'الصورة كبيرة جداً على الطلب.';
    if (!navigator.onLine || /failed to fetch|networkerror|load failed|network error/.test(low)) return 'تعذر الاتصال بالإنترنت أو بخدمة جوجل.';
    return raw.slice(0, 180) || 'خطأ غير معروف';
}

function withTimeout(promise, ms) {
    let timer;
    const timeout = new Promise((_, reject) => {
        timer = setTimeout(() => { const e = new Error('timeout'); e.name = 'TimeoutError'; reject(e); }, ms);
    });
    return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

// ---------------------------------------------------------------------------
// تجهيز الصورة: ملوّنة ومصغّرة (عكس الصورة المخصصة للقارئ العادي)
// ---------------------------------------------------------------------------
function prepareImageForAi(file, maxSide, quality) {
    const MAX = maxSide || 1600;
    const Q = quality || 0.85;
    return new Promise((resolve, reject) => {
        const url = URL.createObjectURL(file);
        const img = new Image();
        img.onload = () => {
            const scale = Math.min(1, MAX / Math.max(img.width, img.height));
            const c = document.createElement('canvas');
            c.width = Math.round(img.width * scale);
            c.height = Math.round(img.height * scale);
            const ctx = c.getContext('2d');
            ctx.fillStyle = '#ffffff';
            ctx.fillRect(0, 0, c.width, c.height);
            ctx.drawImage(img, 0, 0, c.width, c.height);
            URL.revokeObjectURL(url);
            resolve({ mimeType: 'image/jpeg', data: c.toDataURL('image/jpeg', Q).split(',')[1] });
        };
        img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('تعذر فتح الصورة.')); };
        img.src = url;
    });
}

function makeAiTestImage() {
    const c = document.createElement('canvas');
    c.width = 320; c.height = 120;
    const x = c.getContext('2d');
    x.fillStyle = '#ffffff'; x.fillRect(0, 0, 320, 120);
    x.fillStyle = '#000000'; x.font = 'bold 64px Arial, sans-serif';
    x.textAlign = 'center'; x.textBaseline = 'middle';
    x.fillText('DIWAN', 160, 62);
    return { mimeType: 'image/jpeg', data: c.toDataURL('image/jpeg', 0.9).split(',')[1] };
}

// ---------------------------------------------------------------------------
// الطلب (Prompt)
// ---------------------------------------------------------------------------
function buildAiPrompt(typedName) {
    const cats = subCategories.join(' | ');
    const brands = [...new Set(products.map(p => (p.brand || '').trim()).filter(b => b && b !== 'GENERIC'))].slice(0, 120).join(', ');
    const intro = typedName
        ? `You are assisting a pharmacist in Iraq who is adding one product to a pharmacy / dermatology catalogue.
There is NO photo. The pharmacist typed only this product name (it may include a strength or form): "${String(typedName).replace(/["\\]/g, ' ').slice(0, 120)}".
Identify the product from your general pharmaceutical knowledge and fill the data. Because nothing is read from a package:
- strength: copy it ONLY if the pharmacist typed it; otherwise return "" (many products exist in several strengths).
- pack_size and expiry: always "".
- brand_company, dosage_form and active ingredients: fill them only if you are confident this is a real, known product; otherwise "".
- If you do not recognise the name, return empty strings, an empty array and confidence "low". Never invent a product.
`
        : `You are assisting a pharmacist in Iraq who is adding one product to a pharmacy / dermatology catalogue.
Look at the photo of the product package (box, tube, bottle, blister or vial) and extract the data.
`;
    return `${intro}
STRICT RULES
- "printed" fields must contain ONLY what is actually readable on the package. If you cannot read it clearly, return an empty string. Never guess a strength, a number or a date.
- Strength digits are safety-critical (5 mg vs 50 mg): copy them exactly as printed, with the unit.
- "suggested" fields come from your general pharmaceutical knowledge of this product. If you are not confident, return an empty string (or an empty array).
- Never invent prices, quantities or batch numbers.
- Expiry: return YYYY-MM only if an expiry date (EXP / Exp / use before) is clearly printed, otherwise "". Ignore manufacturing dates (MFG).

Return ONE JSON object with exactly these keys:
{
  "printed": { "brand_company": "", "trade_name": "", "strength": "", "dosage_form": "", "pack_size": "", "expiry": "", "active_ingredient": "" },
  "suggested": { "active_ingredient": "", "details_ar": "", "keywords": [], "category": "", "tab": "" },
  "confidence": "high | medium | low",
  "notes": ""
}

Field definitions:
- brand_company: the manufacturer / company name printed on the pack (e.g. ISISPHARMA). If it matches one of these existing companies, use that exact spelling: ${brands || '(none yet)'}.
- trade_name: the product brand name only, without strength (e.g. "Differin").
- strength: e.g. "0.1%", "500 mg", "500 mg/65 mg".
- dosage_form: one English word or phrase: Tablets, Capsules, Cream, Gel, Ointment, Syrup, Drops, Solution, Lotion, Shampoo, Serum, Spray, Foam, Wash, Injection ...
- pack_size: e.g. "30 g", "60 ml", "24 Tablets".
- printed.active_ingredient: active ingredient(s) in English ONLY if printed on the pack (use " + " between several).
- suggested.active_ingredient: active ingredient(s) in English if you know them (use " + " between several).
- suggested.details_ar: one or two sentences in Arabic: what the product is and its main use. No dosing advice.
- suggested.keywords: up to 8 short search words in Arabic and English (e.g. "حب الشباب", "acne").
- suggested.category: exactly one value from this list, or "": ${cats}
- suggested.tab: "rx" for prescription / medicinal products, "cosmetic" for cosmetics and skin-care, or "".
- confidence: how sure you are about the printed fields.
- notes: a short note about anything unreadable or uncertain.`;
}

// المخطط الإلزامي لـ Firebase AI Logic (Schema من مكتبة Firebase)
function buildAiSchema(S) {
    const str = () => S.string();
    return S.object({
        properties: {
            printed: S.object({
                properties: {
                    brand_company: str(), trade_name: str(), strength: str(), dosage_form: str(),
                    pack_size: str(), expiry: str(), active_ingredient: str()
                }
            }),
            suggested: S.object({
                properties: {
                    active_ingredient: str(), details_ar: str(), keywords: S.array({ items: str() }),
                    category: str(), tab: str()
                }
            }),
            confidence: str(),
            notes: str()
        },
        optionalProperties: ['notes']
    });
}

// ---------------------------------------------------------------------------
// المحرك 1: Gemini API مباشرة (مفتاح من Google AI Studio)
// ---------------------------------------------------------------------------
function extractGeminiText(data) {
    if (data && data.promptFeedback && data.promptFeedback.blockReason) {
        throw new Error('حُجب الطلب من النموذج (' + data.promptFeedback.blockReason + ').');
    }
    const cand = data && data.candidates && data.candidates[0];
    const parts = cand && cand.content && cand.content.parts;
    if (!parts || !parts.length) {
        const why = (cand && cand.finishReason) ? ' (' + cand.finishReason + ')' : '';
        throw new Error('لم يُرجع النموذج نتيجة' + why + '. جرّب صورة أوضح.');
    }
    return parts.filter(p => typeof p.text === 'string' && !p.thought).map(p => p.text).join('');
}

// عند ازدحام النموذج (503) نعيد المحاولة ثم ننتقل لنماذج بديلة أخف
const AI_KNOWN_MODELS = ['gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite', 'gemini-3.1-flash-lite'];   // المتاحة في الطبقة المجانية
const AI_FALLBACK_MODELS = ['gemini-3.5-flash-lite', 'gemini-3.1-flash-lite', 'gemini-3.6-flash'];
const aiWebOn = () => false;   // بحث جوجل يحتاج فوترة: معطّل نهائياً
function isBusyAiError(e) {
    return !!e && (e.status === 503 || /high demand|overloaded|unavailable/i.test(String(e.message || '')));
}
const aiSleep = ms => new Promise(r => setTimeout(r, ms));

async function callGeminiRest(opts) {
    if (opts.search) {   // بحث جوجل على الإنترنت: يحتاج حساباً مفعّل الفوترة، وإلا نرجع بدونه
        try { return await callGeminiChain(opts); }
        catch (e) {
            if (e && (e.code === 'NO_KEY' || e.name === 'AbortError' || e.name === 'TimeoutError' || e instanceof TypeError)) throw e;
            setScanStatusText('ℹ️ البحث على الإنترنت غير متاح لحسابك (يحتاج فوترة) — استُعملت معرفة النموذج');
            return callGeminiChain(Object.assign({}, opts, { search: false }));
        }
    }
    return callGeminiChain(opts);
}
async function callGeminiChain(opts) {
    let first = cleanAiModel(aiGet('gModel', AI_DEFAULT_MODEL)) || AI_DEFAULT_MODEL;
    if (!GEMINI_FREE_RE.test(first)) first = AI_DEFAULT_MODEL;   // لا نرسل إلا لنماذج Flash المجانية
    const models = [first].concat(AI_FALLBACK_MODELS.filter(m => m !== first));
    let lastErr = null;
    for (let i = 0; i < models.length; i++) {
        for (let attempt = 0; attempt < 2; attempt++) {
            try {
                const out = await callGeminiRestOnce(opts, models[i]);
                if (i > 0) setScanStatusText('ℹ️ تم استعمال النموذج البديل ' + models[i]);
                return out;
            } catch (e) {
                lastErr = e;
                if (e && e.code === 'NO_KEY') throw e;
                if (isBusyAiError(e)) { if (attempt === 0) await aiSleep(2500); continue; }
                if (e && (e.status === 404 || e.status === 429 || e.status === 403) && i < models.length - 1 && !opts.search) break;   // النموذج غير متاح/استنفد حصته: ننتقل للتالي
                throw e;
            }
        }
    }
    throw lastErr;
}

async function callGeminiRestOnce(opts, modelName) {
    const key = cleanAiKey(aiGet('key'));
    if (!key) { const e = new Error('NO_KEY'); e.code = 'NO_KEY'; throw e; }
    const model = modelName;
    const parts = [{ text: opts.prompt }];
    if (opts.img) parts.push({ inlineData: { mimeType: opts.img.mimeType, data: opts.img.data } });
    const body = { contents: [{ role: 'user', parts }] };
    if (opts.search) body.tools = [{ google_search: {} }];
    if (opts.json && !opts.search) body.generationConfig = { responseMimeType: 'application/json', temperature: 0.1 };
    else if (opts.json) body.generationConfig = { temperature: 0.1 };

    const url = 'https://generativelanguage.googleapis.com/v1beta/models/' + encodeURIComponent(model) + ':generateContent';
    const send = async (payload) => {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), AI_TIMEOUT_MS);
        try {
            return await fetch(url, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },   // المفتاح في الترويسة وليس في الرابط
                body: JSON.stringify(payload),
                signal: controller.signal
            });
        } finally {
            clearTimeout(timer);
        }
    };
    // نماذج Gemini الحديثة "تفكر" قبل الرد فتبطؤ؛ نطلب أقل تفكير ممكن، وإن رفضه النموذج نعيد بدونه
    const fast = JSON.parse(JSON.stringify(body));
    fast.generationConfig = Object.assign({}, fast.generationConfig, { thinkingConfig: { thinkingBudget: 0 } });
    let res = await send(fast);
    if (res.status === 400) {   // أي رفض 400: نعيد بدون إعداد «التفكير» (بعض النماذج ترفضه برسالة عامة)، ثم بدون بحث جوجل
        const err = await aiHttpError(res);
        res = await send(body);
        if (res.status === 400 && body.tools) { const plain = JSON.parse(JSON.stringify(body)); delete plain.tools; if (plain.generationConfig && !opts.json) delete plain.generationConfig; res = await send(plain); }
        if (res.status === 400) throw err;
    }
    if (!res.ok) throw await aiHttpError(res);
    return extractGeminiText(await res.json());
}

// ---------------------------------------------------------------------------
// Groq / OpenRouter (المجانيان فقط) — نص فقط، مناسب للبحث بالاسم واقتراح المادة الفعالة
async function callOpenAiCompat(opts) {
    const key = cleanAiKey(aiGet('oaiKey'));
    if (!key) { const e = new Error('NO_KEY'); e.code = 'NO_KEY'; throw e; }
    const base = oaiBase();
    let model = String(aiGet('oaiModel') || '').trim();
    if (!model && oaiProv() === 'groq') model = GROQ_DEFAULT_MODEL;
    if (!model) throw new Error('اختر النموذج: اضغط «جلب القائمة» في إعدادات الذكاء الصناعي.');
    if (oaiProv() === 'openrouter' && !/:free$/.test(model)) throw new Error('OpenRouter: مسموح فقط بالنماذج المجانية التي تنتهي بـ :free حتى لا يُستهلك رصيد مدفوع.');
    if (opts.img) { const e = new Error('هذا المحرك يقرأ النص فقط. لقراءة الصور استعمل Gemini.'); e.code = 'NO_IMG'; throw e; }
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), AI_TIMEOUT_MS);
    let res;
    try {
        res = await fetch(base + '/chat/completions', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + key },
            body: JSON.stringify({ model, temperature: 0.1, messages: [{ role: 'system', content: opts.json ? 'You are a careful pharmaceutical data assistant. Reply with a single valid JSON object only, no markdown.' : 'Reply briefly.' }, { role: 'user', content: opts.prompt }] }),
            signal: controller.signal
        });
    } finally { clearTimeout(timer); }
    if (!res.ok) throw await aiHttpError(res);
    const data = await res.json();
    const txt = data && data.choices && data.choices[0] && data.choices[0].message && data.choices[0].message.content;
    if (!txt) throw new Error('لم يُرجع النموذج نتيجة. جرّب نموذجاً آخر.');
    return String(txt).replace(/<think>[\s\S]*?<\/think>/g, '').trim();
}
async function loadOaiModels() {
    saveAiSettings(true);
    const key = cleanAiKey(aiGet('oaiKey'));
    if (!key) { setAiTestMsg('أدخل المفتاح أولاً.', true); return; }
    setAiTestMsg('⏳ جاري جلب النماذج...');
    try {
        const res = await fetch(oaiBase() + '/models', { headers: { 'Authorization': 'Bearer ' + key } });
        if (!res.ok) throw await aiHttpError(res);
        const data = await res.json();
        let ids = (data.data || []).map(m => String(m.id || '')).filter(Boolean);
        if (oaiProv() === 'openrouter') ids = ids.filter(n => /:free$/.test(n));
        ids = ids.filter(n => !/(whisper|tts|guard|embed|orpheus|playai|image|audio|moderation|safeguard)/i.test(n));
        ids.sort((a, b) => (/gpt-oss|llama-3\.3|qwen|deepseek|gemma|llama/i.test(b) ? 1 : 0) - (/gpt-oss|llama-3\.3|qwen|deepseek|gemma|llama/i.test(a) ? 1 : 0) || a.localeCompare(b));
        const pick = document.getElementById('aiOaiPick');
        if (pick) { pick.innerHTML = '<option value="">— اختر نموذجاً (' + ids.length + ') —</option>' + ids.map(n => `<option value="${escapeHtml(n)}">${escapeHtml(n)}</option>`).join(''); pick.style.display = ids.length ? 'block' : 'none'; }
        if (ids.length && !aiVal('aiOaiModel')) aiSetVal('aiOaiModel', ids[0]);
        setAiTestMsg('✅ تم جلب ' + ids.length + ' نموذجاً. اختر من القائمة ثم احفظ واضغط «اختبار».');
    } catch (err) { setAiTestMsg('❌ ' + friendlyAiError(err), true); }
}
function onOaiProviderChange() { /* مزوّدان مجانيان فقط */ }

// الترتيب الذكي: الصور → Gemini المجاني فقط؛ النص → Gemini ثم Groq (أو المحرك المختار صراحةً)، ويجرّب التالي عند الفشل
function aiEngineOrder(engine, opts) {
    if (opts && opts.img) return aiHasGemini() ? ['gemini'] : [];
    if (engine === 'gemini') return ['gemini'];
    if (engine === 'openai') return ['openai'];
    const o = []; if (aiHasGemini()) o.push('gemini'); if (aiHasOai()) o.push('openai'); return o;   // Gemini أدق في معرفة الأدوية؛ Groq احتياطي
}
async function callAiEngine(engine, opts) {
    const order = aiEngineOrder(engine, opts);
    if (!order.length) { const e = new Error('NO_KEY'); e.code = 'NO_KEY'; throw e; }
    let last = null;
    for (let i = 0; i < order.length; i++) {
        try { return await (order[i] === 'openai' ? callOpenAiCompat(opts) : callGeminiRest(opts)); }
        catch (e) { last = e; if (i < order.length - 1) setScanStatusText('ℹ️ تعذّر المحرك الأول — تجربة محرك مجاني آخر...'); }
    }
    throw last;
}

// ---------------------------------------------------------------------------
// تحليل النتيجة وتنظيفها
// ---------------------------------------------------------------------------
function parseAiJson(text) {
    let t = String(text || '').trim();
    t = t.replace(/^```(?:json)?/i, '').replace(/```\s*$/, '').trim();
    try { return JSON.parse(t); } catch (err1) { /* نجرّب استخراج الكائن */ }
    const s = t.indexOf('{');
    const f = t.lastIndexOf('}');
    if (s >= 0 && f > s) {
        try { return JSON.parse(t.slice(s, f + 1)); } catch (err2) { /* تابع */ }
    }
    throw new Error('لم يُرجع النموذج نتيجة مفهومة. جرّب مرة أخرى.');
}

function aiClean(v, max) {
    if (typeof v !== 'string' && typeof v !== 'number') return '';
    return String(v).replace(/[\u0000-\u001f]+/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max || 200);
}

function normalizeAiExpiry(v) {
    const s = aiClean(v, 30);
    if (!s) return '';
    let y, mo;
    let m = s.match(/^(\d{4})\s*[-\/.]\s*(\d{1,2})/);
    if (m) { y = parseInt(m[1], 10); mo = parseInt(m[2], 10); }
    else {
        m = s.match(/(\d{1,2})\s*[\/\-. ]\s*(\d{4}|\d{2})\b/);
        if (m) { mo = parseInt(m[1], 10); y = parseInt(m[2], 10); if (y < 100) y += 2000; }
    }
    if (!y || !mo || mo < 1 || mo > 12 || y < 2020 || y > 2050) return '';
    return y + '-' + String(mo).padStart(2, '0');
}

function canonicalBrand(b) {
    const name = aiClean(b, 60);
    if (!name) return '';
    const key = name.toLowerCase();
    const hit = products.map(p => (p.brand || '').trim()).find(x => x && x.toLowerCase() === key);
    return hit || name;
}

function canonicalCategory(c) {
    const name = aiClean(c, 80);
    if (!name) return '';
    const key = name.toLowerCase();
    return subCategories.find(x => x === name) || subCategories.find(x => String(x).trim().toLowerCase() === key) || '';
}

function normalizeAiResult(raw) {
    const r = (raw && typeof raw === 'object') ? raw : {};
    const p = (r.printed && typeof r.printed === 'object') ? r.printed : r;      // يتسامح إن أرجع النموذج بنية مسطحة
    const s = (r.suggested && typeof r.suggested === 'object') ? r.suggested : r;

    const tradeName = aiClean(p.trade_name, 80);
    const strength = aiClean(p.strength, 60);
    let form = aiClean(p.dosage_form, 40);
    if (form) form = form.charAt(0).toUpperCase() + form.slice(1);
    const pack = aiClean(p.pack_size, 40);

    // العبوة / الشكل بنفس صيغة بقية الأصناف (مثل: "30 g | Gel" أو "24 Tablets")
    let meta = '';
    if (pack && form && pack.toLowerCase().includes(form.toLowerCase())) meta = pack;
    else meta = [pack, form].filter(Boolean).join(' | ');
    meta = fixMetaOrder(meta);

    const activePrinted = aiClean(p.active_ingredient, 120);
    const activeSuggested = aiClean(s.active_ingredient, 120);

    const keywords = [];
    (Array.isArray(s.keywords) ? s.keywords : []).forEach(k => {
        const w = aiClean(k, 30);
        if (w && !keywords.includes(w) && keywords.length < 8) keywords.push(w);
    });

    const tab = aiClean(s.tab, 20).toLowerCase();
    const conf = aiClean(r.confidence, 12).toLowerCase();

    return {
        brand: canonicalBrand(p.brand_company),
        tradeName,
        strength,
        form,
        pack,
        meta,
        expiry: normalizeAiExpiry(p.expiry),
        active: activePrinted || activeSuggested,
        activeFromPack: !!activePrinted,
        detailsAr: aiClean(s.details_ar, 400),
        keywords,
        category: canonicalCategory(s.category),
        tab: (tab === 'rx' || tab === 'cosmetic') ? tab : '',
        confidence: ['high', 'medium', 'low'].includes(conf) ? conf : '',
        notes: aiClean(r.notes, 200)
    };
}

// ---------------------------------------------------------------------------
// صفوف النتيجة + التعبئة (الحقول الفارغة فقط افتراضياً)
// ---------------------------------------------------------------------------
function buildAiRows(res) {
    const fullName = [res.tradeName, res.strength].filter(Boolean).join(' ');
    return [
        { key: 'name', label: 'الاسم التجاري والتركيز', value: fullName, raw: fullName, field: 'fName', src: 'printed', ltr: true },
        { key: 'brand', label: 'الشركة', value: res.brand, raw: res.brand, field: 'fBrand', src: 'printed', ltr: true },
        { key: 'meta', label: 'العبوة / الشكل الدوائي', value: res.meta, raw: res.meta, field: 'fMeta', src: 'printed', ltr: true },
        { key: 'expiry', label: 'تاريخ النفاذ', value: res.expiry, raw: res.expiry, field: 'expiry', src: 'printed', ltr: true },
        { key: 'active', label: 'المادة الفعالة', value: res.active, raw: res.active, field: 'fActive', src: res.activeFromPack ? 'printed' : 'suggested', ltr: true },
        { key: 'details', label: 'الوصف والاستخدام', value: res.detailsAr, raw: res.detailsAr, field: 'fDetails', src: 'suggested', ltr: false },
        { key: 'keywords', label: 'كلمات البحث', value: res.keywords.join('، '), raw: res.keywords.join('، '), field: 'fKeywords', src: 'suggested', ltr: false },
        { key: 'category', label: 'التصنيف الفرعي', value: res.category, raw: res.category, field: 'fCategory', src: 'suggested', newOnly: true, ltr: false }
    ];
}

function isAiRowTargetEmpty(row, isEdit) {
    if (!row.value) return false;
    if (row.key === 'expiry') return !getExpiryDatesFromForm().includes(row.value);   // إضافة وليست استبدالاً
    if (row.newOnly) return !isEdit;                                                    // التصنيف والتبويب: للصنف الجديد فقط
    const el = document.getElementById(row.field);
    return !el || !String(el.value || '').trim();
}

function applyAiRows(rows, selectedKeys) {
    selectedKeys.forEach(k => {
        const r = rows.find(x => x.key === k);
        if (!r || !r.value) return;
        if (r.key === 'expiry') {
            fbtAddDate(r.value);
            return;
        }
        aiSetVal(r.field, r.raw);
    });
    refreshExtraChips();
}

function normAiName(s) { return String(s || '').toLowerCase().replace(/[^a-z0-9؀-ۿ]+/g, ''); }

function findSimilarProducts(res) {
    const t = normAiName(res.tradeName);
    const st = normAiName(res.strength);
    if (t.length < 3) return [];
    const editId = parseInt(aiVal('editId'), 10);
    return products.filter(p => {
        if (!isNaN(editId) && p.id === editId) return false;
        const hay = normAiName((p.name || '') + ' ' + (p.meta || ''));
        return hay.includes(t) && (!st || hay.includes(st));
    });
}

function setScanStatusText(t) {
    const el = document.getElementById('scanStatus');
    if (el) el.innerText = t;
}

async function showAiScanResult(res, mode) {
    const byName = mode === 'name';
    const isEdit = !!aiVal('editId');
    const rows = buildAiRows(res);

    if (!rows.some(r => r.value)) {
        await Swal.fire({
            icon: 'warning',
            title: byName ? 'لم يتعرف الذكاء الصناعي على هذا الاسم' : 'لم يتعرف الذكاء الصناعي على العبوة',
            html: '<div style="font-size:0.9rem; line-height:1.7;">' + (byName ? 'جرّب كتابة الاسم التجاري بالإنجليزية كما هو مطبوع على العبوة.' : 'جرّب صورة أقرب بإضاءة جيدة تُظهر الاسم بوضوح.') + '</div>',
            confirmButtonColor: '#0f1c38',
            confirmButtonText: 'حسناً'
        });
        return;
    }

    rows.forEach(r => { r.empty = isAiRowTargetEmpty(r, isEdit); r.checked = !!r.value && r.empty; });

    const dups = findSimilarProducts(res);
    const conf = { high: ['عالية', '#15803d', '#dcfce7'], medium: ['متوسطة', '#b45309', '#fef3c7'], low: ['منخفضة', '#b91c1c', '#fee2e2'] }[res.confidence];

    const rowHtml = r => r.value ? `
        <label style="display:flex; align-items:flex-start; gap:10px; padding:8px 0; border-bottom:1px solid var(--border); cursor:pointer;">
            <input type="checkbox" class="chk-real" id="aiRow_${r.key}" ${r.checked ? 'checked' : ''} style="margin-top:4px; width:18px; height:18px; flex-shrink:0;">
            <span style="flex:1; min-width:0;">
                <b style="display:block; font-size:0.8rem; color:var(--text-sub);">${r.label}${r.empty ? '' : ' <small style="color:#b45309; font-weight:700;">(الحقل معبأ — علّم لاستبداله)</small>'}</b>
                <span dir="${r.ltr ? 'ltr' : 'rtl'}" style="display:block; color:var(--text-main); word-break:break-word; text-align:${r.ltr ? 'left' : 'right'};">${escapeHtml(r.value)}</span>
            </span>
        </label>` : `<div style="padding:7px 0; border-bottom:1px solid var(--border); color:var(--text-sub); font-size:0.82rem;">${r.label}: لم يُقرأ</div>`;

    const section = (title, color, src) => `
        <div style="margin-top:12px;">
            <div style="font-weight:800; font-size:0.82rem; color:${color}; margin-bottom:2px;">${title}</div>
            ${rows.filter(r => r.src === src).map(rowHtml).join('')}
        </div>`;

    const html = `
        <div style="text-align:right; font-size:0.9rem;">
            ${conf ? `<div style="display:inline-block; padding:2px 10px; border-radius:8px; background:${conf[2]}; color:${conf[1]}; font-weight:800; font-size:0.78rem;">${byName ? 'ثقة النموذج بالتعرف' : 'دقة القراءة'}: ${conf[0]}</div>` : ''}
            ${dups.length ? `<div style="margin-top:10px; padding:8px 10px; border-radius:10px; background:#fef3c7; color:#92400e; font-size:0.82rem; line-height:1.7;">⚠️ قد يكون هذا الصنف موجوداً لديك: <b dir="ltr">${dups.slice(0, 3).map(d => escapeHtml(d.name)).join(' ، ')}</b></div>` : ''}
            ${byName ? '<div style="margin-top:10px; padding:8px 10px; border-radius:10px; background:#fee2e2; color:#991b1b; font-size:0.82rem; line-height:1.7;">⚠️ هذه المعلومات من معرفة النموذج وليست من العبوة. تحقق من الشركة والتركيز والشكل من المنتج نفسه قبل الحفظ.</div>' : ''}
            ${section(byName ? '🏷️ التعرف على الاسم' : '📖 مقروء من العبوة', '#0f1c38', 'printed')}
            ${section('💡 مقترح من الذكاء الصناعي — راجعه جيداً', '#b45309', 'suggested')}
            ${res.notes ? `<p style="margin-top:10px; color:var(--text-sub); font-size:0.78rem;">ملاحظة النموذج: ${escapeHtml(res.notes)}</p>` : ''}
            <p style="margin-top:12px; color:#b91c1c; font-weight:700; font-size:0.82rem;">راجع التركيز بدقة قبل الحفظ (مثل 5 mg أو 50 mg). لن يُحفظ شيء قبل أن تضغط «حفظ».</p>
        </div>`;

    const choice = await Swal.fire({
        title: byName ? 'نتيجة البحث بالاسم' : 'نتيجة المسح بالذكاء الصناعي',
        html,
        showCancelButton: true,
        confirmButtonText: 'تعبئة المحدد',
        cancelButtonText: 'إلغاء',
        confirmButtonColor: '#0f1c38',
        preConfirm: () => rows.filter(r => {
            const cb = document.getElementById('aiRow_' + r.key);
            return cb && cb.checked;
        }).map(r => r.key)
    });

    if (choice.isConfirmed) {
        const keys = Array.isArray(choice.value) ? choice.value : [];
        applyAiRows(rows, keys);
        setScanStatusText(keys.length ? '✅ تمت التعبئة — راجع الحقول قبل الحفظ' : '');
    }
}

// ---------------------------------------------------------------------------
// زر المسح: يوزّع حسب المحرك المختار
// ---------------------------------------------------------------------------
async function scanProductImage(event) {
    const input = event.target;
    const file = input.files && input.files[0];
    if (!file) return;
    const engine = getAiEngine();

    try {
        if (engine === 'local') { await scanWithOcr(event); return; }
        if (!aiHasGemini()) { setScanStatusText('ℹ️ قراءة الصور بالذكاء تحتاج مفتاح Gemini المجاني — قراءة عادية'); await scanWithOcr(event); return; }
        if (!navigator.onLine) {
            setScanStatusText('📴 بدون إنترنت — قراءة عادية');
            await scanWithOcr(event);
            return;
        }

        let res;
        const h = Prog.start('قراءة العبوة بالذكاء الصناعي', { text: 'تجهيز الصورة...' });
        try {
            setScanStatusText('⏳ جاري تجهيز الصورة...');
            const img = await prepareImageForAi(file);
            setScanStatusText('🤖 Gemini المجاني يقرأ العبوة...'); h.set(null, 'Gemini المجاني يقرأ العبوة (قد تأخذ حتى دقيقة)...');
            const text = await callAiEngine('gemini', { prompt: buildAiPrompt(), img, json: true });
            res = normalizeAiResult(parseAiJson(text));
            h.ok('تمت القراءة');
        } catch (err) {
            setScanStatusText(''); h.fail('تعذرت القراءة', err && err.message);
            await handleAiScanError(err, file);
            return;
        }
        setScanStatusText('');
        await showAiScanResult(res);
    } finally {
        input.value = '';   // للسماح باختيار نفس الصورة مرة أخرى
    }
}

async function handleAiScanError(err, file) {
    if (err && err.code === 'NO_KEY') {
        const r = await Swal.fire({
            icon: 'info',
            title: 'مفتاح Gemini API غير مُدخل',
            html: '<div style="font-size:0.9rem; line-height:1.8;">أدخل المفتاح من ⚙️ الإعدادات ← قسم «الذكاء الصناعي»، أو اقرأ العبوة الآن بالقراءة العادية.</div>',
            showCancelButton: true,
            showDenyButton: true,
            confirmButtonText: '⚙️ فتح الإعدادات',
            denyButtonText: 'قراءة عادية الآن',
            cancelButtonText: 'إغلاق',
            confirmButtonColor: '#0f1c38'
        });
        if (r.isConfirmed) openAiSettingsOverForm();
        else if (r.isDenied) await scanWithOcr({ target: { files: [file], value: '' } });
        return;
    }
    const raw = aiClean((err && err.message) || err, 300);
    const r = await Swal.fire({
        icon: 'error',
        title: 'تعذر القراءة بالذكاء الصناعي',
        html: `<div style="font-size:0.9rem; line-height:1.8;">${escapeHtml(friendlyAiError(err))}</div>
               <details style="margin-top:8px; font-size:0.75rem; color:var(--text-sub); text-align:left;" dir="ltr"><summary>technical details</summary><pre style="white-space:pre-wrap;">${escapeHtml(raw)}</pre></details>`,
        showCancelButton: true,
        confirmButtonText: 'جرّب القراءة العادية',
        cancelButtonText: 'إغلاق',
        confirmButtonColor: '#0f1c38'
    });
    if (r.isConfirmed) await scanWithOcr({ target: { files: [file], value: '' } });
}

// ---------------------------------------------------------------------------
// الإعدادات (⚙️ → 6. الذكاء الصناعي) — تُحفظ على هذا الجهاز فقط
// ---------------------------------------------------------------------------
function setAiEngine(v) {
    const eng = AI_ENGINES[v] ? v : 'auto';
    aiSet('engine', eng);
    aiSetVal('scanEngineSelect', eng);
    aiSetVal('aiEngineSelect', eng);
    updateAiSettingsVisibility();
    refreshScanEngineLabel();
}

function updateAiSettingsVisibility() {
    const eng = getAiEngine();
    const g = document.getElementById('aiGeminiBox');
    if (g) g.style.display = (eng === 'gemini' || eng === 'auto') ? '' : 'none';
    const o = document.getElementById('aiOpenAiBox'); if (o) o.style.display = (eng === 'openai' || eng === 'auto') ? '' : 'none';
}

function refreshScanEngineLabel() {
    const eng = getAiEngine();
    aiSetVal('scanEngineSelect', eng);
    const hint = document.getElementById('scanHint');
    if (hint) {
        hint.innerText = eng === 'local'
            ? 'قراءة عادية على جهازك بدون ذكاء. راجع القيم قبل الحفظ.'
            : 'الصورة تُرسل إلى جوجل ويُملأ الفارغ فقط. راجع قبل الحفظ.';
    }
}

function loadAiSettingsToForm() {
    aiSetVal('aiEngineSelect', getAiEngine());
    aiSetVal('aiGeminiKey', aiGet('key'));
    aiSetVal('aiGeminiModel', aiGet('gModel', AI_DEFAULT_MODEL));
    aiSetVal('aiOaiProv', aiGet('oaiProv', 'groq')); aiSetVal('aiOaiKey', aiGet('oaiKey')); aiSetVal('aiOaiModel', aiGet('oaiModel')); aiSetVal('aiOaiProv', oaiProv());
    const keyEl = document.getElementById('aiGeminiKey');
    if (keyEl) keyEl.type = 'password';
    setAiTestMsg('');
    updateAiSettingsVisibility();
}

function setAiTestMsg(msg, isErr) {
    const el = document.getElementById('aiTestResult');
    if (!el) return;
    el.innerText = msg || '';
    el.style.color = isErr ? '#b91c1c' : '#334155';
}

function saveAiSettings(silent) {
    const key = cleanAiKey(aiVal('aiGeminiKey'));
    let gModel = cleanAiModel(aiVal('aiGeminiModel')) || AI_DEFAULT_MODEL;
    if (!GEMINI_FREE_RE.test(gModel)) gModel = AI_DEFAULT_MODEL;
    const ok = aiSet('key', key) && aiSet('gModel', gModel)
        && aiSet('oaiProv', aiVal('aiOaiProv') || aiGet('oaiProv', 'groq')) && aiSet('oaiKey', cleanAiKey(aiVal('aiOaiKey'))) && aiSet('oaiModel', String(aiVal('aiOaiModel')).replace(/\s+/g, ''));
    aiSetVal('aiGeminiKey', key);
    aiSetVal('aiGeminiModel', gModel);
    if (!ok) {
        Swal.fire({ icon: 'error', title: 'تعذر الحفظ على هذا الجهاز', text: 'المتصفح يمنع التخزين (ربما وضع التصفح الخاص).', confirmButtonColor: '#0f1c38' });
        return false;
    }
    if (!silent) Swal.fire({ icon: 'success', title: 'تم حفظ إعدادات الذكاء الصناعي على هذا الجهاز', toast: true, position: 'bottom', showConfirmButton: false, timer: 2000 });
    return true;
}

function toggleAiKeyVisible() {
    const el = document.getElementById('aiGeminiKey');
    if (el) el.type = el.type === 'password' ? 'text' : 'password';
}

async function loadGeminiModels() {
    const key = cleanAiKey(aiVal('aiGeminiKey'));
    if (!key) { setAiTestMsg('أدخل مفتاح Gemini API أولاً.', true); return; }
    setAiTestMsg('⏳ جاري جلب النماذج...');
    try {
        const res = await fetch('https://generativelanguage.googleapis.com/v1beta/models?pageSize=200', { headers: { 'x-goog-api-key': key } });
        if (!res.ok) throw await aiHttpError(res);
        const data = await res.json();
        const names = (data.models || [])
            .filter(m => (m.supportedGenerationMethods || []).includes('generateContent'))
            .map(m => String(m.name || '').replace(/^models\//, ''))
            
            .filter(n => /^gemini-\d+(\.\d+)?-flash(-lite)?$/.test(n));   // نماذج Flash المستقرة فقط (بدون preview/pro/live)
        names.sort((a, b) => (AI_KNOWN_MODELS.indexOf(a) + 1 || 99) - (AI_KNOWN_MODELS.indexOf(b) + 1 || 99) || b.localeCompare(a));
        const dl = document.getElementById('aiModelList');
        if (dl) dl.innerHTML = names.map(n => `<option value="${escapeHtml(n)}"></option>`).join('');
        const pick = document.getElementById('aiModelPick');
        if (pick) {
            pick.innerHTML = '<option value="">— اختر نموذجاً من القائمة (' + names.length + ') —</option>' + names.map(n => `<option value="${escapeHtml(n)}">${escapeHtml(n)}</option>`).join('');
            pick.style.display = names.length ? 'block' : 'none';
        }
        setAiTestMsg('✅ تم جلب ' + names.length + ' نموذجاً. اختر من القائمة المنسدلة تحت خانة النموذج (الأول هو الأنسب).');
    } catch (err) {
        setAiTestMsg('❌ ' + friendlyAiError(err), true);
    }
}

// اختبار حقيقي: يرسل صورة صغيرة فيها كلمة ويتأكد أن النموذج يقرؤها (يختبر المفتاح والنموذج ودعم الصور)
async function testAiConnection() {
    if (!saveAiSettings(true)) return;
    let eng = aiVal('aiEngineSelect') || getAiEngine();
    if (eng === 'local') { setAiTestMsg('القراءة العادية لا تحتاج اختباراً.'); return; }
    if (eng === 'auto') eng = aiHasGemini() ? 'gemini' : (aiHasOai() ? 'openai' : 'gemini');
    if (!navigator.onLine) { setAiTestMsg('لا يوجد اتصال بالإنترنت.', true); return; }
    setAiTestMsg('⏳ جاري الاختبار...');
    const t0 = Date.now();
    try {
        const textOnly = eng === 'openai';
        const out = await callAiEngine(eng, textOnly ? { prompt: 'Reply with this single word only: DIWAN', json: false } : {
            prompt: 'Read the word written in this image. Reply with that single word only.',
            img: makeAiTestImage(),
            json: false
        });
        const secs = ((Date.now() - t0) / 1000).toFixed(1);
        if (/diwan/i.test(out)) setAiTestMsg('✅ يعمل بشكل صحيح (' + secs + ' ثانية) — قرأ الصورة والنموذج جاهز.');
        else setAiTestMsg('⚠️ الاتصال يعمل لكن القراءة لم تطابق المتوقع. ردّ النموذج: ' + aiClean(out, 60), true);
    } catch (err) {
        if (err && err.code === 'NO_KEY') setAiTestMsg('أدخل المفتاح أولاً.', true);
        else setAiTestMsg('❌ ' + friendlyAiError(err) + '\n[التفاصيل التقنية: ' + String((err && (err.code ? err.code + ' ' : '') + (err.message || err)) || '').replace(/\s+/g, ' ').slice(0, 260) + ']', true);
    }
}

// فتح الإعدادات فوق نموذج الصنف دون إغلاقه (حتى لا تضيع البيانات المُدخلة)
function openAiSettingsOverForm() {
    openCategoryManager();
    const modal = document.getElementById('catModal');
    if (modal) modal.style.zIndex = '1100';
    openSettingsSection('aiSettingsBox');
    const box = document.getElementById('aiSettingsBox');
    if (box && box.scrollIntoView) box.scrollIntoView({ block: 'start' });
}


// ---------------------------------------------------------------------------
// ملء المعلومات من اسم المنتج المكتوب (بدون صورة)
// ---------------------------------------------------------------------------
async function fillFromTypedName() {
    const box = document.getElementById('nameLookupInput');
    const name = ((box && box.value) || '').trim();
    if (!name) { setScanStatusText('اكتب اسم المنتج أولاً.'); if (box) box.focus(); return; }
    const engine = getAiEngine();
    if (engine === 'local' || !aiEngineOrder(engine, {}).length) {
        await Swal.fire({ icon: 'info', title: 'يحتاج مفتاحاً مجانياً', html: '<div style="font-size:0.9rem; line-height:1.8;">البحث بالاسم يحتاج مفتاح Groq المجاني أو Gemini المجاني. أدخله من ⚙️ إعدادات الذكاء الصناعي (ولا حاجة لبطاقة دفع).</div>', confirmButtonText: 'حسناً', confirmButtonColor: '#0f1c38' });
        return;
    }
    if (!navigator.onLine) { setScanStatusText('📴 يحتاج إنترنت'); return; }
    let res;
    try {
        setScanStatusText('🤖 ' + AI_ENGINES[engine === 'local' ? 'auto' : engine] + ' يبحث عن المنتج...');
        const useWeb = false;
        const text = await callAiEngine(engine, { prompt: buildAiPrompt(name) + (useWeb ? '\n\nابحث في الإنترنت (مواقع الشركة المصنّعة ومراجع الأدوية) عن هذا المنتج بدقة قبل تعبئة الحقول، وأعد كائن JSON فقط بلا أي نص آخر.' : ''), json: true, search: useWeb });
        res = normalizeAiResult(parseAiJson(text));
        // التركيز والعبوة والصلاحية لا تُؤخذ إلا مما كتبه الصيدلاني
        res.expiry = '';
        if (!/\d/.test(name)) { res.strength = ''; }
        res.pack = '';
        res.meta = res.form || '';
    } catch (err) {
        setScanStatusText('');
        if (err && err.code === 'NO_KEY') {
            const r = await Swal.fire({ icon: 'info', title: 'المفتاح المجاني غير مُدخل', html: '<div style="font-size:0.9rem;">أدخل مفتاح Groq أو Gemini المجاني من ⚙️ الإعدادات ← قسم الذكاء الصناعي.</div>', showCancelButton: true, confirmButtonText: '⚙️ فتح الإعدادات', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38' });
            if (r.isConfirmed) openAiSettingsOverForm();
        } else {
            await Swal.fire({ icon: 'error', title: 'تعذر البحث بالذكاء الصناعي', html: `<div style="font-size:0.9rem; line-height:1.8;">${escapeHtml(friendlyAiError(err))}</div>`, confirmButtonText: 'إغلاق', confirmButtonColor: '#0f1c38' });
        }
        return;
    }
    setScanStatusText('');
    await showAiScanResult(res, 'name');
}

// ============================================================================
// 16. الأمان: سلة المحذوفات، سجل التعديلات، ونسخ احتياطية سحابية تلقائية
// ============================================================================
const TRASH_DAYS = 30;   // الافتراضي؛ المدة الفعلية من trashDays()
const LOG_KEEP_LOCAL = 200;
const LOG_KEEP_CLOUD_DAYS = 90;
const AUTO_BACKUP_DAYS = 7;
const AUTO_BACKUP_KEEP = 4;
const LS_TRASH = 'diwanTrashLocal';
const LS_LOG = 'diwanLogLocal';
const LS_AUTOBK = 'diwanLastAutoBackup';

function lsJson(k, d) { try { const v = JSON.parse(localStorage.getItem(k)); return v === null || v === undefined ? d : v; } catch (e) { return d; } }
function lsPut(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { /* ممتلئ أو ممنوع */ } }
function actorName() { const a = (currentUser && currentUser.email) || 'غير معروف'; return window.__actAs ? a + ' (بحساب ' + window.__actAs.name + ')' : a; }
function cloudReady() { return !!(isFirebaseReady && db && currentUser); }
// تنسيق موحَّد: أرقام لاتينية 0-9، التاريخ dd/mm/yyyy، الوقت 12 ساعة (ص/م)
function fmtNum(n) { n = Number(n) || 0; return n.toLocaleString('en-US', { maximumFractionDigits: 2 }); }
function fmtDate(v) {
    const d = v instanceof Date ? v : new Date(v);
    if (isNaN(d)) return '';
    return String(d.getDate()).padStart(2, '0') + '/' + String(d.getMonth() + 1).padStart(2, '0') + '/' + d.getFullYear();
}
function fmtTime(v) {
    const d = v instanceof Date ? v : new Date(v);
    if (isNaN(d)) return '';
    const h = d.getHours(), h12 = h % 12 || 12;
    return String(h12).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') + ' ' + (h < 12 ? 'ص' : 'م');
}
function fmtDateTime(v) {
    const d = v instanceof Date ? v : new Date(v);
    if (isNaN(d)) return '';
    return fmtDate(d) + ' ' + fmtTime(d);
}

// ---------------- سلة المحذوفات الموحَّدة ----------------
// الأنواع: product (مادة) • purchase (وارد) • invoice (فاتورة بيع) • record (سجل من السجلات: مردود، مناقلة، دفعة...)
// كل ما يُحذف نهائياً من هذه الأقسام ينتقل إلى السلة ويبقى المدة المحددة ثم يُحذف تلقائياً.
const LS_TRASH_DAYS = 'diwanTrashDays';
function trashDays() { const n = parseInt(localStorage.getItem(LS_TRASH_DAYS)); return n >= 1 && n <= 365 ? n : TRASH_DAYS; }
const TRASH_KINDS = [['product', 'المواد'], ['purchase', 'الوارد'], ['invoice', 'الفواتير'], ['record', 'السجلات']];
const TRASH_REC_LBL = { ret: 'مردود', xfer: 'مناقلة', xpay: 'دفعة مناقلة', exp: 'منتهي الصلاحية', pay: 'دفعة لمذخر', recv: 'وصل قبض', breq: 'طلب بونص' };
let trashTab = 'product', trashView = [];

async function trashPut(kind, rec) {
    try {
        const id = kind + '_' + rec.id;
        const entry = { id, kind, data: JSON.parse(JSON.stringify(rec)), deletedAt: new Date().toISOString(), deletedBy: actorName() };
        const local = lsJson(LS_TRASH, []).filter(x => x && x.id !== id);
        local.unshift(entry);
        lsPut(LS_TRASH, local.slice(0, 1000));
        if (cloudReady()) { try { await fsSet(db.collection('pharmacy_trash').doc(id), entry); } catch (e) { console.warn('Trash cloud write failed (محفوظ محلياً):', e && e.message); } }
    } catch (e) { console.warn('trashPut', e); }
}
async function moveToTrash(p) {
    const entry = { id: p.id, product: JSON.parse(JSON.stringify(p)), deletedAt: new Date().toISOString(), deletedBy: actorName() };
    const local = lsJson(LS_TRASH, []).filter(x => x && x.id !== p.id);
    local.unshift(entry);
    lsPut(LS_TRASH, local.slice(0, 1000));
    if (cloudReady()) {
        try { await fsSet(db.collection('pharmacy_trash').doc(String(p.id)), entry); }
        catch (e) { console.warn('Trash cloud write failed (محفوظ محلياً):', e && e.message); }
    }
}
// السجلات المحذوفة حذفاً منطقياً (del) تبقى في دفتر السجلات؛ نعرضها هنا بتاريخ حذفها
function trashRecords() {
    if (typeof lgAll === 'undefined') return [];
    const now = new Date().toISOString(); let stamped = false;
    lgAll.forEach(e => { if (e && e.del && TRASH_REC_LBL[e.kind] && !e.delAt) { e.delAt = now; stamped = true; if (typeof lgSave === 'function') lgSave(e); } });
    return lgAll.filter(e => e && e.del && TRASH_REC_LBL[e.kind] && e.delAt)
        .map(e => ({ id: 'record_' + e.id, kind: 'record', data: e, deletedAt: e.delAt, deletedBy: e.delBy || '' }));
}
async function getTrashList() {
    const byId = new Map();
    const add = x => { if (!x) return; const kind = x.kind || 'product', data = x.data || x.product; if (!data) return; byId.set(x.id, { ...x, kind, data }); };
    lsJson(LS_TRASH, []).forEach(add);
    if (cloudReady() && navigator.onLine) {
        try {
            const snap = await db.collection('pharmacy_trash').orderBy('deletedAt', 'desc').limit(300).get();
            snap.forEach(doc => add(doc.data()));
        } catch (e) { console.warn('Trash read failed:', e && e.message); }
    }
    trashRecords().forEach(x => byId.set(x.id, x));
    const limit = Date.now() - trashDays() * 864e5;
    return [...byId.values()].filter(x => new Date(x.deletedAt).getTime() >= limit)
        .sort((a, b) => String(b.deletedAt).localeCompare(String(a.deletedAt)));
}
async function removeTrashEntry(id) {
    lsPut(LS_TRASH, lsJson(LS_TRASH, []).filter(x => x && x.id !== id));
    if (cloudReady()) { try { await db.collection('pharmacy_trash').doc(String(id)).delete(); } catch (e) { /* تجاهل */ } }
}
async function purgeOldTrash() {
    const limit = new Date(Date.now() - trashDays() * 864e5).toISOString();
    lsPut(LS_TRASH, lsJson(LS_TRASH, []).filter(x => x && String(x.deletedAt) >= limit));
    try {   // السجلات المنتهية مدتها تُحذف نهائياً من الدفتر
        if (typeof lgAll !== 'undefined') {
            const old = lgAll.filter(e => e && e.del && e.delAt && String(e.delAt) < limit);
            if (old.length) {
                if (cloudReady() && navigator.onLine) for (const e of old) { try { await fsWrite(db.collection('pharmacy_ledger').doc(String(e.id)).delete()); } catch (x) { /* تجاهل */ } }
                const ids = new Set(old.map(e => e.id)); lgAll = lgAll.filter(e => !ids.has(e.id)); lsSet(LG_LS.list, JSON.stringify(lgAll));
            }
        }
    } catch (e) { /* تجاهل */ }
    if (!cloudReady() || !navigator.onLine) return;
    try {
        const snap = await db.collection('pharmacy_trash').where('deletedAt', '<', limit).limit(50).get();
        const batch = db.batch(); let n = 0;
        snap.forEach(doc => { batch.delete(doc.ref); n++; });
        if (n) await batch.commit();
    } catch (e) { /* تجاهل */ }
}
function trashToast(t) { Swal.fire({ icon: 'success', title: t, toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 }); }
async function trashRestoreEntry(x) {
    const d = x.data;
    if (x.kind === 'product') {
        if (products.some(p => p.id === d.id)) { Swal.fire({ icon: 'info', title: 'الصنف موجود أصلاً' }); await removeTrashEntry(x.id); return true; }
        products.unshift(d); products.sort((a, b) => b.id - a.id); saveLocal(); renderAll();
        await saveSingleProductToCloud(d); await removeTrashEntry(x.id); logAction('restore', d, []); return true;
    }
    if (x.kind === 'purchase') {
        if (puAll.some(p => p.id === d.id)) { Swal.fire({ icon: 'info', title: 'الوارد موجود أصلاً' }); await removeTrashEntry(x.id); return true; }
        await puSaveRecord(d); await removeTrashEntry(x.id); return true;   // يعود ملغى كما حُذف؛ لا أثر على المخزن
    }
    if (x.kind === 'invoice') {
        if (billAll.some(p => p.id === d.id)) { Swal.fire({ icon: 'info', title: 'الفاتورة موجودة أصلاً' }); await removeTrashEntry(x.id); return true; }
        invTombRemove(d.id); await saveInvoiceRecord(d); await removeTrashEntry(x.id); return true;   // تعود ملغاة؛ الكميات أُرجعت عند الإلغاء
    }
    if (x.kind === 'record') {
        const e = lgAll.find(r => r.id === d.id); if (!e) return false;
        e.del = false; delete e.delAt; delete e.delBy; await lgSave(e);
        if (typeof puRefreshCurrent === 'function') puRefreshCurrent(); return true;
    }
    return false;
}
async function trashAct(act, i) {
    const x = trashView[i]; if (!x) return;
    if (act === 'r') {
        if (!requireOnline()) return;
        if (x.kind === 'record') {
            const c = await Swal.fire({ icon: 'question', title: 'استعادة هذا السجل؟', text: 'يُستعاد السجل فقط، ولا يُعاد أثره على المخزن إن كان قد عُكس عند الحذف.', showCancelButton: true, confirmButtonText: 'استعادة', cancelButtonText: 'إلغاء' });
            if (!c.isConfirmed) return;
        }
        if (await trashRestoreEntry(x)) trashToast('تمت الاستعادة');
        await openTrashModal(); return;
    }
    const r = await Swal.fire({ icon: 'warning', title: 'حذف نهائي؟', text: 'لن يمكن استرجاعه بعد ذلك.', showCancelButton: true, confirmButtonText: 'حذف نهائي', cancelButtonText: 'إلغاء' });
    if (!r.isConfirmed) return;
    if (x.kind === 'record') {
        try { if (cloudReady()) await fsWrite(db.collection('pharmacy_ledger').doc(String(x.data.id)).delete()); } catch (e) { /* تجاهل */ }
        lgAll = lgAll.filter(e => e.id !== x.data.id); lsSet(LG_LS.list, JSON.stringify(lgAll));
    } else await removeTrashEntry(x.id);
    await openTrashModal();
}
async function deleteTrashForever(id) { const x = trashView.findIndex(v => v.id === id); if (x >= 0) await trashAct('d', x); }
async function restoreFromTrash(id) { const x = trashView.findIndex(v => v.id === id); if (x >= 0) await trashAct('r', x); }
function trashTabSet(k) { trashTab = k; openTrashModal(); }
function trashDaysSet(v) {
    const n = parseInt(v); if (!(n >= 1 && n <= 365)) { Swal.fire({ icon: 'info', title: 'أدخل مدة بين 1 و365 يوماً' }); openTrashModal(); return; }
    try { localStorage.setItem(LS_TRASH_DAYS, String(n)); } catch (e) { /* تجاهل */ }
    trashToast('حُفظت مدة الاحتفاظ'); openTrashModal();
}
function trashTitle(x) {
    const d = x.data || {};
    if (x.kind === 'product') return [escapeHtml(d.name || ''), escapeHtml(d.brand || '')];
    if (x.kind === 'purchase') { let t = 0; try { t = puNetOf(d); } catch (e) { /* تجاهل */ } return [escapeHtml(d.supplier || '') + ' <span dir="ltr">' + escapeHtml(d.no || '') + '</span>', (d.items || []).length + ' مادة • ' + fmtNum(t)];
    }
    if (x.kind === 'invoice') { let t = 0; try { t = invTotalOf(d); } catch (e) { t = d.total || 0; } return ['فاتورة <span dir="ltr">' + escapeHtml(d.no || '') + '</span>', fmtNum(t)]; }
    return [escapeHtml(TRASH_REC_LBL[d.kind] || 'سجل') + ' — ' + escapeHtml(d.supplier || d.name || d.ph || ''), (d.amt || d.amount) ? fmtNum(d.amt || d.amount) : ''];
}
async function openTrashModal() {
    const all = await getTrashList();
    const cnt = k => all.filter(x => x.kind === k).length;
    trashView = all.filter(x => x.kind === trashTab);
    const tabs = TRASH_KINDS.map(([k, t]) => `<button type="button" class="dc-chip ${k === trashTab ? 'on' : ''}" onclick="trashTabSet('${k}')">${t}<i>${cnt(k)}</i></button>`).join('');
    const rows = trashView.map((x, i) => { const t = trashTitle(x); return `
        <div class="sec-row">
            <div class="sec-main"><b>${t[0]}</b>
                <small>${t[1] ? t[1] + ' • ' : ''}${escapeHtml(fmtDate(x.deletedAt))}</small></div>
            <div class="sec-acts"><button type="button" class="sec-btn" onclick="trashAct(\'r\',${i})"><svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg> استعادة</button>
            <button type="button" class="sec-btn sec-ic sec-del" aria-label="حذف نهائي" onclick="trashAct(\'d\',${i})"><svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 6h18"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/></svg></button></div>
        </div>`; }).join('');
    const html = `<div class="sec-tabs">${tabs}</div>
               <div class="sec-list">${rows || '<div class="sec-empty">لا توجد عناصر في هذا القسم</div>'}</div>
               <div class="trash-days"><label for="trashDaysIn">مدة الاحتفاظ (يوم)</label>
               <input type="number" id="trashDaysIn" min="1" max="365" value="${trashDays()}" onchange="trashDaysSet(this.value)"></div>
               <p class="sec-note">يُحذف العنصر نهائياً بعد ${trashDays()} يوماً.</p>`;
    if (typeof shScreen === 'function' && shScreen('trashScr', 'سلة المحذوفات', html)) return;
    Swal.fire({ title: '🗑️ سلة المحذوفات', html, showConfirmButton: true, confirmButtonText: 'إغلاق' });
}

// ---------------- سجل التعديلات ----------------
const LOG_FIELDS = { name: 'الاسم', brand: 'الشركة', qty: 'الكمية', price: 'السعر', category: 'التصنيف', department: 'القسم', meta: 'العبوة', form: 'الشكل الدوائي', formOther: 'الشكل (أخرى)', activeIngredient: 'المادة الفعالة', minQty: 'حد التنبيه', details: 'التفاصيل', keywords: 'الكلمات', img: 'الصورة', barcode: 'الباركود', subCount: 'أجزاء العبوة', subType: 'حجم الجزء', subPrice: 'سعر الجزء', loose: 'أجزاء مفتوحة', sellPri: 'أولوية البيع', costPrice: 'سعر الشراء' };

function diffProduct(a, b) {
    const out = [];
    Object.keys(LOG_FIELDS).forEach(f => {
        const x = a[f] === undefined || a[f] === null ? '' : a[f];
        const y = b[f] === undefined || b[f] === null ? '' : b[f];
        if (String(x) !== String(y)) out.push({ f: LOG_FIELDS[f], from: String(x).slice(0, 60), to: String(y).slice(0, 60) });
    });
    const ea = (a.expiryDates || (a.expiryDate ? [a.expiryDate] : [])).join(', ');
    const eb = (b.expiryDates || (b.expiryDate ? [b.expiryDate] : [])).join(', ');
    if (ea !== eb) out.push({ f: 'النفاذ', from: ea, to: eb });
    ['extraDepartments', 'extraCategories'].forEach(f => {
        const x = extrasOf(a[f]).join(', '), y = extrasOf(b[f]).join(', ');
        if (x !== y) out.push({ f: f === 'extraDepartments' ? 'أقسام إضافية' : f === 'extraCategories' ? 'تصنيفات إضافية' : 'تبويبات إضافية', from: x, to: y });
    });
    return out;
}

function logAction(action, p, changes) {
    try {
        const e = { at: new Date().toISOString(), by: actorName(), action, productId: p.id, name: String(p.name || '').slice(0, 120), changes: (changes || []).slice(0, 12) };
        const local = lsJson(LS_LOG, []);
        local.unshift(e);
        lsPut(LS_LOG, local.slice(0, LOG_KEEP_LOCAL));
        if (cloudReady() && navigator.onLine) db.collection('pharmacy_log').add(e).catch(() => {});
    } catch (err) { /* السجل لا يجب أن يكسر العملية الأصلية */ }
}

const LOG_ACTION_LABEL = { add: '➕ إضافة', edit: '✏️ تعديل', qty: '📦 كمية', delete: '🗑️ حذف', restore: '↩️ استعادة', expdel: '🗓️ حذف نفاذ' };

async function openLogModal() {
    let list = lsJson(LS_LOG, []);
    if (cloudReady() && navigator.onLine) {
        try {
            const snap = await db.collection('pharmacy_log').orderBy('at', 'desc').limit(100).get();
            const cloud = []; snap.forEach(d => cloud.push(d.data()));
            if (cloud.length) list = cloud;
        } catch (e) { /* نعرض المحلي */ }
    }
    const rows = list.slice(0, 100).map(e => `
        <div class="sec-row sec-log">
            <div class="sec-main">
                <b>${LOG_ACTION_LABEL[e.action] || escapeHtml(e.action)} — ${escapeHtml(e.name || '')}</b>
                ${(e.changes || []).map(c => `<small>${escapeHtml(c.f)}: ${escapeHtml(c.from || '—')} ← ${escapeHtml(c.to || '—')}</small>`).join('')}
                <small class="sec-meta">${escapeHtml(fmtDateTime(e.at))} • ${escapeHtml(e.by || '')}</small>
            </div>
        </div>`).join('');
    Swal.fire({
        title: '📜 سجل التعديلات',
        html: `<div class="sec-list">${rows || '<div class="sec-empty">لا توجد تعديلات مسجلة بعد</div>'}</div>`,
        confirmButtonText: 'إغلاق', confirmButtonColor: '#0f1c38'
    });
}

async function purgeOldLog() {
    if (!cloudReady() || !navigator.onLine) return;
    try {
        const limit = new Date(Date.now() - LOG_KEEP_CLOUD_DAYS * 864e5).toISOString();
        const snap = await db.collection('pharmacy_log').where('at', '<', limit).limit(100).get();
        const batch = db.batch(); let n = 0;
        snap.forEach(doc => { batch.delete(doc.ref); n++; });
        if (n) await batch.commit();
    } catch (e) { /* تجاهل */ }
}

// ---------------- نسخ احتياطية سحابية تلقائية ----------------
// ضغط/فك gzip (JSON يُضغط غالباً عدة أضعاف) ثم base64 ليُحفظ نصاً داخل المستندات
async function bkGzB64(str) {
    const cs = new Blob([str]).stream().pipeThrough(new CompressionStream('gzip'));
    const u = new Uint8Array(await new Response(cs).arrayBuffer()); let bin = '';
    for (let i = 0; i < u.length; i += 0x8000) bin += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000));
    return btoa(bin);
}
async function bkUnGzB64(b64) {
    const bin = atob(b64), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
    return await new Response(new Blob([u]).stream().pipeThrough(new DecompressionStream('gzip'))).text();
}
const CLOUD_BK_CHUNK = 700000;   // حروف ASCII = بايتات: أقل بكثير من حد المستند 1 ميغابايت
async function createCloudBackup(force) {
    if (!cloudReady() || !navigator.onLine || !products.length) return false;
    const id = todayStamp(), col = db.collection('pharmacy_backups'), written = [];
    try {
        // إضافات السحابة (مستخدمون/مصروفات/متابعات/حركات…) تُقرأ إن لم تكن حديثة (أقل من يوم)، ليحملها كل نسخة سحابية لا التصدير اليدوي فقط
        try { if (typeof bkCloudExtras === 'function' && (!window.__bkCloud || Date.now() - Date.parse(window.__bkCloud.at || 0) > 864e5)) await bkCloudExtras(); } catch (e) { /* تجاهل */ }
        // الوارد والسجل والفواتير تُحمَّل بعد فتح التطبيق: نكمل تحميلها المحلي أولاً كي لا تُكتب نسخة سحابية ناقصة تحلّ محل نسخة سليمة أقدم
        try { if (userRole === 'owner') { if (typeof puLoad === 'function' && !(puAll || []).length) await puLoad(); if (typeof lgLoad === 'function' && !(lgAll || []).length) await lgLoad(); if (typeof invDbLoad === 'function') await invDbLoad(); } } catch (e) { /* تجاهل */ }
        const json = typeof buildFullBackup === 'function' ? JSON.stringify(buildFullBackup()) : JSON.stringify(buildBackupObject());
        const meta = { id, at: new Date().toISOString(), count: products.length, by: actorName(), size: json.length };
        let oldMain = null; try { const od = await col.doc(id).get(); if (od.exists) oldMain = od.data(); } catch (e) { /* تجاهل */ }
        if (typeof CompressionStream === 'function' && typeof DecompressionStream === 'function') {
            const b64 = await bkGzB64(json), parts = Math.ceil(b64.length / CLOUD_BK_CHUNK), tok = Date.now().toString(36);   // رمز فريد لكل محاولة: لا تختلط قطع محاولتين
            for (let i = 0; i < parts; i++) { const cid = id + '~' + tok + '~p' + i; await col.doc(cid).set({ part: i, of: id, tok, data: b64.slice(i * CLOUD_BK_CHUNK, (i + 1) * CLOUD_BK_CHUNK) }); written.push(cid); }   // القطع أولاً: المستند الرئيسي لا يظهر إلا بعد اكتمالها
            await col.doc(id).set(Object.assign(meta, { enc: 'gz-b64', parts, tok, crc: bkHash(b64) }));
            if (oldMain && oldMain.enc === 'gz-b64' && !oldMain.tok) { for (let i = 0; i < (oldMain.parts || 0); i++) { try { await col.doc(id + '~p' + i).delete(); } catch (e) { /* تجاهل */ } } }   // قطع النسخة القديمة بلا رمز
            if (oldMain && oldMain.tok && oldMain.tok !== tok) { for (let i = 0; i < (oldMain.parts || 0); i++) { try { await col.doc(id + '~' + oldMain.tok + '~p' + i).delete(); } catch (e) { /* تجاهل */ } } }   // قطع نسخة اليوم السابقة
        } else {   // متصفح بلا ضغط: الطريقة القديمة (الأصناف فقط إن كبرت)
            let j2 = json; if (j2.length > 900000) j2 = JSON.stringify(buildBackupObject());
            if (j2.length > 900000) throw new Error('النسخة أكبر من حد المستند ولا يدعم هذا المتصفح الضغط');
            await col.doc(id).set(Object.assign(meta, { json: j2 }));
        }
        lsPut(LS_AUTOBK, Date.now()); try { localStorage.removeItem('diwanCloudBkErr'); } catch (e) { /* تجاهل */ }
    } catch (e) {   // الفشل لا يمرّ بصمت: تُحذف القطع اليتيمة ويُحفظ السبب ويُعرض في شاشة النسخ السحابية
        for (const cid of written) { try { await col.doc(cid).delete(); } catch (x) { /* تجاهل */ } }
        try { localStorage.setItem('diwanCloudBkErr', (new Date().toISOString().slice(0, 16)) + ' — ' + ((e && e.message) || String(e))); } catch (x) { /* تجاهل */ }
        if (force) throw e; return false;
    }
    // نُبقي آخر N نسخ فقط (ونحذف قطعها)
    try {
        const snap = await col.orderBy('at', 'desc').limit(AUTO_BACKUP_KEEP + 6).get();
        const docs = []; snap.forEach(d => docs.push({ ref: d.ref, data: d.data() || {} }));
        for (const x of docs.slice(AUTO_BACKUP_KEEP)) { for (let i = 0; i < (x.data.parts || 0); i++) { try { await col.doc(x.data.id + (x.data.tok ? '~' + x.data.tok : '') + '~p' + i).delete(); } catch (e) { /* تجاهل */ } } await x.ref.delete(); }
    } catch (e) { /* تجاهل */ }
    return true;
}

async function autoMaintenance() {
    if (!cloudReady() || !navigator.onLine || recvOnly()) return;   // الحاسبة (الاستقبال فقط) لا تكتب نسخاً ولا تنظّف السلة والسجل
    try {
        const last = Number(lsJson(LS_AUTOBK, 0)) || 0;
        if (Date.now() - last >= AUTO_BACKUP_DAYS * 864e5) await createCloudBackup(false);
        await purgeOldTrash();
        await purgeOldLog();
        try { if (window.SU && SU.on()) await SU.purgeTomb(); } catch (e) { /* تجاهل */ }
    } catch (e) { console.warn('Auto maintenance:', e && e.message); }
}

async function backupNowCloud() {
    if (!requireOnline()) return;
    if (!cloudReady()) { Swal.fire({ icon: 'error', title: 'سجّل دخول الصيدلي أولاً', confirmButtonColor: '#0f1c38' }); return; }
    try {
        const ok = await createCloudBackup(true);
        if (document.getElementById('cloudScr') && document.getElementById('cloudScr').style.display !== 'none') openCloudBackupsModal();
        Swal.fire({ icon: ok ? 'success' : 'warning', title: ok ? 'تم حفظ نسخة سحابية' : 'تعذر حفظ النسخة (لا توجد أصناف أو لا يوجد اتصال)', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    } catch (e) {
        Swal.fire({ icon: 'error', title: 'تعذر حفظ النسخة', text: 'تأكد أن قواعد Firestore تسمح بمجموعة pharmacy_backups. ' + (e && e.message || ''), confirmButtonColor: '#0f1c38' });
    }
}

async function openCloudBackupsModal() {
    if (!cloudReady()) { Swal.fire({ icon: 'error', title: 'سجّل دخول الصيدلي أولاً', confirmButtonColor: '#0f1c38' }); return; }
    let docs = [];
    try {
        const snap = await db.collection('pharmacy_backups').orderBy('at', 'desc').limit(AUTO_BACKUP_KEEP + 2).get();
        snap.forEach(d => docs.push(d.data()));
    } catch (e) {
        Swal.fire({ icon: 'error', title: 'تعذر قراءة النسخ', text: 'تأكد أن قواعد Firestore تسمح بمجموعة pharmacy_backups.', confirmButtonColor: '#0f1c38' });
        return;
    }
    window.__cloudBackups = docs;
    const rows = docs.map((b, i) => `
        <div class="sec-row">
            <div class="sec-main"><b>${escapeHtml(b.id || '')}</b><small>${Number(b.count) || 0} صنف • ${escapeHtml(fmtDateTime(b.at))}</small></div>
            <div class="sec-acts"><button type="button" class="sec-btn" onclick="restoreCloudBackup(${i})"><svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg> استرجاع</button>
            <button type="button" class="sec-btn sec-ic" aria-label="تنزيل" onclick="downloadCloudBackup(${i})"><svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 15V3"/><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/></svg></button></div>
        </div>`).join('');
    const _bkErr = (function () { try { return localStorage.getItem('diwanCloudBkErr') || ''; } catch (e) { return ''; } })();
    const html = `${_bkErr ? '<div class="sec-empty" style="color:#b91c1c">فشلت آخر نسخة سحابية: ' + escapeHtml(_bkErr) + '</div>' : ''}<div class="sec-list">${rows || '<div class="sec-empty">لا توجد نسخ بعد. تُنشأ تلقائياً كل ' + AUTO_BACKUP_DAYS + ' أيام عند دخولك.</div>'}</div>
               <button type="button" class="icon-btn primary-btn sec-wide" onclick="backupNowCloud()">+ نسخة الآن</button>`;
    if (typeof shScreen === 'function' && shScreen('cloudScr', 'النسخ السحابية', html)) return;
    Swal.fire({ title: '☁️ النسخ السحابية', html, confirmButtonText: 'إغلاق', confirmButtonColor: '#0f1c38' });
}

async function cloudBackupJson(b) {   // نص JSON للنسخة: قديمة (json) أو مضغوطة مقسّمة (gz-b64)
    if (!b) return null;
    if (b.json) return b.json;
    if (b.enc !== 'gz-b64') return null;
    let b64 = ''; for (let i = 0; i < (b.parts || 0); i++) { const d = await db.collection('pharmacy_backups').doc(b.id + (b.tok ? '~' + b.tok : '') + '~p' + i).get(); if (!d.exists) throw new Error('قطعة ناقصة من النسخة (' + i + ')'); b64 += d.data().data; }
    if (b.crc && bkHash(b64) !== b.crc) throw new Error('فشل فحص سلامة النسخة السحابية (قطع غير متطابقة)');
    return await bkUnGzB64(b64);
}
async function parseCloudBackup(i) {
    const b = (window.__cloudBackups || [])[i];
    if (!b) return null;
    try { return JSON.parse(await cloudBackupJson(b)); } catch (e) { return null; }
}

async function restoreCloudBackup(i) {
    const data = await parseCloudBackup(i);
    const problem = validateBackup(data);
    if (problem) { Swal.fire({ icon: 'error', title: 'نسخة غير صالحة', text: problem, confirmButtonColor: '#0f1c38' }); return; }
    await applyBackupData(data);
}

async function downloadCloudBackup(i) {
    const b = (window.__cloudBackups || [])[i];
    if (!b) return;
    const h = Prog.start('تنزيل النسخة السحابية', { text: 'قراءة قطع النسخة...' });
    try { const txt = await cloudBackupJson(b); h.set(80, 'حفظ الملف...'); await downloadFile(`diwan-cloud-backup-${b.id}.json`, txt, 'application/json'); h.ok('تم تنزيل النسخة'); }
    catch (e) { h.fail('تعذر قراءة النسخة', (e && e.message) || ''); }
}

// ============================================================================
// 17. تحسينات الاستخدام: تعديل الكمية السريع، فلاتر النفاذ، وضع الجرد، الباركود، التثبيت
// ============================================================================

// ---------------- تعديل الكمية السريع من بطاقة الصنف ----------------
const qtyTimers = {};
const qtyDelta = {}, qtyObj = {};   // التغيير المتراكم (لا القيمة المطلقة): إن وصل تحديث من جهاز آخر خلال المهلة وأُعيد بناء المادة فلا يضيع ضغطك ولا يتضاعف بيع الجهاز الآخر
function qtyPick(id) {
    const p = products.find(x => x.id === id); if (!p) return null;
    if (qtyObj[id] && qtyObj[id] !== p && qtyDelta[id]) p.qty = Math.max(0, (parseInt(p.qty) || 0) + qtyDelta[id]);   // المادة أُعيد بناؤها من السحابة: نعيد عليها ما لم يُحفظ بعد
    qtyObj[id] = p; return p;
}

// عرض العدد المختصر: علب + أجزاء مفتوحة (للأصناف التي لها تجزئة)
function qtyShort(p) { const q = parseInt(p.qty) || 0, l = parseInt(p.loose) || 0; return (hasRetail(p) && l > 0) ? `${q}+${l}` : String(q); }
function normCount(p, boxes, parts) {   // يحوّل الأجزاء الزائدة إلى علب كاملة
    const sc = hasRetail(p) ? subCountOf(p) : 0; boxes = Math.max(0, parseInt(boxes) || 0); parts = Math.max(0, parseInt(parts) || 0);
    if (!sc) return { q: boxes, l: 0 };
    const t = boxes * sc + parts; return { q: Math.floor(t / sc), l: t % sc };
}
function quickQty(id, delta, ev) {
    if (ev) { ev.stopPropagation(); ev.preventDefault(); }
    if (!writesAllowed()) return;
    const p = qtyPick(id);
    if (!p) return;
    const before = parseInt(p.qty) || 0;
    p.qty = Math.max(0, before + delta);
    qtyDelta[id] = (qtyDelta[id] || 0) + (p.qty - before);
    const num = document.getElementById('qs_' + id);
    if (num) num.innerText = qtyShort(p);
    const dot = document.getElementById('qd_' + id);
    if (dot) dot.className = p.qty > 0 ? (isLowStock(p) ? 'status-dot low' : 'status-dot') : 'status-dot out';
    saveLocal();
    clearTimeout(qtyTimers[id]);
    qtyTimers[id] = setTimeout(() => flushQty(id), 900);   // نجمع الضغطات المتتالية في كتابة واحدة
}

async function flushQty(id) {
    const p = qtyPick(id);
    const d = qtyDelta[id] || 0;
    delete qtyDelta[id]; delete qtyObj[id];
    if (!p || !d) return;
    const to = parseInt(p.qty) || 0;
    const ok = await saveProductsDelta([{ p, dq: d, dl: 0, mark: true }]);
    if (ok) logAction('qty', p, [{ f: 'الكمية', from: String(Math.max(0, to - d)), to: String(to) }]);
    updateExpiryBadge();
}

// ---------------- فلاتر "قرب النفاذ" ----------------
let expiryFilter = 'all';

function setExpiryFilter(f) {
    expiryFilter = f;
    openExpiryModal();
}

function openExpiryModal() {
    const listContainer = document.getElementById('expiryListContainer');
    const all = getExpiringProducts();
    const count = lv => all.filter(x => x.status.level === lv).length;
    const chips = [['all', 'الكل', all.length], ['expired', 'منتهية', count('expired')], ['3m', 'أقل من 3 أشهر', count('3m')], ['6m', '3–6 أشهر', count('6m')]]
        .map(([k, label, n]) => `<button type="button" class="ex-chip ${expiryFilter === k ? 'active' : ''}" onclick="setExpiryFilter('${k}')">${label} <b>${n}</b></button>`).join('');
    const list = expiryFilter === 'all' ? all : all.filter(x => x.status.level === expiryFilter);

    let body;
    if (list.length === 0) {
        body = `<div class="empty-state"><div class="empty-ico">✅</div><div>${all.length ? 'لا توجد أصناف في هذا الفلتر.' : 'لا توجد مواد منتهية أو قريبة النفاذ (خلال 6 أشهر).'}</div></div>`;
    } else {
        body = list.map(({ product, status, date }) => `
            <div onclick="closeExpiryModal(); openSheet(${product.id});" style="cursor:pointer; padding:10px 12px; border-radius:10px; background:${status.bg}; border:1px solid ${status.border}; display:flex; justify-content:space-between; align-items:center; gap:10px;">
                <div>
                    <div style="font-weight:800; font-size:0.88rem; color:#0f172a;" dir="ltr">${escapeHtml(product.name)}</div>
                    <div style="font-size:0.75rem; color:#475569;">الشركة: ${escapeHtml(product.brand)} | العدد: ${Number(product.qty) || 0}</div>
                </div>
                <div style="text-align:left; flex-shrink:1; max-width:46%; word-break:break-word;">
                    <div style="font-size:.75rem; font-weight:800; color:${status.color};">${status.label}</div>
                    <div style="font-size:.75rem; font-weight:700; color:#334155;" dir="ltr">📅 ${date}</div>
                </div>
            </div>`).join('');
    }
    listContainer.innerHTML = '<div class="alert-title">📅 قرب نفاذ الصلاحية</div><div class="ex-chips">' + chips + '</div>' + body + buildLowStockSection();
    document.getElementById('expiryModal').style.display = 'flex';
}

// ---------------- وضع الجرد ----------------
let invCounts = {}, invLoose = {}, invRt = {}, invRtOpen = {}, invBt = {}, invBtOpen = {};
let invQuery = '';

function openInventory() {
    invCounts = {}; invLoose = {}; invRt = {}; invRtOpen = {}; invBt = {}; invBtOpen = {};
    invQuery = '';
    const q = document.getElementById('invSearch');
    if (q) q.value = '';
    renderInventory();
    document.getElementById('inventoryModal').style.display = 'flex';
    invDraftOffer();
}

function closeInventory() {
    document.getElementById('inventoryModal').style.display = 'none';
}

function invVisibleItems() {
    const qn = normSearch(invQuery), qt = qn ? qn.split(' ') : [];
    return getBaseFilteredByTab()
        .filter(p => searchScore(p, qn, qt) > 0)
        .slice()
        .sort((a, b) => String(a.name).localeCompare(String(b.name)));
}

function invEff(p) {   // إعداد التجزئة الفعلي (المعدّل بالجرد أو الحالي)
    const r = invRt[p.id];
    if (r) return { on: !!r.on, cnt: parseInt(r.cnt) || 0, type: r.type || subTypeOf(p) };
    return { on: hasRetail(p), cnt: subCountOf(p), type: subTypeOf(p) };
}
function invRtDirty(p) { const r = invRt[p.id]; if (!r) return false; const e = invEff(p); return e.on !== hasRetail(p) || (e.on && (e.cnt !== subCountOf(p) || e.type !== subTypeOf(p))); }
function invRtOn(p) { const e = invEff(p); return e.on && e.cnt > 1; }
function invCur(p) { return { q: invCounts[p.id] !== undefined ? invCounts[p.id] : (parseInt(p.qty) || 0), l: invLoose[p.id] !== undefined ? invLoose[p.id] : (parseInt(p.loose) || 0) }; }
function invFinal(p) {   // الكمية النهائية بعد تطبيق إعداد التجزئة
    const c = invCur(p), e = invEff(p);
    if (!(e.on && e.cnt > 1)) return { q: c.q, l: 0 };
    const t = c.q * e.cnt + c.l; return { q: Math.floor(t / e.cnt), l: t % e.cnt };
}
function btSig(arr) { return (arr || []).filter(b => (parseInt(b.q) || 0) > 0 || (parseInt(b.l) || 0) > 0).map(b => (b.e || '') + '|' + (parseInt(b.q) || 0) + '|' + (parseInt(b.l) || 0)).sort().join(';'); }
function mergeRows(rows) { const m = btFromArr(rows); return Object.keys(m).map(k => ({ e: btDate(k), q: m[k].q, l: m[k].l, ...(m[k].pr ? { pr: m[k].pr } : {}) })); }
function invBtDirty(p) { return !!invBt[p.id] && btSig(mergeRows(invBt[p.id])) !== btSig(getBatches(p)); }
function invBtTotals(p) {   // مجموع الدفعات بالعلب والأجزاء حسب إعداد التجزئة الفعلي
    const e = invEff(p), sc = e.on && e.cnt > 1 ? e.cnt : 1;
    const u = (invBt[p.id] || []).reduce((s, b) => s + (parseInt(b.q) || 0) * sc + (sc > 1 ? (parseInt(b.l) || 0) : 0), 0);
    return { q: Math.floor(u / sc), l: sc > 1 ? u % sc : 0 };
}
function invBtSync(p) { const t = invBtTotals(p); invCounts[p.id] = t.q; invLoose[p.id] = t.l; }
function invBtInit(p) { if (!invBt[p.id]) invBt[p.id] = getBatches(p).map(b => ({ e: b.e, q: b.q, l: b.l, pr: b.pr, legacy: b.legacy || null })); return invBt[p.id]; }
function invBtToggle(id) { const p = products.find(x => x.id === id); if (!p) return; invBtOpen[id] = !invBtOpen[id]; if (invBtOpen[id]) invBtInit(p); invRowReplace(p); }
function invBtAdd(id) { const p = products.find(x => x.id === id); if (!p) return; invBtInit(p).push({ e: '', q: 0, l: 0 }); invBtOpen[id] = true; invRowReplace(p); }
async function invBtDel(id, i) { const p = products.find(x => x.id === id); if (!p || !invBt[id]) return; if (!(await askSure('حذف الدفعة؟', 'تُحذف الدفعة من هذه القائمة، ولا يُحفظ ذلك إلا عند الضغط على حفظ.', 'حذف'))) return; if (!invBt[id]) return; invBt[id].splice(i, 1); invBtSync(p); invRowReplace(p); }
function invBtSet(id, i, f, v) {
    const p = products.find(x => x.id === id); if (!p || !invBt[id] || !invBt[id][i]) return;
    invBt[id][i][f] = f === 'e' ? v : Math.max(0, parseInt(v) || 0);
    invBtSync(p); invRowReplace(p);
}
function invBtHtml(p) {
    const open = !!invBtOpen[p.id], rows = invBt[p.id], e = invEff(p), on = e.on && e.cnt > 1;
    const cur = rows ? mergeRows(rows).filter(b => b.q || b.l) : getBatches(p);
    const summ = cur.length ? cur.map(b => (b.e || 'بدون تاريخ') + ' × ' + (b.q || 0) + (on && b.l ? '+' + b.l : '')).join(' ، ') : 'لا دفعات';
    const leg = (rows || getBatches(p)).find(b => b.legacy);
    const body = !open ? '' : `<div class="inv-btbody">
        ${leg ? `<div class="inv-btnote">كان للمادة عدة تواريخ (${escapeHtml(leg.legacy.join('، '))}) بلا توزيع. وزّع الكمية عليها بالأسفل.</div>` : ''}
        ${(rows || []).map((b, i) => `<div class="inv-btrow">
            <input type="month" dir="ltr" value="${escapeHtml(b.e || '')}" onchange="invBtSet(${p.id}, ${i}, 'e', this.value)" aria-label="تاريخ النفاذ">
            <label><span>علب</span><input type="number" inputmode="numeric" min="0" value="${b.q || 0}" onchange="invBtSet(${p.id}, ${i}, 'q', this.value)"></label>
            ${on ? `<label><span>${escapeHtml(e.type || 'أجزاء')}</span><input type="number" inputmode="numeric" min="0" value="${b.l || 0}" onchange="invBtSet(${p.id}, ${i}, 'l', this.value)"></label>` : ''}
            <button type="button" class="icon-btn inv-btdel" onclick="invBtDel(${p.id}, ${i})" aria-label="حذف الدفعة">✕</button></div>`).join('')}
        <button type="button" class="inv-btadd" onclick="invBtAdd(${p.id})">＋ إضافة دفعة</button>
        <div class="inv-bttot">المجموع: <b>${invBtTotals(p).q}</b> علبة${on ? ` + <b>${invBtTotals(p).l}</b> ${escapeHtml(e.type || 'جزء')}` : ''}</div>
    </div>`;
    return `<div class="inv-bt ${open ? 'open' : ''}"><div class="inv-btbar" onclick="invBtToggle(${p.id})"><span class="inv-chev">${open ? '▾' : '▸'}</span><span>📅 الدفعات والصلاحية</span><small dir="auto">${escapeHtml(summ)}</small></div>${body}</div>`;
}
function invIsChanged(p) { const c = invCur(p); return invRtDirty(p) || invBtDirty(p) || c.q !== (parseInt(p.qty) || 0) || (hasRetail(p) && c.l !== (parseInt(p.loose) || 0)); }
function invChangedCount() {
    return products.filter(p => (invCounts[p.id] !== undefined || invLoose[p.id] !== undefined || invRt[p.id] || invBt[p.id]) && invIsChanged(p)).length;
}

function invRowHtml(p) {
    const c = invCur(p), val = c.q, changed = invIsChanged(p), e = invEff(p), on = invRtOn(p), open = !!invRtOpen[p.id];
    const types = subTypes.slice(); if (e.type && !types.includes(e.type)) types.push(e.type);
    const sum = on ? `${e.cnt} ${escapeHtml(e.type)}` : 'غير مفعّلة';
    return `<div class="inv-row ${changed ? 'changed' : ''}" id="inv_${p.id}">
            <div class="inv-info"><b dir="ltr">${dispNameHtml(p)}</b><small>المسجّل: ${escapeHtml(stockLabel(p))}</small></div>
            <div class="inv-step">
                <button type="button" onclick="invStep(${p.id}, -1)" ${invBt[p.id] ? 'disabled' : ''}>−</button>
                <input type="number" inputmode="numeric" min="0" value="${val}" onchange="invSet(${p.id}, this.value)" id="invIn_${p.id}" ${invBt[p.id] ? 'readonly' : ''}>
                <button type="button" onclick="invStep(${p.id}, 1)" ${invBt[p.id] ? 'disabled' : ''}>+</button>
            </div>
            ${invBtHtml(p)}
            ${on ? `<label class="inv-parts" title="${escapeHtml(e.type)} مفتوحة"><span>🧩 ${escapeHtml(e.type)} مفتوحة</span><input type="number" inputmode="numeric" min="0" value="${c.l}" onchange="invSetLoose(${p.id}, this.value)" id="invLp_${p.id}"></label>` : ''}
            <div class="inv-rt ${open ? 'open' : ''}">
                <div class="inv-rtbar" onclick="invRtToggle(${p.id})"><span class="inv-chev">${open ? '▾' : '▸'}</span><span>🧩 التجزئة</span><small>${sum}</small>
                    <label class="inv-sw" onclick="event.stopPropagation()"><input type="checkbox" ${on || (e.on && !on) ? 'checked' : ''} onchange="invRtSwitch(${p.id}, this.checked)"><i></i></label></div>
                <div class="inv-rtbody" style="display:${open ? 'grid' : 'none'}">
                    <label><span>حجم الجزء</span><input type="text" inputmode="numeric" autocomplete="off" value="${escapeHtml(e.type || '')}" onchange="invRtSet(${p.id}, 'type', this.value)"></label>
                    <label><span>عدد الأجزاء بالعبوة</span><input type="number" inputmode="numeric" min="0" placeholder="مثال: 10" value="${e.cnt || ''}" onchange="invRtSet(${p.id}, 'cnt', this.value)"></label>
                </div>
            </div>
        </div>`;
}
function invRowReplace(p) { const row = document.getElementById('inv_' + p.id); if (!row) return; const t = document.createElement('div'); t.innerHTML = invRowHtml(p); row.replaceWith(t.firstElementChild); refreshInvFooter(); }
function invRtToggle(id) { const p = products.find(x => x.id === id); if (!p) return; invRtOpen[id] = !invRtOpen[id]; invRowReplace(p); }
function invRtSwitch(id, v) {
    const p = products.find(x => x.id === id); if (!p) return;
    const e = invEff(p); invRt[id] = { on: !!v, cnt: e.cnt || '', type: e.type || '' };
    if (v) invRtOpen[id] = true;
    invRowReplace(p);
}
function invRtSet(id, f, v) {
    const p = products.find(x => x.id === id); if (!p) return;
    const e = invEff(p); invRt[id] = { on: true, cnt: e.cnt || '', type: e.type }; invRt[id][f] = f === 'cnt' ? (parseInt(v) || '') : v;
    invRowReplace(p);
}

function renderInventory() {
    const items = invVisibleItems();
    const box = document.getElementById('invList');
    if (!box) return;
    box.innerHTML = items.length ? items.map(invRowHtml).join('') : '<div class="empty-state"><div class="empty-ico">🔎</div><div>لا توجد أصناف مطابقة.</div></div>';
    refreshInvFooter();
}

// مسودة الجرد الشامل: الأعداد المدخلة تُحفظ على الجهاز فلا تضيع إن أُغلق التطبيق قبل «طبّق»
const INV_DRAFT = 'diwanInvDraft';
let invDraftT = null, invDraftHold = false;
function invDraftSave() {
    clearTimeout(invDraftT); if (invDraftHold) return;   // أثناء سؤال الاسترجاع لا تُمسح المسودة
    invDraftT = setTimeout(() => {
        try {
            const has = Object.keys(invCounts).length || Object.keys(invLoose).length || Object.keys(invRt).length || Object.keys(invBt).length;
            if (!has) { localStorage.removeItem(INV_DRAFT); return; }
            localStorage.setItem(INV_DRAFT, JSON.stringify({ at: Date.now(), counts: invCounts, loose: invLoose, rt: invRt, bt: invBt }));
        } catch (e) { /* تجاهل */ }
    }, 400);
}
function invDraftClear() { clearTimeout(invDraftT); try { localStorage.removeItem(INV_DRAFT); } catch (e) { /* تجاهل */ } }
async function invDraftOffer() {
    let d = null; try { d = JSON.parse(localStorage.getItem(INV_DRAFT)); } catch (e) { d = null; }
    if (!d || !d.at || Date.now() - d.at > 14 * 864e5) { invDraftClear(); return; }
    const n = Object.keys(d.counts || {}).length + Object.keys(d.loose || {}).length;
    if (!n && !Object.keys(d.rt || {}).length && !Object.keys(d.bt || {}).length) { invDraftClear(); return; }
    invDraftHold = true;
    const r = await Swal.fire({ icon: 'question', title: 'جرد غير مُطبَّق', text: 'توجد أعداد مدخلة بتاريخ ' + fmtDateDMY(new Date(d.at).toISOString().slice(0, 10)) + ' لم تُطبَّق على المخزن. هل تريد استرجاعها؟', showCancelButton: true, confirmButtonText: 'استرجاع', cancelButtonText: 'تجاهلها' });
    invDraftHold = false;
    if (!r.isConfirmed) { invDraftClear(); return; }
    invCounts = d.counts || {}; invLoose = d.loose || {}; invRt = d.rt || {}; invBt = d.bt || {};
    renderInventory();
}
function refreshInvFooter() {
    invDraftSave();
    const n = invChangedCount();
    const btn = document.getElementById('invSaveBtn');
    const lab = document.getElementById('invCount');
    if (lab) lab.innerText = n ? `${n} صنف تغيّرت كميته` : 'لا تغييرات بعد';
    if (btn) btn.disabled = n === 0;
}

function invSet(id, v) {
    const p = products.find(x => x.id === id);
    if (!p || invBt[id]) return;   // مع الدفعات يُحسب المجموع منها
    invCounts[id] = Math.max(0, parseInt(v) || 0);
    invRefreshRow(p);
}
function invSetLoose(id, v) {
    const p = products.find(x => x.id === id);
    if (!p) return;
    if (invCounts[id] === undefined) invCounts[id] = parseInt(p.qty) || 0;
    const e = invEff(p), n = e.cnt > 1 ? { q: invCounts[id] + Math.floor((parseInt(v) || 0) / e.cnt), l: (parseInt(v) || 0) % e.cnt } : { q: invCounts[id], l: 0 };   // أجزاء تزيد عن العبوة تتحول لعلب تلقائياً
    invCounts[id] = n.q; invLoose[id] = n.l;
    invRefreshRow(p);
}
function invRefreshRow(p) {
    const c = invCur(p);
    const row = document.getElementById('inv_' + p.id); if (row) row.classList.toggle('changed', invIsChanged(p));
    const inp = document.getElementById('invIn_' + p.id); if (inp) inp.value = c.q;
    const lp = document.getElementById('invLp_' + p.id); if (lp) lp.value = c.l;
    refreshInvFooter();
}

function invStep(id, d) {
    const p = products.find(x => x.id === id);
    if (!p || invBt[id]) return;
    invSet(id, invCur(p).q + d);
}

function invFilter(v) {
    invQuery = v || '';
    renderInventory();
}

async function saveInventory() {
    const changed = products.filter(p => (invCounts[p.id] !== undefined || invLoose[p.id] !== undefined || invRt[p.id] || invBt[p.id]) && invIsChanged(p)).map(p => { const f = invFinal(p), e = invEff(p); return { p, from: parseInt(p.qty) || 0, fromL: parseInt(p.loose) || 0, to: f.q, toL: f.l, fromLabel: stockLabel(p), rt: invRtDirty(p) ? e : null, oldRt: { subCount: p.subCount, subType: p.subType, subPrice: p.subPrice } }; });
    const same = setupMode ? products.filter(p => (invCounts[p.id] !== undefined || invLoose[p.id] !== undefined) && !invIsChanged(p) && p.counted !== true) : [];   // مجرودة بنفس رصيد التطبيق: تُعتمد كمؤسَّسة
    if (!changed.length && !same.length) return;
    const r = await Swal.fire({
        title: 'تطبيق نتائج الجرد؟',
        html: `<div style="font-size:0.9rem; line-height:1.8;">سيتم تعديل كمية <b>${changed.length}</b> صنف.${same.length ? `<br>و اعتماد <b>${same.length}</b> صنف كمجرود (رصيدها مطابق).` : ''}</div>`,
        icon: 'question', showCancelButton: true, confirmButtonText: 'نعم، طبّق', cancelButtonText: 'رجوع', confirmButtonColor: '#0f1c38'
    });
    if (!r.isConfirmed) return;
    const snaps = new Map(changed.map(c => [c.p.id, JSON.parse(JSON.stringify(c.p))]));   // نسخة ما قبل التطبيق: يُحفظ الفرق عنها فلا تُمحى مبيعات الأجهزة الأخرى
    changed.forEach(c => {
        if (c.rt) { if (c.rt.on && c.rt.cnt > 1) { c.p.subCount = c.rt.cnt; c.p.subType = c.rt.type; c.p.subPrice = subPriceCalc(c.p.price, c.rt.cnt); } else { c.p.subCount = ''; c.p.subPrice = ''; } }
        c.oldBt = c.p.bt; c.oldDates = [c.p.expiryDates, c.p.expiryDate];
        c.p.qty = c.to; c.p.loose = c.toL;
        if (invBt[c.p.id]) { const dk = btDateOnly(c.p); c.p.bt = btFromArr(invBt[c.p.id]); btApply(c.p, getBatches(c.p).concat(btDateRows(dk).filter(x => !getBatches(c.p).some(a => a.e === x.e)))); }   // لا نُسقط التواريخ التي بلا أعداد
    });
    const canMark = can('stockEdit'), wasCounted = new Map(); if (canMark) { changed.forEach(c => { wasCounted.set(c.p.id, c.p.counted); c.p.counted = true; }); same.forEach(p => { wasCounted.set(p.id, p.counted); p.counted = true; }); }
    const ents = changed.map(c => { const d = deltaFromSnap(c.p, snaps.get(c.p.id)); if (canMark) d.mark = true; if (invBt[c.p.id]) d.btSet = true; if (c.rt) d.priceFields = true; return d; }).concat(same.map(p => ({ p, dq: 0, dl: 0, mark: canMark })));
    const ok = await saveProductsDelta(ents);
    if (ok) {
        if (canMark && typeof puCoverLines === 'function') puCoverLines(changed.map(c => c.p.id).concat(same.map(p => p.id)));
        changed.forEach(c => logAction('qty', c.p, [{ f: 'الكمية (جرد)', from: c.fromLabel, to: stockLabel(c.p) }]));
        invDraftClear();
        closeInventory();
        renderAll();
        Swal.fire({ icon: 'success', title: `تم تحديث ${changed.length} صنف`, toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    } else {
        wasCounted.forEach((v, id) => { const q = products.find(x => x.id === id); if (q) { if (v === undefined) delete q.counted; else q.counted = v; } });   // لا تبقى علامة «مجرودة» لما لم يُحفظ
        changed.forEach(c => { c.p.qty = c.from; c.p.loose = c.fromL; Object.assign(c.p, c.oldRt); if (invBt[c.p.id]) { c.p.bt = c.oldBt; c.p.expiryDates = c.oldDates[0]; c.p.expiryDate = c.oldDates[1]; } });   // نُرجع القيم القديمة عند فشل الحفظ
        saveLocal();
        renderInventory();
    }
}

// ---------------- سجل الأحداث (صندوق أسود): يحفظ آخر أحداث النوافذ والماسح لتشخيص الإغلاق والفتح التلقائي ----------------
const FL_TAG = (typeof window !== 'undefined' && window.__dwGo) ? window.__dwGo : 'main';
function flightLog(ev, d) {
    try {
        const a = window.__fl || (window.__fl = (() => { try { return JSON.parse(localStorage.getItem('diwanFlight_' + FL_TAG) || '[]'); } catch (e) { return []; } })());
        a.push([Date.now(), ev, d === undefined ? '' : String(d).slice(0, 90)]);
        if (a.length > 120) a.splice(0, a.length - 120);
        clearTimeout(flightLog.t); flightLog.t = setTimeout(() => { try { localStorage.setItem('diwanFlight_' + FL_TAG, JSON.stringify(a)); } catch (e) { /* تجاهل */ } }, 400);
    } catch (e) { /* تجاهل */ }
}
function flightText() {
    const all = [];
    ['main', 'pos', 'scan'].forEach(t => { let a = []; if (t === FL_TAG && window.__fl) a = window.__fl; else { try { a = JSON.parse(localStorage.getItem('diwanFlight_' + t) || '[]'); } catch (e) { a = []; } } a.forEach(r => all.push([r[0], t, r[1], r[2]])); });
    all.sort((x, y) => x[0] - y[0]);
    const f = ms => { const d = new Date(ms), p = (n, l) => String(n).padStart(l || 2, '0'); return p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds()) + '.' + p(d.getMilliseconds(), 3); };
    return all.slice(-140).map(r => f(r[0]) + ' [' + r[1] + '] ' + r[2] + (r[3] ? ' ' + r[3] : '')).join('\n');
}
function flightShow() {
    const t = flightText() || 'لا أحداث بعد';
    Swal.fire({ title: 'سجل النوافذ والماسح', html: '<textarea readonly dir="ltr" style="width:100%;height:46vh;font:11px/1.35 monospace;direction:ltr;text-align:left;border:1px solid #cbd5e1;border-radius:10px;padding:8px;box-sizing:border-box">' + escapeHtml(t) + '</textarea>', showCancelButton: true, confirmButtonText: 'نسخ', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38' }).then(r => { if (r.isConfirmed) { try { navigator.clipboard.writeText(t); Swal.fire({ icon: 'success', title: 'تم النسخ', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 }); } catch (e) { /* تجاهل */ } } });
}
try {
    const nv = (performance.getEntriesByType && performance.getEntriesByType('navigation')[0]) || {};
    flightLog('page-load', (nv.type || '?') + ' ' + (location.hash || '') + ' go=' + (window.__dwGo || ''));
    document.addEventListener('visibilitychange', () => flightLog('visibility', document.visibilityState));
    window.addEventListener('pageshow', e => flightLog('pageshow', e.persisted ? 'cached' : 'fresh'));
    window.addEventListener('pagehide', () => flightLog('pagehide'));
    window.addEventListener('popstate', () => flightLog('popstate', 'g=' + ((history.state && history.state.g) || 0)));
} catch (e) { /* تجاهل */ }

// ---------------- الباركود ----------------
const ZXING_URL = 'vendor/zxing.min.js';   // مجمّعة داخل التطبيق (تعمل بلا إنترنت)
let barcodeStream = null;
let barcodeRaf = 0;
let barcodeCallback = null;
let zxingReader = null;
let zxingPromise = null;

function cleanBarcode(v) { return String(v || '').replace(/[^0-9A-Za-z\-]/g, '').slice(0, 40); }

function loadZXing() {
    if (window.ZXing) return Promise.resolve(window.ZXing);
    if (!zxingPromise) {
        zxingPromise = new Promise((resolve, reject) => {
            const s = document.createElement('script');
            s.src = ZXING_URL;
            s.onload = () => window.ZXing ? resolve(window.ZXing) : reject(new Error('ZXing not found'));
            s.onerror = () => { zxingPromise = null; reject(new Error('تعذر تحميل مكتبة قراءة الباركود')); };
            document.head.appendChild(s);
        });
    }
    return zxingPromise;
}

function setBarcodeStatus(t, isErr) {
    const el = document.getElementById('bcStatus');
    if (el) { el.innerText = t || ''; el.style.color = isErr ? '#b91c1c' : ''; }
}

// المعايير: الماسحات المحترفة (مثل Zebra) تجعل مهلة تكرار نفس الباركود 0.5 ثانية افتراضياً؛ هنا نفس الباركود يُعاد بعد غيابه 0.7 ثانية، وبين أي باركودين 0.4 ثانية
const BC_REARM = 700, BC_GAP = 400;
let barcodeKeep = false, bcCool = 0, bcLastCode = '', bcLastAt = 0, bcPend = '', bcPendAt = 0, bcTrack = null;
// opts.keep: تبقى الكاميرا مفتوحة بعد كل قراءة (للبيع السريع) بدل الإغلاق وإعادة الفتح
let bcOpenedAt = 0, bcGen = 0;
// نافذة حوارية حقيقية مفتوحة؟ (الإشعارات الصغيرة toast لا تُوقف القراءة، كانت توقفها ~2 ثانية بعد كل مادة)
function bcDialogOpen() { return !!document.querySelector('.swal2-container .swal2-popup:not(.swal2-toast)'); }
function bcOverlayTap() { if (Date.now() - bcOpenedAt > 900) closeBarcodeScanner('outside'); }   // نقرة خارج المربع بعد الفتح مباشرة تُهمَل (نقرة الفتح نفسها كانت تغلقه)
function bcOpenWeb(cb, opts) {
    const mm = document.getElementById('barcodeModal');
    if (mm && mm.style.display === 'flex' && Date.now() - bcOpenedAt < 1500) { barcodeCallback = cb; barcodeKeep = !!(opts && opts.keep); return; }   // طلب فتح مكرر (نقر مزدوج): لا نعيد تشغيل الكاميرا
    bcOpenedAt = Date.now();
    flightLog('scanner-open', (opts && opts.keep ? 'keep' : 'single') + ' g' + (bcGen + 1));
    barcodeCallback = cb; barcodeKeep = !!(opts && opts.keep);
    bcLastCode = ''; bcLastAt = 0; bcPend = ''; bcPendAt = 0; bcCool = 0;
    document.getElementById('barcodeModal').style.display = 'flex';
    const m = document.getElementById('bcManual');
    if (m) m.value = '';
    const l = document.getElementById('bcLast'); if (l) { l.textContent = ''; l.className = 'bc-last'; }
    const tl = document.getElementById('bcTools'); if (tl) tl.style.display = 'none';
    setBarcodeStatus('');
    startBarcodeCamera();
}

// ===== القارئ الأصلي (ML Kit من جوجل) داخل تطبيق الأندرويد: أسرع وأدق، وإن فشل نرجع للكاميرا العادية تلقائياً =====
let bcNatId = 0;
const BC_NAT_FORMATS = ['EAN_13', 'EAN_8', 'UPC_A', 'UPC_E', 'CODE_128', 'CODE_39', 'ITF', 'QR_CODE', 'DATA_MATRIX'];
function bcNativeOk() {
    try { if (opsNoNative()) return false; return !!(window.NAT && NAT.is && NAT.plugins && NAT.plugins().BS && NAT.bs()); } catch (e) { return false; }
}
// قارئ جوجل الأصلي معطّل افتراضياً: واجهته ملء الشاشة وبقراءة واحدة (يُغلق ويُفتح بعد كل مادة) وفيها عبارة جوجل. يُفعَّل يدوياً فقط: localStorage.diwanBcNative='1'
function opsNoNative() { try { return localStorage.getItem('diwanBcNative') !== '1' || sessionStorage.getItem('diwanBcNatBad') === '1'; } catch (e) { return true; } }
function openBarcodeScanner(cb, opts) {
    if (!(opts && opts.web) && bcNativeOk()) { bcNativeRun(cb, !!(opts && opts.keep), true, opts); return; }
    bcOpenWeb(cb, opts);
}
async function bcNativeRun(cb, keep, first, opts) {
    const id = ++bcNatId, BS = NAT.bs(); if (first) { bcLastCode = ''; bcLastAt = 0; }
    const fallback = (why) => {
        try { sessionStorage.setItem('diwanBcNatBad', '1'); } catch (e) { /* تجاهل */ }
        try { Swal.fire({ icon: 'info', title: why || 'تعذّر القارئ السريع، استُعملت الكاميرا العادية', toast: true, position: 'bottom', showConfirmButton: false, timer: 2600 }); } catch (e) { /* تجاهل */ }
        bcOpenWeb(cb, opts);
    };
    try {
        if (first) {
            const sup = await BS.isSupported(); if (!sup || !sup.supported) { fallback(); return; }
            let av = null; try { av = await BS.isGoogleBarcodeScannerModuleAvailable(); } catch (e) { av = null; }
            if (av && av.available === false) {   // وحدة جوجل غير منزّلة بعد: نبدأ تنزيلها ونستعمل الكاميرا العادية الآن
                try { BS.installGoogleBarcodeScannerModule().catch(() => { }); } catch (e) { /* تجاهل */ }
                try { sessionStorage.setItem('diwanBcNatBad', '1'); } catch (e) { /* تجاهل */ }
                try { Swal.fire({ icon: 'info', title: 'يجري تجهيز القارئ السريع، سيعمل في المرة القادمة', toast: true, position: 'bottom', showConfirmButton: false, timer: 3200 }); } catch (e) { /* تجاهل */ }
                bcOpenWeb(cb, opts); return;
            }
        }
        const r = await BS.scan({ formats: BC_NAT_FORMATS, autoZoom: true });
        if (id !== bcNatId) return;
        const b = r && r.barcodes && r.barcodes[0], raw = b && (b.rawValue || b.displayValue);
        if (!raw) { if (keep) setTimeout(() => bcNativeRun(cb, keep, false, opts), 400); return; }
        const g = parseGS1(raw), c = g ? g.gtin : cleanBarcode(raw);
        if (!c) return;
        const now = Date.now(); let res;
        if (keep && c === bcLastCode && now - bcLastAt < 2500) { bcLastAt = now; res = 'dup'; }
        else { bcLastCode = c; bcLastAt = now; try { res = cb && cb(c, g); } catch (e) { /* تجاهل */ } }
        if (!keep || res === 'close') return;
        const again = () => {   // نعيد فتح القارئ بعد لحظة، وننتظر إغلاق أي نافذة مفتوحة (مثل باركود غير مسجّل)
            if (id !== bcNatId) return;
            if (opts && opts.alive && !opts.alive()) return;   // خرج المستخدم من الشاشة
            if (bcDialogOpen()) { setTimeout(again, 400); return; }
            bcNativeRun(cb, keep, false, opts);
        };
        setTimeout(again, 700);
    } catch (e) {
        const m = String((e && (e.message || e.errorMessage)) || e || '');
        if (/cancel/i.test(m)) { barcodeCallback = null; if (typeof scOnCamClose === 'function') scOnCamClose(); return; }   // أغلق المستخدم القارئ
        fallback();
    }
}
function bcNativeStop() { bcNatId++; }

function closeBarcodeScanner(why) {
    flightLog('scanner-close', (why || '-') + ' +' + (bcOpenedAt ? Date.now() - bcOpenedAt : 0) + 'ms');
    if (why !== 'found' && why !== 'user' && bcOpenedAt && Date.now() - bcOpenedAt < 3000) {   // أُغلق مبكراً بلا قرار من المستخدم: نُظهر المصدر لنعرف السبب
        let who = ''; try { who = (new Error().stack || '').split('\n').slice(2, 7).map(l => (/at (?:async )?([^ (]+)/.exec(l) || [])[1]).filter(Boolean).join(' < '); } catch (e) { /* تجاهل */ }
        try { Swal.fire({ icon: 'warning', title: 'أُغلق الماسح تلقائياً: ' + (why || '') + ' ' + who, toast: true, position: 'top', showConfirmButton: false, timer: 7000 }); } catch (e) { /* تجاهل */ }
    }
    bcNativeStop();
    stopBarcodeCamera();
    { const sb = document.getElementById('bcSearchBox'), mr = document.getElementById('bcManualRow'); if (sb) sb.style.display = 'none'; if (mr) mr.style.display = ''; }
    document.getElementById('barcodeModal').style.display = 'none'; document.body.classList.remove('bc-over');
    barcodeCallback = null;
    if (typeof scOnCamClose === 'function') scOnCamClose();
}

function stopBarcodeCamera() {
    bcGen++;   // يُبطل أي تشغيل أو حلقة قراءة قديمة
    cancelAnimationFrame(barcodeRaf);
    barcodeRaf = 0;
    if (zxingReader) { try { zxingReader.reset(); } catch (e) { /* تجاهل */ } zxingReader = null; }
    if (barcodeStream) { barcodeStream.getTracks().forEach(t => t.stop()); barcodeStream = null; }
    bcTrack = null; const tl = document.getElementById('bcTools'); if (tl) tl.style.display = 'none';
    const v = document.getElementById('bcVideo');
    if (v) { try { v.srcObject = null; } catch (e) { /* تجاهل */ } }
}

function gtinOk(s) {   // فحص رقم التحقق لـ EAN-8/UPC-A/EAN-13/GTIN-14
    if (!/^\d+$/.test(s) || ![8, 12, 13, 14].includes(s.length)) return false;
    let sum = 0; for (let i = 0; i < s.length - 1; i++) { const d = +s[s.length - 2 - i]; sum += d * (i % 2 === 0 ? 3 : 1); }
    return (10 - sum % 10) % 10 === +s[s.length - 1];
}
// قراءة موثوقة: GS1 أو رقم تحقق صحيح تُقبل فوراً، وغيرها (Code128/Code39 أو رقم تحقق خاطئ) لا تُقبل إلا بقراءتين متطابقتين متتاليتين
function bcAccept(c, g) {
    if (g || gtinOk(c)) return true;
    const now = Date.now();
    if (bcPend === c && now - bcPendAt < 1500) { bcPend = ''; return true; }
    bcPend = c; bcPendAt = now; return false;
}
function bcShowUnknown(code, onAdd) {   // باركود غير مسجّل: شريط داخل الكاميرا بلا نافذة تقطع المسح، وزر لإضافته عند الحاجة
    const el = document.getElementById('bcLast'); if (!el) return;
    el.className = 'bc-last no';
    el.innerHTML = '<span>باركود غير مسجّل: <bdi dir="ltr">' + escapeHtml(code) + '</bdi></span><button type="button" class="bc-add">إضافة</button>';
    const b = el.querySelector('.bc-add'); if (b) b.onclick = () => { closeBarcodeScanner('user'); try { onAdd && onAdd(); } catch (e) { /* تجاهل */ } };
}
// تنبيهات البيع أثناء المسح: تظهر داخل شريط بطاقة الكاميرا (نفس مكان نتيجة المسح) بدل إشعار منبثق يُحجب خلف الكاميرا
let bcNoteTok = 0, bcNoteKeep = null;
function bcCamOpen() { const m = document.getElementById('barcodeModal'); return !!(m && getComputedStyle(m).display !== 'none'); }
function bcNote(text, icon, ms) {
    const el = document.getElementById('bcLast'); if (!el || !bcCamOpen()) return false;
    const tok = ++bcNoteTok;
    if (!bcNoteKeep) { const f = document.createDocumentFragment(); while (el.firstChild) f.appendChild(el.firstChild); bcNoteKeep = { f, cls: el.className }; }
    else while (el.firstChild) el.removeChild(el.firstChild);
    el.className = 'bc-last ' + (icon === 'success' ? 'ok' : icon === 'error' ? 'no' : 'warn');
    el.style.whiteSpace = 'normal';
    el.textContent = (icon === 'success' ? '✓ ' : icon === 'error' ? '✕ ' : '⚠ ') + text;
    setTimeout(() => {
        if (tok !== bcNoteTok) return;
        el.style.whiteSpace = ''; while (el.firstChild) el.removeChild(el.firstChild);
        if (bcNoteKeep) { el.appendChild(bcNoteKeep.f); el.className = bcNoteKeep.cls; bcNoteKeep = null; }
    }, Math.max(ms || 2200, 1800) + 600);
    return true;
}
(function () {   // كل إشعار toast يُطلق والكاميرا مفتوحة يُحوَّل إلى شريط البطاقة
    if (typeof Swal === 'undefined' || Swal.__bcWrapped) return;
    const orig = Swal.fire.bind(Swal); Swal.__bcWrapped = true;
    Swal.fire = function (a) {
        try { if (a && typeof a === 'object' && a.toast === true && a.title && bcCamOpen() && bcNote(String(a.title), a.icon, a.timer)) return Promise.resolve({ isConfirmed: false, isDismissed: true }); } catch (e) { /* تجاهل */ }
        return orig.apply(null, arguments);
    };
})();
function bcShowLast(c) {
    const el = document.getElementById('bcLast'); if (!el) return;
    let p = null; try { p = findByBarcode(c); } catch (e) { /* تجاهل */ }
    el.className = 'bc-last ' + (p ? 'ok' : 'no');
    if (!p) { el.textContent = 'باركود غير مسجّل: ' + c; return; }
    const pr = parseFloat(p.price) || 0;   // الاسم والسعر يبقيان ظاهرين حتى قراءة باركود آخر
    el.innerHTML = '<span>✓ <bdi dir="ltr">' + escapeHtml(p.name || '') + '</bdi></span><b class="bc-pr">' + (pr ? fmtNum(pr) + ' د.ع' : 'بلا سعر') + '</b>';
}
function barcodeFound(code, force) {
    const g = parseGS1(code);                       // باركود GS1: نحفظ GTIN فقط (الرقم التسلسلي يتغير لكل علبة)
    const c = g ? g.gtin : cleanBarcode(code);
    if (!c) return;
    if (!force) {
        if (bcDialogOpen() && !document.body.classList.contains('bc-over')) return;   // نافذة مفتوحة فوق الكاميرا: لا نقرأ (إلا إن أُخفيت عمداً لتفسح للكاميرا)
        if (!bcAccept(c, g)) return;
    }
    if (barcodeKeep && !force) {
        const now = Date.now();
        if (now < bcCool) return;
        if (c === bcLastCode && now - bcLastAt < BC_REARM) { bcLastAt = now; return; }   // نفس الباركود ما دام أمام الكاميرا: مرة واحدة (يُعاد تفعيله بعد غيابه BC_REARM ملي ثانية)
        bcLastCode = c; bcLastAt = now; bcCool = now + BC_GAP;
        const cb = barcodeCallback; let r;
        try { r = cb && cb(c, g); } catch (e) { /* تجاهل */ }
        if (r === 'close') { closeBarcodeScanner('screen'); return; }
        if (r === 'pending') { bcLastCode = ''; bcCool = now + 150; return; }   // قراءة غير مسجّلة تنتظر تأكيداً بقراءة ثانية سريعة
        if (r === 'unknown') return;   // الشاشة عرضت الشريط بنفسها
        bcShowLast(c);
        return;
    }
    const cb = barcodeCallback;
    closeBarcodeScanner('found');
    if (cb) cb(c, g);
}

// إعادة تركيز الكاميرا بلمسة على الفيديو
function bcInitTools(track) {
    bcTrack = track; const tl = document.getElementById('bcTools'); if (!tl || !track) return;
    tl.style.display = 'none';
    const v = document.getElementById('bcVideo');
    if (v && !v._bcTap) { v._bcTap = 1; v.addEventListener('click', async () => { const t = bcTrack; if (!t) return; try { await t.applyConstraints({ advanced: [{ focusMode: 'single-shot' }] }); setTimeout(() => { try { t.applyConstraints({ advanced: [{ focusMode: 'continuous' }] }); } catch (e) { /* تجاهل */ } }, 1500); } catch (e) { /* غير مدعوم */ } }); }
}

// باركودات بيضاء على خلفية ملونة (معكوسة) لا يقرأها الكاشف مباشرة: نرسم الإطار رمادياً ونعكسه ثم نقرأه
function barcodeInvertedCanvas(src, w, h, boost) {
    const max = 1280, k = Math.min(1, max / Math.max(w, h)), cw = Math.round(w * k), ch = Math.round(h * k);
    const cv = barcodeInvertedCanvas.cv || (barcodeInvertedCanvas.cv = document.createElement('canvas'));
    cv.width = cw; cv.height = ch; const cx = cv.getContext('2d', { willReadFrequently: true });
    cx.drawImage(src, 0, 0, cw, ch);
    const im = cx.getImageData(0, 0, cw, ch), d = im.data;
    for (let i = 0; i < d.length; i += 4) {
        let g = 255 - (d[i] * 0.299 + d[i + 1] * 0.587 + d[i + 2] * 0.114);
        if (boost) g = g < 128 ? Math.max(0, (g - 40) * 1.4) : Math.min(255, 128 + (g - 128) * 1.6);   // تباين أعلى لتخفيف لمعان البلاستيك
        d[i] = d[i + 1] = d[i + 2] = g;
    }
    cx.putImageData(im, 0, 0);
    return cv;
}
// ===== مصدر القراءة الموحّد: كاشف المتصفح إن وُجد وإلا ZXing المحلي، وكلاهما يقرأ الإطار نفسه (منطقة الإطار الذهبي) بحلقة واحدة نملكها =====
let bcDet = null;
async function bcMakeDetector() {
    if (bcDet) return bcDet;
    if ('BarcodeDetector' in window) {   // الكاشف الأصلي (غالباً غير متوفر داخل WebView الأندرويد)
        try {
            const want = ['ean_13', 'ean_8', 'upc_a', 'upc_e', 'code_128', 'code_39', 'itf', 'qr_code', 'data_matrix'];
            const sup = BarcodeDetector.getSupportedFormats ? await BarcodeDetector.getSupportedFormats() : want;
            const use = want.filter(f => sup.includes(f));
            if (use.length) { const d = new BarcodeDetector({ formats: use }); return (bcDet = { name: 'native', max: 1280, detect: cv => d.detect(cv), detectInv: (cv, w, h, boost) => d.detect(barcodeInvertedCanvas(cv, w, h, boost)) }); }
        } catch (e) { /* ننتقل إلى ZXing */ }
    }
    const Z = await loadZXing();
    const hints = new Map();
    hints.set(Z.DecodeHintType.TRY_HARDER, true);
    hints.set(Z.DecodeHintType.POSSIBLE_FORMATS, [Z.BarcodeFormat.DATA_MATRIX, Z.BarcodeFormat.QR_CODE, Z.BarcodeFormat.EAN_13, Z.BarcodeFormat.EAN_8, Z.BarcodeFormat.UPC_A, Z.BarcodeFormat.UPC_E, Z.BarcodeFormat.CODE_128, Z.BarcodeFormat.CODE_39, Z.BarcodeFormat.ITF]);
    const rd = new Z.MultiFormatReader(); rd.setHints(hints);
    const dec = src => {
        try {
            const r = rd.decode(new Z.BinaryBitmap(new Z.HybridBinarizer(src))), pts = r.getResultPoints() || [];
            let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9; pts.forEach(q => { x0 = Math.min(x0, q.getX()); x1 = Math.max(x1, q.getX()); y0 = Math.min(y0, q.getY()); y1 = Math.max(y1, q.getY()); });
            return [{ rawValue: r.getText(), boundingBox: pts.length ? { x: x0, y: y0, width: x1 - x0, height: y1 - y0 } : null }];
        } catch (e) { return []; }   // لم يُعثر على باركود في هذا الإطار
    };
    return (bcDet = { name: 'zxing', max: 960, detect: async cv => dec(new Z.HTMLCanvasElementLuminanceSource(cv)), detectInv: async cv => dec(new Z.HTMLCanvasElementLuminanceSource(cv).invert()) });
}
const bcSleep = ms => new Promise(r => setTimeout(r, ms));
async function startBarcodeCamera() {
    const gen = ++bcGen, alive = () => gen === bcGen;   // رمز الجيل: كل إغلاق/إعادة فتح يُبطل أي حلقة أو انتظار قديم فلا تبقى كاميرا شبحية تعمل في الخلفية
    if (barcodeStream) { try { barcodeStream.getTracks().forEach(t => t.stop()); } catch (e) { /* تجاهل */ } barcodeStream = null; }   // لا نترك تياراً قديماً يعمل
    flightLog('cam-start', 'g' + gen);
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        setBarcodeStatus('الكاميرا غير متاحة في هذا المتصفح. اكتب الرقم يدوياً أو صوّر الباركود.', true);
        return;
    }
    const video = document.getElementById('bcVideo');
    let stream = null;
    try {
        const detP = bcMakeDetector();
        detP.catch(() => { });   // لا نترك رفضاً غير معالَج إن أُغلق قبل الانتظار
        for (let i = 0; ; i++) {   // الكاميرا قد تكون «مشغولة» لحظة بعد إغلاق سابق: نعيد المحاولة قليلاً
            try { stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: 'environment' }, width: { ideal: 1920 }, height: { ideal: 1080 } }, audio: false }); break;
            }
            catch (e) { if (!alive()) return; if (i < 3 && e && /NotReadable|AbortError|TrackStart/i.test(e.name + ' ' + e.message)) { await bcSleep(450); if (!alive()) return; continue; } throw e; }
        }
        if (!alive()) { stream.getTracks().forEach(t => t.stop()); return; }
        barcodeStream = stream; video.srcObject = stream;
        try { await video.play(); } catch (e) { if (!alive()) return; throw e; }
        if (!alive()) return;
        const tr0 = stream.getVideoTracks()[0];
        try { await tr0.applyConstraints({ advanced: [{ focusMode: 'continuous' }] }); } catch (e) { /* غير مدعوم */ }
        setBarcodeStatus('جاري تجهيز القارئ...');
        const det = await detP;
        if (!alive()) return;
        flightLog('cam-ready', 'g' + gen + ' ' + det.name + ' ' + video.videoWidth + 'x' + video.videoHeight);
        bcInitTools(tr0);
        setBarcodeStatus('وجّه الباركود إلى داخل الإطار (قرّب واثبت قليلاً)...');
        setTimeout(() => { if (alive() && !bcLastAt) setBarcodeStatus('لم يُقرأ بعد: حسّن الإضاءة (الكشاف) وقرّب أو ابعد قليلاً، أو التقط صورة، أو اكتب الرقم.'); }, 7000);
        let last = 0, tk = 0;
        const cv = document.createElement('canvas');
        const roi = () => {   // منطقة القراءة = ما داخل الإطار الذهبي فقط (مع هامش بسيط) حتى لا يُقرأ باركود آخر في الصورة
            const vw = video.videoWidth, vh = video.videoHeight, cw = video.clientWidth || 4, ch = video.clientHeight || 3, vA = vw / vh, cA = cw / ch;
            const visW = vA > cA ? cA / vA : 1, visH = vA > cA ? 1 : vA / cA;
            const fw = Math.min(1, visW * 0.88), fh = Math.min(1, visH * 0.66);
            return { sx: vw * (1 - fw) / 2, sy: vh * (1 - fh) / 2, sw: vw * fw, sh: vh * fh };
        };
        const pickCentral = (arr, w, h) => {   // عند وجود أكثر من باركود: الأقرب لمركز الإطار
            if (!arr || !arr.length) return null; let best = arr[0], bd = 1e18;
            arr.forEach(r => { const b = r.boundingBox; if (!b) return; const d = Math.hypot(b.x + b.width / 2 - w / 2, b.y + b.height / 2 - h / 2); if (d < bd) { bd = d; best = r; } });
            return best;
        };
        const tick = async (t) => {
            if (!alive()) return;
            if (t - last > 200 && !document.hidden && (!bcDialogOpen() || document.body.classList.contains('bc-over')) && video.videoWidth) {
                last = t; tk++;
                try {
                    const R = roi(), k = Math.min(1, det.max / R.sw), cwid = Math.round(R.sw * k), chei = Math.round(R.sh * k);
                    cv.width = cwid; cv.height = chei;
                    cv.getContext('2d', { willReadFrequently: true }).drawImage(video, R.sx, R.sy, R.sw, R.sh, 0, 0, cwid, chei);
                    let r = pickCentral(await det.detect(cv), cwid, chei);
                    if (!r && tk % 3 === 0 && alive()) r = pickCentral(await det.detectInv(cv, cwid, chei, (tk / 3) % 2 === 0), cwid, chei);   // معكوس (أبيض على أحمر/أسود) كل ثالث إطار لتخفيف الحمل
                    if (r && alive()) barcodeFound(r.rawValue);
                } catch (e) { /* إطار غير جاهز */ }
            }
            if (alive()) barcodeRaf = requestAnimationFrame(tick);
        };
        barcodeRaf = requestAnimationFrame(tick);
    } catch (err) {
        if (!alive()) return;
        flightLog('cam-error', err && (err.name || err.message));
        setBarcodeStatus('تعذر تشغيل الكاميرا (اسمح للتطبيق باستخدامها). يمكنك الكتابة يدوياً أو تصوير الباركود.', true);
    }
}

async function barcodeFromPhoto(event) {
    const input = event.target;
    const file = input.files && input.files[0];
    if (!file) return;
    setBarcodeStatus('⏳ جاري قراءة الصورة...');
    try {
        let code = '';
        if ('BarcodeDetector' in window) {
            const bmp = await createImageBitmap(file);
            const det = new BarcodeDetector();
            let found = await det.detect(bmp);
            if (!(found && found.length)) found = await det.detect(barcodeInvertedCanvas(bmp, bmp.width, bmp.height, false));
            if (!(found && found.length)) found = await det.detect(barcodeInvertedCanvas(bmp, bmp.width, bmp.height, true));
            if (found && found.length) code = found[0].rawValue;
        } else {
            const Z = await loadZXing();
            const url = URL.createObjectURL(file);
            try { code = (await new Z.BrowserMultiFormatReader().decodeFromImageUrl(url)).getText(); }
            finally { URL.revokeObjectURL(url); }
        }
        if (code) barcodeFound(code, true); else setBarcodeStatus('لم أجد باركوداً في الصورة. جرّب صورة أقرب أو اكتب الرقم.', true);
    } catch (err) {
        setBarcodeStatus('لم أستطع قراءة الباركود من الصورة. اكتب الرقم يدوياً.', true);
    } finally {
        input.value = '';
    }
}

function submitManualBarcode() {
    const v = (document.getElementById('bcManual') || {}).value;
    if (!cleanBarcode(v)) { setBarcodeStatus('اكتب رقم الباركود.', true); return; }
    barcodeFound(v, true);
}

// ---- GS1 (DataMatrix/GS1-128 على علب الأدوية): (01)GTIN (17)انتهاء (10)دفعة (21)رقم تسلسلي لكل علبة ----
function parseGS1(raw) {
    let s = String(raw || '').replace(/^\]d2|^\]C1|^\]Q3/, '');
    if (s.includes('(')) { const m = {}; s.replace(/\((\d{2,4})\)([^(]*)/g, (_, k, v) => { m[k] = v.replace(/[\x00-\x1f]/g, ''); }); if (!m['01']) return null; return { gtin: m['01'].slice(0, 14), batch: m['10'] || '', exp: gs1Exp(m['17']), serial: m['21'] || '' }; }
    if (!/^01\d{14}/.test(s)) return null;
    const out = { gtin: s.slice(2, 16), batch: '', exp: '', serial: '' };
    let i = 16; const fixed = { '11': 6, '12': 6, '13': 6, '15': 6, '16': 6, '17': 6, '20': 2 };
    while (i < s.length) {
        const ai = s.substr(i, 2);
        if (ai === '10' || ai === '21') { let j = i + 2; while (j < s.length && s[j] !== '\x1d') j++; const v = s.slice(i + 2, j); if (ai === '10') out.batch = v; else out.serial = v; i = j + 1; }
        else if (fixed[ai]) { if (ai === '17') out.exp = gs1Exp(s.substr(i + 2, 6)); i += 2 + fixed[ai]; }
        else break;
    }
    return out;
}
function gs1Exp(v) { const m = /^(\d{2})(\d{2})/.exec(v || ''); return m && +m[2] >= 1 && +m[2] <= 12 ? '20' + m[1] + '-' + m[2] : ''; }
function barcodeKeys(code) {   // مفاتيح مطابقة: النص كاملاً، GTIN، ونواة الرقم (تتجاوز اختلاف EAN-13/GTIN-14)
    const keys = new Set(), c = cleanBarcode(code);
    if (!c) return keys;
    keys.add(c);
    const g = parseGS1(c);
    const d = g ? g.gtin : (/^\d{8,14}$/.test(c) ? c : '');
    if (g) keys.add(g.gtin);
    let core = '';
    if (d.length === 14) core = d.slice(1, 13); else if (d.length === 13) core = d.slice(0, 12); else if (d.length === 12) core = '0' + d.slice(0, 11);
    if (core) keys.add('core:' + core);
    return keys;
}
function barcodesOf(p) {   // كل باركودات الصنف (الأول هو الأساسي)
    const set = [];
    [p && p.barcode].concat(Array.isArray(p && p.barcodes) ? p.barcodes : []).forEach(b => { const c = cleanBarcode(b); if (c && !set.includes(c)) set.push(c); });
    return set;
}
function findByBarcode(code) {
    const ck = barcodeKeys(code);
    if (!ck.size) return undefined;
    return products.find(p => barcodesOf(p).some(b => { for (const k of barcodeKeys(b)) if (ck.has(k)) return true; return false; }));
}
// ---- قائمة الباركودات في نموذج الصنف ----
let formBarcodes = [];
function renderBarcodeChips() {
    const box = document.getElementById('fBarcodeChips');
    if (!box) return;
    box.innerHTML = formBarcodes.map((b, i) => `<span class="bc-chip" dir="ltr" title="${escapeHtml(b)}"><span class="bc-t">${i === 0 ? '★ ' : ''}${escapeHtml(b.length > 18 ? b.slice(0, 9) + '…' + b.slice(-6) : b)}</span><button type="button" aria-label="حذف" onclick="removeFormBarcode(${i})">✕</button></span>`).join('');
}
function removeFormBarcode(i) { formBarcodes.splice(i, 1); renderBarcodeChips(); }
async function addFormBarcode(code, fromScan) {
    const f = document.getElementById('fBarcode');
    const c = cleanBarcode(code !== undefined ? code : (f ? f.value : ''));
    if (!c) return;
    if (formBarcodes.includes(c)) { if (f) f.value = ''; return; }
    const dup = findByBarcode(c);
    const editId = parseInt((document.getElementById('editId') || {}).value, 10);
    if (dup && dup.id !== editId) {
        await Swal.fire({ icon: 'warning', title: 'الباركود مستعمل', html: `هذا الباركود مسجّل للصنف: <b dir="ltr">${escapeHtml(dup.name)}</b>`, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        return;
    }
    formBarcodes.push(c); if (f) f.value = '';
    renderBarcodeChips();
    if (fromScan) { try { Swal.fire({ icon: 'success', title: 'أُضيف الباركود (' + formBarcodes.length + ')', toast: true, position: 'top', showConfirmButton: false, timer: 1200 }); } catch (e) { /* تجاهل */ } }
}

// ---------- باركود غير معروف: صنف جديد أو ربطه بمادة موجودة (يمكن ربط أكثر من باركود بنفس المادة) ----------
let bcAttach = { code: '', after: null, list: [] };
async function offerUnknownBarcode(code, after, opts) {
    opts = opts || {};
    if (!can('newItem')) { Swal.fire({ icon: 'info', title: 'باركود غير مسجّل', html: `<div dir="ltr" style="font-weight:800;margin-bottom:6px">${escapeHtml(code)}</div><div style="font-size:.9rem">لا يوجد صنف بهذا الباركود في المخزن.</div>`, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }   // صلاحية إضافة صنف أو ربط باركود
    const r = await Swal.fire({
        icon: 'question', title: 'باركود غير مسجّل',
        html: `<div dir="ltr" style="font-weight:800; margin-bottom:6px;">${escapeHtml(code)}</div><div style="font-size:0.9rem;">لا يوجد صنف بهذا الباركود. ماذا تريد؟</div>`,
        showCancelButton: true, showDenyButton: true, confirmButtonText: '🔗 إضافته لمادة موجودة', denyButtonText: '➕ صنف جديد', cancelButtonText: 'إغلاق',
        confirmButtonColor: '#0f1c38', denyButtonColor: '#047857'
    });
    if (r.isConfirmed) openAttachBarcodePicker(code, after);
    else if (r.isDenied) { if (opts.onNew) opts.onNew(code); else if (typeof catPrice === 'function') catPrice(0, { bc: cleanBarcode(code) }, p2 => { if (after) after(p2); }); else { openFormModal(); formBarcodes = [cleanBarcode(code)]; renderBarcodeChips(); } }
}
function bcpRowHtml(p) {
    const img = p.img ? `<img src="${escapeHtml(p.img)}" alt="" loading="lazy" onerror="this.replaceWith(Object.assign(document.createElement('span'),{textContent:'💊'}))">` : '<span>💊</span>';
    const n = barcodesOf(p).length, inS = isInStock(p);
    const meta = [p.brand, fixMetaOrder(p.meta || '')].filter(Boolean).join(' · ');
    return `<button type="button" class="bcp-row" onclick="attachBarcodePick(${p.id})">
        <span class="bcp-img">${img}</span>
        <span class="bcp-txt"><b dir="ltr">${escapeHtml(p.name)}</b>${(typeof dispForm === 'function' && dispForm(p)) ? `<small class="bcp-form" dir="ltr">${escapeHtml(dispForm(p))}</small>` : ''}<small dir="ltr">${escapeHtml(meta)}</small>
            <span class="bcp-tags"><i class="${inS ? 'ok' : 'no'}">${inS ? 'متوفر ' + stockLabel(p) : 'غير متوفر'}</i><i>${n ? '🏷️ ' + n + (n === 1 ? ' باركود' : ' باركودات') : 'بدون باركود'}</i></span></span>
        <span class="bcp-go">ربط</span></button>`;
}
function openAttachBarcodePicker(code, after) {
    bcAttach = { code, after, list: [] };
    Swal.fire({
        title: 'ربط الباركود بمادة', showConfirmButton: false, showCancelButton: true, cancelButtonText: 'إلغاء', width: 'min(94vw, 480px)',
        customClass: { popup: 'bcp-popup', title: 'bcp-title', cancelButton: 'bcp-cancel' },
        html: `<div class="bcp-code" dir="ltr"><span>▦</span>${escapeHtml(code)}</div>
            <div class="bcp-search"><span>🔍</span><input id="bcAttSearch" placeholder="اكتب اسم الدواء..." autocomplete="off"></div>
            <div id="bcAttRes" class="bcp-res"><div class="bcp-hint">ابحث عن المادة التي يعود لها هذا الباركود، وسيُضاف إليها (يمكنك ربط أكثر من باركود بنفس المادة).</div></div>`,
        didOpen: () => {
            const inp = document.getElementById('bcAttSearch'), box = document.getElementById('bcAttRes'); if (!inp) return;
            inp.focus();
            inp.addEventListener('input', () => {
                const qn = normSearch(inp.value);
                if (!qn) { box.innerHTML = '<div class="bcp-hint">ابحث عن المادة التي يعود لها هذا الباركود.</div>'; return; }
                const toks = qn.split(' ');
                const list = products.map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
                box.innerHTML = list.length ? list.map(bcpRowHtml).join('') : '<div class="bcp-hint">لا توجد نتائج مطابقة</div><button type="button" class="cat-add big" onclick="bcpNewItem()">➕ صنف جديد بهذا الباركود</button>';
            });
        }
    });
}
function bcpNewItem() {   // لا توجد مادة مطابقة: صنف جديد بالباركود (والاسم المكتوب إن وُجد)
    const inp = document.getElementById('bcAttSearch'), name = inp ? inp.value.trim() : '', code = bcAttach.code, after = bcAttach.after;
    try { Swal.close(); } catch (e) { /* تجاهل */ }
    if (typeof catPrice === 'function') catPrice(0, { bc: cleanBarcode(code), name }, p2 => { if (after) after(p2); });
    else { openFormModal(); formBarcodes = [cleanBarcode(code)]; renderBarcodeChips(); }
}
async function attachBarcodePick(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    const code = bcAttach.code, after = bcAttach.after;
    try { Swal.close(); } catch (e) { /* تجاهل */ }
    const old = { barcodes: p.barcodes, barcode: p.barcode };
    const list = barcodesOf(p); if (!list.includes(code)) list.push(code);
    p.barcodes = list; p.barcode = list[0];
    renderAll();
    const ok = await saveProductsDelta([{ p, dq: 0, dl: 0 }]);
    if (!ok) { p.barcodes = old.barcodes; p.barcode = old.barcode; renderAll(); return; }
    logAction('edit', p, [{ f: 'باركود', from: '', to: code }]);
    Swal.fire({ icon: 'success', title: 'رُبط الباركود بـ ' + p.name, text: 'عدد باركودات المادة: ' + list.length, toast: true, position: 'bottom', showConfirmButton: false, timer: 2500 });
    if (typeof after === 'function') after(p);
}

// من شريط البحث: امسح باركوداً لفتح الصنف
function scanBarcodeToSearch() {
    openBarcodeScanner(async (code) => {
        const p = findByBarcode(code);
        if (p) { openSheet(p.id); return; }
        if (document.body.classList.contains('admin-mode')) {
            offerUnknownBarcode(code, p2 => openSheet(p2.id));
        } else {
            Swal.fire({ icon: 'info', title: 'لم يتم العثور على الصنف', text: 'هذا الباركود غير موجود في قائمتنا. اسأل الصيدلي.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
        }
    });
}

// من نموذج الصنف: امسح باركوداً لتعبئة الحقل
function scanBarcodeToForm() {
    openBarcodeScanner(code => addFormBarcode(code, true), { keep: true });   // الكاميرا تبقى مفتوحة لمسح أكثر من باركود للمادة
}

// ---------------- تثبيت التطبيق ----------------
let deferredInstall = null;
const LS_INSTALL_DISMISSED = 'diwanInstallDismissed';

function isStandalone() {
    return (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) || window.navigator.standalone === true;
}

function showInstallBanner() {
    const b = document.getElementById('installBanner');
    if (!b || isStandalone()) return;
    try { if (localStorage.getItem(LS_INSTALL_DISMISSED)) return; } catch (e) { /* تجاهل */ }
    b.style.display = 'flex';
}

function dismissInstallBanner() {
    const b = document.getElementById('installBanner');
    if (b) b.style.display = 'none';
    try { localStorage.setItem(LS_INSTALL_DISMISSED, '1'); } catch (e) { /* تجاهل */ }
}

async function installApp() {
    if (deferredInstall) {
        const r = await Swal.fire({
            title: 'تثبيت صيدلية الديوان', showCancelButton: true, confirmButtonText: 'تثبيت الآن', cancelButtonText: 'ليس الآن', confirmButtonColor: '#0f1c38',
            html: `<div style="text-align:center"><img src="icon.jpg" alt="" style="width:76px;height:76px;border-radius:20px;box-shadow:0 6px 18px rgba(15,28,56,.25);margin-bottom:10px"><div style="font-size:.92rem;line-height:1.9;color:#475569">يعمل كتطبيق مستقل بدون شريط المتصفح، ويفتح أسرع من شاشتك الرئيسية.<br><small>سيطلب منك المتصفح تأكيداً أخيراً بعد الضغط.</small></div></div>`
        });
        if (!r.isConfirmed) return;
        deferredInstall.prompt();
        try { await deferredInstall.userChoice; } catch (e) { /* تجاهل */ }
        deferredInstall = null;
        dismissInstallBanner();
        return;
    }
    const ios = /iPhone|iPad|iPod/i.test(navigator.userAgent);
    Swal.fire({
        icon: 'info', title: 'تثبيت التطبيق',
        html: `<div style="font-size:0.92rem; line-height:1.9; text-align:right;">${isStandalone() ? 'التطبيق مثبّت ويعمل بالفعل ✅' : ios
            ? 'في Safari: اضغط زر المشاركة <b>⬆️</b> ثم اختر <b>«إضافة إلى الشاشة الرئيسية»</b>.'
            : 'من قائمة المتصفح (⋮) اختر <b>«تثبيت التطبيق»</b> أو <b>«إضافة إلى الشاشة الرئيسية»</b>.'}</div>`,
        confirmButtonText: 'حسناً', confirmButtonColor: '#0f1c38'
    });
}

window.addEventListener('beforeinstallprompt', (e) => { e.preventDefault(); deferredInstall = e; showInstallBanner(); });
window.addEventListener('appinstalled', () => { deferredInstall = null; dismissInstallBanner(); });

// ============================================================================
// 18. المظهر: وضع داكن (يتبع النظام افتراضياً) وأيقونات موحّدة
// ============================================================================
// المظهر: نهاري ثابت (أُلغي الوضع الداكن)
function currentTheme() { return 'light'; }
function applyTheme() {
    document.documentElement.setAttribute('data-theme', 'light');
    const meta = document.querySelector('meta[name="theme-color"]'); if (meta) meta.setAttribute('content', '#0f1c38');
}

const svgIcon = (p) => `<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${p}</svg>`;
const ICONS = {
    user: svgIcon('<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7"/>'),
    lock: svgIcon('<rect x="5" y="11" width="14" height="10" rx="2.5"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>'),
    bell: svgIcon('<path d="M6 9a6 6 0 0 1 12 0c0 5 2 6 2 7H4c0-1 2-2 2-7z"/><path d="M10 20a2 2 0 0 0 4 0"/>'),
    gear: svgIcon('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>'),
    plus: svgIcon('<path d="M12 5v14M5 12h14"/>'),
    folder: svgIcon('<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'),
    chevD: svgIcon('<path d="M6 9l6 6 6-6"/>'),
    pencil: svgIcon('<path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4z"/><path d="M13.5 6.5l4 4"/>'),
    trash: svgIcon('<path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3"/>'),
    list: svgIcon('<rect x="5" y="3" width="14" height="18" rx="2.5"/><path d="M9 8h6M9 12h6M9 16h4"/>'),
    moon: svgIcon('<path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z"/>'),
    sun: svgIcon('<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>')
};

function initIcons() {
    const map = { authBtn: ICONS.user, bellIco: ICONS.bell, gearBtn: ICONS.gear, addBtn: ICONS.plus, invBtn: ICONS.list };
    Object.keys(map).forEach(id => { const el = document.getElementById(id); if (el) el.innerHTML = map[id]; });
    applyTheme(currentTheme());
}
initIcons();


// ============================================================================
// حماية بيانات المخزون: نقل الكمية والصلاحية إلى مجموعة خاصة بالصيدلي
// ============================================================================
function publicStockLeakCount() { return cloudPub.filter(d => STOCK_FIELDS.some(f => f in d)).length; }
async function migrateStockPrivate() {
    if (!cloudReady()) { Swal.fire({ icon: 'error', title: 'سجّل دخول الصيدلي أولاً', confirmButtonColor: '#0f1c38' }); return; }
    if (!requireOnline()) return;
    const leak = publicStockLeakCount();
    if (!leak) { await Swal.fire({ icon: 'info', title: 'المخزون محمي مسبقاً', text: 'لا توجد كميات ظاهرة للعامة، فلا حاجة إلى النقل. (إعادة الكتابة الكاملة قد تُلغي مبيعات الأجهزة الأخرى.)', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const r = await Swal.fire({
        icon: 'question', title: 'حماية بيانات المخزون',
        html: `سيتم نقل <b>الكمية وحد التنبيه وتواريخ الصلاحية</b> إلى مجموعة خاصة بك فقط، ويبقى الزبون يرى «متوفر / غير متوفر» فقط.<br><br>عدد الأصناف التي ما زالت كمياتها ظاهرة للعامة: <b>${leak}</b> من ${products.length}.<br><small>تُنشأ نسخة احتياطية سحابية قبل البدء.</small>`,
        showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'ابدأ الآن', cancelButtonText: 'إلغاء'
    });
    if (!r.isConfirmed) return;
    try {
        const ok = await createCloudBackup(true);
        if (!ok) { await Swal.fire({ icon: 'error', title: 'تعذر إنشاء النسخة الاحتياطية', text: 'لن نبدأ النقل بدون نسخة احتياطية. تأكد من قواعد Firestore ثم أعد المحاولة.', confirmButtonColor: '#0f1c38' }); return; }
        const saved = await saveProductsBatch(products.slice());
        if (saved) await Swal.fire({ icon: 'success', title: 'تمت الحماية', text: 'صارت الكميات والصلاحيات خاصة بك. تحقق أن الأصناف ما زالت تظهر بشكل سليم.', confirmButtonColor: '#0f1c38' });
    } catch (e) {
        Swal.fire({ icon: 'error', title: 'تعذر إكمال النقل', text: (e && e.message) || '', confirmButtonColor: '#0f1c38' });
    }
}


// ============================================================================
// البيع بالتجزئة: عدد الأجزاء في العبوة + حجم الجزء + سعر الجزء
// المخزون = عبوات كاملة (qty) + أجزاء مفتوحة من عبوة (loose)
// ============================================================================
function subCountOf(p) { const n = parseInt(p && p.subCount); return n > 1 ? n : 0; }
function hasRetail(p) { return subCountOf(p) > 1; }
// حجم الجزء: رقم (مثل 8 حبات بالشريط) أو نص قديم (Strip). للأسماء نعرض القيمة كما هي، وللوحدات («3 جزء») نستعمل كلمة «جزء» إن كانت القيمة رقماً.
function subSizeOf(p) { return (p && p.subType) || 'جزء'; }
function subTypeOf(p) { const v = subSizeOf(p); return /^\d+(\.\d+)?$/.test(String(v).trim()) ? 'جزء' : v; }
// حجم الجزء التلقائي = عدد حبات العبوة ÷ عدد الأجزاء (يُعاد النص أو '' إن لم يتوفر قسمة صحيحة)
function partSizeCalc(meta, cnt) {
    const dg = x => String(x == null ? '' : x).replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d));   // أرقام عربية/فارسية → لاتينية
    cnt = parseInt(dg(cnt)) || 0; if (cnt < 2) return '';
    const t = dg(meta).trim();
    // رقم واحد فقط في العبوة (مثل 16 أو 30 Tablet أو Strip 10 أو x10) وليس تركيزاً أو حجماً (mg, ml, %, /) أو أكثر من رقم
    if (!t || /(?:\d\s*(?:mg|mcg|µg|ml|g|iu|%|cm|mm|l|kg)\b|[\/%+×*])/i.test(t) || /\d\s*x\s*\d/i.test(t)) return '';
    const nums = t.match(/\d+/g); if (!nums || nums.length !== 1) return '';
    const n = parseInt(nums[0]);
    return n >= cnt && n % cnt === 0 ? String(n / cnt) : '';
}
// تطبيع المادة: حجم الجزء يُحسب تلقائياً إن كان فارغاً أو نصاً قديماً (Strip...) وكان ممكناً حسابه. يعيد true إن تغيّر.
function partNorm(p) {
    if (!p || !hasRetail(p)) return false;
    const cur = String(p.subType || '').trim(); if (/^\d+(\.\d+)?$/.test(cur)) return false;
    const v = partSizeCalc(p.meta, p.subCount); if (!v || cur === v) return false;
    p.subType = v; return true;
}
// نافذة التسعير السريع / تبويب الإدخال السريع: يملأ #qpSt من العبوة ÷ عدد الأجزاء إن لم يختر المستخدم قيمة بنفسه
function qpAutoSize(meta) {
    const sel = document.getElementById('qpSt'), sc = document.getElementById('qpSc'); if (!sel || !sc) return;
    if (!sel.dataset.fx) { sel.dataset.fx = '1'; sel.addEventListener('change', () => { sel.dataset.auto = ''; sel.dataset.manual = '1'; }); }
    if (sel.dataset.manual === '1') return;
    const v = partSizeCalc(meta, sc.value);
    if (!v) { if (sel.dataset.auto === '1') { sel.dataset.auto = ''; } return; }
    sel.value = v; sel.dataset.auto = '1';
}
function partAutoSize() {
    const sel = document.getElementById('fSubType'), mt = document.getElementById('fMeta'), sc = document.getElementById('fSubCount');
    if (!sel || !mt || !sc) return;
    if (!sel.dataset.fx) { sel.dataset.fx = '1'; sel.addEventListener('change', () => { sel.dataset.auto = ''; }); }
    if (!mt.dataset.fxAuto) { mt.dataset.fxAuto = '1'; mt.addEventListener('input', partAutoSize); }
    const v = partSizeCalc(mt.value, sc.value);
    if (!v) { if (sel.dataset.auto === '1' && sel.value) { renderSubTypeSelect(''); sel.dataset.auto = ''; } return; }   // لا يبقى حجم قديم محسوب لعدد سابق
    if (sel.value && sel.dataset.auto !== '1') return;
    renderSubTypeSelect(v); sel.dataset.auto = '1';
}
function subPriceOf(p) {
    const sp = parseFloat(p && p.subPrice);
    if (sp > 0) return sp;
    return hasRetail(p) ? Math.round((parseFloat(p.price) || 0) / subCountOf(p)) : 0;
}
function totalParts(p) { return (parseInt(p.qty) || 0) * subCountOf(p) + (parseInt(p.loose) || 0); }
// يحسب المخزون بعد بيع كمية: unit = 'pack' عبوات كاملة، أو 'part' أجزاء (يفتح عبوة عند الحاجة)
function stockAfterSale(p, n, unit) {
    const qty = parseInt(p.qty) || 0, loose = parseInt(p.loose) || 0, sc = subCountOf(p);
    n = Math.max(0, parseFloat(n) || 0);
    if (unit === 'part' && sc) {
        const left = Math.max(0, qty * sc + loose - n);
        return { qty: Math.floor(left / sc), loose: left % sc };
    }
    return { qty: Math.max(0, qty - n), loose };
}
// أولوية البيع للمواد المتجزئة: pack (علبة أولاً) | part (جزء أولاً) | packOnly | partOnly
function sellMode(p) { const m = p && hasRetail(p) ? (p.sellPri || 'pack') : 'pack'; return ['pack', 'part', 'packOnly', 'partOnly'].includes(m) ? m : 'pack'; }
// «العلبة أولاً» ينتقل تلقائياً إلى الجزء حين تنفد العبوات الكاملة ويبقى أجزاء فقط، ويعود للعلبة بمجرد دخول وارد يزيد العبوات (بلا حالة مخزّنة)
const sellAutoPart = p => !!p && hasRetail(p) && sellMode(p) === 'pack' && (parseInt(p.qty) || 0) <= 0 && (parseInt(p.loose) || 0) > 0;
function sellDefUnit(p) { const m = sellMode(p); return m === 'part' || m === 'partOnly' || sellAutoPart(p) ? 'part' : 'pack'; }
function sellLocked(p) { const m = sellMode(p); return m === 'packOnly' || m === 'partOnly'; }
function stockLabel(p) {
    const q = parseInt(p.qty) || 0, l = parseInt(p.loose) || 0;
    if (hasRetail(p) && l > 0) return `${q} عبوة + ${l} ${subTypeOf(p)}`;
    return String(q);
}
function renderSubTypeSelect(selected) {
    const sel = document.getElementById('fSubType');
    if (!sel) return;
    if (sel.tagName === 'INPUT') { sel.value = selected || ''; return; }   // حجم الجزء حقل حر يُملأ تلقائياً
    const list = subTypes.slice();
    if (selected && !list.includes(selected)) list.push(selected);
    sel.innerHTML = '<option value="">— اختر حجم الجزء —</option>' + list.map(t => `<option value="${escapeHtml(t)}">${escapeHtml(t)}</option>`).join('');
    sel.value = selected || '';
}
async function addSubType() {
    const r = await Swal.fire({ title: 'حجم جزء جديد', input: 'text', inputPlaceholder: 'مثال: 8 أو Sachet', showCancelButton: true, confirmButtonText: 'إضافة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
    const v = r && r.value ? String(r.value).trim() : '';
    if (!v) return;
    if (!subTypes.some(t => t.toLowerCase() === v.toLowerCase())) { subTypes.push(v); saveLocal(); pushToCloud(true); }
    renderSubTypeSelect(v);
}
// إدارة أنواع الجزء (داخل نافذة الأقسام والتصنيف): تغيير الاسم (يشمل كل المواد) أو الحذف (إن لم يُستخدم)
function renderPartManager() {
    const box = document.getElementById('partListManager'); if (!box) return;
    const used = t => products.filter(p => p.subType === t).length;
    box.innerHTML = subTypes.length ? subTypes.map((t, i) => `
        <div class="manager-item">
            <span class="tm-go" onclick="taxMembers('part',${i})" role="button" tabindex="0"><span dir="ltr">${escapeHtml(t)}</span> <small style="color:var(--text-sub)">${used(t)} مادة</small></span>
            <div style="display:flex; gap:6px;">
                <button class="icon-btn mi-edit" aria-label="تعديل الاسم" onclick="renameSubType(${i})">✏️<span class="mi-t"> تعديل الاسم</span></button>
                <button class="icon-btn mi-del" aria-label="حذف" style="background:#fee2e2; color:#b91c1c; border-color:#fecaca;" onclick="deleteSubType(${i})">🗑️</button>
            </div>
        </div>`).join('') : '<p class="set-hint">لا توجد أنواع.</p>';
}
async function addSubTypeInline() {
    const inp = document.getElementById('newPartInput'); const v = inp ? inp.value.trim() : '';
    if (!v) return;
    if (subTypes.some(t => t.toLowerCase() === v.toLowerCase())) { Swal.fire({ icon: 'info', title: 'النوع موجود مسبقاً', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    subTypes.push(v); inp.value = ''; saveLocal(); pushToCloud(true); renderSubTypeSelect(); renderPartManager();
}
async function deleteSubType(i) {
    const old = subTypes[i], n = products.filter(p => p.subType === old).length;
    if (n) { Swal.fire({ icon: 'warning', title: 'لا يمكن الحذف', text: 'النوع مستخدم في ' + n + ' مادة. غيّر اسمه أو غيّر نوع تلك المواد أولاً.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const c = await Swal.fire({ icon: 'warning', title: 'حذف حجم الجزء؟', text: old, showCancelButton: true, confirmButtonText: 'نعم، احذف', cancelButtonText: 'رجوع', confirmButtonColor: '#b91c1c' });
    if (c.isConfirmed) { subTypes.splice(i, 1); saveLocal(); pushToCloud(true); renderSubTypeSelect(); renderPartManager(); }
}
async function renameSubType(i) {
    const old = subTypes[i], n = products.filter(p => p.subType === old).length;
    const r = await Swal.fire({ title: 'تغيير اسم حجم الجزء', input: 'text', inputValue: old, showCancelButton: true, confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', text: n ? 'سيتغيّر الاسم في ' + n + ' مادة.' : '' });
    const v = r && r.value ? String(r.value).trim() : '';
    if (!v || v === old) return;
    const dup = subTypes.findIndex((t, k) => k !== i && t.toLowerCase() === v.toLowerCase());
    const hit = products.filter(p => p.subType === old);
    if (dup >= 0) subTypes.splice(i, 1); else subTypes[i] = v;
    const target = dup >= 0 ? subTypes[dup > i ? dup - 1 : dup] : v;
    hit.forEach(p => { p.subType = target; });
    saveLocal();
    if (hit.length && typeof saveProductsPub === 'function') await saveProductsPub(hit); else pushToCloud(true);
    renderSubTypeSelect(target); renderAll(); renderPartManager();
    Swal.fire({ icon: 'success', title: 'تم تغيير الاسم', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
}
function manageSubTypes() { openCategoryManager(); setTimeout(() => { if (typeof shOpen === 'function') shOpen('tax', 'parts'); }, 50); }
// سعر الجزء التلقائي = سعر العبوة ÷ عدد الأجزاء مقرّباً للأعلى لأقرب 250 دينار
const SUB_ROUND = 250;
function subPriceCalc(price, cnt) { price = parseFloat(price) || 0; cnt = parseInt(cnt) || 0; return cnt > 1 && price > 0 ? Math.ceil(price / cnt / SUB_ROUND) * SUB_ROUND : 0; }
// علامة «السعر اليدوي للجزء» تحمل سعر العبوة وقت كتابته (رقماً): إن تغيّر سعر العبوة بعدها يعود سعر الجزء للحساب التلقائي.
// true = علامة قديمة بلا سعر مرجعي (تبقى يدوية). يعيد undefined إن لم تُسجَّل علامة (مواد قديمة: يُحكم بالمقارنة).
function subManualState(p) {
    if (!p) return false;
    const m = p.subManual;
    if (m === true) return true;
    if (typeof m === 'number' && m > 0) return m === (parseFloat(p.price) || 0);
    return m === undefined || m === null ? undefined : false;
}
function subManualNorm(p) {   // عند الحفظ: تغيّر سعر العبوة ← سعر الجزء يُحسب من جديد
    if (!p || typeof p.subManual !== 'number' || !(p.subManual > 0)) return false;
    if (p.subManual === (parseFloat(p.price) || 0)) return false;
    p.subManual = false;
    if (hasRetail(p)) p.subPrice = subPriceCalc(p.price, subCountOf(p));
    return true;
}
function retailAutoPrice(fromPrice) {
    try { partAutoSize(); } catch (e) { /* تجاهل */ }
    const sp = document.getElementById('fSubPrice'), cnt = parseInt(document.getElementById('fSubCount').value) || 0;
    if (!sp) return;
    const price = parseFloat(document.getElementById('fPrice').value) || 0;
    if (fromPrice === true && sp.dataset.manual === '1' && price !== (parseFloat(sp.dataset.bp) || 0)) sp.dataset.manual = '';   // تغيّر سعر العبوة: يرجع الحساب التلقائي
    sp.dataset.bp = String(price);
    if (sp.dataset.manual === '1') return;
    sp.value = cnt > 1 && price > 0 ? subPriceCalc(price, cnt) : '';
}
function fillRetailForm(p) {
    const cnt = document.getElementById('fSubCount'); if (!cnt) return;
    cnt.value = p && subCountOf(p) ? subCountOf(p) : '';
    renderSubTypeSelect(p && p.subType);
    { const st0 = document.getElementById('fSubType'); if (st0) st0.dataset.auto = (p && p.subType && partSizeCalc(p.meta, p.subCount) === String(p.subType).trim()) ? '1' : ''; }   // الحجم المحفوظ إن كان هو الحساب التلقائي نفسه يبقى تلقائياً فيتبع تغيير العدد
    { const sv = document.getElementById('fSellPri'); if (sv) sv.value = (p && p.sellPri) || 'pack'; }
    const sp = document.getElementById('fSubPrice');
    const auto = p && hasRetail(p) && (Math.round((parseFloat(p.price) || 0) / subCountOf(p)) === (parseFloat(p.subPrice) || 0) || subPriceCalc(p.price, subCountOf(p)) === (parseFloat(p.subPrice) || 0));
    const ms = subManualState(p), man = !!(p && parseFloat(p.subPrice) > 0 && (ms !== undefined ? ms : !auto));
    sp.dataset.bp = String(p ? (parseFloat(p.price) || 0) : 0);   // العلامة المحفوظة تحسم (يدوي ولو ساوى الحساب القديم)
    sp.dataset.manual = man ? '1' : '';
    sp.value = p && parseFloat(p.subPrice) ? p.subPrice : '';
    document.getElementById('fLoose').value = p && p.loose ? p.loose : 0;
    try { partAutoSize(); } catch (e) { /* تجاهل */ }
    if (p && hasRetail(p) && !sp.value) retailAutoPrice();
    else if (p && hasRetail(p) && typeof p.subManual === 'number' && !man) sp.value = subPriceCalc(p.price, subCountOf(p)) || sp.value;   // تغيّر سعر العبوة بعد كتابة اليدوي
    else if (auto && !man) sp.value = subPriceCalc(p.price, subCountOf(p)) || sp.value;   // قيمة تلقائية قديمة ← تُحدَّث للتقريب الجديد
}
function readRetailForm() {
    const cnt = parseInt(document.getElementById('fSubCount').value) || 0;
    if (cnt < 2) return { subCount: 0, subType: '', subPrice: 0, subManual: false, loose: 0, sellPri: '' };
    const price = parseFloat(document.getElementById('fPrice').value) || 0;
    const sp = parseFloat(document.getElementById('fSubPrice').value);
    return {
        subCount: cnt,
        subType: document.getElementById('fSubType').value || '',
        sellPri: (document.getElementById('fSellPri') || {}).value || 'pack',
        subPrice: sp > 0 ? sp : subPriceCalc(price, cnt),
        subManual: (sp > 0 && (document.getElementById('fSubPrice').dataset.manual === '1' || sp !== subPriceCalc(price, cnt))) ? (price > 0 ? price : true) : false,
        loose: Math.min(Math.max(parseInt(document.getElementById('fLoose').value) || 0, 0), cnt - 1)
    };
}

function formNormLoose() {   // أجزاء مفتوحة ≥ عدد أجزاء العبوة → تتحول لعلب كاملة تلقائياً
    const sc = parseInt((document.getElementById('fSubCount') || {}).value) || 0, lo = document.getElementById('fLoose'), qt = document.getElementById('fQty');
    if (!lo || !qt || sc < 2) return;
    const n = normCount({ subCount: sc }, parseInt(qt.value) || 0, parseInt(lo.value) || 0);
    qt.value = n.q; lo.value = n.l;
}
function fmtMoney(n) { return fmtNum(n); }

// ============================================================================
// تنقّل الجوال: سحب النافذة للأسفل لإغلاقها، وزر الرجوع لا يُخرج من التطبيق بدون تأكيد
// ============================================================================
(function setupMobileNav() {
    // 1) سحب النوافذ السفلية للأسفل
    function swipeClose(sheetId, closeFn, zone) {
        const sh = document.getElementById(sheetId); if (!sh || !sh.addEventListener) return;
        let y0 = 0, dy = 0, track = false;
        sh.addEventListener('touchstart', e => {
            if (e.touches.length !== 1) { track = false; return; }
            let atTop = sh.scrollTop <= 2;   // أي عنصر داخلي قابل للتمرير وغير موجود في أعلاه يمنع سحب الإغلاق
            for (let n = e.target; atTop && n && n !== sh && n.nodeType === 1; n = n.parentNode) { if (n.scrollTop > 2 && n.scrollHeight > n.clientHeight) atTop = false; }
            track = atTop && (!zone || e.touches[0].clientY - sh.getBoundingClientRect().top <= zone); y0 = e.touches[0].clientY; dy = 0;
        }, { passive: true });
        sh.addEventListener('touchmove', e => {
            if (!track) return;
            dy = e.touches[0].clientY - y0;
            if (dy > 0) {
                if (e.cancelable) e.preventDefault();          // يمنع «السحب للتحديث» في المتصفح
                sh.style.transition = 'none'; sh.style.transform = 'translateY(' + dy + 'px)';
            } else if (dy < 0) { track = false; sh.style.transition = ''; sh.style.transform = ''; }
        }, { passive: false });
        const end = () => {
            if (!track) return; track = false;
            sh.style.transition = '';
            if (dy > 90) { closeFn(); sh.style.transform = ''; }
            else sh.style.transform = '';
            dy = 0;
        };
        sh.addEventListener('touchend', end, { passive: true });
        sh.addEventListener('touchcancel', end, { passive: true });
    }
    const cc = document.querySelector && document.querySelector('#catModal .modal-card'); if (cc && cc.addEventListener) { cc.id = cc.id || 'catCard'; swipeClose(cc.id, () => closeCategoryManager(), 90); }
    swipeClose('bottomSheet', () => closeSheet());
    swipeClose('filterSheet', () => closeFilterSheet());
    const fc = document.querySelector && document.querySelector('#formModal .modal-card'); if (fc && fc.addEventListener) { fc.id = fc.id || 'formCard'; swipeClose(fc.id, () => requestCloseForm()); }

    // 2) زر الرجوع (أسلوب التطبيقات الاحترافية):
    //   - عند الشاشة الرئيسية بلا أي نافذة: لا نعترض الرجوع إطلاقاً، فيخرج التطبيق طبيعياً (قاعدة Android).
    //   - عند فتح نافذة/شاشة داخلية: نضيف إدخالات حارسة بعدد الطبقات المفتوحة (+ هامش)، ونزيلها عند العودة للرئيسية.
    //   - الرجوع يغلق الأعلى فقط، وبعد آخر طبقة يخرج التطبيق.
    // الإدخالات تُضاف داخل لمسة المستخدم فقط (المتصفح يتجاهل ما يُضاف بدونها)؛ لذلك نزامنها بعد كل لمسة.
    let exiting = false, syncing = 0, pendG = null, pendAt = 0;   // pendG: رقم الإدخال المتوقع بعد إزالة الإدخالات الزائدة بأمرنا (قد يصل الحدث متأخراً بعد 500ms على الأجهزة البطيئة فيُحسب رجوعاً خاطئاً)
    try { history.replaceState({ g: 0 }, ''); } catch (e) { return; }
    const GMAX = 14, SLACK = 2, gcur = () => (history.state && history.state.g) || 0;
    const vis = id => { const e = document.getElementById(id); return !!e && e.style.display && e.style.display !== 'none'; };
    // سجلّ الطبقات: كل طبقة تُغلق بدالّتها الأصلية (لا إخفاء مباشر)، ونختار الأعلى فعلياً بحسب z-index (وعند التساوي بترتيب القائمة)
    const LAYERS = [
        ['helpHub', () => vis('helpHub'), () => helpBack()],
        ['waOv', () => vis('waOv'), () => { if (window.WA) WA.close(); }],
        ['ssOv', () => !!document.getElementById('ssOv'), () => { if (typeof ssClose === 'function') ssClose(); else document.getElementById('ssOv').remove(); }],
        ['barcodeModal', () => vis('barcodeModal'), () => { if (Date.now() - bcOpenedAt < 1200) return; closeBarcodeScanner('back'); }],
        ['reportViewer', () => !!document.getElementById('reportViewer'), () => closeReport()],
        ['zoomModal', () => vis('zoomModal'), () => { document.getElementById('zoomModal').style.display = 'none'; }],
        ['spModal', () => vis('spModal'), () => { if (typeof spClose === 'function') spClose(); else document.getElementById('spModal').style.display = 'none'; }],
        ['dataHub', () => vis('dataHub'), () => dhBack()],
        ['taxRv', () => vis('taxRv'), () => taxRvClose()],
        ['inventoryModal', () => vis('inventoryModal'), () => closeInventory()],
        ['ingModal', () => vis('ingModal'), () => closeIngredientModal()],
        ['missModal', () => vis('missModal'), () => closeMissModal()],
        ['expiryModal', () => vis('expiryModal'), () => closeExpiryModal()],
        ['formModal', () => vis('formModal'), () => requestCloseForm()],
        ['rxHub', () => vis('rxHub'), () => { if (typeof rxCurId !== 'undefined' && rxCurId) rxBack(); else rxClose(); }],
        ['cuOv', () => vis('cuOv'), () => { if (typeof cuBack === 'function') cuBack(); else cuClose(); }],
        ['exOv', () => vis('exOv'), () => exClose()],
        ['syncView', () => !!window.__syncTop, () => syncTopClose()],
        ['lbOv', () => vis('lbOv'), () => { if (typeof lbBack === 'function') lbBack(); }],
        ['ndcOv', () => vis('ndcOv'), () => ndcClose()],
        ['ndOv', () => vis('ndOv'), () => { if (typeof ndBack === 'function') ndBack(); else ndClose(); }],
        ['fuLnOv', () => vis('fuLnOv'), () => fuLnClose()],
        ['fuDetOv', () => vis('fuDetOv'), () => fuDetClose()],
        ['fuOv', () => vis('fuOv'), () => { if (typeof fuBack === 'function') fuBack(); else fuClose(); }],
        ['cnOv', () => vis('cnOv'), () => { if (typeof cnBack === 'function') cnBack(); else cnClose(); }],
        ['posOv', () => vis('posOv'), () => { if (typeof posClose === 'function') posClose(); }],
        ['p2Ov', () => vis('p2Ov'), () => { if (typeof p2Back === 'function') p2Back(); else if (typeof p2Close === 'function') p2Close(); }],
        ['docHub', () => vis('docHub'), () => docClose()],
        ['drHub', () => vis('drHub'), () => drClose()],
        ['qiPanel', () => vis('qiPanel') && typeof qiAbandon === 'function', () => qiAbandon()],
        ['lgOv', () => !!document.querySelector('.lg-ov') && [...document.querySelectorAll('.lg-ov')].some(e => e.style.display && e.style.display !== 'none'), () => { const lg = [...document.querySelectorAll('.lg-ov')].find(e => e.style.display && e.style.display !== 'none'); if (lg.id === 'lgRet' && typeof lgrClose === 'function') lgrClose(); else if (lg.id === 'lgX' && typeof lgxClose === 'function') lgxClose(); else lg.style.display = 'none'; }],
        ['scanView', () => vis('scanView'), () => scBack()],
        ['usersScr', () => vis('usersScr'), () => shScreenClose('usersScr')],
        ['userFormScr', () => vis('userFormScr'), () => { if (typeof usBack === 'function') usBack(); else shScreenClose('userFormScr'); }],
        ['trashScr', () => vis('trashScr'), () => shScreenClose('trashScr')],
        ['cloudScr', () => vis('cloudScr'), () => shScreenClose('cloudScr')],
        ['catModal', () => vis('catModal'), () => { if (typeof shCur !== 'undefined' && shCur) shHome(true); else closeCategoryManager(); }],
        ['loginModal', () => vis('loginModal'), () => closeLoginModal()],
        ['sortSheetWrap', () => { const e = document.getElementById('sortSheetWrap'); return !!e && e.classList.contains('open'); }, () => closeSortSheet()],
        ['hmWrap', () => { const e = document.getElementById('hmWrap'); return !!e && e.classList.contains('open'); }, () => { if (window.hdMoreClose) hdMoreClose(); }],
        ['hsWrap', () => { const e = document.getElementById('hsWrap'); return !!e && e.classList.contains('open'); }, () => { if (window.hdSearchClose) hdSearchClose(); }],
        ['bottomSheet', () => { const sb = document.getElementById('sheetBackdrop'); return !!sb && sb.classList.contains('open'); }, () => closeSheet()],
        ['filterSheet', () => { const fs = document.getElementById('filterSheet'); return !!fs && fs.classList.contains('open'); }, () => closeFilterSheet()]
    ];
    const LAYER_EL = { lgOv: () => document.querySelector('.lg-ov'), bottomSheet: () => document.getElementById('bottomSheet'), filterSheet: () => document.getElementById('filterSheet') };
    const layerEl = id => (LAYER_EL[id] ? LAYER_EL[id]() : document.getElementById(id));
    function layerZ(id) { const e = layerEl(id); if (!e) return 0; let z = parseInt(getComputedStyle(e).zIndex, 10); z = isNaN(z) ? 0 : z; if (e.classList && e.classList.contains('in-settings')) z += 100000; return z; }   // الشاشة المفتوحة داخل الإعدادات تُغلق أولاً قبل الإعدادات نفسها
    const swalLive = () => { try { if (!(window.Swal && Swal.isVisible && Swal.isVisible())) return false; const p = Swal.getPopup(); return !(p && (p.classList.contains('swal2-toast') || p.classList.contains('swal2-hide'))); } catch (e) { return false; } };   // نافذة تُغلق (حركة الإخفاء) لا تُحسب طبقة
    function closeTopLayer() {
        if (window.__pxBack && window.__pxBack()) return true;   // نافذة إتمام البيع
        if (swalLive()) { if (Swal.isLoading && Swal.isLoading()) return true; Swal.close(); return true; }   // أثناء تحميل داخل نافذة: نتجاهل الرجوع
        let best = null;
        LAYERS.forEach(([id, on, close], i) => { let ok = false; try { ok = on(); } catch (e) { ok = false; } if (!ok) return; const z = layerZ(id), el = layerEl(id); if (!best || z > best.z || (z === best.z && el && best.el && (best.el.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING))) best = { z, el, close }; });   // عند تساوي z يعلو العنصر الأحدث في الصفحة
        if (best) { try { best.close(); } catch (e) { /* تجاهل */ } return true; }
        const any = [...document.querySelectorAll('.modal-overlay')].find(e => getComputedStyle(e).display !== 'none');
        if (any) { any.style.display = 'none'; return true; }
        return false;
    }
    function backView() {
        if (!(IS_ADMIN_PAGE && typeof currentView !== 'undefined' && !['home', 'login', 'splash'].includes(currentView))) return false;
        if (currentView === 'bill' && typeof bill !== 'undefined' && bill && bill.editing) {   // فاتورة قيد التعديل: لا نخرج بصمت، نسأل أولاً
            (async () => { let ok = false; try { ok = await askSure('إلغاء التعديل؟', 'ستضيع كل التغييرات غير المحفوظة على هذه الفاتورة.', 'إلغاء التعديل'); } catch (e) { /* تجاهل */ } if (!ok) return; try { cancelInvoiceEditNow(); } catch (e) { /* تجاهل */ } const prev = (window.__viewStack || []).pop(); if (prev && String(prev)[0] === '@' && window.__reopenEntry && window.__reopenEntry(prev)) return; window.__navBack = true; try { showView(prev && prev !== currentView ? prev : 'home'); } finally { window.__navBack = false; } })();
            return true;
        }
        const prev = (window.__viewStack || []).pop();
        if (prev && String(prev)[0] === '@' && window.__reopenEntry && window.__reopenEntry(prev)) return true;   // العودة إلى نافذة كانت مفتوحة (مثل شاشة البيع)
        window.__navBack = true; try { showView(prev && prev !== currentView ? prev : 'home'); } finally { window.__navBack = false; }
        return true;
    }
    function depthNow() {
        let d = 0;
        LAYERS.forEach(([id, on]) => { try { if (on()) d++; } catch (e) { /* تجاهل */ } });
        if (swalLive()) d++;
        try { if (IS_ADMIN_PAGE && typeof currentView !== 'undefined' && !['home', 'login', 'splash'].includes(currentView)) d += 1 + (window.__viewStack || []).length + (window.__tabDepth ? window.__tabDepth() : 0); } catch (e) { /* تجاهل */ }
        return d;
    }
    function syncGuards(noGrow) {
        if (exiting || syncing) return;
        try {
            const d = depthNow(), t = d > 0 ? Math.min(GMAX, d + SLACK) : 0, g = gcur();
            if (g < t) { if (noGrow === true) return;   // الإدخالات المضافة بلا لمسة يتجاهلها المتصفح فيقفز الرجوع فوقها: لا نزيد بعد رجوع
                 for (let i = g + 1; i <= t; i++) history.pushState({ g: i }, ''); }
            else if (g > t) { syncing++; pendG = t; pendAt = Date.now(); history.go(-(g - t)); setTimeout(() => { syncing = Math.max(0, syncing - 1); }, 500); }
        } catch (e) { /* تجاهل */ }
    }
    const syncSoon = () => { [0, 120, 450].forEach(ms => setTimeout(syncGuards, ms)); };
    ['touchend', 'pointerup', 'click', 'keydown'].forEach(t => window.addEventListener(t, syncSoon, { passive: true, capture: true }));
    // يغلق كل الطبقات المفتوحة بالتسلسل (وتتوقف عند أول تأكيد أو طبقة ترفض الإغلاق)
    window.__closeAllLayers = () => {
        for (let i = 0; i < 10; i++) {
            if (swalLive()) return false;
            const d0 = depthNow() - ((IS_ADMIN_PAGE && typeof currentView !== 'undefined' && !['home', 'login', 'splash'].includes(currentView)) ? 1 + (window.__viewStack || []).length + (window.__tabDepth ? window.__tabDepth() : 0) : 0);
            if (d0 <= 0) return true;
            if (!closeTopLayer()) return true;
            if (swalLive()) return false;
        }
        return false;
    };
    window.__syncBackGuards = syncGuards; window.__backDepth = depthNow;
    // معالجة الرجوع من زر الهاتف في تطبيق الأندرويد (لا تعتمد على سجل المتصفح): ترجع true إن أُغلقت طبقة أو رُجع خطوة
    window.__handleBack = () => {
        let r = false; try { r = !!(closeTopLayer() || (window.__tabBack && window.__tabBack()) || backView()); } catch (e) { r = false; }
        if (r) { setTimeout(() => syncGuards(true), 0); setTimeout(() => { try { if (window.__shReturn) window.__shReturn('back'); } catch (e) { /* تجاهل */ } }, 60); }
        return r;
    };
    window.addEventListener('popstate', () => {
        if (exiting || syncing) return;
        if (pendG !== null) { const mine = gcur() === pendG && Date.now() - pendAt < 10000; if (mine || Date.now() - pendAt >= 10000) pendG = null; if (mine) return; }   // حدث الإزالة التلقائية المتأخر: لا يُعدّ رجوعاً
        if (closeTopLayer() || (window.__tabBack && window.__tabBack()) || backView()) { setTimeout(() => syncGuards(true), 0); setTimeout(() => { try { if (window.__shReturn) window.__shReturn('back'); } catch (e) { /* تجاهل */ } }, 60); return; }
        // لا شيء يُغلق: نخرج من التطبيق (نتجاوز ما بقي من الإدخالات الحارسة)
        exiting = true;
        try { window.close(); } catch (e) { /* تجاهل */ }
        try { history.go(-(gcur() + 1)); } catch (e) { /* تجاهل */ }
    });
})();

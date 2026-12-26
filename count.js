// =====================================================================
// الجرد: زر واحد يضم كل ما يخص الجرد. قوائم جرد بمجموعات (رفوف)، إدخال سريع (باركود/اسم)، سطر للعلبة وسطر للجزء،
// الأعداد المدخلة تُحدّث المخزن مباشرة (يمكن إيقافه لكل قائمة) وتجعل المادة «مجرودة»، طباعة (مع الأعداد أو فارغة) وتصدير Excel.
// =====================================================================
const CN_LS = 'diwanCountLists';
let cnScr = 'hub', cnLists = [], cnCur = null, cnSel = new Set(), cnDd = false, cnTarget = '', cnQueue = Promise.resolve(), cnSaveT = null, cnOpenFlag = false, cnFound = [];
// خريطة مؤقتة للمواد (معرّف ← مادة) وأول سطر لكل مادة أثناء الرسم فقط: تحذف البحث الخطي المتكرر لكل سطر
let cnPM = null, cnPF = null;
const cnP = id => cnPM ? cnPM.get(id) : products.find(x => x.id === id);
function cnWithMaps(f) {
    if (cnPM) return f();
    cnPM = new Map(products.map(p => [p.id, p])); cnPF = new Map(); if (cnCur) cnCur.rows.forEach(r => { if (!cnPF.has(r.pid)) cnPF.set(r.pid, r); });
    try { return f(); } finally { cnPM = null; cnPF = null; }
}
const cnEsc = s => escapeHtml(String(s == null ? '' : s));
const cnId = () => 'c' + Date.now().toString(36) + Math.random().toString(36).slice(2, 5);
const cnInt = v => parseInt(v) || 0;
const cnNum = v => { const n = parseFloat(v); return n >= 0 ? n : 0; };
function cnAllowed() { return userRole === 'owner' || can('invList'); }

// ---------- التخزين (محلي + سحابة) ----------
// سجل التغييرات التلقائية للعدد المجرود (اتباع المخزن/الدمج السحابي): مادة، قبل، بعد، أثر القيمة، السبب. محلي فقط ومحدود بـ200 سجل
const CN_AL = 'diwanCnAutoLog'; let cnAlMem = null, cnAlT = null;
function cnAlGet() { if (!cnAlMem) { try { cnAlMem = JSON.parse(lsGet(CN_AL)) || []; } catch (e) { cnAlMem = []; } } return cnAlMem; }
function cnAlAdd(arr) {
    if (!arr || !arr.length) return;
    const a = cnAlGet(); a.unshift(...arr); if (a.length > 200) a.length = 200;
    clearTimeout(cnAlT); cnAlT = setTimeout(() => { try { lsSet(CN_AL, JSON.stringify(cnAlMem)); } catch (e) { /* تجاهل */ } }, 800);
}
const cnStale = () => typeof stockReady !== 'undefined' && !stockReady;   // المخزن لم تصله أول لقطة بعد
let cnWasStale = false;
function cnFollowAll() { try { cnWithMaps(() => cnFollow(cnCur)); } catch (e) { /* تجاهل */ } }
const cnAlWhy = w => w === 'merge' ? 'دمج من جهاز آخر' : w === 'auto' ? 'سطر أُضيف تلقائياً' : 'تحديث المخزن';
function cnAlHtml(l) {
    const a = cnAlGet().filter(x => x.lid === l.id).slice(0, 15); if (!a.length) return '';
    const sum = a.reduce((t, x) => t + (+x.v || 0), 0), sg = v => (v < 0 ? '−' : v > 0 ? '+' : '') + fmtNum(Math.abs(v));
    return `<details class="cn-al"><summary>آخر التغييرات التلقائية (${a.length}) · الأثر ${sg(sum)}</summary>` + a.map(x => `<div class="cn-alr"><span>${cnEsc(new Date(x.t).toLocaleString('en-GB'))}</span><b>${cnEsc(x.nm || '')}</b><span>${x.w === 'merge' ? cnEsc(cnAlWhy(x.w)) + ' (' + fmtNum(x.n || 0) + ' سطر)' : cnEsc(String(x.a === '' ? '—' : x.a)) + ' ← ' + cnEsc(String(x.b)) + ' · ' + sg(+x.v || 0) + ' · ' + cnEsc(cnAlWhy(x.w))}</span></div>`).join('') + '</details>';
}
function cnLocal() { try { return JSON.parse(lsGet(CN_LS)) || []; } catch (e) { return []; } }
function cnStoreLocal() { lsSet(CN_LS, JSON.stringify(cnLists)); }
function cnSort() { cnLists.sort((a, b) => String(b.date || '').localeCompare(String(a.date || '')) || String(b.createdTs || '').localeCompare(String(a.createdTs || ''))); }
async function cnLoad() {
    cnLists = cnLocal();
    if (cloudReady() && navigator.onLine) {
        try {
            const r1 = await cloudDelta('cn', 'pharmacy_counts', cnLists.length > 0, 3, 24, c => c.limit(500)); if (!r1) throw { skip: 1 };
            const snap = r1.snap, m = new Map(cnLists.map(x => [x.id, x])), pushes = [];
            snap.forEach(d => { const x = d.data(); if (!x || !x.id) return; const l = m.get(x.id); if (!l) { m.set(x.id, x); return; } const g = cnMergeList(l, x); m.set(x.id, g.list); if (g.changed) pushes.push(g.list); });
            cnLists = [...m.values()]; cnStoreLocal(); lsSet('diwanCnLoadedAt', String(Date.now()));
            pushes.forEach(l => cnPush(l));   // أسطر أضافها جهاز آخر فاندمجت: تُرفع النسخة المدموجة
        } catch (e) { /* القواعد غير مضافة، أو لا حاجة للقراءة الآن */ }
    }
    cnSort();
}
// دمج نسختين من القائمة نفسها (جهازان عدّلاها): الأحدث أساساً، وتُضاف إليه أسطر النسخة الأقدم التي لا وجود لها فيه
// (غير محذوفة فيه ولا مكررة المادة/الوحدة ولا لمادة محذوفة)، فلا يضيع ما أدخله الجهاز الآخر
function cnMergeList(loc, cl) {
    const newer = String(cl.upd || '') > String(loc.upd || ''), base = newer ? cl : loc, other = newer ? loc : cl;
    const have = new Set((base.rows || []).map(r => r.id)), trash = new Set((base.trash || []).map(r => r.id)), pu = new Set((base.rows || []).map(r => r.pid + '|' + r.unit));
    const add = (other.rows || []).filter(r => r && r.id && !have.has(r.id) && !trash.has(r.id) && !pu.has(r.pid + '|' + r.unit) && products.some(p => p.id === r.pid));
    if (!add.length) return { list: base, changed: false };
    try { cnAlAdd([{ t: new Date().toISOString(), lid: base.id, ln: base.name || '', nm: base.name || '', w: 'merge', n: add.length, v: Math.round(add.reduce((t, r) => t + cnNum(r.cnt) * cnNum(r.price), 0)) }]); } catch (e) { /* تجاهل */ }
    return { list: Object.assign({}, base, { rows: (base.rows || []).concat(add), upd: new Date().toISOString() }), changed: true };
}
function cnTouch() {
    if (!cnCur) return;
    cnCur.upd = new Date().toISOString(); cnStoreLocal();
    clearTimeout(cnSaveT); cnSaveT = setTimeout(cnPush, 800);
}
const cnBigWarned = new Set();
async function cnPush(list) {
    list = list || cnCur; if (!list) return;
    // وثيقة Firestore حدها نحو 1 ميغابايت: القائمة الضخمة لا تُرفع، فنُنبّه المستخدم ليقسمها بدل الفشل الصامت
    try { if (JSON.stringify(list).length > 900000 && !cnBigWarned.has(list.id)) { cnBigWarned.add(list.id); Swal.fire({ icon: 'warning', title: 'قائمة الجرد كبيرة جداً', text: 'قائمة «' + list.name + '» اقتربت من الحد الأقصى للحفظ في السحابة. أنشئ قائمة جديدة للمواد الباقية حتى لا يتوقف رفعها.', confirmButtonText: 'حسناً' }); } } catch (e) { /* تجاهل */ }
    if (cloudReady()) { try { await fsSet(db.collection('pharmacy_counts').doc(list.id), list); } catch (e) { lsSet('diwanNeedsPush', '1'); } }
}
const cnGroupName = (l, gid) => { const g = (l.groups || []).find(x => x.id === gid); return g ? g.name : 'بدون مجموعة'; };
const cnRowTotal = r => (r.cnt === '' || r.cnt == null) ? null : cnNum(r.cnt) * cnNum(r.price);

// ---------- طرق احتساب قيمة الجرد ----------
// cur: كما هو (العلبة بسعر العلبة والجزء بسعر الجزء) • parts: تحويل العلب إلى أجزاء للمواد ذات الأجزاء • prio: التحويل لمن أولويته جزء فقط
function cnPartPrio(p) { const m = sellMode(p); return m === 'part' || m === 'partOnly'; }
function cnValRow(r, mode, blank) {   // يعيد {unit,cnt,price,total} أو null إن لم يُعدّ السطر؛ blank: الوحدة والسعر بحسب الطريقة دون عدد
    if (!blank && (r.cnt === '' || r.cnt == null)) return null;
    const p = cnP(r.pid), n = cnNum(r.cnt);
    if (p && r.unit === 'pack' && hasRetail(p) && (mode === 'parts' || (mode === 'prio' && cnPartPrio(p)))) {
        const q = n * subCountOf(p), pr = subPriceOf(p);
        return { unit: 'part', cnt: q, price: pr, total: q * pr, conv: true };
    }
    const pr = cnNum(r.price); return { unit: r.unit, cnt: n, price: pr, total: n * pr };
}
// عرض الأسطر للطباعة/Excel: العلب المحوَّلة إلى أجزاء تُدمج مع سطر أجزاء المادة نفسها فيصير للمادة سطر واحد
function cnView(rows, mode, blank) {
    const out = [], by = new Map(), conv = new Set();
    rows.forEach(r => { const v = cnValRow(r, mode, blank); if (v && v.conv) conv.add(r.pid); });
    rows.forEach(r => {
        const v = cnValRow(r, mode, blank);
        if (v && v.unit === 'part' && conv.has(r.pid)) {
            const e = by.get(r.pid);
            if (e) { e.v = { ...e.v, cnt: e.v.cnt + v.cnt, total: e.v.total + v.total }; e.v.price = e.v.cnt ? Math.round(e.v.total / e.v.cnt) : e.v.price; return; }
            const ne = { r, v: { ...v } }; by.set(r.pid, ne); out.push(ne); return;
        }
        out.push({ r, v });
    });
    return out;
}
const cnValSum = (rows, mode) => rows.reduce((a, r) => { const v = cnValRow(r, mode); return a + (v ? v.total : 0); }, 0);
// اتباع العدد المجرود للمخزن محلياً (بلا كتابة سحابية): الشاشات التي تعرض القوائم دون فتحها تقرأ أعداداً محدَّثة لحظياً
let cnLocT = null;
function cnFollowLocal(l) {
    if (!l || l === cnCur || !(l.rows || []).length) return;
    const keep = cnCur; cnCur = null;
    try {
        const ch = cnWithMaps(() => cnFollow(l)); let pc = false;
        if (!l.frozen) cnWithMaps(() => l.rows.forEach(r => { if (r.pe && l.apply === false) return; const p = cnP(r.pid); if (!p) return; const v = cnDefPrice(p, r.unit) || ''; if (String(r.price) !== String(v)) { r.price = v === '' ? '' : String(v); pc = true; } }));   // قائمة غير مفتوحة: أسعارها تتبع المخزن أيضاً (ما لم يُعدَّل السعر يدوياً)
        if (ch.length || pc) { clearTimeout(cnLocT); cnLocT = setTimeout(cnStoreLocal, 600); }
    } catch (e) { /* تجاهل */ } finally { cnCur = keep; }
}
function cnStatus(l) {
    cnFollowLocal(l);
    const pids = [...new Set(l.rows.map(r => r.pid))].filter(id => products.some(p => p.id === id));
    const cnted = pids.filter(id => l.rows.some(r => r.pid === id && r.cnt !== '' && r.cnt != null)).length;
    return { total: pids.length, counted: cnted, left: pids.length - cnted, cur: cnValSum(l.rows, 'cur'), parts: cnValSum(l.rows, 'parts'), prio: cnValSum(l.rows, 'prio') };
}
const cnStOpen = { st: false, mk: false };   // لوحتا حالة الجرد والربح: مطويتان افتراضياً، وتبقى الحالة التي اختارها المستخدم أثناء الجلسة
function cnStTog(k, v) { cnStOpen[k] = !!v; }
function cnStatusHtml(l) {
    const s = cnStatus(l); if (cnStale()) cnWasStale = true;
    return `<details class="cn-stat cn-fold" ${cnStOpen.st ? 'open' : ''} ontoggle="cnStTog('st', this.open)"><summary><b>📊 حالة الجرد</b>${ICONS.chevD}</summary><div class="cn-stb${cnStale() ? ' cn-stale' : ''}"><div class="cn-stg"><span>تم جرده<b>${s.counted}</b></span><span ${s.left ? `class="cn-stgb" onclick="cnLeft('${l.id}')" role="button"` : ''}>لم يُجرد<b>${s.left}${s.left ? ' ‹' : ''}</b></span></div>
        <div class="cn-stl"><span>مبلغ الجرد الحالي</span><b>${fmtNum(s.cur)}</b></div>
        <div class="cn-stl"><span>بعد التحويل إلى أجزاء</span><b>${fmtNum(s.parts)}</b></div>
        <div class="cn-stl"><span>حسب أولوية العلبة أو الجزء</span><b>${fmtNum(s.prio)}</b></div>${l.frozen ? '<small class="cn-stn">الأعداد مثبّتة منذ ' + cnEsc(fmtDateDMY(l.frozenAt) || '') + ' ولا تتبع المخزن.</small>' : ''}${cnStale() ? '<small class="cn-stn cn-wait">جارٍ تحديث المخزن من السحابة، وقد تتغير المبالغ بعد اكتماله.</small>' : ''}${cnAlHtml(l)}</div></details>`;
}
// لوحة نسبة الإضافة على الكلفة وهامش الربح (على سعر البيع) للمواد المجرودة (للمالك فقط لأنها تعتمد على سعر الشراء)
function cnMkPanelHtml() {
    if (userRole !== 'owner' || typeof exMkStats !== 'function' || typeof exIsMin !== 'function') return '';
    const live = products.filter(p => !p.arch && ((parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0)), cnt = live.filter(p => p.counted === true);
    const S = exMkStats(cnt), M = exMkStats(cnt.filter(exIsMin)), F = exMkStats(cnt.filter(p => !exIsMin(p))), nMin = cnt.filter(exIsMin).length;
    const pc = v => (Math.round(v * 1000) / 10) + '%', mg = w => w / (1 + w);
    const row = (a, X) => `<div class="cn-stl cn-st3"><span>${a}</span><b>${X.n ? pc(X.w) : '—'}</b><b>${X.n ? pc(mg(X.w)) : '—'}</b></div>`;
    return `<details class="cn-stat cn-fold" ${cnStOpen.mk ? 'open' : ''} ontoggle="cnStTog('mk', this.open)"><summary><b>📈 الربح للمواد المجرودة</b>${ICONS.chevD}</summary><div class="cn-stb">
        <div class="cn-stg"><span>مجرودة<b>${fmtNum(cnt.length)}</b></span><span ${live.length - cnt.length ? `class="cn-stgb" onclick="cnUncList()" role="button"` : ''}>غير مجرودة<b>${fmtNum(live.length - cnt.length)}${live.length - cnt.length ? ' ‹' : ''}</b></span></div>
        <div class="cn-stl cn-st3 cn-sth"><span></span><b>إضافة على الكلفة</b><b>هامش على البيع</b></div>
        ${row('العام', S)}${row('التسعيرة الوزارية', M)}${row('بقية الطرق', F)}
        <div class="cn-stl"><span>نسبة المسعّرة وزارياً (بالعدد)</span><b>${cnt.length ? pc(nMin / cnt.length) : '—'}</b></div>
        <div class="cn-stl"><span>نسبتها بقيمة المخزون</span><b>${S.n && S.sale ? pc(M.sale / S.sale) : '—'}</b></div>
        <small class="cn-stn">مجرودة: مادة موجودة بالمخزن سبق جردها وعُلّمت «مجرودة».<br>غير مجرودة: مادة موجودة بالمخزن لم يُجرد لها عدد بعد.<br>المواد الموجودة بالمخزن فقط، والقيم مرجّحة بالقيمة.<br>الإضافة على الكلفة = (البيع − الشراء) ÷ الشراء.<br>الهامش على البيع = (البيع − الشراء) ÷ البيع.<br>تُستثنى المجرودة بلا سعر شراء (${fmtNum(cnt.length - S.n)}).</small></div></details>`;
}
function cnSum(rows) { return rows.reduce((s, r) => s + (cnRowTotal(r) || 0), 0); }

// ---------- القائمة الرئيسية للجرد ----------
function cnHub() {
    if (!cnAllowed() && !can('stockEdit')) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'لا تملك صلاحية الجرد.', confirmButtonColor: '#0f1c38' }); return; }
    cnEnsureDom();
    const ov = document.getElementById('cnOv'); ov.style.display = 'flex'; document.documentElement.classList.add('lk'); document.body.classList.add('ov-open'); cnOpenFlag = true;
    if (cnLocal().some(l => (l.rows || []).length > CN_BIG * 2)) cnBusy('تحميل الجرد', async () => cnHubRender(), { heavy: true }); else cnHubRender();
}
function cnHubRender() {
    cnCur = null; cnScr = 'hub'; cnPendOpen = false;
    const own = userRole === 'owner', c = typeof scCfg === 'function' ? scCfg() : {};
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><b>📋 الجرد</b></div>
        <div class="cn-body"><div class="cn-hub">
        ${cnAllowed() && cnLocal().length ? (() => { const ls = cnLocal().sort((a, b) => String(b.date || '').localeCompare(String(a.date || '')) || String(b.createdTs || '').localeCompare(String(a.createdTs || ''))); return `<div class="cn-sthead"><small>${cnEsc(ls[0].name)}</small>${cnStatusHtml(ls[0])}</div>`; })() : ''}
        ${(() => { const m = cnMkPanelHtml(); return m ? `<div class="cn-sthead">${m}</div>` : ''; })()}
        ${cnAllowed() ? `<button type="button" class="cn-card" onclick="cnIndex()"><i>📋</i><span><b>قوائم الجرد</b><small>قوائم بمجموعات (رفوف)، إدخال سريع، طباعة وExcel. الأعداد تحدّث المخزن.</small></span></button>` : ''}
        ${cnAllowed() ? `<button type="button" class="cn-card" onclick="cnPending()"><i>🗃️</i><span><b>مواد لم تدخل قوائم الجرد</b><small>مواد المخزن غير الموجودة في أي قائمة: حذف، ضم، أو إضافة إلى قائمة جرد.</small></span></button>` : ''}
        ${own ? `<button type="button" class="cn-card" onclick="cnSnapOpen()"><i>${ICONS.folder}</i><span><b>لقطات المخزن</b><small>قيمة المخزن بالكلفة وبسعر البيع محفوظة بتاريخها (نهاية الشهر أو السنة)، لا تتغير بعد حفظها.</small></span></button>` : ''}
        ${can('stockEdit') ? `<button type="button" class="cn-card" onclick="cnLegacy()"><i>🧮</i><span><b>الجرد الشامل</b><small>جرد كل المواد دفعة واحدة (الطريقة السابقة).</small></span></button>` : ''}
        ${own ? `<div class="cn-card cn-set"><i>⚙️</i><span><b>الإعدادات</b>
            <label class="cn-sw"><input type="checkbox" ${setupMode ? 'checked' : ''} onchange="cnToggleSetup(this)"><span>وضع التأسيس (المواد غير المجرودة لا تتأثر بالحركة)</span></label>
            <label class="cn-sw"><input type="checkbox" ${c.posCount ? 'checked' : ''} onchange="posCountSet(this.checked)"><span>طلب جرد المادة عند أول بيع (شاشة البيع)</span></label>
            <button type="button" class="cn-new" onclick="cnStorageCheck()">فحص تخزين قوائم الجرد على الجهاز</button>
            <small>يُحدَّد من صفحة المستخدمين من يحق له الدخول إلى قوائم الجرد وتعديلها (الافتراضي: ممنوع).</small></span></div>` : ''}
        </div></div>`;
}
// المواد التي لم يُكتب لها عدد في القائمة (من صندوق «لم يُجرد»)
function cnLeft(id) {
    const l = cnLocal().find(x => x.id === id); if (!l) return;
    cnScr = 'left'; cnCur = null;
    const done = new Set(l.rows.filter(r => r.cnt !== '' && r.cnt != null).map(r => r.pid));
    const seen = new Set(), arr = [];
    l.rows.forEach(r => { if (done.has(r.pid) || seen.has(r.pid)) return; const p = cnP(r.pid); if (!p) return; seen.add(r.pid); arr.push({ r, p }); });
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnHubRender()" aria-label="رجوع">→</button><b>مواد لم يُجرد لها عدد</b><span>${fmtNum(arr.length)}</span></div>
        <div class="cn-body">${arr.map(({ r, p }) => `<div class="cn-prow"><div class="cn-nm"><b dir="ltr">${dispNameHtml(p)}</b><small>${cnEsc(cnGroupName(l, r.gid))} • بالمخزن: ${cnEsc(stockLabel(p))}</small></div><div class="cn-pb"><button type="button" class="cn-pa" onclick="cnLeftGo('${l.id}','${r.id}')">فتح المادة</button></div></div>`).join('') || '<div class="cn-empty">كل مواد القائمة مجرودة.</div>'}</div>`;
}
// المواد الموجودة بالمخزن ولم تُعلَّم «مجرودة» (التي يحسبها عدّاد لوحة الربح)
function cnUncList() {
    cnScr = 'unc'; cnCur = null;
    const arr = products.filter(p => !p.arch && ((parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0) && p.counted !== true).sort((a, b) => String(a.name || '').localeCompare(String(b.name || '')));
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnHubRender()" aria-label="رجوع">→</button><b>مواد غير مجرودة</b><span>${fmtNum(arr.length)}</span></div>
        <div class="cn-body">${arr.map(p => `<div class="cn-prow" role="button" onclick="cnUncOpen('${p.id}')"><div class="cn-nm"><b dir="ltr">${dispNameHtml(p)}</b><small>بالمخزن: ${cnEsc(stockLabel(p))}</small></div></div>`).join('') || '<div class="cn-empty">كل المواد الموجودة بالمخزن مجرودة.</div>'}</div>`;
}
// الضغط على مادة غير مجرودة يفتح بطاقة تعديلها (فيها قسم حالة الجرد)
function cnUncOpen(id) { const p = products.find(x => String(x.id) === String(id)); if (!p) return; cnClose(); try { openFormModal(p.id); } catch (e) { /* تجاهل */ } }   // المعرّف رقمي: لا نمرّر النص القادم من onclick
function cnLeftGo(lid, rid) { cnLists = cnLocal(); cnOpenList(lid); cnListRender(rid); }
function cnLegacy() { cnClose(); if (typeof cnOrigInventory === 'function') cnOrigInventory(); }
async function cnToggleSetup(el) { const on = el.checked; el.checked = !on; await toggleSetupMode(on); if (cnOpenFlag && !cnCur) cnHubRender(); }
// زر الرجوع (النظام): خطوة واحدة للخلف داخل شاشات الجرد
function cnBack() {
    if (cnDd && cnCur) { cnDd = false; cnDdRender(); return; }
    if (cnScr === 'list') { cnIndex(); return; }
    if (cnScr === 'index') { cnHubRender(); return; }
    if (cnScr === 'pend') { cnPendClose(); return; }
    if (cnScr === 'left' || cnScr === 'unc' || cnScr === 'snaps') { cnHubRender(); return; }
    if (cnScr === 'diff' || cnScr === 'var') { cnSnapRender(); return; }
    cnClose();
}
function cnClose() {
    const ov = document.getElementById('cnOv'); if (ov) ov.style.display = 'none';
    document.documentElement.classList.remove('lk'); document.body.classList.remove('ov-open'); cnOpenFlag = false; cnCur = null;
}
function cnEnsureDom() {
    if (document.getElementById('cnOv')) return;
    const d = document.createElement('div'); d.id = 'cnOv'; d.className = 'cn-ov no-print'; d.setAttribute('dir', 'rtl'); d.style.display = 'none';
    d.innerHTML = '<div class="cn-box" id="cnBox"></div>';
    document.body.appendChild(d);
}

// ---------- قائمة القوائم ----------
async function cnIndex() {
    cnLists = cnLocal(); cnSort(); cnIdxLoading = !cnLists.length; cnIndexRender();
    const before = JSON.stringify(cnLists.map(x => x.id + (x.upd || '')));
    try { await cnBusy('تحديث قوائم الجرد', cnLoad, { after: 400 }); } finally { cnIdxLoading = false; }
    if (!cnLists.length && cnOpenFlag && !cnCur && cnScr === 'index') cnIndexRender();
    if (cnOpenFlag && !cnCur && JSON.stringify(cnLists.map(x => x.id + (x.upd || ''))) !== before) cnIndexRender();
}
let cnIdxLoading = false;
function cnIndexRender() {
    cnCur = null; cnScr = 'index'; cnPendOpen = false;
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnHubRender()" aria-label="رجوع">→</button><b>قوائم الجرد</b><span></span></div>
        <div class="cn-body"><button type="button" class="cn-new" onclick="cnNewList()">➕ قائمة جرد جديدة</button>
        ${cnLists.map(l => `<div class="cn-li" onclick="cnOpen('${l.id}')"><div><b>${cnEsc(l.name)}</b><small>${cnEsc(fmtDateDMY(l.date))} • ${new Set((l.rows || []).map(r => r.pid)).size} مادة • ${(l.groups || []).length} مجموعة</small></div><div class="cn-lt">${fmtNum(cnSum(l.rows || []))}<small>د.ع</small></div></div>`).join('') || (cnIdxLoading ? '<div class="cn-empty">جارٍ تحميل القوائم من السحابة…</div>' : '<div class="cn-empty">لا توجد قوائم بعد.</div>')}</div>`;
}
async function cnNewList() {
    const r = await Swal.fire({ title: 'قائمة جرد جديدة', showCancelButton: true, confirmButtonText: 'إنشاء', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38',
        html: `<div class="sw-form"><label>اسم القائمة<input id="cnNm" class="swal2-input" placeholder="مثال: جرد نهاية 2026"></label><label>التاريخ<input id="cnDt" type="date" class="swal2-input" value="${todayLocalISO()}"></label></div>`,
        preConfirm: () => { const n = document.getElementById('cnNm').value.trim(); if (!n) { Swal.showValidationMessage('اكتب اسم القائمة'); return false; } return { n, d: document.getElementById('cnDt').value || todayLocalISO() }; } });
    if (!r.isConfirmed || !r.value) return;
    const l = { id: cnId(), name: r.value.n, date: r.value.d, groups: [], rows: [], apply: true, createdTs: new Date().toISOString(), by: typeof actorName === 'function' ? actorName() : '' };
    cnLists.unshift(l); cnCur = l; cnTouch(); cnPush(l); cnOpenList(l.id);
}
function cnOpenList(id) {
    const l = cnLists.find(x => x.id === id); if (!l) return;
    cnCur = l; cnSel = new Set(); cnDd = false; cnTarget = ''; cnFound = []; cnListRender();
    setTimeout(() => { const q = document.getElementById('cnQ'); if (q && !(window.matchMedia && matchMedia('(pointer: coarse)').matches)) q.focus(); }, 60);
}

// ---------- شريط التقدّم الموحّد (Prog) لكل ما فيه تحميل أو تأخير ----------
// heavy: عمل متزامن ثقيل (رسم/تصدير): يظهر الشريط فوراً ويُتاح له إطار ليُرسم قبل بدء العمل. غير ذلك (شبكة): يظهر فقط إن طال أكثر من after مللي ثانية فلا وميض للسريع.
async function cnBusy(title, work, o) {
    o = o || {};
    if (o.heavy) {
        if (o.heavy === 'if' && !o.cond) return work();
        const h = Prog.start(title, { text: o.text || 'جاري التحميل...' });
        await new Promise(r => requestAnimationFrame(() => setTimeout(r, 30)));
        try { const v = await work(); h.close(); return v; } catch (e) { h.fail('تعذرت العملية', e && e.message); throw e; }
    }
    let h = null; const t = setTimeout(() => { h = Prog.start(title, { text: o.text || 'جاري التحديث من السحابة...' }); }, o.after || 350);
    try { return await work(); } finally { clearTimeout(t); if (h) h.close(); }
}
const CN_JUMP = 120;   // فوق هذا العدد لا يُرسم كل ما قبل المادة المضافة
const CN_HUGE = 1500;   // الإضافة من البحث تُرسم أقل من 0.2 ث حتى بقوائم كبيرة؛ الشريط وحده يؤخّر (إطار + 30 م.ث) فلا يظهر إلا لقوائم ضخمة
const CN_BIG = 150;   // عدد الأسطر الذي يُظهر عنده الشريط للرسم الثقيل
async function cnOpen(id) { const l = cnLists.find(x => x.id === id); await cnBusy('فتح قائمة الجرد', () => cnOpenList(id), { heavy: 'if', cond: !!l && (l.rows || []).length > CN_BIG }); }

// ---------- نقل مواد بين المجموعات ----------
async function cnMovePick(what) {
    const l = cnCur; if (!l) return;
    const pids = typeof what === 'string' ? [...new Set(l.rows.filter(r => r.gid === what.slice(2)).map(r => r.pid))] : what;
    if (!pids.length) return;
    const cur = typeof what === 'string' ? what.slice(2) : (l.rows.find(r => r.pid === pids[0]) || {}).gid;
    const opts = { '': 'بدون مجموعة' }; l.groups.forEach(g => { opts[g.id] = g.name; });
    const r = await Swal.fire({ title: pids.length > 1 ? 'نقل ' + pids.length + ' مادة إلى مجموعة' : 'نقل المادة إلى مجموعة', input: 'select', inputOptions: opts, inputValue: cur || '', showCancelButton: true, confirmButtonText: 'نقل', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
    if (!r.isConfirmed) return;
    const to = r.value || '', n = l.rows.filter(x => pids.includes(x.pid) && x.gid !== to).length;
    if (!n) return;
    l.rows.forEach(x => { if (pids.includes(x.pid)) x.gid = to; });
    cnTouch(); cnListRender();
    Swal.fire({ icon: 'success', title: 'تم النقل إلى «' + cnGroupName(l, to) + '»', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 });
}

// ---------- المجموعات ----------
async function cnGroupAdd() {
    const r = await Swal.fire({ title: 'مجموعة جديدة', input: 'text', inputPlaceholder: 'مثال: رف الجلدية', showCancelButton: true, confirmButtonText: 'إضافة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', inputValidator: v => !String(v || '').trim() ? 'اكتب اسم المجموعة' : null });
    if (!r.isConfirmed) return;
    const g = { id: cnId(), name: String(r.value).trim() }; cnCur.groups.push(g); cnSel = new Set([g.id]); cnTarget = g.id; cnTouch(); cnListRender();
}
async function cnGroupEdit(gid) {
    const g = cnCur.groups.find(x => x.id === gid); if (!g) return;
    const r = await Swal.fire({ title: 'المجموعة', input: 'text', inputValue: g.name, showCancelButton: true, showDenyButton: true, confirmButtonText: 'حفظ الاسم', denyButtonText: 'حذف المجموعة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', denyButtonColor: '#b91c1c', inputValidator: v => !String(v || '').trim() ? 'اكتب اسم المجموعة' : null });
    if (r.isConfirmed) { g.name = String(r.value).trim(); cnTouch(); cnListRender(); }
    else if (r.isDenied) {
        const n = cnCur.rows.filter(x => x.gid === gid).length;
        if (!(await askSure('حذف المجموعة «' + g.name + '»؟', n ? 'ستنتقل مواد المجموعة (' + n + ') إلى «بدون مجموعة» ولا تُحذف.' : '', 'حذف'))) return;
        cnCur.rows.forEach(x => { if (x.gid === gid) x.gid = ''; }); cnCur.groups = cnCur.groups.filter(x => x.id !== gid);
        cnSel.delete(gid); if (cnTarget === gid) cnTarget = ''; cnTouch(); cnListRender();
    }
}
function cnInView(gid) { return cnSel.size === 0 || cnSel.has(gid === '' ? '_' : gid); }
function cnDdToggle() { cnDd = !cnDd; cnDdRender(); }
function cnDdPick(v) {   // اختيار مجموعة واحدة: تُغلق القائمة فوراً ثم تُرسم الأسطر في الإطار التالي بلا زر «تم»
    if (v === 'all') cnSel = new Set(); else { cnSel = new Set([v]); cnTarget = v === '_' ? '' : v; }
    cnDd = false; cnDdRender(); const bar = document.getElementById('cnBar'); if (bar) bar.innerHTML = cnBarHtml();
    const n = cnCur.rows.filter(r => cnInView(r.gid)).length;
    cnBusy('تحميل المجموعة', () => cnListRender(), { heavy: 'if', cond: n > CN_BIG });
}
async function cnGroupRename(gid) {   // تعديل الاسم فقط (الحذف زر مستقل في القائمة)
    const g = cnCur.groups.find(x => x.id === gid); if (!g) return;
    const r = await Swal.fire({ title: 'تعديل اسم المجموعة', input: 'text', inputValue: g.name, showCancelButton: true, confirmButtonText: 'حفظ الاسم', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', inputValidator: v => !String(v || '').trim() ? 'اكتب اسم المجموعة' : null });
    if (r.isConfirmed) { g.name = String(r.value).trim(); cnTouch(); cnListRender(); }
    cnDd = true; cnDdRender();
}
async function cnGroupDel(gid) {
    const g = cnCur.groups.find(x => x.id === gid); if (!g) return;
    const n = cnCur.rows.filter(x => x.gid === gid).length;
    if (!(await askSure('حذف المجموعة «' + g.name + '»؟', n ? 'ستنتقل مواد المجموعة (' + n + ') إلى «بدون مجموعة» ولا تُحذف.' : '', 'حذف'))) return;
    cnCur.rows.forEach(x => { if (x.gid === gid) x.gid = ''; }); cnCur.groups = cnCur.groups.filter(x => x.id !== gid);
    cnSel.delete(gid); if (cnTarget === gid) cnTarget = ''; cnTouch(); cnDd = true; cnListRender(); cnDdRender();
}
function cnDdLabel() { const l = cnCur; if (!cnSel.size) return 'كل المجموعات'; const n = [...cnSel].map(k => k === '_' ? 'بدون مجموعة' : cnGroupName(l, k)); return n.length > 2 ? n.length + ' مجموعات' : n.join('، '); }
function cnDdRender() {
    const box = document.getElementById('cnDd'); if (!box) return; const l = cnCur; if (!l) return;
    box.style.display = cnDd ? 'block' : 'none'; if (!cnDd) return;
    const q = (document.getElementById('cnDdQ') || {}).value || '', cn = new Map(); l.rows.forEach(r => cn.set(r.gid, (cn.get(r.gid) || 0) + 1));
    const has0 = cn.has(''), qn = q ? normSearch(q) : '';
    const items = [...l.groups.map(g => ({ k: g.id, n: g.name, c: cn.get(g.id) || 0 })), ...(has0 ? [{ k: '_', n: 'بدون مجموعة', c: cn.get('') }] : [])].filter(x => !qn || normSearch(x.n).includes(qn));
    box.innerHTML = `${l.groups.length > 6 ? `<input id="cnDdQ" type="search" placeholder="ابحث عن مجموعة" value="${cnEsc(q)}" oninput="cnDdRender()">` : ''}
        <div class="cn-dd-i ${cnSel.size === 0 ? 'on' : ''}" role="option" aria-selected="${cnSel.size === 0}" tabindex="0" onclick="cnDdPick('all')"><i class="cn-dd-tick" aria-hidden="true"></i><span>كل المجموعات</span><small>${l.rows.length}</small></div>
        ${items.map(x => `<div class="cn-dd-i ${cnSel.has(x.k) ? 'on' : ''}" role="option" aria-selected="${cnSel.has(x.k)}" tabindex="0" onclick="cnDdPick('${x.k}')"><i class="cn-dd-tick" aria-hidden="true"></i><span>${cnEsc(x.n)}</span><small>${x.c}</small>${x.k !== '_' ? `<button type="button" class="cn-dd-e" onclick="event.preventDefault();event.stopPropagation();cnGroupRename('${x.k}')" aria-label="تعديل اسم المجموعة" title="تعديل الاسم">${ICONS.pencil}</button><button type="button" class="cn-dd-x" onclick="event.preventDefault();event.stopPropagation();cnGroupDel('${x.k}')" aria-label="حذف المجموعة" title="حذف المجموعة">${ICONS.trash}</button>` : ''}</div>`).join('')}`;
    const i = document.getElementById('cnDdQ'); if (i && q) { i.focus(); i.setSelectionRange(q.length, q.length); }
}
// مزامنة: كل مادة فيها أجزاء يجب أن يكون لها سطر جزء بجانب سطر العلبة
// الترتيب: الأقدم إدخالاً أولاً (رقم 1)، وسطر الجزء يلي سطر علبته مباشرة
function cnNormalize(l) {
    { const seen = new Set(); let fx = false; l.rows.forEach(r => { if (!r.id || seen.has(r.id)) { r.id = cnId(); fx = true; } seen.add(r.id); }); if (fx) cnTouch(); }   // سطر بلا معرّف أو مكرر المعرّف: يتعذر حذفه، فنعطيه معرّفاً جديداً
    const pk = new Map(); l.rows.forEach(r => { const t = r.ts || 0; if (!pk.has(r.pid) || t < pk.get(r.pid)) pk.set(r.pid, t); });
    const key = r => pk.has(r.pid) ? pk.get(r.pid) : (r.ts || 0);
    const first = r => { const p = cnP(r.pid); return p ? cnUnits(p)[0] : 'pack'; };
    const arr = l.rows.map((r, i) => [r, i]);
    arr.sort((a, b) => key(a[0]) - key(b[0]) || a[0].pid - b[0].pid || (a[0].unit === first(a[0]) ? -1 : 1) - (b[0].unit === first(b[0]) ? -1 : 1) || a[1] - b[1]);
    l.rows = arr.map(x => x[0]);
}
function cnSyncParts(l) {
    let ch = false; const byPid = new Map(), drop = new Set();
    l.rows.forEach(r => {
        let a = byPid.get(r.pid); if (!a) byPid.set(r.pid, a = []); a.push(r);
        if ((r.pe && l.apply === false) || l.frozen) return; const p = cnP(r.pid); if (!p) return; const v = cnDefPrice(p, r.unit) || ''; if (String(r.price) !== String(v)) { r.price = v === '' ? '' : String(v); ch = true; }   // السعر يُسحب من المادة ما لم يُعدَّل يدوياً
    });
    byPid.forEach((mine, pid) => {   // مرور واحد مجمَّع بدل تصفية القائمة كاملة لكل مادة
        const p = cnP(pid); if (!p) return;
        mine.forEach(r => { if (r.nm !== p.name) r.nm = p.name; });
        const want = cnUnits(p), base = mine[0], ts = Math.min(...mine.map(r => r.ts || Date.now()));
        want.forEach(u => {
            if (mine.some(r => r.unit === u)) return;
            // مادة مجرودة سابقاً وقائمة تتبع المخزن: وحدة جديدة (مثل الأجزاء بعد تفعيل التجزئة) تظهر كميتها فوراً بدل سطر فارغ
            const sys = u === 'part' ? cnInt(p.loose) : cnInt(p.qty), seed = l.apply !== false && mine.some(r => r.cnt !== '');
            l.rows.splice(l.rows.indexOf(mine[mine.length - 1]) + 1, 0, { id: cnId(), gid: base.gid, pid, unit: u, cnt: seed ? String(sys) : '', price: cnDefPrice(p, u) || '', ts, auto: 1, ...(seed ? { sq: sys } : {}) }); ch = true;
        });
        const gone = mine.filter(r => !want.includes(r.unit) && r.cnt === ''); if (gone.length) { cnTrash(l, gone); gone.forEach(r => drop.add(r)); ch = true; }
    });
    if (drop.size) l.rows = l.rows.filter(r => !drop.has(r));
    if (ch) cnTouch();
}

// ---------- الإضافة والبحث ----------
function cnUnits(p) { const m = sellMode(p); return m === 'partOnly' ? ['part'] : m === 'packOnly' || !hasRetail(p) ? ['pack'] : m === 'part' || sellAutoPart(p) ? ['part', 'pack'] : ['pack', 'part']; }
function cnDefPrice(p, unit) { return unit === 'part' ? subPriceOf(p) : (parseFloat(p.price) || 0); }
function cnAddProduct(pid, seed) {   // seed: مادة جديدة أُنشئت للتو من شاشة الجرد، فالكميات المدخلة في النموذج تُعدّ مجرودة (والأجزاء 0 تظهر 0)
    const p = cnP(pid); if (!p || !cnCur) return;
    if (cnCur.rows.length >= 5000) { Swal.fire({ icon: 'warning', title: 'بلغت القائمة الحد الأقصى (5000 مادة)', text: 'أنشئ قائمة جديدة للمتابعة.', confirmButtonColor: '#0f1c38' }); return; }
    const units = cnUnits(p), tgt = cnSel.size === 1 ? ([...cnSel][0] === '_' ? '' : [...cnSel][0]) : cnTarget;
    const have = cnCur.rows.filter(r => r.pid === pid);
    let focusId = '';
    if (have.length) {
        Swal.fire({ icon: 'info', title: 'المادة موجودة مسبقاً', toast: true, position: 'top', showConfirmButton: false, timer: 1800 });
        focusId = (have.find(r => r.unit === 'pack') || have[0]).id; if (!cnInView(have[0].gid)) cnSel = new Set();
    } else {
        const rows = units.map(u => ({ id: cnId(), gid: tgt, pid, unit: u, cnt: '', price: cnDefPrice(p, u) || '', ts: Date.now() }));
        if (seed) rows.forEach(r => { const v = cnSysOf(r); if (v !== null) { r.cnt = String(v); r.sq = v; } });
        cnCur.rows.push(...rows); focusId = rows[0].id; cnTouch();
    }
    if (cnSel.size === 0 && cnCur.rows.length > CN_JUMP) { const fr = cnCur.rows.find(x => x.id === focusId); if (fr) cnSel = new Set([fr.gid || '_']); }   // قائمة كبيرة بعرض «كل المجموعات»: نعرض مجموعة المادة فقط، وإلا رُسمت كل الأسطر قبلها للوصول إليها
    const q = document.getElementById('cnQ'); if (q) q.value = ''; cnFound = []; cnResults();   // إغلاق قائمة النتائج فوراً قبل الانتقال إلى المادة
    if (cnCur.rows.length > CN_HUGE) cnBusy('إضافة المادة', () => cnListRender(focusId), { heavy: true, text: 'جاري فتح القائمة...' }); else cnListRender(focusId);
}
function cnSearchInput() {
    const q = document.getElementById('cnQ').value, qn = normSearch(q);
    if (!qn) { cnFound = []; return cnResults(); }
    const toks = qn.split(' ');
    cnFound = products.filter(p => !p.arch).map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
    cnResults(true);
}
function cnResults(show) {
    const box = document.getElementById('cnRes'); if (!box) return;
    const q = document.getElementById('cnQ');
    if (!show) { box.innerHTML = ''; box.style.display = 'none'; return; }
    box.innerHTML = cnFound.map(p => `<button type="button" class="cn-res" onclick="cnAddProduct(${p.id})"><span dir="ltr">${dispNameHtml(p)}</span><em>${p.price ? fmtNum(p.price) + ' د.ع' : ''}</em></button>`).join('')
        + (q && q.value.trim() && can('newItem') ? `<button type="button" class="cn-res cn-newitem" onclick="cnNewItem()">➕ مادة غير موجودة؟ أضفها كصنف جديد</button>` : '') || '<div class="cn-none">لا توجد نتائج</div>';
    box.style.display = 'block';
}
function cnNewItem() {
    const q = document.getElementById('cnQ'); if (q) q.value = ''; cnResults();
    if (typeof catPrice === 'function') catPrice(0, {}, p2 => { if (p2) cnAddProduct(p2.id, true); });
}
function cnByCode(code) {
    const p = findByBarcode(code);
    if (p) { cnAddProduct(p.id); return true; }
    offerUnknownBarcode(code, p2 => { cnAddProduct(p2.id, true); });
    return false;
}
function cnEnter() {
    const raw = document.getElementById('cnQ').value.trim(), code = cleanBarcode(raw);
    if (code && code.length >= 4 && /\d/.test(code) && /^[0-9A-Za-z\-]+$/.test(raw)) { const p = findByBarcode(code); if (p) return cnAddProduct(p.id); if (/^\d{6,}$/.test(code)) return cnByCode(code); }
    if (cnFound.length) cnAddProduct(cnFound[0].id);
}
function cnScan() {
    const cb = code => { if (!cnOpenFlag || !cnCur) return; if (posScanDup(code)) return; cnByCode(code); setTimeout(() => { if (cnOpenFlag && cnCur && !document.querySelector('.swal2-container') && !document.querySelector('.cn-cnt:focus')) cnScan(); }, 700); };
    openBarcodeScanner(cb);
}

// ---------- العرض ----------
// ---------- ترتيب المواد داخل القائمة (نقل للأعلى/للأسفل أو إلى رقم محدد) ----------
function cnMvBtns(r, n) {
    const first = cnCur && (cnPF ? cnPF.get(r.pid) : cnCur.rows.find(x => x.pid === r.pid)) === r;
    if (!first) return n || '';
    return `<button type="button" class="cn-up" onclick="cnMoveProd(${r.pid},-1)" aria-label="نقل للأعلى">▲</button><span onclick="cnMoveTo(${r.pid})" role="button" title="نقل إلى رقم">${n || ''}</span><button type="button" class="cn-up" onclick="cnMoveProd(${r.pid},1)" aria-label="نقل للأسفل">▼</button>`;
}
function cnProdOrder(l, gid) { const o = []; l.rows.forEach(r => { if (r.gid === gid && !o.includes(r.pid)) o.push(r.pid); }); return o; }
function cnMoveApply(pid, to, quiet) {   // to: الموضع الجديد (يبدأ من 0) داخل مجموعة المادة
    const l = cnCur, r0 = l && l.rows.find(x => x.pid === pid); if (!r0) return false;
    const order = cnProdOrder(l, r0.gid), i = order.indexOf(pid); to = Math.max(0, Math.min(order.length - 1, to)); if (i < 0 || i === to) return false;
    const pk = id => Math.min(...l.rows.filter(x => x.pid === id).map(x => x.ts || 0));
    const tsList = order.map(pk).sort((a, b) => a - b); for (let k = 1; k < tsList.length; k++) if (tsList[k] <= tsList[k - 1]) tsList[k] = tsList[k - 1] + 0.001;
    order.splice(i, 1); order.splice(to, 0, pid);
    order.forEach((id, k) => l.rows.forEach(x => { if (x.pid === id) x.ts = tsList[k]; }));
    cnTouch(); if (quiet) { cnNormalize(l); return true; } cnListRender();
    setTimeout(() => { const f = l.rows.find(x => x.pid === pid); if (f) cnEnsureRow(f.id); const el = f && document.getElementById('cnr-' + f.id); if (el) { el.scrollIntoView({ block: 'center' }); el.classList.add('flash'); } }, 60);
    return true;
}
function cnMoveProd(pid, step) { const l = cnCur, r0 = l && l.rows.find(x => x.pid === pid); if (!r0) return; cnMoveApply(pid, cnProdOrder(l, r0.gid).indexOf(pid) + step); }
async function cnMoveTo(pid) {
    const l = cnCur, r0 = l && l.rows.find(x => x.pid === pid); if (!r0) return;
    const order = cnProdOrder(l, r0.gid), cur = order.indexOf(pid) + 1;
    const r = await Swal.fire({ title: 'نقل المادة إلى مكان آخر', text: 'اكتب رقم المكان الجديد بين المواد في هذه المجموعة (1 إلى ' + order.length + '). المكان الحالي: ' + cur, input: 'number', inputValue: cur, inputAttributes: { min: 1, max: order.length, inputmode: 'numeric' }, showCancelButton: true, confirmButtonText: 'نقل', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
    if (!r.isConfirmed) return; const v = parseInt(r.value); if (!v) return; cnMoveApply(pid, v - 1);
}
function cnRowHtml(r, n) {
    const p = cnP(r.pid);
    if (!p) return `<div class="cn-row" id="cnr-${r.id}"><div class="cn-n">${n || ''}</div><div class="cn-nm"><b dir="ltr" class="cn-nmb"><span>${cnEsc(r.nm || ('#' + r.pid))}</span></b><small>المادة غير متوفرة حالياً في السجل • المادة محفوظة</small></div><button type="button" class="cn-x" onclick="cnDelRow('${r.id}')" aria-label="حذف">✕</button></div>`;
    const part = r.unit === 'part', t = cnRowTotal(r), sys = part ? cnInt(p.loose) : cnInt(p.qty);
    return `<div class="cn-row" id="cnr-${r.id}"><div class="cn-n">${cnMvBtns(r, n)}</div><div class="cn-nm"><b dir="ltr" class="cn-nmb"><span onclick="cnEditProduct(${r.pid})">${cnEsc(dispName(p, part))}</span></b><small>${part ? cnEsc(subTypeOf(p)) : 'قطعة كاملة'} • بالنظام: ${sys}</small>${typeof lkCountChip === 'function' ? lkCountChip(p) : ''}</div>
        <label class="cn-f"><span>العدد</span><input class="cn-cnt" type="number" inputmode="numeric" min="0" value="${cnEsc(r.cnt)}" oninput="cnSetCnt('${r.id}',this.value)" onchange="cnCommit('${r.id}','cnt')" onkeydown="if(event.key==='Enter'){event.preventDefault();this.blur();var q=document.getElementById('cnQ');if(q)q.focus();}"></label>
        <label class="cn-f"><span>السعر</span><input class="cn-pr" type="number" inputmode="numeric" min="0" value="${cnEsc(r.price)}" oninput="cnSetPrice('${r.id}',this.value)" onchange="cnCommit('${r.id}','price')"></label>
        <div class="cn-f cn-tt"><span>المجموع</span><b id="cnt-${r.id}">${t === null ? '' : fmtNum(t)}</b></div>
        <div class="cn-sd"><button type="button" class="cn-bc ${barcodesOf(p).length ? 'has' : 'none'}" onclick="cnBarcode(${r.pid})" aria-label="باركود" title="${barcodesOf(p).length ? 'للمادة باركود' : 'بلا باركود'}">▦</button><button type="button" class="cn-mg" onclick="cnMergeOpen(${r.pid})" aria-label="ضم" title="ضم مواد">⇄</button><button type="button" class="cn-mv" onclick="cnMovePick([${r.pid}])" aria-label="نقل إلى مجموعة" title="نقل إلى مجموعة: ${cnEsc(cnGroupName(cnCur, r.gid))}">${ICONS.folder}</button><button type="button" class="cn-x" onclick="cnDelRow('${r.id}')" aria-label="حذف">✕</button></div></div>`;
}
// العدد المجرود يتبع المخزن: إن كان مطابقاً له وقت الجرد فإنه ينقص تلقائياً مع أي بيع (حتى من جهاز آخر)
function cnSysOf(r) { const p = cnP(r.pid); return p ? (r.unit === 'part' ? cnInt(p.loose) : cnInt(p.qty)) : null; }
function cnFollow(l) {
    const out = [], lg = [], now = new Date().toISOString();
    if (!l || l.frozen) return out;   // قائمة مثبَّتة: الأعداد لا تتبع المخزن بعد الآن
    const note = (r, from, w) => { try { const p = cnP(r.pid), to = cnNum(r.cnt), fr = from === '' ? 0 : cnNum(from); lg.push({ t: now, lid: l.id, ln: l.name || '', pid: r.pid, nm: p ? dispName(p, false) : '', u: r.unit, a: from, b: r.cnt, v: Math.round((to - fr) * cnNum(r.price)), w }); } catch (e) { /* تجاهل */ } };
    l.rows.forEach(r => {
        if (r.cnt === '' && r.auto && l.apply !== false) {   // سطر وحدة أُضيف تلقائياً وكان فارغاً: يُملأ حين تظهر كمية له بالمخزن (مثل أجزاء أُضيفت لاحقاً) إن كانت وحدة المادة الأخرى مجرودة
            const c0 = cnSysOf(r); if (c0 !== null && c0 > 0 && l.rows.some(x => x.pid === r.pid && x !== r && x.cnt !== '')) { r.cnt = String(c0); r.sq = c0; out.push(r); note(r, '', 'auto'); }
        }
        if (r.cnt === '') return; const cur = cnSysOf(r); if (cur === null) return;
        if (l.apply !== false) {   // القائمة المعتمدة على المخزن: العدد يتبع المخزن تلقائياً (بيع، تعديل دفعات...)، إلا سطراً عدّله المستخدم يدوياً ولم يُعتمد (تجاوز)
            if (r.ov && cnInt(r.cnt) === cur) r.ov = 0;
            if (!r.ov) { if (cnInt(r.cnt) !== cur) { const o = r.cnt; r.cnt = String(cur); out.push(r); note(r, o, 'stock'); } r.sq = cur; return; }
        }
        if (r.sq === undefined) {   // سطر معتمد سابقاً: كان المخزن مطابقاً للعدد وقتها. لا يُكتب sq فارغاً (undefined) لأن السحابة ترفض حفظ القائمة كلها
            const s = r.applied ? cnInt(r.cnt) : (cnInt(r.cnt) === cur ? cur : undefined);
            if (s === undefined) return;
            r.sq = s;
        }
        if (cur === r.sq) return;
        if (cnInt(r.cnt) === r.sq) { const o = r.cnt; r.cnt = String(cur); out.push(r); note(r, o, 'stock'); }
        r.sq = cur;
    });
    if (out.length) cnTouch();
    cnAlAdd(lg);
    return out;
}
// تحديث أسماء المواد الظاهرة عند أي تغيير في المواد (تعديل الاسم من نافذة التسعير أو من جهاز آخر) بدون إعادة فتح القائمة
function cnLiveNames() {
    if (!cnCur || !cnOpenFlag || cnScr !== 'list') return;
    cnCur.rows.forEach(r => {
        const row = document.getElementById('cnr-' + r.id); if (!row) return;
        const p = cnP(r.pid); if (!p) return;
        const sp = row.querySelector('.cn-nmb span'), t = dispName(p, r.unit === 'part');
        if (sp && sp.textContent !== t) sp.textContent = t;
    });
}
function cnLiveSync() {
    if (!cnCur || !cnOpenFlag || cnScr !== 'list') return;
    if (cnWasStale && !cnStale()) { cnWasStale = false; cnFollowAll(); cnListRender(); return; }   // اكتملت أول مزامنة: يُحدَّث العرض مرة واحدة
    try { cnLiveNames(); } catch (e) { /* تجاهل */ }
    const n0 = cnCur.rows.length; cnWithMaps(() => cnSyncParts(cnCur)); if (cnCur.rows.length !== n0) { cnListRender(); return; }   // وحدات جديدة (أجزاء...) بعد تعديل المادة: يُعاد رسم القائمة
    const ch = cnWithMaps(() => cnFollow(cnCur)); if (!ch.length) return;
    ch.forEach(r => {
        const row = document.getElementById('cnr-' + r.id); if (!row) return;
        const i = row.querySelector('.cn-cnt'); if (i && document.activeElement !== i) i.value = r.cnt;
        const p = cnP(r.pid), sm = row.querySelector('.cn-nm small'); if (sm && p) sm.textContent = (r.unit === 'part' ? subTypeOf(p) : 'قطعة كاملة') + ' • بالنظام: ' + cnSysOf(r) + ' ✓';
        cnRefreshTotals(r);
    });
}
// رسم القائمة تدريجياً: أول دفعة فقط ثم الباقي عند التمرير (900 سطر دفعة واحدة = أكثر من 20 ألف عنصر وبطء شديد)
const CN_FIRST = 24, CN_STEP = 30;
let cnItems = [], cnDone = 0;
function cnBuildItems(l, rows) {
    const items = [], gids = [...l.groups.map(g => g.id), ''], one = cnSel.size === 1;   // مجموعة واحدة مختارة: اسمها في الشريط فلا يتكرر في العنوان
    gids.forEach(gid => {
        const rr = rows.filter(r => r.gid === gid); if (!rr.length) return;
        items.push({ hd: `<div class="cn-gh${one ? ' one' : ''}">${one ? '' : `<b>${cnEsc(cnGroupName(l, gid))}</b>`}<small>${new Set(rr.map(r => r.pid)).size} مادة • ${fmtNum(cnSum(rr))} د.ع</small><button type="button" class="cn-gm" onclick="cnMovePick('g:${gid}')">نقل الكل ▾</button></div>` });
        const ord = cnProdOrder(l, gid), pos = new Map(ord.map((pid, i) => [pid, i + 1]));
        rr.forEach(r => items.push({ r, n: pos.get(r.pid) || 0 }));
    });
    return items;
}
function cnAppend(count) {   // يضيف حتى count سطراً (والعناوين التابعة لها)
    const box = document.getElementById('cnList'); if (!box || cnDone >= cnItems.length) return;
    cnWithMaps(() => {
        let html = '', k = 0;
        while (cnDone < cnItems.length && k < count) { const it = cnItems[cnDone++]; if (it.hd) html += it.hd; else { html += cnRowHtml(it.r, it.n); k++; } }
        box.insertAdjacentHTML('beforeend', html);
    });
}
function cnEnsureRow(rid) {   // يضمن وجود السطر في الصفحة (ولو كان بعيداً عن الدفعة الأولى)
    if (document.getElementById('cnr-' + rid)) return true;
    const i = cnItems.findIndex(it => it.r && it.r.id === rid); if (i < 0) return false;
    if (i >= cnDone) cnAppend(i - cnDone + 6);
    return !!document.getElementById('cnr-' + rid);
}
function cnOnScroll() { const b = document.getElementById('cnList'); if (b && cnDone < cnItems.length && b.scrollTop + b.clientHeight > b.scrollHeight - 1400) cnAppend(CN_STEP); }
function cnBarHtml() {
    return `<button type="button" class="cn-gsel" onclick="cnDdToggle()" aria-haspopup="listbox" aria-expanded="${!!cnDd}"><span class="cn-gname">${cnEsc(cnDdLabel())}</span>${ICONS.chevD}</button><button type="button" class="cn-gadd" onclick="cnGroupAdd()" aria-label="إضافة مجموعة" title="إضافة مجموعة">${ICONS.plus}</button>`;
}
function cnListRender(focusId) {
    const l = cnCur; if (!l) return;
    // نحفظ موضع التمرير الحالي حتى لا تقفز القائمة للأعلى عند أي إعادة رسم (حذف، نقل، ضم، تغيير مجموعة...)
    const bx = document.getElementById('cnBox'), _old = document.getElementById('cnList'), wasList = cnScr === 'list' && !!bx && bx.dataset.lid === l.id && !!_old && !!document.getElementById('cnQ');
    const _top = wasList && !focusId ? _old.scrollTop : null;
    cnScr = 'list';
    const rows = cnWithMaps(() => { cnSyncParts(l); cnNormalize(l); cnFollow(l); return l.rows.filter(r => cnInView(r.gid)); });
    cnItems = cnBuildItems(l, rows); cnDone = 0;
    if (wasList) {   // الهيكل (الرأس والبحث) يبقى: نحدّث الشريط والجسم والمجموع فقط
        const bar = document.getElementById('cnBar'); if (bar) bar.innerHTML = cnBarHtml();
        _old.innerHTML = cnItems.length ? '' : '<div class="cn-empty">امسح باركود أو ابحث عن مادة لإضافتها.</div>';
        const tt = document.getElementById('cnTotal'); if (tt) tt.textContent = fmtNum(cnSum(l.rows));
    } else {
        bx.dataset.lid = l.id;
        bx.innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnIndex()" aria-label="رجوع">→</button><b>${cnEsc(l.name)}</b><span>${cnEsc(fmtDateDMY(l.date))}</span></div>
        <div class="cn-bar"><input id="cnQ" type="search" autocomplete="off" placeholder="امسح الباركود أو اكتب اسم المادة" oninput="cnSearchInput()" onkeydown="if(event.key==='Enter'){event.preventDefault();cnEnter();}"><button type="button" class="cn-cam" onclick="cnScan()" aria-label="كاميرا">📷</button></div>
        <div id="cnRes" class="cn-resbox" style="display:none"></div>
        <div class="cn-gbar" id="cnBar">${cnBarHtml()}</div>
        <div id="cnDd" class="cn-dd" style="display:none"></div>
        <div class="cn-body" id="cnList">${cnItems.length ? '' : '<div class="cn-empty">امسح باركود أو ابحث عن مادة لإضافتها.</div>'}</div>
        <div class="cn-foot"><div class="cn-tot"><span>المجموع</span><b id="cnTotal">${fmtNum(cnSum(l.rows))}</b><i>د.ع</i></div>
        <div class="cn-acts"><button type="button" onclick="cnPrintDialog()">🖨️ طباعة</button><button type="button" onclick="cnExcel()">⬇️ Excel</button><button type="button" onclick="cnSettings()">⚙️</button></div></div>`;
        document.getElementById('cnList').addEventListener('scroll', cnOnScroll, { passive: true });
    }
    cnAppend(CN_FIRST);
    const lst = document.getElementById('cnList');
    if (focusId) cnEnsureRow(focusId);
    if (_top !== null && lst) { let g = 0; while (cnDone < cnItems.length && lst.scrollHeight < _top + lst.clientHeight + 600 && g++ < 60) cnAppend(CN_STEP); }
    if (lst) { let g = 0; while (cnDone < cnItems.length && lst.scrollHeight <= lst.clientHeight + 900 && g++ < 10) cnAppend(CN_STEP); }   // املأ الشاشة (وما بعدها قليلاً)
    if (_top !== null) { const rs = () => { const b = document.getElementById('cnList'); if (b) b.scrollTop = _top; }; rs(); requestAnimationFrame(rs); setTimeout(rs, 120); }
    if (focusId) {
        const go = (focus) => { const row = document.getElementById('cnr-' + focusId); if (!row) return; row.classList.add('flash'); row.scrollIntoView({ block: 'center' }); if (focus) { const i = row.querySelector('.cn-cnt'); if (i) { i.focus({ preventScroll: true }); i.select(); } } };
        go(true); requestAnimationFrame(() => go(false)); setTimeout(() => go(false), 350);   // بعد ظهور لوحة المفاتيح
    }
}
function cnRefreshTotals(r) {
    const e = document.getElementById('cnt-' + r.id), t = cnRowTotal(r); if (e) e.textContent = t === null ? '' : fmtNum(t);
    const tt = document.getElementById('cnTotal'); if (tt) tt.textContent = fmtNum(cnSum(cnCur.rows));
}
// سلة الأسطر المحذوفة: أي سطر يُحذف من القائمة (يدوياً أو تلقائياً) يُحفظ هنا بترتيبه الأصلي (ts) لإمكان استرجاعه
function cnTrash(l, rows) {
    if (!l || !rows || !rows.length) return;
    l.trash = (l.trash || []).concat(rows.map(r => ({ ...r, _at: Date.now() }))).slice(-300);
}
async function cnRestoreRows() {
    const l = cnCur; if (!l) return;
    const back = (l.trash || []).filter(t => !l.rows.some(r => r.pid === t.pid && r.unit === t.unit));
    if (!back.length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد محذوفة', timer: 1600, showConfirmButton: false }); return; }
    const mats = [...new Set(back.map(t => t.pid))].map(pid => { const t = back.find(x => x.pid === pid), p = cnP(pid); return { pid, name: p ? p.name : (t.nm || ('#' + pid)), at: Math.max(...back.filter(x => x.pid === pid).map(x => x._at || 0)) }; }).sort((a, b) => b.at - a.at);
    const rows = mats.map(m => `<div class="pu-ne-row"><span class="pu-ne-n" dir="ltr">${cnEsc(m.name)}</span><label class="pu-ne-sw"><span>استرجاع</span><span class="setup-sw"><input type="checkbox" data-pid="${m.pid}" checked><i></i></span></label></div>`).join('');
    const r = await Swal.fire({ title: 'المواد المحذوفة (' + fmtNum(mats.length) + ')', showCancelButton: true, confirmButtonText: 'استرجاع المحدد', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
        html: `<div class="pu-ne"><p>تعود المادة المسترجعة إلى مكانها السابق في القائمة.</p><div class="cn-trl">${rows}</div></div>`,
        preConfirm: () => [...document.querySelectorAll('.swal2-html-container input[data-pid]')].filter(x => x.checked).map(x => parseInt(x.dataset.pid)) });
    if (!r.isConfirmed || !r.value || !r.value.length) return;
    const pick = new Set(r.value);
    back.filter(t => pick.has(t.pid)).forEach(t => { const x = { ...t }; delete x._at; l.rows.push(x); });
    l.trash = (l.trash || []).filter(t => !pick.has(t.pid));
    cnTouch(); cnListRender();
}
function cnRow(id) { return cnCur && cnCur.rows.find(r => r.id === id); }
function cnSetCnt(id, v) { const r = cnRow(id); if (!r) return; r.ov = 1; r.cnt = v === '' ? '' : String(Math.max(0, cnInt(v))); cnRefreshTotals(r); cnTouch(); }
function cnSetPrice(id, v) { const r = cnRow(id); if (!r) return; r.pe = true; r.price = v === '' ? '' : String(cnNum(v)); cnRefreshTotals(r); cnTouch(); }
async function cnDelRow(id) {
    const r = cnRow(id); if (!r) return; const p = cnP(r.pid);
    // المادة ذات التجزئة لها سطران (علبة وجزء) ويُعيد التطبيق إنشاء الناقص منهما تلقائياً، فالحذف يشملهما معاً
    const all = cnCur.rows.filter(x => x.pid === r.pid), both = all.length > 1;
    if (!(await askSure('حذف المادة من القائمة؟', (p ? p.name : '') + ' (لا يتأثر المخزن)', 'حذف'))) return;
    cnTrash(cnCur, all); const ids = new Set(all.map(x => x.id)); cnCur.rows = cnCur.rows.filter(x => !ids.has(x.id)); cnTouch(); cnListRender();
}

// ---------- اعتماد العدد/السعر على المخزن ----------
function cnCommit(id, what) {
    const r = cnRow(id); if (!r || cnCur.apply === false) return;   // نفس شرط الإعدادات والمتابعة: غير المحدد = معتمد
    cnQueue = cnQueue.then(() => cnApplyRow(r, what)).catch(() => { });
}
async function cnApplyRow(r, what) {
    const p = cnP(r.pid); if (!p) return;
    const part = r.unit === 'part', retail = hasRetail(p), sc = btSc(p);
    if (!(writesAllowed())) { try { Swal.fire({ icon: 'warning', title: 'لا يمكن تعديل المخزن الآن', toast: true, position: 'top', showConfirmButton: false, timer: 3000 }); } catch (e) { /* تجاهل */ } return; }
    const from = { qty: cnInt(p.qty), loose: cnInt(p.loose) }, to = { ...from }, ch = [];
    const pSnap = { price: p.price, pricing: p.pricing, markupPct: p.markupPct, subPrice: p.subPrice, subManual: p.subManual };   // للتراجع عن السعر إن فشل الحفظ
    let priceChanged = false;
    if (what === 'cnt' && r.cnt !== '') {
        const n = Math.max(0, cnInt(r.cnt));
        if (part) { if (!retail) return; if (n >= sc) { Swal.fire({ icon: 'warning', title: 'عدد الأجزاء يجب أن يكون أقل من ' + sc, toast: true, position: 'top', showConfirmButton: false, timer: 2200 }); return; } to.loose = n; }
        else to.qty = n;
        if (r.sys === undefined) r.sys = part ? from.loose : from.qty;   // الرصيد بالنظام قبل الجرد (لحساب الفرق)
    }
    if (what === 'price' && r.price !== '') {
        const pr = cnNum(r.price);
        if (part) { if (pr > 0 && pr !== (parseFloat(p.subPrice) || subPriceOf(p))) { p.subPrice = pr; p.subManual = parseFloat(p.price) > 0 ? parseFloat(p.price) : true; priceChanged = true; } }
        else if (pr > 0 && pr !== (parseFloat(p.price) || 0)) { p.price = pr; p.pricing = 'free'; p.markupPct = null; if (retail) { p.subManual = false; p.subPrice = subPriceCalc(pr, subCountOf(p)); } priceChanged = true; }
    }
    const qtyChanged = to.qty !== from.qty || to.loose !== from.loose, markNeeded = what === 'cnt' && r.cnt !== '' && p.counted !== true;
    if (!qtyChanged && !priceChanged && !markNeeded) return;
    p.qty = to.qty; p.loose = to.loose;
    const dates = typeof btDateOnly === 'function' ? btDateOnly(p).sort() : [];
    const entry = { p, priceFields: priceChanged, dq: to.qty - from.qty, dl: to.loose - from.loose, ...(what === 'cnt' ? { mark: true } : {}), ...(dates.length && qtyChanged ? { expAdd: [dates[0]] } : {}) };
    const ok = await saveProductsDelta([entry]);
    if (ok && entry.btNoDate) { try { Swal.fire({ icon: 'warning', title: 'كمية بلا تاريخ نفاذ', html: '<div style="font-size:.9rem">أُضيفت الكمية إلى دفعة «بدون تاريخ» للمادة <b dir="ltr">' + escapeHtml(p.name || '') + '</b>. حدّد تاريخ النفاذ من بطاقة المادة.</div>', toast: true, position: 'top', showConfirmButton: false, timer: 7000, timerProgressBar: true }); } catch (e2) { /* تجاهل */ } }
    if (!ok) { p.qty = from.qty; p.loose = from.loose; Object.assign(p, pSnap); try { Swal.fire({ icon: 'error', title: 'تعذّر تحديث المخزن لهذه المادة', text: 'لم يتغير المخزن. تحقق من الاتصال ثم أعد إدخال العدد.', toast: true, position: 'top', showConfirmButton: false, timer: 3500 }); } catch (e) { /* تجاهل */ } return; }
    if (what === 'cnt') p.counted = true;
    if (qtyChanged) { try { logAction('qty', p, [{ f: 'الكمية (قائمة جرد: ' + cnCur.name + ')', from: stockTxt(p, from), to: stockTxt(p, to) }]); } catch (e) { /* تجاهل */ } }
    if (priceChanged && !part) { const sib = cnCur.rows.find(x => x.pid === r.pid && x.unit === 'part'); if (sib && !p.subManual) { sib.price = String(subPriceOf(p)); const i = document.querySelector('#cnr-' + sib.id + ' .cn-pr'); if (i) i.value = sib.price; cnRefreshTotals(sib); } }
    if (what === 'cnt') r.sq = part ? to.loose : to.qty;
    r.applied = new Date().toISOString(); cnTouch();
    const row = document.getElementById('cnr-' + r.id); if (row) { const s = row.querySelector('.cn-nm small'); if (s) s.textContent = (part ? subTypeOf(p) : 'قطعة كاملة') + ' • بالنظام: ' + (part ? to.loose : to.qty) + ' ✓'; }
}


// ---------- قسم «الجرد» في بطاقة تعديل المادة ----------
let cnFm = null;   // { pid, list, group, ref, below, dirty, had, cp, cu }
function cnFormList(pid) {
    if (!cnLists.length) cnLists = cnLocal();
    if (cnCur && cnCur.rows.some(r => r.pid === pid)) return cnCur;
    return cnLists.slice().sort((a, b) => String(b.date || '').localeCompare(String(a.date || '')) || String(b.createdTs || '').localeCompare(String(a.createdTs || ''))).find(l => (l.rows || []).some(r => r.pid === pid)) || null;
}
let cnFmWait = false;
// تحميل قوائم الجرد بالخلفية مرة واحدة لكل جلسة بعد أن يهدأ التطبيق، لتكون جاهزة على كل جهاز (بطاقة المادة تعتمد عليها)
let cnPreDone = false, cnPreTry = 0;
function cnPreload() {
    if (cnPreDone || cnOpenFlag || !IS_ADMIN_PAGE) return;
    if (++cnPreTry > 6) return;
    if (typeof userRole === 'undefined' || !userRole || !cnAllowed() || !cloudReady() || !navigator.onLine || (typeof stockReady !== 'undefined' && !stockReady)) { setTimeout(cnPreload, 8000); return; }
    cnPreDone = true;
    (window.requestIdleCallback || (f => setTimeout(f, 300)))(() => { cnLoad().catch(() => { cnPreDone = false; }); });
}
setTimeout(cnPreload, 10000);
function cnFormLoad(p) {
    const box = document.getElementById('fCnBox'); if (!box) return;
    cnFm = null;
    if (cnAllowed() && !cnLocal().length && !cnLists.length && !cnFmWait) {   // القوائم لم تُحمَّل على هذا الجهاز بعد (لم تُفتح شاشة الجرد): نجلبها من السحابة ثم نعيد الرسم
        cnFmWait = true;
        cnLoad().then(() => { cnFmWait = false; if (cnLists.length && document.getElementById('fCnBox') && (!cnFm || !cnFm.dirty)) cnFormLoad(p); }).catch(() => { cnFmWait = false; });
    }
    if (!p && cnAllowed()) {   // مادة جديدة: خيار «مجرودة / غير مجرودة» فقط (المجموعة والعدد يظهران بعد حفظ المادة)
        if (!cnLists.length) cnLists = cnLocal();
        cnFm = { pid: null, list: '', group: '', ref: null, below: true, dirty: false, had: false, counted: false, isNew: true, cp: '', cu: '' };
        const sec = document.getElementById('fs-cnt'); if (sec) sec.classList.add('open');
        cnFormDraw(); return;
    }
    if (!p || !cnAllowed()) { box.innerHTML = '<small class="cn-fh">يظهر هذا القسم عند تعديل مادة موجودة.</small>'; cnFormSum(''); return; }
    if (!cnLists.length) cnLists = cnLocal();
    const l = cnFormList(p.id), r0 = l && l.rows.find(r => r.pid === p.id);
    cnFm = { pid: p.id, list: l ? l.id : '', group: r0 ? r0.gid : '', ref: null, below: true, dirty: false, had: !!l, counted: p.counted === true, cp: '', cu: '' };
    let lv = l;
    if (l) { try { const keep = cnCur; cnCur = null; lv = { ...l, rows: l.rows.map(r => ({ ...r })) }; try { cnWithMaps(() => cnFollow(lv)); } finally { cnCur = keep; } } catch (e) { lv = l; } }   // نسخة للعرض فقط: العدد يتبع المخزن الحالي دون انتظار فتح القائمة
    if (l) { const g = u => { const r = lv.rows.find(x => x.pid === p.id && x.unit === u); return r && r.cnt !== '' && r.cnt != null ? String(r.cnt) : ''; }; cnFm.cp = g('pack'); cnFm.cu = g('part'); cnFm.cp0 = cnFm.cp; cnFm.cu0 = cnFm.cu; }
    cnFormDraw();
}
function cnFormDraw() {
    const box = document.getElementById('fCnBox'), f = cnFm; if (!box || !f) return;
    const l = cnLists.find(x => x.id === f.list), nm = id => { const p = cnP(id); return p ? dispName(p, false) : (id == null ? ((document.getElementById('fName') || {}).value || '').trim() || 'هذه المادة' : '#' + id); };
    let h = `<label>حالة الجرد<select id="fCnSt" onchange="cnFormStChange(this)"><option value="1" ${f.counted ? 'selected' : ''}>مجرودة</option><option value="0" ${f.counted ? '' : 'selected'}>غير مجرودة</option></select></label>`;
    if (f.had) h += `<div class="cn-fl"><b>📋 ${cnEsc(l ? l.name : '')}</b></div>`;
    if (f.had && l && l.frozen) h += `<small class="cn-stn">القائمة مثبّتة منذ ${cnEsc(fmtDateDMY(l.frozenAt) || '')}، فلا يتبع العدد المخزن.</small>`;
    else h += `<label>قائمة الجرد<select id="fCnL" onchange="cnFormPickList(this.value)"><option value="">— غير مضافة لأي قائمة —</option>${cnLists.map(x => `<option value="${x.id}" ${x.id === f.list ? 'selected' : ''}>${cnEsc(x.name)}</option>`).join('')}</select></label>`;
    if (l) {
        const gs = [{ id: '', name: 'بدون مجموعة' }, ...(l.groups || [])], order = cnProdOrder(l, f.group).filter(id => id !== f.pid);
        h += `<label>مجموعة الجرد<select id="fCnG" onchange="cnFormPickGroup(this.value)">${gs.map(g => `<option value="${g.id}" ${g.id === f.group ? 'selected' : ''}>${cnEsc(g.name)}</option>`).join('')}</select></label>
            <label>العدد المجرود (علب)<input type="number" inputmode="numeric" min="0" id="fCnP" value="${cnEsc(f.cp)}" placeholder="اتركه فارغاً إن لم تجرده" oninput="cnFormCnt()"></label>
            ${(() => { const pr = cnP(f.pid); return pr && hasRetail(pr) ? `<label>العدد المجرود (${cnEsc(subTypeOf(pr))})<input type="number" inputmode="numeric" min="0" id="fCnU" value="${cnEsc(f.cu)}" placeholder="اتركه فارغاً إن لم تجرده" oninput="cnFormCnt()"></label>` : ''; })()}
            <div class="cn-fl"><b>الموضع داخل المجموعة</b>
            <button type="button" class="cn-fcur ${f.open ? 'on' : ''}" onclick="cnFormOpen()" aria-expanded="${!!f.open}"><i>${cnFormPos() + 1}</i><span dir="ltr">${cnEsc(nm(f.pid))}</span><em>${f.open ? '▴' : '▾'}</em></button>
            ${f.ref ? `<small class="cn-fh">${f.below ? 'تحت' : 'فوق'} المادة رقم ${order.indexOf(f.ref) + 1}: <span dir="ltr">${cnEsc(nm(f.ref))}</span></small>` : '<small class="cn-fh">اضغط الرقم لفتح قائمة المجموعة واختيار مادة، ثم حدّد هل تُوضع فوقها أو تحتها. بدون اختيار تُوضع في آخر المجموعة.</small>'}
            ${f.open ? `${f.ref ? `<div class="cn-fpos"><button type="button" class="cn-chip ${f.below ? '' : 'on'}" onclick="cnFormBelow(false)">⬆️ فوق المختارة</button><button type="button" class="cn-chip ${f.below ? 'on' : ''}" onclick="cnFormBelow(true)">⬇️ تحت المختارة</button></div>` : ''}
            ${order.length > 6 ? `<input type="search" id="cnFQ" class="cn-fq" autocomplete="off" placeholder="ابحث باسم المادة لتحديد الموضع" value="${cnEsc(f.fq || '')}" oninput="cnFormQ(this.value)">` : ''}
            <div class="cn-flist" id="cnFList">${order.length ? order.map((id, i) => { const n = nm(id); return `<button type="button" class="cn-fi ${f.ref === id ? 'on' : ''}" data-n="${cnEsc(String(n).toLowerCase())}" ${f.fq && f.ref !== id && !String(n).toLowerCase().includes(String(f.fq).trim().toLowerCase()) ? 'hidden' : ''} onclick="cnFormRef(${id})"><i>${i + 1}</i><span dir="ltr">${cnEsc(n)}</span></button>`; }).join('') : '<small class="cn-fh">المجموعة فارغة.</small>'}</div>` : ''}</div>`;
    }
    box.innerHTML = h; cnFormSumNow();
}
function cnFormPos() { const f = cnFm, l = f && cnLists.find(x => x.id === f.list); if (!l) return 0; const o = cnProdOrder(l, f.group).filter(id => id !== f.pid); const i = f.ref ? o.indexOf(f.ref) : -1; return i < 0 ? o.length : i + (f.below ? 1 : 0); }
function cnFormSumNow() { const f = cnFm, l = f && cnLists.find(x => x.id === f.list); cnFormSum((f.counted ? 'مجرودة' : 'غير مجرودة') + (l ? ' · ' + cnGroupName(l, f.group) + ' · رقم ' + (cnFormPos() + 1) : '')); }
function cnFormSum(t) { const e = document.getElementById('fsSum-cnt'); if (e) e.textContent = t || 'غير محدد'; }
function cnFormCnt() { const f = cnFm, a = document.getElementById('fCnP'), b = document.getElementById('fCnU'); f.cp = a ? a.value : f.cp; f.cu = b ? b.value : f.cu; f.dirty = true; if (f.cp !== '' || f.cu !== '') f.counted = true; }
// بحث داخل قائمة «الموضع»: يُخفي غير المطابق دون إعادة رسم (حتى لا يفقد الحقل التركيز)
// تغيير «حالة الجرد» من البطاقة يطلب تأكيداً (لمنع التغيير غير المقصود)
async function cnFormStChange(sel) {
    const f = cnFm; if (!f) return; const want = sel.value === '1';
    if (want === !!f.counted) return;
    const ok = await askSure(want ? 'تحويل المادة إلى «مجرودة»؟' : 'تحويل المادة إلى «غير مجرودة»؟', want ? 'ستُعدّ المادة مجرودة، وتتأثر كميتها بحركة الوارد والبيع.' : 'ستعود المادة غير مجرودة، وتتوقف كميتها عن التأثر بالحركة أثناء وضع التأسيس.', want ? 'نعم، مجرودة' : 'نعم، غير مجرودة');
    if (!ok) { sel.value = f.counted ? '1' : '0'; return; }
    f.dirty = true; f.counted = want; cnFormSumNow();
}
function cnFormQ(v) { const f = cnFm; if (!f) return; f.fq = v; const q = String(v || '').trim().toLowerCase(); document.querySelectorAll('#cnFList .cn-fi').forEach(b => { b.hidden = !!q && !b.classList.contains('on') && !(b.dataset.n || '').includes(q); }); }
function cnFormOpen() { cnFm.open = !cnFm.open; cnFormDraw(); }
function cnFormPickList(id) { cnFm.list = id; cnFm.group = ''; cnFm.ref = null; cnFm.dirty = true; cnFm.posSet = true; cnFormDraw(); }
function cnFormPickGroup(g) { cnFm.group = g; cnFm.ref = null; cnFm.dirty = true; cnFm.posSet = true; cnFormDraw(); }
function cnFormRef(id) { cnFm.ref = cnFm.ref === id ? null : id; cnFm.dirty = true; cnFm.posSet = true; cnFormDraw(); }
function cnFormBelow(b) { cnFm.below = b; cnFm.dirty = true; cnFm.posSet = true; cnFormDraw(); }
// يعيد true/false لحالة الجرد إن غيّرها المستخدم، وإلا null
function cnFormStatus() { return cnFm && cnFm.dirty ? cnFm.counted : null; }
// بعد حفظ المادة: إضافتها لقائمة الجرد (إن اختيرت قائمة) ونقلها للمجموعة والموضع المطلوبين
async function cnFormApply(newId) {
    const f = cnFm; cnFm = null; if (!f || !f.dirty || !f.list) return;
    if (f.pid == null) { if (newId == null) return; f.pid = newId; }   // مادة جديدة: تُضاف لقائمة الجرد بعد حفظها (صار لها رقم)
    const l = cnLists.find(x => x.id === f.list), p = cnP(f.pid); if (!l || !p) return;
    const prev = cnCur, toApply = [];
    try {
        cnCur = l; const to = f.group;
        let rows = l.rows.filter(r => r.pid === f.pid);
        const keepPos = rows.length > 0 && !f.posSet && rows[0].gid === to;   // مادة لها مكان بالقائمة ولم يُغيَّر موضعها: تبقى مكانها (مثل تحويلها إلى «مجرودة»)
        if (!rows.length) {
            if (l.rows.length >= 5000) return;
            const cntd = f.counted === true || p.counted === true;   // مجرودة: السطر يبدأ بكمية المخزن الحالية (حتى صفر) فيتبع المخزن ويدخل فيه الوارد تلقائياً
            rows = cnUnits(p).map(u => ({ id: cnId(), gid: to, pid: f.pid, unit: u, cnt: cntd ? String(u === 'part' ? (parseInt(p.loose) || 0) : (parseInt(p.qty) || 0)) : '', price: cnDefPrice(p, u) || '', ts: Date.now() })); l.rows.push(...rows);
        } else if (rows[0].gid !== to) { const mx = Math.max(0, ...l.rows.filter(r => r.gid === to).map(r => r.ts || 0)); rows.forEach((r, i) => { r.gid = to; r.ts = mx + 1 + i * 0.001; }); }
        // العدد المجرود: يُثبَّت في سطر القائمة (وإن كانت القائمة تعتمد على المخزن يُطبَّق كما لو كُتب فيها)
        [['pack', f.cp, f.cp0], ['part', f.cu, f.cu0]].forEach(([u, v, v0]) => { if (v === '' || v === v0) return; const r = l.rows.find(x => x.pid === f.pid && x.unit === u); if (r) { r.cnt = String(v); toApply.push(r); } });
        cnNormalize(l);
        const o = cnProdOrder(l, to).filter(id => id !== f.pid), i = f.ref ? o.indexOf(f.ref) : -1, at = i < 0 ? o.length : i + (f.below ? 1 : 0);
        cnTouch(); if (!keepPos) cnMoveApply(f.pid, at, true);
        if (l.apply !== false) for (const r of toApply) { cnCur = l; await cnApplyRow(r, 'cnt'); }
    } finally { cnCur = prev; }
    if (prev && cnScr === 'list') cnListRender();
}

// ---------- ضم مادتين أو أكثر تحت اسم واحد ----------
let cnMg = null;
function cnMgDraw() {
    const box = document.getElementById('cnMgSel'); if (!box) return;
    box.innerHTML = cnMg.ids.map(id => { const p = cnP(id); if (!p) return '';
        return `<div class="cn-mgr"><label><input type="radio" name="cnKeep" value="${id}" ${cnMg.keep === id ? 'checked' : ''} onchange="cnMg.keep=${id}"><span dir="ltr">${cnEsc(p.name)}<small>${cnEsc(stockLabel(p))}</small></span></label>${id !== cnMg.first ? `<button type="button" onclick="cnMgRemove(${id})" aria-label="إزالة">✕</button>` : ''}</div>`; }).join('');
}
function cnMgRemove(id) { cnMg.ids = cnMg.ids.filter(x => x !== id); if (cnMg.keep === id) cnMg.keep = cnMg.first; cnMgDraw(); }
function cnMgAdd(id) {
    if (!cnMg.ids.includes(id)) cnMg.ids.push(id);
    const q = document.getElementById('cnMgQ'); if (q) { q.value = ''; q.focus(); }
    document.getElementById('cnMgRes').innerHTML = ''; cnMgDraw();
}
async function cnMergeOpen(pid) {
    if (!can('stockEdit') && userRole !== 'owner') { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'الضم يحتاج صلاحية تعديل المواد.', confirmButtonColor: '#0f1c38' }); return; }
    cnMg = { ids: [pid], keep: pid, first: pid };
    const r = await Swal.fire({ title: 'ضم مواد', showCancelButton: true, confirmButtonText: 'ضمّ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', width: 'min(94vw, 520px)',
        html: `<div class="sw-form" style="text-align:right"><div class="bcp-search"><span>🔍</span><input id="cnMgQ" placeholder="ابحث عن مادة لإضافتها إلى الضم" autocomplete="off"></div><div id="cnMgRes" class="bcp-res"></div>
            <small>اختر الاسم الذي يبقى في المخزن (تنتقل إليه الكميات والباركودات والسجلات، وتُحذف البقية إلى سلة المحذوفات).</small><div id="cnMgSel"></div></div>`,
        didOpen: () => {
            cnMgDraw(); const inp = document.getElementById('cnMgQ'), res = document.getElementById('cnMgRes');
            inp.addEventListener('input', () => { const qn = normSearch(inp.value); if (!qn) { res.innerHTML = ''; return; } const toks = qn.split(' ');
                const list = products.filter(x => !cnMg.ids.includes(x.id)).map(x => [x, searchScore(x, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 6).map(x => x[0]);
                res.innerHTML = list.map(x => `<button type="button" class="cn-res" onclick="cnMgAdd(${x.id})"><span dir="ltr">${dispNameHtml(x)}</span><em>＋</em></button>`).join('') || '<div class="cn-none">لا توجد نتائج</div>'; }); },
        preConfirm: () => { if (cnMg.ids.length < 2) { Swal.showValidationMessage('أضف مادة واحدة على الأقل للضم'); return false; } return { ids: cnMg.ids.slice(), keep: cnMg.keep }; } });
    if (!r.isConfirmed || !r.value) return;
    const keep = cnP(r.value.keep), srcs = r.value.ids.filter(id => id !== r.value.keep).map(id => cnP(id)).filter(Boolean);
    if (!keep || !srcs.length) return;
    if (!(await askSure('تأكيد الضم', 'سيبقى «' + keep.name + '» وتُحذف ' + srcs.length + ' مادة بعد نقل كمياتها وسجلاتها إليه.', 'نعم، ضمّ'))) return;
    let ok = 0;
    for (const s of srcs) { if (await catMerge(s, keep, true)) { ok++; cnRepoint(s.id, keep.id); } else break; }
    cnTouch(); if (cnCur) cnListRender(); else if (cnPendOpen) cnPendRender();
    Swal.fire({ icon: ok === srcs.length ? 'success' : 'warning', title: ok === srcs.length ? 'تم الضم' : 'تم ضم ' + ok + ' من ' + srcs.length, toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
}
function cnRepoint(from, to) {
    if (!cnLists.length) cnLists = cnLocal();   // قد لا تكون القوائم محمّلة (الضم من سجل الأدوية)
    cnLists.forEach(l => {
        let ch = false; l.rows.forEach(r => { if (r.pid === from) { r.pid = to; ch = true; } });
        if (!ch) return;
        const seen = new Map();
        l.rows = l.rows.filter(r => { if (r.pid !== to) return true; const k = r.unit; const prev = seen.get(k); if (!prev) { seen.set(k, r); return true; } if (prev.cnt === '' && r.cnt !== '') { prev.cnt = r.cnt; prev.price = r.price || prev.price; } return false; });
        l.upd = new Date().toISOString(); if (l !== cnCur) cnPush(l);
    });
    cnStoreLocal();
}


// ---------- تعديل المادة وباركودها من سطر الجرد ----------
function cnCanEdit() { return userRole === 'owner' || can('stockEdit'); }
async function cnEditProduct(pid) {
    if (!cnCanEdit()) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'تعديل المادة يحتاج صلاحية تعديل المواد.', confirmButtonColor: '#0f1c38' }); return; }
    // إن كان عدد الجرد لهذه المادة فارغاً وأُدخلت لها كمية في نافذة التعديل، يُملأ العدد بالكمية المحفوظة
    const p0 = cnP(pid), q0 = p0 ? cnInt(p0.qty) : 0, l0 = p0 ? cnInt(p0.loose) : 0;
    const fill = post => {
        const p = cnP(pid); if (!p || !cnCur) return;
        let ch = false; const have = cnCur.rows.filter(r => r.pid === pid);
        // إن فُعّلت التجزئة أو أُضيفت أجزاء بعد دخول المادة القائمة: تُضاف أسطر الوحدات الناقصة (مثل سطر الأجزاء) فتظهر الكمية مباشرة
        if (post && have.length) cnUnits(p).forEach(u => { if (!have.some(r => r.unit === u)) { cnCur.rows.push({ id: cnId(), gid: have[0].gid, pid, unit: u, cnt: '', price: cnDefPrice(p, u) || '', ts: Date.now() }); ch = true; } });
        if (cnInt(p.qty) !== q0 || cnInt(p.loose) !== l0) cnCur.rows.forEach(r => { if (r.pid === pid && r.cnt === '') { const cur = cnSysOf(r); if (cur !== null && cur > 0) { r.cnt = String(cur); r.sq = cur; ch = true; } } });
        if (ch) { cnTouch(); cnRedraw(); }
    };
    await catPrice(pid, undefined, () => setTimeout(() => fill(true), 300));
    fill();
    if (cnCur) cnListRender(); else if (cnPendOpen) cnPendRender();
    setTimeout(() => { try { cnLiveNames(); } catch (e) { /* تجاهل */ } }, 600);   // إن وصلت نسخة أقدم من السحابة بين الحفظ والرسم
}
function cnRedraw() { if (cnCur) cnListRender(); else if (cnPendOpen) cnPendRender(); }
async function cnBarcode(pid) {
    const p = cnP(pid); if (!p) return;
    if (!cnCanEdit()) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'ربط الباركود يحتاج صلاحية تعديل المواد.', confirmButtonColor: '#0f1c38' }); return; }
    const add = () => openBarcodeScanner(async code => { await catAddCode(p, code); cnRedraw(); });
    const list = barcodesOf(p);
    if (!list.length) { add(); return; }
    const r = await Swal.fire({ title: 'باركودات المادة', showCancelButton: true, showDenyButton: true, confirmButtonText: '📷 إضافة باركود', denyButtonText: '🗑 حذف الباركودات', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
        html: `<div class="sw-form"><div class="sw-info" dir="ltr"><b>${cnEsc(p.name)}</b></div>${list.map(b => `<div class="sw-info" dir="ltr">▦ ${cnEsc(b)}</div>`).join('')}</div>` });
    if (r.isConfirmed) add();
    else if (r.isDenied) {
        if (!(await askSure('حذف باركودات المادة؟', p.name, 'حذف'))) return;
        const old = { barcodes: p.barcodes, barcode: p.barcode }; p.barcodes = []; p.barcode = '';
        if (!(await saveProductsDelta([{ p, dq: 0, dl: 0 }]))) { p.barcodes = old.barcodes; p.barcode = old.barcode; return; }
        logAction('edit', p, [{ f: 'باركود', from: list.join(' | '), to: '' }]); cnRedraw();
    }
}
async function cnDelProduct(pid) {
    const p = cnP(pid); if (!p) return;
    if (!cnCanEdit()) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'حذف المادة يحتاج صلاحية تعديل المواد.', confirmButtonColor: '#0f1c38' }); return; }
    if (!writesAllowed()) return;
    if (!(await askSure('حذف المادة من المخزن؟', p.name + ' — تنتقل إلى سلة المحذوفات ويمكن استعادتها خلال 30 يوماً.', 'نعم، احذف'))) return;
    try {
        await moveToTrash(p); logAction('delete', p, []);
        products = products.filter(x => x.id !== pid); saveLocal();
        if (isFirebaseReady && currentUser) { const b = db.batch(); b.delete(db.collection('pharmacy_products').doc(String(pid))); b.delete(db.collection('pharmacy_stock').doc(String(pid))); if (costSplitOn) b.delete(db.collection('pharmacy_cost').doc(String(pid))); await fsCommit(b); }
        try { renderAll(); } catch (e) { /* تجاهل */ }
        Swal.fire({ icon: 'success', title: 'حُذفت المادة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 });
    } catch (e) { Swal.fire({ icon: 'error', title: 'تعذر الحذف', text: (e && e.message) || String(e), confirmButtonColor: '#0f1c38' }); }
    cnRedraw();
}

// ---------- مواد المخزن التي لم تدخل قوائم الجرد ----------
let cnPendOpen = false, cnPendQ = '', cnPendF = 'all';
async function cnPending() {
    cnLists = cnLocal(); cnPendOpen = true; cnPendQ = ''; cnPendF = 'all'; cnCur = null; cnPendRender();
    const before = cnLists.length; await cnLoad(); if (cnPendOpen && cnLists.length !== before) cnPendRender();
}
function cnPendItems(noFilter) {
    const used = new Set(); cnLists.forEach(l => (l.rows || []).forEach(r => used.add(r.pid)));
    let arr = products.filter(p => !p.arch && !used.has(p.id));
    const qn = normSearch(cnPendQ);
    if (qn) { const toks = qn.split(' '); arr = arr.map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).map(x => x[0]); }
    else arr.sort((a, b) => String(a.name).localeCompare(String(b.name)));
    if (!noFilter && cnPendF === 'cnt') arr = arr.filter(p => p.counted === true);
    if (!noFilter && cnPendF === 'unc') arr = arr.filter(p => p.counted !== true);
    return arr;
}
function cnPendRender() {
    cnScr = 'pend';
    const arr = cnPendItems(), base = cnPendItems(true), nCnt = base.filter(p => p.counted === true).length, SHOW = 100, canE = cnCanEdit();
    const ftab = (k, l, n) => `<button type="button" class="${cnPendF === k ? 'on' : ''}" onclick="cnPendF='${k}';cnPendRender()">${l} <b>${fmtNum(n)}</b></button>`;
    const prevQ = document.getElementById('cnPQ'), keep = prevQ && document.activeElement === prevQ;
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnPendClose()" aria-label="رجوع">→</button><b>مواد لم تدخل قوائم الجرد</b><span>${fmtNum(arr.length)}</span></div>
        <div class="cn-bar"><input id="cnPQ" type="search" autocomplete="off" placeholder="ابحث عن مادة" value="${cnEsc(cnPendQ)}" oninput="cnPendQ=this.value;cnPendRender()"></div>
        <div class="cn-ptabs">${ftab('all', 'الكل', base.length)}${ftab('cnt', 'مجرودة', nCnt)}${ftab('unc', 'غير مجرودة', base.length - nCnt)}</div>
        <div class="cn-body">${arr.slice(0, SHOW).map(p => `<div class="cn-prow">
            <div class="cn-nm"><b dir="ltr">${dispNameHtml(p)}</b><small>بالمخزن: ${cnEsc(stockLabel(p))}${p.counted === true ? ' • <em class="cn-ok">مجرودة</em>' : ' • غير مجرودة'}</small></div>
            <div class="cn-pb"><button type="button" class="cn-pa" onclick="cnPendAdd(${p.id})">➕ للجرد</button><button type="button" class="cn-pm" ${canE ? '' : 'disabled'} onclick="cnMergeOpen(${p.id})">⇄ ضم</button><button type="button" class="cn-pe" aria-label="تعديل المادة" ${canE ? '' : 'disabled'} onclick="cnEditProduct(${p.id})">✏️</button><button type="button" class="cn-pd" ${canE ? '' : 'disabled'} onclick="cnDelProduct(${p.id})">🗑 حذف</button></div></div>`).join('') || '<div class="cn-empty">كل المواد دخلت قوائم الجرد.</div>'}
            ${arr.length > SHOW ? `<div class="cn-empty">يظهر أول ${SHOW} من ${fmtNum(arr.length)} — استعمل البحث.</div>` : ''}</div>`;
    if (keep) { const q = document.getElementById('cnPQ'); q.focus(); q.setSelectionRange(q.value.length, q.value.length); }
}
function cnPendClose() { cnPendOpen = false; cnHubRender(); }
async function cnPendAdd(pid) {
    const p = cnP(pid); if (!p) return;
    if (!cnLists.length) { Swal.fire({ icon: 'info', title: 'أنشئ قائمة جرد أولاً', text: 'ادخل «قوائم الجرد» وأنشئ قائمة ثم عد هنا.', confirmButtonColor: '#0f1c38' }); return; }
    if (p.counted === true && !(await askSure('المادة مجرودة سابقاً', 'هل تريد إضافتها إلى قائمة جرد رغم ذلك؟', 'نعم، أضفها'))) return;
    const retail = hasRetail(p);
    const r = await Swal.fire({ title: 'إضافة إلى قائمة جرد', showCancelButton: true, confirmButtonText: 'إضافة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38',
        html: `<div class="sw-form" style="text-align:right"><div class="sw-info" dir="ltr"><b>${cnEsc(p.name)}</b></div>
            <label>القائمة<select id="cnAl" class="swal2-input" onchange="cnAlGroups()">${cnLists.map(l => `<option value="${l.id}">${cnEsc(l.name)}</option>`).join('')}</select></label>
            <label>المجموعة<select id="cnAg" class="swal2-input"></select></label>
            <label>عدد العلب<input id="cnAq" type="number" inputmode="numeric" min="0" class="swal2-input" value="${parseInt(p.qty) || 0}"></label>
            ${retail ? `<label>عدد الأجزاء (${cnEsc(subTypeOf(p))})<input id="cnAp" type="number" inputmode="numeric" min="0" class="swal2-input" value="${parseInt(p.loose) || 0}"></label>` : ''}</div>`,
        didOpen: () => cnAlGroups(),
        preConfirm: () => { const q = document.getElementById('cnAq').value, pp = retail ? document.getElementById('cnAp').value : ''; if (q === '') { Swal.showValidationMessage('أدخل عدد العلب'); return false; } return { lid: document.getElementById('cnAl').value, gid: document.getElementById('cnAg').value, q, pp }; } });
    if (!r.isConfirmed || !r.value) return;
    const l = cnLists.find(x => x.id === r.value.lid); if (!l) return;
    const prev = cnCur; cnCur = l;
    const rows = cnUnits(p).map(u => ({ id: cnId(), gid: r.value.gid, pid, unit: u, cnt: String(Math.max(0, cnInt(u === 'part' ? r.value.pp : r.value.q))), price: cnDefPrice(p, u) || '', ts: Date.now() }));
    l.rows.push(...rows); cnTouch();
    try { if (l.apply !== false) for (const row of rows) { await cnApplyRow(row, 'cnt'); } await cnPush(l); } finally { cnCur = prev; }
    Swal.fire({ icon: 'success', title: 'أُضيفت إلى «' + l.name + '»', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
    cnPendRender();
}
function cnAlGroups() {
    const l = cnLists.find(x => x.id === document.getElementById('cnAl').value), g = document.getElementById('cnAg'); if (!l || !g) return;
    g.innerHTML = '<option value="">بدون مجموعة</option>' + (l.groups || []).map(x => `<option value="${x.id}">${cnEsc(x.name)}</option>`).join('');
}


// ---------- لقطات المخزن (قيمة المخزن بتاريخ محدد، للمالك فقط) ----------
const cnToast = t => { try { Swal.fire({ icon: 'info', title: t, toast: true, position: 'bottom', showConfirmButton: false, timer: 3500 }); } catch (e) { /* تجاهل */ } };
const CN_SN = 'diwanStockSnaps'; let cnSnaps = [];
function cnSnapLocal() { try { return JSON.parse(lsGet(CN_SN)) || []; } catch (e) { return []; } }
function cnSnapCalc() {   // من المخزن الحالي: المواد الموجودة غير المؤرشفة
    const live = products.filter(p => !p.arch && ((parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0));
    let cost = 0, saleC = 0, saleAll = 0, noCost = 0;
    live.forEach(p => {
        const v = typeof exMkVal === 'function' ? exMkVal(p) : null;
        const price = parseFloat(p.price) || 0, q = parseInt(p.qty) || 0, lo = parseInt(p.loose) || 0, sc = (typeof subCountOf === 'function' ? subCountOf(p) : 0) || 0;
        saleAll += q * price + (sc > 1 ? lo * (parseFloat(p.subPrice) || price / sc) : 0);
        if (v) { cost += v.cost; saleC += v.sale; } else noCost++;
    });
    return { n: live.length, counted: live.filter(p => p.counted === true).length, noCost, cost: Math.round(cost), saleCosted: Math.round(saleC), saleAll: Math.round(saleAll) };
}
async function cnSnapLoad() {
    cnSnaps = cnSnapLocal();
    if (cloudReady() && navigator.onLine) {
        try {
            const snap = await db.collection('pharmacy_snaps').get(), m = new Map(cnSnaps.map(x => [x.id, x]));
            snap.forEach(d => { const x = d.data(); if (x && x.id) m.set(x.id, x); });
            cnSnaps = [...m.values()]; lsSet(CN_SN, JSON.stringify(cnSnaps));
        } catch (e) { /* القواعد غير منشورة بعد أو لا اتصال: تبقى النسخة المحلية */ }
    }
    cnSnaps.sort((a, b) => String(b.ts || '').localeCompare(String(a.ts || '')));
}
async function cnSnapOpen() {
    if (userRole !== 'owner') return;
    cnScr = 'snaps';
    await cnBusy('تحميل اللقطات', cnSnapLoad, { after: 400 });
    cnSnapRender();
}
function cnSnapRender() {
    cnScr = 'snaps';
    const sg = v => (v < 0 ? '−' : v > 0 ? '+' : '') + fmtNum(Math.abs(v));
    const rows = cnSnaps.map((x, i) => {
        const pv = cnSnaps[i + 1], d = pv ? x.cost - pv.cost : null;
        return `<div class="cn-li"><div><b>${cnEsc(x.label || fmtDateDMY(x.date))}</b><small>${cnEsc(fmtDateDMY(x.date))} • ${fmtNum(x.n)} مادة • مجرودة ${fmtNum(x.counted)} • بلا كلفة ${fmtNum(x.noCost)}</small>
            <small>بالكلفة ${fmtNum(x.cost)} • بسعر البيع ${fmtNum(x.saleAll)}${d === null ? '' : ' • الفرق عن السابقة ' + sg(d)}</small></div>
            <button type="button" class="cn-del" aria-label="حذف اللقطة" onclick="cnSnapDel('${x.id}')">${typeof ICONS !== 'undefined' && ICONS.trash ? ICONS.trash : '×'}</button></div>`;
    }).join('');
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnHubRender()" aria-label="رجوع">→</button><b>لقطات المخزن</b><span></span></div>
        <div class="cn-body"><button type="button" class="cn-new" onclick="cnSnapTake()">أخذ لقطة الآن</button>
        <button type="button" class="cn-new" onclick="cnDiffOpen()">تفاصيل الفرق عن قائمة الجرد</button>
        <button type="button" class="cn-new" onclick="cnVarOpen()">تقرير فروقات الجرد (للقوائم المثبّتة)</button>
        ${rows || '<small class="cn-stn">لا توجد لقطات بعد.</small>'}
        <small class="cn-stn">تُحسب القيمة من المخزن الحالي (العلب والأجزاء)، وتُحفظ بتاريخها ولا تتغير بعد ذلك.<br>«بالكلفة» تشمل المواد التي لها سعر شراء وسعر بيع فقط.<br>«بسعر البيع» تشمل كل المواد الموجودة.</small></div>`;
}
async function cnSnapTake() {
    if (userRole !== 'owner') return;
    if (cnStale()) { cnToast('انتظر اكتمال تحديث المخزن ثم أعد المحاولة'); return; }
    const r = await Swal.fire({ title: 'أخذ لقطة للمخزن', showCancelButton: true, confirmButtonText: 'حفظ اللقطة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38',
        html: `<div class="sw-form"><label>الاسم<input id="cnSnN" class="swal2-input" value="${fmtDateDMY(todayLocalISO())}"></label><label>التاريخ<input id="cnSnD" type="date" class="swal2-input" value="${todayLocalISO()}"></label></div>`,
        didOpen: () => { const n = document.getElementById('cnSnN'), d = document.getElementById('cnSnD'); let auto = n.value; d.addEventListener('change', () => { if (n.value === auto) { auto = fmtDateDMY(d.value) || auto; n.value = auto; } }); },   // الاسم الافتراضي تاريخ اللقطة، ويتبع تغيير التاريخ ما دام لم يُعدَّل يدوياً
        preConfirm: () => { const d = document.getElementById('cnSnD').value || todayLocalISO(); return { n: document.getElementById('cnSnN').value.trim() || fmtDateDMY(d), d }; } });
    if (!r.isConfirmed || !r.value) return;
    const c = cnSnapCalc(), ts = new Date().toISOString();
    const rec = Object.assign({ id: 's' + ts.replace(/\D/g, '').slice(0, 14) + Math.random().toString(36).slice(2, 5), date: r.value.d, label: r.value.n, ts, by: typeof actorName === 'function' ? actorName() : '' }, c);
    await cnBusy('حفظ اللقطة', async () => {
        cnSnaps = cnSnapLocal(); cnSnaps.unshift(rec); lsSet(CN_SN, JSON.stringify(cnSnaps));
        if (cloudReady()) { try { await db.collection('pharmacy_snaps').doc(rec.id).set(rec); } catch (e) { cnToast('حُفظت اللقطة على هذا الجهاز فقط. انشر قواعد Firestore الجديدة لحفظها بالسحابة'); } }
    }, { heavy: true, text: 'جاري الحفظ...' });
    cnSnaps.sort((a, b) => String(b.ts || '').localeCompare(String(a.ts || ''))); cnSnapRender();
}
async function cnSnapDel(id) {
    if (!(await askSure('حذف اللقطة؟', 'تُحذف هذه اللقطة نهائياً ولا يتأثر المخزن.', 'حذف'))) return;
    cnSnaps = cnSnaps.filter(x => x.id !== id); lsSet(CN_SN, JSON.stringify(cnSnaps));
    if (cloudReady()) { try { await db.collection('pharmacy_snaps').doc(id).delete(); } catch (e) { /* تجاهل */ } }
    cnSnapRender();
}

// ---------- تفاصيل الفرق: قائمة الجرد مقابل المخزن الحالي (للمالك) ----------
function cnDiffCalc(l) {
    cnFollowLocal(l);   // القائمة غير المفتوحة قد لا تكون لحقت المخزن بعد: نُحدّثها قبل المقارنة
    const unitSys = (p, u) => u === 'part' ? (parseInt(p.loose) || 0) : (parseInt(p.qty) || 0);
    const unitPr = (p, u) => { const pr = parseFloat(p.price) || 0; if (u !== 'part') return pr; const sc = (typeof subCountOf === 'function' ? subCountOf(p) : 0) || 0; return sc > 1 ? (parseFloat(p.subPrice) || pr / sc) : 0; };
    const byId = new Map(products.map(p => [p.id, p])), live = p => p && !p.arch;
    const out = [], seen = new Set(); let tl = 0, ts = 0;
    (l.rows || []).forEach(r => {
        const p = byId.get(r.pid), u = r.unit === 'part' ? 'part' : 'pack', empty = r.cnt === '' || r.cnt == null, cnt = cnNum(r.cnt), pr = cnNum(r.price);
        seen.add(r.pid + '|' + u);
        const sys = live(p) ? unitSys(p, u) : 0, cp = p ? unitPr(p, u) : 0, lv = cnt * pr, sv = sys * cp;
        tl += lv; ts += sv;
        const why = [];
        if (!p) why.push('المادة غير موجودة'); else if (!live(p)) why.push('مادة مؤرشفة');
        else if (empty) why.push('في القائمة بلا عدد (لم يُجرد)');
        else { if (cnt !== sys) why.push('العدد يختلف'); if (Math.abs(pr - cp) > 0.5) why.push('السعر يختلف'); }
        if (Math.abs(lv - sv) >= 1) out.push({ p, u, lc: cnt, sc: sys, lp: pr, cp, d: lv - sv, why: why.join(' + ') || 'فرق تقريب' });
    });
    products.forEach(p => { if (!live(p)) return; ['pack', 'part'].forEach(u => {
        const sys = unitSys(p, u), cp = unitPr(p, u); if (!(sys > 0) || !(cp > 0) || seen.has(p.id + '|' + u)) return;
        ts += sys * cp; out.push({ p, u, lc: 0, sc: sys, lp: 0, cp, d: -sys * cp, why: 'غير مضافة بالقائمة' });
    }); });
    out.sort((a, b) => Math.abs(b.d) - Math.abs(a.d));
    return { tl: Math.round(tl), ts: Math.round(ts), rows: out };
}
async function cnDiffOpen() {
    if (!cnLocal().length) { try { await cnBusy('تحميل قوائم الجرد', cnLoad, { after: 300 }); } catch (e) { /* تجاهل */ } }   // لم تُحمَّل القوائم على هذا الجهاز بعد: نجلبها من السحابة
    const ls = cnLocal(); if (!ls.length) { cnToast(navigator.onLine ? 'لا توجد قوائم جرد' : 'لا اتصال، تعذّر تحميل قوائم الجرد'); return; }
    let l = ls[0];
    if (ls.length > 1) {
        const opts = {}; ls.forEach(x => { opts[x.id] = x.name + ' • ' + fmtDateDMY(x.date); });
        const r = await Swal.fire({ title: 'اختر قائمة الجرد', input: 'select', inputOptions: opts, inputValue: ls[0].id, showCancelButton: true, confirmButtonText: 'مقارنة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
        if (!r.isConfirmed) return; l = ls.find(x => x.id === r.value) || l;
    }
    cnDiffRender(l);
}
function cnDiffRender(l) {
    if (cnStale()) { cnToast('المخزن لم يكتمل تحديثه بعد، قد تتغير الأرقام'); }
    cnScr = 'diff';
    const D = cnDiffCalc(l), sg = v => (v < 0 ? '−' : v > 0 ? '+' : '') + fmtNum(Math.abs(Math.round(v))), SHOW = 40;
    const rows = D.rows.slice(0, SHOW).map(x => `<div class="cn-li"${x.p ? ` role="button" onclick="cnUncOpen('${x.p.id}')"` : ''}><div><b>${cnEsc(x.p ? dispName(x.p, x.u === 'part') : 'مادة محذوفة')}</b>
        <small>القائمة: ${fmtNum(x.lc)} × ${fmtNum(x.lp)} • المخزن: ${fmtNum(x.sc)} × ${fmtNum(x.cp)}</small><small>${cnEsc(x.why)}</small></div><b>${sg(x.d)}</b></div>`).join('');
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnSnapRender()" aria-label="رجوع">→</button><b>تفاصيل الفرق</b><span></span></div>
        <div class="cn-body"><div class="cn-sthead"><small>${cnEsc(l.name)} • ${cnEsc(fmtDateDMY(l.date))}</small></div>
        <div class="cn-stl"><span>قيمة القائمة</span><b>${fmtNum(D.tl)}</b></div>
        <div class="cn-stl"><span>قيمة المخزن الحالي (بسعر البيع)</span><b>${fmtNum(D.ts)}</b></div>
        <div class="cn-stl"><span>الفرق (القائمة − المخزن)</span><b>${sg(D.tl - D.ts)}</b></div>
        ${rows || '<small class="cn-stn">لا توجد فروقات.</small>'}
        ${D.rows.length > SHOW ? `<small class="cn-stn">يُعرض أكبر ${SHOW} فرقاً من ${fmtNum(D.rows.length)}.</small>` : ''}
        <small class="cn-stn">اضغط على المادة لفتح بطاقة تعديلها.<br>الفرق لكل مادة = (عدد القائمة × سعرها) − (عدد المخزن × سعره الحالي).<br>تُحسب المقارنة على المخزن الحالي، فقد تختلف عن لقطة محفوظة بتاريخ سابق.</small></div>`;
}

// ---------- فحص تخزين قوائم الجرد على هذا الجهاز ----------
async function cnStorageCheck() {
    const kb = n => fmtNum(Math.round(n / 1024)) + ' ك.ب';
    let d = {}; try { d = await BigStore.diag(); } catch (e) { /* تجاهل */ }
    const raw = lsGet(CN_LS), lists = (() => { try { return JSON.parse(raw) || []; } catch (e) { return null; } })();
    let rt = 'لم يُفحص';
    try { const k = 'diwanCnProbe', v = String(Date.now()); localStorage.setItem(k, v); rt = localStorage.getItem(k) === v ? 'سليم' : 'القراءة لا تطابق الكتابة'; localStorage.removeItem(k); } catch (e) { rt = 'فشلت الكتابة (الذاكرة ممتلئة أو ممنوعة)'; }
    const rows = [
        ['نسخة القوائم على الجهاز', raw ? (lists ? fmtNum(lists.length) + ' قائمة، ' + kb(raw.length) : 'تالفة (تعذّرت قراءتها)') : 'غير موجودة'],
        ['مجموع ذاكرة الجهاز المستعملة', d.lsBytes ? kb(d.lsBytes) + ' من نحو ' + kb(d.lsLimit || 5e6) : '—'],
        ['اختبار الكتابة والقراءة', rt],
        ['حماية التخزين من المسح', d.persisted === true ? 'مفعّلة' : d.persisted === false ? 'غير مفعّلة' : 'غير معروفة'],
        ['آخر تحميل للقوائم من السحابة', lsGet('diwanCnLoadedAt') ? new Date(+lsGet('diwanCnLoadedAt')).toLocaleString('en-GB') : 'لم يُسجَّل بعد']
    ];
    (d.top || []).slice(0, 5).forEach(t => rows.push(['أكبر مفتاح: ' + t[0], kb(t[1])]));
    try {   // أي حقول المواد تشغل أكبر مساحة (لتقرير التقليل بالأرقام لا بالتخمين)
        const sz = {}; let tot = 0;
        products.forEach(p => { for (const k in p) { const n = k.length + JSON.stringify(p[k] === undefined ? null : p[k]).length + 4; sz[k] = (sz[k] || 0) + n; tot += n; } });
        rows.push(['عدد المواد • متوسط حجم المادة', fmtNum(products.length) + ' • ' + fmtNum(products.length ? Math.round(tot / products.length) : 0) + ' حرف']);
        Object.entries(sz).sort((a, b) => b[1] - a[1]).slice(0, 6).forEach(([k, n]) => rows.push(['حقل المواد: ' + k, kb(n) + ' (' + (tot ? Math.round(n * 100 / tot) : 0) + '%)']));
    } catch (e) { /* تجاهل */ }   // أكبر ما يشغل ذاكرة الجهاز
    Swal.fire({ title: 'فحص تخزين الجهاز', confirmButtonText: 'إغلاق', html: '<div class="sw-form">' + rows.map(r => `<div class="cn-stl"><span>${cnEsc(r[0])}</span><b>${cnEsc(r[1])}</b></div>`).join('') + '</div>' });
}

// ---------- تقرير فروقات الجرد: المجرود مقابل عدد النظام وقت التثبيت (بالدينار، مع سبب لكل مادة) ----------
const CN_RSN = ['غير معروف', 'منتهية الصلاحية', 'تالفة', 'خطأ إدخال', 'بيع غير مسجّل'];
function cnVarCalc(l) {
    const out = []; let noBase = 0, same = 0;
    (l.rows || []).forEach(r => {
        if (r.cnt === '' || r.cnt == null) return;
        const base = r.fz !== undefined && r.fz !== '' ? r.fz : r.sys;   // عدد النظام وقت التثبيت، أو قبل إدخال الجرد
        if (base === undefined || base === '' || base === null) { noBase++; return; }
        const d = cnNum(r.cnt) - cnNum(base);
        if (!d) { same++; return; }
        out.push({ r, p: cnP(r.pid), base: cnNum(base), cnt: cnNum(r.cnt), d, v: Math.round(d * cnNum(r.price)) });
    });
    out.sort((a, b) => Math.abs(b.v) - Math.abs(a.v));
    const sh = out.filter(x => x.v < 0), su = out.filter(x => x.v > 0), sum = a => a.reduce((t, x) => t + x.v, 0);
    return { rows: out, noBase, same, shN: sh.length, suN: su.length, shV: sum(sh), suV: sum(su), net: sum(out) };
}
async function cnVarOpen() {
    if (userRole !== 'owner') return;
    if (!cnLocal().length) { try { await cnBusy('تحميل قوائم الجرد', cnLoad, { after: 300 }); } catch (e) { /* تجاهل */ } }
    const ls = cnLocal().filter(x => x.frozen);
    if (!ls.length) { cnToast('لا توجد قائمة مثبّتة. ثبّت القائمة من إعداداتها قبل بدء الجرد الفعلي'); return; }
    let l = ls[0];
    if (ls.length > 1) {
        const opts = {}; ls.forEach(x => { opts[x.id] = x.name + ' • ' + fmtDateDMY(x.date); });
        const r = await Swal.fire({ title: 'اختر القائمة', input: 'select', inputOptions: opts, inputValue: ls[0].id, showCancelButton: true, confirmButtonText: 'عرض', cancelButtonText: 'إلغاء' });
        if (!r.isConfirmed) return; l = ls.find(x => x.id === r.value) || l;
    }
    cnVarRender(l.id);
}
function cnVarRender(lid) {
    cnScr = 'var'; const l = cnLocal().find(x => x.id === lid); if (!l) return;
    const V = cnVarCalc(l), sg = v => (v < 0 ? '−' : v > 0 ? '+' : '') + fmtNum(Math.abs(v)), SHOW = 60;
    const byR = {}; V.rows.forEach(x => { const k = x.r.rs || 'بلا سبب'; byR[k] = (byR[k] || 0) + x.v; });
    const rows = V.rows.slice(0, SHOW).map(x => `<div class="cn-li"><div role="button" onclick="cnUncOpen('${x.r.pid}')"><b>${cnEsc(x.p ? dispName(x.p, x.r.unit === 'part') : 'مادة محذوفة')}</b>
        <small>النظام ${fmtNum(x.base)} ← المجرود ${fmtNum(x.cnt)} • ${x.d < 0 ? 'نقص' : 'زيادة'} ${fmtNum(Math.abs(x.d))}</small>
        <select aria-label="سبب الفرق" onchange="cnVarReason('${l.id}','${x.r.id}',this.value)"><option value="">السبب: غير محدد</option>${CN_RSN.map(z => `<option value="${z}" ${x.r.rs === z ? 'selected' : ''}>${z}</option>`).join('')}</select></div><b>${sg(x.v)}</b></div>`).join('');
    document.getElementById('cnBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="cnSnapRender()" aria-label="رجوع">→</button><b>تقرير الفروقات</b><span></span></div>
        <div class="cn-body"><div class="cn-sthead"><small>${cnEsc(l.name)} • مثبّتة منذ ${cnEsc(fmtDateDMY(l.frozenAt) || '')}</small></div>
        <div class="cn-stl"><span>النواقص (${fmtNum(V.shN)} مادة)</span><b>${sg(V.shV)}</b></div>
        <div class="cn-stl"><span>الزيادات (${fmtNum(V.suN)} مادة)</span><b>${sg(V.suV)}</b></div>
        <div class="cn-stl"><span>الصافي</span><b>${sg(V.net)}</b></div>
        <div class="cn-stl"><span>مواد مطابقة لعدد النظام</span><b>${fmtNum(V.same)}</b></div>
        ${Object.keys(byR).map(k => `<div class="cn-stl"><span>${cnEsc(k)}</span><b>${sg(byR[k])}</b></div>`).join('')}
        ${rows || '<small class="cn-stn">لا توجد فروقات بعد. غيّر أعداد القائمة المثبّتة بحسب الجرد الفعلي.</small>'}
        ${V.rows.length > SHOW ? `<small class="cn-stn">يُعرض أكبر ${SHOW} فرقاً بالقيمة من ${fmtNum(V.rows.length)}.</small>` : ''}
        <small class="cn-stn">الفرق = (المجرود − عدد النظام وقت التثبيت) × سعر السطر.<br>اضغط على اسم المادة لفتح بطاقتها.${V.noBase ? '<br>لا يوجد عدد نظام محفوظ لـ ' + fmtNum(V.noBase) + ' مادة، فلم تدخل بالتقرير.' : ''}</small></div>`;
}
function cnVarReason(lid, rid, v) {
    const l = cnLists.find(x => x.id === lid) || cnLocal().find(x => x.id === lid); if (!l) return;
    const r = (l.rows || []).find(x => x.id === rid); if (!r) return;
    r.rs = v || ''; if (!r.rs) delete r.rs;
    const keep = cnCur; cnCur = l; try { cnTouch(); } finally { cnCur = keep; }
    cnVarRender(lid);
}
// ---------- إعدادات القائمة ----------
async function cnSettings() {
    const l = cnCur; if (!l) return;
    const r = await Swal.fire({ title: 'إعدادات القائمة', showCancelButton: true, showDenyButton: true, confirmButtonText: 'حفظ', denyButtonText: 'حذف القائمة', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38', denyButtonColor: '#b91c1c',
        html: `<div class="sw-form"><label>اسم القائمة<input id="cnSn" class="swal2-input" value="${cnEsc(l.name)}"></label><label>التاريخ<input id="cnSd" type="date" class="swal2-input" value="${cnEsc(l.date || todayLocalISO())}"></label>
            <label class="cn-sw" style="margin-top:8px"><input type="checkbox" id="cnSa" ${l.apply !== false ? 'checked' : ''}><span>اعتماد الأعداد والأسعار على المخزن</span></label>
            <small style="display:block;color:#64748b;margin-top:6px">عند الإيقاف تبقى الأعداد في القائمة فقط ولا تغيّر المخزن.</small>
            <label class="cn-sw"><input type="checkbox" id="cnSf" ${l.frozen ? 'checked' : ''}><span>تثبيت الأعداد (إيقاف متابعة المخزن)</span></label>
            <small class="cn-stn">${l.frozen ? 'مثبّتة منذ ' + cnEsc(fmtDateDMY(l.frozenAt) || '') + '. ' : ''}عند التثبيت تبقى أعداد القائمة كما هي ولا تتغير بالبيع أو الشراء، ويُحفظ عدد النظام وقتها. عند الإيقاف تعود متابعة المخزن.</small>
            ${(l.trash || []).length ? `<button type="button" class="swal2-styled" style="margin:10px 0 0" onclick="Swal.close();cnRestoreRows()">المواد المحذوفة (${new Set((l.trash || []).map(t => t.pid)).size})</button>` : ''}</div>`,
        preConfirm: () => ({ n: document.getElementById('cnSn').value.trim() || l.name, d: document.getElementById('cnSd').value || l.date, a: document.getElementById('cnSa').checked, f: document.getElementById('cnSf').checked }) });
    if (r.isConfirmed && r.value) { l.name = r.value.n; l.date = r.value.d; l.apply = r.value.a;
        if (r.value.f && !l.frozen) { try { cnWithMaps(() => cnFollow(l)); l.rows.forEach(x => { const c = cnSysOf(x); x.fz = c === null ? '' : c; }); } catch (e) { /* تجاهل */ } l.frozen = true; l.frozenAt = new Date().toISOString(); }   // لقطة: عدد النظام وقت التثبيت
        else if (!r.value.f && l.frozen) { l.frozen = false; l.frozenAt = ''; }
        cnTouch(); cnListRender(); }
    else if (r.isDenied) {
        if (!(await askSure('حذف قائمة الجرد «' + l.name + '»؟', 'لا يتأثر المخزن، لكن القائمة تُحذف نهائياً.', 'حذف'))) return;
        cnLists = cnLists.filter(x => x.id !== l.id); cnStoreLocal();
        if (cloudReady()) { try { await db.collection('pharmacy_counts').doc(l.id).delete(); } catch (e) { /* تجاهل */ } }
        cnCur = null; cnIndexRender();
    }
}

// ---------- الطباعة وExcel ----------
function cnUnitLabel(p, r) { return r.unit === 'part' ? subTypeOf(p) : 'قطعة'; }
const cnOptHtml = () => `<label>طريقة احتساب الجرد<select id="cnPm" class="swal2-input"><option value="cur">كما هو (علبة بسعر العلبة وجزء بسعر الجزء)</option><option value="parts">كل شيء بالأجزاء (تحويل العلب إلى أجزاء)</option><option value="prio">حسب أولوية العلبة أو الجزء لكل مادة</option></select></label>
    <label class="cn-sw"><input type="checkbox" id="cnPz"><span>إخفاء المواد ذات العدد صفر</span></label>
    <label class="cn-sw"><input type="checkbox" id="cnPb"><span>بدون أعداد (لأملأها بخط اليد)</span></label>`;
const cnOptRead = () => ({ mode: document.getElementById('cnPm').value, hz: document.getElementById('cnPz').checked, blank: document.getElementById('cnPb').checked });
async function cnPrintDialog() {
    const l = cnCur; if (!l) return;
    const r = await Swal.fire({ title: 'طباعة قائمة الجرد', showCancelButton: true, confirmButtonText: 'معاينة وطباعة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38',
        html: `<div class="sw-form"><label>المجموعة<select id="cnPg" class="swal2-input"><option value="all">كل المجموعات</option>${l.groups.map(g => `<option value="${g.id}">${cnEsc(g.name)}</option>`).join('')}${l.rows.some(x => x.gid === '') ? '<option value="_">بدون مجموعة</option>' : ''}</select></label>
            ${cnOptHtml()}
            <label class="cn-sw"><input type="checkbox" id="cnPp"><span>كل مجموعة في صفحة جديدة</span></label></div>`,
        preConfirm: () => ({ g: document.getElementById('cnPg').value, pg: document.getElementById('cnPp').checked, ...cnOptRead() }) });
    if (!r.isConfirmed || !r.value) return;
    cnPrint(r.value);
}
function cnSections(l, gsel, o) {
    cnNormalize(l); o = o || {};
    const gids = [...l.groups.map(g => g.id), ''];
    const keep = r => products.some(p => p.id === r.pid) && !(o.hz && r.cnt !== '' && r.cnt != null && cnNum(r.cnt) === 0);
    return gids.filter(g => gsel === 'all' || (gsel === '_' ? g === '' : g === gsel)).map(g => ({ gid: g, name: cnGroupName(l, g), rows: l.rows.filter(r => r.gid === g && keep(r)) })).filter(s => s.rows.length);
}
function cnPrint(o) {
    const l = cnCur, secs = cnSections(l, o.g, o), mode = o.mode || 'cur';
    if (!secs.length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد للطباعة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); return; }
    let html = '', grand = 0;
    secs.forEach((s, si) => {
        const ord = []; s.rows.forEach(r => { if (!ord.includes(r.pid)) ord.push(r.pid); });
        const rowsHtml = cnView(s.rows, mode, o.blank).map(({ r, v }) => { const p = cnP(r.pid), u = v ? v.unit : r.unit, pr = v ? v.price : cnNum(r.price); if (v && !o.blank) grand += v.total;
            return `<tr><td class="num">${ord.indexOf(r.pid) + 1}</td><td dir="ltr" style="text-align:left">${cnEsc(dispName(p, u === 'part'))}</td><td>${cnEsc(u === 'part' ? subTypeOf(p) : 'قطعة')}</td><td class="num">${v && !o.blank ? fmtNum(v.cnt) : ''}</td><td class="num">${pr ? fmtNum(pr) : ''}</td><td class="num">${v && !o.blank ? fmtNum(v.total) : ''}</td></tr>`; }).join('');
        const gsum = o.blank ? '' : `<tr class="tot"><td colspan="5">مجموع ${cnEsc(s.name)}</td><td class="num">${fmtNum(cnValSum(s.rows, mode))}</td></tr>`;
        html += `<h3 class="cn-ph ${o.pg && si > 0 ? 'cn-pg' : ''}">${cnEsc(s.name)}</h3><table class="rv-tb"><thead><tr><th>ت</th><th>اسم المادة</th><th>الوحدة</th><th>العدد</th><th>السعر</th><th>المجموع</th></tr></thead><tbody>${rowsHtml}${gsum}</tbody></table>`;
    });
    if (!o.blank && secs.length > 1) html += `<table class="rv-tb"><tbody><tr class="tot"><td>المجموع الكلي للقائمة</td><td class="num">${fmtNum(grand)}</td></tr></tbody></table>`;
    openReport({ title: l.name, html, lines: [], csvName: 'x', fileName: 'Al-Diwan-Pharmacy_Inventory_' + (l.date || todayLocalISO()), xlsx: () => cnExcel({ ...o, g: 'all' }) });
}
function cnExcelBuild(l, o) {
    o = o || {}; const mode = o.mode || 'cur';
    const C = { al: 'center', fill: true }, rows = []; let k = 0;
    const secs = cnSections(l, o.g || 'all', o);
    secs.forEach(s => {
        const ord = []; s.rows.forEach(r => { if (!ord.includes(r.pid)) ord.push(r.pid); });
        cnView(s.rows, mode, o.blank).forEach(({ r, v }) => {
            const p = cnP(r.pid), u = v ? v.unit : r.unit; k++; const n = k + 1;
            rows.push([{ v: ord.indexOf(r.pid) + 1, s: C }, { v: dispName(p, u === 'part'), s: { al: 'left', fill: true } }, { v: u === 'part' ? subTypeOf(p) : 'قطعة', s: C }, v && !o.blank ? { v: v.cnt, s: { ...C, fmt: '0' } } : { v: '', s: { ...C, fmt: '0' } },
                { v: v ? v.price : cnNum(r.price), s: { ...C, fmt: '#,##0' } }, { v: v && !o.blank ? v.total : '', f: 'IF(D' + n + '="","",D' + n + '*E' + n + ')', s: { ...C, fmt: '#,##0' } }, { v: s.name, s: C }]);
        });
    });
    const w = [5, 64, 14, 12, 16, 18, 22];
    return xlBuild({ name: 'قائمة الجرد', tab: 'FF00B0F0', zoom: 85, freeze: true, defH: 16, cols: w.map(x => ({ w: x })), head: ['ت', 'اسم المادة', 'الوحدة', 'العدد', 'السعر', 'المجموع', 'المجموعة'], hdr: {}, rows, table: 'Table_Inventory' });
}
async function cnExcel(o) {
    const l = cnCur; if (!l) return;
    if (!l.rows.length) { Swal.fire({ icon: 'info', title: 'القائمة فارغة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); return; }
    if (!o) {
        const r = await Swal.fire({ title: 'تصدير Excel', showCancelButton: true, confirmButtonText: 'تصدير', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', html: `<div class="sw-form">${cnOptHtml()}</div>`, preConfirm: cnOptRead });
        if (!r.isConfirmed || !r.value) return; o = r.value;
    }
    if (l.rows.length > CN_BIG) return cnBusy('تجهيز ملف Excel', async () => { const b = cnExcelBuild(l, o); return downloadFile('Al-Diwan-Pharmacy_Inventory_' + (l.date || todayLocalISO()) + '.xlsx', b, b.type); }, { heavy: true, text: 'جاري التصدير...' });
    const b = cnExcelBuild(l, o); return downloadFile('Al-Diwan-Pharmacy_Inventory_' + (l.date || todayLocalISO()) + '.xlsx', b, b.type);
}

// ---------- ربط الزر الحالي (الجرد) بالقائمة الجديدة ----------
var cnOrigInventory = openInventory;
openInventory = function () { cnHub(); };

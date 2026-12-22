// ============================================================================
// المتابعات: وعود مندوبي الإعلام الدوائي (بونص على طلب) والمواد المأخوذة للتبديل (أمانات).
// للمدير دائماً، ولغيره بصلاحية «followups». التخزين: pharmacy_followups (سحابة تدريجية) + نسخة محلية.
// ============================================================================
const FU_LS = 'diwanFollowups', FU_DAYS_LS = 'diwanFuDays', FU_SEEN_LS = 'diwanFuSeen';
let fuAll = [], fuTab = 'miss', fuSeg = 'open', fuScr = 'list', fuOpenFlag = false, fuForm = null, fuRepQ = '', fuFound = [];
const fuEsc = s => escapeHtml(String(s == null ? '' : s));
const fuId = () => 'fu' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
const fuNum = v => parseFloat(String(v || '').replace(/[,،\s]/g, '')) || 0;
const fuInt = v => parseInt(v) || 0;
function fuAllowed() { return userRole === 'owner' || (typeof can === 'function' && can('followups')); }
function fuStockOk() { return userRole === 'owner' || can('stockEdit') || can('sell'); }
function fuDays() { const n = parseInt(lsGet(FU_DAYS_LS)); return n > 0 ? n : 7; }
function fuDaysSet(v) { const n = parseInt(v); if (n > 0 && n <= 365) { lsSet(FU_DAYS_LS, String(n)); fuBadge(); if (fuOpenFlag && fuScr === 'list') fuListRender(); } }
function fuAgo(iso) { if (!iso) return 0; const a = new Date(String(iso).slice(0, 10) + 'T00:00:00'), b = new Date(todayLocalISO() + 'T00:00:00'); return Math.max(0, Math.round((b - a) / 864e5)); }

// ---------- الحالات ----------
const FU_PST = { wait_pull: ['بانتظار السحب', 'wp'], wait_bonus: ['بانتظار البونص', 'wb'], received: ['تم الاستلام', 'ok'], failed: ['لم يُوفِ', 'bad'] };
const FU_LST = { open: ['غير مُعادة', 'wb'], returned: ['أُعيدت', 'ok'], settled: ['سُوّيت بتعويض', 'ok'] };
const fuIsOpen = r => r.type === 'promise' ? (r.status === 'wait_pull' || r.status === 'wait_bonus') : r.status === 'open';
const fuSince = r => r.type === 'promise' ? (r.status === 'wait_bonus' ? (r.pulledAt || r.date) : r.date) : r.date;
const fuOverdue = r => fuIsOpen(r) && fuAgo(fuSince(r)) >= fuDays();
function fuOverdueCount() { fuLoadLocal(); return fuAll.filter(fuOverdue).length; }

// ---------- التخزين ----------
function fuLocal() { try { return (JSON.parse(lsGet(FU_LS)) || []).filter(x => x && x.id); } catch (e) { return []; } }
function fuLoadLocal() { if (!fuAll.length || !fuOpenFlag) fuAll = fuLocal(); }
function fuStore() { lsSet(FU_LS, JSON.stringify(fuAll)); }
function fuSort() { fuAll.sort((a, b) => String(b.date || '').localeCompare(String(a.date || '')) || String(b.ts || '').localeCompare(String(a.ts || ''))); }
// حذف معلّق: معرّفات حُذفت محلياً وتعذّر حذفها من السحابة؛ لا تُعاد عند التحميل، ويُعاد الحذف تلقائياً
function dqGet(k) { try { const a = JSON.parse(lsGet(k)); return Array.isArray(a) ? a : []; } catch (e) { return []; } }
function dqAdd(k, id) { if (typeof cloudReady === 'function' && !cloudReady()) return; const a = dqGet(k); if (!a.includes(id)) { a.push(id); lsSet(k, JSON.stringify(a)); } }
function dqDone(k, id) { lsSet(k, JSON.stringify(dqGet(k).filter(x => x !== id))); }
async function dqFlush(k, coll) {
    if (!cloudReady() || !navigator.onLine) return;
    for (const id of dqGet(k)) { try { await fsWrite(db.collection(coll).doc(id).delete()); dqDone(k, id); } catch (e) { /* يُعاد لاحقاً */ } }
}
async function fuLoad() {
    const m = new Map(fuLocal().map(x => [x.id, x]));
    if (cloudReady() && navigator.onLine) {
        try {
            const r1 = await cloudDelta('fu', 'pharmacy_followups', m.size > 0, 3, 24, c => c);
            if (r1) {
                const seen = new Set();
                r1.snap.forEach(d => { const x = d.data(); if (!x || !x.id) return; seen.add(x.id); const l = m.get(x.id); if (!l || String(x.upd || '') >= String(l.upd || '')) { delete x._su; m.set(x.id, { ...x, sy: 1 }); } });
                if (r1.full) [...m.values()].forEach(l => { if (l.sy && !seen.has(l.id)) m.delete(l.id); });   // حُذف من جهاز آخر
            }
        } catch (e) { /* القاعدة قد لا تكون مضافة بعد */ }
    }
    try { await dqFlush('diwanFuDelQ', 'pharmacy_followups'); } catch (e) { /* تجاهل */ }
    const dq = new Set(dqGet('diwanFuDelQ')); fuAll = [...m.values()].filter(x => !dq.has(x.id)); fuSort(); fuStore();
}
async function fuPut(rec) {
    rec.upd = new Date().toISOString(); delete rec.sy;
    fuAll = fuAll.filter(x => x.id !== rec.id); fuAll.unshift(rec); fuSort(); fuStore();
    if (cloudReady()) { try { const { sy, ...c } = rec; await fsSet(db.collection('pharmacy_followups').doc(rec.id), c); rec.sy = 1; fuStore(); } catch (e) { lsSet('diwanNeedsPush', '1'); return false; } }
    return true;
}
async function fuRemove(id) {
    fuAll = fuAll.filter(x => x.id !== id); fuStore(); dqAdd('diwanFuDelQ', id);
    if (cloudReady()) { try { await fsWrite(db.collection('pharmacy_followups').doc(id).delete()); dqDone('diwanFuDelQ', id); } catch (e) { return false; } }
    return true;
}

// ---------- الشارة والتنبيه ----------
function fuBadge() {
    const el = document.getElementById('homeFuCount'); if (!el) return;
    if (!fuAllowed()) { el.style.display = 'none'; return; }
    const n = fuOverdueCount(); el.innerText = n; el.style.display = n ? 'flex' : 'none';
}
function fuRemind() {   // تنبيه مرة باليوم عند فتح التطبيق
    try {
        if (!fuAllowed()) return; const n = fuOverdueCount(); if (!n) return;
        const t = todayLocalISO(); if (lsGet(FU_SEEN_LS) === t) return; lsSet(FU_SEEN_LS, t);
        Swal.fire({ icon: 'warning', title: 'متابعات متأخرة', html: `لديك <b>${fmtNum(n)}</b> من المتابعات تجاوزت مدة التذكير.`, showCancelButton: true, confirmButtonText: 'عرضها', cancelButtonText: 'لاحقاً', confirmButtonColor: '#0f1c38' }).then(r => { if (r.isConfirmed) fuOpen(true); });
    } catch (e) { /* تجاهل */ }
}
setTimeout(() => { try { fuLoadLocal(); fuBadge(); } catch (e) { /* تجاهل */ } }, 2500);
setTimeout(() => { try { if (typeof isFirebaseReady !== 'undefined') fuRemind(); } catch (e) { /* تجاهل */ } }, 9000);
setInterval(() => { try { fuBadge(); } catch (e) { /* تجاهل */ } }, 60000);

// ---------- الإطار ----------
function fuEnsureDom() {
    if (document.getElementById('fuOv')) return;
    const d = document.createElement('div'); d.id = 'fuOv'; d.className = 'cn-ov no-print'; d.setAttribute('dir', 'rtl'); d.style.display = 'none';
    d.innerHTML = '<div class="cn-box" id="fuBox"></div>'; document.body.appendChild(d);
}
async function fuOpen(onlyLate) {
    if (!fuAllowed()) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'لا تملك صلاحية المتابعات.', confirmButtonColor: '#0f1c38' }); return; }
    fuEnsureDom(); fuAll = fuLocal(); fuSort();
    document.getElementById('fuOv').style.display = 'flex'; document.documentElement.classList.add('lk'); document.body.classList.add('ov-open'); fuOpenFlag = true;
    fuScr = 'list'; fuSeg = onlyLate ? 'late' : 'open'; fuRepQ = ''; if (onlyLate) fuTab = 'promise'; else fuTab = 'miss'; fuListRender();
    const h = Prog.start('تحميل المتابعات', { text: 'جارٍ التحديث...' });
    try { await fuLoad(); h.ok('تم التحديث'); } catch (e) { h.fail('تعذر التحديث', e.message || String(e)); }
    if (fuOpenFlag && fuScr === 'list') fuListRender();
    fuBadge();
    if (fuTab === 'miss') fmRefresh();
}
function fuClose() {
    const ov = document.getElementById('fuOv'); if (ov) ov.style.display = 'none';
    document.documentElement.classList.remove('lk'); document.body.classList.remove('ov-open'); fuOpenFlag = false; fuForm = null; fuScr = 'list';
    fuBadge();
}
async function fuBack() {
    if (fuScr === 'form') {
        if (fuForm && fuForm.dirty) { const ok = await Swal.fire({ icon: 'warning', title: 'تجاهل التغييرات؟', text: 'لن تُحفظ البيانات المدخلة.', showCancelButton: true, confirmButtonText: 'نعم، تجاهل', cancelButtonText: 'متابعة التعديل', confirmButtonColor: '#b91c1c', reverseButtons: true }); if (!ok.isConfirmed) return; }
        fuForm = null; fuListRender();
    } else fuClose();
}

// ---------- القائمة ----------
function fuRows() {
    const q = fuNormQ(fuRepQ);
    return fuAll.filter(r => (fuTab === 'loan' ? r.type === 'loan' : r.type === 'promise')).filter(r => {
        if (fuSeg === 'open' && !fuIsOpen(r)) return false;
        if (fuSeg === 'late' && !fuOverdue(r)) return false;
        if (fuSeg === 'done' && fuIsOpen(r)) return false;
        if (q) { const t = fuNormQ([r.rep, r.company, r.person, r.item, r.supplier, r.note].join(' ')); if (!t.includes(q)) return false; }
        return true;
    });
}
const fuNormQ = s => String(s || '').toLowerCase().replace(/[ً-ٟـ]/g, '').replace(/[أإآ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه').trim();
function fuCardHtml(r) {
    const st = r.type === 'promise' ? FU_PST[r.status] : FU_LST[r.status], late = fuOverdue(r), d = fuAgo(fuSince(r));
    const who = r.type === 'promise' ? [r.rep, r.company].filter(Boolean).join(' • ') : [r.person, r.rep ? 'المندوب: ' + r.rep : '', r.company].filter(Boolean).join(' • ');
    const qty = r.type === 'promise' ? (r.bonus ? 'بونص: ' + r.bonus : '') : (r.mode === 'amount' ? 'مبلغ: ' + fmtNum(r.amount) + ' د.ع' : (fuEvents(r).length && r.status === 'open' ? 'المتبقي: ' + fuRemTxt(r) : [r.qty ? fuInt(r.qty) + ' علبة' : '', r.loose ? fuInt(r.loose) + ' جزء' : ''].filter(Boolean).join(' + ')));
    return `<div class="cu-row fu-row ${late ? 'fu-late' : ''}" onclick="fuDetail('${r.id}')"><div class="cu-av fu-av ${st ? st[1] : ''}">${r.type === 'promise' ? '🎁' : '↔'}</div>
        <div><b>${fuEsc(r.item || (r.type === 'loan' && r.mode === 'amount' ? 'تعويض بمبلغ' : '—'))}</b><small>${fuEsc(who)}${qty ? ' • ' + fuEsc(qty) : ''}</small><small>${fuEsc(fmtDateDMY(r.date))}${fuIsOpen(r) && d ? ' • منذ ' + fmtNum(d) + ' يوم' : ''}</small>${r.puId ? `<small class="fu-inv">📄 فاتورة${r.puNo ? ' ' + fuEsc(r.puNo) : ''}</small>` : ''}</div>
        <div class="fu-st ${st ? st[1] : ''}">${late ? '⚠ متأخرة' : (st ? st[0] : '')}</div></div>`;
}
function fuListRender() {
    fuScr = 'list'; fuLoadLocal();
    const late = fuAll.filter(fuOverdue).length;
    const tabs = `<div class="cu-seg"><button type="button" class="${fuTab === 'miss' ? 'on' : ''}" onclick="fuTab='miss';fuListRender();fmRefresh()">المطلوبة</button><button type="button" class="${fuTab === 'promise' ? 'on' : ''}" onclick="fuTab='promise';fuListRender()">الوعود</button><button type="button" class="${fuTab === 'loan' ? 'on' : ''}" onclick="fuTab='loan';fuListRender()">الأمانات</button><button type="button" class="${fuTab === 'rep' ? 'on' : ''}" onclick="fuTab='rep';fuListRender()">المندوبون</button></div>`;
    let body;
    if (fuTab === 'rep') body = fuRepsHtml();
    else if (fuTab === 'miss') body = fmBodyHtml();
    else {
        const segs = [['open', 'المفتوحة'], ['late', 'المتأخرة' + (late ? ' (' + fmtNum(late) + ')' : '')], ['done', 'المنتهية'], ['all', 'الكل']];
        const rows = fuRows();
        body = `<button type="button" class="cn-new" onclick="fuNew('${fuTab}')">${fuTab === 'loan' ? '+ مادة مأخوذة جديدة' : '+ وعد جديد من مندوب'}</button>
            <div class="cn-chips fu-chips">${segs.map(([k, l]) => `<button type="button" class="cn-chip ${fuSeg === k ? 'on' : ''}" onclick="fuSeg='${k}';fuListRender()">${l}</button>`).join('')}</div>
            <div class="fu-q"><input type="search" autocomplete="off" placeholder="بحث بالمندوب أو الشركة أو المادة" value="${fuEsc(fuRepQ)}" oninput="fuRepQ=this.value;fuListRows()"></div>
            <div id="fuRows">${rows.map(fuCardHtml).join('') || '<div class="cu-none">لا توجد عناصر.</div>'}</div>`;
    }
    const days = userRole === 'owner' ? `<div class="fu-days"><span>مدة التذكير (أيام)</span><input type="number" inputmode="numeric" min="1" max="365" value="${fuDays()}" onchange="fuDaysSet(this.value)"></div>` : '';
    document.getElementById('fuBox').innerHTML = `<div class="cn-head"><b>🔔 المتابعات</b><span>${late ? fmtNum(late) + ' متأخرة' : ''}</span></div><div class="cn-body">${tabs}${body}${days}</div>`;
}
function fuListRows() { const b = document.getElementById('fuRows'); if (b) b.innerHTML = fuRows().map(fuCardHtml).join('') || '<div class="cu-none">لا توجد عناصر.</div>'; }

// ---------- المندوبون ----------
function fuReps() {
    const m = new Map();
    fuAll.filter(r => r.type === 'promise' && r.rep).forEach(r => {
        const k = fuNormQ(r.rep), g = m.get(k) || { key: k, name: r.rep, company: '', phone: '', n: 0, ok: 0, bad: 0, open: 0, late: 0 };
        if (!g.company && r.company) g.company = r.company; if (!g.phone && r.phone) g.phone = r.phone;
        g.n++; if (r.status === 'received') g.ok++; else if (r.status === 'failed') g.bad++; else { g.open++; if (fuOverdue(r)) g.late++; }
        m.set(k, g);
    });
    return [...m.values()].sort((a, b) => b.bad - a.bad || b.late - a.late || b.n - a.n);
}
function fuRepNames() { const m = new Map(); fuAll.filter(r => r.rep).forEach(r => { const k = fuNormQ(r.rep); if (!m.has(k)) m.set(k, r.rep); }); return [...m.values()]; }
function fuRepInfo(name) {   // آخر شركة وهاتف سُجّلا لهذا المندوب في أي سجل (وعد أو مادة مأخوذة)
    const k = fuNormQ(name), g = { company: '', phone: '' };
    fuAll.filter(r => r.rep && fuNormQ(r.rep) === k).forEach(r => { if (!g.company && r.company) g.company = r.company; if (!g.phone && r.phone) g.phone = r.phone; });
    return g;
}
function fuRepsHtml() {
    const reps = fuReps();
    return reps.map(g => `<div class="cu-row fu-row" onclick="fuRepOpen('${fuEsc(g.key).replace(/'/g, '')}')"><div class="cu-av">${fuEsc([...g.name][0] || '؟')}</div>
        <div><b>${fuEsc(g.name)}</b><small>${fuEsc(g.company || 'شركة غير مسجّلة')}${g.phone ? ' • ' + fuEsc(g.phone) : ''}</small><small>وعود: ${fmtNum(g.n)} • وفّى: ${fmtNum(g.ok)} • لم يُوفِ: ${fmtNum(g.bad)} • مفتوحة: ${fmtNum(g.open)}</small></div>
        <div class="fu-st ${g.bad ? 'bad' : g.late ? 'wb' : 'ok'}">${g.bad ? 'خلف ' + fmtNum(g.bad) : g.late ? 'متأخر' : 'جيد'}</div></div>`).join('') || '<div class="cu-none">يظهر المندوبون هنا بعد تسجيل أول وعد.</div>';
}
function fuRepOpen(key) {
    const g = fuReps().find(x => x.key === key); if (!g) return;
    fuTab = 'promise'; fuSeg = 'all'; fuRepQ = g.name; fuListRender();
}

// ---------- البحث عن مادة ----------
function fuSearch() {
    const q = document.getElementById('fuQ').value, qn = normSearch(q), box = document.getElementById('fuRes');
    if (!qn) { box.innerHTML = ''; box.style.display = 'none'; return; }
    const toks = qn.split(' ');
    fuFound = products.filter(p => !p.arch).map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
    box.innerHTML = fuFound.map(p => `<button type="button" class="cn-res" onclick="fuPick(${p.id})"><span dir="ltr">${dispNameHtml(p)}</span><em>${fuInt(p.qty)}${hasRetail(p) ? ' + ' + fuInt(p.loose) : ''}</em></button>`).join('') + `<button type="button" class="cn-res cn-newitem" onclick="fuPickFree()">استخدام «${fuEsc(q.trim())}» كاسم حر (غير مسجّلة)</button>`;
    box.style.display = 'block';
}
function fuPick(id) { const p = products.find(x => x.id === id); if (!p) return; fuForm.d.pid = p.id; fuForm.d.item = dispName(p); fuForm.dirty = true; fuFormRender(); }
function fuPickFree() { const q = document.getElementById('fuQ').value.trim(); if (!q) return; fuForm.d.pid = null; fuForm.d.item = q; fuForm.dirty = true; fuFormRender(); }
function fuClearItem() { fuForm.d.pid = null; fuForm.d.item = ''; fuFormRender(); }
// ---------- ربط الوعد بفاتورة وارد ----------
const fuInvLbl = r => [r.supplier, r.no ? 'رقم ' + r.no : 'بلا رقم'].filter(Boolean).join(' — ') + (r.date ? ' (' + fmtDateDMY(r.date) + ')' : '');
function fuInvSearch() {
    const box = document.getElementById('fuInvRes'), q = normSearch((document.getElementById('fuInvQ') || {}).value || ''); if (!box) return;
    const list = (typeof puAll !== 'undefined' ? puAll : []).filter(r => !r.cancelled && (!q || normSearch([r.supplier, r.no, r.date, ...(r.items || []).map(i => i.name)].join(' ')).includes(q))).slice(0, 8);
    box.hidden = !list.length;
    box.innerHTML = list.map(r => `<button type="button" onclick="fuInvPick('${r.id}')"><span>${fuEsc(fuInvLbl(r))}</span></button>`).join('');
}
function fuInvPick(id) {
    const r = (typeof puAll !== 'undefined' ? puAll : []).find(x => x.id === id); if (!r) return;
    fuForm.d.puId = r.id; fuForm.d.puNo = r.no || ''; fuForm.d.puSup = r.supplier || ''; fuForm.d.puDate = r.date || ''; fuForm.dirty = true;
    if (!String(fuForm.d.supplier || '').trim()) fuForm.d.supplier = r.supplier || '';
    fuFormRender();
}
function fuInvClear() { ['puId', 'puNo', 'puSup', 'puDate'].forEach(k => { fuForm.d[k] = ''; }); fuForm.dirty = true; fuFormRender(); }
async function fuOpenInv(id) {
    try { if (typeof puLoad === 'function' && !(typeof puAll !== 'undefined' && puAll.some(x => x.id === id))) await puLoad(); } catch (e) { /* تجاهل */ }
    if (typeof puOpen === 'function' && (typeof puAll !== 'undefined' && puAll.some(x => x.id === id))) puOpen(id);
    else Swal.fire({ icon: 'info', title: 'تعذر فتح الفاتورة', text: 'الفاتورة غير موجودة على هذا الجهاز أو حُذفت.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
}

// ---------- النموذج ----------
function fuNew(type) {
    try { if (type === 'promise' && typeof puLoad === 'function' && typeof puAll !== 'undefined' && !puAll.length) puLoad(); } catch (e) { /* تجاهل */ }
    const d = type === 'loan' ? { type: 'loan', person: '', rep: '', company: '', phone: '', pid: null, item: '', mode: 'item', qty: '', loose: '', amount: '', date: todayLocalISO(), note: '' }
        : { type: 'promise', rep: '', company: '', phone: '', pid: null, item: '', qty: '', supplier: '', bonus: '', date: todayLocalISO(), pulled: false, note: '' };
    fuForm = { d, dirty: false, editId: null }; fuFormRender();
}
function fuEdit(id) { const r = fuAll.find(x => x.id === id); if (!r) return; fuForm = { d: { ...r, pulled: r.status === 'wait_bonus' }, dirty: false, editId: id, old: r }; fuFormRender(); }
function fuFld(k, v) { fuForm.d[k] = v; fuForm.dirty = true; }
function fuRepPick(v) {   // اختيار مندوب سابق يملأ الشركة والهاتف
    fuFld('rep', v); const g = fuRepInfo(v);
    if (g) { const c = document.getElementById('fuCo'), p = document.getElementById('fuPh'); if (c && !c.value) { c.value = g.company || ''; fuForm.d.company = g.company || ''; } if (p && !p.value) { p.value = g.phone || ''; fuForm.d.phone = g.phone || ''; } }
}
function fuFormRender() {
    fuScr = 'form'; const d = fuForm.d, isP = d.type === 'promise', edit = !!fuForm.editId, p = d.pid ? products.find(x => x.id === d.pid) : null;
    const reps = fuReps(), sups = typeof puSupplierNames === 'function' ? puSupplierNames(false) : [];
    const itemBox = d.item ? `<div class="fu-item"><span dir="ltr">${p ? dispNameHtml(p) : fuEsc(d.item)}</span>${edit && d.type === 'loan' && fuForm.old && fuForm.old.stockOut ? '' : '<button type="button" class="cn-x" onclick="fuClearItem()" aria-label="إزالة">✕</button>'}</div>`
        : `<input id="fuQ" class="fu-in" type="search" autocomplete="off" placeholder="ابحث عن المادة بالاسم أو اكتب اسمها" oninput="fuSearch()"><div id="fuRes" class="cn-resbox" style="display:none"></div>`;
    let fields;
    if (isP) fields = `
        <label class="fu-l">المندوب<input class="fu-in" list="fuReps" value="${fuEsc(d.rep)}" oninput="fuFld('rep',this.value)" onchange="fuRepPick(this.value)" placeholder="اسم المندوب"></label><datalist id="fuReps">${reps.map(g => `<option value="${fuEsc(g.name)}">`).join('')}</datalist>
        <div class="fu-two"><label class="fu-l">الشركة<input id="fuCo" class="fu-in" value="${fuEsc(d.company)}" oninput="fuFld('company',this.value)" placeholder="شركة الأدوية"></label>
        <label class="fu-l">الهاتف (اختياري)<input id="fuPh" class="fu-in" type="tel" inputmode="tel" value="${fuEsc(d.phone)}" oninput="fuFld('phone',this.value)"></label></div>
        <div class="fu-l">المادة المطلوب سحبها${itemBox}</div>
        <div class="fu-two"><label class="fu-l">الكمية المطلوب سحبها<input class="fu-in" type="number" inputmode="numeric" min="0" value="${fuEsc(d.qty)}" oninput="fuFld('qty',this.value)"></label>
        <label class="fu-l">المذخر الذي تسحب منه<input class="fu-in" list="fuSups" value="${fuEsc(d.supplier)}" oninput="fuFld('supplier',this.value)"></label></div><datalist id="fuSups">${sups.map(s => `<option value="${fuEsc(s)}">`).join('')}</datalist>
        <div class="fu-l">ربط بفاتورة وارد (اختياري)${d.puId ? `<div class="fu-item"><span>${fuEsc(fuInvLbl({ supplier: d.puSup, no: d.puNo, date: d.puDate }))}</span><button type="button" class="cn-x" onclick="fuInvClear()" aria-label="إزالة الربط">✕</button></div>` : `<input id="fuInvQ" class="fu-in" type="search" autocomplete="off" placeholder="ابحث باسم المذخر أو رقم الفاتورة أو المادة" oninput="fuInvSearch()" onfocus="fuInvSearch()"><div id="fuInvRes" class="cn-resbox" hidden></div>`}</div>
        <label class="fu-l">البونص الموعود<input class="fu-in" value="${fuEsc(d.bonus)}" oninput="fuFld('bonus',this.value)" placeholder="مثال: 2 علبة، أو خصم 10٪"></label>
        <div class="fu-two"><label class="fu-l">تاريخ الوعد<input class="fu-in" type="date" value="${fuEsc(d.date)}" onchange="fuFld('date',this.value)"></label>
        <div class="fu-l fu-sw"><span>تم سحب المادة بالفعل</span><label class="setup-sw"><input type="checkbox" ${d.pulled ? 'checked' : ''} onchange="fuFld('pulled',this.checked)"><i></i></label></div></div>`;
    else {
        const locked = edit && fuForm.old && fuForm.old.stockOut;
        fields = `
        <label class="fu-l">اسم الشخص أو الصيدلية<input class="fu-in" value="${fuEsc(d.person)}" oninput="fuFld('person',this.value)" placeholder="من أخذ المادة؟"></label>
        <label class="fu-l">اسم المندوب (اختياري)<input class="fu-in" list="fuReps" value="${fuEsc(d.rep)}" oninput="fuFld('rep',this.value)" onchange="fuRepPick(this.value)" placeholder="مندوب الشركة المعنية"></label><datalist id="fuReps">${fuRepNames().map(n => `<option value="${fuEsc(n)}">`).join('')}</datalist>
        <div class="fu-two"><label class="fu-l">الشركة (اختياري)<input id="fuCo" class="fu-in" value="${fuEsc(d.company)}" oninput="fuFld('company',this.value)" placeholder="الشركة"></label>
        <label class="fu-l">رقم الهاتف (اختياري)<input id="fuPh" class="fu-in" type="tel" inputmode="tel" value="${fuEsc(d.phone)}" oninput="fuFld('phone',this.value)"></label></div>
        <div class="cu-seg fu-mode"><button type="button" class="${d.mode === 'item' ? 'on' : ''}" ${locked ? 'disabled' : ''} onclick="fuFld('mode','item');fuFormRender()">مادة بمادة</button><button type="button" class="${d.mode === 'amount' ? 'on' : ''}" ${locked ? 'disabled' : ''} onclick="fuFld('mode','amount');fuFormRender()">بمبلغ أو مواد مكافئة</button></div>
        <div class="fu-l">المادة المأخوذة${locked ? `<div class="fu-item"><span dir="ltr">${p ? dispNameHtml(p) : fuEsc(d.item)}</span></div>` : itemBox}</div>
        ${locked ? `<div class="bill-set-hint">الكمية والمادة مقفلتان لأنها خُصمت من المخزن. احذف السجل لإعادة الكمية ثم أنشئ غيره.</div>` : ''}
        <div class="fu-two"><label class="fu-l">العلب<input class="fu-in" type="number" inputmode="numeric" min="0" value="${fuEsc(d.qty)}" ${locked ? 'disabled' : ''} oninput="fuFld('qty',this.value)"></label>
        <label class="fu-l">الأجزاء${p && !hasRetail(p) ? ' (غير متاحة)' : ''}<input class="fu-in" type="number" inputmode="numeric" min="0" value="${fuEsc(d.loose)}" ${locked || (p && !hasRetail(p)) ? 'disabled' : ''} oninput="fuFld('loose',this.value)"></label></div>
        ${d.mode === 'amount' ? `<label class="fu-l">مبلغ المادة المتفق عليه (د.ع)<input class="fu-in" type="number" inputmode="decimal" min="0" value="${fuEsc(d.amount)}" oninput="fuFld('amount',this.value)"></label>` : ''}
        <label class="fu-l">التاريخ<input class="fu-in" type="date" value="${fuEsc(d.date)}" onchange="fuFld('date',this.value)"></label>
        ${!locked && d.pid && fuStockOk() ? `<div class="fu-l fu-sw"><span>خصم الكمية من المخزن الآن (وتعود عند الإعادة)</span><label class="setup-sw"><input type="checkbox" ${d.deduct !== false ? 'checked' : ''} onchange="fuFld('deduct',this.checked)"><i></i></label></div>` : ''}`;
    }
    document.getElementById('fuBox').innerHTML = `<div class="cn-head"><b>${isP ? (edit ? 'تعديل وعد' : 'وعد جديد') : (edit ? 'تعديل مادة مأخوذة' : 'مادة مأخوذة جديدة')}</b><span></span></div>
        <div class="cn-body fu-form">${fields}<label class="fu-l">ملاحظة (اختياري)<textarea class="fu-in fu-ta" rows="2" oninput="fuFld('note',this.value)">${fuEsc(d.note)}</textarea></label>
        <button type="button" class="cn-new" id="fuSaveBtn" onclick="fuSave()">حفظ</button></div>`;
}

// ---------- الحفظ ----------
const fuWarn = t => Swal.fire({ icon: 'warning', title: t, confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' });
async function fuSave() {
    if (window.__fuSaving) return; window.__fuSaving = true; const sb = document.getElementById('fuSaveBtn'); if (sb) sb.disabled = true;
    try { await fuSave0(); } finally { window.__fuSaving = false; const b = document.getElementById('fuSaveBtn'); if (b) b.disabled = false; }
}
async function fuSave0() {
    const d = fuForm.d, isP = d.type === 'promise', old = fuForm.old || null;
    if (isP) { if (!String(d.rep).trim()) return fuWarn('اكتب اسم المندوب'); if (!String(d.item).trim()) return fuWarn('اختر المادة أو اكتب اسمها'); }
    else {
        if (!String(d.person).trim()) return fuWarn('اكتب اسم من أخذ المادة');
        if (d.mode === 'item' && !String(d.item).trim()) return fuWarn('اختر المادة المأخوذة');
        if (!(fuInt(d.qty) > 0 || fuInt(d.loose) > 0) && !(fuNum(d.amount) > 0)) return fuWarn('أدخل عدد العلب أو الأجزاء أو المبلغ');
        if (!old && !d.pid && String(d.item || '').trim() && (fuInt(d.qty) > 0 || fuInt(d.loose) > 0)) { const c = await Swal.fire({ icon: 'warning', title: 'المادة غير مربوطة بالمخزن', text: 'لن تُخصم كميتها من المخزن، ولن تعود إليه عند الإرجاع. ارجع واخترها من نتائج البحث لتُخصم.', showCancelButton: true, confirmButtonText: 'متابعة بدون ربط', cancelButtonText: 'رجوع' }); if (!c.isConfirmed) return; }
    }
    if (!d.date) return fuWarn('اختر التاريخ');
    let rec;
    if (isP) {
        rec = { ...(old || {}), id: old ? old.id : fuId(), type: 'promise', rep: String(d.rep).trim(), company: String(d.company || '').trim(), phone: String(d.phone || '').trim(), pid: d.pid || null, item: String(d.item).trim(), qty: fuInt(d.qty), supplier: String(d.supplier || '').trim(), bonus: String(d.bonus || '').trim(), puId: d.puId || '', puNo: d.puNo || '', puSup: d.puSup || '', puDate: d.puDate || '', date: d.date, note: String(d.note || '').trim() };
        if (!old) { rec.status = d.pulled ? 'wait_bonus' : 'wait_pull'; if (d.pulled) rec.pulledAt = todayLocalISO(); rec.ts = new Date().toISOString(); rec.by = (typeof userName !== 'undefined' && userName) || 'المدير'; }
        else if (d.pulled && rec.status === 'wait_pull') { rec.status = 'wait_bonus'; rec.pulledAt = todayLocalISO(); }
        else if (!d.pulled && rec.status === 'wait_bonus') { rec.status = 'wait_pull'; delete rec.pulledAt; }
    } else {
        const p = d.pid ? products.find(x => x.id === d.pid) : null;
        rec = { ...(old || {}), id: old ? old.id : fuId(), type: 'loan', person: String(d.person).trim(), rep: String(d.rep || '').trim(), company: String(d.company || '').trim(), phone: String(d.phone || '').trim(), mode: d.mode, pid: d.pid || null, item: String(d.item || '').trim(), qty: fuInt(d.qty), loose: p && !hasRetail(p) ? 0 : fuInt(d.loose), amount: fuNum(d.amount), date: d.date, note: String(d.note || '').trim() };
        if (!old) { rec.status = 'open'; rec.ts = new Date().toISOString(); rec.by = (typeof userName !== 'undefined' && userName) || 'المدير'; }
        if (!old && p && d.deduct !== false && fuStockOk() && (rec.qty > 0 || rec.loose > 0)) {   // خصم من المخزن
            if (rec.qty > fuInt(p.qty)) { const c = await Swal.fire({ icon: 'warning', title: 'الكمية أكبر من المتوفر', text: `المتوفر ${fmtNum(fuInt(p.qty))} علبة. متابعة وجعل الرصيد سالباً؟`, showCancelButton: true, confirmButtonText: 'متابعة', cancelButtonText: 'رجوع' }); if (!c.isConfirmed) return; }
            if (rec.loose > fuInt(p.loose)) return fuWarn('الأجزاء المتوفرة غير كافية');
            // السجل يُحفظ محلياً أولاً ثم يُخصم المخزن: انقطاع التطبيق بينهما لا يترك خصماً بلا سجل
            rec.stockOut = true; rec.cyc = 0; await fuPut(rec);
            if (!(await fuStock(rec, -1))) { await fuRemove(rec.id); return; }
        }
    }
    const h = Prog.start('حفظ المتابعة', { text: 'جارٍ الحفظ...' });
    const ok = await fuPut(rec);
    ok ? h.ok('تم الحفظ') : h.fail('حُفظت على هذا الجهاز فقط', 'أضف قاعدة pharmacy_followups إلى قواعد Firestore.');
    fuForm = null; fuListRender(); fuBadge();
}
async function fuStock(rec, sign) {   // sign=-1 خصم، +1 إعادة
    const p = products.find(x => x.id === rec.pid); if (!p) return true;
    if (!writesAllowed()) return false;
    const q = fuInt(rec.qty) * sign, l = fuInt(rec.loose) * sign, from = { qty: p.qty, loose: p.loose };
    p.qty = fuInt(p.qty) + q; p.loose = fuInt(p.loose) + l;
    // مفتاح ثابت لكل دورة (خصم/إعادة): تكرار الضغط أو إعادة المحاولة بعد انقطاع لا يخصم ولا يضيف مرتين
    const op = { key: 'fu:' + rec.id + ':' + (sign < 0 ? 'out' : 'in') + ':' + (rec.cyc || 0), kind: sign < 0 ? 'loan' : 'loan-return', inv: rec.id, no: rec.person || '' };
    const ok = await saveProductsDelta([{ p, dq: q, dl: l }], op);
    if (!ok) { p.qty = from.qty; p.loose = from.loose; return false; }
    if (op.already) { try { renderAll(); } catch (e) { /* تجاهل */ } return true; }   // سُجّلت سابقاً: لا تغيير جديد
    try { logAction('qty', p, [{ f: (sign < 0 ? 'مادة مأخوذة للتبديل: ' : 'إعادة مادة مأخوذة: ') + (rec.person || ''), from: String(fuInt(from.qty)), to: String(fuInt(p.qty)) }]); } catch (e) { /* تجاهل */ }
    return true;
}

// ---------- التفاصيل والإجراءات ----------
function fuDetail(id) {
    const r = fuAll.find(x => x.id === id); if (!r) return;
    const isP = r.type === 'promise', st = isP ? FU_PST[r.status] : FU_LST[r.status], late = fuOverdue(r);
    const rows = isP ? [['المندوب', r.rep], ['الشركة', r.company], ['الهاتف', r.phone ? `<a href="tel:${fuEsc(r.phone)}" dir="ltr">${fuEsc(r.phone)}</a>` : ''], ['المادة', r.item], ['الكمية المطلوب سحبها', r.qty ? fmtNum(r.qty) : ''], ['المذخر', r.supplier], ['البونص الموعود', r.bonus], ['الفاتورة', r.puId ? `<button type="button" class="fu-ab" onclick="Swal.close();fuOpenInv('${r.puId}')">📄 ${fuEsc(fuInvLbl({ supplier: r.puSup, no: r.puNo, date: r.puDate }))}</button>` : ''], ['تاريخ الوعد', fmtDateDMY(r.date)], ['تاريخ السحب', r.pulledAt ? fmtDateDMY(r.pulledAt) : ''], ['تاريخ الإنهاء', r.doneAt ? fmtDateDMY(r.doneAt) : ''], ['ملاحظة', r.note]]
        : [['الشخص', r.person], ['المندوب', r.rep], ['الشركة', r.company], ['الهاتف', r.phone ? `<a href="tel:${fuEsc(r.phone)}" dir="ltr">${fuEsc(r.phone)}</a>` : ''], ['المادة', r.item], ['العلب', r.qty ? fmtNum(r.qty) : ''], ['الأجزاء', r.loose ? fmtNum(r.loose) : ''], ['المبلغ المتفق عليه', r.amount ? fmtNum(r.amount) + ' د.ع' : ''], ['خُصمت من المخزن', r.stockOut ? (r.status === 'open' ? 'نعم' : 'نعم وأُعيدت/سُوّيت') : 'لا'], ['التاريخ', fmtDateDMY(r.date)], ['تاريخ الإنهاء', r.doneAt ? fmtDateDMY(r.doneAt) : ''], ['التسوية', r.settle], ['ملاحظة', r.note]];
    const acts = [];
    if (isP) {
        if (r.status === 'wait_pull') acts.push(['pulled', 'تم سحب المادة', 'ok']);
        if (r.status === 'wait_pull' || r.status === 'wait_bonus') { if (r.status === 'wait_bonus') acts.push(['received', 'تم استلام البونص', 'ok']); acts.push(['failed', 'لم يُوفِ بالوعد', 'bad']); }
        else acts.push(['reopen', 'إعادة فتح', '']);
    } else {
        if (r.status === 'open') { if (!fuAmountOnly(r)) acts.push(['returned', 'إرجاع المادة', 'ok']); acts.push(['settled', 'تسوية بمبلغ أو مواد', 'ok']); }
        else if (!fuEvents(r).length) acts.push(['reopen', 'إعادة فتح', '']);
        if (fuEvents(r).length) acts.push(['undo', 'التراجع عن آخر عملية', '']);
    }
    acts.push(['edit', 'تعديل', '']); acts.push(['del', 'حذف', 'bad']);
    fuDetClose();
    const ov = document.createElement('div'); ov.id = 'fuDetOv'; ov.className = 'fu-cont-page no-print'; ov.setAttribute('dir', 'rtl'); ov.style.display = 'flex';   // نفس مظهر نوافذ التطبيق الكاملة (مثل نافذة التسوية) وتُغلق بزر الرجوع
    ov.innerHTML = `<div class="swal2-popup swal2-modal swal2-show dw-pop dw-page" role="dialog"><h2 class="swal2-title dw-title">${isP ? 'وعد بونص' : 'مادة مأخوذة'}</h2><div class="swal2-html-container dw-text"><div class="fu-det" dir="rtl"><div class="fu-st ${st ? st[1] : ''} fu-det-st">${late ? '⚠ متأخرة — ' : ''}${st ? st[0] : ''}</div>${rows.filter(x => x[1]).map(([k, v]) => `<div class="fu-dr"><span>${k}</span><b>${k === 'الهاتف' || k === 'الفاتورة' ? v : fuEsc(v)}</b></div>`).join('')}${!isP && fuEvents(r).length && r.status === 'open' ? `<div class="fu-dr"><span>المتبقي</span><b>${fuEsc(fuRemTxt(r))}</b></div>` : ''}${!isP ? fuEventsHtml(r) : ''}
        <div class="fu-acts">${acts.map(([k, l, c]) => `<button type="button" class="fu-ab ${c}" onclick="fuDetClose();fuAct('${id}','${k}')">${l}</button>`).join('')}</div></div></div></div>`;
    document.body.appendChild(ov); document.body.classList.add('ov-open'); document.documentElement.classList.add('lk');
}
function fuDetClose() {
    const ov = document.getElementById('fuDetOv'); if (!ov) return; ov.remove();
    if (!fuOpenFlag && !document.getElementById('fuLnOv')) { document.body.classList.remove('ov-open'); document.documentElement.classList.remove('lk'); }
}
async function fuAct(id, a) {
    const r = fuAll.find(x => x.id === id); if (!r) return;
    const today = todayLocalISO(), sure = (title, text, btn, danger) => Swal.fire({ icon: 'warning', title, html: text, showCancelButton: true, confirmButtonText: btn, cancelButtonText: 'إلغاء', confirmButtonColor: danger ? '#b91c1c' : '#0f1c38', reverseButtons: true }).then(x => x.isConfirmed);
    if (a === 'edit') { fuScr = 'form'; return fuEdit(id); }
    if (a === 'undo') return fuLoanUndo(id);
    if (a === 'returned' && r.type === 'loan') return fuLoanDlg(id, 'return');
    if (a === 'settled' && r.type === 'loan') return fuLoanDlg(id, 'settle');
    const save = async rec => { const h = Prog.start('حفظ المتابعة', { text: 'جارٍ الحفظ...' }); const ok = await fuPut(rec); ok ? h.ok('تم الحفظ') : h.fail('حُفظت على هذا الجهاز فقط', 'أضف قاعدة pharmacy_followups إلى قواعد Firestore.'); if (fuOpenFlag && fuScr === 'list') fuListRender(); fuBadge(); };
    if (a === 'pulled') return save({ ...r, status: 'wait_bonus', pulledAt: today });
    if (a === 'received') return save({ ...r, status: 'received', doneAt: today });
    if (a === 'failed') { if (!(await sure('تسجيل أنه لم يُوفِ؟', `ستُسجَّل على المندوب <b>${fuEsc(r.rep)}</b> كوعد لم يتحقق.`, 'نعم، لم يُوفِ', true))) return; return save({ ...r, status: 'failed', doneAt: today }); }
    if (a === 'reopen') {
        if (r.type === 'loan' && r.stockOut && (r.status === 'returned') ) { if (!(await sure('إعادة فتح المادة؟', 'ستُخصم الكمية من المخزن مرة أخرى.', 'إعادة الفتح'))) return; if (!(await fuStock({ ...r, cyc: (r.cyc || 0) + 1 }, -1))) return; }
        const n = { ...r, status: r.type === 'promise' ? (r.pulledAt ? 'wait_bonus' : 'wait_pull') : 'open' }; if (r.type === 'loan' && r.stockOut && r.status === 'returned') n.cyc = (r.cyc || 0) + 1; delete n.doneAt; delete n.settle; return save(n);
    }
    if (a === 'returned') {
        if (!(await sure('تأكيد إعادة المادة؟', r.stockOut ? 'ستُضاف الكمية إلى المخزن.' : 'لن تتغير كمية المخزن (لم تُخصم عند التسجيل).', 'تأكيد الإعادة'))) return;
        if (r.stockOut && !(await fuStock(r, +1))) return;
        return save({ ...r, status: 'returned', doneAt: today });
    }
    if (a === 'settled') {
        const x = await Swal.fire({ title: 'كيف تمت التسوية؟', input: 'text', inputValue: r.amount ? fmtNum(r.amount) + ' د.ع' : '', inputPlaceholder: 'مبلغ أو مواد مكافئة', showCancelButton: true, confirmButtonText: 'تأكيد التسوية', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', inputValidator: v => !String(v || '').trim() && 'اكتب طريقة التسوية' });
        if (!x.isConfirmed) return; return save({ ...r, status: 'settled', doneAt: today, settle: String(x.value).trim() });
    }
    if (a === 'del') {
        const back = r.type === 'loan' && r.stockOut && r.status === 'open';
        const x = await Swal.fire({ icon: 'warning', title: 'حذف هذا السجل؟', html: back ? 'المادة ما زالت مخصومة من المخزن. اختر ما تريد.' : 'لا يمكن التراجع عن الحذف.', showCancelButton: true, showDenyButton: back, confirmButtonText: back ? 'حذف وإعادة الكمية' : 'نعم، احذف', denyButtonText: 'حذف دون إعادة', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', denyButtonColor: '#b45309', reverseButtons: true });
        if (!x.isConfirmed && !x.isDenied) return;
        if (back && x.isConfirmed) { const rm = fuRem(r); if (!(fuEvents(r).length ? await fuStockQty(r, rm.qty, rm.loose, +1, 'del') : await fuStock(r, +1))) return; }
        const h = Prog.start('حذف السجل', { text: 'جارٍ الحذف...' }); const ok = await fuRemove(id); ok ? h.ok('تم الحذف') : h.fail('تعذر الحذف من السحابة', 'سيُحذف عند توفر الاتصال.');
        if (fuOpenFlag && fuScr === 'list') fuListRender(); fuBadge();
    }
}

// ---------- الربط بالوارد ----------
// بعد حفظ فاتورة وارد جديدة: إن كان فيها مادة عليها وعد مفتوح نسأل عن تحديثه.
async function fuAfterPurchase(rec) {
    try {
        if (!fuAllowed() || !rec) return; fuLoadLocal();
        if (rec.fuLoan) { await fuLoanFromPurchase(rec); return; }   // وارد تسوية أمانة
        const lines = (rec.items || []).filter(l => l.applied !== false);
        const hit = [];
        fuAll.filter(r => r.type === 'promise' && fuIsOpen(r)).forEach(r => {
            const l = lines.find(x => r.pid ? x.pid === r.pid : false);
            if (l) hit.push({ r, l });
        });
        for (const { r, l } of hit) {
            const got = fuInt(l.bonus), isBonusInv = !!rec.gift;
            const askRecv = r.status === 'wait_bonus' || isBonusInv || got > 0;
            const html = `المادة: <b dir="ltr">${fuEsc(r.item)}</b><br>المندوب: <b>${fuEsc(r.rep)}</b>${r.company ? ' (' + fuEsc(r.company) + ')' : ''}<br>البونص الموعود: <b>${fuEsc(r.bonus || '—')}</b><br>في هذا الوارد: كمية <b>${fmtNum(fuInt(l.qty))}</b>${got ? ' + بونص <b>' + fmtNum(got) + '</b>' : ''}`;
            const x = await Swal.fire({ icon: 'info', title: 'هذه المادة عليها وعد بونص', html, showCancelButton: true, showDenyButton: true, confirmButtonText: askRecv && r.status === 'wait_bonus' ? 'تم استلام البونص' : 'تم السحب (بانتظار البونص)', denyButtonText: 'لم يُوفِ', cancelButtonText: 'تجاهل الآن', confirmButtonColor: '#0f766e', denyButtonColor: '#b91c1c' });
            if (x.isConfirmed) await fuPut({ ...r, ...(r.status === 'wait_bonus' ? { status: 'received', doneAt: todayLocalISO() } : { status: 'wait_bonus', pulledAt: todayLocalISO() }) });
            else if (x.isDenied) { const c = await Swal.fire({ icon: 'warning', title: 'تسجيل أنه لم يُوفِ؟', showCancelButton: true, confirmButtonText: 'نعم', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', reverseButtons: true }); if (c.isConfirmed) await fuPut({ ...r, status: 'failed', doneAt: todayLocalISO() }); }
        }
        fuBadge();
    } catch (e) { /* تجاهل */ }
}


// ============================================================================
// المطلوبة وغير المتوفرة: كل طلب غير ملبّى يُسجَّل بلمسة (لكل الموظفين)، والتقرير يخص صاحب صلاحية المتابعات.
// التخزين: pharmacy_missed (مستند لكل طلب) + نسخة محلية. القرار: عدد الطلبات وأيامها وزبائنها وقبول البديل.
// ============================================================================
const FM_LS = 'diwanMissed', FM_COLL = 'pharmacy_missed';
let fmAll = [], fmPer = 30, fmView = 'all';
const FM_ALT = { none: 'غادر دون شراء', accepted: 'قبل بديلاً', other: 'اشترى من مكان آخر' };
const fmId = () => 'fm' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
// ---- هوية موحّدة للمادة المطلوبة: مادة الكتالوج إن عُرفت، وإلا اسم مطبَّع؛ مع جدول مرادفات يُبنى عند الدمج ----
const FM_AL = 'diwanMissedAlias', FM_TR = 'diwanMissedTrials';
const FM_WHY = { out: 'نافدة من المخزن', never: 'لا نوفرها أصلاً', price: 'السعر', brand: 'ماركة محددة' };
const fmEnc = s => encodeURIComponent(String(s == null ? '' : s)).replace(/'/g, '%27');
const fmShortDate = d => { const t = fmtDateDMY(d); return String(d).slice(0, 4) === todayLocalISO().slice(0, 4) ? t.slice(0, 5) : t; };
const fmEl = id => document.getElementById(id);
const fmPl = (n, one, two, few, many) => n === 1 ? one : n === 2 ? two : n >= 3 && n <= 10 ? fmtNum(n) + ' ' + few : fmtNum(n) + ' ' + many;
let _fmIdx = null, _fmIdxN = -1;
function fmIdx() {
    if (_fmIdx && _fmIdxN === products.length) return _fmIdx;
    const m = new Map(); products.forEach(p => { if (p.arch) return; [dispName(p), p.name].forEach(n => { const k = fuNormQ(n); if (k && !m.has(k)) m.set(k, p.id); }); });
    _fmIdx = m; _fmIdxN = products.length; return m;
}
function fmAliases() { try { return JSON.parse(lsGet(FM_AL)) || {}; } catch (e) { return {}; } }
function fmAliasSet(text, target) { const a = fmAliases(); a[fuNormQ(text)] = target; lsSet(FM_AL, JSON.stringify(a)); }
function fmCanon(r) {
    if (r.pid) return { key: 'p' + r.pid, pid: r.pid };
    const k = fuNormQ(r.item), al = fmAliases()[k];
    if (al && al.pid) return { key: 'p' + al.pid, pid: al.pid };
    if (al && al.name) return { key: 'n' + fuNormQ(al.name), pid: null, name: al.name };
    const pid = fmIdx().get(k); if (pid) return { key: 'p' + pid, pid };
    return { key: 'n' + k, pid: null };
}
const fmKey = r => fmCanon(r).key;
function fmTri(s) { s = ' ' + fuNormQ(s).replace(/\s+/g, ' ') + ' '; const t = new Set(); for (let i = 0; i + 3 <= s.length; i++) t.add(s.slice(i, i + 3)); return t; }
function fmSim(a, b) {   // تشابه الأسماء: احتواء أو تقاطع الأحرف الثلاثية
    const x = fuNormQ(a).replace(/\s+/g, ' '), y = fuNormQ(b).replace(/\s+/g, ' '); if (!x || !y) return 0; if (x === y) return 1;
    const sh = x.length < y.length ? x : y, lo = x.length < y.length ? y : x; if (sh.length >= 4 && lo.includes(sh)) return .8;
    const A = fmTri(x), B = fmTri(y); let i = 0; A.forEach(t => { if (B.has(t)) i++; }); return i / (A.size + B.size - i || 1);
}
function fmLocal() { try { return (JSON.parse(lsGet(FM_LS)) || []).filter(x => x && x.id); } catch (e) { return []; } }
function fmStore() { lsSet(FM_LS, JSON.stringify(fmAll)); }
function fmSort() { fmAll.sort((a, b) => String(b.date || '').localeCompare(String(a.date || '')) || String(b.ts || '').localeCompare(String(a.ts || ''))); }
async function fmLoad() {
    const m = new Map(fmLocal().map(x => [x.id, x]));
    if (cloudReady() && navigator.onLine && fuAllowed()) {
        try {
            const r1 = await cloudDelta('fm', FM_COLL, m.size > 0, 3, 24, c => c);
            if (r1) {
                const seen = new Set();
                r1.snap.forEach(d => { const x = d.data(); if (!x || !x.id) return; seen.add(x.id); delete x._su; m.set(x.id, { ...x, sy: 1 }); });
                if (r1.full) [...m.values()].forEach(l => { if (l.sy && !seen.has(l.id)) m.delete(l.id); });
            }
        } catch (e) { /* القاعدة قد لا تكون مضافة بعد */ }
    }
    try { await dqFlush('diwanFmDelQ', FM_COLL); } catch (e) { /* تجاهل */ }
    const dq = new Set(dqGet('diwanFmDelQ')); fmAll = [...m.values()].filter(x => !dq.has(x.id)); fmSort(); fmStore();
}
async function fmPush(rec) {
    try { const { sy, ...c } = rec; await fsSet(db.collection(FM_COLL).doc(rec.id), c); rec.sy = 1; return true; } catch (e) { return false; }
}
async function fmPut(rec) {
    fmAll = fmLocal(); fmAll.unshift(rec); fmSort(); fmStore();
    if (!cloudReady()) return false;
    let ok = await fmPush(rec);
    if (ok) { let n = 0; for (const o of fmAll) { if (o.sy || n >= 10) continue; n++; await fmPush(o); } }   // إعادة رفع ما تعذّر سابقاً
    fmStore(); return ok;
}
async function fmRefresh() { if (!fuAllowed()) return; const h = Prog.start('تحميل الطلبات', { text: 'جارٍ التحديث...' }); try { await fmLoad(); h.ok('تم التحديث'); } catch (e) { h.fail('تعذر التحديث', e.message || String(e)); } if (fuOpenFlag && fuScr === 'list' && fuTab === 'miss') fuListRender(); }

// ---------- التسجيل السريع (مع اقتراحات من الكتالوج لمنع تكرار الأسماء) ----------
function fmSuggest() {
    const inp = fmEl('fmItem'), box = fmEl('fmSug'); if (!inp || !box) return;
    window.__fmPick = null; window.__fmCand = []; const q = inp.value.trim(); if (q.length < 2) { box.innerHTML = ''; return; }
    const nq = normSearch(q), toks = nq.split(' ');
    const cat = products.map(p => [p, searchScore(p, nq, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 6)
        .map(([p]) => ({ pid: p.id, name: dispName(p), sim: Math.max(fmSim(q, dispName(p)), fmSim(q, p.name)), st: p.arch ? 'مؤرشفة' : isInStock(p) ? 'متوفرة' : 'غير متوفرة' }));
    const wanted = new Map(); fmAll.forEach(r => { const c = fmCanon(r); if (c.pid || wanted.has(c.key)) return; const nm = c.name || r.item, s = fmSim(q, nm); if (s >= .5) wanted.set(c.key, { pid: null, name: nm, sim: s, st: 'مطلوبة سابقاً' }); });
    window.__fmCand = cat.concat([...wanted.values()].slice(0, 3));
    box.innerHTML = window.__fmCand.map((c, i) => `<button type="button" class="cn-res" onclick="fmPickSug(${i})"><span dir="ltr">${fuEsc(c.name)}</span><em>${fuEsc(c.st)}</em></button>`).join('');
}
function fmPickSug(i) {
    const c = (window.__fmCand || [])[i]; if (!c) return; window.__fmPick = c;
    const inp = fmEl('fmItem'), box = fmEl('fmSug'); if (inp) inp.value = c.name; if (box) box.innerHTML = '<div class="fm-picked">✓ تم اختيار المادة من القائمة</div>';
}
async function fmQuick(pid, name) {
    if (typeof userRole !== 'undefined' && userRole === 'guest') return;
    const p = pid ? products.find(x => x.id === pid) : null, nm = p ? dispName(p) : '';
    window.__fmPick = p ? { pid: p.id, name: nm } : null; window.__fmCand = []; window.__fmWarn = '';
    const x = await Swal.fire({
        title: 'تسجيل طلب غير متوفر', confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء', showCancelButton: true, confirmButtonColor: '#0f766e', reverseButtons: true, focusConfirm: false,
        html: `<div class="fm-q" dir="rtl">${p ? `<div class="fu-item"><span dir="ltr">${fuEsc(nm)}</span></div>` : `<input id="fmItem" class="fu-in" placeholder="اسم المادة المطلوبة" autocomplete="off" value="${fuEsc(name || '')}" oninput="fmSuggest()"><div id="fmSug" class="fm-sug"></div>`}
            <div class="fm-l">ماذا فعل الزبون؟</div>
            <div class="cu-seg" id="fmAlt">${Object.keys(FM_ALT).map((k, i) => `<button type="button" data-a="${k}" class="${i ? '' : 'on'}" onclick="document.querySelectorAll('#fmAlt button').forEach(b => b.classList.toggle('on', b === this))">${FM_ALT[k]}</button>`).join('')}</div>
            <div class="fm-l">سبب عدم البيع (اختياري)</div>
            <div class="cu-seg fm-why" id="fmWhy">${Object.keys(FM_WHY).map(k => `<button type="button" data-w="${k}" onclick="var on=this.classList.contains('on');document.querySelectorAll('#fmWhy button').forEach(b=>b.classList.remove('on'));if(!on)this.classList.add('on')">${FM_WHY[k]}</button>`).join('')}</div>
            <div class="fm-row"><label>الكمية المطلوبة<input id="fmQty" class="fu-in" type="number" inputmode="numeric" min="1" value="1"></label><label class="fm-rx"><input type="checkbox" id="fmRx"><span>بوصفة طبية</span></label></div>
            <label class="fm-dt">اسم الطبيب (اختياري)<input id="fmDr" class="fu-in" list="fmDrList" placeholder="اسم الطبيب الذي طلب المادة" autocomplete="off"><datalist id="fmDrList">${fmDrNames().map(n => `<option value="${fuEsc(n)}">`).join('')}</datalist></label>
            <label class="fm-dt">تاريخ الطلب<input id="fmDate" class="fu-in" type="date" value="${todayLocalISO()}" max="${todayLocalISO()}"></label>
            <input id="fmCust" class="fu-in" placeholder="اسم الزبون (اختياري)" autocomplete="off">
            <input id="fmPhone" class="fu-in" type="tel" inputmode="tel" dir="ltr" placeholder="رقم الهاتف (اختياري، للاتصال عند توفر المادة)" autocomplete="off"></div>`,
        didOpen: () => { if (!p && name) fmSuggest(); },
        preConfirm: () => {
            const pick = window.__fmPick, typed = String((fmEl('fmItem') || {}).value || '').trim(), it = p ? nm : (pick ? pick.name : typed);
            if (!it) { Swal.showValidationMessage('اكتب اسم المادة'); return false; }
            if (!p && !pick && window.__fmWarn !== fuNormQ(typed) && (window.__fmCand || []).some(c => c.sim >= .6)) { window.__fmWarn = fuNormQ(typed); Swal.showValidationMessage('توجد مادة مشابهة في القائمة أعلاه: اخترها، أو اضغط حفظ مجدداً لتسجيلها كمادة جديدة'); return false; }
            const dt = String((fmEl('fmDate') || {}).value || todayLocalISO());
            if (!/^\d{4}-\d{2}-\d{2}$/.test(dt)) { Swal.showValidationMessage('اختر تاريخ الطلب'); return false; }
            if (dt > todayLocalISO()) { Swal.showValidationMessage('لا يمكن أن يكون تاريخ الطلب في المستقبل'); return false; }
            const a = document.querySelector('#fmAlt button.on'), w = document.querySelector('#fmWhy button.on'), id = p ? p.id : (pick && pick.pid) || null, prod = id ? products.find(z => z.id === id) : null;
            return { date: dt, item: it, pid: id, alt: a ? a.dataset.a : 'none', why: w ? w.dataset.w : (prod ? (isInStock(prod) ? '' : 'out') : 'never'), qty: Math.max(1, parseInt((fmEl('fmQty') || {}).value) || 1), rx: !!(fmEl('fmRx') || {}).checked, dr: String((fmEl('fmDr') || {}).value || '').replace(/\s+/g, ' ').trim().slice(0, 60), cust: String((fmEl('fmCust') || {}).value || '').trim(), phone: String((fmEl('fmPhone') || {}).value || '').replace(/[^0-9+]/g, '') };
        }
    });
    if (!x.isConfirmed || !x.value) return;
    const v = x.value, rec = { id: fmId(), type: 'miss', pid: v.pid, item: v.item, alt: v.alt, reason: v.why, qty: v.qty, rx: v.rx, dr: v.dr || '', customer: v.cust, phone: v.phone, status: v.phone ? 'open' : '', date: v.date, ts: new Date().toISOString(), by: (typeof userName !== 'undefined' && userName) || 'المدير' };
    const h = Prog.start('حفظ الطلب', { text: 'جارٍ الحفظ...' });
    const ok = await fmPut(rec);
    ok ? h.ok('تم تسجيل الطلب') : h.fail('حُفظ على هذا الجهاز فقط', 'سيُرفع عند توفر الاتصال أو بعد إضافة القاعدة.');
    if (fuOpenFlag && fuScr === 'list' && fuTab === 'miss') fuListRender();
}

// ---------- التقرير ----------
const fmLost = r => { if (r.alt === 'accepted') return 0; const p = fmProd(r); return p ? (Number(p.price) || 0) * Math.max(1, parseInt(r.qty) || 1) : 0; };
function fmGroups() {
    fmAll = fmAll.length ? fmAll : fmLocal();
    const today = new Date(todayLocalISO() + 'T00:00:00'), per = fmPer, md = (per === 0 || per >= 90) ? 4 : 3;
    const age = r => Math.round((today - new Date(String(r.date || '').slice(0, 10) + 'T00:00:00')) / 864e5);
    const m = new Map();
    fmAll.forEach(r => {
        const a = age(r); if (!(a >= 0) || (per && a >= per)) return;
        const c = fmCanon(r), k = c.key, g = m.get(k) || { key: k, pid: c.pid, name: c.name || r.item, n: 0, days: new Set(), cust: new Set(), acc: 0, last: '', recent: 0, older: 0, rows: [], qty: 0, lost: 0, why: {}, rx: 0, wk: new Array(8).fill(0) };
        g.n++; g.qty += Math.max(1, parseInt(r.qty) || 1); g.days.add(r.date); if (r.customer) g.cust.add(fuNormQ(r.customer)); if (r.alt === 'accepted') g.acc++;
        if (r.reason) g.why[r.reason] = (g.why[r.reason] || 0) + 1; if (r.rx) g.rx++; g.lost += fmLost(r);
        if (String(r.date) > g.last) g.last = r.date;
        if (per && a < per / 2) g.recent++; else g.older++;
        const w = Math.floor(a / 7); if (w < 8) g.wk[7 - w]++;
        g.rows.push(r); m.set(k, g);
    });
    return [...m.values()].map(g => {
        g.d = g.days.size; const p = g.pid ? products.find(x => x.id === g.pid) : null; if (p) g.name = dispName(p);
        g.verdict = g.n >= 3 && g.d >= md && g.acc / g.n <= 0.5 && (g.cust.size === 0 || g.cust.size >= 2) ? ['يستحق التوفير', 'ok'] : g.n >= 2 ? ['راقب', 'wb'] : ['عابر', ''];
        return g;
    }).sort((a, b) => b.n - a.n || b.d - a.d || String(b.last).localeCompare(String(a.last)));
}
function fmProd(r) { const c = fmCanon(r); return c.pid ? products.find(x => x.id === c.pid) : null; }
async function fmUpd(rec) {
    delete rec.sy; fmAll = fmAll.filter(x => x.id !== rec.id); fmAll.unshift(rec); fmSort(); fmStore();
    if (cloudReady()) await fmPush(rec); fmStore();
}
function fmCalls(st) { fmAll = fmAll.length ? fmAll : fmLocal(); return fmAll.filter(r => r.phone && (st === 'open' ? r.status === 'open' : r.status === 'called' || r.status === 'dropped')).sort((a, b) => st === 'open' ? String(a.date).localeCompare(String(b.date)) : String(b.date).localeCompare(String(a.date))); }
function fmCallRow(r) {
    const p = fmProd(r), inS = p && isInStock(p), d = fuAgo(r.date);
    return `<div class="cu-row fu-row ${inS && r.status === 'open' ? 'fu-late' : ''}" onclick="fmCallDetail('${r.id}')"><div class="cu-av fu-av ${r.status === 'open' ? (inS ? 'ok' : 'wb') : 'ok'}">☎</div>
        <div><b dir="ltr">${fuEsc(r.item)}</b><small>${fuEsc([r.customer, r.phone].filter(Boolean).join(' • '))}</small><small>${fuEsc(fmtDateDMY(r.date))}${r.status === 'open' && d ? ' • منذ ' + fmtNum(d) + ' يوم' : ''}${r.status === 'called' ? ' • تم الاتصال' : r.status === 'dropped' ? ' • لم يعد يريدها' : ''}</small></div>
        <div class="fu-st ${inS && r.status === 'open' ? 'ok' : 'wb'}">${r.status !== 'open' ? '' : inS ? 'متوفرة الآن' : 'بانتظار التوفر'}</div></div>`;
}
function fmCallDetail(id) {
    const r = fmAll.find(x => x.id === id); if (!r) return;
    const p = fmProd(r), inS = p && isInStock(p);
    Swal.fire({
        title: 'طلب زبون', showConfirmButton: false, showCloseButton: true,
        html: `<div class="fu-det" dir="rtl"><div class="fu-dr"><span>المادة</span><b dir="ltr">${fuEsc(r.item)}</b></div>${inS ? '<div class="fu-dr"><span>الحالة</span><b>متوفرة الآن بالمخزن</b></div>' : ''}
        ${r.customer ? `<div class="fu-dr"><span>الزبون</span><b>${fuEsc(r.customer)}</b></div>` : ''}<div class="fu-dr"><span>الهاتف</span><b><a href="tel:${fuEsc(r.phone)}" dir="ltr">${fuEsc(r.phone)}</a></b></div>
        <div class="fu-dr"><span>التاريخ</span><b>${fuEsc(fmtDateDMY(r.date))}</b></div>${r.by ? `<div class="fu-dr"><span>سجّله</span><b>${fuEsc(r.by)}</b></div>` : ''}${r.alt ? `<div class="fu-dr"><span>ماذا فعل</span><b>${fuEsc(FM_ALT[r.alt] || '')}</b></div>` : ''}
        <div class="fu-acts"><a class="fu-ab ok" href="tel:${fuEsc(r.phone)}" style="text-decoration:none;text-align:center">اتصال</a>
        ${r.status === 'open' ? `<button type="button" class="fu-ab ok" onclick="Swal.close();fmCallAct('${id}','called')">تم الاتصال</button><button type="button" class="fu-ab" onclick="Swal.close();fmCallAct('${id}','dropped')">لم يعد يريدها</button>` : `<button type="button" class="fu-ab" onclick="Swal.close();fmCallAct('${id}','open')">إعادة للقائمة</button>`}
        <button type="button" class="fu-ab bad" onclick="Swal.close();fmCallAct('${id}','del')">حذف</button></div></div>`
    });
}
async function fmCallAct(id, a) {
    const r = fmAll.find(x => x.id === id); if (!r) return;
    const sure = (t, txt, b, danger) => Swal.fire({ icon: 'warning', title: t, html: txt, showCancelButton: true, confirmButtonText: b, cancelButtonText: 'إلغاء', confirmButtonColor: danger ? '#b91c1c' : '#0f1c38', reverseButtons: true }).then(x => x.isConfirmed);
    if (a === 'dropped' && !(await sure('إنهاء هذا الطلب؟', 'سيُنقل إلى المنتهية دون اتصال.', 'نعم، أنهِ'))) return;
    if (a === 'del' && !(await sure('حذف هذا الطلب؟', 'لا يمكن التراجع عن الحذف.', 'نعم، احذف', true))) return;
    const h = Prog.start('حفظ', { text: 'جارٍ الحفظ...' });
    if (a === 'del') {
        fmAll = fmAll.filter(x => x.id !== id); fmStore(); let ok = true; dqAdd('diwanFmDelQ', id);
        if (cloudReady()) { try { await fsWrite(db.collection(FM_COLL).doc(id).delete()); dqDone('diwanFmDelQ', id); } catch (e) { ok = false; } }
        ok ? h.ok('تم الحذف') : h.fail('تعذر الحذف من السحابة', 'سيبقى في السحابة.');
    } else {
        const n = { ...r, status: a }; if (a === 'called') n.calledAt = todayLocalISO(); else delete n.calledAt;
        await fmUpd(n); h.ok('تم الحفظ');
    }
    if (fuOpenFlag && fuScr === 'list') fuListRender();
}
function fmAllHtml() {
    const sv = fmPer; fmPer = 0; let gs; try { gs = fmGroups(); } finally { fmPer = sv; }
    const row = g => {
        const p = g.pid ? products.find(x => x.id === g.pid) : null, st = !p ? ['غير مسجلة بالكتالوج', 'n'] : isInStock(p) ? ['متوفرة الآن', 'ok'] : ['غير متوفرة', 'bad'];
        const wait = g.rows.filter(r => r.phone && r.status === 'open').length;
        return `<div class="cu-row fu-row fmx-all" data-q="${fuEsc(String(g.name).toLowerCase())}" onclick="fmDetail(decodeURIComponent('${fmEnc(g.key)}'))"><div class="cu-av fu-av ${g.verdict[1]}">${fmtNum(g.n)}</div>
        <div><b dir="ltr">${fuEsc(g.name)}</b><small>طُلبت ${fmPl(g.n, 'مرة واحدة', 'مرتين', 'مرات', 'مرة')} • آخر طلب: ${fuEsc(fmShortDate(g.last))}</small>
        <small class="fmx-l2"><span class="fm-chip ${st[1]}">${st[0]}</span>${wait ? `<span class="fm-chip wb">☎ ${fmPl(wait, 'زبون ينتظر', 'زبونان ينتظران', 'زبائن ينتظرون', 'زبوناً ينتظر')}</span>` : ''}</small></div>
        <div class="fmx-side"><div class="fu-st ${g.verdict[1]}">${g.verdict[1] ? g.verdict[0] : ''}</div></div></div>`;
    };
    const srch = `<input type="search" class="fu-in fmx-q" placeholder="بحث في المواد المطلوبة" aria-label="بحث" oninput="const q=this.value.trim().toLowerCase();document.querySelectorAll('.fmx-all').forEach(e=>{e.style.display=(!q||e.dataset.q.includes(q))?'':'none'})">`;
    return gs.length ? srch + gs.map(row).join('') : '<div class="cu-none">لا توجد طلبات مسجّلة بعد. اضغط «+ تسجيل طلب غير متوفر» لإضافة أول مادة.</div>';
}
function fmBodyHtml() {
    const nOpen = fmCalls('open').length, ch = [['all', 'الكل'], ['call', 'بانتظار الاتصال' + (nOpen ? ' (' + fmtNum(nOpen) + ')' : '')], ['done', 'تم الاتصال'], ['dr', 'الأطباء'], ['stats', 'الإحصاء']];
    const bar = `<button type="button" class="cn-new" onclick="fmQuick(null,'')">+ تسجيل طلب غير متوفر</button><div class="cn-chips fu-chips">${ch.map(([k, l]) => `<button type="button" class="cn-chip ${fmView === k ? 'on' : ''}" onclick="fmView='${k}';fuListRender()">${l}</button>`).join('')}</div>`;
    if (fmView === 'all') return bar + fmAllHtml();
    if (fmView === 'call' || fmView === 'done') {
        const rows = fmCalls(fmView === 'call' ? 'open' : 'done');
        return bar + (rows.map(fmCallRow).join('') || `<div class="cu-none">${fmView === 'call' ? 'لا توجد طلبات بانتظار الاتصال. أدخل رقم الزبون عند التسجيل لتظهر هنا.' : 'لا توجد طلبات منتهية.'}</div>`);
    }
    if (fmView === 'dr') return bar + fmDrHtml();
    return bar + fmStatsHtml();
}

// ---------- الأطباء: من يطلب ماذا وكم مرة ----------
function fmDrNames() {   // أسماء الأطباء المسجّلة سابقاً (الأكثر تكراراً أولاً) لاقتراحها عند التسجيل
    const m = new Map(); (fmAll.length ? fmAll : fmLocal()).forEach(r => { const n = String(r.dr || '').replace(/\s+/g, ' ').trim(); if (!n) return; const k = fuNormQ(n), o = m.get(k) || { n: 0, names: {} }; o.n++; o.names[n] = (o.names[n] || 0) + 1; m.set(k, o); });
    return [...m.values()].sort((a, b) => b.n - a.n).map(o => Object.keys(o.names).sort((a, b) => o.names[b] - o.names[a])[0]);
}
function fmDrGroups() {
    fmAll = fmAll.length ? fmAll : fmLocal();
    const today = new Date(todayLocalISO() + 'T00:00:00'), age = r => Math.round((today - new Date(String(r.date || '').slice(0, 10) + 'T00:00:00')) / 864e5), m = new Map();
    fmAll.forEach(r => {
        const nm = String(r.dr || '').replace(/\s+/g, ' ').trim(); if (!nm) return; const a = age(r); if (!(a >= 0) || (fmPer && a >= fmPer)) return;
        const k = fuNormQ(nm), g = m.get(k) || { key: k, name: nm, n: 0, qty: 0, items: new Map(), last: '', rows: [] };
        g.n++; g.qty += Math.max(1, parseInt(r.qty) || 1); if (String(r.date) > g.last) g.last = r.date; g.rows.push(r);
        const c = fmCanon(r), it = g.items.get(c.key) || { key: c.key, name: c.name || r.item, pid: c.pid, n: 0, qty: 0 }; it.n++; it.qty += Math.max(1, parseInt(r.qty) || 1); g.items.set(c.key, it); m.set(k, g);
    });
    return [...m.values()].map(g => { g.list = [...g.items.values()].map(it => { const p = it.pid ? products.find(x => x.id === it.pid) : null; if (p) it.name = dispName(p); it.p = p; return it; }).sort((a, b) => b.n - a.n || b.qty - a.qty); return g; }).sort((a, b) => b.n - a.n || String(b.last).localeCompare(String(a.last)));
}
function fmDrHtml() {
    const gs = fmDrGroups(); window.__fmDrG = gs;
    const pers = [[30, '30 يوماً'], [90, '90 يوماً'], [0, 'الكل']], perSel = `<div class="fmx-per"><span>الفترة</span><select class="fu-in" onchange="fmPer=+this.value;fuListRender()" aria-label="الفترة">${pers.map(([k, l]) => `<option value="${k}"${fmPer === k ? ' selected' : ''}>${l}</option>`).join('')}</select></div>`;
    if (!gs.length) return perSel + '<div class="cu-none">لا توجد طلبات مسجّلة باسم طبيب في هذه المدة. اكتب «اسم الطبيب» عند تسجيل الطلب لتظهر هنا.</div>';
    return perSel + gs.map((g, i) => `<div class="cu-row fu-row" onclick="fmDrDetail(${i})"><div class="cu-av fu-av">${fmtNum(g.n)}</div>
        <div><b>د. ${fuEsc(g.name)}</b><small>${fmPl(g.n, 'طلب واحد', 'طلبان', 'طلبات', 'طلباً')} • ${fmPl(g.list.length, 'مادة واحدة', 'مادتان', 'مواد', 'مادة')} • آخر طلب: ${fuEsc(fmShortDate(g.last))}</small>
        <small class="fmx-l2" dir="ltr">${g.list.slice(0, 3).map(it => fuEsc(it.name) + ' ×' + fmtNum(it.n)).join(' · ')}</small></div></div>`).join('');
}
function fmDrDetail(i) {
    const g = (window.__fmDrG || [])[i]; if (!g) return;
    Swal.fire({
        title: 'د. ' + g.name, showConfirmButton: false, showCloseButton: true,
        html: `<div class="fu-det" dir="rtl"><div class="fu-dr"><span>عدد الطلبات (${fmPer ? 'آخر ' + fmtNum(fmPer) + ' يوماً' : 'كل الفترات'})</span><b>${fmtNum(g.n)}</b></div>
        <div class="fu-dr"><span>إجمالي الكميات المطلوبة</span><b>${fmtNum(g.qty)}</b></div>
        ${g.list.map(it => `<div class="fu-dr fm-e"><span dir="ltr">${fuEsc(it.name)}</span><b>${fmPl(it.n, 'مرة واحدة', 'مرتين', 'مرات', 'مرة')}${it.p ? (isInStock(it.p) ? ' • متوفرة الآن' : ' • غير متوفرة') : ' • غير مسجلة بالكتالوج'}</b></div>`).join('')}</div>`
    });
}

// ---------- التجارب: توفير مادة 30 يوماً وقياس مبيعاتها ----------
function fmTrials() { try { return JSON.parse(lsGet(FM_TR)) || []; } catch (e) { return []; } }
function fmTrialsSave(a) { lsSet(FM_TR, JSON.stringify(a)); }
function fmTrialStat(t) {
    const p = products.find(x => x.id === t.pid); let sold = 0;
    (billAll || []).forEach(b => { if (!b || !b.issued || b.cancelled || String(b.date || '') < t.start) return; (b.items || []).forEach(it => { if (it.pid !== t.pid) return; const q = parseFloat(it.qty) || 0; sold += it.unit === 'part' && p && hasRetail(p) ? q / subCountOf(p) : q; }); });
    sold = Math.round(sold * 100) / 100; const days = fuAgo(t.start), need = Math.max(2, t.base || 0);
    return { days, sold, need, v: days < 30 ? ['جارية', 'wb'] : sold >= need ? ['نجحت', 'ok'] : ['ضعيفة', 'bad'] };
}
// ---------- إضافة المادة إلى قائمة الطلبية في «تقدير الاحتياج» ----------
function fmToOrder(key, quiet) {
    const g = fmGroups().find(x => x.key === key); if (!g) return false;
    if (typeof ndState !== 'function') { Swal.fire({ icon: 'info', title: 'غير متاح', text: 'قائمة الطلبية غير متاحة في هذه الصفحة.', confirmButtonColor: '#0f1c38' }); return false; }
    const s = ndState();
    if (g.pid) { delete s.off[g.pid]; delete s.ordered[g.pid]; if (!s.extra.includes(g.pid)) s.extra.push(g.pid); ndSave(s); }
    else { const k = normSearch(g.name); let c = s.custom.find(x => normSearch(x.name) === k); if (!c) { s.cseq = (s.cseq || 0) + 1; c = { id: -s.cseq, name: g.name }; s.custom.push(c); } delete s.off[c.id]; if (!s.qty[c.id]) s.qty[c.id] = Math.max(1, Math.round(g.qty / Math.max(1, g.d))); ndSave(s); }
    try { if (typeof ndBadge === 'function') ndBadge(); } catch (e) { /* تجاهل */ }
    if (!quiet) Swal.fire({ icon: 'success', title: 'أُضيفت إلى قائمة الطلبية', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 });
    return true;
}
async function fmTrialStart(key) {
    const g = fmGroups().find(x => x.key === key); if (!g) return;
    if (!g.pid) { Swal.fire({ icon: 'info', title: 'اربطها بمادة من الكتالوج أولاً', text: 'تحتاج التجربة إلى مادة في المخزن لقياس مبيعاتها.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    if (fmTrials().some(t => t.pid === g.pid && fmTrialStat(t).days < 30)) { Swal.fire({ icon: 'info', title: 'التجربة جارية بالفعل', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const c = await Swal.fire({ icon: 'question', title: 'بدء تجربة توفير 30 يوماً؟', html: 'تُضاف المادة إلى قائمة الطلبية، وتُقاس مبيعاتها خلال 30 يوماً.<br>النجاح: بيع ما لا يقل عن <b>' + fmtNum(Math.max(2, g.d)) + '</b> عبوة.', showCancelButton: true, confirmButtonText: 'ابدأ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f766e', reverseButtons: true });
    if (!c.isConfirmed) return;
    const a = fmTrials(); a.unshift({ id: 'tr' + Date.now().toString(36), key: g.key, pid: g.pid, name: g.name, start: todayLocalISO(), base: g.d }); fmTrialsSave(a); fmToOrder(key, true);
    Swal.fire({ icon: 'success', title: 'بدأت التجربة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); if (fuOpenFlag && fuScr === 'list') fuListRender();
}
function fmTrialOpen(id) {
    const t = fmTrials().find(x => x.id === id); if (!t) return; const s = fmTrialStat(t);
    Swal.fire({ title: 'تجربة توفير', showConfirmButton: false, showCloseButton: true, html: `<div class="fu-det" dir="rtl"><div class="fu-dr"><span>المادة</span><b dir="ltr">${fuEsc(t.name)}</b></div>
        <div class="fu-dr"><span>بدأت</span><b>${fuEsc(fmtDateDMY(t.start))}</b></div><div class="fu-dr"><span>الأيام المنقضية</span><b>${fmtNum(Math.min(s.days, 30))} من 30</b></div>
        <div class="fu-dr"><span>المباع منذ البداية</span><b>${fmtNum(s.sold)} عبوة</b></div><div class="fu-dr"><span>حد النجاح</span><b>${fmtNum(s.need)} عبوة</b></div><div class="fu-dr"><span>النتيجة</span><b>${fuEsc(s.v[0])}</b></div>
        <div class="fu-acts"><button type="button" class="fu-ab bad" onclick="Swal.close();fmTrialDel('${id}')">حذف التجربة</button></div></div>` });
}
async function fmTrialDel(id) {
    const c = await Swal.fire({ icon: 'warning', title: 'حذف هذه التجربة؟', text: 'لا يمكن التراجع عن الحذف.', showCancelButton: true, confirmButtonText: 'نعم، احذف', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', reverseButtons: true });
    if (!c.isConfirmed) return; fmTrialsSave(fmTrials().filter(t => t.id !== id)); if (fuOpenFlag && fuScr === 'list') fuListRender();
}
// ---------- الدمج: ربط الأسماء المختلفة بمادة واحدة ----------
async function fmApplyMerge(srcKey, pid, name) {
    const rows = fmAll.filter(r => fmKey(r) === srcKey); if (!rows.length) return;
    const h = Prog.start('دمج الطلبات', { text: 'جارٍ الدمج...' });
    try { for (const r of rows) { fmAliasSet(r.item, pid ? { pid, name } : { name }); await fmUpd({ ...r, pid: pid || null, item: name }); } _fmIdxN = -1; h.ok('تم دمج ' + fmtNum(rows.length) + ' طلب'); }
    catch (e) { h.fail('تعذر الدمج', (e && e.message) || ''); }
    if (fuOpenFlag && fuScr === 'list') fuListRender();
}
async function fmMergePair(a, b) {
    const ga = fmGroups().find(x => x.key === a), gb = fmGroups().find(x => x.key === b); if (!ga || !gb) return;
    const tgt = ga.pid && !gb.pid ? ga : gb.pid && !ga.pid ? gb : ga.n >= gb.n ? ga : gb, src = tgt === ga ? gb : ga;
    const c = await Swal.fire({ icon: 'question', title: 'دمج الاسمين؟', html: `سيُدمج «<span dir="ltr">${fuEsc(src.name)}</span>» في «<span dir="ltr">${fuEsc(tgt.name)}</span>».`, showCancelButton: true, confirmButtonText: 'ادمج', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f766e', reverseButtons: true });
    if (c.isConfirmed) await fmApplyMerge(src.key, tgt.pid, tgt.name);
}
function fmLinkOpen(key) {
    window.__fmLinkKey = key;
    Swal.fire({ title: 'ربط بمادة من الكتالوج', showConfirmButton: false, showCloseButton: true, html: `<div dir="rtl"><input id="fmLq" class="fu-in" type="search" autocomplete="off" placeholder="ابحث بالاسم أو الباركود" oninput="fmLinkSearch()"><div id="fmLres" class="fm-sug"></div></div>`, didOpen: () => { const i = fmEl('fmLq'); if (i) i.focus(); } });
}
function fmLinkSearch() {
    const q = normSearch((fmEl('fmLq') || {}).value || ''), box = fmEl('fmLres'); if (!box) return; if (!q) { box.innerHTML = ''; return; }
    const toks = q.split(' '); window.__fmLinkRes = products.filter(p => !p.arch).map(p => [p, searchScore(p, q, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 10).map(x => x[0]);
    box.innerHTML = window.__fmLinkRes.map((p, i) => `<button type="button" class="cn-res" onclick="fmLinkPick(${i})"><span dir="ltr">${dispNameHtml(p)}</span><em>${fuEsc(stockLabel(p))}</em></button>`).join('') || '<div class="cu-none">لا توجد نتائج</div>';
}
async function fmLinkPick(i) {
    const p = (window.__fmLinkRes || [])[i], key = window.__fmLinkKey; if (!p || !key) return; Swal.close();
    const c = await Swal.fire({ icon: 'question', title: 'ربط الطلبات بهذه المادة؟', html: `<span dir="ltr">${fuEsc(dispName(p))}</span>`, showCancelButton: true, confirmButtonText: 'اربط', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f766e', reverseButtons: true });
    if (c.isConfirmed) await fmApplyMerge(key, p.id, dispName(p));
}
// ---------- العرض ----------
function fmSpark(wk) {
    const mx = Math.max(1, ...wk), w = 14, g = 4, H = 30;
    return `<svg width="${wk.length * (w + g)}" height="${H}" viewBox="0 0 ${wk.length * (w + g)} ${H}" role="img" aria-label="الطلبات في آخر 8 أسابيع">${wk.map((v, i) => { const h = v ? Math.max(3, Math.round(v / mx * (H - 2))) : 1; return `<rect x="${i * (w + g)}" y="${H - h}" width="${w}" height="${h}" rx="2" fill="${v ? '#0f766e' : '#cbd5e1'}"/>`; }).join('')}</svg>`;
}
function fmStatsHtml() {
    const gs = fmGroups(), pers = [[30, '30 يوماً'], [90, '90 يوماً'], [0, 'الكل']];
    const tot = gs.reduce((a, g) => a + g.n, 0), lost = gs.reduce((a, g) => a + g.lost, 0), nOk = gs.filter(g => g.verdict[1] === 'ok').length;
    const short = n => n >= 1e6 ? (Math.round(n / 1e5) / 10) + ' مليون' : n >= 1e3 ? fmtNum(Math.round(n / 1e3)) + ' ألف' : fmtNum(Math.round(n));
    const tile = (l, v, c) => `<div class="fm-tile ${c || ''}"><b>${v}</b><small>${l}</small></div>`;
    const sum = `<div class="fm-tiles">${tile('طلبات', fmtNum(tot))}${tile('مواد', fmtNum(gs.length))}${tile('للتوفير', fmtNum(nOk), nOk ? 'ok' : '')}${tile('مبيعات ضائعة', lost ? short(lost) : '—')}</div>`;
    const perSel = `<div class="fmx-per"><span>الفترة</span><select class="fu-in" onchange="fmPer=+this.value;fuListRender()" aria-label="الفترة">${pers.map(([k, l]) => `<option value="${k}" ${fmPer === k ? 'selected' : ''}>${k ? 'آخر ' + l : 'كل الفترات'}</option>`).join('')}</select></div>`;
    const row = g => {
        const p = g.pid ? products.find(x => x.id === g.pid) : null, st = !p ? ['غير مسجلة بالكتالوج', 'n'] : isInStock(p) ? ['متوفرة الآن', 'ok'] : ['غير متوفرة', 'bad'];
        const tr = g.n >= 3 && g.d >= 2 ? (g.recent > g.older ? '↑' : g.recent < g.older ? '↓' : '→') : '•', add = g.verdict[1] === 'ok' ? `<button type="button" class="fm-add" onclick="event.stopPropagation();fmToOrder(decodeURIComponent('${fmEnc(g.key)}'))">＋ للطلبية</button>` : '';
        return `<div class="cu-row fu-row" onclick="fmDetail(decodeURIComponent('${fmEnc(g.key)}'))"><div class="cu-av fu-av ${g.verdict[1]}">${tr}</div>
        <div><b dir="ltr">${fuEsc(g.name)}</b><small>طُلبت ${fmPl(g.n, 'مرة واحدة', 'مرتين', 'مرات', 'مرة')} • في ${fmPl(g.d, 'يوم واحد', 'يومين', 'أيام', 'يوماً')}${g.cust.size ? ' • ' + fmPl(g.cust.size, 'زبون واحد', 'زبونان', 'زبائن', 'زبوناً') : ''}${g.acc ? ' • قبل البديل ' + fmtNum(g.acc) : ''}</small>
        <small class="fmx-l2"><span class="fm-chip ${st[1]}">${st[0]}</span> آخر طلب: ${fuEsc(fmShortDate(g.last))}</small></div>
        <div class="fmx-side"><div class="fu-st ${g.verdict[1]}">${g.verdict[0]}</div>${add}</div></div>`;
    };
    const sec = (cls, title, list, fold) => !list.length ? '' : fold
        ? `<details class="fm-det"><summary>${title} <b>${fmtNum(list.length)}</b></summary>${list.map(row).join('')}</details>`
        : `<div class="fmx-sec ${cls}">${title} <b>${fmtNum(list.length)}</b></div>${list.map(row).join('')}`;
    const tr = fmTrials(), trHtml = tr.length ? `<div class="fmx-sec wb">قيد التجربة <b>${fmtNum(tr.length)}</b></div>` + tr.map(t => { const s = fmTrialStat(t); return `<div class="cu-row fu-row" onclick="fmTrialOpen('${t.id}')"><div class="cu-av fu-av ${s.v[1] === 'bad' ? '' : s.v[1]}">⏱</div><div><b dir="ltr">${fuEsc(t.name)}</b><small>اليوم ${fmtNum(Math.min(s.days, 30))} من 30 • بيع ${fmtNum(s.sold)} من ${fmtNum(s.need)} عبوة</small></div><div class="fu-st ${s.v[1]}">${s.v[0]}</div></div>`; }).join('') : '';
    const cand = gs.slice(0, 60), pairs = []; for (let i = 0; i < cand.length && pairs.length < 4; i++) for (let j = i + 1; j < cand.length && pairs.length < 4; j++) if (fmSim(cand[i].name, cand[j].name) >= .72) pairs.push([cand[i], cand[j]]);
    const mg = pairs.length ? `<div class="fmx-sec wb">أسماء قد تكون مكررة <b>${fmtNum(pairs.length)}</b></div>` + pairs.map(([a, b]) => `<div class="fm-dup"><span dir="ltr">${fuEsc(a.name)}</span><span dir="ltr">${fuEsc(b.name)}</span><button type="button" class="fm-add" onclick="fmMergePair(decodeURIComponent('${fmEnc(a.key)}'),decodeURIComponent('${fmEnc(b.key)}'))">دمج</button></div>`).join('') : '';
    return `${perSel}${sum}${trHtml}${sec('ok', 'يستحق التوفير', gs.filter(g => g.verdict[1] === 'ok'))}${sec('wb', 'راقب', gs.filter(g => g.verdict[1] === 'wb'))}${sec('', 'طلبات عابرة', gs.filter(g => !g.verdict[1]))}${mg}
        ${gs.length ? '' : '<div class="cu-none">لا توجد طلبات مسجّلة في هذه المدة.</div>'}
        <details class="fm-note fm-how"><summary>كيف يُحسب التقييم؟</summary><div>• «يستحق التوفير»: ${(fmPer === 0 || fmPer >= 90) ? '4' : '3'} طلبات فأكثر في ${(fmPer === 0 || fmPer >= 90) ? '4' : '3'} أيام مختلفة، وقبول البديل لا يتجاوز النصف، ومن أكثر من زبون إن سُجّلت الأسماء.</div><div>• السهم (بعد 3 طلبات): ↑ الطلب يتزايد، ↓ يتناقص، → ثابت، مقارنةً بنصف المدة الأقدم.</div><div>• المبيعات الضائعة تقدير: سعر البيع × الكمية المطلوبة، دون الطلبات التي قبل صاحبها البديل.</div><div>• القرار النهائي بحسب الربح والصلاحية.</div></details>`;
}
function fmDetail(key) {
    const g = fmGroups().find(x => x.key === key); if (!g) return;
    const allN = fmAll.filter(r => fmKey(r) === key).length, list = g.rows.slice().sort((a, b) => String(b.ts || b.date).localeCompare(String(a.ts || a.date))).slice(0, 15), k = fmEnc(key);
    const why = Object.keys(g.why).map(w => (FM_WHY[w] || w) + ' ' + fmtNum(g.why[w])).join(' • ');
    Swal.fire({
        title: 'تفاصيل الطلب', showConfirmButton: false, showCloseButton: true,
        html: `<div class="fu-det" dir="rtl"><div class="fu-dr"><span>المادة</span><b dir="ltr">${fuEsc(g.name)}</b></div>
        <div class="fu-dr"><span>عدد الطلبات (${fmPer ? 'آخر ' + fmtNum(fmPer) + ' يوماً' : 'كل الفترات'})</span><b>${fmtNum(g.n)}</b></div>${allN > g.n ? `<div class="fu-dr"><span>في كل الفترات</span><b>${fmtNum(allN)}</b></div>` : ''}<div class="fu-dr"><span>الكمية الإجمالية</span><b>${fmtNum(g.qty)}</b></div><div class="fu-dr"><span>أيام مختلفة</span><b>${fmtNum(g.d)}</b></div>
        <div class="fu-dr"><span>زبائن مسمّون</span><b>${fmtNum(g.cust.size)}</b></div><div class="fu-dr"><span>قبلوا البديل</span><b>${fmtNum(g.acc)}</b></div>
        ${g.rx ? `<div class="fu-dr"><span>بوصفة طبية</span><b>${fmtNum(g.rx)}</b></div>` : ''}${why ? `<div class="fu-dr"><span>الأسباب</span><b>${fuEsc(why)}</b></div>` : ''}${g.lost ? `<div class="fu-dr"><span>مبيعات ضائعة (تقدير)</span><b>${fmtNum(Math.round(g.lost))} د.ع</b></div>` : ''}
        <div class="fu-dr"><span>آخر 8 أسابيع</span><b>${fmSpark(g.wk)}</b></div>
        ${list.map(r => `<div class="fu-dr fm-e"><span>${fuEsc(fmtDateDMY(r.date))}</span><b>${fuEsc(FM_ALT[r.alt] || '')}${r.customer ? ' • ' + fuEsc(r.customer) : ''}${r.phone ? ' • ' + fuEsc(r.phone) : ''}${r.dr ? ' • د. ' + fuEsc(r.dr) : ''}${r.by ? ' • ' + fuEsc(r.by) : ''}</b></div>`).join('')}
        <div class="fu-acts"><button type="button" class="fu-ab ok" onclick="Swal.close();fmToOrder(decodeURIComponent('${k}'))">أضف للطلبية</button><button type="button" class="fu-ab ok" onclick="Swal.close();fmTrialStart(decodeURIComponent('${k}'))">تجربة توفير 30 يوماً</button>
        <button type="button" class="fu-ab" onclick="Swal.close();fmQuick(${g.pid ? g.pid : 'null'},decodeURIComponent('${fmEnc(g.name)}'))">تسجيل طلب آخر</button>${g.pid ? '' : `<button type="button" class="fu-ab" onclick="Swal.close();fmLinkOpen(decodeURIComponent('${k}'))">ربط بمادة من الكتالوج</button>`}
        <button type="button" class="fu-ab" onclick="Swal.close();fmRename(decodeURIComponent('${k}'))">تعديل الاسم</button>
        <button type="button" class="fu-ab bad" onclick="Swal.close();fmDelGroup(decodeURIComponent('${k}'))">حذف السجلات</button></div></div>`
    });
}
// تعديل اسم المادة المسجّلة في الطلبات: يُطبَّق على كل سجلاتها (ويُحفظ كاسم بديل حتى لا يعود الاسم القديم عند التسجيل لاحقاً)
async function fmRename(key) {
    const g = fmGroups().find(x => x.key === key); if (!g) return;
    const x = await Swal.fire({ title: 'تعديل اسم المادة', input: 'text', inputValue: g.name, inputAttributes: { dir: 'ltr', autocapitalize: 'off' }, showCancelButton: true, confirmButtonText: 'حفظ الاسم', cancelButtonText: 'إلغاء', reverseButtons: true,
        inputValidator: v => (String(v || '').trim() ? undefined : 'أدخل اسم المادة') });
    const nm = x.isConfirmed ? String(x.value || '').trim() : '';
    if (!nm || nm === g.name) return;
    await fmApplyMerge(key, g.pid || null, nm);
}
async function fmDelGroup(key) {
    const rows = fmAll.filter(r => fmKey(r) === key); if (!rows.length) return;
    const x = await Swal.fire({ icon: 'warning', title: 'حذف سجلات هذه المادة؟', html: `سيُحذف <b>${fmtNum(rows.length)}</b> سجلاً نهائياً ولا يمكن التراجع.`, showCancelButton: true, confirmButtonText: 'نعم، احذف', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', reverseButtons: true });
    if (!x.isConfirmed) return;
    const h = Prog.start('حذف السجلات', { text: 'جارٍ الحذف...' }); let ok = true;
    const ids = new Set(rows.map(r => r.id)); fmAll = fmAll.filter(r => !ids.has(r.id)); fmStore(); rows.forEach(r => dqAdd('diwanFmDelQ', r.id));
    if (cloudReady()) { for (const r of rows) { try { await fsWrite(db.collection(FM_COLL).doc(r.id).delete()); dqDone('diwanFmDelQ', r.id); } catch (e) { ok = false; } } }
    ok ? h.ok('تم الحذف') : h.fail('تعذر الحذف من السحابة', 'سيبقى بعضها في السحابة.');
    if (fuOpenFlag && fuScr === 'list') fuListRender();
}

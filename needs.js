// ============================================================================
// النواقص والطلبية: قائمة مستقلة تماماً عن الفواتير. تقترح المواد الناقصة (نفاد/قلة/بيع سريع)،
// تحدد منها ما تريد، ثم تُصدر طلب شراء بمفرده (رقم، مذخر، تاريخ) ويُرسَل واتساب أو يُطبع.
// الحالة والطلبات الصادرة محفوظة على الجهاز (لا تلمس الفواتير ولا المخزن).
// ============================================================================
const ND_ST = 'diwanNeedState', ND_OR = 'diwanNeedOrders', ND_NO = 'diwanNeedNo', ND_STALE_DAYS = 30;   // طلب أقدم من هذا لا تُحسب كميته «قيد الطلب»
const ND_CNT = 'diwanNdCounted';
const ndCountedOnly = () => { try { return localStorage.getItem(ND_CNT) !== '0'; } catch (e) { return true; } };
let ndFlt = { noAlt: false }, ndFltOpen = false;   // تصفية العرض (قائمة منسدلة بخانات اختيار)
let ndOpenFlag = false, ndScr = 'list', ndTab = 'list', ndSupF = '', ndQ = '', ndSel = new Set(), ndAddRes = [], ndView = null;
const ndEsc = s => escapeHtml(String(s == null ? '' : s));
function ndState() { let s = {}; try { s = JSON.parse(lsGet(ND_ST)) || {}; } catch (e) { s = {}; } return { qty: s.qty || {}, off: s.off || {}, extra: s.extra || [], ordered: s.ordered || {}, custom: s.custom || [], cseq: s.cseq || 0, sup: s.sup || {}, keep: s.keep || {} }; }
let ndSupC = null;
function ndSave(s) { ndSupC = null; lsSet(ND_ST, JSON.stringify(s)); }
function ndOrders() { try { return (JSON.parse(lsGet(ND_OR)) || []).filter(x => x && x.id); } catch (e) { return []; } }
function ndOrdersSave(a) { lsSet(ND_OR, JSON.stringify(a)); }
const ndAgo = iso => Math.max(0, Math.round((new Date(todayLocalISO() + 'T00:00:00') - new Date(String(iso).slice(0, 10) + 'T00:00:00')) / 864e5));

// ---------- بناء القائمة ----------
function ndOnOrder() {   // pid → الكمية المطلوبة ولم تصل بعد (من الطلبات المفتوحة غير المتقادمة)
    const m = new Map();
    ndOrders().forEach(o => { if (o.status === 'received' || ndAgo(o.date) > ND_STALE_DAYS) return; (o.items || []).forEach(x => { const r = Math.max(0, (parseInt(x.qty) || 0) - (parseInt(x.rcv) || 0)); if (r > 0 && x.pid) m.set(x.pid, (m.get(x.pid) || 0) + r); }); });
    return m;
}
function ndSupPrices() {   // pid → { مذخر → كلفة العبوة الفعلية (مع البونص) من آخر وارد }، مرة واحدة لكل بناء
    const m = new Map(); let src = []; try { src = (typeof puAll !== 'undefined' && puAll.length) ? puAll : (typeof puLocalList === 'function' ? puLocalList() : []); } catch (e) { src = []; }
    const lim = spoFromDays(180);
    src.slice().sort((a, b) => String(a.date).localeCompare(String(b.date))).forEach(r => {
        if (!r || r.cancelled || r.gift || r.bonusOnly || !r.supplier || String(r.date) < lim) return;
        (r.items || []).forEach(l => { const q = parseInt(l.qty) || 0, b = parseInt(l.bonus) || 0, c = parseFloat(l.cost) || 0; if (!l.pid || !(q > 0) || !(c > 0) || l.applied === false) return; const e = c * q / (q + b); const o = m.get(l.pid) || {}; o[r.supplier] = e; m.set(l.pid, o); });
    });
    return m;
}
function ndList() {
    ndList.hid = 0; ndList.dead = []; const cntOnly = ndCountedOnly();
    const st = ndState(), c = typeof spoCfg === 'function' ? spoCfg() : { on: false }, X = c.on && typeof spoCtx === 'function' ? spoCtx(c) : null, oo = ndOnOrder(), out = [];
    ndList.sp = null; ndList.ready = X ? X.ready : false;
    products.forEach(p => {
        if (p.arch || st.off[p.id]) return;
        const onO = oo.get(p.id) || 0, manual = st.extra.includes(p.id), keep = !!st.keep[p.id];
        const i = X ? spoRop(p, X, onO) : { rate: 0, usable: 0, near: 0, onOrder: onO, avail: onO, rop: 0, max: 0, short: false, sug: 0, req: 0, left: null, dead: false };
        const q0 = parseInt(p.qty) || 0, l0 = parseInt(p.loose) || 0, isOut = q0 === 0 && l0 === 0, lowQ = isLowStock(p) || (q0 === 0 && l0 > 0), low = isOut || lowQ, fast = i.short;
        if (!low && !fast && !manual) return;
        if (!manual && onO > 0 && (i.rate > 0 ? i.avail >= i.rop : true)) return;   // لها كمية قيد الطلب تغطي الحاجة
        const hasMin = p.minQty !== undefined && p.minQty !== null && p.minQty !== '';
        if (!manual && !keep && X && c.deadOn && i.dead && !hasMin) { ndList.dead.push({ p, i, out: isOut }); return; }   // بلا مبيعات منذ مدة طويلة: لا تُطلب تلقائياً
        if (!manual && cntOnly && p.counted !== true) { ndList.hid++; return; }   // غير مجرودة: كميتها غير موثوقة فلا تدخل القائمة التلقائية
        const dflt = i.sug > 0 ? i.sug : Math.max(getMinQty(p) * 2 - q0, 1);
        out.push({ p, i, qty: Math.max(1, parseInt(st.qty[p.id]) || dflt), manual: manual && !low && !fast, mine: manual, auto: (low || fast) && (!cntOnly || p.counted === true), out: isOut });
    });
    // مواد أضفتها يدوياً وهي غير موجودة بالمخزن (معرّفها سالب كي لا تتعارض مع معرّفات المخزن)
    st.custom.forEach(cu => {
        if (st.off[cu.id]) return;
        out.push({ p: { id: cu.id, custom: true, name: cu.name, brand: '' }, i: { rate: 0, left: null, sug: 0, onOrder: 0, near: 0, req: 0 }, qty: Math.max(1, parseInt(st.qty[cu.id]) || 1), manual: true, mine: true, auto: false, out: false });
    });
    out.sort((a, b) => (b.out - a.out) || ((a.i.left === null ? 1e9 : a.i.left) - (b.i.left === null ? 1e9 : b.i.left)) || (parseInt(a.p.qty) || 0) - (parseInt(b.p.qty) || 0));
    return out;
}
const ndSupOf = p => { if (!ndSupC) ndSupC = ndState().sup; return ndSupC[p.id] || (p.lastPurchase && p.lastPurchase.supplier) || ''; };   // مذخر اختاره تقدير الاحتياج أولاً ثم آخر وارد
function ndBadge() {
    try {
        const el = document.getElementById('homePoCount'); if (!el) return;
        if (userRole !== 'owner' || currentView !== 'home') { el.style.display = 'none'; return; }
        if (!ndBadge.asked && typeof spoEnsure === 'function') { ndBadge.asked = true; const c0 = spoCfg(); if (c0.on) spoEnsure(c0).then(() => ndBadge()).catch(() => {}); }
        const n = ndList().filter(x => x.auto).length; el.innerText = n; el.style.display = n ? 'flex' : 'none';
    } catch (e) { /* تجاهل */ }
}

// ---------- الإطار ----------
function ndEnsureDom() {
    if (document.getElementById('ndOv')) return;
    const d = document.createElement('div'); d.id = 'ndOv'; d.className = 'cn-ov no-print'; d.setAttribute('dir', 'rtl'); d.style.display = 'none';
    d.innerHTML = '<div class="cn-box" id="ndBox"></div>'; document.body.appendChild(d);
    const pa = document.createElement('div'); pa.id = 'needPrint'; pa.setAttribute('dir', 'rtl'); document.body.appendChild(pa);
}
async function ndOpen() {
    if (userRole !== 'owner') { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'قائمة النواقص للمدير فقط.', confirmButtonColor: '#0f1c38' }); return; }
    ndEnsureDom(); document.getElementById('ndOv').style.display = 'flex'; document.documentElement.classList.add('lk'); document.body.classList.add('ov-open');
    ndOpenFlag = true; ndScr = 'list'; ndTab = 'list'; ndSel = new Set(); ndQ = ''; ndSupF = ''; ndFlt = { noAlt: false }; ndFltOpen = false;
    ndRender();
    try { if (typeof puLoad === 'function' && !puSuppliers.length) await puLoad(); } catch (e) { /* تجاهل */ }
    try { if (typeof spoEnsure === 'function') { const c = spoCfg(); if (c.on) { await spoEnsure(c); if (ndOpenFlag && ndScr === 'list') ndRender(); } } } catch (e) { /* تجاهل */ }
}
function ndClose() {
    const ov = document.getElementById('ndOv'); if (ov) ov.style.display = 'none';
    document.documentElement.classList.remove('lk'); document.body.classList.remove('ov-open'); ndOpenFlag = false; ndScr = 'list'; ndView = null;
    ndBadge();
}
function ndBack() { if (ndScr !== 'list') { ndScr = 'list'; ndView = null; ndRender(); } else ndClose(); }
function ndRender() { if (ndScr === 'order') return ndOrderRender(); if (ndScr === 'add') return ndAddRender(); ndListRender(); }

// ---------- شاشة القائمة ----------
function ndAlts(p) { return (p && !p.custom && typeof spGroupMates === 'function') ? spGroupMates(p).filter(x => isInStock(x)) : []; }   // البدائل المتوفرة (سجل البدائل)
function ndFltTog() { ndFltOpen = !ndFltOpen; ndRender(); }
function ndFltSet(k, v) { ndFlt[k] = !!v; ndRender(); }
function ndFltHtml() {
    const n = Object.values(ndFlt).filter(Boolean).length;
    return `<div class="nd-flt"><button type="button" class="nd-fb" onclick="ndFltTog()" aria-haspopup="listbox" aria-expanded="${ndFltOpen}"><span>تصفية${n ? ' (' + fmtNum(n) + ')' : ''}</span>${ICONS.chevD}</button>${ndFltOpen ? `<div class="cn-dd nd-fdd"><label class="cn-dd-i"><input type="checkbox" ${ndFlt.noAlt ? 'checked' : ''} onchange="ndFltSet('noAlt',this.checked)"><span>إخفاء المواد التي لها بديل</span></label></div>` : ''}</div>`;
}
function ndAltOpen(id) { try { openSheet(id); } catch (e) { /* تجاهل */ } }   // الدخول إلى بطاقة المادة البديلة
function ndExtras(p, i) {   // سطر ثانٍ قصير: قيد الطلب، قريب الانتهاء، المطلوب، آخر كلفة، الأرخص
    const t = [];
    if (i.onOrder > 0) t.push('قيد الطلب ' + fmtNum(i.onOrder));
    if (i.near > 0.5) t.push('قريب الانتهاء ' + fmtNum(Math.round(i.near)));
    if (i.req > 0) t.push('مطلوب ' + fmtNum(i.req) + ' مرة');
    if (!p.custom) {
        const lp = p.lastPurchase && parseFloat(p.lastPurchase.cost) > 0 ? parseFloat(p.lastPurchase.cost) : 0; if (lp) t.push('آخر كلفة ' + fmtNum(lp));
        if (!ndList.sp) ndList.sp = ndSupPrices(); const sp = ndList.sp.get(p.id), cur = ndSupOf(p);
        if (sp) { const e = Object.entries(sp).sort((a, b) => a[1] - b[1]); if (e.length > 1 && e[0][0] !== cur && (!cur || !sp[cur] || e[0][1] < sp[cur] * 0.97)) t.push('الأرخص: ' + e[0][0]); }
    }
    let alt = '';
    {   // البديل الذي حدّده الصيدلي يدوياً (سجل البدائل) ويكون متوفراً
        const a = ndAlts(p).slice(0, 2);
        if (a.length) alt = a.map(x => `<small class="nd-ex nd-alt"><span>بديل متوفر: ${ndEsc(stockLabel(x))}</span><button type="button" dir="ltr" onclick="ndAltOpen(${x.id})">${dispNameHtml(x)}</button></small>`).join('');
    }
    return (t.length ? `<small class="nd-ex">${ndEsc(t.join(' • '))}</small>` : '') + alt;
}
function ndRowsHtml(list) {
    return list.map(({ p, i, qty, manual, out }) => {
        const info = i.rate > 0 ? `يُباع ${Math.round(i.rate * 10) / 10} علبة/يوم • يكفي ${i.left < 1 ? 'أقل من يوم' : Math.floor(i.left) + ' يوماً'}` : (out ? 'نافدة' : 'كمية قليلة');
        return `<div class="nd-row ${ndSel.has(p.id) ? 'on' : ''}" data-id="${p.id}">
            <label class="nd-chk"><input type="checkbox" ${ndSel.has(p.id) ? 'checked' : ''} onchange="ndToggle(${p.id},this.checked)"><i></i></label>
            <div class="nd-main">${p.custom ? `<b dir="auto">${ndEsc(p.name)}</b><small>مادة خارج المخزن • مضافة يدوياً</small>` : `<b dir="ltr" class="nd-lnk" onclick="ndAltOpen(${p.id})">${dispNameHtml(p)}</b><small>المتوفر: ${ndEsc(stockLabel(p))} • ${info}${ndSupOf(p) ? ' • ' + ndEsc(ndSupOf(p)) : ''}${manual && ndTab !== 'mine' ? ' • مضافة يدوياً' : ''}</small>${ndExtras(p, i)}`}</div>
            <div class="nd-qty"><button type="button" onclick="ndStep(${p.id},-1)" aria-label="إنقاص">−</button><input type="number" inputmode="numeric" min="1" value="${qty}" oninput="ndQty(${p.id},this.value)" onfocus="this.select()"><button type="button" onclick="ndStep(${p.id},1)" aria-label="زيادة">+</button></div>
            <button type="button" class="nd-x" onclick="${ndTab === 'mine' ? 'ndUnmine' : 'ndRemove'}(${p.id})" aria-label="إزالة من القائمة">✕</button></div>`;
    }).join('');
}
function ndDeadHtml(list) {   // مواد ناقصة لكن بلا مبيعات منذ مدة: لا تُطلب إلا إذا أبقيتها
    const c = spoCfg();
    return list.map(({ p, out }) => `<div class="nd-row nd-dead" data-id="${p.id}"><div class="nd-main"><b dir="ltr" class="nd-lnk" onclick="ndAltOpen(${p.id})">${dispNameHtml(p)}</b><small>المتوفر: ${ndEsc(stockLabel(p))} • بلا مبيعات منذ ${fmtNum(c.dead)} يوماً</small></div>
        <button type="button" class="nd-keep" onclick="ndKeep(${p.id})">أبقِ في النواقص</button></div>`).join('') || '<div class="cu-none">لا توجد مواد راكدة.</div>';
}
function ndKeep(id) { const s = ndState(); s.keep[id] = 1; ndSave(s); ndRender(); ndBadge(); Swal.fire({ icon: 'success', title: 'تُطلب هذه المادة عند نقصها', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 }); }
function ndFiltered() {
    let list = ndList().filter(x => ndTab === 'mine' ? x.mine : x.auto); const q = ndQ ? normSearch(ndQ) : '', toks = q ? q.split(' ') : [];
    if (ndFlt.noAlt) list = list.filter(x => !ndAlts(x.p).length);
    if (ndSupF) list = list.filter(x => (ndSupF === '__none' ? !ndSupOf(x.p) : ndSupOf(x.p) === ndSupF));
    if (q) list = list.filter(x => x.p.custom ? toks.every(t => normSearch(x.p.name).includes(t)) : searchScore(x.p, q, toks) > 0);
    return list;
}
function ndListRender() {
    ndScr = 'list'; const all = ndList(), sups = [...new Set(all.map(x => ndSupOf(x.p)).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'ar')), noSup = all.some(x => !ndSupOf(x.p));
    if (ndTab === 'dead' && !ndList.dead.length) ndTab = 'list';
    const orders = ndOrders(), openOrd = orders.filter(o => o.status !== 'received').length;
    const nDead = ndList.dead.length;
    const tabs = `<div class="cu-seg nd-tabs"><button type="button" class="${ndTab === 'list' ? 'on' : ''}" onclick="ndTab='list';ndRender()">النواقص (${fmtNum(all.filter(x => x.auto).length)})</button><button type="button" class="${ndTab === 'mine' ? 'on' : ''}" onclick="ndTab='mine';ndRender()">قائمتي (${fmtNum(all.filter(x => x.mine).length)})</button>${nDead ? `<button type="button" class="${ndTab === 'dead' ? 'on' : ''}" onclick="ndTab='dead';ndRender()">راكدة (${fmtNum(nDead)})</button>` : ''}<button type="button" class="${ndTab === 'orders' ? 'on' : ''}" onclick="ndTab='orders';ndRender()">الطلبات${openOrd ? ' (' + fmtNum(openOrd) + ')' : ''}</button></div>`;
    let body, bar = '';
    if (ndTab === 'orders') body = ndOrdersHtml(orders);
    else if (ndTab === 'dead' && nDead) body = '<div class="bill-set-hint">مواد نافدة أو قليلة لكن لم تُبَع منذ ' + fmtNum(spoCfg().dead) + ' يوماً، فلا تُطلب تلقائياً.<br>اضغط «أبقِ في النواقص» لمادة تريد طلبها رغم ذلك.</div>' + ndDeadHtml(ndList.dead);
    else {
        const list = ndFiltered(), allOn = list.length && list.every(x => ndSel.has(x.p.id)), nSel = [...ndSel].filter(id => all.some(x => x.p.id === id)).length;
        const hid = ndTab === 'list' ? ndList.hid : 0;
        body = (ndTab === 'list' ? ndSetHtml(hid) : '<div class="bill-set-hint">قائمة تختار موادها بنفسك: لا تتغير تلقائياً.<br>أضف المادة بالزر ثم حدّد الكمية وأصدر الطلب.<br>يمكنك أيضاً إضافة مادة غير موجودة في المخزن.</div>') + `<div class="nd-tools"><select class="fu-in" onchange="ndSupF=this.value;ndRender()"><option value="">كل المذاخر</option>${sups.map(s => `<option value="${ndEsc(s)}" ${ndSupF === s ? 'selected' : ''}>${ndEsc(s)}</option>`).join('')}${noSup ? `<option value="__none" ${ndSupF === '__none' ? 'selected' : ''}>بلا مذخر معروف</option>` : ''}</select>
            <button type="button" class="nd-add" onclick="ndAddOpen()">+ إضافة مادة</button></div>
            ${ndFltHtml()}
            <div class="fu-q"><input type="search" autocomplete="off" placeholder="بحث في القائمة" value="${ndEsc(ndQ)}" oninput="ndQ=this.value;ndRowsRedraw()"></div>
            <div class="nd-selall"><label class="nd-chk"><input type="checkbox" id="ndAll" ${allOn ? 'checked' : ''} onchange="ndSelAll(this.checked)"><i></i></label><span>تحديد الكل (${fmtNum(list.length)})</span></div>
            <div id="ndRows">${ndRowsHtml(list) || (ndTab === 'mine' ? '<div class="cu-none">قائمتك فارغة. أضف موادك بالزر أعلاه.</div>' : '<div class="cu-none">لا توجد مواد ناقصة 🎉</div>')}</div><div style="height:78px"></div>`;
        bar = `<div class="nd-bar"><button type="button" class="cn-new" id="ndIssueBtn" onclick="ndIssue()" ${nSel ? '' : 'disabled'}>${nSel ? 'إصدار طلب بـ ' + fmtNum(nSel) + ' مادة' : 'حدّد المواد لإصدار الطلب'}</button></div>`;
    }
    document.getElementById('ndBox').innerHTML = `<div class="cn-head"><b>🛒 النواقص والطلبية</b><span></span></div><div class="cn-body">${tabs}${body}</div>${bar}`;
}
function ndRefresh() { try { if (ndOpenFlag && ndScr === 'list') { ndRowsRedraw(); ndBarRefresh(); } ndBadge(); } catch (e) { /* تجاهل */ } }   // تحديث فوري للقائمة المفتوحة بعد تغيّر البدائل أو البيانات من نافذة فوقها
function ndRowsRedraw() { const b = document.getElementById('ndRows'); if (b) b.innerHTML = ndRowsHtml(ndFiltered()) || '<div class="cu-none">لا توجد نتائج.</div>'; }
function ndBarRefresh() {
    const all = new Set(ndList().map(x => x.p.id)), n = [...ndSel].filter(id => all.has(id)).length, b = document.getElementById('ndIssueBtn');
    if (b) { b.disabled = !n; b.innerText = n ? 'إصدار طلب بـ ' + fmtNum(n) + ' مادة' : 'حدّد المواد لإصدار الطلب'; }
    const a = document.getElementById('ndAll'); if (a) { const l = ndFiltered(); a.checked = !!l.length && l.every(x => ndSel.has(x.p.id)); }
}
function ndToggle(id, on) { on ? ndSel.add(id) : ndSel.delete(id); const r = document.querySelector('.nd-row[data-id="' + id + '"]'); if (r) r.classList.toggle('on', on); ndBarRefresh(); }
function ndSelAll(on) { ndFiltered().forEach(x => on ? ndSel.add(x.p.id) : ndSel.delete(x.p.id)); ndRowsRedraw(); ndBarRefresh(); }
function ndQty(id, v) { const s = ndState(); s.qty[id] = Math.max(1, parseInt(v) || 1); ndSave(s); }
function ndStep(id, d) { const s = ndState(), row = document.querySelector('.nd-row[data-id="' + id + '"] input[type=number]'), cur = Math.max(1, parseInt(row ? row.value : s.qty[id]) || 1), n = Math.max(1, cur + d); s.qty[id] = n; ndSave(s); if (row) row.value = n; }
async function ndRemove(id) {
    const p = products.find(x => x.id === id);
    const r = await Swal.fire({ icon: 'warning', title: 'إزالة من القائمة؟', html: `<span dir="ltr">${p ? ndEsc(dispName(p)) : ''}</span><br><small>لن تُقترح مرة أخرى حتى تعيدها بالإضافة اليدوية.</small>`, showCancelButton: true, confirmButtonText: 'نعم، إزالة', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', reverseButtons: true });
    if (!r.isConfirmed) return;
    const s = ndState(); s.off[id] = 1; s.extra = s.extra.filter(x => x !== id); ndSave(s); ndSel.delete(id); ndRender(); ndBadge();
}

// ---------- إعدادات اعتبار المادة ناقصة ----------
function ndSetHtml(hid) {
    const c = typeof spoCfg === 'function' ? spoCfg() : null, opt = (arr, cur, f) => arr.map(x => `<option value="${x}" ${x === cur ? 'selected' : ''}>${f(x)}</option>`).join('');
    return `<details class="nd-set"><summary>⚙ متى تُعدّ المادة ناقصة؟</summary>
        <div class="nd-set-b">
        <div class="fu-l fu-sw"><span>إظهار المواد المجرودة فقط</span><label class="setup-sw"><input type="checkbox" ${ndCountedOnly() ? 'checked' : ''} onchange="ndCountedSet(this.checked)"><i></i></label></div>
        ${hid ? `<div class="bill-set-hint">${ndCountedOnly() ? 'مخفية الآن: ' + fmtNum(hid) + ' مادة غير مجرودة، لأن كمياتها غير موثوقة.' : ''}</div>` : ''}
        <label class="fu-l">الحد العام: المادة ناقصة إذا بقي منها (علب) أو أقل
        <input class="fu-in" type="number" inputmode="numeric" min="0" value="${fuIntSafe(lowStockThreshold)}" onchange="ndLowSet(this.value)"></label>
        <div class="nd-hint">لمادة بعينها حدّ خاص بها: افتح المادة وعدّل حقل «تنبيه عند (علب)».</div>
        ${c ? `<div class="nd-hint">وتُعدّ ناقصة أيضاً إذا كان المتوفر الصالح (مع الكمية قيد الطلب) أقل من حد إعادة الطلب:<br>حد الطلب = معدل البيع اليومي × (مدة التوريد + أيام الأمان + مدة المراجعة)</div>
        <div class="fu-two"><label class="fu-l">مدة التوريد<select class="fu-in" onchange="ndSpoSet('lead',+this.value)">${opt([1, 2, 3, 5, 7, 10, 14], c.lead, x => x + ' يوماً')}</select></label>
        <label class="fu-l">أيام الأمان<select class="fu-in" onchange="ndSpoSet('safe',+this.value)">${opt([0, 2, 3, 5, 7], c.safe, x => x + ' يوماً')}</select></label></div>
        <div class="fu-two"><label class="fu-l">مدة المراجعة<select class="fu-in" onchange="ndSpoSet('review',+this.value)">${opt([3, 7], c.review, x => x + ' أيام')}</select></label>
        <label class="fu-l">مدة التغطية للطلب<select class="fu-in" onchange="ndSpoSet('cover',+this.value)">${opt([7, 14, 21, 30], c.cover, x => x + ' يوماً')}</select></label></div>
        <div class="fu-two"><label class="fu-l">قياس المبيعات<select class="fu-in" onchange="ndSpoSet('weeks',+this.value)">${opt([2, 4, 8, 12], c.weeks, x => 'آخر ' + x + ' أسبوعاً')}</select></label>
        <label class="fu-l">الراكدة بعد<select class="fu-in" onchange="ndSpoSet('dead',+this.value)">${opt([60, 90, 120, 180], c.dead, x => x + ' يوماً')}</select></label></div>
        <div class="fu-l fu-sw"><span>إخفاء المواد الراكدة من النواقص</span><label class="setup-sw"><input type="checkbox" ${c.deadOn ? 'checked' : ''} onchange="ndSpoSet('deadOn',this.checked)"><i></i></label></div>
        <div class="nd-hint">المادة الراكدة: لا مبيعات لها خلال المدة المحددة ولا طلبات زبائن. تظهر في تبويب «راكدة».</div>` : ''}
        </div></details>`;
}
const fuIntSafe = v => parseInt(v) || 0;
function ndCountedSet(on) { try { localStorage.setItem(ND_CNT, on ? '1' : '0'); } catch (e) { /* تجاهل */ } ndSel = new Set(); ndRender(); ndBadge(); }
function ndLowSet(v) {
    const n = parseInt(v); if (isNaN(n) || n < 0) { Swal.fire({ icon: 'warning', title: 'أدخل رقماً صحيحاً (0 أو أكثر)', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); ndRender(); return; }
    const el = document.getElementById('lowThresholdInput'); if (el) el.value = n;
    lowStockThreshold = n; try { localStorage.setItem('diwanLowThreshold', String(n)); } catch (e) { /* تجاهل */ }
    try { pushToCloud(true); } catch (e) { /* تجاهل */ }
    Swal.fire({ icon: 'success', title: 'تم حفظ الحد العام', toast: true, position: 'bottom', showConfirmButton: false, timer: 1500 });
    ndRender(); ndBadge();
}
async function ndSpoSet(k, v) {
    const c = spoCfg(); c[k] = v; spoSave(c);
    const h = Prog.start('تحديث النواقص', { text: 'جارٍ احتساب المبيعات...' });
    try { await spoEnsure(c); h.ok('تم التحديث'); } catch (e) { h.fail('تعذر التحديث', e.message || String(e)); }
    if (ndOpenFlag && ndScr === 'list') ndRender(); ndBadge();
}
async function ndUnmine(id) {
    const p = products.find(x => x.id === id), cu = ndState().custom.find(x => x.id === id);
    const r = await Swal.fire({ icon: 'warning', title: 'إزالة من قائمتك؟', html: `<span dir="auto">${cu ? ndEsc(cu.name) : (p ? ndEsc(dispName(p)) : '')}</span>`, showCancelButton: true, confirmButtonText: 'نعم، إزالة', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', reverseButtons: true });
    if (!r.isConfirmed) return;
    const s = ndState(); s.extra = s.extra.filter(x => x !== id); s.custom = s.custom.filter(x => x.id !== id); delete s.qty[id]; ndSave(s); ndSel.delete(id); ndRender(); ndBadge();
}

// ---------- إضافة مادة يدوياً ----------
function ndAddOpen() { ndScr = 'add'; ndAddRes = []; ndAddRender(); }
function ndAddRender() {
    document.getElementById('ndBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="ndBack()" aria-label="رجوع">→</button><b>إضافة مادة للقائمة</b><span></span></div><div class="cn-body">
        <input id="ndAddQ" class="fu-in" type="search" autocomplete="off" placeholder="ابحث بالاسم أو الباركود" oninput="ndAddSearch()"><div id="ndAddRes" style="margin-top:10px"></div></div>`;
    setTimeout(() => { const i = document.getElementById('ndAddQ'); if (i) i.focus(); }, 80);
}
function ndAddSearch() {
    const q = normSearch(document.getElementById('ndAddQ').value), box = document.getElementById('ndAddRes'); if (!q) { box.innerHTML = ''; return; }
    const toks = q.split(' '), st = ndState();
    ndAddRes = products.filter(p => !p.arch).map(p => [p, searchScore(p, q, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 15).map(x => x[0]);
    box.innerHTML = ndAddRes.map(p => `<button type="button" class="cn-res" onclick="ndAddPick(${p.id})"><span dir="ltr">${dispNameHtml(p)}</span><em>${ndEsc(stockLabel(p))}</em></button>`).join('') || `<div class="bill-noresult">المادة غير موجودة في المخزن<button type="button" class="pu-newprod" onclick="ndAddCustom(decodeURIComponent('${encodeURIComponent(document.getElementById('ndAddQ').value.trim())}'))">➕ إضافة «${ndEsc(document.getElementById('ndAddQ').value.trim())}» إلى القائمة</button></div>`;
}
function ndAddPick(id) {
    const s = ndState(); delete s.off[id]; delete s.ordered[id]; if (!s.extra.includes(id)) s.extra.push(id); ndSave(s); ndSel.add(id);
    Swal.fire({ icon: 'success', title: 'أُضيفت إلى القائمة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1400 });
    ndScr = 'list'; ndTab = 'mine'; ndSupF = ''; ndQ = ''; ndRender();
}

// إضافة مادة غير موجودة في المخزن: اسم وكمية فقط، وتبقى في «قائمتي» حتى تُصدر في طلب
async function ndAddCustom(name) {
    name = String(name || '').trim().replace(/\s+/g, ' '); if (!name) return;
    const s = ndState(), key = normSearch(name); let c = s.custom.find(x => normSearch(x.name) === key);
    if (!c) { s.cseq = (s.cseq || 0) + 1; c = { id: -s.cseq, name }; s.custom.push(c); }
    delete s.off[c.id]; if (!s.qty[c.id]) s.qty[c.id] = 1; ndSave(s); ndSel.add(c.id);
    Swal.fire({ icon: 'success', title: 'أُضيفت إلى القائمة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1400 });
    ndScr = 'list'; ndTab = 'mine'; ndSupF = ''; ndQ = ''; ndRender(); ndBadge();
}

// ---------- إصدار الطلب ----------
async function ndIssue() {
    const ids = new Set(ndSel), items = ndList().filter(x => ids.has(x.p.id)); if (!items.length) return;
    const sups = typeof puSupplierNames === 'function' ? puSupplierNames(true) : [];
    const groups = new Map(); items.forEach(x => { const s = ndSupOf(x.p) || ''; if (!groups.has(s)) groups.set(s, []); groups.get(s).push(x); });
    const multi = groups.size > 1, noneG = groups.get('');
    const gl = multi ? [...groups.entries()].map(([s, a]) => `<div class="nd-gl"><b>${ndEsc(s || 'بلا مذخر معروف')}</b><span>${fmtNum(a.length)} مادة</span></div>`).join('') : '';
    const guess = !multi ? ([...groups.keys()][0] || (ndSupF && ndSupF !== '__none' ? ndSupF : '')) : '';
    const r = await Swal.fire({
        title: multi ? 'إصدار ' + fmtNum(groups.size) + ' طلبات حسب المذخر' : 'إصدار طلب شراء', confirmButtonText: multi ? 'إصدار الطلبات' : 'إصدار الطلب', showCancelButton: true, cancelButtonText: 'إلغاء', reverseButtons: true,
        html: `<div dir="rtl" class="nd-dlg"><div class="nd-hint">عدد المواد: <b>${fmtNum(items.length)}</b></div>${multi ? `<div class="nd-gls">${gl}</div>` : ''}
            ${!multi || noneG ? `<label class="fu-l">${multi ? 'مذخر المواد غير المعروف مذخرها' : 'المذخر'}<input id="ndSupIn" class="fu-in" list="ndSupDl" value="${ndEsc(multi ? '' : guess)}" placeholder="اسم المذخر"></label><datalist id="ndSupDl">${sups.map(s => `<option value="${ndEsc(s)}">`).join('')}</datalist>` : ''}
            <label class="fu-l">ملاحظة (اختياري)<input id="ndNoteIn" class="fu-in" placeholder="مثال: التوصيل صباحاً"></label></div>`,
        preConfirm: () => ({ supplier: (document.getElementById('ndSupIn') || { value: '' }).value.trim(), note: document.getElementById('ndNoteIn').value.trim() })
    });
    if (!r.isConfirmed) return;
    const made = [];
    groups.forEach((arr, s) => {
        const no = (parseInt(lsGet(ND_NO)) || 0) + 1; lsSet(ND_NO, String(no));
        const o = { id: 'nd' + Date.now().toString(36) + made.length, no: 'ط-' + String(no).padStart(4, '0'), date: todayLocalISO(), at: new Date().toISOString(), supplier: s || r.value.supplier, note: r.value.note, status: 'sent', items: arr.map(x => ({ pid: x.p.id, name: x.p.custom ? x.p.name : dispName(x.p), brand: x.p.brand || '', qty: x.qty })) };
        made.push(o);
    });
    const all = ndOrders(); made.slice().reverse().forEach(o => all.unshift(o)); ndOrdersSave(all);
    const s = ndState(); items.forEach(x => { s.extra = s.extra.filter(e => e !== x.p.id); s.custom = s.custom.filter(e => e.id !== x.p.id); delete s.qty[x.p.id]; ndSel.delete(x.p.id); }); ndSave(s);
    if (made.length === 1) { ndView = made[0].id; ndScr = 'order'; } else { ndTab = 'orders'; ndScr = 'list'; }
    ndRender(); ndBadge();
}

// ---------- عرض الطلب ----------
function ndSupPhone(name) {
    try { const k = typeof puKey === 'function' ? puKey(name) : String(name).trim(); const s = (puSuppliers || []).find(x => (typeof puKey === 'function' ? puKey(x.name) : x.name) === k); let d = String((s && s.phone) || '').replace(/\D/g, ''); if (!d) return ''; if (d.startsWith('00')) d = d.slice(2); else if (d.startsWith('0')) d = '964' + d.slice(1); return d; } catch (e) { return ''; }
}
function ndText(o) {
    const m = typeof getInvMeta === 'function' ? getInvMeta() : {};
    return `طلب شراء — صيدلية الديوان\nرقم الطلب: ${o.no}\nالتاريخ: ${fmtDateDMY(o.date)}${o.supplier ? '\nإلى: ' + o.supplier : ''}\n\n` + o.items.map((x, i) => `${i + 1}) ${x.name} × ${x.qty}`).join('\n') + (o.note ? '\n\nملاحظة: ' + o.note : '') + (m.phone ? '\n\nهاتف الصيدلية: ' + m.phone : '');
}
function ndOrderRender() {
    const o = ndOrders().find(x => x.id === ndView); if (!o) { ndScr = 'list'; return ndListRender(); }
    const done = o.status === 'received';
    document.getElementById('ndBox').innerHTML = `<div class="cn-head"><button type="button" class="cn-back" onclick="ndBack()" aria-label="رجوع">→</button><b>${ndEsc(o.no)}</b><span>${ndStatTxt(o)}</span></div>
        <div class="cn-body"><div class="nd-ohead"><div><span>المذخر</span><b>${ndEsc(o.supplier || '—')}</b></div><div><span>التاريخ</span><b>${ndEsc(fmtDateDMY(o.date))}</b></div><div><span>المواد</span><b>${fmtNum(o.items.length)}</b></div></div>
        ${o.note ? `<div class="bill-set-hint">ملاحظة: ${ndEsc(o.note)}</div>` : ''}
        <div class="nd-items">${o.items.map((x, i) => `<div class="nd-it"><em>${i + 1}</em><b dir="ltr">${ndEsc(x.name)}</b><span>${(parseInt(x.rcv) || 0) > 0 ? fmtNum(Math.min(x.rcv, x.qty)) + ' / ' : ''}× ${fmtNum(x.qty)}</span></div>`).join('')}</div>
        <div class="fu-acts"><button type="button" class="fu-ab ok" onclick="ndSendWa('${o.id}')">إرسال واتساب</button><button type="button" class="fu-ab" onclick="ndPrint('${o.id}')">طباعة</button>
        <button type="button" class="fu-ab" onclick="ndCopy('${o.id}')">نسخ النص</button>${done ? `<button type="button" class="fu-ab" onclick="ndReopen('${o.id}')">إعادة فتح</button>` : `<button type="button" class="fu-ab ok" onclick="ndReceive('${o.id}')">تم الاستلام</button>`}
        <button type="button" class="fu-ab bad" style="grid-column:1/3" onclick="ndDelOrder('${o.id}')">حذف الطلب</button></div></div>`;
}
const ndLate = o => o.status !== 'received' && ndAgo(o.date) > (spoCfg().lead || 2) + 2;   // تأخر عن مدة التوريد المعتادة
const ndStatTxt = o => o.status === 'received' ? 'مستلم' : (o.status === 'partial' ? 'استُلم جزئياً' : (ndLate(o) ? 'متأخر' : 'بانتظار الاستلام'));
function ndOrdersHtml(orders) {
    return orders.map(o => `<div class="cu-row fu-row" onclick="ndView='${o.id}';ndScr='order';ndRender()"><div class="cu-av fu-av ${o.status === 'received' ? 'ok' : 'wb'}">🛒</div>
        <div><b>${ndEsc(o.no)} • ${ndEsc(o.supplier || 'بلا مذخر')}</b><small>${ndEsc(fmtDateDMY(o.date))} • ${fmtNum(o.items.length)} مادة</small></div><div class="fu-st ${o.status === 'received' ? 'ok' : (ndLate(o) ? 'late' : 'wb')}">${ndStatTxt(o)}</div></div>`).join('') || '<div class="cu-none">لم تُصدر أي طلبات بعد.</div>';
}
function ndSendWa(id) {
    const o = ndOrders().find(x => x.id === id); if (!o) return; const ph = ndSupPhone(o.supplier);
    window.open('https://wa.me/' + ph + '?text=' + encodeURIComponent(ndText(o)), '_blank');
}
async function ndCopy(id) {
    const o = ndOrders().find(x => x.id === id); if (!o) return;
    try { await navigator.clipboard.writeText(ndText(o)); Swal.fire({ icon: 'success', title: 'تم النسخ', toast: true, position: 'bottom', showConfirmButton: false, timer: 1400 }); }
    catch (e) { Swal.fire({ title: 'انسخ النص', html: `<textarea class="fu-in fu-ta" rows="8" readonly>${ndEsc(ndText(o))}</textarea>`, confirmButtonText: 'إغلاق', confirmButtonColor: '#0f1c38' }); }
}
function ndPrint(id) {
    const o = ndOrders().find(x => x.id === id); if (!o) return; const m = typeof getInvMeta === 'function' ? getInvMeta() : {};
    document.getElementById('needPrint').innerHTML = `<div class="np-sheet"><h1>طلب شراء</h1><div class="np-meta"><div>صيدلية الديوان${m.addr ? ' — ' + ndEsc(m.addr) : ''}${m.phone ? '<br>هاتف: <bdi dir="ltr">' + ndEsc(m.phone) + '</bdi>' : ''}</div>
        <div>رقم الطلب: <b>${ndEsc(o.no)}</b><br>التاريخ: ${ndEsc(fmtDateDMY(o.date))}${o.supplier ? '<br>إلى: <b>' + ndEsc(o.supplier) + '</b>' : ''}</div></div>
        <table><thead><tr><th>#</th><th>المادة</th><th>الشركة</th><th>الكمية</th></tr></thead><tbody>${o.items.map((x, i) => `<tr><td>${i + 1}</td><td dir="ltr" style="text-align:left">${ndEsc(x.name)}</td><td dir="ltr">${ndEsc(x.brand)}</td><td>${fmtNum(x.qty)}</td></tr>`).join('')}</tbody></table>
        ${o.note ? `<p>ملاحظة: ${ndEsc(o.note)}</p>` : ''}</div>`;
    document.body.classList.add('printing-need');
    const PEV = (window.NAT && NAT.is) ? 'diwan-afterprint' : 'afterprint';
    const done = () => { document.body.classList.remove('printing-need'); window.removeEventListener(PEV, done); };
    window.addEventListener(PEV, done);
    setTimeout(() => { window.print(); if (!(window.NAT && NAT.is)) setTimeout(done, 1500); }, 60);
}
function ndFree(o) { /* الكمية قيد الطلب تُحسب من الطلبات نفسها، فلا حالة منفصلة لتحريرها */ }
async function ndReceive(id) {
    const all = ndOrders(), o = all.find(x => x.id === id); if (!o) return;
    const r = await Swal.fire({ icon: 'question', title: 'تأكيد الاستلام؟', text: 'تُعتبر كل مواد الطلب مستلمة، وتعود للقائمة إن بقيت ناقصة.', showCancelButton: true, confirmButtonText: 'تم الاستلام', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f766e', reverseButtons: true });
    if (!r.isConfirmed) return; o.status = 'received'; o.items.forEach(x => { x.rcv = x.qty; }); ndOrdersSave(all); ndRender(); ndBadge();
}
function ndReopen(id) { const all = ndOrders(), o = all.find(x => x.id === id); if (!o) return; o.status = 'sent'; o.items.forEach(x => { x.rcv = 0; }); ndOrdersSave(all); ndRender(); ndBadge(); }
async function ndDelOrder(id) {
    const all = ndOrders(), o = all.find(x => x.id === id); if (!o) return;
    const r = await Swal.fire({ icon: 'warning', title: 'حذف هذا الطلب؟', html: `${ndEsc(o.no)} — ${ndEsc(o.supplier || '')}<br><small>تعود مواده للقائمة إن بقيت ناقصة. لا يمكن التراجع.</small>`, showCancelButton: true, confirmButtonText: 'نعم، احذف', cancelButtonText: 'إلغاء', confirmButtonColor: '#b91c1c', reverseButtons: true });
    if (!r.isConfirmed) return; ndFree(o); ndOrdersSave(all.filter(x => x.id !== id)); ndScr = 'list'; ndView = null; ndTab = 'orders'; ndRender(); ndBadge();
}
// عند حفظ وارد جديد: تُوزَّع الكميات الواصلة على أقدم الطلبات المفتوحة للمادة (استلام جزئي)، ويُغلق الطلب إذا اكتملت كل مواده
function ndAfterPurchase(rec) {
    try {
        const got = new Map(); (rec.items || []).forEach(l => { if (!l.pid || l.applied === false) return; const q = (parseInt(l.qty) || 0) + (parseInt(l.bonus) || 0); if (q > 0) got.set(l.pid, (got.get(l.pid) || 0) + q); });
        if (!got.size) return;
        const all = ndOrders(); let ch = false;
        all.slice().sort((a, b) => String(a.date).localeCompare(String(b.date))).forEach(o => {
            if (o.status === 'received') return;
            (o.items || []).forEach(x => { const g = got.get(x.pid) || 0; if (g <= 0) return; const need = Math.max(0, (parseInt(x.qty) || 0) - (parseInt(x.rcv) || 0)), take = Math.min(need, g); if (take > 0) { x.rcv = (parseInt(x.rcv) || 0) + take; got.set(x.pid, g - take); ch = true; } });
            const full = (o.items || []).every(x => (parseInt(x.rcv) || 0) >= (parseInt(x.qty) || 0)), any = (o.items || []).some(x => (parseInt(x.rcv) || 0) > 0);
            const st = full ? 'received' : (any ? 'partial' : o.status); if (st !== o.status) { o.status = st; ch = true; }
        });
        if (ch) ndOrdersSave(all);
    } catch (e) { /* تجاهل */ }
}
setTimeout(() => { try { ndBadge(); } catch (e) { /* تجاهل */ } }, 3000);
setInterval(() => { try { ndBadge(); } catch (e) { /* تجاهل */ } }, 60000);

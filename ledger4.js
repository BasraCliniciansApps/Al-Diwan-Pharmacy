// =====================================================================
// الملخص المالي (شهري + سنوي، ربح بطريقتين ونمو) + شاشة «السجلات» التي تجمع كل التبويبات
// =====================================================================
const LG_REGS = ['month', 'ret', 'unrec', 'pay', 'bonus', 'blink', 'unify', 'xfer', 'exp', 'sum'];
const LG_HUB = [
    ['month', '📑', 'سجل الطلبيات', 'الكشف الشهري والسنوي للحسابات'],
    ['ret', '↩️', 'المردود للمذاخر', 'متابعة فواتير المردود'],
    ['unrec', '📌', 'المردود غير المقطوع', 'ما لم يُقتطع من الكشوف'],
    ['pay', '💳', 'التسديد والحسابات', 'المقبوض والمسدَّد والخصم والأرصدة'],
    ['bonus', '🎁', 'البونص', 'المواد المجانية وربحها'],
    ['blink', '🔗', 'سجل ربط البونص', 'ربط البونص المستلم بقوائمه'],
    ['unify', '🧩', 'سجل توحيد الوارد', 'توحيد أسماء مواد الوارد وربطها بالمخزن'],
    ['xfer', '🔁', 'المناقلة بين الصيدليات', 'كشف لكل صيدلية'],
    ['exp', '🗑️', 'المنتهي والتالف', 'خسارة ما لم يُبَع'],
    ['sum', '📊', 'الملخص المالي', 'الربح والنمو والحساب الختامي']
];
const LG_GROUPS = [['الطلبيات والمردود', ['month', 'ret', 'unrec']], ['الحسابات والمناقلة', ['pay', 'xfer']], ['البونص والتوحيد', ['bonus', 'blink', 'unify']], ['الخسائر والتقارير', ['exp', 'sum']]];
// ---------- خيارات السجلات: مطوية افتراضياً، وكل اختيار يُحفظ على الجهاز ولا يتغير إلا بيدك ----------
const LG_OPT_LS = 'diwanLgOpts';
let lgOptDone = {};
function lgOptStore() { try { return JSON.parse(lsGet(LG_OPT_LS) || '{}') || {}; } catch (e) { return {}; } }
function lgOptSavable(el) { return el && el.id && /^(INPUT|SELECT)$/.test(el.tagName) && !/^(search|text)$/.test(el.type) && el.closest('.lg-opts'); }
function lgOptSave(el) {
    if (!lgOptSavable(el)) return;
    const o = lgOptStore(); o[el.id] = el.type === 'checkbox' ? el.checked : el.value; lsSet(LG_OPT_LS, JSON.stringify(o));
}
function lgOptSummary(d) {
    const parts = [];
    d.querySelectorAll('select, input').forEach(el => {
        if (/^(search|text)$/.test(el.type)) { if (el.value) parts.push('«' + el.value + '»'); return; }
        const lab = el.closest('label'); if (lab && lab.style.display === 'none') return;
        if (el.type === 'checkbox') { if (el.checked !== el.defaultChecked) parts.push((lab && lab.textContent.trim() || '') + (el.checked ? '' : ' (متوقف)')); return; }
        if (el.tagName === 'SELECT') { const t = el.selectedOptions[0] ? el.selectedOptions[0].text : ''; if (t && (el.selectedIndex > 0 || el.value !== '')) parts.push(t); return; }
        if (el.value) parts.push(el.value);
    });
    return parts.join(' • ');
}
function lgOptRefresh(d) { const e = d.querySelector('summary em'); if (e) e.textContent = lgOptSummary(d); }
function lgOptWrap(paneId) {
    const p = $b('puPane-' + paneId); if (!p || p.querySelector('.lg-opts')) return;
    const f = p.querySelector('.lg-filters'), st = paneId === 'sum' ? $b('lgsSet') : null; if (!f && !st) return;
    const d = document.createElement('details'); d.className = 'lg-opts no-print';
    d.innerHTML = '<summary><b>الخيارات والتصفية</b><em></em></summary>';
    (f || st).before(d); if (f) d.appendChild(f); if (st) d.appendChild(st);
    d.addEventListener('toggle', () => lgOptRefresh(d));
    ['change', 'input'].forEach(ev => d.addEventListener(ev, e => { lgOptSave(e.target); lgOptRefresh(d); }));
}
function lgOptRestore(paneId) {   // مرة واحدة لكل سجل في الجلسة بعد أول رسم: يعيد القيم المحفوظة ثم يعيد الرسم عبر أحداث التغيير
    if (lgOptDone[paneId]) return; lgOptDone[paneId] = 1;
    const p = $b('puPane-' + paneId), o = lgOptStore(); if (!p) return;
    p.querySelectorAll('.lg-opts select, .lg-opts input').forEach(el => {
        if (!lgOptSavable(el) || !(el.id in o)) return;
        if (el.type === 'checkbox') { if (el.checked !== !!o[el.id]) { el.checked = !!o[el.id]; el.dispatchEvent(new Event('change', { bubbles: true })); } return; }
        if (el.value !== o[el.id]) { el.value = o[el.id]; if (el.value !== o[el.id]) return; el.dispatchEvent(new Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true })); }
    });
    const d = p.querySelector('.lg-opts'); if (d) lgOptRefresh(d);
}
function lgHubInit() {   // شريط رجوع داخل كل سجل
    LG_REGS.forEach(id => {
        lgOptWrap(id);
        const p = $b('puPane-' + id), h = LG_HUB.find(x => x[0] === id);
        if (p && h && !p.querySelector('.lg-head')) {
            const d = document.createElement('div'); d.className = 'lg-head no-print';
            d.innerHTML = '<button type="button" class="lg-back" onclick="puTab(\'hub\')">‹ كل السجلات</button><div class="lg-ttl"><div><b>' + h[2] + '</b><small>' + h[3] + '</small></div></div>';
            p.insertBefore(d, p.firstChild);
        }
    });
}
function lgRenderHub() {
    const pend = lgRets().filter(e => lgStatus(e) === 'pending').length, late = lgRets().filter(e => lgStatus(e) === 'pending' && lgDaysSince(e.date) > lgDays()).length;
    const unrec = lgRets().filter(e => e.mode === 'unrec').reduce((s, e) => s + puNum(e.amount), 0);
    const cnt = f => { try { return f(); } catch (e) { return 0; } };
    const blUnl = cnt(() => blAll().filter(e => !(e.linkRid || e.rep)).length), unPend = cnt(() => unRows().filter(g => g.state !== 'ok').length);
    const tg = (n, cls) => n ? `<em class="tg ${cls || 'warn'}">${fmtNum(n)}</em>` : '';
    const badge = { ret: pend ? `<em class="tg ${late ? 'bad' : 'warn'}">${pend}${late ? ' • ' + late + ' متأخر' : ''}</em>` : '', unrec: unrec ? `<em class="tg warn">${fmtNum(unrec)}</em>` : '', blink: tg(blUnl), unify: tg(unPend) };
    const card = ([id, ic, t, s]) => `<button type="button" class="lg-hub-card" onclick="puTab('${id}')"><span class="lg-hub-ic">${ic}</span><span class="lg-hub-tx"><b>${t}</b><small>${s}</small></span>${badge[id] || ''}<svg class="lg-hub-ch" viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 5l-7 7 7 7"/></svg></button>`;
    $b('lgHub').innerHTML = LG_GROUPS.map(([gt, ids]) => `<div class="lg-hub-grp"><h4 class="lg-hub-gt">${gt}</h4><div class="lg-hub-list">${ids.map(i => card(LG_HUB.find(x => x[0] === i))).join('')}</div></div>`).join('');
}
function lgTabBadge() {
    const n = lgRets().filter(e => lgStatus(e) === 'pending').length, b = $b('puTabHub');
    if (b) b.textContent = 'السجلات' + (n ? ' (' + n + ')' : '');
    if ($b('lgHub') && puTabName === 'hub') lgRenderHub();
}

// ---------- الإعدادات (تُحفظ في pharmacy_ledger كوثيقة finset) ----------
function lgFin() { const e = lgAll.find(x => x.id === 'finset' && !x.del); return e || { id: 'finset', kind: 'finset', margin: 30, byYear: {} }; }
async function lgFinSaveField(year, k, v) {
    const f = JSON.parse(JSON.stringify(lgFin())); f.byYear = f.byYear || {};
    f.byYear[year] = f.byYear[year] || {}; f.byYear[year][k] = v;   // الهامش أيضاً لكل سنة وحدها
    await lgSave(f); lgRenderSum(true);
}
async function lgFinCommitClose(year) {   // يثبّت قيمة المخزن الحالية (بسعر البيع) كجرد أخير للسنة، فتصير رصيداً سابقاً للسنة التالية
    const v = Math.round(lgStockSaleValue());
    if (!(v > 0)) { Swal.fire({ icon: 'info', title: 'لا توجد قيمة للحفظ', text: 'قيمة المخزن الحالية صفر.' }); return; }
    if (!await askSure('اعتماد الجرد الأخير لسنة ' + year, 'سيُحفظ المبلغ ' + fmtNum(v) + ' د.ع كجرد أخير لهذه السنة، ولن يتغير مع حركة المخزن. يمكنك تعديله لاحقاً.', 'اعتماد')) return;
    const h = Prog.start('حفظ الجرد الأخير', { text: 'جارٍ الحفظ...' });
    try { await lgFinSaveField(year, 'closing', v); lgRenderSum(false); h.ok('تم الحفظ'); } catch (e) { h.fail('تعذر حفظ الجرد الأخير', e.message || ''); }
}
function lgStockSaleValue() {   // قيمة المخزن بسعر البيع: العلب + الأجزاء السائبة (سعر الجزء، وإلا سعر العلبة ÷ عدد الأجزاء)
    return products.reduce((s, p) => {
        const pr = parseFloat(p.price) || 0, sc = (typeof subCountOf === 'function' ? subCountOf(p) : 0) || 0, lp = sc > 1 ? (parseFloat(p.subPrice) || pr / sc) : 0;
        return s + Math.max(parseInt(p.qty) || 0, 0) * pr + (sc > 1 ? Math.max(parseInt(p.loose) || 0, 0) * lp : 0);
    }, 0);
}
function lgStockCostValue() {   // قيمة المخزن بالكلفة: العلب + الأجزاء السائبة (كلفة العلبة ÷ عدد الأجزاء)
    return products.reduce((s, p) => {
        const c = parseFloat(p.costPrice) || 0, sc = (typeof subCountOf === 'function' ? subCountOf(p) : 0) || 0;
        return s + Math.max(parseInt(p.qty) || 0, 0) * c + (sc > 1 ? Math.max(parseInt(p.loose) || 0, 0) * c / sc : 0);
    }, 0);
}
function lgMarginOf(f, year) {   // هامش الربح (%) للسنة: هامشها المحفوظ، وإلا أقرب سنة سابقة لها هامش، وإلا الهامش القديم العام، وإلا 30. يعيد القيمة ومصدرها
    const by = (f && f.byYear) || {};
    for (let yr = year; yr >= year - 30; yr--) { const v = by[yr] && by[yr].margin; if (v !== undefined && v !== '' && Number(v) >= 0) return { v: Number(v), from: yr }; }
    return { v: f && f.margin >= 0 ? Number(f.margin) : 30, from: 0 };
}
function lgFillYears() {   // قائمة السنوات: من السنة القادمة نزولاً إلى أقدم سنة فيها بيانات (وبما لا يقل عن ثلاث سنوات سابقة)
    const el = $b('lgsYear'); if (!el || el.tagName !== 'SELECT') return;
    const nowY = new Date().getFullYear(); let min = nowY - 3; const seen = d => { const y = parseInt(String(d || '').slice(0, 4)); if (y >= 2000 && y <= nowY + 1 && y < min) min = y; };
    try { Object.keys((lgFin().byYear) || {}).forEach(seen); (typeof lgAll !== 'undefined' ? lgAll : []).forEach(e => seen(e.date)); (typeof puAll !== 'undefined' ? puAll : []).forEach(r => seen(r.date)); } catch (e) { /* تجاهل */ }
    const cur = el.value || String(nowY); let h = '';
    for (let y = nowY + 1; y >= min; y--) h += `<option value="${y}">${y}</option>`;
    if (el.innerHTML !== h) el.innerHTML = h;
    el.value = [...el.options].some(o => o.value === cur) ? cur : String(nowY);
}
function lgInitSum() { lgFillYears(); lgRenderSum(); }

function lgSalesByMonth(year) {   // الطريقة الفعلية: فواتير البيع الصادرة (سعر الشراء المحفوظ وقت الإصدار)
    const by = new Map(); let miss = 0, cnt = 0;
    (typeof billAll !== 'undefined' ? billAll : []).filter(b => b.issued && !b.cancelled && String(b.date).slice(0, 4) === String(year)).forEach(b => {
        cnt++;
        const sub = (b.items || []).reduce((s, it) => s + (parseFloat(it.qty) || 0) * (parseFloat(it.price) || 0), 0), t = invTotalOf(b), m = String(b.date).slice(0, 7);
        const e = by.get(m) || { rev: 0, cost: 0, costRev: 0 };
        e.rev += t;
        (b.items || []).forEach(it => { if (it.cost > 0) { const q = parseFloat(it.qty) || 0; e.cost += it.cost * q; e.costRev += q * (parseFloat(it.price) || 0) * (sub > 0 ? t / sub : 1); } else miss++; });
        by.set(m, e);
    });
    return { by, miss, cnt };
}
function lgSumData(year) {
    const from = year + '-01', to = year + '-12', d = lgStmtData(from, to, '', false), months = [];
    const sales = lgSalesByMonth(year);
    for (let k = 1; k <= 12; k++) {
        const m = year + '-' + lgPad(k), inM = e => lgMonthOfDate(e.date) === m;
        const rows = d.rows.filter(x => x.m === m), sm = sales.by.get(m);
        months.push({
            m, ord: d.sumOf(rows).net, recv: lgRecvs().filter(inM).reduce((s, e) => s + puNum(e.amount), 0),
            unrec: lgRets().filter(e => e.mode === 'unrec' && inM(e)).reduce((s, e) => s + puNum(e.amount), 0),
            xfer: lgXfers().filter(inM).reduce((s, e) => s + (e.dir === 'out' ? 1 : -1) * puNum(e.amount), 0),
            exp: lgExps().filter(inM).reduce((s, e) => s + puNum(e.amount), 0),
            bonus: ((bpool) => puAll.filter(r => !r.cancelled && puMonthOf(r) === m).reduce((s, r) => s + (r.items || []).reduce((a, l) => a + lgBonusSaleNet(r, l, bpool), 0), 0))({}) + lgAll.filter(e => (e.kind === 'bimp' || e.kind === 'breq') && !e.del && String(e.date || '').slice(0, 7) === m).reduce((s, e) => s + puNum(e.sale), 0),
            disc: lgPays().filter(inM).reduce((s, e) => s + puNum(e.disc), 0), paid: lgPays().filter(inM).reduce((s, e) => s + puNum(e.gross), 0),
            profitB: sm ? sm.costRev - sm.cost : 0
        });
    }
    const T = k => months.reduce((s, x) => s + x[k], 0);
    return { months, T, sales };
}
function lgSumCalc(year, D) {
    const f = lgFin(), y = (f.byYear && f.byYear[year]) || {}, m = lgMarginOf(f, year).v / 100;
    const prev = (f.byYear && f.byYear[year - 1]) || {};
    const opening = y.opening !== undefined && y.opening !== '' ? Number(y.opening) : (prev.closing !== undefined && prev.closing !== '' ? Number(prev.closing) : 0);
    const autoClosing = lgStockSaleValue(), closing = y.closing !== undefined && y.closing !== '' ? Number(y.closing) : autoClosing;
    const P = D.T('ord'), R = D.T('recv'), openCost = opening / (1 + m), closeCost = closing / (1 + m);
    let cogs = openCost + P - closeCost;
    if (y.incUnrec) cogs -= D.T('unrec');
    if (y.incXfer) cogs -= D.T('xfer');
    const disc = D.T('disc'); let profit = R - cogs; if (y.incDisc) profit += disc;
    return { y, m, opening, closing, autoClosing, P, R, openCost, closeCost, cogs, profit, pct: R > 0 ? profit / R : 0, growth: closeCost - openCost, growthPct: openCost > 0 ? (closeCost - openCost) / openCost : 0, disc };
}
const LG_SUMV = [['unrec', 'عمود غير مقطوع'], ['xfer', 'عمود مرسل'], ['exp', 'عمود تالف'], ['bonus', 'عمود بونص'], ['res', 'جدول نتائج السنة والحكم'], ['act', 'جدول الربح الفعلي من الفواتير']];
function lgSumView(k) { try { const o = JSON.parse(lsGet('diwanSumView') || '{}') || {}; return o[k] !== false; } catch (e) { return true; } }
function lgSumViewSet(k, on) { let o = {}; try { o = JSON.parse(lsGet('diwanSumView') || '{}') || {}; } catch (e) { /* تجاهل */ } o[k] = !!on; lsSet('diwanSumView', JSON.stringify(o)); lgRenderSum(true); }
// فواتير السنة كلها يجب أن تكون محمّلة، وإلا يظهر «الربح الفعلي» أقل من حقيقته (الافتراضي آخر 300 فاتورة فقط)
let lgSumLoading = '';
async function lgSumLoad(year) {
    if (!(year >= 2000 && year <= 2100) || typeof invEnsureSince !== 'function') return;
    const fr = year + '-01-01';
    if (window.__exInvFrom && window.__exInvFrom <= fr && Date.now() - (window.__exInvAt || 0) < 30 * 60000) return;
    if (lgSumLoading === fr) return; lgSumLoading = fr;
    const h = Prog.start('تحميل فواتير السنة', { text: 'لحساب الربح الفعلي...' });
    try { await invEnsureSince(fr); window.__exInvFrom = fr; window.__exInvAt = Date.now(); h.ok('تم'); }
    catch (e) { h.fail('تعذر تحميل فواتير السنة', 'الربح الفعلي المعروض قد يكون ناقصاً'); }
    lgSumLoading = '';
    if ($b('lgsBody') && (parseInt($b('lgsYear').value) || 0) === year) lgRenderSum(true);
}
function lgRenderSum(keepInputs) {
    if (!$b('lgsBody')) return;
    const year = parseInt($b('lgsYear').value) || new Date().getFullYear(), D = lgSumData(year), C = lgSumCalc(year, D), f = lgFin(), y = C.y;
    if (String(year).length === 4) lgSumLoad(year);
    const sb = D.sales, profB = D.T('profitB'), revB = [...sb.by.values()].reduce((s, e) => s + e.rev, 0);
    const arrow = n => n > 0 ? '▲' : n < 0 ? '▼' : '■', col = n => n > 0 ? '#047857' : n < 0 ? '#b91c1c' : '#64748b';
    const inp = (id, label, val, ph, onch) => `<label class="pu-mfield"><span>${label}</span><input type="number" id="${id}" inputmode="decimal" value="${val === undefined || val === '' ? '' : val}" placeholder="${ph || ''}" onchange="${onch}"></label>`;
    const chk = (k, label) => `<label class="pu-chk"><input type="checkbox" ${y[k] ? 'checked' : ''} onchange="lgFinSaveField(${year},'${k}',this.checked)"><span>${label}</span></label>`;
    const pv = (f.byYear && f.byYear[year - 1]) || {}, hasMan = v => v !== undefined && v !== '', nowY = new Date().getFullYear(), nowD = new Date(), busy = C.R > 0 || C.P > 0;
    const openSrc = hasMan(y.opening) ? 'الرصيد السابق: مدخل يدوياً.' : hasMan(pv.closing) ? 'الرصيد السابق: مأخوذ من الجرد الأخير المحفوظ لسنة ' + (year - 1) + '.' : '';
    const warns = [];
    if (!hasMan(y.opening) && !hasMan(pv.closing) && busy) warns.push('الرصيد السابق غير محفوظ: يُحسب صفراً، فيظهر الربح أعلى من حقيقته. أدخل الرصيد السابق أو احفظ الجرد الأخير لسنة ' + (year - 1) + '.');
    if (!hasMan(y.closing) && busy) {
        if (year < nowY) warns.push('انتهت هذه السنة والجرد الأخير غير محفوظ: القيمة التلقائية تتغير مع حركة المخزن فتتغير نتيجة السنة. احفظ الجرد الأخير.');
        else if (year === nowY && nowD.getMonth() === 11 && nowD.getDate() >= 25) warns.push('اقتربت نهاية السنة: احفظ الجرد الأخير في آخر يوم منها حتى يبقى رصيداً سابقاً للسنة القادمة.');
    }
    const mg = lgMarginOf(f, year), mgNote = mg.from === year ? '' : (mg.from ? 'هامش الربح مأخوذ من سنة ' + mg.from + '.' : 'هامش الربح هو القيمة الافتراضية أو الهامش المحفوظ سابقاً.') + ' عدّله ليُحفظ لهذه السنة وحدها.';
    const infoHtml = (mgNote ? `<small class="lg-note">${mgNote}</small>` : '') + (openSrc ? `<small class="lg-note">${openSrc}</small>` : '') + warns.map(w => `<small class="lg-note lg-warn">${w}</small>`).join('') + (!hasMan(y.closing) ? `<div class="lg-commit"><button type="button" class="bill-tb-btn" onclick="lgFinCommitClose(${year})">اعتماد الجرد الأخير الحالي</button></div>` : '');
    if (!keepInputs || !$b('lgsSet').innerHTML) $b('lgsSet').innerHTML = `<div class="lg-sethead">إعدادات حساب الربح لسنة ${year}</div><div class="lg-grid">${inp('lgsMargin', 'هامش الربح %', lgMarginOf(f, year).v, '30', `lgFinSaveField(${year},'margin',parseFloat(this.value)||0)`)}${inp('lgsOpen', 'الرصيد السابق (بيع)', y.opening, C.opening ? String(Math.round(C.opening)) : '0', `lgFinSaveField(${year},'opening',this.value===''?'':parseFloat(this.value))`)}${inp('lgsClose', 'الجرد الأخير (بيع)', y.closing, 'تلقائي: ' + fmtNum(Math.round(C.autoClosing)), `lgFinSaveField(${year},'closing',this.value===''?'':parseFloat(this.value))`)}</div>${infoHtml}${chk('incDisc', 'احتساب خصومات التسديد كربح')}${chk('incUnrec', 'طرح المردود غير المقطوع من كلفة المباع')}${chk('incXfer', 'طرح المواد المرسلة للصيدليات الأخرى (الصافي) من كلفة المباع')}<small class="lg-note">اترك «مبلغ الجرد الأخير» فارغاً ليُحسب تلقائياً من المخزن الحالي (الكمية × سعر البيع). الرصيد السابق يؤخذ تلقائياً من جرد السنة السابقة إن كان محفوظاً.</small><div class="lg-sethead">ما يظهر في الجدول والطباعة</div><small class="lg-note">أعمدة الشهر والطلبيات الصافية والمقبوض تظهر دائماً.</small>${LG_SUMV.map(([k, l]) => `<label class="pu-chk"><input type="checkbox" ${lgSumView(k) ? 'checked' : ''} onchange="lgSumViewSet('${k}',this.checked)"><span>${l}</span></label>`).join('')}`;
    const optCols = LG_SUMV.slice(0, 4).filter(([k]) => lgSumView(k)), optHead = { unrec: 'غير مقطوع', xfer: 'مرسل', exp: 'تالف', bonus: 'بونص' };
    const rowsM = D.months.map(x => `<tr><td>${lgMonthLabel(x.m)}</td><td>${fmtNum(x.ord)}</td><td>${fmtNum(x.recv)}</td>${optCols.map(([k]) => `<td>${x[k] ? fmtNum(x[k]) : ''}</td>`).join('')}</tr>`).join('');
    const verdict = C.R <= 0 && !C.P ? '' : `<div class="lg-verdict" style="border-color:${col(C.profit)};color:${col(C.profit)}">${C.profit > 0 ? '✅ الصيدلية رابحة' : C.profit < 0 ? '⚠️ الصيدلية خاسرة' : 'متعادلة'} — ${arrow(C.profit)} ${fmtNum(Math.abs(Math.round(C.profit)))} د.ع (${(C.pct * 100).toFixed(1)}% من المقبوض)</div>`;
    $b('lgsBody').innerHTML = lgLetterhead('الملخص المالي السنوي', String(year)) +
        `<div class="pu-tw"><table class="bill-table pu-mtable"><thead><tr><th>الشهر</th><th>الطلبيات الصافية</th><th>المقبوض</th>${optCols.map(([k]) => `<th>${optHead[k]}</th>`).join('')}</tr></thead><tbody>${rowsM}</tbody><tfoot><tr><td>المجموع</td><td>${fmtNum(D.T('ord'))}</td><td>${fmtNum(D.T('recv'))}</td>${optCols.map(([k]) => `<td>${fmtNum(D.T(k))}</td>`).join('')}</tr></tfoot></table></div>${optCols.length ? `<small class="lg-note">المقبوض = وصولات الحسابات • غير مقطوع = مردود لم يُخصم من كشف • مرسل = صافي المواد المرسلة لصيدليات أخرى • تالف = منتهي وتالف بسعر الشراء • بونص = بسعر البيع.</small>` : ''}` +
        (lgSumView('res') ? `<div class="pu-tw"><table class="bill-table pu-mtable"><thead><tr><th colspan="2">نتائج السنة — طريقة الجرد (معادلة الإكسل)</th></tr></thead><tbody>
            <tr><td>الرصيد السابق (بسعر البيع) ÷ (1 + ${(C.m * 100).toFixed(0)}%) = بالكلفة</td><td>${fmtNum(Math.round(C.openCost))}</td></tr>
            <tr><td>+ الطلبيات الصافية (المشتريات)</td><td>${fmtNum(C.P)}</td></tr>
            <tr><td>− مبلغ الجرد الأخير ÷ (1 + ${(C.m * 100).toFixed(0)}%) = بالكلفة</td><td>${fmtNum(Math.round(C.closeCost))}</td></tr>
            <tr><td><b>كلفة البضاعة المباعة</b>${y.incUnrec || y.incXfer ? ' (بعد التعديلات)' : ''}</td><td><b>${fmtNum(Math.round(C.cogs))}</b></td></tr>
            <tr><td>المقبوض من الحسابات (الإيراد)${y.incDisc ? ' + خصومات التسديد ' + fmtNum(C.disc) : ''}</td><td>${fmtNum(C.R + (y.incDisc ? C.disc : 0))}</td></tr>
            <tr><td><b>الربح</b></td><td style="color:${col(C.profit)}"><b>${fmtNum(Math.round(C.profit))}</b></td></tr>
            <tr><td>نسبة الربح</td><td>${(C.pct * 100).toFixed(2)}%</td></tr>
            <tr><td>مقدار النمو في المخزون (بالكلفة)</td><td style="color:${col(C.growth)}">${arrow(C.growth)} ${fmtNum(Math.round(C.growth))}</td></tr>
            <tr><td>نسبة النمو</td><td style="color:${col(C.growth)}">${(C.growthPct * 100).toFixed(1)}%</td></tr></tbody></table></div>` : '') +
        (lgSumView('act') ? `<div class="pu-tw"><table class="bill-table pu-mtable"><thead><tr><th colspan="2">الربح الفعلي من فواتير البيع المسجّلة في التطبيق</th></tr></thead><tbody>${sb.cnt ? `<tr><td>عدد الفواتير</td><td>${sb.cnt}</td></tr><tr><td>صافي المبيعات</td><td>${fmtNum(revB)}</td></tr><tr><td><b>الربح (سعر البيع − سعر الشراء وقت الإصدار)</b></td><td style="color:${col(profB)}"><b>${fmtNum(Math.round(profB))}</b></td></tr>${sb.miss ? `<tr><td colspan="2"><small>${sb.miss} سطر بلا سعر شراء لم يدخل في الربح.</small></td></tr>` : ''}` : '<tr><td colspan="2">لا توجد فواتير بيع صادرة في هذه السنة.</td></tr>'}</tbody></table></div>` : '') + (lgSumView('res') ? verdict : '');
}
function lgSumCsv() {
    const year = parseInt($b('lgsYear').value) || new Date().getFullYear(), D = lgSumData(year), C = lgSumCalc(year, D);
    const L = [['الشهر', 'الطلبيات الصافية', 'المقبوض من الحسابات', 'مردود غير مقطوع', 'مرسل لصيدلية أخرى', 'منتهي/تالف', 'بونص بسعر البيع', 'المسدَّد للمذاخر', 'خصم التسديد']];
    D.months.forEach(x => L.push([lgMonthLabel(x.m), x.ord, x.recv, x.unrec, x.xfer, x.exp, x.bonus, x.paid, x.disc]));
    L.push(['المجموع', D.T('ord'), D.T('recv'), D.T('unrec'), D.T('xfer'), D.T('exp'), D.T('bonus'), D.T('paid'), D.T('disc')]);
    L.push([]); L.push(['نتائج السنة — طريقة الجرد']); L.push(['الرصيد السابق بسعر البيع', C.opening]); L.push(['هامش الربح %', C.m * 100]); L.push(['الرصيد السابق بالكلفة', Math.round(C.openCost)]); L.push(['المشتريات', C.P]); L.push(['مبلغ الجرد الأخير بسعر البيع', C.closing]); L.push(['الجرد بالكلفة', Math.round(C.closeCost)]);
    L.push(['كلفة البضاعة المباعة', Math.round(C.cogs)]); L.push(['المقبوض من الحسابات', C.R]); L.push(['الربح', Math.round(C.profit)]); L.push(['نسبة الربح %', +(C.pct * 100).toFixed(2)]); L.push(['مقدار النمو', Math.round(C.growth)]); L.push(['نسبة النمو %', +(C.growthPct * 100).toFixed(1)]);
    L.push([]); L.push(['الربح الفعلي من فواتير البيع', Math.round(D.T('profitB'))]);
    lgCsvDownload('financial-summary-' + year + '.csv', L);
}

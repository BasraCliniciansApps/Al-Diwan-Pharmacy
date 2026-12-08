// ============================================================================
// اقتراح الطلب الذكي: الكمية المقترحة = (معدل البيع اليومي × أيام التغطية) − المتوفر.
// معدل البيع من فواتير آخر N أسبوع (علبة؛ والأجزاء تُحسب كسراً من العلبة).
// ============================================================================
const SPO_LS = 'diwanPoSmart';
let spoLoadedKey = '', spoBusy = false, spoFailAt = 0;   // spoFailAt: آخر فشل تحميل (إعادة المحاولة بعد دقيقة)
function spoCfg() {
    let c = {}; try { c = JSON.parse(lsGet(SPO_LS)) || {}; } catch (e) { c = {}; }
    const pick = (v, arr, d) => arr.includes(v) ? v : d;
    return { on: c.on !== false, weeks: pick(c.weeks, [2, 4, 8, 12], 12), cover: pick(c.cover, [7, 14, 21, 30], 14),
        lead: pick(c.lead, [1, 2, 3, 5, 7, 10, 14], 2), safe: pick(c.safe, [0, 2, 3, 5, 7], 3), review: pick(c.review, [3, 7], 3),
        dead: pick(c.dead, [60, 90, 120, 180], 90), deadOn: c.deadOn !== false };
}
function spoSave(c) { lsSet(SPO_LS, JSON.stringify(c)); }
function spoFromDays(n) { const d = new Date(Date.now() - n * 864e5); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); }
function spoFrom(c) { return spoFromDays(c.weeks * 7); }
function spoFromAll(c) { return spoFromDays(Math.max(c.weeks * 7, c.dead || 0, 30)); }   // أقدم تاريخ نحتاج فواتيره: نافذة المعدل ونافذة الركود
function spoSoldD(days) {   // pid → علب مباعة خلال آخر days يوماً
    const from = spoFromDays(days), m = new Map();
    (billAll || []).filter(b => b && b.issued && !b.cancelled && String(b.date) >= from).forEach(b => (b.items || []).forEach(it => {
        if (!it.pid) return; const p = products.find(x => x.id === it.pid), q = parseFloat(it.qty) || 0; if (!(q > 0)) return;
        const boxes = it.unit === 'part' && p && hasRetail(p) ? q / subCountOf(p) : q; m.set(it.pid, (m.get(it.pid) || 0) + boxes);
    }));
    return m;
}
function spoSold(c) { return spoSoldD(c.weeks * 7); }
function spoInfo(p, sold, c) {
    const days = c.weeks * 7, rate = (sold.get(p.id) || 0) / days, sc = subCountOf(p);
    const stock = (parseInt(p.qty) || 0) + (sc ? (parseInt(p.loose) || 0) / sc : 0);
    const left = rate > 0 ? stock / rate : null, sug = rate > 0 ? Math.max(0, Math.ceil(rate * c.cover - stock - 1e-9)) : 0;
    return { rate, stock, left, sug };
}
// ---- محرّك إعادة الطلب: حد الطلب = المعدل × (مدة التوريد + أيام الأمان + مدة المراجعة)؛ الهدف = المعدل × (التوريد + الأمان + التغطية) ----
function spoReady(c) { return spoLoadedKey === spoFromAll(c) + '|' + todayLocalISO(); }   // فواتير الفترة كلها محمّلة: الحكم بالركود موثوق
function spoMissCounts() {   // pid → عدد مرات الطلب غير المتوفر خلال 30 يوماً (إشارة طلب حقيقية)
    const m = new Map(); try {
        const lim = spoFromDays(30);
        fmLocal().forEach(r => { if (!r || r.del || String(r.date || '') < lim) return; const k = fmCanon(r); if (k && k.pid) m.set(k.pid, (m.get(k.pid) || 0) + (parseInt(r.qty) || 1)); });
    } catch (e) { /* تجاهل */ }
    return m;
}
function spoCtx(c) { return { c, win: c.weeks * 7, sold: spoSoldD(c.weeks * 7), s30: spoSoldD(30), sD: spoSoldD(c.dead), miss: spoMissCounts(), ready: spoReady(c) }; }
function spoRop(p, X, onOrder) {
    const c = X.c, sc = subCountOf(p), rW = (X.sold.get(p.id) || 0) / X.win, r30 = (X.s30.get(p.id) || 0) / 30, req = X.miss.get(p.id) || 0;
    const rate = (r30 > rW * 1.5 ? r30 : rW) + req / 30;   // اتجاه صاعد: آخر 30 يوماً؛ والطلبات غير المتوفرة تُحسب طلباً
    let usable = 0, near = 0;   // المتوفر الصالح: من كل دفعة ما يُباع قبل انتهائها فقط
    getBatches(p).forEach(b => {
        const u = (parseInt(b.q) || 0) + (sc > 1 ? (parseInt(b.l) || 0) / sc : 0); if (!(u > 0)) return;
        const d = b.e && !b.legacy ? expiryDaysOf(b.e) : null;
        if (d === null || d === undefined) { usable += u; return; }
        if (d <= 0) { near += u; return; }
        const take = rate > 0 ? Math.min(u, rate * d) : u; usable += take; near += u - take;
    });
    const oo = onOrder || 0, avail = usable + oo, rop = rate * (c.lead + c.safe + c.review), max = rate * (c.lead + c.safe + c.cover);
    const short = rate > 0 && avail < rop - 1e-9, sug = short ? Math.max(1, Math.ceil(max - avail - 1e-9)) : 0;
    return { rate, usable, near, onOrder: oo, avail, rop, max, short, sug, req, left: rate > 0 ? usable / rate : null, dead: X.ready && !((X.sD.get(p.id) || 0) > 0) && !req };
}
(function () {
    const baseCands = poCandidates;
    poCandidates = function () {
        const c = spoCfg(), base = baseCands(); if (!c.on) return base;
        const sold = spoSold(c), seen = new Set(base.map(p => p.id)), extra = [];
        products.forEach(p => { if (p.arch || seen.has(p.id)) return; const i = spoInfo(p, sold, c); if (i.sug > 0 && i.left !== null && i.left < c.cover) extra.push(p); });
        const all = base.concat(extra), key = p => { const i = spoInfo(p, sold, c); return i.left === null ? 1e9 : i.left; };
        return all.sort((a, b) => key(a) - key(b) || (parseInt(a.qty) || 0) - (parseInt(b.qty) || 0));
    };
    const baseRender = renderPO;
    renderPO = function () {
        const c = spoCfg();
        if (c.on) { const sold = spoSold(c); poCandidates().forEach(p => { if (!poState[p.id]) { const i = spoInfo(p, sold, c); poState[p.id] = { on: true, qty: i.sug > 0 ? i.sug : Math.max(getMinQty(p) * 2 - (parseInt(p.qty) || 0), 1) }; } }); }
        baseRender.apply(this, arguments);
        try { spoDecorate(c); } catch (e) { /* تجاهل */ }
        if (c.on) spoEnsure(c);
    };
})();
function spoDecorate(c) {
    const pane = document.getElementById('billPane-po'); if (!pane) return;
    let bar = document.getElementById('spoBar');
    if (!bar) { bar = document.createElement('div'); bar.id = 'spoBar'; bar.className = 'spo-bar no-print'; const act = pane.querySelector('.bill-actions'); act.parentNode.insertBefore(bar, act.nextSibling); }
    const opt = (arr, v, f) => arr.map(x => `<option value="${x}" ${x === v ? 'selected' : ''}>${f(x)}</option>`).join('');
    bar.innerHTML = `<label class="spo-sw"><input type="checkbox" ${c.on ? 'checked' : ''} onchange="spoSet('on',this.checked)"><span>الاقتراح الذكي للكميات (حسب معدل البيع)</span></label>
        ${c.on ? `<div class="spo-row"><label><span>قياس المبيعات</span><select onchange="spoSet('weeks',+this.value)">${opt([2, 4, 8, 12], c.weeks, x => 'آخر ' + x + ' أسابيع')}</select></label><label><span>يغطي الطلب</span><select onchange="spoSet('cover',+this.value)">${opt([7, 14, 21, 30], c.cover, x => x + ' يوماً')}</select></label></div>` : ''}`;
    if (!c.on) return;
    const sold = spoSold(c), list = poCandidates(), rows = document.querySelectorAll('#poRows tr');
    rows.forEach((tr, k) => {
        const p = list[k], nm = tr.querySelector('.c-name'); if (!p || !nm) return;
        const i = spoInfo(p, sold, c), old = nm.querySelector('.spo-i'); if (old) old.remove();
        const t = i.rate > 0 ? `يُباع ${(Math.round(i.rate * 10) / 10)} علبة/يوم • يكفي ${i.left < 1 ? 'أقل من يوم' : Math.floor(i.left) + ' يوماً'} • مقترح ${i.sug}` : 'لا مبيعات خلال الفترة';
        nm.insertAdjacentHTML('beforeend', `<small class="spo-i no-print ${i.rate > 0 && i.left < 7 ? 'hot' : ''}">${t}</small>`);
    });
}
function spoSet(k, v) { const c = spoCfg(); c[k] = v; spoSave(c); poState = {}; renderPO(); }
async function spoEnsure(c) {   // الفواتير الافتراضية 300 فقط: نحمّل كل فواتير الفترة مرة واحدة
    const from = spoFromAll(c); if (spoBusy || spoLoadedKey === from + '|' + todayLocalISO() || Date.now() - spoFailAt < 60000) return; spoBusy = true;
    const h = Prog.start('تحميل مبيعات الفترة', { text: 'لحساب الاقتراح الذكي...' });
    try { await invEnsureSince(from); spoLoadedKey = from + '|' + todayLocalISO(); spoFailAt = 0; h.ok('تم'); poState = {}; if (currentBillTab === 'po') renderPO(); }
    catch (e) { spoFailAt = Date.now(); h.fail('تعذر تحميل المبيعات', 'الاقتراح الآن بحسب فواتير الجهاز فقط وقد يكون أقل من الحاجة. ستُعاد المحاولة تلقائياً.'); }
    spoBusy = false;
}

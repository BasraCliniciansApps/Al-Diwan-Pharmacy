// =====================================================================
// تقرير «مسحوبات المواد»: لكل مادة من شركة معيّنة، المذخر + التاريخ + رقم القائمة + الكمية المشتراة خلال سنة
// (للمندوب الذي يحسب البونص). تقرير للقراءة فقط من سجل الوارد: لا يغيّر أي بيانات.
// يُحتسب الشراء فقط (قوائم البونص/الهدايا والقوائم الملغاة مستثناة؛ ولا تُحتسب كمية البونص المستلمة)
// =====================================================================
const PULL = { sel: new Set(), brand: '', listOpen: false };
const pullRecs = () => (typeof puAll !== 'undefined' && Array.isArray(puAll) ? puAll : []).filter(r => r && !r.cancelled && !r.gift && Array.isArray(r.items));
const pullProd = pid => products.find(x => x.id === pid);
const pullBrandOf = l => { const p = pullProd(l.pid); return p && p.brand ? String(p.brand).trim() : ''; };
const pullName = l => { const p = pullProd(l.pid); return p ? dispName(p) : (l.name || ''); };
function pullBrands() { const s = new Set(); pullRecs().forEach(r => r.items.forEach(l => { const b = pullBrandOf(l); if (b) s.add(b); })); return [...s].sort((a, b) => a.localeCompare(b)); }
function pullYears() { const s = new Set(); pullRecs().forEach(r => { const y = String(r.date || '').slice(0, 4); if (/^\d{4}$/.test(y)) s.add(y); }); return [...s].sort().reverse(); }
function pullItemsOf(brand) { const m = new Map(); pullRecs().forEach(r => r.items.forEach(l => { if (pullBrandOf(l) === brand && !m.has(l.pid)) m.set(l.pid, pullName(l)); })); return [...m].map(([pid, name]) => ({ pid, name })).sort((a, b) => a.name.localeCompare(b.name)); }
function pullRows() {   // [{pid,name,sup,date,no,qty}] حسب الشركة والمواد المختارة والسنة
    const yr = ($b('pullYear') || {}).value || '', out = [];
    pullRecs().forEach(r => { if (yr && String(r.date || '').slice(0, 4) !== yr) return; r.items.forEach(l => { const q = parseInt(l.qty) || 0; if (q > 0 && PULL.sel.has(l.pid)) out.push({ pid: l.pid, name: pullName(l), sup: r.supplier || '', date: r.date || '', no: r.no || '', qty: q }); }); });
    return out.sort((a, b) => a.name.localeCompare(b.name) || String(a.sup).localeCompare(String(b.sup)) || String(a.date).localeCompare(String(b.date)));
}
function pullInit() {
    const bs = pullBrands(), bsel = $b('pullBrand'), ysel = $b('pullYear'); if (!bsel || !ysel) return;
    const yrs = pullYears(), curY = ysel.value, curB = PULL.brand;
    bsel.innerHTML = '<option value="">— اختر الشركة —</option>' + bs.map(b => `<option value="${escapeHtml(b)}">${escapeHtml(b)}</option>`).join('');
    ysel.innerHTML = '<option value="">كل المدة</option>' + yrs.map(y => `<option value="${y}">${y}</option>`).join('');
    const ty = String(new Date().getFullYear());
    ysel.value = ysel.dataset.set ? (yrs.includes(curY) || curY === '' ? curY : (yrs[0] || '')) : (yrs.includes(ty) ? ty : (yrs[0] || '')); ysel.dataset.set = '1';
    if (bs.includes(curB)) bsel.value = curB; else { PULL.brand = ''; PULL.sel = new Set(); }
    pullRenderList(); pullSummary();
}
function pullBrandChange() { PULL.brand = ($b('pullBrand') || {}).value || ''; PULL.sel = new Set(pullItemsOf(PULL.brand).map(x => x.pid)); PULL.listOpen = false; pullRenderList(); pullSummary(); }
function pullToggleList() { PULL.listOpen = !PULL.listOpen; pullRenderList(); }
function pullPick(pid, on) { if (on) PULL.sel.add(pid); else PULL.sel.delete(pid); pullRenderList(); pullSummary(); }
function pullAll(on) { const its = pullItemsOf(PULL.brand); PULL.sel = new Set(on ? its.map(x => x.pid) : []); pullRenderList(); pullSummary(); }
function pullRenderList() {
    const box = $b('pullItems'), btn = $b('pullItemsBtn'); if (!box || !btn) return;
    const its = pullItemsOf(PULL.brand), n = its.filter(x => PULL.sel.has(x.pid)).length;
    btn.textContent = !PULL.brand ? 'اختر الشركة أولاً' : (n === its.length ? 'كل المواد (' + fmtNum(n) + ')' : fmtNum(n) + ' من ' + fmtNum(its.length) + ' مواد');
    btn.disabled = !PULL.brand;
    box.style.display = PULL.listOpen && PULL.brand ? 'block' : 'none';
    if (!PULL.listOpen || !PULL.brand) return;
    box.innerHTML = `<div class="pl-ops"><button type="button" onclick="pullAll(true)">تحديد الكل</button><button type="button" onclick="pullAll(false)">إلغاء التحديد</button></div>` + its.map(x => `<label class="pl-it"><input type="checkbox" ${PULL.sel.has(x.pid) ? 'checked' : ''} onchange="pullPick(${JSON.stringify(x.pid).replace(/"/g, '&quot;')}, this.checked)"><span dir="ltr">${escapeHtml(x.name)}</span></label>`).join('');
}
function pullSummary() {
    const el = $b('pullSum'); if (!el) return;
    if (!PULL.brand) { el.textContent = 'اختر الشركة والمواد والسنة ثم اضغط «عرض التقرير».'; return; }
    const rows = pullRows(), tot = rows.reduce((s, x) => s + x.qty, 0);
    el.textContent = rows.length ? fmtNum(rows.length) + ' سطر شراء · إجمالي الكمية ' + fmtNum(tot) : 'لا توجد مشتريات لهذه المواد في الفترة المحددة.';
}
function pullShow() {
    if (!PULL.brand) { Swal.fire({ icon: 'info', title: 'اختر الشركة أولاً' }); return; }
    if (!PULL.sel.size) { Swal.fire({ icon: 'info', title: 'اختر مادة واحدة على الأقل' }); return; }
    const rows = pullRows(); if (!rows.length) { Swal.fire({ icon: 'info', title: 'لا توجد مشتريات لهذه المواد في الفترة المحددة' }); return; }
    const yr = ($b('pullYear') || {}).value || '', byItem = new Map();
    rows.forEach(x => { if (!byItem.has(x.pid)) byItem.set(x.pid, []); byItem.get(x.pid).push(x); });
    const one = byItem.size === 1;   // مادة واحدة: اسمها بالعنوان فيتسع الجدول
    const L = [one ? ['المذخر', 'التاريخ', 'رقم القائمة', 'الكمية'] : ['المادة', 'المذخر', 'التاريخ', 'رقم القائمة', 'الكمية']];
    let grand = 0;
    byItem.forEach(list => {
        let t = 0;
        list.forEach(x => { t += x.qty; L.push(one ? [x.sup, fmtDateDMY(x.date), x.no, x.qty] : [x.name, x.sup, fmtDateDMY(x.date), x.no, x.qty]); });
        grand += t; if (!one) L.push(['المجموع — ' + list[0].name, '', '', '', t]);
    });
    L.push(one ? ['المجموع', '', '', grand] : ['المجموع الكلي', '', '', '', grand]);
    // ملخص بحسب المذخر
    const bySup = new Map(); rows.forEach(x => { const k = x.sup || '—', o = bySup.get(k) || { q: 0, nos: new Set() }; o.q += x.qty; o.nos.add(x.date + '|' + x.no); bySup.set(k, o); });
    L.push([]); L.push(['المذخر', 'عدد القوائم', 'الكمية']);
    [...bySup].sort((a, b) => b[1].q - a[1].q).forEach(([k, o]) => L.push([k, o.nos.size, o.q]));
    L.push(['المجموع', '', grand]);
    const safe = s => String(s).replace(/[^A-Za-z0-9]+/g, '-').replace(/^-|-$/g, '');
    openReport({ brand: true, title: 'مسحوبات ' + (one ? rows[0].name : PULL.brand) + (yr ? ' — ' + yr : ' — كل المدة'), lines: L, csvName: 'purchases-by-item-' + (yr || 'all') + '.csv', fileName: 'Al-Diwan-Pharmacy_Purchases-by-Item_' + (safe(one ? rows[0].name : PULL.brand) || 'Company') + '_' + (yr || 'All') });
}

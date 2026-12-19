// =====================================================================
// المادة المرافقة: ربط الأمبول/الفيال بمادة تلزمه (سرنجة مثلاً). عند إضافة المادة للفاتورة يُقترح إضافة المرافقة.
// p.links = [{ pid, qty }, …] (عدة مرافقات: سرنجة وماء مقطر…)، و p.link = أول عنصر للتوافق مع النسخ والبيانات القديمة. qty = عدد المرافق لكل قطعة مباعة (أمبولة / فيال). المرافق مادة مستقلة بمخزنها وجردها.
// =====================================================================
let lkTagFor = 0;   // أثناء إضافة مرافق: معرّف المادة الأم، يُوسَم به سطر الفاتورة ليتبع كميتها
let lkBusy = false;   // يمنع سلسلة اقتراحات (إضافة المرافق لا تقترح مرافقاً له)
function lkRaw(p) { return !p ? [] : (Array.isArray(p.links) ? p.links : (p.link && p.link.pid ? [p.link] : [])).filter(x => x && x.pid); }
function lkListOf(p) {   // المرافقات الصالحة للاقتراح عند البيع (بلا مؤرشفة ولا المادة نفسها ولا مكرر)
    const seen = new Set(), out = [];
    lkRaw(p).forEach(x => { if (seen.has(x.pid)) return; const lp = products.find(y => y.id === x.pid); if (!lp || lp.arch || lp.id === p.id) return; seen.add(x.pid); out.push({ p: lp, qty: Math.max(1, parseInt(x.qty) || 1) }); });
    return out;
}
function lkOf(p) { return lkListOf(p)[0] || null; }
async function lkSaveLinks(p, arr) {   // يحفظ القائمة ويُبقي p.link = الأول للتوافق؛ تراجع إن فشل الحفظ
    const old = { link: p.link, links: p.links };
    p.links = arr.map(x => ({ pid: x.pid, qty: Math.max(1, parseInt(x.qty) || 1) })); p.link = p.links[0] || null;
    const ok = await saveProductsDelta([{ p, dq: 0, dl: 0 }]);
    if (!ok) { p.link = old.link; if (old.links === undefined) delete p.links; else p.links = old.links; }
    return ok;
}
// ---- نافذة اختيار مادة (بحث) ----
function lkPick(title) {
    return new Promise(resolve => {
        let found = [], done = false;
        const fin = v => { if (done) return; done = true; resolve(v); };
        Swal.fire({
            title: title || 'اختيار المادة المرافقة', showCancelButton: true, showConfirmButton: false, cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
            html: '<input id="lkQ" class="swal2-input" dir="auto" placeholder="ابحث باسم المادة…" autocomplete="off"><div id="lkRes" class="lk-res"></div>',
            didOpen: () => {
                const q = document.getElementById('lkQ'), box = document.getElementById('lkRes');
                q.focus();
                q.addEventListener('input', () => {
                    const qn = normSearch(q.value);
                    if (!qn) { found = []; box.innerHTML = ''; return; }
                    const toks = qn.split(' ');
                    found = products.filter(p => !p.arch).map(p => [p, searchScore(p, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
                    box.innerHTML = found.map(p => `<button type="button" class="lk-row" data-id="${p.id}"><span dir="ltr">${dispNameHtml(p)}</span></button>`).join('') || '<div class="lk-none">لا نتائج</div>';
                });
                box.addEventListener('click', e => { const b = e.target.closest('.lk-row'); if (!b) return; fin(parseInt(b.dataset.id)); Swal.close(); });
            },
            willClose: () => fin(null)
        });
    });
}
// ---- حقل نموذج المادة ----
let lkForm = [];   // [{ pid, qty }] الحالي في النموذج
function lkFormLoad(p) { lkForm = lkRaw(p).map(x => ({ pid: x.pid, qty: Math.max(1, parseInt(x.qty) || 1) })); lkFormRender(); }
function lkFormRead() { const l = lkForm.map(x => ({ pid: x.pid, qty: Math.max(1, parseInt(x.qty) || 1) })); return { links: l, link: l[0] || null }; }
function lkFormRender() {
    const box = document.getElementById('fLinkBox'); if (!box) return;
    box.innerHTML = lkForm.map((x, i) => { const lp = products.find(y => y.id === x.pid); return `<div class="alt-chip"><span dir="auto">${lp ? dispNameHtml(lp) : 'مادة محذوفة'}${lp && lp.arch ? '<i class="pk-arch">مؤرشفة</i>' : ''}</span><input type="number" class="lk-q" min="1" value="${x.qty}" inputmode="numeric" title="العدد لكل قطعة مباعة (أمبولة / فيال)" onchange="lkFormQty(${i},this.value)"><button type="button" class="lk-x" onclick="lkFormDel(${i})" aria-label="إزالة المرافق">✕</button></div>`; }).join('')
        + '<button type="button" class="alt-add" onclick="lkFormPick()">＋ إضافة مادة مرافقة</button>';
}
function lkFormQty(i, v) { if (lkForm[i]) lkForm[i].qty = Math.max(1, parseInt(v) || 1); }
async function lkFormPick() {
    const id = await lkPick(); if (!id) return;
    if (lkForm.some(x => x.pid === id)) { Swal.fire({ icon: 'info', title: 'هذه المادة مضافة مسبقاً', toast: true, position: 'top', showConfirmButton: false, timer: 1800 }); return; }
    lkForm.push({ pid: id, qty: 1 }); lkFormRender();
}
async function lkFormDel(i) {
    const x = lkForm[i]; if (!x) return; const lp = products.find(y => y.id === x.pid);
    if (!(await askSure('إزالة المادة المرافقة؟', lp ? lp.name : '', 'إزالة'))) return;
    lkForm.splice(i, 1); lkFormRender();
}
// ---- ربط من الجرد ----
async function lkCountLink(pid) {
    const p = products.find(x => x.id === pid); if (!p) return;
    if (typeof cnCanEdit === 'function' && !cnCanEdit()) { Swal.fire({ icon: 'info', title: 'غير مصرّح', text: 'ربط المادة المرافقة يحتاج صلاحية تعديل المواد.', confirmButtonColor: '#0f1c38' }); return; }
    const redraw = () => { if (typeof cnRedraw === 'function') cnRedraw(); };
    for (;;) {
        const cur = lkListOf(p);
        const rows = cur.map((l, i) => `<div class="lk-mrow"><span dir="ltr">${escapeHtml(dispName(l.p))}</span><b>×${l.qty}</b><button type="button" class="lk-x" data-i="${i}" aria-label="إزالة">✕</button></div>`).join('');
        let delI = -1;
        const r = await Swal.fire({ title: 'المواد المرافقة', showCancelButton: true, confirmButtonText: '＋ إضافة مادة', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
            html: `<div dir="auto" class="lk-mlist">${rows || '<div class="lk-none">لا توجد مواد مرافقة.</div>'}</div>`,
            didOpen: () => { document.querySelectorAll('.lk-mlist .lk-x').forEach(b => b.addEventListener('click', () => { delI = +b.dataset.i; Swal.close(); })); } });
        if (delI >= 0) {
            const l = cur[delI]; if (!l || !(await askSure('إزالة المادة المرافقة؟', l.p.name, 'إزالة'))) continue;
            const arr = lkRaw(p).filter(x => x.pid !== l.p.id); redraw(); await lkSaveLinks(p, arr); redraw(); continue;
        }
        if (!r.isConfirmed) return;
        const id = await lkPick(); if (!id) continue;
        if (id === p.id) { Swal.fire({ icon: 'warning', title: 'لا يمكن ربط المادة بنفسها', toast: true, position: 'top', showConfirmButton: false, timer: 2000 }); continue; }
        if (lkRaw(p).some(x => x.pid === id)) { Swal.fire({ icon: 'info', title: 'هذه المادة مضافة مسبقاً', toast: true, position: 'top', showConfirmButton: false, timer: 1800 }); continue; }
        const r2 = await Swal.fire({ title: 'عدد المرافق لكل قطعة مباعة (أمبولة / فيال)', input: 'number', inputValue: 1, inputAttributes: { min: 1, step: 1 }, showCancelButton: true, confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
        if (!r2.isConfirmed) continue;
        const arr = lkRaw(p).concat([{ pid: id, qty: Math.max(1, parseInt(r2.value) || 1) }]); await lkSaveLinks(p, arr); redraw();
    }
}
function lkCountChip(p) {
    const l = lkListOf(p), n = l.length;
    return `<button type="button" class="cn-lk ${n ? 'has' : ''}" onclick="lkCountLink(${p.id})">🔗 <span dir="auto">${n ? escapeHtml(l[0].p.name) + (l[0].qty > 1 ? ' ×' + l[0].qty : '') + (n > 1 ? ' +' + (n - 1) : '') : 'ربط مادة مرافقة'}</span></button>`;
}
// ---- الاقتراح عند البيع ----
function lkAddLinked(l, n, parentPid) {
    lkBusy = true; lkTagFor = parentPid || 0;
    try {
        // المرافق يُباع بالقطعة (سرنجة من علبة 100) ما لم تكن العلبة فقط
        const unit = hasRetail(l.p) && sellMode(l.p) !== 'packOnly' ? 'part' : (typeof sellDefUnit === 'function' ? sellDefUnit(l.p) : 'pack');
        if (typeof posAdd === 'function') posAdd(l.p.id, unit, n);
        else if (typeof billAddProduct === 'function') { for (let i = 0; i < n; i++) billAddProduct(l.p.id); }
        if (typeof posDone_ === 'function' && typeof posOpenFlag !== 'undefined' && posOpenFlag) posDone_();
        else { try { renderInvoiceRows(); billChanged(); } catch (e) { /* تجاهل */ } }
    } finally { lkBusy = false; lkTagFor = 0; }
}
// كل سطر مرافق يحفظ مساهمة كل مادة أم فيه: it.lk = { معرّف المادة الأم: العدد }، فيندمج السطر بين مادتين دون أن يضيع حساب أيٍّ منهما
function lkRemoveFor(parent) {   // يزيل مساهمة مادة أم من أسطر المرافقات، ويحذف السطر إن لم يبق فيه شيء
    bill.items.slice().forEach(it => {
        if (!it.lk || !(parent in it.lk)) return;
        it.qty = Math.max(0, (parseFloat(it.qty) || 0) - (it.lk[parent] || 0)); delete it.lk[parent];
        if (!Object.keys(it.lk).length) delete it.lk;
        if (it.qty <= 0) bill.items.splice(bill.items.indexOf(it), 1);
    });
}
// تبديل علبة/جزء أو تعديل الكمية: يُضبط عدد كل مرافق على القيمة الجديدة بدل أن يُضاف فوق القديم
function lkResync(pid, qty, unit) {
    const p = products.find(x => x.id === pid); if (!p) return;
    const pieces = (unit === 'part' || !hasRetail(p) ? 1 : btSc(p)) * Math.max(1, parseFloat(qty) || 1);
    lkListOf(p).forEach(l => {
        const lines = bill.items.filter(it => it.pid === l.p.id && it.lk && it.lk[pid]); if (!lines.length) return;
        const want = l.qty * pieces, cur = lines.reduce((s, it) => s + it.lk[pid], 0);
        if (want < cur) {
            let ex = cur - want;
            for (let i = lines.length - 1; i >= 0 && ex > 0; i--) {
                const it = lines[i], t = Math.min(ex, it.lk[pid]); it.lk[pid] -= t; it.qty = Math.max(0, (parseFloat(it.qty) || 0) - t); ex -= t;
                if (it.lk[pid] <= 0) delete it.lk[pid]; if (!Object.keys(it.lk).length) delete it.lk;
                if (it.qty <= 0) bill.items.splice(bill.items.indexOf(it), 1);
            }
        } else if (want > cur) lkAddLinked(l, want - cur, pid);
    });
}
// units = العدد المباع، unit = pack|part. المرافق يُحسب لكل قطعة (أمبولة)، فبيع عبوة كاملة من 5 يقترح 5 مرافق
// المرافقات تُضاف مباشرة بلا سؤال، والمستخدم يحذف ما لا يريده من الفاتورة
function lkOffer(pid, units, unit) {
    if (lkBusy) return;
    const p = products.find(x => x.id === pid), ls = lkListOf(p); if (!ls.length) return;
    const pieces = Math.max(1, Math.round(units || 1)) * (unit === 'part' || !hasRetail(p) ? 1 : btSc(p));   // علبة كاملة من 10 أجزاء ⇒ 10 لكل مرافق
    const items = ls.map(l => ({ l, n: l.qty * pieces }));
    items.forEach(x => lkAddLinked(x.l, x.n, pid));
    setTimeout(() => { if (Swal.isVisible()) return; Swal.fire({ icon: 'success', title: 'أُضيف المرافق: ' + items.map(x => x.l.p.name + ' ×' + x.n).join(' + '), toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 }); }, 450);   // لا تُغلق نافذة سؤال مفتوحة (مثل البديل الأبكر)
}

// ---- البدائل داخل نموذج المادة (سجل البدائل) ----
let altForm = { self: null, base: [], cur: [] };   // معرّفات بقية مواد مجموعة البدائل (دون المادة نفسها)
function altFormLoad(p) {
    const g = p && p.subGid; altForm = { self: p ? p.id : null, base: g ? products.filter(x => x.subGid === g && x.id !== p.id).map(x => x.id) : [], cur: [] };
    altForm.cur = altForm.base.slice(); altFormRender();
}
function altFormRender() {
    const box = document.getElementById('fAltBox'); if (!box) return;
    box.innerHTML = altForm.cur.map(id => { const p = products.find(x => x.id === id); return p ? `<div class="alt-chip"><span dir="ltr">${dispNameHtml(p)}</span><button type="button" class="lk-x" onclick="altFormDel(${id})" aria-label="إزالة البديل">✕</button></div>` : ''; }).join('')
        + '<button type="button" class="alt-add" onclick="altFormAdd()">＋ إضافة بديل</button>';
}
async function altFormAdd() {
    const id = await lkPick('اختيار مادة بديلة'); if (!id) return;
    if (id === altForm.self) { Swal.fire({ icon: 'info', title: 'هذه المادة نفسها', confirmButtonText: 'حسناً' }); return; }
    if (!altForm.cur.includes(id)) altForm.cur.push(id);
    altFormRender();
}
async function altFormDel(id) {
    const p = products.find(x => x.id === id);
    if (!(await askSure('إزالة البديل؟', p ? p.name : '', 'إزالة'))) return;
    altForm.cur = altForm.cur.filter(x => x !== id); altFormRender();
}
async function altFormApply(obj) {   // بعد حفظ المادة: يطبّق فروق البدائل على مجموعة الربط
    try {
        const base = altForm.base, cur = altForm.cur; if (altForm.self !== null && altForm.self !== obj.id) return;
        const removed = base.filter(x => !cur.includes(x)), added = cur.filter(x => !base.includes(x));
        if (!removed.length && !added.length) return;
        if (!writesAllowed()) return;
        if (removed.length) {
            const gid = products.find(x => x.id === removed[0]).subGid, rs = new Set(removed), touched = [], was = new Map();
            removed.forEach(id => { const p = products.find(x => x.id === id); if (p) { was.set(p.id, p.subGid); delete p.subGid; touched.push(p); } });
            const rest = products.filter(x => x.subGid === gid && !rs.has(x.id));
            if (rest.length < 2) rest.forEach(p => { was.set(p.id, p.subGid); delete p.subGid; touched.push(p); });
            if (!(await saveProductsPub(touched))) { touched.forEach(p => { if (was.get(p.id)) p.subGid = was.get(p.id); }); Swal.fire({ icon: 'warning', title: 'تعذر تحديث البدائل', confirmButtonText: 'حسناً' }); return; }
            touched.forEach(p => { try { logAction('edit', p, [{ f: 'سجل البدائل', from: was.get(p.id), to: '' }]); } catch (e) { /* تجاهل */ } });
        }
        if (added.length) { const cur2 = products.find(x => x.id === obj.id); if (cur2 && !(await dhAltLinkIds([obj.id, ...cur], cur2.subGid))) Swal.fire({ icon: 'warning', title: 'تعذر ربط البدائل', confirmButtonText: 'حسناً' }); }
        if (typeof renderAll === 'function') renderAll();
        if (typeof ndRefresh === 'function') ndRefresh();   // قائمة النواقص المفتوحة تعرض البديل فوراً
    } catch (e) { console.warn('altFormApply:', e && e.message); }
}

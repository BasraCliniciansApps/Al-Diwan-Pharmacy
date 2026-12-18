// سجل الأدوية: كل الأصناف بتسلسل الإدخال، مع زر ضم لمادة أخرى وزر قراءة/ربط الباركود
let catNoCost = false, catSim = false, catPriced = false, catUnpriced = false, catSetupInfo = false, catQ = '', catNoBc = false, catHasBc = false, catFOpen = false, catUncounted = false, catCounted = false, catIncomplete = false, catTodo = false, catArch = false, catSelMode = false;
const catSel = new Set();
function catRankMap() { const m = new Map(); products.slice().sort((a, b) => (Number(a.id) || 0) - (Number(b.id) || 0)).forEach((p, i) => m.set(p.id, i + 1)); return m; }
// تقرير قبل الخروج من وضع التأسيس: ما الذي سيتغير بالضبط
function setupExitReport() {
    const live = products.filter(p => !p.arch), unc = live.filter(p => p.counted !== true), uncStock = unc.filter(p => (parseInt(p.qty) || 0) > 0 || (parseInt(p.loose) || 0) > 0);
    const recs = (typeof puAll !== 'undefined' && puAll && puAll.length) ? puAll : (typeof puLocalList === 'function' ? puLocalList() : []);
    let lines = 0; const pids = new Set();
    recs.forEach(r => { if (!r || r.cancelled) return; (r.items || []).forEach(l => { if (l.applied === false && !l.covered) { lines++; if (l.pid) pids.add(l.pid); } }); });
    const names = uncStock.slice(0, 12).map(p => '<li dir="ltr">' + escapeHtml(dispName(p, false)) + '</li>').join('');
    return '<div style="text-align:right;font-size:.88rem;line-height:1.9">عند الإيقاف: <b>كل المواد</b> (حتى غير المجرودة) تتأثر بالوارد والبيع كالمعتاد.<br>'
        + '<b>مواد لم تُجرد وفي المخزن كمية لها: ' + fmtNum(uncStock.length) + '</b> (إجمالي غير المجرودة ' + fmtNum(unc.length) + ' من ' + fmtNum(live.length) + '). كمياتها الحالية قد لا تكون صحيحة، فتتحول إلى حركة فعلية.'
        + (names ? '<ul style="margin:4px 0;padding-inline-start:18px;max-height:120px;overflow:auto">' + names + (uncStock.length > 12 ? '<li>... و' + fmtNum(uncStock.length - 12) + ' أخرى</li>' : '') + '</ul>' : '')
        + '<b>أسطر وارد مؤجّلة لم تُضف للمخزن: ' + fmtNum(lines) + '</b> (' + fmtNum(pids.size) + ' مادة). لا تُضاف تلقائياً؛ أضفها من «تحديث المخزن» في الوارد بعد المراجعة، وما جُردت تُعدّ «مشمولة بالجرد» فلا تتكرر.<br>'
        + 'تأكد من انتهاء الجرد وخذ نسخة احتياطية.</div>';
}
async function toggleSetupMode(on) {
    if (userRole !== 'owner' || !db || !currentUser) { renderCatalog(); return; }
    const r = await Swal.fire({ icon: 'question', title: on ? 'تشغيل وضع التأسيس؟' : 'إيقاف وضع التأسيس؟', confirmButtonColor: '#0f1c38', showCancelButton: true, confirmButtonText: on ? 'تشغيل' : 'إيقاف', cancelButtonText: 'رجوع', width: 'min(94vw, 460px)',
        html: on ? '<div style="text-align:right;font-size:.88rem;line-height:1.9">• المواد التي لم تُجرد بعد: الوارد والبيع والمردود <b>لا تغيّر كميتها</b> (تُحفظ القوائم في السجل والمستحقات).<br>• تصبح المادة «مجرودة» عند ضبط عددها (سجل الأدوية، الجرد، تعديل المادة).<br>• خذ نسخة احتياطية قبل أن تبدأ.</div>' : (function () { try { return setupExitReport(); } catch (e) { return '<div style="text-align:right">عند الإيقاف: كل المواد تتأثر بالوارد والبيع. تأكد من انتهاء الجرد.</div>'; } })() });
    if (!r.isConfirmed) { renderCatalog(); return; }
    try { await fsSet(db.collection('pharmacy_stock').doc('_setup'), { on: !!on, at: new Date().toISOString(), by: actorName() }); }   // لا ننتظر السحابة إن كان الإرسال متوقفاً، فيُحفظ في الطابور
    catch (e) { Swal.fire({ icon: 'error', title: 'تعذّر الحفظ', text: e.message, confirmButtonColor: '#0f1c38' }); renderCatalog(); return; }
    setupMode = !!on; renderAll(); renderCatalog();
    if (typeof usagePaused !== 'undefined' && usagePaused) { Swal.fire({ icon: 'info', title: 'تم الحفظ على هذا الجهاز', text: 'الإرسال متوقف حالياً، فلن يصل التغيير إلى بقية الأجهزة قبل استئناف المزامنة (من مؤشر المزامنة).', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    Swal.fire({ icon: 'success', title: on ? 'وضع التأسيس مفعّل' : 'وضع التأسيس متوقف', toast: true, position: 'bottom', showConfirmButton: false, timer: 2000 });
}
function catFToggle(k) {
    if (k === 'nobc') { catNoBc = !catNoBc; if (catNoBc) catHasBc = false; }
    else if (k === 'bc') { catHasBc = !catHasBc; if (catHasBc) catNoBc = false; }
    else if (k === 'pr') { catPriced = !catPriced; if (catPriced) catUnpriced = false; }
    else if (k === 'npr') { catUnpriced = !catUnpriced; if (catUnpriced) catPriced = false; }
    else if (k === 'nocost') catNoCost = !catNoCost;
    else if (k === 'sim') catSim = !catSim;
    else if (k === 'todo') catTodo = !catTodo;
    else if (k === 'inc') catIncomplete = !catIncomplete;
    else if (k === 'unc') { catUncounted = !catUncounted; if (catUncounted) catCounted = false; }
    else if (k === 'cnt') { catCounted = !catCounted; if (catCounted) catUncounted = false; }
    else if (k === 'arch') { catArch = !catArch; catSel.clear(); }
    renderCatalog();
}
function catFClear() { catNoCost = catSim = catPriced = catUnpriced = catNoBc = catHasBc = catTodo = catIncomplete = catUncounted = catCounted = catArch = false; catSel.clear(); renderCatalog(); }
function catFOpenToggle(v) { catFOpen = v === undefined ? !catFOpen : v; renderCatalog(); }
function catToggleUnc() { catUncounted = !catUncounted; renderCatalog(); }
async function catConfirm(id) {   // اعتماد الرصيد الحالي للمادة كمجرود بدون تغيير العدد
    const p = products.find(x => x.id === id); if (!p || !writesAllowed()) return;
    if (!(await askSure('اعتماد المادة كمجرودة؟', 'ستُعدّ المادة «' + (p.name || '') + '» مجرودة بكميتها الحالية.', 'نعم، اعتمدها'))) return;   // منع التغيير غير المقصود
    const ok = await saveProductsDelta([{ p, dq: 0, dl: 0, mark: true }]);
    if (ok) { logAction('qty', p, [{ f: 'اعتماد الرصيد كمجرود (وضع التأسيس)', from: stockLabel(p), to: stockLabel(p) }]); renderCatalog(); }
}
async function catUnconfirm(id) {   // التراجع عن اعتماد الرصيد: ترجع المادة «لم تُجرد» وتبقى كميتها
    const p = products.find(x => x.id === id); if (!p || !writesAllowed() || !can('stockEdit')) return;
    const r = await Swal.fire({ icon: 'question', title: 'إلغاء اعتماد الرصيد؟', html: 'ستعود المادة «' + escapeHtml(p.name) + '» إلى حالة «لم تُجرد» وتبقى كميتها كما هي.', showCancelButton: true, confirmButtonText: 'نعم، إلغاء الاعتماد', cancelButtonText: 'رجوع', confirmButtonColor: '#0f1c38' });
    if (!r.isConfirmed) return;
    const ok = await saveProductsDelta([{ p, dq: 0, dl: 0, unmark: true }]);
    if (ok) { logAction('qty', p, [{ f: 'إلغاء اعتماد الرصيد (وضع التأسيس)', from: stockLabel(p), to: stockLabel(p) }]); renderCatalog(); }
}
// ---------- الأرشفة وإلغاء الاعتماد (فردي ودفعة) ----------
function catSelToggleMode() { catSelMode = !catSelMode; catSel.clear(); renderCatalog(); }
function catSelToggle(id) { if (catSel.has(id)) catSel.delete(id); else catSel.add(id); renderCatalog(); }
function catSelAll(kind) {
    const qn = normSearch(catQ), toks = qn.split(' ');
    products.forEach(p => {
        if (!!p.arch !== catArch) return;
        if (qn && searchScore(p, qn, toks) <= 0) return;
        if (kind === 'counted' && p.counted !== true) return;
        catSel.add(p.id);
    });
    renderCatalog();
}
function catBulkBar(arr) {
    const n = catSel.size, cn = products.filter(p => catSel.has(p.id) && p.counted === true).length;
    return `<div class="cat-bulk"><div class="cat-bulk-r"><b>المحدّد: ${fmtNum(n)}</b><button type="button" class="sm" onclick="catSelAll('all')">الكل</button><button type="button" class="sm" onclick="catSelAll('counted')">المجرودة</button><button type="button" class="sm" onclick="catSel.clear(); renderCatalog()">مسح</button></div>
        <div class="cat-bulk-a">${catArch ? `<button type="button" class="ok" ${n ? '' : 'disabled'} onclick="catBulkArchive(false)">↩ استرجاع (${fmtNum(n)})</button>` : `<button type="button" class="ok" ${n ? '' : 'disabled'} onclick="catBulkLabels()">🏷️ ملصقات (${fmtNum(n)})</button><button type="button" class="wn" ${cn ? '' : 'disabled'} onclick="catBulkUnconfirm()">إلغاء الاعتماد (${fmtNum(cn)})</button><button type="button" class="dg" ${n ? '' : 'disabled'} onclick="catBulkArchive(true)">🗄️ أرشفة (${fmtNum(n)})</button>`}</div></div>`;
}
async function catSaveMany(list, title, doneMsg) {
    const h = Prog.start(title, { text: 'جارٍ الحفظ...', indeterminate: false });
    let ok = 0;
    try {
        for (let i = 0; i < list.length; i += 25) {
            const part = list.slice(i, i + 25);
            if (!(await saveProductsDelta(part))) { h.fail('تعذر الحفظ', 'تم حفظ ' + ok + ' من ' + list.length); return ok; }
            ok += part.length; h.tick(ok, list.length, ok + ' من ' + list.length);
        }
        h.ok(doneMsg);
    } catch (e) { h.fail('تعذر الحفظ', e && e.message); }
    return ok;
}
async function catArchiveOne(id, on) {
    const p = products.find(x => x.id === id); if (!p || !writesAllowed() || !can('stockEdit')) return;
    if (on && !(await askSure('أرشفة المادة؟', 'ستخرج «' + p.name + '» من سجل الأدوية وتُعدّ غير متوفرة، وترجع تلقائيًا عند إدخالها في فاتورة وارد جديدة.', 'نعم، أرشفة'))) return;
    const old = !!p.arch; p.arch = on;
    renderCatalog();   // التحديث فوراً ثم الحفظ بالسحابة؛ عند الفشل نرجع
    if (!(await saveProductsDelta([{ p, dq: 0, dl: 0 }]))) { p.arch = old; renderCatalog(); return; }
    logAction('edit', p, [{ f: 'الأرشفة', from: old ? 'مؤرشفة' : 'ظاهرة', to: on ? 'مؤرشفة' : 'ظاهرة' }]);
    renderCatalog();
    Swal.fire({ icon: 'success', title: on ? 'أُرشفت المادة' : 'أُلغيت أرشفة المادة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
}
function catBulkLabels() { const list = products.filter(p => catSel.has(p.id)); if (list.length) lblOpen(list); }
async function catBulkArchive(on) {
    const list = products.filter(p => catSel.has(p.id)); if (!list.length || !writesAllowed() || !can('stockEdit')) return;
    if (on && !(await askSure('أرشفة ' + fmtNum(list.length) + ' مادة؟', 'ستخرج من سجل الأدوية وتُعدّ غير متوفرة، وترجع تلقائيًا عند إدخال كل مادة في فاتورة وارد جديدة.', 'نعم، أرشفة'))) return;
    list.forEach(p => { p.arch = on; });
    const ok = await catSaveMany(list.map(p => ({ p, dq: 0, dl: 0 })), on ? 'أرشفة المواد' : 'استرجاع المواد', on ? 'تمت الأرشفة' : 'تم الاسترجاع');
    if (ok < list.length) list.slice(ok).forEach(p => { p.arch = !on; });
    list.slice(0, ok).forEach(p => logAction('edit', p, [{ f: 'الأرشفة', from: on ? 'ظاهرة' : 'مؤرشفة', to: on ? 'مؤرشفة' : 'ظاهرة' }]));
    catSel.clear(); renderCatalog();
}
async function catBulkUnconfirm() {
    const list = products.filter(p => catSel.has(p.id) && p.counted === true); if (!list.length || !writesAllowed() || !can('stockEdit')) return;
    if (!(await askSure('إلغاء اعتماد ' + fmtNum(list.length) + ' مادة؟', 'سترجع هذه المواد إلى حالة «لم تُجرد» وتبقى كمياتها كما هي.', 'نعم، إلغاء الاعتماد'))) return;
    const ok = await catSaveMany(list.map(p => ({ p, dq: 0, dl: 0, unmark: true })), 'إلغاء الاعتماد', 'أُلغي الاعتماد');
    list.slice(0, ok).forEach(p => logAction('qty', p, [{ f: 'إلغاء اعتماد الرصيد (وضع التأسيس)', from: stockLabel(p), to: stockLabel(p) }]));
    catSel.clear(); renderCatalog();
}
function catInput() { catQ = (document.getElementById('catSearch') || {}).value || ''; renderCatalog(); }
function renderCatalog() {
    const box = document.getElementById('catList'); if (!box) return;
    const rank = catRankMap(), qn = normSearch(catQ);
    const act = products.filter(p => !p.arch), archN = products.length - act.length;
    if (!archN) catArch = false;
    let arr = (catArch ? products.filter(p => p.arch) : act).sort((a, b) => rank.get(a.id) - rank.get(b.id));
    if (qn) { const toks = qn.split(' '); arr = arr.filter(p => searchScore(p, qn, toks) > 0); }
    const unc = setupMode ? act.filter(p => p.counted !== true).length : 0;
    if (!setupMode) catUncounted = catCounted = false;
    if (catUncounted) arr = arr.filter(p => p.counted !== true);
    if (catCounted) arr = arr.filter(p => p.counted === true);
    const catDone = p => parseFloat(p.price) > 0 && barcodesOf(p).length > 0;
    const todoN = act.filter(p => !catDone(p)).length;
    if (catTodo) arr = arr.filter(p => !catDone(p));
    const noBcN = act.filter(p => !barcodesOf(p).length).length, withBc0 = act.length - noBcN;
    if (!noBcN) catNoBc = false;
    if (catNoBc) arr = arr.filter(p => !barcodesOf(p).length);
    if (!withBc0) catHasBc = false;
    if (catHasBc) arr = arr.filter(p => barcodesOf(p).length);
    const prN = act.filter(p => parseFloat(p.price) > 0).length;
    if (!prN) catPriced = false;
    if (prN === act.length) catUnpriced = false;
    if (catPriced) arr = arr.filter(p => parseFloat(p.price) > 0);
    if (catUnpriced) arr = arr.filter(p => !(parseFloat(p.price) > 0));
    const ownerC = userRole === 'owner', ncN = ownerC ? act.filter(p => !(parseFloat(p.costPrice) > 0)).length : 0;
    if (!ncN) catNoCost = false;
    if (catNoCost) arr = arr.filter(p => !(parseFloat(p.costPrice) > 0));
    const simKey = new Map(), simCnt = new Map(), simPool = new Map();
    (catArch ? products.filter(p => p.arch) : act).forEach(p => { const k = typeof dhNormKey === 'function' ? dhNormKey(p.name) : ''; if (k.length >= 4) (simPool.get(k) || simPool.set(k, []).get(k)).push(p.id); });
    simPool.forEach((ids, k) => { if (ids.length > 1) ids.forEach(id => { simKey.set(id, k); simCnt.set(id, ids.length); }); });
    const simN = simKey.size;
    if (!simN) catSim = false;
    if (catSim) arr = arr.filter(p => simKey.has(p.id));
    const inc = act.filter(p => p.incomplete).length;
    if (!inc) catIncomplete = false;
    if (catIncomplete) arr = arr.filter(p => p.incomplete);
    const withBc = act.filter(p => barcodesOf(p).length).length;
    const sum = document.getElementById('catSum');
    if (sum) {
        const opts = [['nobc', 'بلا باركود', act.length - withBc, catNoBc], ['bc', 'بباركود', withBc, catHasBc], ['npr', 'غير مسعّرة', act.length - prN, catUnpriced], ['pr', 'مسعّرة', prN, catPriced], ...(ownerC ? [['nocost', 'بلا سعر شراء', ncN, catNoCost]] : []), ['sim', 'أسماء متشابهة', simN, catSim], ['todo', 'غير المكتملة', todoN, catTodo]];
        if (inc) opts.push(['inc', 'ناقصة التفاصيل', inc, catIncomplete]);
        if (setupMode) { opts.push(['cnt', 'مجرودة', act.length - unc, catCounted]); opts.push(['unc', 'لم تُجرد', unc, catUncounted]); }
        if (archN) opts.push(['arch', 'الأرشيف', archN, catArch]);
        const on = opts.filter(o => o[3]), lab = on.length ? on[0][1] + (on.length > 1 ? ' +' + (on.length - 1) : '') : 'الكل';
        const rows = opts.filter(o => o[2] > 0 || o[3]).map(o => `<button type="button" class="cat-frow ${o[3] ? 'on' : ''}" onclick="catFToggle('${o[0]}')" aria-pressed="${o[3]}"><u>${o[3] ? '✓' : ''}</u><b>${o[1]}</b><em>${fmtNum(o[2])}</em></button>`).join('');
        sum.innerHTML = `<div class="cat-fwrap"><div class="cat-fline"><button type="button" class="cat-fbtn ${on.length ? 'has' : ''}" onclick="catFOpenToggle()" aria-expanded="${catFOpen}"><b>تصفية</b><em>${lab}</em><i>${catFOpen ? '▴' : '▾'}</i></button>${can('stockEdit') ? `<button type="button" class="cat-fsel ${catSelMode ? 'on' : ''}" onclick="catSelToggleMode()" aria-label="تحديد عدة مواد" title="تحديد عدة مواد لإلغاء اعتمادها أو أرشفتها أو طباعة ملصقاتها">☑️</button>` : ''}</div>`
            + (catFOpen ? `<div class="cat-fpanel">${rows}<div class="cat-ffoot"><button type="button" onclick="catFClear()" ${on.length ? '' : 'disabled'}>مسح الكل</button><button type="button" class="ok" onclick="catFOpenToggle(false)">تم</button></div></div>` : '')
            + `<div class="cat-shown">${fmtNum(arr.length)} مادة معروضة من ${fmtNum(catArch ? archN : act.length)}</div></div>${catSelMode ? catBulkBar(arr) : ''}`;
    }
    const sb = document.getElementById('catSetup');
    if (sb) {
        const own = userRole === 'owner', sw = `<label class="setup-sw ${own ? '' : 'ro'}" title="${own ? 'تشغيل / إيقاف وضع التأسيس' : 'للمدير فقط'}"><input type="checkbox" ${setupMode ? 'checked' : ''} ${own ? '' : 'disabled'} onchange="toggleSetupMode(this.checked)"><i></i></label>`;
        sb.innerHTML = `<div class="setup-bar ${setupMode ? 'on' : 'off'}">${sw}<div class="setup-txt"><b>🧮 وضع التأسيس: ${setupMode ? 'مفعّل' : 'متوقف'}<button type="button" class="setup-i" onclick="catSetupInfo = !catSetupInfo; renderCatalog()" aria-label="تفاصيل">ⓘ</button></b><span ${catSetupInfo ? '' : 'hidden'}>${setupMode ? 'الوارد والبيع والمردود <u>لا تغيّر</u> كمية أي مادة «لم تُجرد». المادة تصير مجرودة أول ما تضبط عددها' + (unc ? '.' : ' — كل المواد انجردت 🎉') : 'كل المواد تتأثر بالوارد والبيع بشكل عادي. شغّله أثناء إدخال أرصدة الصيدلية.'}</span></div></div>`;
    }
    if (catSim) arr = arr.slice().sort((a, b) => (simKey.get(a.id) || '').localeCompare(simKey.get(b.id) || '') || rank.get(a.id) - rank.get(b.id));
    const SHOW = 300, part = arr.slice(0, SHOW);
    box.innerHTML = part.map(p => {
        const n = barcodesOf(p).length, meta = [p.brand, fixMetaOrder(p.meta || '')].filter(Boolean).join(' · ');
        const on = catSel.has(p.id);
        return `<div class="cat-row ${on ? 'sel' : ''}">${catSelMode ? `<button type="button" class="cat-n cat-pick ${on ? 'on' : ''}" onclick="catSelToggle(${p.id})" aria-pressed="${on}" aria-label="تحديد">${on ? '✓' : rank.get(p.id)}</button>` : `<span class="cat-n">${rank.get(p.id)}</span>`}
            <div class="cat-main" onclick="catPrice(${p.id})"><b dir="ltr">${dispNameHtml(p)}</b>${catSim && simCnt.get(p.id) ? `<span class="cat-uncT" style="background:#fef3c7;color:#92400e">تشابه: ${simCnt.get(p.id)}</span>` : ''}${p.incomplete ? '<span class="cat-uncT" style="background:#e0e7ff;color:#3730a3" title="أُضيفت من الوارد بدون تفاصيل">ناقصة</span>' : ''}${setupMode && p.counted !== true ? `<span class="cat-uncT" onclick="event.stopPropagation();catConfirm(${p.id})" title="اضغط لاعتماد الرصيد الحالي كمجرود">لم تُجرد ✓</span>` : ''}${setupMode && p.counted === true && can('stockEdit') ? `<span class="cat-uncT cat-doneT" onclick="event.stopPropagation();catUnconfirm(${p.id})" title="اضغط للتراجع عن اعتماد الرصيد">✓ مجرودة</span>` : ''}<small dir="ltr">${escapeHtml(meta) || '—'}</small></div>
            <button type="button" class="cat-btn cat-merge" onclick="catMergeStart(${p.id})" title="ضم لمادة أخرى">⇄<small>ضم</small></button>
            ${p.arch ? `<button type="button" class="cat-btn cat-arch on" onclick="catArchiveOne(${p.id}, false)" title="استرجاع من الأرشيف">↩<small>استرجاع</small></button>` : `<button type="button" class="cat-btn cat-arch" onclick="catArchiveOne(${p.id}, true)" title="أرشفة: إخراج المادة من السجل">🗄️<small>أرشفة</small></button>`}
            <button type="button" class="cat-btn cat-bc ${n ? 'has' : 'none'}" onclick="catBarcode(${p.id})" title="${n ? n + ' باركود' : 'بلا باركود'}">▦<small>${n ? n : 'ربط'}</small></button>
            <div class="cat-sub">
                <div class="cat-qty"><button type="button" onclick="catQty(${p.id},-1)" aria-label="نقص">−</button><input type="number" inputmode="numeric" min="0" id="cq${p.id}" value="${parseInt(p.qty) || 0}" onchange="catQtySet(${p.id},this.value)" onfocus="this.select()"><button type="button" onclick="catQty(${p.id},1)" aria-label="زيادة">+</button>${hasRetail(p) ? `<button type="button" class="cat-parts ${(parseInt(p.loose) || 0) > 0 ? 'on' : ''}" onclick="openCountDialog(${p.id})" title="تعديل العلب والأجزاء">🧩 ${parseInt(p.loose) || 0}</button>` : ''}</div>
                <button type="button" class="cat-price ${parseFloat(p.price) > 0 ? '' : 'none'}" onclick="catPrice(${p.id})">💲 ${parseFloat(p.price) > 0 ? fmtNum(p.price) : 'بلا سعر'} <small>تسعير</small></button>
            </div></div>`;
    }).join('') || '<div class="bill-none">لا توجد مواد مطابقة.</div>';
    if (catQ.trim()) box.insertAdjacentHTML('beforeend', `<button type="button" class="cat-add ${arr.length ? '' : 'big'}" onclick="catPrice(0, catQ.trim())">➕ إضافة «${escapeHtml(catQ.trim())}» كمادة جديدة</button>`);
    if (arr.length > SHOW) box.insertAdjacentHTML('beforeend', `<div class="bill-none">يظهر أول ${SHOW} من ${fmtNum(arr.length)} — استعمل البحث لتضييق القائمة.</div>`);
}

// ---------- الباركود ----------
async function catAddCode(p, code) {
    const c = cleanBarcode(code); if (!c) return;
    const dup = findByBarcode(c);
    if (dup && dup.id !== p.id) { Swal.fire({ icon: 'warning', title: 'الباركود مستعمل', html: `هذا الباركود مسجّل للمادة: <b dir="ltr">${escapeHtml(dup.name)}</b><br>إن كانت نفس المادة فاستعمل زر «ضم».`, confirmButtonColor: '#0f1c38' }); return; }
    const old = { barcodes: p.barcodes, barcode: p.barcode };
    const list = barcodesOf(p); if (!list.includes(c)) list.push(c);
    p.barcodes = list; p.barcode = list[0];
    renderCatalog();
    const ok = await saveProductsDelta([{ p, dq: 0, dl: 0 }]);
    if (!ok) { p.barcodes = old.barcodes; p.barcode = old.barcode; renderCatalog(); return; }
    logAction('edit', p, [{ f: 'باركود', from: '', to: c }]);
    renderCatalog();
    Swal.fire({ icon: 'success', title: 'رُبط الباركود', toast: true, position: 'bottom', showConfirmButton: false, timer: 1800 });
}
function catScan(id) { const p = products.find(x => x.id === id); if (p) openBarcodeScanner(code => catAddCode(p, code)); }
async function catBarcode(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    const list = barcodesOf(p);
    if (!list.length) { catScan(id); return; }
    const r = await Swal.fire({ title: 'باركودات المادة', showCancelButton: true, showDenyButton: true, confirmButtonText: '📷 إضافة باركود', denyButtonText: '🗑 حذف الباركودات', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38',
        html: `<div class="sw-form"><div class="sw-info" dir="ltr"><b>${escapeHtml(p.name)}</b></div>${list.map(b => `<div class="sw-info" dir="ltr">▦ ${escapeHtml(b)}</div>`).join('')}</div>` });
    if (r.isConfirmed) catScan(id);
    else if (r.isDenied) {
        if (!(await askSure('حذف باركودات المادة؟', p.name, 'حذف'))) return;
        const old = { barcodes: p.barcodes, barcode: p.barcode }; p.barcodes = []; p.barcode = '';
        renderCatalog();
        if (!(await saveProductsDelta([{ p, dq: 0, dl: 0 }]))) { p.barcodes = old.barcodes; p.barcode = old.barcode; renderCatalog(); return; }
        logAction('edit', p, [{ f: 'باركود', from: list.join(' | '), to: '' }]); renderCatalog();
    }
}

// ---------- الضم ----------
let catSrc = 0;
function catMergeStart(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    catSrc = id;
    Swal.fire({
        title: 'ضم «' + escapeHtml(p.name) + '» إلى مادة أخرى', showConfirmButton: false, showCancelButton: true, cancelButtonText: 'إلغاء', width: 'min(94vw, 480px)',
        customClass: { popup: 'bcp-popup', title: 'bcp-title', cancelButton: 'bcp-cancel' },
        html: `<div class="bcp-search"><span>🔍</span><input id="catMgSearch" placeholder="اكتب اسم المادة التي تريد الضم إليها..." autocomplete="off"></div>
            <div id="catMgRes" class="bcp-res"><div class="bcp-hint">ابحث عن المادة المطابقة. ستنتقل كمية وسجلات هذه المادة إليها ثم تُحذف هذه.</div></div>`,
        didOpen: () => {
            const inp = document.getElementById('catMgSearch'), res = document.getElementById('catMgRes'); if (!inp) return; inp.focus();
            inp.addEventListener('input', () => {
                const qn = normSearch(inp.value); if (!qn) { res.innerHTML = '<div class="bcp-hint">ابحث عن المادة المطابقة.</div>'; return; }
                const toks = qn.split(' ');
                const list = products.filter(x => x.id !== catSrc).map(x => [x, searchScore(x, qn, toks)]).filter(x => x[1] > 0).sort((a, b) => b[1] - a[1]).slice(0, 8).map(x => x[0]);
                res.innerHTML = list.length ? list.map(x => bcpRowHtml(x).replace(`attachBarcodePick(${x.id})`, `catMergeConfirm(${x.id})`).replace('>ربط<', '>ضم<')).join('') : '<div class="bcp-hint">لا توجد نتائج</div>';
            });
        }
    });
}
async function catMergeConfirm(dstId) {
    try { Swal.close(); } catch (e) { /* تجاهل */ }
    const s = products.find(x => x.id === catSrc), d = products.find(x => x.id === dstId); if (!s || !d || s.id === d.id) return;
    if (!writesAllowed()) return;
    const refs = (puAll || []).filter(r => (r.items || []).some(l => l.pid === s.id)).length + (lgAll || []).filter(e => (e.items || []).some(l => l.pid === s.id)).length + (billAll || []).filter(b => (b.items || []).some(l => l.pid === s.id)).length;
    const c = await Swal.fire({ icon: 'warning', title: 'تأكيد الضم', showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، ضمّ', cancelButtonText: 'إلغاء',
        html: `<div class="sw-form"><div class="sw-info" dir="ltr"><small>تُحذف:</small><br><b>${escapeHtml(s.name)}</b><br>الكمية ${stockLabel(s)}</div><div class="sw-info" dir="ltr"><small>وتبقى (تستلم الكمية والباركودات):</small><br><b>${escapeHtml(d.name)}</b><br>الكمية ${stockLabel(d)}</div><div class="sw-info"><small>الاسم الذي يُحفظ في المخزن:</small>
            <label class="cn-sw"><input type="radio" name="catKeep" value="dst" checked><span dir="ltr">${escapeHtml(d.name)}</span></label>
            <label class="cn-sw"><input type="radio" name="catKeep" value="src"><span dir="ltr">${escapeHtml(s.name)}</span></label></div>
            <small>ينتقل إلى المادة الباقية: الكمية، الباركودات، تواريخ الانتهاء، وسجلاتها (${refs} سجل وارد/مردود/فاتورة). تُحفظ المادة المحذوفة في سلة المحذوفات 30 يوماً.</small></div>`,
        preConfirm: () => { const r = document.querySelector('input[name=catKeep]:checked'); return r ? r.value : 'dst'; } });
    if (!c.isConfirmed) return;
    if (c.value === 'src') await catMerge(d, s); else await catMerge(s, d);
}
async function catMerge(s, d, quiet) {
    const snap = JSON.stringify(d), dq = parseInt(s.qty) || 0, dl = parseInt(s.loose) || 0;
    const exp0 = getProductExpiryDates(d), expAdd = getProductExpiryDates(s).filter(e => !exp0.includes(e));
    // السجلات المحمّلة هي ما يُعاد ربطه: نتأكد من تحميل الوارد والمردود والفواتير قبل الضم حتى لا يبقى سجل مرتبطاً بمادة محذوفة
    try { if (typeof puLoad === 'function' && !(puAll || []).length) await puLoad(); } catch (e) { /* تجاهل */ }
    try { if (typeof lgLoad === 'function' && !(lgAll || []).length) await lgLoad(); } catch (e) { /* تجاهل */ }
    try { if (typeof invDbLoad === 'function' && !(billAll || []).length) await invDbLoad(); } catch (e) { /* تجاهل */ }
    try {
        // 1) المادة الباقية تستلم ما عند المحذوفة
        d.qty = (parseInt(d.qty) || 0) + dq; if (dl || d.loose !== undefined) d.loose = (parseInt(d.loose) || 0) + dl;
        const bc = barcodesOf(d); barcodesOf(s).forEach(b => { if (!bc.includes(b)) bc.push(b); }); d.barcodes = bc; d.barcode = bc[0] || '';
        if (expAdd.length) { d.expiryDates = exp0.concat(expAdd).sort(); d.expiryDate = d.expiryDates[0] || ''; }
        const kw = new Set(String(d.keywords || '').split(/[,،\s]+/).filter(Boolean)); [s.name, s.keywords].forEach(t => String(t || '').split(/[,،]+/).map(x => x.trim()).filter(Boolean).forEach(x => kw.add(x))); d.keywords = [...kw].join(', ');
        ['img', 'activeIngredient', 'details', 'brand', 'meta', 'link', 'links', 'subGid'].forEach(k => { if (!d[k] && s[k]) d[k] = s[k]; });   // المرافقة ومجموعة البدائل تنتقلان إن لم تكن للباقية
        if (d.link && d.link.pid === s.id) d.link = null;   // مرافقة المادة المحذوفة هي الباقية نفسها
        if (Array.isArray(d.links)) { d.links = d.links.filter(x => x && x.pid !== d.id && x.pid !== s.id); d.link = d.links[0] || null; }
        if (!(parseFloat(d.price) > 0) && parseFloat(s.price) > 0) d.price = s.price;
        if (!(parseFloat(d.costPrice) > 0) && parseFloat(s.costPrice) > 0) d.costPrice = s.costPrice;
        const sl = s.lastPurchase, dlp = d.lastPurchase; if (sl && (!dlp || String(sl.date || '') > String(dlp.date || ''))) d.lastPurchase = sl;
        const entry = { p: d, dq, dl, expChanged: !!expAdd.length, expAdd, expRemove: [], cost: d.costPrice, lastSet: true, last: d.lastPurchase || null };
        if (!(await saveProductsDelta([entry]))) { Object.assign(d, JSON.parse(snap)); return; }
        // مواد أخرى مرتبطة بالمحذوفة كمادة مرافقة: يُعاد توجيه ربطها للباقية (وإلا يضيع الربط بصمت)
        const lkRe = products.filter(x => x.id !== d.id && ((x.link && x.link.pid === s.id) || (Array.isArray(x.links) && x.links.some(l => l && l.pid === s.id))));
        if (lkRe.length) { lkRe.forEach(x => { if (Array.isArray(x.links)) { const seen = new Set(); x.links = x.links.map(l => l && l.pid === s.id ? { pid: d.id, qty: l.qty } : l).filter(l => l && !seen.has(l.pid) && seen.add(l.pid)); x.link = x.links[0] || null; } else x.link = { pid: d.id, qty: x.link.qty }; }); await saveProductsDelta(lkRe.map(x => ({ p: x, dq: 0, dl: 0 }))); }
        // 2) إعادة ربط السجلات
        const re = l => { if (l && l.pid === s.id) { l.pid = d.id; return true; } return false; };
        for (const r of (puAll || []).slice()) { let ch = false; (r.items || []).forEach(l => { if (re(l)) ch = true; }); if (ch) await puSaveRecord(r); }
        for (const e of (lgAll || []).slice()) { let ch = false; (e.items || []).forEach(l => { if (re(l)) ch = true; }); if (ch) await lgSave(e); }
        for (const b of (billAll || []).slice()) { let ch = false; (b.items || []).forEach(l => { if (re(l)) ch = true; }); if (ch) await saveInvoiceRecord(b); }
        try { if (typeof cnRepoint === 'function') cnRepoint(s.id, d.id); } catch (e) { /* تجاهل */ }   // قوائم الجرد أيضاً
        try { if (typeof lgAliasAdd === 'function') await lgAliasAdd(s.id, d.id); } catch (e) { /* تجاهل */ }   // جدول الربط: يغطي ما لم يُحمَّل على هذا الجهاز من فواتير ووارد
        // 3) حذف المادة القديمة إلى السلة
        await moveToTrash(s); logAction('delete', s, [{ f: 'ضم إلى', from: s.name, to: d.name }]);
        products = products.filter(x => x.id !== s.id); saveLocal();
        if (isFirebaseReady && currentUser) { const delB = db.batch(); delB.delete(db.collection('pharmacy_products').doc(String(s.id))); delB.delete(db.collection('pharmacy_stock').doc(String(s.id))); if (costSplitOn) delB.delete(db.collection('pharmacy_cost').doc(String(s.id))); await fsCommit(delB); }
        logAction('edit', d, [{ f: 'ضم مادة', from: s.name, to: d.name }]);
        try { if (typeof currentOpenId !== 'undefined' && currentOpenId === s.id) closeSheet(); } catch (e) { /* تجاهل */ }
        renderAll(); renderCatalog();
        if (quiet) return true;
        Swal.fire({ icon: 'success', title: 'تم الضم', text: 'صارت الكمية في «' + d.name + '»: ' + stockLabel(d), confirmButtonColor: '#0f1c38' });
    } catch (e) {
        Swal.fire({ icon: 'error', title: 'تعذر إكمال الضم', text: (e && e.message) || String(e), confirmButtonColor: '#0f1c38' });
        return false;
    }
    return true;
}
function openCatalog() { shLeave('view'); showView('catalog'); try { plClose(); } catch (e) { /* تجاهل */ } }

// ---------- صورة المادة من نافذة التفاصيل: لا صورة = إضافة، وجود صورة = عرض مع تبديل ----------
function sheetImgTap(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    if (p.img && String(p.img).trim()) zoomImage(p.img, id); else sheetImgPick(id);
}
function sheetImgPick(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    Swal.fire({
        title: 'صورة المادة', text: p.name,
        showDenyButton: true, showCancelButton: true,
        confirmButtonText: 'اختيار من الجهاز', denyButtonText: 'بحث عن صورة في الإنترنت', cancelButtonText: 'إلغاء',
        confirmButtonColor: '#0f1c38', denyButtonColor: '#a85d08', reverseButtons: true
    }).then(r => {
        if (r.isConfirmed) sheetImgFile(id);
        else if (r.isDenied) sheetImgWeb(id);
    });
}
// بحث صور Google باسم المادة والشركة؛ تُحفظ الصورة من المتصفح ثم تُختار من الجهاز
function sheetImgWeb(id) {
    const p = products.find(x => x.id === id); if (!p) return;
    const q = [p.brand, p.name, (typeof packLine === 'function' ? packLine(p) : p.meta)].filter(Boolean).join(' ').replace(/\|/g, ' ').replace(/\s+/g, ' ').trim();
    const url = 'https://www.google.com/search?tbm=isch&q=' + encodeURIComponent(q);
    try { window.open(url, '_blank'); } catch (e) { location.href = url; }
    Swal.fire({ icon: 'info', title: 'بعد حفظ الصورة', html: 'اضغط مطولاً على الصورة في المتصفح واختر «تنزيل الصورة»، ثم ارجع هنا واضغط «اختيار الصورة».', confirmButtonText: 'اختيار الصورة', showCancelButton: true, cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' })
        .then(r => { if (r.isConfirmed) sheetImgFile(id); });
}
// صورة الصنف داخل نافذة التعديل: نفس الخيارين (الجهاز / البحث في الإنترنت) بالاعتماد على حقول النموذج الحالية
async function formImgPick() {
    const r = await Swal.fire({
        title: 'صورة الصنف', showDenyButton: true, showCancelButton: true,
        confirmButtonText: 'اختيار من الجهاز', denyButtonText: 'بحث عن صورة في الإنترنت', cancelButtonText: 'إلغاء',
        confirmButtonColor: '#0f1c38', denyButtonColor: '#a85d08', reverseButtons: true
    });
    if (r.isConfirmed) { document.getElementById('fImgFile').click(); return; }
    if (!r.isDenied) return;
    const v = id => { const e = document.getElementById(id); return e ? String(e.value || '').trim() : ''; };
    const fe = document.getElementById('fForm'); let form = '';
    if (fe && fe.value && fe.selectedOptions && fe.selectedOptions[0]) { const t = fe.selectedOptions[0].text; if (!/تلقائي|Other/i.test(t)) form = t; }
    const q = [v('fBrand'), v('fName'), v('fMeta'), form].filter(Boolean).join(' ').replace(/\|/g, ' ').replace(/\s+/g, ' ').trim();
    if (!q) { Swal.fire({ icon: 'info', title: 'اكتب اسم الصنف أولاً', text: 'يعتمد البحث على اسم الصنف والشركة والعبوة.', confirmButtonColor: '#0f1c38' }); return; }
    const url = 'https://www.google.com/search?tbm=isch&q=' + encodeURIComponent(q);
    try { const w = window.open(url, '_blank'); if (!w) location.href = url; } catch (e) { location.href = url; }
    const r2 = await Swal.fire({ icon: 'info', title: 'بعد حفظ الصورة', html: 'اضغط مطولاً على الصورة في المتصفح واختر «تنزيل الصورة»، ثم ارجع هنا واضغط «اختيار الصورة».', confirmButtonText: 'اختيار الصورة', showCancelButton: true, cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
    if (r2.isConfirmed) document.getElementById('fImgFile').click();
}
function sheetImgFile(id) {
    const inp = document.getElementById('quickImgInput'); if (!inp) return;
    inp.value = ''; inp.onchange = () => { const f = inp.files && inp.files[0]; if (f) quickImgUpload(id, f); };
    inp.click();
}
async function sheetImgDelete(id) {
    const p = products.find(x => x.id === id); if (!p || !p.img) return;
    if (!writesAllowed()) return;
    if (!(await askSure('حذف صورة المادة؟', 'ستُزال الصورة من «' + p.name + '» ويمكنك إضافة غيرها لاحقاً.', 'نعم، احذف'))) return;
    document.getElementById('zoomModal').style.display = 'none';
    const old = p.img; p.img = '';
    logAction('edit', p, [{ f: 'الصورة', from: old, to: '' }]);
    renderAll(); if (typeof dhImgDone === 'function') dhImgDone(p.id);   // تظهر النتيجة فوراً ثم تُزامَن بالخلفية
    if (typeof currentOpenId !== 'undefined' && currentOpenId === id) { try { openSheet(id); } catch (e) { /* تجاهل */ } }   // معاينة المادة المفتوحة
    if (!(await saveProductsDelta([{ p, dq: 0, dl: 0 }]))) {
        p.img = old; renderAll(); if (typeof dhImgDone === 'function') dhImgDone(p.id);
        if (typeof currentOpenId !== 'undefined' && currentOpenId === id) { try { openSheet(id); } catch (e) { /* تجاهل */ } }
        Swal.fire({ icon: 'error', title: 'تعذر حذف الصورة', text: 'أُعيدت الصورة.', confirmButtonColor: '#0f1c38' });
    }
}
async function quickImgUpload(id, file) {
    const p = products.find(x => x.id === id); if (!p) return;
    if (!file.type.startsWith('image/')) { Swal.fire({ icon: 'warning', title: 'صيغة غير مدعومة', text: 'اختر صورة صحيحة.', confirmButtonColor: '#0f1c38' }); return; }
    if (!writesAllowed()) return;
    let token = localStorage.getItem('diwan_gh_token');
    if (!token) {
        const r = await Swal.fire({ title: 'مفتاح GitHub (لأول مرة فقط)', text: 'الصق المفتاح (يبدأ بـ ghp_) لحفظه في جهازك ورفع الصور:', input: 'text', inputPlaceholder: 'ghp_...', showCancelButton: true, confirmButtonText: 'حفظ ومتابعة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
        if (!r.isConfirmed || !String(r.value || '').trim()) return;
        token = r.value.trim(); localStorage.setItem('diwan_gh_token', token);
    }
    document.getElementById('zoomModal').style.display = 'none';
    const h = Prog.start('رفع صورة المادة', { text: 'قراءة الصورة...', indeterminate: false });
    try {
        const dataUrl = await new Promise((res, rej) => { const fr = new FileReader(); fr.onerror = () => rej(new Error('تعذر قراءة الصورة')); fr.onload = () => res(fr.result); fr.readAsDataURL(file); });
        h.set(10, 'تصغير الصورة...');
        const b64 = await new Promise((res, rej) => {
            const im = new Image(); im.onerror = () => rej(new Error('الصورة غير صالحة'));
            im.onload = () => { const cv = document.createElement('canvas'), max = 600; let w = im.width, h = im.height; if (w > h && w > max) { h *= max / w; w = max; } else if (h > max) { w *= max / h; h = max; } cv.width = w; cv.height = h; const cx = cv.getContext('2d'); cx.fillStyle = '#ffffff'; cx.fillRect(0, 0, w, h); cx.drawImage(im, 0, 0, w, h); res(cv.toDataURL('image/jpeg', 0.82).split(',')[1]); };
            im.src = dataUrl;
        });
        const fileName = 'med_' + Date.now() + '.jpg', path = 'images/' + fileName, url = ImgStore.RAW + path;
        // نحفظ الصورة على الجهاز فوراً (تظهر مباشرة وبدون نت)، ثم تُرفع إلى GitHub بالخلفية مع إعادة المحاولة
        h.set(40, 'حفظ الصورة على الجهاز...');
        const blob = await (await fetch('data:image/jpeg;base64,' + b64)).blob();
        await ImgStore.localPut(url, blob);
        h.set(70, 'حفظ رابط الصورة في المادة...');
        await ImgStore.enqueue(path, b64);   // طابور الرفع محلي (فوري)
        const old = p.img; p.img = url;
        logAction('edit', p, [{ f: 'الصورة', from: old || '', to: p.img }]);
        const viaHub = typeof dhImgDone === 'function' && dhImgDone(p.id);
        renderAll(); if (!viaHub) { try { openSheet(p.id); } catch (e) { /* تجاهل */ } }   // تظهر الصورة فوراً من ذاكرة الجهاز دون انتظار السحابة
        h.ok(old ? 'تم تبديل الصورة' : 'تمت إضافة الصورة');
        saveProductsDelta([{ p, dq: 0, dl: 0 }]).then(ok => {   // الحفظ في السحابة بالخلفية؛ عند الفشل نرجع الصورة السابقة
            if (ok === false) { p.img = old; try { saveLocal(); } catch (e) { /* تجاهل */ } renderAll(); if (!viaHub) { try { openSheet(p.id); } catch (e) { /* تجاهل */ } } try { Swal.fire({ icon: 'warning', title: 'لم يُحفظ رابط الصورة', text: 'أُعيدت الصورة السابقة. جرّب مرة ثانية.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); } catch (e) { /* تجاهل */ } }
        }).catch(() => { /* أخطاء السحابة تُعرض من دالة الحفظ نفسها */ });
    } catch (e) { h.fail('تعذر رفع الصورة', (e && e.message) || String(e)); }
}


// ---------- الكمية السريعة ----------
const catQStart = {}, catQTimer = {};
function catQtyShow(p) { const el = document.getElementById('cq' + p.id); if (el) el.value = parseInt(p.qty) || 0; }
function catQtyApply(p, to) {
    if (!writesAllowed()) { catQtyShow(p); return; }
    if (catQStart[p.id] === undefined) catQStart[p.id] = parseInt(p.qty) || 0;
    p.qty = Math.max(0, parseInt(to) || 0); catQtyShow(p);
    clearTimeout(catQTimer[p.id]); catQTimer[p.id] = setTimeout(() => catQtyFlush(p.id), 800);   // نجمع الضغطات المتتالية بكتابة واحدة
}
function catQty(id, d) { const p = products.find(x => x.id === id); if (p) catQtyApply(p, (parseInt(p.qty) || 0) + d); }
function catQtySet(id, v) { const p = products.find(x => x.id === id); if (p) catQtyApply(p, v); }
// كتابة الكميات المعلّقة (الضغطات المجمّعة) فوراً عند إخفاء الصفحة أو إغلاقها
function catQtyFlushAll() { Object.keys(catQStart).forEach(id => { clearTimeout(catQTimer[id]); catQtyFlush(+id); }); }
window.addEventListener('pagehide', catQtyFlushAll);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') catQtyFlushAll(); });
async function catQtyFlush(id) {
    const p = products.find(x => x.id === id), from = catQStart[id]; delete catQStart[id];
    if (!p || from === undefined) return;
    const to = parseInt(p.qty) || 0; if (from === to) return;
    const ok = await saveProductsDelta([{ p, dq: to - from, dl: 0, mark: true }]);
    if (!ok) { p.qty = from; catQtyShow(p); return; }
    logAction('qty', p, [{ f: 'الكمية', from: String(from), to: String(to) }]);
}

// ---------- نافذة التسعير السريع / إضافة مادة جديدة ----------
function catPriceHtml(p, isNew, pre) {
    const preBc = pre && typeof pre === 'object' ? String(pre.bc || '') : (pre && /^\d{6,}$/.test(pre) ? pre : ''), preName = pre && typeof pre === 'object' ? String(pre.name || '') : (pre && !preBc ? pre : '');
    const q = id => document.getElementById(id);
    const sub = (!isNew && p && subCountOf(p)) ? p : null;
    const types = subTypes.slice(); if (sub && sub.subType && !types.includes(sub.subType)) types.push(sub.subType);
    const pm = (p && p.pricing) || 'manual';
    return `<div class="qp"><div class="fm-tabs"><button type="button" class="on">سريع</button><button type="button" onclick="catGoDetailed()">مفصل</button></div>
        <div class="qf"><span>اسم الدواء</span><input id="qpName" class="qin ltr" dir="ltr" value="${escapeHtml((p && p.name) || preName)}" placeholder="مثال: Panadol 500mg tablet"></div>
        <div class="qg2 qrow">
            <div class="qf"><span>العدد (عبوات)</span><div class="qstep"><button type="button" id="qpMinus">−</button><input id="qpQty" type="number" inputmode="numeric" min="0" value="${p ? (parseInt(p.qty) || 0) : 0}" onfocus="this.select()"><button type="button" id="qpPlus">+</button></div></div>
            <div class="qf"><span>الباركود</span><div class="qbc"><input id="qpBc" class="qin ltr" dir="ltr" inputmode="numeric" value="${escapeHtml(p ? (barcodesOf(p)[0] || '') : preBc)}" placeholder="اكتب أو امسح"><button type="button" id="qpScan" aria-label="مسح">▦</button></div></div>
        </div>
        <div class="qsep"></div>
        <div class="qf qrow"><span>طريقة التسعير</span><select id="qpMode" class="qin"><option value="manual">تسعيرة وزارة الصحة (الملصق)</option><option value="free">يدوي</option><option value="syndicate">حسب كتاب النقابة (سعر المذخر + نسبة)</option><option value="percent">بنسبة مئوية أدخلها أنا</option></select></div>
        <div class="qg2 qrow">
            <div class="qf"><span>سعر الشراء (د.ع)</span><input id="qpCost" type="number" inputmode="decimal" min="0" class="qin ltr" dir="ltr" value="${p && p.costPrice ? p.costPrice : ''}"></div>
            <div class="qf"><span>سعر البيع (د.ع)</span><input id="qpPrice" type="number" inputmode="decimal" min="0" class="qin ltr" dir="ltr" value="${p && p.price ? p.price : ''}"></div>
        </div>
        <div class="qf qrow" id="qpMkW"><span>نسبة الإضافة على سعر الشراء (%)</span><input id="qpMk" type="number" inputmode="decimal" min="0" step="any" class="qin ltr" dir="ltr" value="${p && p.markupPct != null ? p.markupPct : ''}"></div>
        <div class="qnote" id="qpHint"></div>
        <div class="qsec"><h4>🧩 البيع بالتجزئة (اختياري)</h4>
            <div class="qg3">
                <div class="qf"><span>عدد الأجزاء</span><input id="qpSc" type="number" inputmode="numeric" min="0" class="qin ltr" dir="ltr" value="${sub ? subCountOf(sub) : ''}"></div>
                <div class="qf"><span>حجم الجزء</span><input id="qpSt" class="qin ltr" dir="ltr" inputmode="numeric" autocomplete="off" placeholder="تلقائي" value="${sub && sub.subType ? escapeHtml(sub.subType) : ''}"></div>
                <div class="qf"><span>سعر الجزء</span><input id="qpSp" type="number" inputmode="decimal" min="0" class="qin ltr" dir="ltr" value="${sub && sub.subPrice ? sub.subPrice : ''}" data-manual="${sub && sub.subPrice && (Math.round((parseFloat(sub.price) || 0) / subCountOf(sub)) !== (parseFloat(sub.subPrice) || 0) && subPriceCalc(sub.price, subCountOf(sub)) !== (parseFloat(sub.subPrice) || 0)) ? 1 : ''}"></div>
            </div>
            <div class="qf qrow"><span>أجزاء مفتوحة من عبوة (تتحول لعلب إذا زادت عن عدد الأجزاء)</span><input id="qpLoose" type="number" inputmode="numeric" min="0" class="qin ltr" dir="ltr" value="${p ? (parseInt(p.loose) || 0) : 0}"></div>
        </div>
        <div class="qf qrow" id="qpBtW"><span>الدفعات (تاريخ النفاذ + العدد) — اختياري، يُحسب العدد الكلي منها</span><small class="qp-bt-hint">اترك «سعر هذه الدفعة» فارغاً لتُباع بسعر المادة أعلاه. اكتبه فقط إذا كان سعر ملصق هذه الدفعة مختلفاً.</small><div id="qpBt"></div><button type="button" class="qp-addbt" id="qpBtAdd">＋ إضافة دفعة</button></div>
    </div>`;
}
function catPriceWire(p) {
    const $ = id => document.getElementById(id), mode = $('qpMode');
    mode.value = (p && p.pricing) || 'manual';
    const refresh = (fromUser) => {
        const m = mode.value, cost = $('qpCost').value, mk = $('qpMk').value;
        $('qpMkW').style.display = m === 'percent' ? '' : 'none';
        $('qpPrice').readOnly = m === 'syndicate' || m === 'percent';
        if (m === 'syndicate') { { const r = syndCalc(cost); $('qpHint').innerHTML = r ? `سعر المذخر ${fmtNum(cost)} ≈ $${r.usd.toFixed(2)} ← نسبة ${r.pct}% ← ${fmtNum(r.price)} د.ع · ${escapeHtml(syndBookText())} · الصرف ${fmtNum(pricingCfg.rate)}` : 'أدخل سعر الشراء (سعر المذخر) ليُحسب السعر تلقائياً.'; } if (Number(cost) > 0) $('qpPrice').value = syndPrice(cost); }
        else if (m === 'percent') { $('qpHint').innerHTML = markupHintHtml(cost, mk).replace(/<\/?b>/g, ''); if (Number(cost) > 0 && mk !== '' && Number(mk) >= 0) $('qpPrice').value = markupCalc(cost, mk); }
        else $('qpHint').textContent = m === 'free' ? 'اكتب سعر البيع.' : 'اكتب السعر المطبوع على ملصق الوزارة.';
        const sc = parseInt($('qpSc').value) || 0, sp = $('qpSp'), price = parseFloat($('qpPrice').value) || 0;
        if (sp.dataset.manual !== '1') sp.value = sc > 1 && price > 0 ? subPriceCalc(price, sc) : '';
    };
    ['qpMode', 'qpCost', 'qpMk', 'qpPrice', 'qpSc'].forEach(id => $(id).addEventListener('input', refresh));
    { const qm = () => p ? p.meta : ((document.getElementById('fMeta') || {}).value || ''); const qs = $('qpSt'); if (qs) qs.dataset.manual = (p && subCountOf(p) && p.subType) ? '1' : ''; $('qpSc').addEventListener('input', () => qpAutoSize(qm())); qpAutoSize(qm()); }
    mode.addEventListener('change', refresh);
    $('qpSp').addEventListener('input', () => { $('qpSp').dataset.manual = '1'; });
    const qq = $('qpQty'); if (qq) { $('qpMinus').addEventListener('click', () => { qq.value = Math.max(0, (parseInt(qq.value) || 0) - 1); }); $('qpPlus').addEventListener('click', () => { qq.value = (parseInt(qq.value) || 0) + 1; }); }
    if ($('qpScan')) $('qpScan').addEventListener('click', () => openBarcodeScanner(code => { const c = cleanBarcode(code); if ($('qpBc')) $('qpBc').value = c; }));
    if ($('qpBtAdd')) {
        const box = $('qpBt'), qq2 = $('qpQty');
        const sum = () => { const rows = [...box.querySelectorAll('.qp-bt')]; const tot = rows.reduce((s, r) => s + (parseInt(r.querySelector('.qb-q').value) || 0), 0); if (rows.length) { qq2.value = tot; qq2.readOnly = true; $('qpMinus').disabled = $('qpPlus').disabled = true; } else { qq2.readOnly = false; $('qpMinus').disabled = $('qpPlus').disabled = false; } };
        const add = (e0, q0, p0) => {
            if (typeof e0 !== 'string') e0 = '';
            const r = document.createElement('div'); r.className = 'qp-bt';
            r.innerHTML = '<div class="qb-r1"><input type="month" class="qin ltr qb-e" dir="ltr" aria-label="تاريخ النفاذ"><input type="number" inputmode="numeric" min="0" class="qin ltr qb-q" dir="ltr" placeholder="العدد" aria-label="عدد الدفعة"><button type="button" class="qb-x" aria-label="حذف الدفعة">✕</button></div><label class="qb-r2"><span>سعر هذه الدفعة (اختياري)</span><input type="number" inputmode="numeric" min="0" class="qin ltr qb-p" dir="ltr" placeholder="مثال: 13750" aria-label="سعر بيع هذه الدفعة (اختياري)"></label>';
            r.querySelector('.qb-q').addEventListener('input', sum);
            const x = r.querySelector('.qb-x'); let armed = 0;
            x.addEventListener('click', () => { if (armed) { r.remove(); sum(); } else { armed = 1; x.classList.add('sure'); x.textContent = 'تأكيد'; setTimeout(() => { armed = 0; x.classList.remove('sure'); x.textContent = '✕'; }, 3000); } });
            box.appendChild(r);
            if (e0) r.querySelector('.qb-e').value = e0;
            if (q0 > 0) r.querySelector('.qb-q').value = q0;
            if (p0 > 0) r.querySelector('.qb-p').value = p0;
            sum(); if (q0 === undefined) r.querySelector('.qb-e').focus();
        };
        $('qpBtAdd').addEventListener('click', () => add());
        // مادة موجودة: نعرض دفعاتها الحالية للتعديل (إن كانت قابلة للعرض بلا فقدان: بدون أجزاء مفتوحة موزعة ولا تواريخ قديمة غير موزعة)
        if (p) {
            let init = []; try { const L = getBatches(p); if (!L.some(b => b.legacy || (parseInt(b.l) || 0) > 0)) { init = L.filter(b => (parseInt(b.q) || 0) > 0).map(b => ({ e: b.e || '', q: parseInt(b.q) || 0, pr: b.pr || 0 })); const have = new Set(init.map(b => b.e)); const dd = (p.bt ? btDateOnly(p) : ((parseInt(p.qty) || 0) > 0 ? [] : getProductExpiryDates(p))); dd.forEach(d => { if (!have.has(d)) init.push({ e: d, q: 0, pr: 0 }); }); } } catch (e) { init = []; }
            // دفعات فيها أجزاء مفتوحة أو تواريخ غير موزعة لا تُعرض كصفوف قابلة للتعديل هنا: نعرضها للقراءة فقط بدل إخفائها، ونمنع الإضافة حتى لا تُستبدل
            try {
                const L2 = getBatches(p);
                if (L2.some(b => b.legacy || (parseInt(b.l) || 0) > 0)) {
                    const fd = e => { const m = /^(\d{4})-(\d{2})/.exec(e || ''); return m ? m[2] + '/' + m[1] : (e || 'بدون تاريخ'); };
                    const txt = L2.map(b => b.legacy ? 'تواريخ: ' + b.legacy.map(fd).join('، ') + ' × ' + btFmt(b, p) : fd(b.e) + ' × ' + btFmt(b, p));
                    box.innerHTML = '<div class="qp-btnote" style="font-size:.82rem;line-height:1.9;padding:8px 10px;background:#f1f5f9;border-radius:10px"><b>الدفعات الحالية (للعرض فقط):</b><br>' + txt.map(t => '<bdi>' + escapeHtml(t) + '</bdi>').join('<br>') + '<br><small>تعديل هذه الدفعات من تبويب «مفصل».</small></div>';
                    const ab = $('qpBtAdd'); if (ab) ab.style.display = 'none';
                }
            } catch (e) { /* تجاهل */ }
            box.dataset.init = JSON.stringify(init);
            init.forEach(b => add(b.e, b.q, b.pr));
        }
    }
    refresh();
}
function catPriceRead() {
    const $ = id => document.getElementById(id);
    const name = $('qpName').value.trim(); if (!name) { Swal.showValidationMessage('اكتب اسم الدواء'); return false; }
    const mode = $('qpMode').value, cost = parseFloat($('qpCost').value) || 0, price = parseFloat($('qpPrice').value) || 0;
    const mk = parseFloat($('qpMk').value);
    if (mode === 'percent' && (!(cost > 0) || !(mk >= 0))) { Swal.showValidationMessage('التسعير بنسبة يحتاج سعر الشراء ونسبة الإضافة'); return false; }
    if (mode === 'syndicate' && !(cost > 0)) { Swal.showValidationMessage('أدخل سعر الشراء (سعر المذخر) لحساب السعر'); return false; }
    const sc = parseInt($('qpSc').value) || 0, sp = parseFloat($('qpSp').value);
    const rowsAll = [...document.querySelectorAll('#qpBt .qp-bt')].map(r => ({ e: r.querySelector('.qb-e').value || '', q: parseInt(r.querySelector('.qb-q').value) || 0, pr: Math.round(parseFloat(r.querySelector('.qb-p').value) || 0) })), bts = rowsAll.filter(b => b.q > 0), dateOnly = [...new Set(rowsAll.filter(b => b.q <= 0 && b.e).map(b => b.e))];   // صف بتاريخ بلا عدد: يُحفظ التاريخ فقط
    const btBox = $('qpBt'), btsChanged = !!btBox && btBox.dataset.init !== undefined && btBox.dataset.init !== JSON.stringify(rowsAll.filter(b => b.q > 0 || b.e).map(b => ({ e: b.e, q: b.q, pr: b.pr })));
    return { name, bts, dateOnly, btsChanged, qty: Math.max(0, bts.length ? bts.reduce((s, b) => s + b.q, 0) : (parseInt($('qpQty').value) || 0)), loose: Math.max(0, parseInt($('qpLoose').value) || 0), bc: cleanBarcode($('qpBc').value), pricing: mode, costPrice: cost, price, markupPct: mode === 'percent' ? mk : null,
        retail: sc < 2 ? { subCount: 0, subType: '', subPrice: 0 } : { subCount: sc, subType: $('qpSt').value || partSizeCalc((typeof p !== 'undefined' && p) ? p.meta : '', sc) || 'جزء', subPrice: sp > 0 ? sp : subPriceCalc(price, sc) } };
}
async function catPrice(id, pre, cb) {
    if (typeof quickEditOn === 'function' && !quickEditOn()) { catGoDetailedDirect(id, pre, cb); return; }   // «سريع» معطّل: النموذج المفصل
    const p = id ? products.find(x => x.id === id) : null; if (id && !p) return;
    if (!writesAllowed()) return;
    const isNew = !p; window.__qpId = id || 0; window.__qpCb = cb;
    const r = await Swal.fire({ title: isNew ? '➕ مادة جديدة' : 'تسعير وتعديل سريع', html: catPriceHtml(p, isNew, pre), showCancelButton: true, confirmButtonText: isNew ? 'إضافة' : 'حفظ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', width: 'min(94vw, 520px)', customClass: { popup: 'dw-pop qp-pop' },
        didOpen: () => { catPriceWire(p); if (isNew) document.getElementById('qpName').focus(); }, preConfirm: catPriceRead });
    if (!r.isConfirmed || !r.value) return;
    const v = r.value;
    if (v.bc) { const dup = findByBarcode(v.bc); if (dup && (!p || dup.id !== p.id)) { Swal.fire({ icon: 'warning', title: 'الباركود مستعمل', html: `هذا الباركود مسجّل للمادة: <b dir="ltr">${escapeHtml(dup.name)}</b>`, confirmButtonColor: '#0f1c38' }); return; } }
    if (isNew) {
        const dept = (activeDept && activeDept !== ALL_DEPTS) ? activeDept : (departments[0] || 'قسم الجلدية');
        const obj = { id: Date.now(), department: dept, category: subCategories[0] || '', type: '', extraDepartments: [], extraCategories: [], extraTypes: [], form: '', activeIngredient: '', minQty: null, brand: 'GENERIC', name: v.name, details: '', meta: '',
            qty: v.qty, price: v.price, costPrice: v.costPrice, pricing: v.pricing, markupPct: v.markupPct, ...v.retail, ...(() => { const n = catNorm(v.qty, v.loose, v.retail.subCount); return { qty: n.q, loose: n.l }; })(), expiryDates: [], expiryDate: '', keywords: '', barcode: v.bc, barcodes: v.bc ? [v.bc] : [], img: '' };
        if (obj.qty > 0 || obj.loose > 0) obj.counted = true;
        if ((v.bts && v.bts.length) || (v.dateOnly && v.dateOnly.length)) btApply(obj, (v.bts || []).map((b, i) => ({ e: b.e, q: b.q, pr: b.pr, l: i === 0 ? obj.loose : 0 })).concat(btDateRows(v.dateOnly)));   // التواريخ بلا أعداد تُحفظ أيضاً
        products.unshift(obj); renderAll(); renderCatalog();
        const ok = await saveSingleProductToCloud(obj);
        if (typeof onProductSaved === 'function') onProductSaved(obj);
        if (ok) { logAction('add', obj, []); Swal.fire({ icon: 'success', title: 'أُضيفت المادة', toast: true, position: 'bottom', showConfirmButton: false, timer: 1600 }); }
        if (typeof cb === 'function') cb(obj);
        return;
    }
    const old = JSON.parse(JSON.stringify(p)), oldQty = parseInt(p.qty) || 0, oldLoose = parseInt(p.loose) || 0;
    const nn = catNorm(v.qty, v.loose, v.retail.subCount);
    Object.assign(p, { name: v.name, qty: nn.q, loose: nn.l, price: v.price, costPrice: v.costPrice, pricing: v.pricing, markupPct: v.markupPct, ...v.retail });
    if (v.btsChanged) btApply(p, v.bts.map((b, i) => ({ e: b.e, q: b.q, pr: b.pr, l: i === 0 ? nn.l : 0 })).concat(btDateRows(v.dateOnly)));   // تعديل الدفعات من نافذة التسعير
    const bcs = barcodesOf(p).filter(b => b !== v.bc); if (v.bc) bcs.unshift(v.bc);
    p.barcodes = v.bc ? bcs : barcodesOf(old); p.barcode = p.barcodes[0] || '';
    renderAll(); renderCatalog();   // تظهر القيم الجديدة فوراً ثم يُحفظ بالسحابة (ويُرجع عند الفشل)
    const ok = await saveProductsDelta([{ p, dq: nn.q - oldQty, dl: nn.l - oldLoose, cost: p.costPrice, mark: nn.q !== oldQty || nn.l !== oldLoose }]);
    if (!ok) { Object.assign(p, old); renderAll(); renderCatalog(); return; }
    const ch = diffProduct(old, p); if (ch.length) logAction('edit', p, ch);
    renderAll(); renderCatalog();
    Swal.fire({ icon: 'success', title: 'تم الحفظ', toast: true, position: 'bottom', showConfirmButton: false, timer: 1400 });
}

// ---------- تعديل العدد بالعلب والأجزاء (يتحول تلقائياً بين الأجزاء والعلب الكاملة) ----------
async function openCountDialog(id) {
    const p = products.find(x => x.id === id); if (!p || !writesAllowed()) return;
    const sc = hasRetail(p) ? subCountOf(p) : 0, ty = subTypeOf(p) || 'جزء';
    const q0 = parseInt(p.qty) || 0, l0 = parseInt(p.loose) || 0;
    const r = await Swal.fire({ title: 'تعديل العدد', showCancelButton: true, confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38', width: 'min(94vw, 460px)', customClass: { popup: 'dw-pop qp-pop' },
        html: `<div class="qp"><div class="sw-info" dir="ltr"><b>${escapeHtml(p.name)}</b></div>
            <div class="${sc ? 'qg2' : ''} qrow"><div class="qf"><span>علب كاملة</span><input id="ctBox" type="number" inputmode="numeric" min="0" class="qin ltr" dir="ltr" value="${q0}" onfocus="this.select()"></div>
            ${sc ? `<div class="qf"><span>${escapeHtml(ty)} مفتوحة</span><input id="ctPart" type="number" inputmode="numeric" min="0" class="qin ltr" dir="ltr" value="${l0}" onfocus="this.select()"></div>` : ''}</div>
            ${sc ? `<div class="qf qrow"><span>المجموع بالأجزاء (العبوة = <bdi>${sc} ${escapeHtml(ty)}</bdi>) — عدّله فتتحول العلب والأجزاء تلقائياً</span><input id="ctTot" type="number" inputmode="numeric" min="0" class="qin ltr" dir="ltr" value="${q0 * sc + l0}" onfocus="this.select()"></div><div class="qnote" id="ctNote" style="color:#475569"></div>` : ''}</div>`,
        didOpen: () => {
            if (!sc) return;
            const $ = i => document.getElementById(i), note = () => { const b = parseInt($('ctBox').value) || 0, pr = parseInt($('ctPart').value) || 0; $('ctNote').textContent = `= ${b} عبوة + ${pr} ${ty}`; };
            const fromParts = () => { const b = parseInt($('ctBox').value) || 0, pr = parseInt($('ctPart').value) || 0; $('ctTot').value = b * sc + pr; note(); };
            $('ctBox').addEventListener('input', fromParts); $('ctPart').addEventListener('input', fromParts);
            $('ctTot').addEventListener('input', () => { const t = Math.max(0, parseInt($('ctTot').value) || 0); $('ctBox').value = Math.floor(t / sc); $('ctPart').value = t % sc; note(); });
            note();
        },
        preConfirm: () => {
            const b = Math.max(0, parseInt(document.getElementById('ctBox').value) || 0);
            if (!sc) return { q: b, l: 0 };
            const t = b * sc + Math.max(0, parseInt(document.getElementById('ctPart').value) || 0);
            return { q: Math.floor(t / sc), l: t % sc };   // الأجزاء المفتوحة دائماً أقل من عبوة
        } });
    if (!r.isConfirmed || !r.value) return;
    const nq = r.value.q, nl = sc ? r.value.l : (parseInt(p.loose) || 0), oldLabel = stockLabel(p);
    if (nq === q0 && nl === l0 && !setupSkip(p)) return;   // في وضع التأسيس التأكيد بنفس العدد يعتمد المادة كمجرودة
    p.qty = nq; p.loose = nl;
    renderAll(); try { if (document.getElementById('catList')) renderCatalog(); } catch (e) { /* تجاهل */ }
    if (typeof currentOpenId !== 'undefined' && currentOpenId === id) { try { openSheet(id); } catch (e) { /* تجاهل */ } }
    const ok = await saveProductsDelta([{ p, dq: nq - q0, dl: nl - l0, mark: true }]);
    if (!ok) { p.qty = q0; p.loose = l0; renderAll(); try { if (document.getElementById('catList')) renderCatalog(); } catch (e) { /* تجاهل */ } if (typeof currentOpenId !== 'undefined' && currentOpenId === id) { try { openSheet(id); } catch (e) { /* تجاهل */ } } return; }
    logAction('qty', p, [{ f: 'الكمية', from: oldLabel, to: stockLabel(p) }]);
    renderAll(); try { if (document.getElementById('catList')) renderCatalog(); } catch (e) { /* تجاهل */ }
    if (typeof currentOpenId !== 'undefined' && currentOpenId === id) { try { openSheet(id); } catch (e) { /* تجاهل */ } }
    Swal.fire({ icon: 'success', title: 'تم تعديل العدد', toast: true, position: 'bottom', showConfirmButton: false, timer: 1400 });
}

function catNorm(boxes, parts, sc) { boxes = Math.max(0, parseInt(boxes) || 0); parts = Math.max(0, parseInt(parts) || 0); sc = parseInt(sc) || 0; if (sc < 2) return { q: boxes, l: 0 }; const t = boxes * sc + parts; return { q: Math.floor(t / sc), l: t % sc }; }

// =====================================================================
// مركز تجهيز البيانات: مكان واحد لإكمال بيانات المخزن (المادة الفعالة، التصنيف، المكرر، الناقص، قواعدك الخاصة)
// لا يستبدل «سجل الأدوية» ولا أي أداة قائمة؛ يربط بها ويضيف عليها. يعتمد على data.js و taxonomy.js و catalog.js و pricefix.js
// =====================================================================
let dhScreen = 'home', dhQ = '', dhFilter = 'miss', dhShown = 40;
const dhEdits = new Map();   // معرّف المادة ← { name, ai, aiGen }
const DH_RULES_LS = 'diwanTaxCustom';
let dhRules = (() => { try { const a = JSON.parse(localStorage.getItem(DH_RULES_LS)); return Array.isArray(a) ? a : []; } catch (e) { return []; } })();
function dhRulesSave() { try { localStorage.setItem(DH_RULES_LS, JSON.stringify(dhRules)); } catch (e) { /* تجاهل */ } }
const dhEsc = s => escapeHtml(String(s == null ? '' : s));
const dhEl = () => document.getElementById('dataHub');
const dhHas = p => !!String(p.activeIngredient || '').trim();

// ---------- قواعدك الخاصة: كلمات تُفحص على الاسم والمادة الفعالة، وتتقدّم على كل القواعد الجاهزة ----------
function dhCustomHit(p) {
    if (!dhRules.length) return null;
    const hay = `${p.name || ''} ${p.activeIngredient || ''}`.toLowerCase();
    for (const r of dhRules) {
        if (!(r.words || []).some(w => w && hay.includes(String(w).toLowerCase()))) continue;
        const di = TAX_DEPTS.indexOf(r.dept), si = di < 0 ? -1 : TAX_SEED[r.dept].indexOf(r.cat);
        if (si >= 0) return { d: di + 1, s: si + 1, guess: false };
    }
    return null;
}

// ---------- إحصاءات الاكتمال ----------
function dhNormKey(n) {
    return String(n || '').toLowerCase().replace(/\d+(\.\d+)?\s*(mg|mcg|g|ml|iu|%|gm|l)\b/g, ' ').replace(/\bx\s*\d+\b/g, ' ')
        .replace(/\b(tablets?|tabs?|capsules?|caps|cap|syp|susp|amp|supp\w*|syrup|cream|ointment|gel|drops?|eye|ear|nasal|spray|lotion|shampoo|solution|suspension|ampoules?|vials?|vial|inj\w*|sachets?|soap|forte|plus|film|coated|effervescent|oral|strip|strips|pcs|count)\b/g, ' ')
        .replace(/[^a-z؀-ۿ]+/g, '');
}
function dhDupGroups() {
    const m = new Map();
    products.forEach(p => { const k = dhNormKey(p.name); if (k.length >= 4) (m.get(k) || m.set(k, []).get(k)).push(p); });
    return [...m.values()].filter(g => g.length > 1).sort((a, b) => b.length - a.length);
}
function dhStats() {
    const n = products.length || 1;
    const ing = products.filter(dhHas).length;
    const cls = products.filter(p => p.department && p.department !== 'قسم غير مصنّف' && p.category && p.category !== 'غير مصنّف').length;
    const bc = products.filter(p => barcodesOf(p).length).length;
    const price = products.filter(p => Number(p.price) > 0).length;
    const form = products.filter(p => p.form).length;
    const pct = Math.round((ing + cls + bc + price + form) / (5 * n) * 100);
    return { n: products.length, ing, cls, bc, price, form, pct };
}
function dhLossCount() { const keep = pzLoss; pzLoss = true; const c = pzBuild().length; pzLoss = keep; return c; }

// ---------- الفتح والإغلاق والتنقل ----------
function dhOpen(screen) {
    let el = dhEl();
    if (!el) { el = document.createElement('div'); el.id = 'dataHub'; el.className = 'tax-rv'; document.body.appendChild(el); }
    shMountHub(el); el.style.display = 'flex'; dhDirect = !!screen && screen !== 'home'; dhGo(screen || 'home');
}
let dhDirect = false;   // فُتح مباشرة على شاشة فرعية (من خارج المركز): الرجوع يغلقه بدل الذهاب لرئيسيته
function dhBack() { if (dhDirect || dhScreen === 'home') dhClose(); else dhGo('home'); }
function dhClose() {
    shUnmountHub(dhEl());
    try { renderAll(); } catch (e) { /* تجاهل */ }
}
function dhGo(s) { dhScreen = s; dhQ = ''; dhShown = 40; if (s === 'ing') dhFilter = 'miss'; if (s === 'alt') dhAltTab = 'sug'; dhRender(); }
function dhHead(title, back) {
    return `<div class="tr-head"><button type="button" class="tr-back" onclick="dhBack()"><i>›</i> رجوع</button><b>${title}</b></div>`;
}
function dhRender(keep) { dhRender0(keep); shHubHead(dhEl(), 'dhBack()', dhScreen === 'home' || dhDirect ? 'الإعدادات' : 'المركز'); }
function dhRender0(keep) {
    const el = dhEl(); if (!el) return;
    if (dhScreen === 'ing') return dhRenderIng(el, keep);
    if (dhScreen === 'dup') return dhRenderDup(el);
    if (dhScreen === 'miss') return dhRenderMiss(el);
    if (dhScreen === 'rules') return dhRenderRules(el);
    if (dhScreen === 'brand') return dhRenderBrand(el);
    if (dhScreen === 'fnm') return dhRenderFnm(el);
    if (dhScreen === 'psz') return dhRenderPsz(el);
    if (dhScreen === 'alt') return dhRenderAlt(el);
    dhRenderHome(el);
}

// ---------- الرئيسية ----------
function dhCard(icon, title, sub, pct, onclick, tone) {
    return `<button type="button" class="dh-card" onclick="${onclick}"><span class="dh-ic">${icon}</span><span class="dh-tx"><b>${title}</b><small>${sub}</small>${pct == null ? '' : `<i class="dh-bar"><u style="width:${pct}%"></u></i>`}</span><span class="dh-go">‹</span></button>`;
}
function dhRenderHome(el) {
    const st = dhStats(), dups = dhDupGroups().length, pct = (a, b) => b ? Math.round(a / b * 100) : 100;
    const seeded = typeof taxSeeded === 'function' && taxSeeded(), tax = seeded ? taxRvList().length : 0;
    el.innerHTML = `${dhHead('🧰 مركز تجهيز البيانات')}
    <div class="dh-body">
        <div class="dh-meter"><div><b>${st.pct}%</b><small>اكتمال بيانات المخزن</small></div><i class="dh-bar big"><u style="width:${st.pct}%"></u></i>
            <small>${fmtNum(st.n)} مادة • مادة فعالة ${pct(st.ing, st.n)}% • تصنيف ${pct(st.cls, st.n)}% • باركود ${pct(st.bc, st.n)}% • سعر ${pct(st.price, st.n)}% • شكل دوائي ${pct(st.form, st.n)}%</small></div>
        ${dhCard('🧪', 'سجل المادة الفعالة', `${fmtNum(st.n - st.ing)} مادة بدون اسم علمي — أضفه يدوياً أو اقترحه بالذكاء الاصطناعي`, pct(st.ing, st.n), "dhGo('ing')")}
        ${dhCard('🧭', 'مراجعة التصنيف', seeded ? `${fmtNum(tax)} مادة بالأقسام القديمة بانتظار المراجعة (تستفيد من الاسم العلمي)` : 'حمّل الأقسام الجاهزة أولاً من إدارة الأقسام', seeded ? pct(st.cls, st.n) : null, "dhClose();taxRvOpen()")}
        ${dhCard('🔁', 'المواد المكررة', dups ? `${fmtNum(dups)} مجموعة أسماء متشابهة يمكن ضمها` : 'لا توجد مواد مكررة ظاهرة', null, "dhGo('dup')")}
        ${dhCard('📋', 'بيانات ناقصة', `بلا باركود ${fmtNum(st.n - st.bc)} • بلا سعر ${fmtNum(st.n - st.price)} • بلا شكل دوائي ${fmtNum(st.n - st.form)}`, null, "dhGo('miss')")}
        ${dhCard('🏭', 'تعبئة الشركات تلقائياً', (n => n ? `${fmtNum(n)} مادة بلا شركة يمكن تعبئتها من مواد بنفس الاسم التجاري` : 'لا يوجد ما يمكن تعبئته الآن')(dhBrandPlan().fill.length + dhBrandPlan().ask.length), null, "dhGo('brand')")}
        ${dhCard('✂️', 'الشكل الدوائي المكرر في الاسم', (n => n ? `${fmtNum(n)} مادة فيها الشكل مكتوب في الاسم وفي حقل الشكل معاً` : 'لا توجد أسماء فيها شكل دوائي مكرر')(dhFnmPlan().length), null, "dhGo('fnm')")}
        ${dhCard('🧩', 'حجم الجزء التلقائي', (n => n ? `${fmtNum(n)} مادة بالتجزئة يمكن حساب حجم جزئها من العبوة ÷ عدد الأجزاء` : 'لا توجد مواد تحتاج حجم جزء')(dhPszPlan().length), null, "dhGo('psz')")}
        ${dhCard('🔗', 'سجل البدائل', `${fmtNum(dhAltGroups().length)} مجموعة معتمدة • ${fmtNum(dhAltSug().length)} مقترحة • بلا بديل ${fmtNum(dhAltNone().length)}`, null, "dhGo('alt')")}
        ${dhCard('⚙️', 'قواعد تصنيفي الخاصة', dhRules.length ? `${fmtNum(dhRules.length)} قاعدة مضافة` : 'أضف قاعدة بنفسك: كلمة بالاسم ← تصنيف', null, "dhGo('rules')")}
    </div>`;
}

// ---------- سجل المادة الفعالة ----------
function dhIngList() {
    const q = String(dhQ || '').toLowerCase().trim();
    return products.filter(p => (dhFilter === 'all' || (dhFilter === 'miss' ? !dhHas(p) : dhHas(p)))
        && (!q || `${p.name} ${p.brand || ''} ${p.activeIngredient || ''}`.toLowerCase().includes(q)))
        .sort((a, b) => String(a.name).localeCompare(String(b.name)));
}
function dhImgHtml(p) { return p.img && String(p.img).trim() ? `<img src="${dhEsc(p.img)}" alt="" loading="lazy" onerror="this.replaceWith(Object.assign(document.createElement('span'),{textContent:'📷'}))">` : '<span>📷</span>'; }
// بعد إضافة/حذف صورة من هذه الشاشة: حدّث المصغّرة فقط (بدون فقدان تعديلات الأسماء غير المحفوظة)
function dhImgDone(id) { const el = document.getElementById('dhi-' + id), p = products.find(x => x.id === id); if (!el || !p) return false; el.innerHTML = dhImgHtml(p); return true; }
function dhIngRow(p) {
    const e = dhEdits.get(p.id) || {}, name = e.name != null ? e.name : p.name, ai = e.ai != null ? e.ai : (p.activeIngredient || ''), br = e.br != null ? e.br : (p.brand || '');
    return `<div class="dh-row ${e.aiGen ? 'sug' : ''}" id="dhr-${p.id}">
        <div class="dh-img" id="dhi-${p.id}" onclick="sheetImgTap(${p.id})" role="button" aria-label="صورة المادة">${dhImgHtml(p)}</div>
        <div class="dh-sub" dir="ltr">${dhEsc(p.brand || '')}${p.brand && p.meta ? ' | ' : ''}${dhEsc(fixMetaOrder(p.meta || ''))}</div>
        <label><span>الاسم التجاري</span><input type="text" dir="ltr" value="${dhEsc(name)}" oninput="dhEdit(${p.id},'name',this.value)"></label>
        <label><span>الاسم العلمي (المادة الفعالة)</span><input type="text" dir="ltr" list="activeList" value="${dhEsc(ai)}" placeholder="مثال: Ciprofloxacin — للمركّب افصل بـ +" oninput="dhEdit(${p.id},'ai',this.value)"></label>
        ${dhOpts.has(p.id) && !String(ai).trim() ? `<div class="dh-opts"><span>اختر المادة الفعالة الصحيحة:</span>${dhOpts.get(p.id).map((o, i) => `<button type="button" dir="ltr" onclick="dhPickOpt(${p.id},${i})">${dhEsc(o)}</button>`).join('')}</div>` : ''}
        <label><span>الشركة</span><input type="text" dir="ltr" list="dhBrandList" value="${dhEsc(br)}" placeholder="اسم الشركة المصنّعة" oninput="dhEdit(${p.id},'br',this.value)"></label>
    </div>`;
}
function dhEdit(id, f, v) {
    const p = products.find(x => x.id === id); if (!p) return;
    const e = dhEdits.get(id) || {}; e[f] = v; if (f === 'ai') e.aiGen = false;
    dhEdits.set(id, e); dhFootRefresh();
    const row = document.getElementById('dhr-' + id); if (row) row.classList.remove('sug');
}
function dhChanged() {
    const out = [];
    dhEdits.forEach((e, id) => {
        const p = products.find(x => x.id === id); if (!p) return;
        const name = e.name != null ? String(e.name).trim() : p.name, ai = e.ai != null ? String(e.ai).trim() : String(p.activeIngredient || '').trim(), br = e.br != null ? String(e.br).trim() : String(p.brand || '').trim();
        if ((name && name !== p.name) || ai !== String(p.activeIngredient || '').trim() || br !== String(p.brand || '').trim()) out.push({ p, name: name || p.name, ai, br, aiGen: !!e.aiGen });
    });
    return out;
}
function dhFootRefresh() {
    const b = document.getElementById('dhSaveBtn'); if (b) b.textContent = `💾 حفظ (${fmtNum(dhChanged().length)})`;
}
function dhRenderIng(el, keep) {
    const all = dhIngList(), shown = all.slice(0, dhShown), has = products.filter(dhHas).length;
    const chip = (k, t, n) => `<button type="button" class="${dhFilter === k ? 'on' : ''}" onclick="dhSetF('${k}')">${t} <b>${fmtNum(n)}</b></button>`;
    const listHtml = shown.map(dhIngRow).join('') + (all.length > shown.length ? `<button type="button" class="pu-newprod" onclick="dhMore()">عرض المزيد (${fmtNum(all.length - shown.length)})</button>` : '') || '<div class="bill-none">لا توجد مواد بهذا الفلتر.</div>';
    if (keep && document.getElementById('dhList')) { document.getElementById('dhList').innerHTML = listHtml; return; }
    const brands = [...new Set(products.map(p => String(p.brand || '').trim()).filter(Boolean))].sort((a, b) => a.localeCompare(b));
    el.innerHTML = `<datalist id="dhBrandList">${brands.map(b => `<option value="${dhEsc(b)}">`).join('')}</datalist>${dhHead('🧪 سجل المادة الفعالة', true)}
    <div class="tr-prog">اكتمل <b>${fmtNum(has)}</b> من ${fmtNum(products.length)} مادة. الاسم التجاري قابل للتعديل، وتحته تكتب الاسم العلمي.</div>
    <div class="tr-chips">${chip('miss', 'ناقصة', products.length - has)}${chip('done', 'مكتملة', has)}${chip('all', 'الكل', products.length)}</div>
    <input type="search" class="tr-search" placeholder="🔍 ابحث باسم المادة..." value="${dhEsc(dhQ)}" oninput="dhSearch(this.value)">
    <div class="tr-list" id="dhList">${listHtml}</div>
    <div class="tr-foot"><button type="button" onclick="dhQualityScan()">🔍 فحص الجودة</button><button type="button" onclick="dhAiSuggest()">🤖 اقترح بالذكاء الاصطناعي</button><button type="button" class="tr-apply" id="dhSaveBtn" onclick="dhSaveIng()">💾 حفظ (${fmtNum(dhChanged().length)})</button></div>`;
}
function dhSetF(f) { dhFilter = f; dhShown = 40; dhRender(); }
function dhSearch(v) { dhQ = v; dhShown = 40; dhRender(true); }
function dhMore() { dhShown += 40; dhRender(true); }

// ---------- ذاكرة تجارية مشتقة من بياناتك: اسم تجاري ← مادة فعالة (بدون تخزين منفصل ولا ذكاء) ----------
const DH_STR_RE = /\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|ug|gm|g|kg|ml|iu|meq|mmol|u|%)(?![a-z])/gi;
const DH_FORM_RE = /\b(?:tablets?|tabs?|capsules?|caps?|syrup|susp(?:ension)?|inj(?:ection)?|amp(?:oule)?s?|vials?|cream|gel|oint(?:ment)?|drops?|spray|sachets?|supp(?:ository|ositories)?|lotion|solution|soln?|shampoo|film|coated|fc|dt|sr|xr|er|mr|cr)\b/gi;
function dhBaseKey(name) {
    return String(name || '').toLowerCase().replace(/\([^)]*\)/g, ' ').replace(/\b(?:[a-z]\.\s?){2,}/g, ' ').replace(DH_STR_RE, ' ').replace(DH_FORM_RE, ' ').replace(/[^a-z\u0600-\u06ff]+/g, '');
}
const DH_NUM_RE = /\d+(?:[.,]\d+)?\s*(?:(?:mg|mcg|µg|ug|gm|g|kg|ml|iu|meq|mmol|u|%)(?![a-z]))?(?:\s*\/\s*\d+(?:[.,]\d+)?\s*(?:(?:mg|mcg|µg|ug|gm|g|kg|ml|iu|meq|mmol|u|%)(?![a-z]))?)*/gi;   // يزيل التركيز حتى لو مكتوب 500/125 بلا وحدات
const dhStripStr = s => String(s || '').replace(DH_NUM_RE, ' ').replace(/\s{2,}/g, ' ').replace(/\s+\+/g, ' +').replace(/^[\s+/\-]+|[\s+/\-]+$/g, '').trim();
let dhDbSet = null;
const dhDbLoad = () => drugDbLoad();   // نفس القاعدة المشتركة مع البحث
const dhIngParts = s => dhStripStr(String(s || '').replace(/\([^)]*\)/g, ' ')).toLowerCase().split('+').map(x => x.replace(/\s+/g, ' ').trim()).filter(Boolean);
function dhDbKnown(ai) {   // كل مكوّنات الاسم يجب أن تكون معروفة بالقاعدة المرجعية (يمنع الأسماء الملفقة)
    if (!window.DRUGDB) return true;
    if (!dhDbSet) { dhDbSet = new Set(); Object.values(DRUGDB.m).flat().forEach(v => dhIngParts(v).forEach(x => dhDbSet.add(x))); }
    const ps = dhIngParts(ai); return ps.length > 0 && ps.every(x => dhDbSet.has(x));
}
function dhMemMap() {   // مفتاح ← { مادة منطبعة: {ai, n} }: بياناتك أنت أولاً
    const map = new Map();
    products.forEach(p => {
        const ai = dhStripStr(p.activeIngredient); if (!ai) return;
        const k = dhBaseKey(p.name); if (k.length < 3) return;
        let m = map.get(k); if (!m) map.set(k, m = new Map());
        const norm = ai.toLowerCase(), c = m.get(norm); if (c) c.n++; else m.set(norm, { ai, n: 1 });
    });
    return map;
}
function dhWithStr(p, ai) {   // التركيز يؤخذ من اسم المنتج فقط، وبشرط تطابق عدد المكوّنات
    const strs = (String(p.name || '').replace(/,/g, '.').match(DH_STR_RE) || []).map(x => x.replace(/\s+/g, ' ').trim());
    const parts = ai.split('+').length, s = strs.length === parts ? strs.join(parts > 1 ? ' / ' : '') : '';
    return s ? ai + ' ' + s : ai;
}
const dhOpts = new Map();   // id ← خيارات المادة الفعالة للأسماء الملتبسة (تظهر أزراراً في الصف)
function dhMemFill() {   // يرجع {n: ما مُلئ تلقائياً، amb: ما يحتاج اختيارك}
    dhOpts.clear(); if (dhFilter === 'done') return { n: 0, amb: 0 };
    const map = dhMemMap(); let n = 0, amb = 0;
    products.forEach(p => {
        if (dhHas(p) || String((dhEdits.get(p.id) || {}).ai || '').trim()) return;
        const k = dhBaseKey(p.name); if (k.length < 3) return;
        let cands = [];   // [{ai, w}] الأثقل أولاً
        const own = map.get(k);
        if (own && own.size) cands = [...own.values()].sort((x, y) => y.n - x.n).map(c => ({ ai: c.ai }));
        else if (window.DRUGDB && DRUGDB.m[k]) { const v = DRUGDB.m[k]; cands = (Array.isArray(v) ? v : [v]).map(x => ({ ai: dhStripStr(x) })).filter(c => c.ai); }
        const seen = new Set(); cands = cands.filter(c => { const q = c.ai.toLowerCase(); if (seen.has(q) || q.length > 90) return false; seen.add(q); return true; });
        if (!cands.length) return;
        if (cands.length === 1) { const e = dhEdits.get(p.id) || {}; e.ai = dhWithStr(p, cands[0].ai); e.aiGen = true; dhEdits.set(p.id, e); n++; }
        else { dhOpts.set(p.id, cands.slice(0, 6).map(c => dhWithStr(p, c.ai))); amb++; }
    });
    return { n, amb };
}
function dhPickOpt(id, i) {
    const o = (dhOpts.get(id) || [])[i]; if (o == null) return;
    const e = dhEdits.get(id) || {}; e.ai = o; e.aiGen = false; dhEdits.set(id, e); dhOpts.delete(id);   // اختيارك أنت: لا يحتاج تأكيد الاقتراح
    dhFootRefresh(); dhRender();
}
function dhMemExamples(todo) {   // أمثلة من كتالوجك ترافق طلب الذكاء ليلتزم بصيغتك
    const seen = new Set(), out = [], first = new Set(todo.map(p => dhBaseKey(p.name).slice(0, 2)));
    const pick = [...products].filter(p => dhStripStr(p.activeIngredient)).sort((a, b) => (first.has(dhBaseKey(b.name).slice(0, 2)) ? 1 : 0) - (first.has(dhBaseKey(a.name).slice(0, 2)) ? 1 : 0));
    for (const p of pick) { const k = dhBaseKey(p.name); if (seen.has(k) || k.length < 3) continue; seen.add(k); out.push(p.name + ' => ' + dhStripStr(p.activeIngredient)); if (out.length >= 8) break; }
    return out;
}
const DH_TRIED = 'diwanDhAiTried';
const dhTriedGet = () => { try { return new Set(JSON.parse(localStorage.getItem(DH_TRIED)) || []); } catch (e) { return new Set(); } };
const dhTriedSave = s => { try { localStorage.setItem(DH_TRIED, JSON.stringify([...s].slice(-5000))); } catch (e) { /* تجاهل */ } };
async function dhAiSuggest() {
    if (!window.DRUGDB) { const hp = Prog.start('تحميل القاعدة المرجعية', { text: 'جارٍ التحميل...' }); const ok = await dhDbLoad(); ok ? hp.ok('تم تحميل القاعدة') : hp.fail('تعذّر تحميل القاعدة المرجعية', 'سيُكمل الاقتراح بدونها'); }
    const mr = dhMemFill(), memN = mr.n, ambN = mr.amb;   // أولاً من بياناتك ثم القاعدة المرجعية (مجاناً وبدون ذكاء)
    if (memN || ambN) dhRender();
    const ambTxt = ambN ? ' · ' + fmtNum(ambN) + ' اسم ملتبس يحتاج اختيارك من الأزرار تحت الحقل' : '';
    const eng = typeof getAiEngine === 'function' ? getAiEngine() : 'local';
    if (memN && (eng === 'local' || !aiEngineOrder(eng, {}).length)) { Swal.fire({ icon: 'success', title: 'اقتُرحت ' + fmtNum(memN) + ' مادة من بياناتك' + ambTxt, text: 'راجعها ثم احفظ.', timer: 3200, showConfirmButton: false }); return; }
    if (eng === 'local' || !aiEngineOrder(eng, {}).length) { Swal.fire({ icon: 'info', title: 'الذكاء الاصطناعي غير مفعّل', text: 'فعّل محرك الذكاء الاصطناعي من الإعدادات (مفتاح Groq أو Gemini المجاني) ثم أعد المحاولة.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const need = () => dhIngList().filter(p => dhFilter !== 'done' && !String((dhEdits.get(p.id) || {}).ai || '').trim() && !dhHas(p) && !dhOpts.has(p.id));
    let tried = dhTriedGet();
    let pool = need().filter(p => !tried.has(p.id));
    if (!pool.length && need().length && tried.size) {
        const r = await Swal.fire({ icon: 'question', title: 'جُرّبت كل المواد', text: 'المواد المتبقية جرّبها الذكاء الاصطناعي ولم يتعرّف عليها. هل تعيد المحاولة عليها كلها من جديد؟', showCancelButton: true, confirmButtonText: 'إعادة المحاولة', cancelButtonText: 'إلغاء', confirmButtonColor: '#0f1c38' });
        if (!r.isConfirmed) return;
        tried = new Set(); dhTriedSave(tried); pool = need();
    }
    if (!pool.length && (memN || ambN)) { Swal.fire({ icon: 'success', title: memN ? 'اقتُرحت ' + fmtNum(memN) + ' مادة من بياناتك' : 'أسماء ملتبسة', text: (ambN ? fmtNum(ambN) + ' اسم ملتبس: اختر المادة من الأزرار تحت الحقل. ' : '') + 'راجع ثم احفظ.', timer: 3200, showConfirmButton: false }); return; }
    if (!pool.length) { Swal.fire({ icon: 'info', title: 'لا توجد مواد ظاهرة تحتاج اقتراحاً', timer: 1800, showConfirmButton: false }); return; }
    const BATCH = 25, MAXB = 4, total = Math.min(pool.length, BATCH * MAXB);   // حتى 100 مادة في الضغطة الواحدة، والتي لم يعرفها لا تُكرَّر
    const h = Prog.start('اقتراح المواد الفعالة', { text: fmtNum(total) + ' مادة...', indeterminate: false });
    let n = memN, done = 0, rej = 0, failed = 0, lastErr = null;
    try {
        for (let bi = 0; bi < MAXB && done < total; bi++) {
            const todo = pool.slice(done, done + BATCH); if (!todo.length) break;
            const ex = dhMemExamples(todo), list = (ex.length ? 'Examples already confirmed in this pharmacy catalog (same naming style):\n' + ex.join('\n') + '\n\nProducts:\n' : '') + todo.map((p, i) => `${i + 1}. ${p.name}${p.brand ? ' (' + p.brand + ')' : ''}${p.meta ? ' [' + p.meta + ']' : ''}`).join('\n');
            const prompt = 'You are a senior clinical pharmacist. For each product below (trade name as sold in Iraq, possibly with strength), give the generic active ingredient(s) in English WITHOUT strength or form, joined by " + " for combinations. STRICT RULES: answer ONLY if you are highly certain (well-known international brand or the generic name is written in the product name). Many names are local/obscure brands or cosmetics: for those you MUST answer with an empty string. A wrong answer is far worse than an empty one; never guess from similar-sounding names. ALSO give the potency "s" (strength of the active ingredient) ONLY if it is written in the product text itself (e.g. "120mg", "500mg/125mg", "0.1%"), copied exactly in the same order as the ingredients; otherwise "s" must be an empty string. Never use your own knowledge for "s". Reply with ONLY a JSON array like [{"i":1,"a":"Etoricoxib","s":"120 mg","c":"high"}] where c is "high" only if certain, otherwise omit the item or use "".\n\n' + list;
            let arr = null;
            for (let tr = 0; tr < 2 && !arr; tr++) {   // محاولتان للدفعة؛ إن فشلت تُتخطّى وتكمل الدفعات الباقية
                try {
                    const txt = await Promise.race([callAiEngine(eng, { prompt, json: false }), new Promise((_, rj) => setTimeout(() => rj(new Error('انتهت مهلة محرك الذكاء الاصطناعي (30 ثانية) — الاتصال ضعيف أو المحرك مشغول')), 30000))]);
                    const m = String(txt).match(/\[[\s\S]*\]/); if (!m) throw new Error('رد غير مفهوم من النموذج');
                    arr = JSON.parse(m[0]);
                } catch (e1) { lastErr = e1; if (tr === 0) await new Promise(r => setTimeout(r, 1500)); }
            }
            if (!arr) { failed++; if (failed >= 2) break; done += todo.length; h.tick(done, total, fmtNum(done) + ' من ' + fmtNum(total)); continue; }   // لا نعلّمها «مجرَّبة» لتُعاد لاحقاً
        arr.forEach(o => { const p = todo[(parseInt(o.i) || 0) - 1], a = String(o.a || '').trim(); if (p && a && String(o.c || '').toLowerCase() === 'high') { if (!dhDbKnown(a)) { rej++; return; } const e = dhEdits.get(p.id) || {};
            let s = String(o.s || '').replace(/\s+/g, ' ').trim();   // التركيز يُقبل فقط إن كانت كل أرقامه مكتوبة فعلاً في نص المنتج
            if (s) { const src = (p.name + ' ' + (p.meta || '')).replace(/,/g, '.'); const nums = s.replace(/,/g, '.').match(/\d+(?:\.\d+)?/g) || []; if (!nums.length || s.length > 40 || !nums.every(x => new RegExp('(^|[^\\d.])' + x.replace('.', '\\.') + '(?![\\d])').test(src))) s = ''; }
            e.ai = s ? a + ' ' + s : a; e.aiGen = true; dhEdits.set(p.id, e); n++; } });
            todo.forEach(p => tried.add(p.id)); dhTriedSave(tried);   // نجحت أم لا: لا تُعاد في الدفعة التالية
            done += todo.length; h.tick(done, total, fmtNum(done) + ' من ' + fmtNum(total));
        }
        if (failed && !n) { h.fail('تعذّر الاقتراح', (lastErr && lastErr.message) || 'فشل الاتصال بمحرك الذكاء الاصطناعي'); dhRender(); return; }
        h.ok((n ? 'اقتُرحت ' + n + ' مادة فعالة — راجعها ثم احفظ' : 'لم يتعرّف النموذج على مواد') + (rej ? ' · رُفض ' + rej + ' اسم غير معروف بالقاعدة المرجعية' : '') + (failed ? ' · تعذّرت ' + failed + ' دفعة (أعد المحاولة)' : ''));
        dhRender();
    } catch (err) { h.fail('تعذّر الاقتراح', err && err.message + (n ? ' — اقتُرحت ' + n + ' قبل التوقف' : '')); if (n) dhRender(); }
}
async function dhSaveIng() {
    if (!writesAllowed()) return;
    const ch = dhChanged(); if (!ch.length) { Swal.fire({ icon: 'info', title: 'لا توجد تعديلات للحفظ', timer: 1600, showConfirmButton: false }); return; }
    const ai = ch.filter(c => c.aiGen).length;
    if (ai) {
        const r = await Swal.fire({ icon: 'question', title: 'اقتراحات الذكاء الاصطناعي', text: `${ai} مادة فعالة اقترحها الذكاء الاصطناعي ولم تعدّلها. هل راجعتها وتريد حفظها؟`, showCancelButton: true, confirmButtonColor: '#0f1c38', confirmButtonText: 'نعم، احفظ', cancelButtonText: 'رجوع للمراجعة' });
        if (!r.isConfirmed) return;
    }
    const upd = [], snap = new Map(ch.map(c => [c.p.id, { name: c.p.name, activeIngredient: c.p.activeIngredient, brand: c.p.brand }]));
    ch.forEach(c => {
        const p = c.p, oldN = p.name, oldA = p.activeIngredient || '', f = [];
        if (c.name !== oldN) { p.name = c.name; f.push({ f: 'الاسم (مركز البيانات)', from: oldN, to: c.name }); }
        if (c.ai !== String(oldA).trim()) { p.activeIngredient = c.ai; f.push({ f: 'المادة الفعالة (مركز البيانات)', from: oldA, to: c.ai }); }
        if (c.br !== String(p.brand || '').trim()) { const oldB = p.brand || ''; p.brand = c.br; f.push({ f: 'الشركة (مركز البيانات)', from: oldB, to: c.br }); }
        upd.push({ p, f });
    });
    const ok = await saveProductsPub(upd.map(u => u.p));
    if (ok) {
        upd.forEach(u => { try { logAction('edit', u.p, u.f); } catch (e) { /* تجاهل */ } });
        ch.forEach(c => dhEdits.delete(c.p.id));
        try { refreshActiveDatalist(); renderAll(); } catch (e) { /* تجاهل */ }
        Swal.fire({ icon: 'success', title: 'تم حفظ ' + fmtNum(upd.length) + ' مادة', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
        dhRender();
    } else {   // فشل الحفظ: لا يبقى الاسم/المادة الفعالة/الشركة الجديدة محلياً دون أن تُحفظ
        ch.forEach(c => { const o = snap.get(c.p.id); if (o) { c.p.name = o.name; c.p.activeIngredient = o.activeIngredient; c.p.brand = o.brand; } });
        try { renderAll(); } catch (e) { /* تجاهل */ } dhRender();
    }
}

// ---------- المواد المكررة ----------
function dhRenderDup(el) {
    const gs = dhDupGroups();
    el.innerHTML = `${dhHead('🔁 المواد المكررة', true)}
    <div class="tr-prog">${gs.length ? fmtNum(gs.length) + ' مجموعة أسماء متشابهة. اختر المادة الصحيحة وضمّ الأخرى إليها؛ السجلات كلها تنتقل للمادة الباقية.' : 'لا توجد مواد مكررة ظاهرة ✅'}</div>
    <div class="tr-list">${gs.slice(0, 80).map(g => `<div class="dh-row"><div class="dh-sub">${g.length} مواد متشابهة</div>${g.map((p, i) => `<div class="dh-dup"><span dir="ltr"><b>${dhEsc(p.name)}</b><small> ${dhEsc(stockLabel(p))}</small></span>${i === 0 ? '<em>الأساسية</em>' : `<button type="button" onclick="dhMerge(${p.id},${g[0].id})">⇄ ضمّها للأساسية</button>`}</div>`).join('')}${g.length > 2 ? '' : `<button type="button" class="dh-swap" onclick="dhMerge(${g[0].id},${g[1].id})">⇄ اعكس: ضمّ الأولى للثانية</button>`}</div>`).join('')}</div>`;
}
async function dhMerge(srcId, dstId) {
    catSrc = srcId; await catMergeConfirm(dstId);   // نافذة التأكيد داخل catMergeConfirm
    dhRender();
}

// ---------- بيانات ناقصة ----------
function dhRenderMiss(el) {
    const st = dhStats(), loss = dhLossCount();
    pzLoss = false; const nop = pzBuild().length;
    const row = (t, n, btn) => `<div class="dh-miss"><span><b>${t}</b><small>${fmtNum(n)} مادة</small></span>${btn || ''}</div>`;
    el.innerHTML = `${dhHead('📋 بيانات ناقصة', true)}<div class="dh-body">
        ${row('بلا باركود', st.n - st.bc)}
        ${row('بلا شكل دوائي', st.n - st.form)}
        ${row('تُباع بالتجزئة بلا نوع جزء', products.filter(p => !p.arch && subCountOf(p) > 1 && !p.subType).length)}
        ${row('بلا سعر بيع (ولها سعر شراء)', nop)}
        ${row('تُباع بخسارة (السعر ≤ الكلفة)', loss)}
        ${row('بلا مادة فعالة', st.n - st.ing, "<button type=\"button\" onclick=\"dhGo('ing')\">أكملها</button>")}
    </div>`;
}

// ---------- قواعد تصنيفي الخاصة ----------
function dhRenderRules(el) {
    const depts = taxDeptList();
    el.innerHTML = `${dhHead('⚙️ قواعد تصنيفي الخاصة', true)}<div class="dh-body">
        <div class="dh-note">إذا ظهرت أي كلمة من كلماتك في اسم المادة أو اسمها العلمي، يُقترح التصنيف الذي تحدده. قواعدك تتقدم على القواعد الجاهزة.</div>
        <div class="dh-row"><label><span>الكلمات (افصل بينها بفاصلة)</span><input type="text" id="dhRw" dir="ltr" placeholder="مثال: eye drops, ophthalmic"></label>
            <label><span>القسم</span><select id="dhRd" onchange="dhRuleCats()">${depts.map(d => `<option>${dhEsc(d)}</option>`).join('')}</select></label>
            <label><span>التصنيف</span><select id="dhRc"></select></label>
            <button type="button" class="dh-add" onclick="dhRuleAdd()">＋ إضافة القاعدة</button></div>
        ${dhRules.map((r, i) => `<div class="dh-miss"><span><b dir="ltr">${dhEsc((r.words || []).join(' ، '))}</b><small>${dhEsc(r.dept)} › ${dhEsc(r.cat)} • تطابق ${fmtNum(products.filter(p => (r.words || []).some(w => `${p.name} ${p.activeIngredient || ''}`.toLowerCase().includes(String(w).toLowerCase()))).length)} مادة</small></span><button type="button" onclick="dhRuleDel(${i})">🗑 حذف</button></div>`).join('')}
    </div>`;
    dhRuleCats();
}
function dhRuleCats() {
    const d = document.getElementById('dhRd'), c = document.getElementById('dhRc'); if (!d || !c) return;
    c.innerHTML = taxSubsOf(d.value).map(x => `<option>${dhEsc(x)}</option>`).join('');
}
function dhRuleAdd() {
    const words = document.getElementById('dhRw').value.split(/[,،]+/).map(x => x.trim()).filter(Boolean);
    const dept = document.getElementById('dhRd').value, cat = document.getElementById('dhRc').value;
    if (!words.length) { Swal.fire({ icon: 'warning', title: 'اكتب كلمة واحدة على الأقل', confirmButtonColor: '#0f1c38' }); return; }
    dhRules.unshift({ words, dept, cat }); dhRulesSave(); dhRender();
}
async function dhRuleDel(i) {
    if (!(await askSure('حذف هذه القاعدة؟', (dhRules[i].words || []).join(' ، '), 'حذف'))) return;
    dhRules.splice(i, 1); dhRulesSave(); dhRender();
}

// ---------- تعبئة الشركة تلقائياً من نفس الاسم التجاري ----------
let dhBrandSel = new Map();   // id → الشركة المختارة (null = تجاهل)
const DH_BRANDS_IN_ING = new Set(['augmentin', 'panadol', 'plavix', 'ventolin', 'singulair', 'glucophage', 'januvia', 'galvus', 'jardiance', 'forxiga', 'ozempic', 'victoza', 'lantus', 'novorapid', 'mixtard', 'amaryl', 'diamicron', 'flagyl', 'septrin', 'bactrim', 'tamiflu', 'viagra', 'cialis', 'priligy', 'zofran', 'lanoxin', 'euthyrox', 'eltroxin', 'duphaston', 'utrogestan', 'aldactone', 'emend', 'plavix']);
function dhBrandGeneric(p, key) {
    // أسماء المواد الفعالة والكلمات العامة لا تدل على شركة
    if (typeof TAX_ING !== 'undefined') for (const e of TAX_ING) { const m = e[0].exec(String(p.name || '')); if (m) { if (!DH_BRANDS_IN_ING.has(m[0].toLowerCase().trim())) return true; break; } }
    const w = String(p.name || '').toLowerCase().split(/[^a-z]+/).filter(Boolean)[0] || '';
    if (typeof TAX_GENERIC_FIRST !== 'undefined' && TAX_GENERIC_FIRST.has(w)) return true;
    return dhIngKeys().has(key);
}
let dhIngKeyCache = null;
function dhIngKeys() {
    if (dhIngKeyCache && dhIngKeyCache.n === products.length) return dhIngKeyCache.s;
    const s = new Set();
    products.forEach(p => String(p.activeIngredient || '').split(/[+,/]/).forEach(t => { const k = dhNormKey(t); if (k.length >= 4) s.add(k); }));
    dhIngKeyCache = { n: products.length, s }; return s;
}
function dhBrandPlan() {
    const map = new Map();
    products.forEach(p => {
        const b = String(p.brand || '').trim(); if (!b) return;
        const k = dhNormKey(p.name); if (k.length < 4 || dhBrandGeneric(p, k)) return;
        const m = map.get(k) || map.set(k, new Map()).get(k); m.set(b, (m.get(b) || 0) + 1);
    });
    const fill = [], ask = [];
    products.forEach(p => {
        if (String(p.brand || '').trim()) return;
        const k = dhNormKey(p.name); if (k.length < 4) return;
        const m = map.get(k); if (!m || dhBrandGeneric(p, k)) return;
        const opts = [...m.entries()].sort((a, b) => b[1] - a[1]).map(x => x[0]);
        (opts.length === 1 ? fill : ask).push({ p, opts });
    });
    return { fill, ask };
}
function dhRenderBrand(el) {
    const { fill, ask } = dhBrandPlan();
    fill.forEach(r => { if (!dhBrandSel.has(r.p.id)) dhBrandSel.set(r.p.id, r.opts[0]); });
    const row = (r, isAsk) => `<div class="dh-row"><div class="dh-sub" dir="ltr"><b>${dhEsc(r.p.name)}</b></div>
        ${isAsk ? `<label><span>اختر الشركة (يوجد أكثر من شركة بنفس الاسم)</span><select onchange="dhBrandPick(${r.p.id},this.value)"><option value="">— تجاهل —</option>${r.opts.map(o => `<option value="${dhEsc(o)}" ${dhBrandSel.get(r.p.id) === o ? 'selected' : ''}>${dhEsc(o)}</option>`).join('')}</select></label>`
            : `<label class="dh-chk"><input type="checkbox" ${dhBrandSel.get(r.p.id) ? 'checked' : ''} onchange="dhBrandPick(${r.p.id},this.checked?'${dhEsc(r.opts[0]).replace(/'/g, "\\'")}':'')"><span dir="ltr">${dhEsc(r.opts[0])}</span></label>`}</div>`;
    el.innerHTML = `${dhHead('🏭 تعبئة الشركات تلقائياً', true)}
    <div class="tr-prog">المواد التي بلا شركة وعندها نفس الاسم التجاري لمادة أخرى لها شركة. لا تُعدَّل أي مادة عندها شركة، ولا تُحفظ التعبئة إلا بعد موافقتك. المواد التي اسمها مادة فعالة مستثناة.</div>
    <div class="tr-list">${fill.length || ask.length ? fill.slice(0, 200).map(r => row(r, false)).join('') + (ask.length ? `<div class="dh-sub" style="padding:8px 4px"><b>تحتاج قرارك (${fmtNum(ask.length)})</b></div>` + ask.slice(0, 100).map(r => row(r, true)).join('') : '') : '<div class="ln-empty">لا توجد مواد يمكن تعبئتها الآن</div>'}</div>
    <div class="tr-foot"><button type="button" class="tr-apply" id="dhBrandBtn" onclick="dhBrandApply()">💾 تعبئة (${fmtNum(dhBrandCount())})</button></div>`;
}
function dhBrandCount() { let n = 0; dhBrandSel.forEach(v => { if (v) n++; }); return n; }
function dhBrandPick(id, v) { dhBrandSel.set(id, v || null); const b = document.getElementById('dhBrandBtn'); if (b) b.textContent = `💾 تعبئة (${fmtNum(dhBrandCount())})`; }
async function dhBrandApply() {
    if (!writesAllowed()) return;
    const upd = []; dhBrandSel.forEach((b, id) => { const p = products.find(x => x.id === id); if (p && b && !String(p.brand || '').trim()) upd.push({ p, b }); });
    if (!upd.length) { Swal.fire({ icon: 'info', title: 'لا توجد تعديلات للحفظ', timer: 1600, showConfirmButton: false }); return; }
    if (!(await askSure('تعبئة ' + fmtNum(upd.length) + ' شركة؟', 'ستُكتب الشركة في المواد المحددة فقط، ولا تتأثر المواد التي عندها شركة.', 'نعم، عبّئ'))) return;
    upd.forEach(u => { u.p.brand = u.b; });
    const ok = await saveProductsPub(upd.map(u => u.p));
    if (!ok) { upd.forEach(u => { u.p.brand = ''; }); return; }
    upd.forEach(u => { try { logAction('edit', u.p, [{ f: 'الشركة (تعبئة تلقائية)', from: '', to: u.b }]); } catch (e) { /* تجاهل */ } });
    dhBrandSel.clear(); try { renderAll(); } catch (e) { /* تجاهل */ }
    Swal.fire({ icon: 'success', title: 'تمت تعبئة ' + fmtNum(upd.length) + ' شركة', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    dhRender();
}

// ---------- إزالة الشكل الدوائي المكرر من الاسم التجاري ----------
// تُزال كلمة الشكل من الاسم فقط إن كان الشكل الدوائي نفسه مختاراً في حقل «الشكل الدوائي» للمادة
let dhFnmOff = new Set();   // معرّفات المواد التي ألغى المستخدم تنظيفها
const DH_FNM_ABBR = {
    tablet: 'tablets?|tabs?', capsule: 'capsules?|caps?', ointment: 'ointments?|oint', suspension: 'suspensions?|susp',
    injection: 'injections?|inj', suppository: 'suppositor(?:y|ies)|supp', solution: 'solutions?|soln|sol', syrup: 'syrups?',
    cream: 'creams?', gel: 'gels?', lotion: 'lotions?', shampoo: 'shampoos?', sachet: 'sachets?', powder: 'powders?', patch: 'patch(?:es)?',
    drops: 'drops?', spray: 'sprays?', foam: 'foam', paste: 'paste', oil: 'oil', elixir: 'elixir', emulsion: 'emulsions?', lozenge: 'lozenges?',
    ampoule: 'ampoules?|amps?', vial: 'vials?', granules: 'granules?', inhaler: 'inhalers?', mouthwash: 'mouth\\s*wash', gargle: 'gargle',
    enema: 'enemas?', cartridge: 'cartridges?', jelly: 'jelly', wash: 'wash', pessary: 'pessar(?:y|ies)', soap: 'soap'
};
const DH_FNM_SKIP = new Set(['none', 'other', 'device', 'diag', 'lens', 'pen']);
function dhFnmEsc(t) { return t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }
function dhFnmTerms(p) {
    if (!p.form || DH_FNM_SKIP.has(p.form)) return [];
    const f = dispForm(p); if (!f) return [];
    const out = [];
    f.split('/').map(x => x.trim()).filter(Boolean).forEach(part => {
        out.push(dhFnmEsc(part).replace(/[\s-]+/g, '[\\s-]*') + '(?:s|es)?');
        const w = part.toLowerCase().split(/\s+/).pop().replace(/[^a-z]/g, '');
        if (DH_FNM_ABBR[w]) out.push(DH_FNM_ABBR[w]);
    });
    return out;
}
function dhFnmClean(name, terms) {
    let n = String(name || '');
    terms.forEach(t => { n = n.replace(new RegExp('(?<![A-Za-z])(?:' + t + ')\\.?(?![A-Za-z])', 'gi'), ' '); });
    n = n.replace(/\(\s*\)/g, ' ').replace(/\s{2,}/g, ' ').replace(/^[\s\-–,|/.]+|[\s\-–,|/]+$/g, '').trim();
    return n;
}
function dhFnmPlan() {
    const out = [];
    products.forEach(p => {
        const terms = dhFnmTerms(p); if (!terms.length) return;
        const nn = dhFnmClean(p.name, terms), old = String(p.name || '').trim();
        if (nn && nn !== old && nn.length >= 2 && /[A-Za-z0-9؀-ۿ]/.test(nn)) out.push({ p, old, nn, f: dispForm(p) });
    });
    return out.sort((a, b) => a.old.localeCompare(b.old));
}
function dhRenderFnm(el) {
    const plan = dhFnmPlan(), on = plan.filter(r => !dhFnmOff.has(r.p.id)).length;
    const row = r => `<div class="dh-row"><div class="dh-sub" dir="ltr"><span style="text-decoration:line-through;opacity:.65">${dhEsc(r.old)}</span></div>
        <div class="dh-sub" dir="ltr"><b>${dhEsc(r.nn)}</b> <span style="opacity:.7">| ${dhEsc(r.f)}</span></div>
        <div class="qk-row"><div><small>تنظيف هذه المادة</small></div><label class="nd-chk"><input type="checkbox" ${dhFnmOff.has(r.p.id) ? '' : 'checked'} onchange="dhFnmPick(${r.p.id},this.checked)"><i></i></label></div></div>`;
    el.innerHTML = `${dhHead('✂️ إزالة الشكل الدوائي من الاسم', true)}
    <div class="tr-prog">تُزال كلمة الشكل الدوائي (مثل Tablet أو Syrup) من الاسم التجاري فقط إذا كان الشكل نفسه مختاراً في حقل «الشكل الدوائي»، ويبقى الشكل في حقله. راجع القائمة وعطّل ما لا تريد تغييره، ثم اضغط حفظ.</div>
    <div class="tr-list">${plan.length ? plan.slice(0, 400).map(row).join('') + (plan.length > 400 ? `<div class="dh-sub" style="padding:8px 4px">تُعرض أول 400 للمراجعة، والتطبيق يشمل كل ${fmtNum(plan.length)} مادة.</div>` : '') + (plan.length > 300 ? `<div class="dh-sub" style="padding:8px 4px">يظهر أول 300 فقط من ${fmtNum(plan.length)}. بعد حفظ هذه الدفعة تظهر البقية.</div>` : '') : '<div class="dh-sub" style="padding:16px">لا توجد مواد فيها شكل دوائي مكرر في الاسم.</div>'}</div>
    <div class="tr-foot"><button type="button" class="tr-apply" id="dhFnmBtn" onclick="dhFnmApply()">💾 حفظ التنظيف (${fmtNum(Math.min(on, 300))})</button></div>`;
}
function dhFnmPick(id, v) { if (v) dhFnmOff.delete(id); else dhFnmOff.add(id); const b = document.getElementById('dhFnmBtn'); if (b) b.textContent = `💾 حفظ التنظيف (${fmtNum(dhFnmPlan().slice(0, 300).filter(r => !dhFnmOff.has(r.p.id)).length)})`; }
async function dhFnmApply() {
    if (!writesAllowed()) return;
    const upd = dhFnmPlan().slice(0, 300).filter(r => !dhFnmOff.has(r.p.id));
    if (!upd.length) { Swal.fire({ icon: 'info', title: 'لا توجد تعديلات للحفظ', timer: 1600, showConfirmButton: false }); return; }
    if (!(await askSure('تنظيف ' + fmtNum(upd.length) + ' اسماً؟', 'سيُحذف الشكل الدوائي المكرر من الاسم التجاري للمواد المحددة فقط، ويبقى في حقل الشكل الدوائي.', 'نعم، نظّف'))) return;
    upd.forEach(r => { r.p.name = r.nn; });
    const ok = await saveProductsPub(upd.map(r => r.p));
    if (!ok) { upd.forEach(r => { r.p.name = r.old; }); return; }
    upd.forEach(r => { try { logAction('edit', r.p, [{ f: 'الاسم (إزالة الشكل المكرر)', from: r.old, to: r.nn }]); } catch (e) { /* تجاهل */ } });
    try { renderAll(); } catch (e) { /* تجاهل */ }
    Swal.fire({ icon: 'success', title: 'تم تنظيف ' + fmtNum(upd.length) + ' اسماً', toast: true, position: 'bottom', showConfirmButton: false, timer: 2200 });
    dhRender();
}


// ---------- حجم الجزء التلقائي: عدد حبات العبوة ÷ عدد الأجزاء (للمواد بلا حجم جزء فقط) ----------
let dhPszOff = new Set(), dhPszOn = new Set();   // المواد التي لها قيمة قديمة (Strip...) لا تُطبَّق إلا إذا فعّلها المستخدم
function dhPszIs(r) { return !dhPszOff.has(r.p.id); }
function dhPszPlan() {
    const out = [];
    products.forEach(p => {
        if (!hasRetail(p)) return;
        const cur = String(p.subType || '').trim();
        if (/^\d+(\.\d+)?$/.test(cur)) return;          // رقم موجود أصلاً
        const v = partSizeCalc(p.meta, p.subCount); if (v) out.push({ p, v, cur });
    });
    return out.sort((a, b) => String(a.p.name).localeCompare(String(b.p.name)));
}
function dhRenderPsz(el) {
    const plan = dhPszPlan(), on = plan.filter(dhPszIs).length;
    const row = r => `<div class="dh-row"><div class="dh-sub" dir="ltr"><b>${dhEsc(r.p.name)}</b> <span style="opacity:.7">| ${dhEsc(r.p.meta)} ÷ ${fmtNum(subCountOf(r.p))}</span></div>
        <div class="dh-sub" dir="ltr">${r.cur ? dhEsc(r.cur) + ' ' : ''}← <b>${dhEsc(r.v)}</b></div>
        <div class="qk-row"><div><small>تطبيق على هذه المادة</small></div><label class="nd-chk"><input type="checkbox" ${dhPszIs(r) ? 'checked' : ''} onchange="dhPszPick(${r.p.id},this.checked)"><i></i></label></div></div>`;
    el.innerHTML = `${dhHead('🧩 حجم الجزء التلقائي', true)}
    <div class="tr-prog">يُحسب حجم الجزء من عدد حبات العبوة مقسوماً على عدد الأجزاء، للمواد المقسومة بالتساوي. تُستبدل القيم القديمة (مثل Strip وVial) بالحجم المحسوب، والكل مفعّل افتراضياً ويمكنك تعطيل ما لا تريد. المواد التي لا تنقسم عبوتها بالتساوي أو عبوتها نصية تبقى كما هي. ثم اضغط حفظ.</div>
    <div class="tr-list">${plan.length ? plan.slice(0, 400).map(row).join('') + (plan.length > 400 ? `<div class="dh-sub" style="padding:8px 4px">تُعرض أول 400 للمراجعة، والتطبيق يشمل كل ${fmtNum(plan.length)} مادة.</div>` : '') : '<div class="dh-sub" style="padding:16px">لا توجد مواد تحتاج حجم جزء.</div>'}</div>
    <div class="tr-foot"><button type="button" class="tr-apply" id="dhPszBtn" onclick="dhPszApply()">💾 تطبيق على ${fmtNum(on)} مادة</button></div>`;
}
function dhPszPick(id, v) { if (v) { dhPszOff.delete(id); dhPszOn.add(id); } else { dhPszOff.add(id); dhPszOn.delete(id); } const b = document.getElementById('dhPszBtn'); if (b) b.textContent = `💾 تطبيق على ${fmtNum(dhPszPlan().filter(dhPszIs).length)} مادة`; }
async function dhPszApply() {
    if (!writesAllowed()) return;
    const upd = dhPszPlan().filter(dhPszIs);
    if (!upd.length) { Swal.fire({ icon: 'info', title: 'لا توجد تعديلات للحفظ', timer: 1600, showConfirmButton: false }); return; }
    if (!(await askSure('تطبيق حجم الجزء على ' + fmtNum(upd.length) + ' مادة؟', 'يُستبدل حجم الجزء القديم (مثل Strip) بالحجم المحسوب من العبوة ÷ عدد الأجزاء للمواد المحددة فقط.', 'نعم، طبّق'))) return;
    const h = Prog.open('تطبيق حجم الجزء', { text: fmtNum(upd.length) + ' مادة' });
    let done = 0, failed = false;
    for (let i = 0; i < upd.length; i += 300) {
        const part = upd.slice(i, i + 300);
        part.forEach(r => { r.p.subType = r.v; });
        const ok = await saveProductsPub(part.map(r => r.p));
        if (!ok) { part.forEach(r => { r.p.subType = r.cur; }); failed = true; break; }
        part.forEach(r => { try { logAction('edit', r.p, [{ f: 'حجم الجزء (تعبئة تلقائية)', from: r.cur, to: r.v }]); } catch (e) { /* تجاهل */ } });
        done += part.length;
    }
    Prog.end(h, failed ? 'err' : 'ok', failed ? 'توقف بعد ' + fmtNum(done) + ' مادة' : 'تم تطبيق ' + fmtNum(done) + ' مادة');
    try { renderAll(); } catch (e) { /* تجاهل */ }
    dhRender();
}


// تحويل رجعي تلقائي لحجم الجزء (يعمل مرة عند فتح التطبيق للمدير إن وُجدت مواد قابلة للحساب)
let _pszAuto = false;
async function partRetroRun() {
    if (_pszAuto) return; _pszAuto = true;
    if (typeof userRole === 'undefined' || userRole !== 'owner' || !cloudReady() || !products.length) { _pszAuto = false; return; }
    if (typeof recvOnly === 'function' && recvOnly()) { _pszAuto = false; return; }   // الحاسبة لا تكتب في السحابة
    if (!writesAllowed()) { _pszAuto = false; return; }
    const upd = []; products.forEach(p => { if (!hasRetail(p)) return; const old = String(p.subType || '').trim(); if (partNorm(p)) upd.push({ p, old, v: p.subType }); });
    if (!upd.length) return;
    const h = Prog.open('تحويل حجم الجزء تلقائياً', { text: fmtNum(upd.length) + ' مادة' });
    let done = 0;
    try {
        for (let i = 0; i < upd.length; i += 300) {
            const part = upd.slice(i, i + 300), ok = await saveProductsPub(part.map(r => r.p));
            if (!ok) { upd.slice(done).forEach(r => { r.p.subType = r.old; }); break; }   // الدفعة الفاشلة وما بعدها (عُدّلت محلياً عند البناء) تعود لقيمتها
            part.forEach(r => { try { logAction('edit', r.p, [{ f: 'حجم الجزء (تحويل تلقائي)', from: r.old, to: r.v }]); } catch (e) { /* تجاهل */ } });
            done += part.length;
        }
    } catch (e) { /* تجاهل */ }
    Prog.end(h, done === upd.length ? 'ok' : 'err', done === upd.length ? 'تم تحويل ' + fmtNum(done) + ' مادة' : 'تعذر إكمال التحويل');
    try { renderAll(); } catch (e) { /* تجاهل */ }
}
{ let tries = 0; const iv = setInterval(() => { tries++; if (tries > 40) return clearInterval(iv); if (typeof cloudReady === 'function' && cloudReady() && typeof products !== 'undefined' && products.length && typeof userRole !== 'undefined' && userRole === 'owner') { clearInterval(iv); setTimeout(partRetroRun, 4000); } }, 3000); }

// تحميل قاعدة الأدوية المرجعية بصمت بعد فتح التطبيق (للبحث بالأسماء العربية وبالمرض)
setTimeout(() => { try { (window.requestIdleCallback || (f => setTimeout(f, 800)))(() => drugDbLoad()); } catch (e) { /* تجاهل */ } }, 4000);

// ---------- فحص جودة المواد الفعالة: إملاء متعدد للمادة نفسها + أسماء غير معروفة قريبة من اسم معروف ----------
async function dhQualityScan() {
    const hp = Prog.start('فحص جودة المواد الفعالة', { text: 'تحميل القاعدة المرجعية...' });
    await dhDbLoad(); dhDbSet = null; if (window.DRUGDB) dhDbKnown('x');
    hp.set(null, 'جارٍ الفحص...');
    const fixes = [];   // {p, from, to, why}
    // 1) تعدد الإملاء/الحالة لنفس المادة: نعتمد الأكثر استعمالاً
    const norm = s => String(s || '').toLowerCase().replace(/[^a-z0-9\u0600-\u06ff]+/g, '');
    const groups = new Map();
    products.forEach(p => { const a = dhStripStr(p.activeIngredient); if (!a) return; const k = norm(a); let g = groups.get(k); if (!g) groups.set(k, g = new Map()); g.set(a, (g.get(a) || 0) + 1); });
    const canon = new Map();
    groups.forEach((g, k) => { if (g.size > 1) canon.set(k, [...g.entries()].sort((x, y) => y[1] - x[1])[0][0]); });
    products.forEach(p => { const a = dhStripStr(p.activeIngredient); if (!a) return; const c = canon.get(norm(a)); if (c && c !== a) fixes.push({ p, from: a, to: c, why: 'إملاء مختلف' }); });
    // 2) أجزاء غير معروفة بالقاعدة المرجعية وقريبة (حرفان كحد أقصى) من اسم معروف
    const known = dhDbSet ? [...dhDbSet] : [], cache = new Map();
    const near = w => { if (cache.has(w)) return cache.get(w); let best = null, bd = 3; if (w.length >= 5) for (const k of known) { const d = editDistanceWithin(w, k, 2); if (d < bd) { bd = d; best = k; if (d === 1) break; } } cache.set(w, best); return best; };
    if (known.length) products.forEach(p => {
        const a = dhStripStr(p.activeIngredient); if (!a || fixes.some(f => f.p === p)) return;
        let out = a, changed = false;
        a.split('+').forEach(part => { const w = part.replace(/\([^)]*\)/g, ' ').replace(/\s+/g, ' ').trim(); const lw = w.toLowerCase(); if (!lw || dhDbSet.has(lw)) return; const b = near(lw); if (b) { out = out.replace(part.trim(), b.charAt(0).toUpperCase() + b.slice(1)); changed = true; } });
        if (changed) fixes.push({ p, from: a, to: out, why: 'قريب من اسم معروف' });
    });
    hp.ok(fixes.length ? 'وُجد ' + fmtNum(fixes.length) + ' تصحيح مقترح' : 'لا توجد أخطاء ظاهرة');
    if (!fixes.length) { Swal.fire({ icon: 'success', title: 'لا توجد أخطاء ظاهرة', text: 'المواد الفعالة متسقة مع القاعدة المرجعية.', confirmButtonColor: '#0f1c38', confirmButtonText: 'حسناً' }); return; }
    const rows = fixes.slice(0, 40).map(f => `<div class="lbl-irow"><div class="lbl-iin"><span dir="auto">${escapeHtml(f.p.name)}</span><small dir="ltr">${escapeHtml(f.from)} ← ${escapeHtml(f.to)} · ${f.why}</small></div></div>`).join('');
    const r = await Swal.fire({ title: 'فحص الجودة', html: `<div style="text-align:right;font-size:.85rem">وُجد <b>${fmtNum(fixes.length)}</b> تصحيح مقترح${fixes.length > 40 ? ' (المعروض 40)' : ''}. تُجهَّز التصحيحات للمراجعة ولا تُحفظ إلا بعد ضغط «حفظ».</div><div class="lbl-ilist" style="margin-top:10px">${rows}</div>`, showCancelButton: true, confirmButtonText: 'تجهيز التصحيحات', cancelButtonText: 'إغلاق', confirmButtonColor: '#0f1c38' });
    if (!r.isConfirmed) return;
    fixes.forEach(f => { const e = dhEdits.get(f.p.id) || {}; e.ai = f.to; e.aiGen = true; dhEdits.set(f.p.id, e); });
    dhRender();
}


// ---------- سجل البدائل: ربط يدوي بين المواد المتماثلة (p.subGid)، ويعتمد عليه تنبيه الاستبدال عند البيع ----------
const DH_ALTREJ_LS = 'diwanSubRej';
let dhAltTab = 'sug', dhAltView = [];
const dhAltOff = new Set();   // مواد استبعدها المستخدم من مجموعة مقترحة (لا تُربط عند الاعتماد)
function dhAltCnt(g) { return g.ps.filter(p => !dhAltOff.has(p.id)).length; }
function dhAltTog(id, gi) {
    if (dhAltOff.has(id)) dhAltOff.delete(id); else dhAltOff.add(id);
    const row = document.querySelector('.dh-altg[data-gi="' + gi + '"]'); if (!row) return;
    const b = row.querySelector('.dh-altm[data-id="' + id + '"]'); if (b) { const on = !dhAltOff.has(id); b.classList.toggle('off', !on); b.setAttribute('aria-checked', on ? 'true' : 'false'); }
    const g = dhAltView[gi]; if (!g) return; const n = dhAltCnt(g), ok = row.querySelector('.dh-ok');
    if (ok) { ok.disabled = n < 2; ok.textContent = 'اعتماد (' + fmtNum(n) + ')'; }
}
function dhAltRejList() { try { const a = JSON.parse(localStorage.getItem(DH_ALTREJ_LS)); return Array.isArray(a) ? a : []; } catch (e) { return []; } }
function dhAltSig(p) {   // مادة فعالة + تركيز؛ لا تُقترح مواد بتركيزين مختلفين معاً
    const k = typeof ingredientKey === 'function' ? ingredientKey(p.activeIngredient) : '', s = typeof spStrSig === 'function' ? spStrSig(p) : '';
    return k && s ? k + '#' + s : '';
}
function dhAltGroups() {
    const m = new Map();
    products.filter(p => !p.arch && p.subGid).forEach(p => { if (!m.has(p.subGid)) m.set(p.subGid, []); m.get(p.subGid).push(p); });
    return [...m.entries()].map(([gid, ps]) => ({ gid, ps }));
}
function dhAltSug() {
    const m = new Map(), rej = new Set(dhAltRejList());
    products.filter(p => !p.arch && dhHas(p)).forEach(p => { const s = dhAltSig(p); if (!s) return; if (!m.has(s)) m.set(s, []); m.get(s).push(p); });
    return [...m.entries()].filter(([s, ps]) => ps.length >= 2 && !rej.has(s) && !ps.every(p => p.subGid && p.subGid === ps[0].subGid)).map(([sig, ps]) => ({ sig, ps }));
}
function dhAltNone() {
    const inSug = new Set(); dhAltSug().forEach(g => g.ps.forEach(p => inSug.add(p.id)));
    return products.filter(p => !p.arch && dhHas(p) && !p.subGid && !inSug.has(p.id));
}
function dhAltNoAI() { return products.filter(p => !p.arch && !dhHas(p)); }
function dhAltTabSet(t) { dhAltTab = t; dhShown = 40; dhRender(); }
function dhAltNm(p) { return `<span class="dh-alm" dir="ltr">${dhEsc(p.name || '')}</span>`; }
function dhRenderAlt(el) {
    const sug = dhAltSug(), ok = dhAltGroups(), none = dhAltNone(), noai = dhAltNoAI();
    const T = [['sug', 'مقترحة', sug.length], ['ok', 'معتمدة', ok.length], ['none', 'بلا بديل', none.length], ['noai', 'بلا مادة فعالة', noai.length]];
    const tabs = T.map(([k, t, n]) => `<button type="button" class="dc-chip ${k === dhAltTab ? 'on' : ''}" onclick="dhAltTabSet('${k}')">${t}<i>${fmtNum(n)}</i></button>`).join('');
    let body = '', note = '';
    if (dhAltTab === 'sug') {
        dhAltView = sug; note = 'مواد بنفس المادة الفعالة والتركيز. المواد المعلَّمة تُعتمد بدائل ويظهر تنبيهها عند البيع؛ المس أي مادة ليست بديلاً لاستبعادها قبل الاعتماد.';
        body = sug.slice(0, dhShown).map((g, i) => {
            const forms = new Set(g.ps.map(p => dispForm(p)).filter(Boolean)), n = dhAltCnt(g);
            const rows = g.ps.map(p => { const on = !dhAltOff.has(p.id), det = [dispForm(p), p.brand || p.company || '', 'المخزون ' + fmtNum(parseInt(p.qty) || 0)].filter(Boolean).join(' · ');
                return `<button type="button" role="checkbox" aria-checked="${on}" class="dh-altm ${on ? '' : 'off'}" data-id="${p.id}" onclick="dhAltTog(${p.id}, ${i})"><span class="dh-tick" aria-hidden="true"></span><span class="dh-alx">${dhAltNm(p)}<small>${dhEsc(det)}</small></span>${on ? '' : '<em class="dh-exc">مستبعدة</em>'}</button>`; }).join('');
            return `<div class="dh-row dh-altg" data-gi="${i}"><div class="dh-sub">${dhEsc(g.ps[0].activeIngredient || '')}</div>${forms.size > 1 ? '<div class="dh-warn">تنبيه: أشكال دوائية مختلفة في المجموعة</div>' : ''}${rows}
            <div class="dh-altb"><button type="button" class="dh-ab dh-ok" ${n < 2 ? 'disabled' : ''} onclick="dhAltOk(${i})">اعتماد (${fmtNum(n)})</button><button type="button" class="dh-ab no" onclick="dhAltRej(${i})">ليست بدائل</button></div></div>`; }).join('');
        } else if (dhAltTab === 'ok') {
        dhAltView = ok; note = 'مجموعات مربوطة. عند إضافة مادة منها للفاتورة يُسأل البائع إن وُجد بديل ينتهي أبكر.';
        body = ok.slice(0, dhShown).map((g, i) => `<div class="dh-row dh-altg">${g.ps.map(p => `<div class="dh-altm">${dhAltNm(p)}<button type="button" class="dh-xx" onclick="dhAltDrop(${i},${p.id})" aria-label="إزالة">✕</button></div>`).join('')}
            <div class="dh-altb"><button type="button" class="dh-ab" onclick="dhAltAdd(${i})">إضافة مادة</button><button type="button" class="dh-ab no" onclick="dhAltUnlink(${i})">فك الربط</button></div></div>`).join('');
    } else if (dhAltTab === 'none') {
        dhAltView = none; note = 'مواد لها مادة فعالة ولا توجد مادة مطابقة لها. اربطها يدوياً بمادة تراها بديلاً.';
        body = none.slice(0, dhShown).map((p, i) => `<div class="dh-row dh-altr">${dhAltNm(p)}<button type="button" class="dh-ab" onclick="dhAltLinkOne(${i})">ربط</button></div>`).join('');
    } else {
        dhAltView = noai; note = 'مواد بلا مادة فعالة، لا يمكن اقتراح بدائل لها قبل إكمالها.';
        body = `<button type="button" class="dh-ab dh-wide" onclick="dhGo('ing')">إكمال المادة الفعالة</button>` + noai.slice(0, dhShown).map(p => `<div class="dh-row dh-altr">${dhAltNm(p)}</div>`).join('');
    }
    const total = dhAltView.length;
    el.innerHTML = `${dhHead('🔗 سجل البدائل', true)}<div class="dh-body"><div class="sec-tabs dh-tabs2">${tabs}</div>
        <div class="tr-prog">${note}</div>
        <div class="tr-list">${body || '<div class="sec-empty">لا توجد عناصر</div>'}${total > dhShown ? `<button type="button" class="dh-ab dh-wide" onclick="dhMore()">عرض المزيد</button>` : ''}</div></div>`;
}
// يربط المواد بمجموعة واحدة: تُدمج المجموعات الموجودة لأي منها، وتحفظ مع تسجيل التعديل
async function dhAltLinkIds(ids, gid) {
    if (!writesAllowed()) return false;
    const ps = ids.map(id => products.find(x => x.id === id)).filter(Boolean); if (ps.length < 2 && !gid) return false;
    const old = new Set(ps.map(p => p.subGid).filter(Boolean)); if (gid) old.add(gid);
    gid = gid || [...old][0] || 'g' + Date.now().toString(36);
    const touched = new Map(); ps.forEach(p => touched.set(p.id, p));
    products.forEach(p => { if (p.subGid && old.has(p.subGid)) touched.set(p.id, p); });
    const list = [...touched.values()], before = new Map(list.map(p => [p.id, p.subGid || '']));
    list.forEach(p => { p.subGid = gid; });
    const ok = await saveProductsPub(list);
    if (!ok) { list.forEach(p => { if (before.get(p.id)) p.subGid = before.get(p.id); else delete p.subGid; }); return false; }
    list.forEach(p => { try { logAction('edit', p, [{ f: 'سجل البدائل', from: before.get(p.id), to: gid }]); } catch (e) { /* تجاهل */ } });
    return true;
}
async function dhAltOk(i) {
    const g = dhAltView[i]; if (!g) return;
    const ids = g.ps.filter(p => !dhAltOff.has(p.id)).map(p => p.id);
    if (ids.length < 2) return;
    if (await dhAltLinkIds(ids)) { ids.forEach(id => dhAltOff.delete(id)); dhRender(); }
}
async function dhAltRej(i) {
    const g = dhAltView[i]; if (!g) return;
    const r = await Swal.fire({ icon: 'question', title: 'استبعاد هذه المجموعة؟', text: 'لن تُقترح مرة أخرى.', showCancelButton: true, confirmButtonText: 'نعم، استبعد', cancelButtonText: 'إلغاء' });
    if (!r.isConfirmed) return;
    const a = dhAltRejList(); a.push(g.sig); try { localStorage.setItem(DH_ALTREJ_LS, JSON.stringify(a)); } catch (e) { /* تجاهل */ }
    dhRender();
}
async function dhAltAdd(i) {
    const g = dhAltView[i]; if (!g) return;
    const id = await lkPick('اختر المادة المراد إضافتها'); if (!id) return;
    if (g.ps.some(p => p.id === id)) { Swal.fire({ icon: 'info', title: 'المادة موجودة بالمجموعة', timer: 1600, showConfirmButton: false }); return; }
    if (await dhAltLinkIds([id], g.gid)) dhRender();
}
async function dhAltLinkOne(i) {
    const p = dhAltView[i]; if (!p) return;
    const id = await lkPick('اختر المادة البديلة'); if (!id) return;
    if (id === p.id) { Swal.fire({ icon: 'info', title: 'اختر مادة أخرى', timer: 1600, showConfirmButton: false }); return; }
    if (await dhAltLinkIds([p.id, id])) dhRender();
}
async function dhAltDrop(i, pid) {
    const g = dhAltView[i], p = products.find(x => x.id === pid); if (!g || !p) return;
    const r = await Swal.fire({ icon: 'warning', title: 'إزالة المادة من المجموعة؟', text: p.name || '', showCancelButton: true, confirmButtonText: 'نعم، أزل', cancelButtonText: 'إلغاء' });
    if (!r.isConfirmed || !writesAllowed()) return;
    const was = p.subGid; delete p.subGid;
    const alone = g.ps.filter(x => x.id !== pid), rest = alone.length === 1 ? alone[0] : null, was2 = rest ? rest.subGid : '';
    if (rest) delete rest.subGid;   // مادة وحيدة لا تشكّل مجموعة
    if (!(await saveProductsPub(rest ? [p, rest] : [p]))) { p.subGid = was; if (rest) rest.subGid = was2; return; }
    try { logAction('edit', p, [{ f: 'سجل البدائل', from: was, to: '' }]); } catch (e) { /* تجاهل */ }
    dhRender();
}
async function dhAltUnlink(i) {
    const g = dhAltView[i]; if (!g) return;
    const r = await Swal.fire({ icon: 'warning', title: 'فك ربط المجموعة؟', text: g.ps.length + ' مواد ستصبح بلا ربط.', showCancelButton: true, confirmButtonText: 'نعم، فك', cancelButtonText: 'إلغاء' });
    if (!r.isConfirmed || !writesAllowed()) return;
    const was = g.gid; g.ps.forEach(p => { delete p.subGid; });
    if (!(await saveProductsPub(g.ps))) { g.ps.forEach(p => { p.subGid = was; }); return; }
    g.ps.forEach(p => { try { logAction('edit', p, [{ f: 'سجل البدائل', from: was, to: '' }]); } catch (e) { /* تجاهل */ } });
    dhRender();
}

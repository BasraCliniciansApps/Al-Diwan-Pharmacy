// =====================================================================
// استثناء مواد من «تسوية السعر»: المادة المستثناة لا يُزاد سعرها عند التسوية (مثل السرنجة 125 تبقى 125).
// الحالة تُحفظ على المادة نفسها (noRound) فتتزامن بين الأجهزة وتحترمها شاشة البيع في كل جهاز.
// الخصم (إن لزم) يبقى يعمل؛ المستثنى فقط لا يتغير سعره.
// =====================================================================
(function () {
    'use strict';
    const esc = s => (typeof escapeHtml === 'function' ? escapeHtml(s) : String(s));
    const list = () => (typeof products !== 'undefined' ? products : []).filter(p => p && p.noRound && !p.arch);
    window.rnExcluded = p => !!(p && p.noRound);

    function rnHtml() {
        const l = list().sort((a, b) => String(a.name || '').localeCompare(String(b.name || ''), 'ar'));
        return `<input type="search" class="rn-q" autocomplete="off" placeholder="ابحث باسم المادة لاستثنائها من التسوية" oninput="rnSearch(this)">
<div class="rn-res" hidden></div>
<div class="rn-list">${l.length ? l.map(p => `<div class="rn-it"><span dir="ltr">${esc(dispName(p, false))}</span><button type="button" class="rn-x" aria-label="إزالة الاستثناء" onclick="rnRemove(${p.id})">✕</button></div>`).join('') : '<div class="rn-empty">لا توجد مواد مستثناة.</div>'}</div>`;
    }
    window.rnRender = function () { document.querySelectorAll('.rn-box').forEach(c => { c.innerHTML = rnHtml(); }); };
    window.rnSearch = function (inp) {
        const box = inp.closest('.rn-box'), res = box.querySelector('.rn-res'), q = normSearch(inp.value), tk = q ? q.split(' ') : [];
        if (!tk.length) { res.hidden = true; res.innerHTML = ''; return; }
        const out = [];
        products.forEach(p => { if (p.arch || p.noRound) return; const s = searchScore(p, q, tk); if (s > 0) out.push([p, s]); });
        out.sort((a, b) => b[1] - a[1]);
        res.innerHTML = out.slice(0, 8).map(([p]) => `<button type="button" class="rn-r" onclick="rnAdd(${p.id})"><span dir="ltr">${esc(dispName(p, false))}</span></button>`).join('') || '<div class="rn-empty">لا نتائج.</div>';
        res.hidden = false;
    };
    window.rnAdd = async function (id) {
        const p = products.find(x => x.id === id); if (!p) return;
        p.noRound = true; saveLocal();
        const ok = await saveProductsPub([p]);
        if (!ok) { delete p.noRound; saveLocal(); }
        rnRender();
    };
    window.rnRemove = async function (id) {
        const p = products.find(x => x.id === id); if (!p) return;
        if (!(await askSure('إزالة الاستثناء؟', 'ستعود المادة «' + dispName(p, false) + '» تدخل في تسوية السعر.', 'نعم، أزل'))) return;
        delete p.noRound; saveLocal();
        const ok = await saveProductsPub([p]);
        if (!ok) { p.noRound = true; saveLocal(); }
        rnRender();
    };
    document.addEventListener('diwan:product', () => { try { rnRender(); } catch (e) { /* تجاهل */ } });
    window.addEventListener('load', () => setTimeout(() => { try { rnRender(); } catch (e) { /* تجاهل */ } }, 1500));
})();

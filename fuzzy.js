/* =====================================================
   بحث متسامح مع الأخطاء الإملائية (مشترك بين صفحات التطبيق)
   الواجهة:  window.Fuzzy = { norm, fold, osa, tol, build, search }
   - norm(s)   تطبيع عربي/لاتيني (تشكيل، تطويل، أرقام، همزات، «ال» ...) ويفصل الرقم عن الحرف
   - fold(s)   norm ثم طيّ صوتي لاتيني (ph→f, c→k, y→i, z→s, x→ks, q→k, p→b, v→f) ودمج الحرف المكرر
   - osa(a,b,max) مسافة Damerau-OSA بسقف مبكر (تُرجع max+1 إن تجاوزت)
   - tol(len)  التسامح: 0 حتى 3 أحرف، 1 للأربعة إلى الستة، 2 للسبعة فأكثر
   - build(items, getText)  يبني فهرساً (قاموس كلمات فريدة يشير إلى المواد)
   - search(index, query, opts)  → { mode:'text'|'near'|'none', items:[], idx:[], total }
        text: تطابق نصي (كل كلمات الاستعلام موجودة كجزء من نص المادة)
        near: «هل تقصد» حين لا يوجد تطابق نصي، حتى 8 نتائج مرتبة بالقرب
        opts.accept(item, i) مرشّح يُطبَّق على النتائج المعروضة فقط (mode يُحسب على كل المواد)
        opts.limit حد نتائج near (الافتراضي 8)
   ===================================================== */
(function (root) {
    'use strict';
    var NEAR_LIMIT = 8, MAX_RATIO = 0.25, MAX_TIES = 8;

    function norm(s) {
        s = String(s == null ? '' : s).toLowerCase();
        try { s = s.normalize('NFD'); } catch (e) { /* قديم */ }
        s = s.replace(/[̀-ًͯ-ٰٟۖ-ۭـ]/g, '');          // تشكيل وتطويل وعلامات
        s = s.replace(/[٠-٩]/g, function (c) { return String(c.charCodeAt(0) - 0x660); })
             .replace(/[۰-۹]/g, function (c) { return String(c.charCodeAt(0) - 0x6F0); });
        s = s.replace(/[أإآٱ]/g, 'ا')                                 // أ إ آ ٱ ← ا
             .replace(/[ىیئ]/g, 'ي')                                       // ى ی ئ ← ي
             .replace(/ة/g, 'ه')                                                     // ة ← ه
             .replace(/ؤ/g, 'و')                                                     // ؤ ← و
             .replace(/ء/g, '')                                                           // ء محذوفة
             .replace(/ڤ/g, 'ف').replace(/پ/g, 'ب')                        // ڤ←ف پ←ب
             .replace(/چ/g, 'ج').replace(/[گک]/g, 'ك');               // چ←ج گ←ك ک←ك
        s = s.replace(/[^a-z0-9؀-ۿ]+/g, ' ');
        s = s.replace(/([0-9])(?=[a-z؀-ۿ])/g, '$1 ').replace(/([a-z؀-ۿ])(?=[0-9])/g, '$1 ');   // 500mg ← 500 mg
        var w = s.split(' '), out = [];
        for (var i = 0; i < w.length; i++) { var x = w[i]; if (!x) continue; if (x.length >= 4 && x.charCodeAt(0) === 0x627 && x.charCodeAt(1) === 0x644) x = x.slice(2); out.push(x); }   // «ال» من أول الكلمة
        return out.join(' ');
    }
    function phon(s) {   // s مُطبَّعة
        return s.replace(/ph/g, 'f').replace(/ck/g, 'k').replace(/c/g, 'k').replace(/y/g, 'i').replace(/z/g, 's')
                .replace(/x/g, 'ks').replace(/q/g, 'k').replace(/p/g, 'b').replace(/v/g, 'f')
                .replace(/([a-z؀-ۿ])\1+/g, '$1');
    }
    function fold(s) { return phon(norm(s)); }
    function tol(len) { return len <= 3 ? 0 : len <= 6 ? 1 : 2; }

    var R0 = new Int32Array(160), R1 = new Int32Array(160), R2 = new Int32Array(160);
    function osa(a, b, max) {
        var n = a.length, m = b.length;
        if (Math.abs(n - m) > max) return max + 1;
        if (a === b) return 0;
        if (!n || !m) return Math.max(n, m) <= max ? Math.max(n, m) : max + 1;
        if (m > 150 || n > 150) return max + 1;
        var p2 = R0, p1 = R1, c = R2, tmp, j, i, v, rowMin;
        for (j = 0; j <= m; j++) p1[j] = j;
        for (i = 1; i <= n; i++) {
            c[0] = i; rowMin = i;
            var ai = a.charCodeAt(i - 1);
            for (j = 1; j <= m; j++) {
                var bj = b.charCodeAt(j - 1);
                v = p1[j - 1] + (ai === bj ? 0 : 1);
                if (p1[j] + 1 < v) v = p1[j] + 1;
                if (c[j - 1] + 1 < v) v = c[j - 1] + 1;
                if (i > 1 && j > 1 && ai === b.charCodeAt(j - 2) && a.charCodeAt(i - 2) === bj && p2[j - 2] + 1 < v) v = p2[j - 2] + 1;
                c[j] = v; if (v < rowMin) rowMin = v;
            }
            if (rowMin > max) return max + 1;
            tmp = p2; p2 = p1; p1 = c; c = tmp;
        }
        return p1[m] > max ? max + 1 : p1[m];
    }

    function build(items, getText) {
        var N = items.length, hay = new Array(N), dict = new Map(), i, k;
        for (i = 0; i < N; i++) {
            var t = norm(getText ? getText(items[i]) : items[i]); hay[i] = t;
            var ws = phon(t).split(' '), seen = {};
            for (k = 0; k < ws.length; k++) {
                var w = ws[k]; if (!w || seen[w]) continue; seen[w] = 1;
                var l = dict.get(w); if (l) l.push(i); else dict.set(w, [i]);
            }
        }
        return { items: items, hay: hay, dict: dict, words: Array.from(dict.keys()), n: N };
    }

    // كلمات القاموس القريبة من كلمة الاستعلام (مطويّة): تُرجع { d, words } أو null إن لم توجد/كانت ملتبسة
    function nearWords(index, t, origLen) {
        var lt = t.length, tl = tol(origLen), exact = [], best = 99, bw = [], words = index.words, i, w, d, d2;
        if (lt < 3 && lt < origLen) return null;     // كلمة انهارت بالطيّ (مثل vvvvvv ← f): لا تصلح للتقريب
        for (i = 0; i < words.length; i++) {
            w = words[i];
            if (w.indexOf(t) >= 0) { exact.push(w); continue; }
            if (!tl || exact.length) continue;     // وُجد تطابق مطوي: لا حاجة للمسافة
            var lw = w.length;
            d = (lw - lt <= tl && lt - lw <= tl) ? osa(t, w, tl) : tl + 1;
            if (lw > lt) { d2 = osa(t, w.slice(0, lt + 1), tl); if (d2 < d) d = d2; }       // كتابة جزئية مع خطأ
            if (d > tl || d / lt > MAX_RATIO) continue;
            if (d < best) { best = d; bw = [w]; } else if (d === best) bw.push(w);
        }
        if (exact.length) return { d: 0, words: exact };
        if (!bw.length || bw.length > MAX_TIES) return null;
        return { d: best, words: bw };
    }

    function search(index, query, opts) {
        opts = opts || {};
        var q = norm(query), toks = q ? q.split(' ') : [], N = index.n, accept = opts.accept, lim = opts.limit || NEAR_LIMIT, i, j;
        if (!toks.length) return { mode: 'none', items: [], idx: [], total: 0 };
        // 1) تطابق نصي
        var hits = [];
        for (i = 0; i < N; i++) { var h = index.hay[i], ok = true; for (j = 0; j < toks.length; j++) if (h.indexOf(toks[j]) < 0) { ok = false; break; } if (ok) hits.push(i); }
        if (hits.length) {
            var ti = accept ? hits.filter(function (x) { return accept(index.items[x], x); }) : hits;
            return { mode: 'text', items: ti.map(function (x) { return index.items[x]; }), idx: ti, total: hits.length };
        }
        // 2) «هل تقصد»: لكل كلمة استعلام مجموعة كلمات قريبة، والمادة يجب أن تحقق كل الكلمات
        var score = null;
        for (j = 0; j < toks.length; j++) {
            var nw = nearWords(index, phon(toks[j]), toks[j].length);
            if (!nw) return { mode: 'none', items: [], idx: [], total: 0 };
            var cur = new Map();
            for (i = 0; i < nw.words.length; i++) { var lst = index.dict.get(nw.words[i]); for (var k = 0; k < lst.length; k++) cur.set(lst[k], nw.d); }
            if (!score) score = cur;
            else { var nx = new Map(); cur.forEach(function (d, id) { if (score.has(id)) nx.set(id, score.get(id) + d); }); score = nx; }
            if (!score.size) return { mode: 'none', items: [], idx: [], total: 0 };
        }
        var arr = Array.from(score.keys()).sort(function (a, b) { return score.get(a) - score.get(b) || a - b; });
        var total = arr.length;
        if (accept) arr = arr.filter(function (x) { return accept(index.items[x], x); });
        arr = arr.slice(0, lim);
        return { mode: 'near', items: arr.map(function (x) { return index.items[x]; }), idx: arr, total: total };
    }

    var api = { norm: norm, fold: fold, osa: osa, tol: tol, build: build, search: search };
    if (typeof module !== 'undefined' && module.exports) module.exports = api;
    root.Fuzzy = api;
})(typeof window !== 'undefined' ? window : (typeof globalThis !== 'undefined' ? globalThis : this));

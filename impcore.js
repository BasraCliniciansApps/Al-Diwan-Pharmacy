/* =====================================================
   استيراد فاتورة المذخر: النواة الصرفة (بلا واجهة) — تحليل النص إلى أسطر ثم مطابقتها مع مواد المخزن
   الواجهة: ImpCore = { numOf, groupLines, parseLines, wordsFromPdfItems, keyOf, packOf, match, expiryOf }
   - words: [{t, l, t0, r, b}] كلمات مع مستطيلاتها (من ML Kit أو من طبقة نص PDF)
   - لا تعتمد على ترتيب الأعمدة: السطر يُحلَّل بالحساب (الكمية × السعر = القيمة)
   ===================================================== */
(function (root) {
    'use strict';
    var F = (typeof require === 'function' && typeof module !== 'undefined') ? require('./fuzzy.js') : root.Fuzzy;

    /* ---------- أرقام ---------- */
    var NUM_RE = /^[0-9٠-٩]{1,3}(?:[,'’٬.][0-9٠-٩]{3})+$|^[0-9٠-٩]+$/;
    function numOf(tok) {
        var s = String(tok || '').trim();
        if (!NUM_RE.test(s)) return null;
        s = s.replace(/[٠-٩]/g, function (c) { return String(c.charCodeAt(0) - 0x660); }).replace(/[,'’٬.]/g, '');
        var n = parseInt(s, 10);
        return isFinite(n) ? n : null;
    }

    /* ---------- تجميع الكلمات في أسطر (حسب المركز العمودي) ---------- */
    function groupLines(words) {
        var ws = (words || []).filter(function (w) { return w && w.t && String(w.t).trim() && w.r > w.l; });
        if (!ws.length) return [];
        var hs = ws.map(function (w) { return w.b - w.t0; }).sort(function (a, b) { return a - b; });
        var mh = hs[Math.floor(hs.length / 2)] || 10, tol = Math.max(3, mh * 0.6);
        ws.forEach(function (w) { w.cy = (w.t0 + w.b) / 2; });
        ws.sort(function (a, b) { return a.cy - b.cy; });
        var lines = [];
        ws.forEach(function (w) {
            var L = lines.length ? lines[lines.length - 1] : null;
            if (L && Math.abs(w.cy - L.cy) <= tol) { L.w.push(w); L.cy = (L.cy * (L.w.length - 1) + w.cy) / L.w.length; }
            else lines.push({ cy: w.cy, w: [w] });
        });
        lines.forEach(function (L) { L.w.sort(function (a, b) { return a.l - b.l; }); });
        return lines;
    }

    /* ---------- حجم العبوة من نص الفاتورة: «* 6 amp» ---------- */
    var PACK_RE = /\*\s*([0-9]+)\s*([a-zA-Z؀-ۿ]*)/;
    function packOf(text) {
        var m = PACK_RE.exec(String(text || ''));
        return m ? { n: parseInt(m[1], 10), u: (m[2] || '').toLowerCase() } : null;
    }
    function nameOf(text) {   // الاسم حتى نهاية العبوة (ما بعدها شركة/وجبة)
        var t = String(text || ''), m = PACK_RE.exec(t);
        t = (m ? t.slice(0, m.index + m[0].length) : t).replace(/\s+/g, ' ').trim();
        return t.replace(/^[0-9]{1,2}(?=[A-Za-z])/, '').replace(/^[0-9]{1,2}\s+(?=[A-Za-z])/, '');   // رقم تسلسل السطر الملتصق بالاسم
    }
    function cutPack(text) { return String(text || '').replace(PACK_RE, ' ').replace(/\s+/g, ' ').trim(); }

    /* مفتاح الذاكرة لكل مذخر: اسم مطبَّع (+ عبوة) */
    function keyOf(name) {
        var pk = packOf(name), base = F.norm(cutPack(name));
        return base + (pk ? '|' + pk.n : '');
    }

    /* ---------- تاريخ انتهاء مطبوع إن وُجد (YYYY-MM) ---------- */
    function expiryOf(text) {
        var s = String(text || ''), m = /(20[2-4][0-9])\s*[\/\-.]\s*(0?[1-9]|1[0-2])\b/.exec(s);
        if (m) return m[1] + '-' + ('0' + m[2]).slice(-2);
        m = /\b(0?[1-9]|1[0-2])\s*[\/\-.]\s*(20[2-4][0-9])\b/.exec(s);
        if (m) return m[2] + '-' + ('0' + m[1]).slice(-2);
        return '';
    }

    /* إدخال سريع للتاريخ: 1228 أو 12/28 أو 122028 → 2028-12 (يرجع '' إن لم يكتمل/لم يصح) */
    function expParse(v) {
        var d = String(v == null ? '' : v).replace(/[٠-٩]/g, function (c) { return String(c.charCodeAt(0) - 0x660); }).replace(/\D/g, '');
        var m, y;
        if (d.length === 4) { m = +d.slice(0, 2); y = 2000 + (+d.slice(2)); }
        else if (d.length === 6) { m = +d.slice(0, 2); y = +d.slice(2); }
        else if (d.length === 5) { m = +d.slice(0, 1); y = +d.slice(1); }
        else if (d.length === 3) { m = +d.slice(0, 1); y = 2000 + (+d.slice(1)); }
        else return '';
        if (!(m >= 1 && m <= 12) || !(y >= 2000 && y <= 2099)) return '';
        return y + '-' + ('0' + m).slice(-2);
    }
    /* من عناصر pdf.js إلى كلمات ---------- */
    function wordsFromPdfItems(items, pageIdx, pageH) {
        var out = [], off = (pageIdx || 0) * (pageH || 1000);
        (items || []).forEach(function (it) {
            if (!it || !it.str || !String(it.str).trim()) return;
            var tr = it.transform || [1, 0, 0, 1, 0, 0], h = Math.abs(it.height || tr[3] || 8) || 8, w = it.width || (String(it.str).length * h * 0.5);
            var x = tr[4], y = (pageH || 1000) - tr[5];
            // عنصر pdf.js قد يحوي عدة كلمات: نقسمه بالتناسب
            var parts = String(it.str).split(/\s+/).filter(Boolean), tot = String(it.str).length || 1, pos = 0, str = String(it.str);
            parts.forEach(function (p) {
                var i = str.indexOf(p, pos); pos = i + p.length;
                out.push({ t: p, l: x + w * i / tot, r: x + w * pos / tot, t0: off + y - h, b: off + y });
            });
        });
        return out;
    }

    /* ---------- تحليل الأسطر إلى مواد ---------- */
    var TOT_RE = /مجموع|اجمالي|إجمالي|الاجمالي|الصافي|\b(?:total|sum|net)\b/i;
    function parseLines(words) {
        var lines = groupLines(words), rows = [], totals = null, hdr = false;
        lines.forEach(function (L) {
            var toks = L.w.map(function (w) { return w.t; }), text = toks.join(' ');
            var nums = [], alpha = [];
            var pk0 = packOf(text), pkSkip = pk0 ? pk0.n : -1;
            toks.forEach(function (t) { var n = numOf(t); if (n != null && n === pkSkip) { pkSkip = -1; alpha.push(t); } else if (n != null) nums.push(n); else alpha.push(t); });
            var alphaText = alpha.join(' ');
            if (/qty|price|الكمية|السعر|المادة|item|batch|الوجبة/i.test(text) && nums.length < 2) { hdr = true; return; }
            if (TOT_RE.test(text) && nums.length && !pk0) { totals = { nums: nums, text: text }; return; }
            // الكمية × السعر = القيمة (بأي ترتيب أعمدة)
            var found = null;
            for (var i = 0; i < nums.length && !found; i++) for (var j = 0; j < nums.length && !found; j++) {
                if (i === j || nums[i] < 1 || nums[i] > 9999 || nums[j] < 1) continue;
                for (var k = 0; k < nums.length; k++) {
                    if (k === i || k === j) continue;
                    var v = nums[i] * nums[j];
                    if (nums[k] > 0 && Math.abs(v - nums[k]) <= Math.max(2, nums[k] * 0.005) && nums[j] >= 50) { found = { q: nums[i], p: nums[j], v: nums[k] }; break; }
                }
            }
            var letters = alphaText.replace(/[^a-zA-Z؀-ۿ]/g, '');
            if (letters.length < 3) { if (!found && nums.length === 0) return; if (!found) return; }
            if (found) {
                var rest = toks.slice(), rm = [found.q, found.p, found.v];
                rm.forEach(function (x) { for (var z = 0; z < rest.length; z++) if (numOf(rest[z]) === x) { rest.splice(z, 1); break; } });
                alphaText = nameOf(rest.join(' '));
                rows.push({ raw: alphaText, qty: found.q, price: found.p, value: found.v, bonus: 0, expiry: expiryOf(text), pack: packOf(alphaText), y: L.cy });
            } else if (rows.length && nums.length && nums[0] <= 9999 && letters.length >= 3) {
                // سطر بونص: نفس اسم السطر السابق بكمية بلا سعر
                var prev = rows[rows.length - 1], a = F.norm(cutPack(alphaText)).split(' '), b = F.norm(cutPack(prev.raw)).split(' '), hit = 0;
                a.forEach(function (x) { if (x.length > 2 && b.indexOf(x) >= 0) hit++; });
                if (hit >= Math.max(1, Math.ceil(a.filter(function (x) { return x.length > 2; }).length * 0.6))) prev.bonus += nums[0];
            }
        });
        return { rows: rows, totals: totals, hasHeader: hdr };
    }

    /* ---------- المطابقة مع المخزن ---------- */
    var UNIT = { mg: 1, g: 1, gm: 1, ml: 1, iu: 1, mcg: 1, ug: 1, l: 1, cm: 1, mm: 1, w: 1 };
    function tokens(s) { var n = F.norm(s); return n ? n.split(' ') : []; }
    function isNum(t) { return /^[0-9]+$/.test(t); }
    function tokMatch(a, b) {   // a من الفاتورة، b من المادة
        if (a === b) return 1;
        if (a.length < 4 || b.length < 4) return 0;
        var d = F.osa(F.fold(a), F.fold(b), F.tol(Math.min(a.length, b.length)));
        return d <= F.tol(Math.min(a.length, b.length)) ? 0.85 : 0;
    }
    function prodText(p) { return (p.name || '') + ' ' + (p.brand || ''); }

    /* درجة تطابق مادة مع نص سطر الفاتورة (0..1) */
    function score(invToks, p, pCache) {
        var pt = pCache.t || (pCache.t = tokens(p.name || '')), pa = pt.filter(function (t) { return !isNum(t) && !UNIT[t] && t.length > 1; }), pn = pt.filter(isNum);
        if (!pa.length) return 0;
        var iA = invToks.filter(function (t) { return !isNum(t) && !UNIT[t]; }), iN = invToks.filter(isNum);
        var got = 0, wt = 0;
        pa.forEach(function (t) {
            var w = Math.min(t.length, 8); wt += w;
            var best = 0; for (var i = 0; i < iA.length; i++) { var m = tokMatch(iA[i], t); if (m > best) best = m; if (best === 1) break; }
            got += w * best;
        });
        var s = got / wt;
        // رتبة الاسم: كلمات الفاتورة الزائدة (شركة...) لا تضر؛ لكن الأرقام (التركيز) يجب أن تتفق
        if (pn.length) { var ok = pn.filter(function (x) { return iN.indexOf(x) >= 0; }).length; s *= (ok === pn.length) ? 1 : (ok ? 0.8 : 0.6); }
        else if (iN.length) {
            // المادة بلا أرقام في اسمها والفاتورة فيها تركيز: غير حاسم
            s *= 0.97;
        }
        // أرقام الفاتورة (التركيز) غير الموجودة بالمادة تخفض الدرجة
        if (pn.length) { var extra = iN.filter(function (x) { return pn.indexOf(x) < 0 && x > 1; }).length; if (extra) s *= 0.93; }
        return s;
    }

    /* products: مصفوفة المواد؛ map: ذاكرة المذخر {key:{pid,n,c,ts}} */
    function match(rows, products, map) {
        map = map || {};
        var byId = {}; products.forEach(function (p) { byId[p.id] = p; });
        var caches = new Map();
        var prods = products.filter(function (p) { return p && p.name && !p.arch; });
        // فهرس أولي: أول 3 أحرف مطبَّعة لكل كلمة ألفبائية → مواد (لتسريع البحث)
        var idx = {};
        prods.forEach(function (p) {
            var c = {}; caches.set(p.id, c); c.t = tokens(p.name);
            c.t.forEach(function (t) { if (!isNum(t) && t.length >= 3) { var k = F.fold(t).slice(0, 2); (idx[k] || (idx[k] = [])).push(p); } });
        });
        return rows.map(function (r, n) {
            var key = keyOf(r.raw), out = { n: n, raw: r.raw, qty: r.qty, price: r.price, value: r.value, bonus: r.bonus, expiry: r.expiry || '', pack: r.pack, key: key, state: 'red', pid: null, alts: [], note: '' };
            var mem = map[key];
            if (mem && byId[mem.pid]) { out.state = 'green'; out.pid = mem.pid; out.mem = true; out.alts = []; return fin(out, byId); }
            var it = tokens(cutPack(r.raw)), cand = new Set();
            it.forEach(function (t) { if (!isNum(t) && t.length >= 2) { (idx[F.fold(t).slice(0, 2)] || []).forEach(function (p) { cand.add(p); }); } });
            var sc = [];
            cand.forEach(function (p) { var s = score(it, p, caches.get(p.id)); if (s >= 0.45) sc.push({ p: p, s: s }); });
            sc.sort(function (a, b) { return b.s - a.s; });
            if (!sc.length) return out;
            var top = sc[0], second = sc[1];
            out.pid = top.p.id; out.alts = sc.slice(1, 5).map(function (x) { return x.p.id; });
            var clear = top.s >= 0.88 && (!second || top.s - second.s >= 0.12);
            out.state = clear ? 'green' : (top.s >= 0.55 ? 'yellow' : 'red');
            if (out.state === 'red') { out.alts = sc.slice(0, 4).map(function (x) { return x.p.id; }); out.pid = null; }
            return fin(out, byId);
        });
        function fin(o, byId) {
            var p = o.pid != null ? byId[o.pid] : null;
            if (p && o.state !== 'red') {
                // حجم العبوة: عدم التطابق → تحذير (أصفر)
                var sc = parseInt(p.subCount, 10);
                if (o.pack && sc && o.pack.n && sc !== o.pack.n && o.state === 'green' && !o.mem) { o.state = 'yellow'; o.note = 'عبوة الفاتورة ' + o.pack.n + ' وعبوة المخزن ' + sc; }
                // سعر الشراء مقابل آخر سعر مسجّل
                var lc = parseFloat(p.costPrice);
                if (lc > 0 && o.price > 0) { var ratio = o.price / lc; if ((ratio > 3 || ratio < 1 / 3) && o.state === 'green') { o.state = 'yellow'; o.note = 'السعر يختلف كثيراً عن آخر سعر شراء'; } }
            }
            return o;
        }
    }

    var api = { expParse: expParse, nameOf: nameOf, numOf: numOf, groupLines: groupLines, parseLines: parseLines, wordsFromPdfItems: wordsFromPdfItems, keyOf: keyOf, packOf: packOf, match: match, expiryOf: expiryOf, score: score, tokens: tokens };
    if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.ImpCore = api;
})(typeof window !== 'undefined' ? window : globalThis);

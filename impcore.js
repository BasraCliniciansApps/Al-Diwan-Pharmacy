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
    var DATE_TOK = /^[0-9A-Za-z]{0,2}[\/\\|][0-9]{0,4}$/;   // خط يد مقروء كتاريخ (12/26) لا يدخل اسم المادة
    var NOISE = /page|print|printed|time|date|phone|salesman|invoice/i;
    function cxOf(w) { return (w.l + w.r) / 2; }
    function parseLines(words) {
        var lines = groupLines(words), rows = [], totCand = [], hdr = false, unparsed = [], totQ = null;
        lines.forEach(function (L) {
            var toks = L.w.map(function (w) { return w.t; }), text = toks.join(' '), pk0 = packOf(text), pkSkip = pk0 ? pk0.n : -1;
            var nt = [], alpha = [];   // nt: الأرقام مع موضعها في السطر
            toks.forEach(function (t, ix) { var n = numOf(t); if (n != null && n === pkSkip) { pkSkip = -1; alpha.push(t); } else if (n != null) nt.push({ v: n, ix: ix }); else alpha.push(t); });
            var nums = nt.map(function (x) { return x.v; }), alphaText = alpha.join(' '), letters = alphaText.replace(/[^a-zA-Z؀-ۿ]/g, '');
            if (/qty|price|الكمية|السعر|المادة|item|batch|الوجبة/i.test(text) && nums.length < 2) { hdr = true; return; }
            if (!letters.length && nums.length >= 2 && rows.length >= 2) { totCand.push(nums); if (nums.length === 2 && Math.min(nums[0], nums[1]) <= 9999 && Math.max(nums[0], nums[1]) >= 100) totQ = Math.min(nums[0], nums[1]); }   // سطر مجموع بلا كلمات: «57  445,324»
            if (TOT_RE.test(text) && !/balance|رصيد/i.test(text) && nums.length && !pk0) { totCand.push(nums); return; }
            if (/balance|رصيد/i.test(text) && !pk0) return;
            // الكمية × السعر = القيمة (بأي ترتيب أعمدة)
            var found = null, uncertain = false;
            for (var i = 0; i < nt.length && !found; i++) for (var j = 0; j < nt.length && !found; j++) {
                if (i === j || nt[i].v < 1 || nt[i].v > 9999 || nt[j].v < 50) continue;
                for (var k = 0; k < nt.length; k++) {
                    if (k === i || k === j) continue;
                    var v = nt[i].v * nt[j].v;
                    if (nt[k].v > 0 && Math.abs(v - nt[k].v) <= Math.max(2, nt[k].v * 0.005)) { found = { q: nt[i], p: nt[j], v: nt[k] }; break; }
                }
            }
            if (!found && rows.length && letters.length >= 3 && nt.length >= 1) {   // سطر بونص: نفس مادة السطر السابق بكمية وبلا قيمة (السعر قد يتكرر)
                var pv = rows[rows.length - 1], na = F.norm(cutPack(alphaText)).split(' ').filter(function (x) { return x.length > 2; }), nb = F.norm(cutPack(pv.raw)).split(' '), ht = 0;
                na.forEach(function (x) { if (nb.indexOf(x) >= 0) ht++; });
                if (na.length && ht >= Math.ceil(na.length * 0.6)) {
                    var bq = null; for (var z0 = 0; z0 < nt.length; z0++) { if (nt[z0].ix > 0 && nt[z0].v >= 1 && nt[z0].v <= 999 && nt[z0].v !== pv.price) { bq = nt[z0].v; break; } }
                    if (bq != null) { pv.bonus += bq; return; }
                }
            }
            if (!found && letters.length >= 3 && nt.length >= 2) {   // خطأ قراءة برقم: أفضل تخمين يُعلَّم «للتأكيد»
                var best = null;
                for (var a1 = 0; a1 < nt.length; a1++) for (var b1 = 0; b1 < nt.length; b1++) {
                    if (a1 === b1 || nt[a1].ix === 0 || nt[a1].v < 1 || nt[a1].v > 999 || nt[b1].v < 50) continue;
                    var tgt = null, er = 9; for (var c1 = 0; c1 < nt.length; c1++) { if (c1 === a1 || c1 === b1) continue; var e1 = Math.abs(nt[a1].v * nt[b1].v - nt[c1].v) / Math.max(1, nt[c1].v); if (e1 < er) { er = e1; tgt = nt[c1]; } }
                    if (tgt && er <= 0.12 && (!best || er < best.er)) best = { q: nt[a1], p: nt[b1], v: tgt, er: er };
                }
                if (!best) {   // الكمية لم تُقرأ أصلاً: القيمة ÷ السعر عدد صحيح تقريباً (أو السعر = القيمة ← 1)
                    var bk = null;
                    for (var pa = 0; pa < nt.length; pa++) for (var va = 0; va < nt.length; va++) {
                        if (pa === va || nt[pa].ix === 0 || nt[va].ix === 0 || nt[pa].v < 50 || nt[va].v < nt[pa].v) continue;
                        var kk = nt[va].v / nt[pa].v, kr = Math.round(kk), er2 = Math.abs(kk - kr) / kk;
                        if (kr >= 1 && kr <= 999 && er2 <= 0.03 && (!bk || er2 < bk.er || (er2 === bk.er && nt[pa].v > bk.p.v))) bk = { er: er2, p: nt[pa], v: nt[va], k: kr };
                    }
                    if (bk) best = { q: { v: bk.k, ix: bk.p.ix }, p: bk.p, v: bk.v, er: bk.er };
                }
                if (!best && nt.length === 2) { var s2 = nt.slice().sort(function (x, y) { return x.v - y.v; }); if (s2[0].v <= 999 && s2[1].v >= 100) best = { q: s2[0], p: s2[1], v: { v: s2[0].v * s2[1].v, ix: s2[1].ix } }; }
                if (best) { found = best; uncertain = true; }
            }
            if (letters.length < 3 && !found) return;
            if (found) {
                var minCx = Math.min(cxOf(L.w[found.q.ix]), cxOf(L.w[found.p.ix]), cxOf(L.w[found.v.ix])), left = [], right = 0;
                L.w.forEach(function (w, ix) { var t = w.t; if (numOf(t) != null && !(pk0 && numOf(t) === pk0.n && alpha.indexOf(t) >= 0)) return; if (DATE_TOK.test(t)) return; if (cxOf(w) < minCx) left.push(t); else if (/[a-zA-Z؀-ۿ]{3,}/.test(t)) right++; });
                var name = left.length >= 1 && left.join(' ').replace(/[^a-zA-Z؀-ۿ]/g, '').length >= 3 && left.length >= right ? left.join(' ') : (function () {
                    var rest = toks.slice(), rm = [found.q.v, found.p.v, found.v.v];
                    rm.forEach(function (x) { for (var z = 0; z < rest.length; z++) if (numOf(rest[z]) === x) { rest.splice(z, 1); break; } });
                    return rest.filter(function (t) { return !DATE_TOK.test(t); }).join(' ');
                })();
                name = name.replace(/^[0-9]{1,2}(?=[A-Za-z])/, '').replace(/^[0-9]{1,2}\s+(?=[A-Za-z])/, '').replace(/\s+/g, ' ').trim();
                rows.push({ raw: name, qty: found.q.v, price: found.p.v, value: found.v.v, bonus: 0, expiry: expiryOf(text), pack: packOf(name), uncertain: uncertain, y: L.cy });
            } else if (rows.length && nums.length && nums[0] <= 9999 && letters.length >= 3) {
                // سطر بونص: نفس اسم السطر السابق بكمية بلا سعر
                var prev = rows[rows.length - 1], a = F.norm(cutPack(alphaText)).split(' '), b = F.norm(cutPack(prev.raw)).split(' '), hit = 0;
                a.forEach(function (x) { if (x.length > 2 && b.indexOf(x) >= 0) hit++; });
                if (hit >= Math.max(1, Math.ceil(a.filter(function (x) { return x.length > 2; }).length * 0.6))) prev.bonus += nums[0];
                else if (!NOISE.test(text)) unparsed.push(text);
            } else if (letters.length >= 3 && nums.length && !NOISE.test(text)) unparsed.push(text);
        });
        var totals = null;
        if (totCand.length) { var all = []; totCand.forEach(function (n) { all = all.concat(n); }); totals = { nums: [Math.max.apply(null, all)], qty: totQ }; }
        if (totals) { var T = totals.nums[0]; rows = rows.filter(function (r) { return !(r.uncertain && (r.price === T || r.value === T || r.qty === T)); }); }   // سطر المجموع مع ختم المذخر لا يُعدّ مادة
        return { rows: rows, totals: totals, hasHeader: hdr, unparsed: unparsed };
    }

    /* سطر واحد لم يُقرأ رقماه (كمية/سعر) لكن مجموع الفاتورة ومجموع الكميات مقروءان: الفرق يعطي القيمة، والقسمة على الكميات الناقصة تعطي السعر.
       يُرجع { row, text } للتأكيد من المستخدم (لا يُعتمد تلقائياً)، أو null إن لم تتطابق الأرقام تماماً */
    function suggestMissing(res) {
        if (!res || !res.totals || !res.rows || !res.rows.length || !res.unparsed || res.unparsed.length !== 1) return null;
        var T = res.totals.nums && res.totals.nums[0], Q = res.totals.qty, text = res.unparsed[0];
        if (!(T > 0) || !(Q > 0)) return null;
        var sum = 0, sq = 0, sb = 0; res.rows.forEach(function (r) { sum += r.qty * r.price; sq += r.qty; sb += r.bonus || 0; });
        var gap = T - sum; if (!(gap > 0)) return null;
        var opts = [Q - sq, Q - sq - sb], q = 0;
        for (var i = 0; i < opts.length; i++) if (opts[i] >= 1 && opts[i] <= 999 && gap % opts[i] === 0 && gap / opts[i] >= 50) { q = opts[i]; break; }
        if (!q) return null;
        var name = String(text).replace(/^[0-9]{1,2}(?=[A-Za-z])/, '').replace(/^[0-9]{1,2}\s+(?=[A-Za-z])/, '').replace(/\s+/g, ' ').trim();
        return { text: text, row: { raw: name, qty: q, price: gap / q, value: gap, bonus: 0, expiry: '', pack: packOf(name), uncertain: false, sug: true, y: 0 } };
    }

    /* ---------- المطابقة مع المخزن ---------- */
    var UNIT = { mg: 1, g: 1, gm: 1, ml: 1, iu: 1, mcg: 1, ug: 1, l: 1, cm: 1, mm: 1, w: 1 };
    function tokens(s) { var n = F.norm(s); return n ? n.split(' ') : []; }
    function isNum(t) { return /^[0-9]+$/.test(t); }
    var FORMW = { hard: 1, soft: 1, capsules: 1, capsule: 1, cap: 1, tablet: 1, tablets: 1, tab: 1, film: 1, coated: 1, ointment: 1, oint: 1, cream: 1, syrup: 1, gel: 1, drops: 1, drop: 1, eye: 1, solution: 1, injection: 1, suspension: 1, sachet: 1, vial: 1, ampoule: 1, amp: 1, granules: 1, lozenges: 1, spray: 1, lotion: 1, shampoo: 1, piece: 1, pcs: 1, size: 1, color: 1, colour: 1, pack: 1, for: 1, of: 1, and: 1, oral: 1, sterile: 1 };
    var ABBR = { cap: 'caps', caps: 'caps', tab: 'tab', tabs: 'tab', oint: 'oint', supp: 'supp', amp: 'amp', inj: 'inj', syr: 'syr', susp: 'susp', sol: 'sol', sach: 'sach', gran: 'gran', loz: 'loz', cr: 'cream' };
    function tokMatch(a, b) {   // a من الفاتورة، b من المادة
        if (a === b) return 1;
        if (ABBR[a] && b.indexOf(ABBR[a]) === 0) return 0.9;   // اختصارات الأشكال فقط: cap ← capsules (لا med ← medomycin)
        if (a.length < 4 || b.length < 4) return 0;
        var d = F.osa(F.fold(a), F.fold(b), F.tol(Math.min(a.length, b.length)));
        return d <= F.tol(Math.min(a.length, b.length)) ? 0.85 : 0;
    }
    function prodText(p) { return (p.name || '') + ' ' + (p.brand || ''); }

    /* المقاس (S/M/L/XL...) يبقى كبيراً: «Size: M» بالمخزن مقابل «L» بالفاتورة = مادة مختلفة */
    function sizeOf(text) {
        var t = String(text || ''), m = /\bsize\s*:?\s*(XXL|XL|XS|S|M|L)\b/i.exec(t);
        if (m) return m[1].toUpperCase();
        m = /(?:^|[\s)\]])(XXL|XL|XS|S|M|L)\s*$/.exec(t.replace(/\s+(?:[A-Za-z]{3,}(?:\s+[A-Za-z]{3,})?)$/, function (x) { return /\bsize\b/i.test(x) ? x : x; })) || /\)\s*(XXL|XL|XS|S|M|L)\b/.exec(t) || /\s(XXL|XL|XS|S|M|L)(?=\s+[A-Za-z]{3,}\s*$)/.exec(t);
        return m ? m[1] : '';
    }
    /* درجة تطابق مادة مع نص سطر الفاتورة (0..1) */
    function score(invToks, p, pCache, rawInv) {
        var pt = pCache.t || (pCache.t = tokens(pCache.nm || p.name || '')), pa = pt.filter(function (t) { return !isNum(t) && !UNIT[t] && t.length > 1; }), pn = pt.filter(isNum);
        if (!pa.length) return 0;
        var iA = invToks.filter(function (t) { return !isNum(t) && !UNIT[t]; }), iN = invToks.filter(isNum);
        var got = 0, wt = 0;
        pa.forEach(function (t) {
            var w = FORMW[t] ? 1.5 : Math.min(t.length, 8); wt += w;
            var best = 0; for (var i = 0; i < iA.length; i++) { var m = tokMatch(iA[i], t); if (m > best) best = m; if (best === 1) break; }
            got += w * best;
        });
        var s = got / wt;
        // رتبة الاسم: كلمات الفاتورة الزائدة (شركة...) لا تضر؛ لكن الأرقام (التركيز) يجب أن تتفق
        var iN2 = iN.filter(function (x) { return x.length >= 2; });   // رقم بخانة واحدة غالباً بقايا خط يد لا عبوة
        if (pn.length && !iN2.length) s *= 0.9;   // عبوة الفاتورة لم تُقرأ: لا نعاقب بقوة
        else if (pn.length) { var ok = pn.filter(function (x) { return iN.indexOf(x) >= 0; }).length; s *= (ok === pn.length) ? 1 : (ok ? 0.8 : 0.6); }
        else if (iN.length) {
            // المادة بلا أرقام في اسمها والفاتورة فيها تركيز: غير حاسم
            s *= 0.97;
        }
        // أرقام الفاتورة (التركيز) غير الموجودة بالمادة تخفض الدرجة
        if (pn.length) { var extra = iN.filter(function (x) { return pn.indexOf(x) < 0 && x > 1; }).length; if (extra) s *= 0.93; }
        var sz = sizeOf(rawInv), pz = sizeOf(pCache.nm || p.name);
        if (sz && pz) s *= (sz === pz) ? 1 : 0.4; else if (sz && !pz) s *= 0.92;
        return s;
    }

    /* products: مصفوفة المواد؛ map: ذاكرة المذخر {key:{pid,n,c,ts}} */
    function match(rows, products, map, opts) {   // opts.nameOf: الاسم المعروض الكامل (اسم + عبوة + شكل + شركة)
        map = map || {}; var nameOf0 = (opts && opts.nameOf) || function (p) { return p.name || ''; };
        var byId = {}; products.forEach(function (p) { byId[p.id] = p; });
        var caches = new Map();
        var prods = products.filter(function (p) { return p && (p.name || nameOf0(p)) && !p.arch; });
        // فهرس أولي: أول 3 أحرف مطبَّعة لكل كلمة ألفبائية → مواد (لتسريع البحث)
        var idx = {};
        prods.forEach(function (p) {
            var c = {}; caches.set(p.id, c); c.nm = nameOf0(p); c.t = tokens(c.nm);
            c.t.forEach(function (t) { if (!isNum(t) && t.length >= 3) { var f = F.fold(t); ['a' + f.slice(0, 2), 'b' + f.slice(1, 3)].forEach(function (k) { (idx[k] || (idx[k] = [])).push(p); }); } });   // الحرف الأول قد يُشوَّه (شطب بالقلم) فنفهرس أيضاً من الحرف الثاني
        });
        return rows.map(function (r, n) {
            var key = keyOf(r.raw), out = { n: n, raw: r.raw, qty: r.qty, price: r.price, value: r.value, bonus: r.bonus, expiry: r.expiry || '', pack: r.pack, unc: !!r.uncertain, sug: !!r.sug, key: key, state: 'red', pid: null, alts: [], note: r.sug ? 'لم يُقرأ هذا السطر؛ الكمية والسعر مقترحان من فرق مجموع الفاتورة — راجعهما' : '' };
            var mem = map[key];
            if (mem && byId[mem.pid]) { out.state = 'green'; out.pid = mem.pid; out.mem = true; out.alts = []; return fin(out, byId); }
            var it = tokens(String(r.raw).replace(/\*/g, ' ')), cand = new Set();   // رقم العبوة يبقى ليفرّق بين 14 و56
            it.forEach(function (t) { if (!isNum(t) && t.length >= 2) { var f = F.fold(t), s0 = f.slice(0, 2), s1 = f.slice(1, 3); ['a' + s0, 'a' + s1, 'b' + s0, 'b' + s1].forEach(function (k) { (idx[k] || []).forEach(function (p) { cand.add(p); }); }); } });
            var sc = [];
            cand.forEach(function (p) { var s = score(it, p, caches.get(p.id), r.raw); if (s >= 0.45) sc.push({ p: p, s: s }); });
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
            if (o.sug) { if (o.state === 'green') o.state = 'yellow'; o.note = 'لم يُقرأ هذا السطر؛ الكمية والسعر مقترحان من فرق مجموع الفاتورة — راجعهما'; }
            else if (o.unc && o.state === 'green') { o.state = 'yellow'; o.note = 'لم تُقرأ الكمية/السعر بدقة — راجعهما'; }
            if (p && o.state !== 'red') {
                // (لا نقارن عبوة الفاتورة بـ subCount: هو عدد أجزاء البيع بالتجزئة لا عدد الحبات بالعلبة؛ والعبوة تُقارن عبر الأرقام داخل الاسم الكامل)
                // سعر الشراء مقابل آخر سعر مسجّل
                var lc = parseFloat(p.costPrice);
                if (lc > 0 && o.price > 0) { var ratio = o.price / lc; if ((ratio > 3 || ratio < 1 / 3) && o.state === 'green') { o.state = 'yellow'; o.note = 'السعر يختلف كثيراً عن آخر سعر شراء'; } }
            }
            return o;
        }
    }

    var api = { suggestMissing: suggestMissing, sizeOf: sizeOf, expParse: expParse, nameOf: nameOf, numOf: numOf, groupLines: groupLines, parseLines: parseLines, wordsFromPdfItems: wordsFromPdfItems, keyOf: keyOf, packOf: packOf, match: match, expiryOf: expiryOf, score: score, tokens: tokens };
    if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.ImpCore = api;
})(typeof window !== 'undefined' ? window : globalThis);

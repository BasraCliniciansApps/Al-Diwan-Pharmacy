/* =====================================================
   تصميم الإيصال الحراري «العالمي» (تجريبي): عمود واحد بعرض منطقة الطباعة،
   ترويسة في الوسط، خطوط متقطعة، كل مادة بسطرين، المبلغ الكلي بخط كبير، وباركود رقم الفاتورة.
   يُرسَم بعرض منطقة الطباعة نفسه (384 أو 576 بكسل) فيُطبع بلا أي تصغير.
   ===================================================== */
const RC_STYLES = [{ k: 'cur', t: 'التصميم الحالي' }, { k: 'intl', t: 'التصميم العالمي' }];
function rcStyle() { return 'intl'; }   // التصميم العالمي هو المعتمد الوحيد
function rcStyleSet() { /* لا تبديل: تصميم واحد معتمد */ }
// باركود رقم الفاتورة كصورة (Code 128 من مولّد الملصقات)
function rcBarcode(code, maxW) {
    try {
        const r = lblBits(String(code)); if (!r || !r.bits) return '';
        const tot = r.bits.length + r.quiet * 2, mod = Math.max(1, Math.floor(maxW / tot)), cv = document.createElement('canvas'); cv.width = tot * mod; cv.height = 64;
        const x = cv.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, cv.width, cv.height); x.fillStyle = 'black';
        for (let i = 0; i < r.bits.length; i++) if (r.bits[i] === '1') x.fillRect((r.quiet + i) * mod, 0, mod, cv.height);
        return cv.toDataURL('image/png');
    } catch (e) { return ''; }
}
// شعار بالأبيض والأسود (تنقيط Floyd-Steinberg) حتى لا يُطبع مربعاً أسود
let _rcLogo = null, _rcLogoC = null;
// وضع «الوضوح»: عتبة تلقائية (Otsu) والحبر هو الخط الذهبي على الخلفية الداكنة، فيطبع خطاً أسود على ورق أبيض بدل مربع داكن
async function rcLogoClear() {
    if (_rcLogoC) return _rcLogoC;
    try {
        const img = await pvImgOf('icon.jpg'), S = 96, cv = document.createElement('canvas'); cv.width = cv.height = S;
        const x = cv.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, S, S); x.drawImage(img, 0, 0, S, S);
        const d = x.getImageData(0, 0, S, S), n = S * S, g = new Uint8Array(n), hist = new Array(256).fill(0); let sum = 0;
        for (let i = 0; i < n; i++) { g[i] = Math.round(d.data[i * 4] * 0.299 + d.data[i * 4 + 1] * 0.587 + d.data[i * 4 + 2] * 0.114); hist[g[i]]++; sum += g[i]; }
        let wB = 0, sB = 0, best = 0, th = 128;
        for (let t = 0; t < 256; t++) { wB += hist[t]; if (!wB) continue; const wF = n - wB; if (!wF) break; sB += t * hist[t]; const mB = sB / wB, mF = (sum - sB) / wF, v = wB * wF * (mB - mF) * (mB - mF); if (v > best) { best = v; th = t; } }
        const dark = sum / n < 128;   // أغلب الصورة داكن ← الحبر هو الأفتح
        for (let i = 0; i < n; i++) { const ink = dark ? g[i] > th : g[i] <= th, v = ink ? 0 : 255; d.data[i * 4] = d.data[i * 4 + 1] = d.data[i * 4 + 2] = v; d.data[i * 4 + 3] = 255; }
        x.putImageData(d, 0, 0); _rcLogoC = cv.toDataURL('image/png');
    } catch (e) { _rcLogoC = await rcLogo(); }
    return _rcLogoC;
}
async function rcLogo() {
    if (_rcLogo) return _rcLogo;
    try {
        const img = await pvImgOf('icon.jpg'), S = 96, cv = document.createElement('canvas'); cv.width = cv.height = S;
        const x = cv.getContext('2d'); x.fillStyle = 'white'; x.fillRect(0, 0, S, S); x.drawImage(img, 0, 0, S, S);
        const d = x.getImageData(0, 0, S, S), g = new Float32Array(S * S);
        for (let i = 0; i < S * S; i++) g[i] = d.data[i * 4] * 0.299 + d.data[i * 4 + 1] * 0.587 + d.data[i * 4 + 2] * 0.114;
        for (let y = 0; y < S; y++) for (let xx = 0; xx < S; xx++) {
            const i = y * S + xx, o = g[i], v = o < 128 ? 0 : 255, e = o - v; g[i] = v;
            if (xx + 1 < S) g[i + 1] += e * 7 / 16; if (y + 1 < S) { if (xx > 0) g[i + S - 1] += e * 3 / 16; g[i + S] += e * 5 / 16; if (xx + 1 < S) g[i + S + 1] += e / 16; }
        }
        for (let i = 0; i < S * S; i++) { const v = g[i] > 127 ? 255 : 0; d.data[i * 4] = d.data[i * 4 + 1] = d.data[i * 4 + 2] = v; d.data[i * 4 + 3] = 255; }
        x.putImageData(d, 0, 0); _rcLogo = cv.toDataURL('image/png');
    } catch (e) { _rcLogo = 'icon.jpg'; }
    return _rcLogo;
}
function rcHtml(width, logo) {
    const b = bill, t = billTotals(), m = getInvMeta(), esc = escapeHtml, W = width;
    const ts = b.issuedTs ? new Date(b.issuedTs) : new Date(), pad = n => String(n).padStart(2, '0');
    const time = pad(ts.getHours()) + ':' + pad(ts.getMinutes());
    const row = (l, v, cls) => `<div class="rc-r ${cls || ''}"><span>${esc(l)}</span><b>${v}</b></div>`;
    const info = [['رقم الفاتورة', `<bdi dir="ltr">${esc(b.no || '—')}</bdi>`], ['التاريخ', `<bdi dir="ltr">${esc(fmtDateDMY(b.date))}</bdi>`], ['الوقت', `<bdi dir="ltr">${time}</bdi>`]];
    if (b.to) info.push(['إلى شركة', esc(b.to)]); if (b.customer) info.push(['الزبون', esc(b.customer)]); if (b.doctor) info.push(['الطبيب', esc(b.doctor)]);
    const items = b.items.map((it, i) => {
        const q = parseFloat(it.qty) || 0, p = parseFloat(it.price) || 0, ql = fmtNum(q) + (it.unit === 'part' && typeof billPartLbl === 'function' && billPartLbl(it) ? ' ' + billPartLbl(it) : '');
        return `<div class="rc-it"><div class="rc-nm"><i>${i + 1}</i><span dir="auto">${esc(it.name || '')}</span></div>${it.exp && m.exp !== '0' ? `<small class="rc-ex">الصلاحية: <bdi dir="ltr">${esc(it.exp)}</bdi></small>` : ''}<div class="rc-qp"><span><bdi dir="ltr">${ql} × ${fmtNum(p)}</bdi></span><b>${fmtNum(q * p)}</b></div></div>`;
    }).join('');
    const nItems = b.items.reduce((s, it) => s + (parseFloat(it.qty) || 0), 0);
    const w = numberToArabicWords(t.total), bc = rcBarcode(b.no || '', W - 64);
    return `<div class="rc${W < 500 ? ' rc-n' : ''}${(typeof pvClearOn === 'function' && pvClearOn()) ? ' rc-cl' : ''}" id="rcRoot" dir="rtl" style="width:${W}px">
        <div class="rc-hd"><img src="${logo || 'icon.jpg'}" alt="" class="rc-logo"><div class="rc-shop">صيدلية الديوان</div>${m.addr ? `<div class="rc-sm">${esc(m.addr)}</div>` : ''}${(m.phone || m.lic) ? `<div class="rc-sm rc-contact">${m.phone ? `<span>هاتف: <bdi dir="ltr">${esc(m.phone)}</bdi></span>` : ''}${m.lic ? `<span>رقم التسجيل: <bdi dir="ltr">${esc(m.lic)}</bdi></span>` : ''}</div>` : ''}</div>
        <div class="rc-ln"></div><div class="rc-ti">فاتورة بيع</div>${b.cancelled ? '<div class="rc-cx">ملغاة</div>' : ''}<div class="rc-ln"></div>
        ${info.map(x => row(x[0], x[1])).join('')}
        <div class="rc-ln"></div>
        ${items || ''}
        <div class="rc-ln"></div>
        ${row('عدد المواد', fmtNum(b.items.length) + ' (' + fmtNum(nItems) + ' قطعة)')}
        ${row('مجموع المواد', fmtNum(t.sub))}
        ${t.disc ? row('الخصم', '- ' + fmtNum(t.disc)) : ''}
        <div class="rc-tot"><span>المبلغ الكلي</span><b>${fmtNum(t.total)} د.ع</b></div>
        ${t.paid !== null ? row('المدفوع', fmtNum(t.paid)) + row('المتبقي (آجل)', fmtNum(t.rem || 0), 'rc-bd') : ''}
        ${(t.total > 0 && w) ? `<div class="rc-w">${esc(w)} دينار عراقي فقط لا غير</div>` : ''}
        ${b.notes ? `<div class="rc-ln"></div><div class="rc-nt"><b>ملاحظات:</b> ${esc(b.notes)}</div>` : ''}
        <div class="rc-ln"></div>
        ${m.ret ? `<div class="rc-ft">سياسة الإرجاع: ${esc(m.ret)}</div>` : ''}
        ${m.foot ? `<div class="rc-ft rc-th">${esc(m.foot)}</div>` : ''}
        ${bc ? `<div class="rc-bc"><img src="${bc}" alt=""><bdi dir="ltr">${esc(b.no || '')}</bdi></div>` : ''}
        <div class="rc-end"></div></div>`;
}
// تصوير الإيصال بعرض منطقة الطباعة بالنقاط (بكسل واحد لكل نقطة)
async function rcCapture(width) {
    await pvLoad('vendor/html-to-image.js'); try { await document.fonts.ready; } catch (e) { /* تجاهل */ }
    try { readInvoiceFields(); } catch (e) { /* تجاهل */ }
    const host = document.createElement('div'); host.className = 'rc-host no-print'; host.innerHTML = rcHtml(width, (typeof pvClearOn === 'function' && pvClearOn()) ? await rcLogoClear() : await rcLogo()); document.body.appendChild(host);
    try {
        await Promise.all([...host.querySelectorAll('img')].map(i => i.complete ? 0 : new Promise(r => { i.onload = i.onerror = r; })));
        await new Promise(r => setTimeout(r, 80));
        return await htmlToImage.toPng(host.firstElementChild, { pixelRatio: 1, backgroundColor: 'white', cacheBust: true });
    } finally { host.remove(); }
}

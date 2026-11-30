// مقارنة لقطات قبل/بعد + فحوص DOM لتدقيق التصميم (أندرويد: مدير)
// الاستعمال (يتطلب خادماً على 8765: python3 -m http.server 8765، وNODE_PATH يضم playwright وsharp):
//   node tools/shot-compare.js --save DIR        يحفظ اللقطات والمقاييس كخط أساس
//   node tools/shot-compare.js --compare DIR     يقارن الحالي بخط الأساس (نسبة البكسلات المختلفة) ويطبع مقاييس DOM
//   node tools/shot-compare.js --check           فحوص DOM فقط (بلا لقطات مرجعية) ويفشل إن وُجدت مخالفات
const { chromium, devices } = require('playwright');
const sharp = require('sharp');
const fs = require('fs'), path = require('path');
const args = process.argv.slice(2);
const mode = args[0] || '--check', DIR = args[1];
const URL = process.env.SHOT_URL || 'http://localhost:8765/admin.html';
const SIZES = [['s360', 360, 640], ['p412', 412, 915], ['t800', 800, 1280]];
const VIEWS = ['home', 'stock', 'bill', 'purch', 'alerts', 'catalog', 'dose', 'scan', 'sync', 'settings'];
const UA = devices['Pixel 5'].userAgent;
(async () => {
  const b = await chromium.launch();
  const result = {}; const diffs = {};
  if (DIR) fs.mkdirSync(DIR, { recursive: true });
  for (const [sn, w, h] of SIZES) {
    const ctx = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 1, isMobile: true, hasTouch: true, userAgent: UA, reducedMotion: 'reduce' });
    const p = await ctx.newPage(); const errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 120)));
    await p.addInitScript(() => { let _s = 42; Math.random = () => (_s = (_s * 16807) % 2147483647) / 2147483647; const F = new Date('2026-11-30T09:00:00Z').getTime(); const D = Date; Date = class extends D { constructor(...a) { a.length ? super(...a) : super(F); } static now() { return F; } }; });
    await p.goto(URL, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
    await p.evaluate(() => {
      userRole = 'owner'; try { document.getElementById('splashView').style.display = 'none'; } catch (e) { }
      const names = ['Panadol 500mg', 'Augmentin 1g tab', 'Olfen 100 SR', 'Brufen 400mg', 'Amoxil 500 cap', 'Ventolin inhaler', 'Cetirizine 10mg', 'Omeprazole 20mg'];
      names.forEach((n, i) => { if (!products.find(x => x.name === n)) products.push({ id: 770000 + i, name: n, price: 1000 + i * 750, qty: i * 3, loose: i % 2, barcodes: [], barcode: '', cat: 'x' }); });
      try { renderAll(); } catch (e) { }
      const st = document.createElement('style'); st.textContent = '*{animation:none!important;transition:none!important;caret-color:transparent!important}'; document.head.appendChild(st);
    });
    for (const v of VIEWS) {
      await p.evaluate(v => { try { document.querySelectorAll('.swal2-container').forEach(e => e.remove()); if (v === 'settings') openCategoryManager(); else showView(v); } catch (e) { } }, v);
      await p.waitForTimeout(1200); await p.evaluate(() => document.fonts.ready);
      const key = sn + '_' + v;
      const buf = await p.screenshot({ fullPage: false });
      result[key] = await p.evaluate(() => {
        const vw = innerWidth, r = { hscroll: document.documentElement.scrollWidth > vw + 1, fontBelow12: 0, tapBelow44: 0, tapOff: {}, fontOff: {}, contrastFail: 0, contrastOff: {} };
        const sel = el => el.tagName.toLowerCase() + (el.className && typeof el.className === 'string' ? '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.') : '');
        const vis = el => { const s = getComputedStyle(el); if (s.display === 'none' || s.visibility === 'hidden' || +s.opacity === 0) return null; const rc = el.getBoundingClientRect(); return rc.width && rc.height && rc.top < innerHeight * 3 ? rc : null; };
        document.querySelectorAll('button,a[href],input:not([type=hidden]),select,textarea,[role=button],[role=switch]').forEach(el => { let rc = vis(el); if (rc && Math.min(rc.width, rc.height) < 44) { const ps = getComputedStyle(el, '::before'); if (ps.content !== 'none' && ps.position === 'absolute' && parseFloat(ps.width) >= 44 && parseFloat(ps.height) >= 44) rc = null; } if (rc && /^(checkbox|radio)$/.test(el.type) && el.closest('label')) rc = el.closest('label').getBoundingClientRect();  if (rc && Math.min(rc.width, rc.height) < 44) { r.tapBelow44++; const k = sel(el); r.tapOff[k] = (r.tapOff[k] || 0) + 1; } });

        const parse = c => { const m = c.match(/rgba?\(([\d.]+),\s*([\d.]+),\s*([\d.]+)(?:,\s*([\d.]+))?/); return m ? [+m[1], +m[2], +m[3], m[4] === undefined ? 1 : +m[4]] : null; };
        const lum = ([r, g, b]) => { const f = x => { x /= 255; return x <= .03928 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4); }; return .2126 * f(r) + .7152 * f(g) + .0722 * f(b); };
        const bgOf = el => { let bg = [255, 255, 255]; const chain = []; for (let e = el; e; e = e.parentElement) chain.push(e); for (const e of chain) { const st = getComputedStyle(e); if (st.backgroundImage !== 'none') return null; const c = parse(st.backgroundColor); if (c && c[3] > 0) { if (c[3] >= 1) { bg = c.slice(0, 3); return bg; } } } return bg; };
        document.querySelectorAll('*').forEach(el => { if (!vis(el)) return; if ([...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim())) { const fg = parse(getComputedStyle(el).color), bg = bgOf(el); if (fg && bg) { const a = lum(fg.slice(0, 3)), b2 = lum(bg), cr = (Math.max(a, b2) + .05) / (Math.min(a, b2) + .05); if (cr < 4.5) { r.contrastFail++; const k = sel(el) + ' ' + getComputedStyle(el).color + ' on ' + getComputedStyle(el).backgroundColor; r.contrastOff[k] = (r.contrastOff[k] || 0) + 1; } } } if ([...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim()) && parseFloat(getComputedStyle(el).fontSize) < 12) { r.fontBelow12++; const k = sel(el); r.fontOff[k] = (r.fontOff[k] || 0) + 1; } });
        return r; });
      if (DIR && mode === '--save') fs.writeFileSync(path.join(DIR, key + '.png'), buf);
      if (DIR && mode === '--compare') {
        const f = path.join(DIR, key + '.png');
        if (fs.existsSync(f)) {
          const A = await sharp(f).raw().toBuffer({ resolveWithObject: true }), B = await sharp(buf).raw().toBuffer({ resolveWithObject: true });
          if (A.info.width !== B.info.width || A.info.height !== B.info.height) diffs[key] = 'size'; else { let n = 0; for (let i = 0; i < A.data.length; i += A.info.channels) if (Math.abs(A.data[i] - B.data[i]) + Math.abs(A.data[i + 1] - B.data[i + 1]) + Math.abs(A.data[i + 2] - B.data[i + 2]) > 12) n++; diffs[key] = +(100 * n / (A.info.width * A.info.height)).toFixed(3); }
        } else diffs[key] = 'no-baseline';
      }
    }
    if (errs.length) result[sn + '_errors'] = errs;
    await ctx.close();
  }
  await b.close();
  if (mode === '--save') fs.writeFileSync(path.join(DIR, 'metrics.json'), JSON.stringify(result, null, 1));
  let bad = 0; const tot = { hscroll: 0, fontBelow12: 0, tapBelow44: 0, contrastFail: 0 };
  for (const [k, r] of Object.entries(result)) { if (k.endsWith('_errors')) { console.log('ERR', k, r); bad++; continue; } tot.hscroll += r.hscroll ? 1 : 0; tot.fontBelow12 += r.fontBelow12; tot.tapBelow44 += r.tapBelow44; tot.contrastFail += r.contrastFail; }
  console.log('DOM totals', JSON.stringify(tot));
  if (process.env.OFFENDERS) { const T = {}, Fo = {}, Co = {}; for (const r of Object.values(result)) { if (!r.tapOff) continue; for (const [k, n] of Object.entries(r.contrastOff)) Co[k] = (Co[k] || 0) + n; for (const [k, n] of Object.entries(r.tapOff)) T[k] = (T[k] || 0) + n; for (const [k, n] of Object.entries(r.fontOff)) Fo[k] = (Fo[k] || 0) + n; } const top = o => Object.entries(o).sort((a, b) => b[1] - a[1]).slice(0, 30).map(([k, n]) => n + ' ' + k).join('\n  '); console.log('TAP offenders:\n  ' + top(T)); console.log('CONTRAST offenders:\n  ' + top(Co)); console.log('FONT offenders:\n  ' + top(Fo)); }
  if (mode === '--compare') { const worst = Object.entries(diffs).sort((a, b) => (typeof b[1] === 'number' ? b[1] : 100) - (typeof a[1] === 'number' ? a[1] : 100)); console.log('pixel diff % (worst first):'); worst.slice(0, 40).forEach(([k, v]) => console.log(' ', k, v)); console.log('shots changed:', worst.filter(([, v]) => v !== 0).length, '/', worst.length); }
  if (mode === '--check') { process.exit(tot.hscroll || bad ? 1 : 0); }
})().catch(e => { console.error(e); process.exit(2); });

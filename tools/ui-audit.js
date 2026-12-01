// تدقيق واجهة شامل (شاشات ونوافذ): hscroll، قص النص، تراكب، أهداف لمس، خط<12، تباين (يشمل placeholder والتدرجات)
// الاستعمال: node tools/ui-audit.js '{"role":"owner","w":360,"h":640,"ext":0|1|2,"fs":1}'   (خادم 8765 وNODE_PATH مطلوبان)
// يفشل (exit 1) إن وُجد tap/font/contrast/placeholder/hscroll/أخطاء صفحة. الدور ext: 0 الشاشات، 1 النوافذ، 2 نوافذ إضافية.
const { chromium, devices } = require('playwright');
const fs = require('fs'); const sharp = require('sharp');
const UA = devices['Pixel 5'].userAgent;
const URL = 'http://localhost:8765/admin.html';
const OUT = process.env.AUDIT_OUT || require('os').tmpdir() + '/ui-audit-shots'; fs.mkdirSync(OUT, { recursive: true });
const CFG = JSON.parse(process.argv[2] || '{}');
const role = CFG.role || 'owner', W = CFG.w || 360, H = CFG.h || 640, FS = CFG.fs || 1, tag = CFG.tag || (role + '_e' + (CFG.ext || 0) + '_' + W + 'x' + H + (FS !== 1 ? '_fs' + FS : ''));
const STATES0 = [
 ['home', () => showView('home')], ['stock', () => showView('stock')],
 ['bill_new', () => { showView('bill'); billTab('new'); }], ['z_bill_more', () => { showView('bill'); billTab('new'); if (typeof billMoreToggle === 'function') billMoreToggle(true); }], ['bill_issued', () => { showView('bill'); billTab('issued'); }], ['bill_sync', () => { showView('bill'); billTab('sync'); }],
 ['bill_debt', () => { showView('bill'); billTab('debt'); }], ['bill_reports', () => { showView('bill'); billTab('reports'); }], ['bill_settings', () => { showView('bill'); billTab('settings'); }],
 ['bill_po', () => { showView('bill'); billTab('po'); }],
 ['purch', () => showView('purch')], ['alerts', () => showView('alerts')], ['catalog', () => showView('catalog')], ['dose', () => showView('dose')], ['scan', () => showView('scan')], ['sync', () => showView('sync')],
 ['settings', () => { openCategoryManager(); document.querySelectorAll('.cmb-head').forEach(h => h.parentElement.classList.add('open')); }],
 ['sheet', () => { showView('stock'); openSheet(products[products.length-1].id); }],
 ['filter', () => { showView('stock'); document.getElementById('filterSheet').classList.add('open'); document.getElementById('filterBackdrop').classList.add('open'); try{openFilterSheet()}catch(e){} }],
];
const STATES = (CFG.ext ? null : STATES0);
const EXT = [
 ['x_inventory', () => openInventory()], ['x_log', () => openLogModal()], ['x_miss', () => openMissModal()], ['x_expiry', () => openExpiryModal()], ['x_ingredient', () => openIngredientModal()],
 ['x_recon', () => openRecon()], ['x_trash', () => openTrashModal()], ['x_costsplit', () => openCostSplit()], ['x_cloudbk', () => openCloudBackupsModal()], ['x_sort', () => openSortSheet()],
 ['x_filter', () => openFilterSheet()], ['x_newinvoice', () => newInvoice()], ['x_punew', () => { showView('purch'); puNew(); }], ['x_pos', () => posOpen()], ['x_sp', () => spOpenNow()], ['x_rx', () => rxOpen()],
 ['x_billsheet', () => { showView('bill'); billTab('new'); document.getElementById('billSheet').classList.add('open'); }], ['x_posheet', () => { document.getElementById('poSheet').classList.add('open'); document.getElementById('poSheet').style.display='block'; }],
 ['x_pusel', () => { showView('purch'); document.getElementById('puSelSheet').classList.add('open'); }], ['x_pumonth', () => { showView('purch'); document.getElementById('puMonthSheet').classList.add('open'); }],
 ['x_users', () => openUsers()], ['x_sheet', () => { showView('stock'); openSheet(770003); }], ['x_catmgr_inv', () => { openCategoryManager(); }],
 ['x_swal_confirm', () => Swal.fire({ icon: 'warning', title: 'تأكيد الحذف', text: 'هل تريد المتابعة؟', showCancelButton: true, confirmButtonText: 'نعم', cancelButtonText: 'إلغاء' })],
 ['x_swal_input', () => Swal.fire({ title: 'إدخال', input: 'text', inputPlaceholder: 'اكتب هنا', showCancelButton: true, confirmButtonText: 'حفظ', cancelButtonText: 'إلغاء' })],
];
const EXT2 = [
 ['z_bill_lines', () => { showView('bill'); billTab('new'); billAddProduct(770001); billAddProduct(770002); billAddBlank(); }],
 ['y_addform', () => goAddProduct()], ['y_editform', () => { showView('home'); openFormModal(770003); }], ['y_sglog', () => sgLogOpen()], ['y_hdmore', () => hdMore()], ['y_hdsearch', () => hdSearch()],
 ['y_plshow', () => plShow()], ['y_sp', () => spOpen()], ['y_taxseed', () => taxSeed()], ['y_wa', () => WA.importFlow()], ['y_lan', () => LAN.pairUi()], ['y_abrestore', () => abRestore()], ['y_shrestore', () => shRestore()],
 ['y_count', () => openCountDialog(770003)], ['y_catprice', () => catPrice(770003)], ['y_pz', () => pzOpen(770003)], ['y_scanner', () => hdScan()], ['y_rxnew', () => { rxOpen(); }], ['y_lgHub', () => { showView('purch'); lgHubInit && lgHubInit(); }],
 ['y_dosecalc', () => { showView('dose'); }], ['y_cust', () => cuOpen()], ['y_expenses', () => exOpen()], ['y_followups', () => fuOpen()], ['y_needs', () => exOpen('need')], ['y_needs2', () => exOpen('need2')], ['y_learn', () => learnOpen()], ['y_help', () => helpOpen()], ['y_datahub', () => dhOpen()], ['y_labels', () => lblOpen()], ['y_recon', () => openRecon()],
];
const AUDIT = () => {
  const vw = innerWidth, out = { hscroll: document.documentElement.scrollWidth > vw + 1, over: [], clip: [], overlap: [], tap: [], font: [], contrast: [], complex: 0 };
  const sel = el => el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + (typeof el.className === 'string' && el.className ? '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.') : '');
  const effOpacity = el => { let o = 1; for (let e = el; e; e = e.parentElement) o *= +getComputedStyle(e).opacity; return o; };
  const vis = el => { const cd = el.closest('details:not([open])'); if (cd) { const sm = el.closest('summary'); if (!(sm && sm.parentElement === cd)) return null; } const s = getComputedStyle(el); if (s.display === 'none' || s.visibility === 'hidden') return null; if (effOpacity(el) === 0) return null; const rc = el.getBoundingClientRect(); if (!rc.width || !rc.height) return null; for (let e = el; e && e !== document.body; e = e.parentElement) { const cs = getComputedStyle(e); if (cs.display === 'none') return null; } if (rc.bottom < -5 || rc.right < -5 || rc.left > vw + 5) return null; const cx = Math.min(vw - 1, Math.max(0, rc.left + rc.width / 2)), cy = rc.top + Math.min(rc.height / 2, 10); if (cy >= 0 && cy < innerHeight) { const t = document.elementFromPoint(cx, cy); if (t && t !== el && !el.contains(t) && !t.contains(el)) return null; } return rc; };
  const inView = el => { // inside a hidden/offscreen ancestor? (transform off-screen sheets)
    const rc = el.getBoundingClientRect(); return rc.top < innerHeight * 4; };
  const parse = c => { const m = c.match(/rgba?\(([\d.]+),\s*([\d.]+),\s*([\d.]+)(?:,\s*([\d.]+))?/); return m ? [+m[1], +m[2], +m[3], m[4] === undefined ? 1 : +m[4]] : null; };
  const lum = ([r, g, b]) => { const f = x => { x /= 255; return x <= .03928 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4); }; return .2126 * f(r) + .7152 * f(g) + .0722 * f(b); };
  const over = (f, b) => { const a = f[3]; return [f[0] * a + b[0] * (1 - a), f[1] * a + b[1] * (1 - a), f[2] * a + b[2] * (1 - a)]; };
  const bgOf = el => { const chain = []; for (let e = el; e; e = e.parentElement) chain.push(e); let layers = []; let base = [255, 255, 255]; for (const e of chain) { const st = getComputedStyle(e); if (st.backgroundImage !== 'none') return null; const c = parse(st.backgroundColor); if (c && c[3] > 0) { layers.push(c); if (c[3] >= 1) break; } } let bg = base; for (let i = layers.length - 1; i >= 0; i--) bg = over(layers[i], bg); return bg; };
  const cr = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + .05) / (Math.min(x, y) + .05); };
  const all = [...document.querySelectorAll('body *')].filter(e => !/^(SCRIPT|STYLE|NOSCRIPT|SVG|PATH|LINK|META)$/i.test(e.tagName) && !e.closest('svg'));
  const leaves = [];
  for (const el of all) {
    const rc = vis(el); if (!rc || !inView(el)) continue;
    const s = getComputedStyle(el);
    const hasText = [...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());
    const isField = /^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName) && !/^(checkbox|radio|hidden|file|range)$/.test(el.type);
    // overflow beyond viewport
    if ((rc.right > vw + 2 || rc.left < -2) && hasText) { let sc = false; for (let e = el.parentElement; e; e = e.parentElement) { const o = getComputedStyle(e).overflowX; if (/(auto|scroll|hidden|clip)/.test(o)) { const pr = e.getBoundingClientRect(); if (pr.right <= vw + 2 && pr.left >= -2) { sc = true; break; } } } if (!sc) out.over.push(sel(el) + ' ' + Math.round(rc.left) + '..' + Math.round(rc.right) + ' "' + el.textContent.trim().slice(0, 20) + '"'); }
    if (el.matches('.bill-tabs button,.al-tabs button,.cat-tabs button,.fm-tabs button,.lg-seg button,.lbl-tabs button,.cu-seg button,.dc-tabs button,.ndw-tabs button,.ndw-seg button,#puTabs button,.cn-ptabs button,.un-tab') && el.scrollWidth > el.clientWidth + 1) (out.consist = out.consist || []).push('TAB-OVERFLOW ' + sel(el) + ' ' + el.scrollWidth + '>' + el.clientWidth + ' "' + el.textContent.trim().slice(0, 25) + '"');
    if (hasText) {
      if (!el.closest('.lpg') && !el.matches('.swal2-close.dw-page-x')) leaves.push({ el, rc });
      // clipped text
      if (/(hidden|clip)/.test(s.overflowX) && el.scrollWidth > el.clientWidth + 2 && s.textOverflow !== 'ellipsis') out.clip.push('X ' + sel(el) + ' ' + el.scrollWidth + '>' + el.clientWidth + ' "' + el.textContent.trim().slice(0, 25) + '"');
      if (/(hidden|clip)/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 3 && s.display !== 'inline') out.clip.push('Y ' + sel(el) + ' ' + el.scrollHeight + '>' + el.clientHeight + ' "' + el.textContent.trim().slice(0, 25) + '"');
      if (s.textOverflow === 'ellipsis' && el.scrollWidth > el.clientWidth + 2) out.clip.push('ELL ' + sel(el) + ' "' + el.textContent.trim().slice(0, 25) + '"');
    }
    if (isField && (rc.width < 20)) out.clip.push('narrow field ' + sel(el) + ' ' + Math.round(rc.width));
    if (isField && el.scrollWidth > el.clientWidth + 2 && el.tagName !== 'SELECT' && el.value) out.clip.push('FIELD ' + sel(el) + ' val clipped');
    // contrast
    if (hasText || isField) {
      if (el.disabled || el.closest('[disabled]') || el.matches('.swal2-close.dw-page-x') || el.closest('.lpg')) continue; const fgc = parse(s.color); if (!fgc) continue; const eo = effOpacity(el);
      const bg = bgOf(el); if (!bg) { { const rr = el.getBoundingClientRect(); const t = document.elementFromPoint(Math.min(innerWidth - 1, Math.max(0, rr.left + rr.width / 2)), Math.min(innerHeight - 1, Math.max(0, rr.top + rr.height / 2))); if (el.closest('.home-tile') || rr.bottom > innerHeight || rr.top < 0 || !t || !(t === el || el.contains(t) || t.contains(el))) continue; } out.complex++; (out.cx=out.cx||[]).push({r:(()=>{ const tn=[...el.childNodes].find(n=>n.nodeType===3&&n.textContent.trim()); if(!tn) return [rc.left,rc.top,rc.width,rc.height]; const rg=document.createRange(); rg.selectNodeContents(tn); const q=rg.getBoundingClientRect(); return [q.left,q.top,q.width,q.height]; })(),c:fgc,eo,t:(el.textContent||el.value||'').trim().slice(0,16),s:sel(el),fs:parseFloat(s.fontSize),fw:+s.fontWeight}); out.contrast.push('COMPLEX-BG ' + sel(el) + ' ' + s.color + ' "' + (el.textContent || el.value || '').trim().slice(0, 18) + '"'); continue; }
      const fg = over([fgc[0], fgc[1], fgc[2], fgc[3] * eo], bg); const c = cr(fg, bg);
      const fs = parseFloat(s.fontSize), big = fs >= 24 || (fs >= 18.66 && +s.fontWeight >= 700);
      if (c < (big ? 3 : 4.5)) out.contrast.push(c.toFixed(2) + ' ' + sel(el) + ' ' + s.color + ' on rgb(' + bg.map(Math.round) + ') op' + eo.toFixed(2) + ' "' + (el.textContent || el.value || '').trim().slice(0, 18) + '"');
      if (isField) { const ph = getComputedStyle(el, '::placeholder'); const pc = parse(ph.color); if (pc && el.placeholder && !el.value) { const pf = over([pc[0], pc[1], pc[2], pc[3] * (+ph.opacity || 1)], bg); const c2 = cr(pf, bg); if (c2 < 4.5) out.contrast.push('PLACEHOLDER ' + c2.toFixed(2) + ' ' + sel(el) + ' ' + ph.color + ' "' + el.placeholder.slice(0, 15) + '"'); } if (parseFloat(s.fontSize) < 12) out.font.push('field ' + sel(el)); }
      if (hasText && fs < 12 && !el.closest('.lpg')) out.font.push(sel(el) + ' ' + fs);
    }
  }
  // sibling text overlaps
  for (let i = 0; i < leaves.length; i++) for (let j = i + 1; j < leaves.length; j++) { const a = leaves[i], b = leaves[j]; if (a.el.contains(b.el) || b.el.contains(a.el)) continue; const x = Math.min(a.rc.right, b.rc.right) - Math.max(a.rc.left, b.rc.left), y = Math.min(a.rc.bottom, b.rc.bottom) - Math.max(a.rc.top, b.rc.top); if (x > 4 && y > 4) { const sm = Math.min(a.rc.width * a.rc.height, b.rc.width * b.rc.height); if (x * y > .25 * sm) { const pa = getComputedStyle(a.el).position, pb = getComputedStyle(b.el).position; out.overlap.push(sel(a.el) + ' "' + a.el.textContent.trim().slice(0, 14) + '" x ' + sel(b.el) + ' "' + b.el.textContent.trim().slice(0, 14) + '"'); } } }
  // tap targets
  document.querySelectorAll('button,a[href],input:not([type=hidden]):not(.chk-real),select,textarea,[role=button],[role=switch],[onclick],summary').forEach(el => { let rc = vis(el); if (!rc || !inView(el)) return; if (el.closest('.swal2-container') === null && getComputedStyle(el).pointerEvents === 'none') return; let w = rc.width, h = rc.height; const ps = getComputedStyle(el, '::before'); if (ps.content !== 'none' && ps.position === 'absolute') { w = Math.max(w, parseFloat(ps.width) || 0); h = Math.max(h, parseFloat(ps.height) || 0); } if (/^(checkbox|radio)$/.test(el.type)) { const l = el.closest('label'); if (l) { const lr = l.getBoundingClientRect(); w = Math.max(w, lr.width); h = Math.max(h, lr.height); } } if (Math.min(w, h) < 44) out.tap.push(sel(el) + ' ' + Math.round(w) + 'x' + Math.round(h) + ' "' + (el.textContent || el.getAttribute('aria-label') || '').trim().slice(0, 14) + '"'); });
  out.fieldH = []; document.querySelectorAll('input:not([type=checkbox]):not([type=radio]):not([type=hidden]):not([type=file]):not([type=range]):not([type=color]),select,textarea').forEach(el => { const rc = vis(el); if (!rc || !inView(el) || el.closest('.swal2-container')) return; const st = getComputedStyle(el); const bordered = ['Top','Right','Bottom','Left'].every(sd => parseFloat(st['border' + sd + 'Width']) > 0 && st['border' + sd + 'Style'] !== 'none'); out.fieldH.push((bordered ? 'B' : 'U') + Math.round(rc.height) + ' r' + st.borderTopLeftRadius + ' ' + sel(el)); });
  out.consist = [];
  out.fieldH.forEach(x => { const m = x.match(/^B(\d+) r(\S+) (.*)/); if (m && !/cat-qty|#cq\d|cq\d/.test(m[3]) && (m[1] !== '48' || m[2] !== '12px')) out.consist.push('FIELD ' + x); });
  { const pos = {}; document.querySelectorAll('.bento-card').forEach(c => { const pr = c.querySelector('.bento-price'); const cr = c.getBoundingClientRect(), r = pr && pr.getBoundingClientRect(); if (!r || !cr.width || cr.top > innerHeight * 4) return; const k = Math.round(r.top - cr.top) + ':' + Math.round(cr.bottom - r.bottom); pos[k] = (pos[k] || 0) + 1; }); if (Object.keys(pos).length > 1) out.consist.push('CARD-PRICE positions ' + JSON.stringify(pos)); }
  { const ctl = [...document.querySelectorAll('input:not([type=hidden]):not([type=checkbox]):not([type=radio]),select,textarea,button')].map(e => ({ e, r: vis(e) })).filter(x => x.r && inView(x.e) && x.r.height >= 36 && !x.e.closest('.swal2-container') && !x.e.closest('.home-tile') && !x.e.closest('.bill-tabs') && !x.e.closest('nav') && !x.e.matches('.cat-qty *,.hdt,.small-icon-btn'));
    for (let i = 0; i < ctl.length; i++) for (let j = i + 1; j < ctl.length; j++) { const a = ctl[i], b = ctl[j]; if (a.e.parentElement !== b.e.parentElement) continue; const ac = (a.r.top + a.r.bottom) / 2, bc = (b.r.top + b.r.bottom) / 2; const gap = Math.max(a.r.left, b.r.left) - Math.min(a.r.right, b.r.right); if (Math.abs(ac - bc) < 3 && gap < 24 && Math.abs(a.r.height - b.r.height) > 1) out.consist.push('ADJ ' + sel(a.e) + ' ' + Math.round(a.r.height) + ' vs ' + sel(b.e) + ' ' + Math.round(b.r.height)); } }
  out.btnH = []; document.querySelectorAll('button').forEach(el => { const rc = vis(el); if (!rc || !inView(el) || el.closest('.swal2-container')) return; if (rc.width * rc.height < 400) return; const st = getComputedStyle(el); out.btnH.push(Math.round(rc.height) + ' r' + st.borderTopLeftRadius + ' f' + st.fontSize + ' ' + sel(el)); });
  out.ph=[]; document.querySelectorAll('input[placeholder],textarea[placeholder]').forEach(el=>{ if(/^(checkbox|radio|hidden)$/.test(el.type))return; const ph=getComputedStyle(el,'::placeholder'); const pc=parse(ph.color); const bg=bgOf(el); if(!pc||!bg)return; const pf=over([pc[0],pc[1],pc[2],pc[3]*(+ph.opacity||1)],bg); const c=cr(pf,bg); if(c<4.5) out.ph.push(c.toFixed(2)+' '+sel(el)+' '+ph.color+' on '+bg.map(Math.round)+' vis='+!!vis(el)); });
  // switches
  out.sw = [...document.querySelectorAll('.setup-sw, .switch, label.sw, .tgl')].filter(e => vis(e)).slice(0, 40).map(l => { const r = l.getBoundingClientRect(), i = l.querySelector('input'); return sel(l) + ' ' + Math.round(r.width) + 'x' + Math.round(r.height) + (i ? (i.checked ? ' ON' : ' off') + (i.disabled ? ' dis' : '') : ''); });
  out.visibleCheckbox = [...document.querySelectorAll('input[type=checkbox]')].filter(e => { const r = vis(e); return r && r.width > 8 && getComputedStyle(e).appearance !== 'none' ; }).map(e => sel(e) + ' ' + (e.closest('label') ? sel(e.closest('label')) : '')).slice(0, 15);
  return out;
};

const ST = CFG.ext === 2 ? EXT2 : CFG.ext ? EXT : STATES0;
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({ viewport: { width: W, height: H }, deviceScaleFactor: 1, isMobile: true, hasTouch: true, userAgent: UA, reducedMotion: 'reduce' });
  const errs = []; const report = {};
  async function fresh() {
    const p = await ctx.newPage(); p.on('pageerror', e => errs.push(String(e).slice(0, 140)));
    await p.addInitScript(() => { let _s = 42; Math.random = () => (_s = (_s * 16807) % 2147483647) / 2147483647; });
    await p.goto(process.env.AURL || URL, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3000);
    await p.evaluate((role) => {
      userRole = role; if (role === 'staff') { userPerms = { sell: true, stockView: true, purchases: true, stockEdit: true, scan: true, customers: true, catalog: true, invList: true, cancelOwn: true }; userName = 'موظف'; }
      try { document.getElementById('splashView').style.display = 'none'; } catch (e) { }
      const names = ['Panadol 500mg', 'Augmentin 1g tab', 'Olfen 100 SR', 'Brufen 400mg', 'Amoxil 500 cap', 'Ventolin inhaler', 'Cetirizine 10mg', 'Omeprazole 20mg'];
      names.forEach((n, i) => { if (!products.find(x => x.name === n)) products.push({ id: 770000 + i, name: n, price: 1000 + i * 750, qty: i * 3, loose: i % 2, barcodes: [], barcode: '', cat: 'x', exp: '2026-12-0' + (i + 1) }); });
      try { applyRoleUI(); } catch (e) { } try { renderAll(); } catch (e) { }
      const st = document.createElement('style'); st.textContent = '*{animation:none!important;transition:none!important;caret-color:transparent!important}'; document.head.appendChild(st);
    }, role);
    return p;
  }
  let p = await fresh();
  for (const [name, fn] of ST) {
    if (CFG.ext) { await p.close(); p = await fresh(); }
    const r = await p.evaluate(async (code) => { try { document.querySelectorAll('.swal2-container').forEach(e => e.remove()); document.querySelectorAll('.open').forEach(e => { if (/sheet|backdrop/i.test(e.id)) e.classList.remove('open'); }); const v = eval('(' + code + ')()'); if (v && v.then) await Promise.race([v, new Promise(r => setTimeout(r, 1500))]); return 'ok'; } catch (e) { return 'ERR ' + e; } }, fn.toString());
    await p.waitForTimeout(1100);
    if (FS !== 1) await p.evaluate(fs => { document.querySelectorAll('[data-fsx]').forEach(e => { e.style.removeProperty('font-size'); const o = e.getAttribute('data-fsx'); if (o) e.style.fontSize = o; e.removeAttribute('data-fsx'); }); const L = [...document.querySelectorAll('*')].filter(e => !e.closest('svg')).map(e => [e, parseFloat(getComputedStyle(e).fontSize)]); L.forEach(([e]) => e.setAttribute('data-fsx', e.style.fontSize || '')); L.forEach(([e, f]) => e.style.setProperty('font-size', (f * fs).toFixed(2) + 'px', 'important')); }, FS);
    await p.screenshot({ path: `${OUT}/${tag}_${name}.png` });
    report[name] = { run: r, ...(await p.evaluate(AUDIT)) };
    if (report[name].cx && report[name].cx.length) {
      await p.addStyleTag({ content: '*{color:transparent!important;text-shadow:none!important;-webkit-text-fill-color:transparent!important} svg *{opacity:0!important} img{opacity:0!important}' });
      const buf = await p.screenshot(); await p.evaluate(()=>{const l=document.head.lastElementChild; l.remove();});
      const { data, info } = await sharp(buf).raw().toBuffer({ resolveWithObject: true });
      const lumf = (r,g,b)=>{const f=x=>{x/=255;return x<=.03928?x/12.92:Math.pow((x+.055)/1.055,2.4)};return .2126*f(r)+.7152*f(g)+.0722*f(b)};
      const fails=[];
      for (const c of report[name].cx) { const [x,y,w,h]=c.r.map(Math.round); let worst=99; const fl=lumf(...c.c.slice(0,3)); for(let yy=Math.max(0,y);yy<Math.min(info.height,y+h);yy+=2)for(let xx=Math.max(0,x);xx<Math.min(info.width,x+w);xx+=2){const i=(yy*info.width+xx)*info.channels; let r=data[i],g=data[i+1],b=data[i+2]; const a=c.c[3]*c.eo; r=c.c[0]*a+r*(1-a);g=c.c[1]*a+g*(1-a);b=c.c[2]*a+b*(1-a); const L=lumf(r,g,b), B=lumf(data[i],data[i+1],data[i+2]); const cc=(Math.max(L,B)+.05)/(Math.min(L,B)+.05); if(cc<worst)worst=cc;} const big=c.fs>=24||(c.fs>=18.66&&c.fw>=700); if(worst<(big?3:4.5)) fails.push(worst.toFixed(2)+' '+c.s+' "'+c.t+'" fs'+c.fs); }
      report[name].cxFail=fails;
      report[name].contrast=report[name].contrast.filter(x=>!x.startsWith('COMPLEX-BG')).concat(fails.map(f=>'GRAD '+f));
    }
  }
  report._errors = errs;
  fs.writeFileSync(`${OUT}/${tag}.json`, JSON.stringify(report, null, 1));
  for (const [k, v] of Object.entries(report)) { if (k === '_errors') { console.log('errors', v.slice(0,3)); continue; } console.log(`${k} [${v.run}] hs=${v.hscroll} over=${v.over.length} clip=${v.clip.length} overlap=${v.overlap.length} tap=${v.tap.length} font=${v.font.length} contrast=${v.contrast.length} ph=${v.ph.length}`); }
  let bad = 0; for (const [k, v] of Object.entries(report)) { if (k === '_errors') { bad += v.length; continue; } bad += (String(v.run).startsWith('ERR') ? 1 : 0) + (v.hscroll ? 1 : 0) + v.tap.length + v.font.length + v.contrast.length + (v.ph || []).length + (v.consist || []).length; }
  console.log('TOTAL_VIOLATIONS=' + bad); await b.close(); process.exit(bad ? 1 : 0);
})();

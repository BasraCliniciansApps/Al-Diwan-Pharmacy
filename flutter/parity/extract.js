// Records the sales screen of the REAL web app (the files of this repository,
// as GitHub Pages serves them) in headless Chrome: a screenshot and a JSON list
// of every visible element with its box and computed styles, per state and
// width. Synthetic data, a fake database, no network outside this machine.
//
//   node flutter/parity/extract.js [outDir] [--annotate]
//
// outDir defaults to flutter/build/parity/web. With --annotate a second picture
// with numbered boxes is written beside each screenshot.
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const S = require('./states.js');
const ROOT = path.resolve(__dirname, '../..');
const OUT = path.resolve(process.argv[2] && !process.argv[2].startsWith('--') ? process.argv[2] : path.join(ROOT, 'flutter/build/parity/web'));
const ANNOTATE = process.argv.includes('--annotate');
const ONLY = process.env.ONLY ? process.env.ONLY.split(',') : null;

function serve() {
  const types = { '.js': 'text/javascript', '.html': 'text/html', '.css': 'text/css', '.json': 'application/json', '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.jpg': 'image/jpeg', '.png': 'image/png', '.svg': 'image/svg+xml' };
  const server = http.createServer((q, r) => {
    const f = path.join(ROOT, decodeURIComponent(q.url.split('?')[0]));
    if (!f.startsWith(ROOT + path.sep) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  return new Promise(res => server.listen(0, '127.0.0.1', () => res(server)));
}

async function open(browser, base, size, st) {
  const ctx = await browser.newContext({ viewport: { width: Math.round(size.width), height: size.height }, deviceScaleFactor: size.dpr, isMobile: true, hasTouch: true, serviceWorkers: 'block', timezoneId: 'Asia/Baghdad'   /* the pharmacy's phones, and the app's clock in the same states */, locale: 'en-US', reducedMotion: 'reduce' });
  await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
  const page = await ctx.newPage();
  page.on('pageerror', e => console.log('page error', st.name, e.message));
  await page.clock.setFixedTime(new Date(S.NOW));
  await page.addInitScript(() => { try { localStorage.setItem('diwanDevTag', 'ABC'); } catch (e) { /* none */ } });
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForTimeout(700);
  await page.evaluate(async ({ products, stock, cost, who }) => {
    const copy = o => JSON.parse(JSON.stringify(o));
    const s = document.getElementById('splashView'); if (s) s.remove();
    document.body.dataset.view = 'home';
    userRole = who.role; userName = who.name; userPerms = who.perms;
    currentUser = { uid: 'u1', email: 'demo@demo.invalid' };
    costSplitOn = true; setupMode = false;
    cloudPub = copy(products); stockMap = copy(stock); costMap = who.role === 'owner' ? copy(cost) : {};
    rebuildProducts();
    window.hdAlertN = 0;
    await document.fonts.ready;
    p2Open();
  }, { products: S.products, stock: S.stock, cost: S.cost, who: st.who || S.OWNER });
  await page.waitForTimeout(150);
  return { ctx, page };
}

async function step(page, [op, a, b]) {
  await page.evaluate(([op, a, b]) => {
    const key = id => posGroups().find(g => g.pid === id).key;
    const pill = k => document.querySelector(`.p2-pill[onclick="p2Acc('${k}')"]`).click();
    if (op === 'add') p2AddProduct(a);
    else if (op === 'unit') posSetUnit(key(a), b);
    else if (op === 'qty') posQtySet(key(a), b);
    else if (op === 'held') document.getElementById('p2HBar').click();
    else if (op === 'hold') p2Hold();
    else if (op === 'type') { const q = document.getElementById('p2Q'); q.value = a; q.dispatchEvent(new Event('input', { bubbles: true })); }
    else if (op === 'autocam') { localStorage.setItem('diwanP2AutoCam', '1'); p2AutoSync(); }
    else if (op === 'pill') pill(a);
    else if (op === 'chip') p2Chip(a);
    else if (op === 'crzero') p2CrZero();
    else if (op === 'note') p2RecvAdd(a);
    else if (op === 'round') p2RoundNow();
    else if (op === 'del') document.querySelector('#p2List .pos-x').click();
    else if (op === 'cancel') document.querySelector('.p2-btns .pos-big.cx').click();
    else if (op === 'issue') p2Issue(false);
    else if (op === 'menu') hdMore();
    else if (op === 'issueprint') p2Issue(true);
    else if (op === 'done') { p2.done = true; bill.issued = true; p2Render(); }   // the issued view, without writing anything
    else if (op === 'drop') document.querySelector('.p2-hx').click();
    else if (op === 'native') window.NAT = { is: true, printBill: () => { } };   // as inside the Android app
    else if (op === 'skip') document.querySelector('.swal2-deny').click();
    else if (op === 'enter') p2Enter();
    else if (op === 'batch') document.querySelector('#p2List .p2-chip').click();
    else if (op === 'stock') document.querySelector('#p2List .pos-stk').click();
    else if (op === 'peek') pvPeek();
    else if (op === 'edit') { bill.issued = true; bill.no = 'INV-1ABC-0001'; bill.date = '2026-12-26'; billEditBase = JSON.parse(JSON.stringify(bill)); bill.editing = true; p2Open(); }   // an issued bill opened for editing, nothing written
    else if (op === 'scan') { window.startBarcodeCamera = async () => { }; p2Scan(); }
    else if (op === 'read') { p2ByCode(a, true); bcShowLast(a); }
    else if (op === 'readunknown') { p2.unk = a; p2.unkAt = Date.now(); p2ByCode(a, true); }
    else if (op === 'countmode') { setupMode = true; localStorage.setItem(SC_LS, JSON.stringify({ ...scCfg(), posCount: true })); }
    else if (op === 'miss') fmQuick(null, a);
    else if (op === 'fold') document.querySelector('.p2-fold').click();
  }, [op, a, b]);
  await page.waitForTimeout(120);
  if (op === 'peek') { await page.waitForSelector('#pvOv img', { timeout: 15000 }); await page.waitForTimeout(1500); }
}

// Every visible element, in document order.
function collect() {
  const roots = [document.getElementById('p2Ov'), document.getElementById('hmWrap'), document.getElementById('spModal'), document.getElementById('barcodeModal'), document.querySelector('.swal2-container'), document.getElementById('pvOv'), ...[...document.body.children].filter(e => /toast/i.test(e.id + e.className) && !/swal2/.test(e.className))].filter(Boolean);
  const out = [];
  const num = v => Math.round(v * 100) / 100;
  for (const root of roots) for (const e of [root, ...root.querySelectorAll('*')]) {
    if (e.closest('svg') && e.tagName.toLowerCase() !== 'svg') continue;
    const cs = getComputedStyle(e), r = e.getBoundingClientRect();
    if (cs.display === 'none' || cs.visibility === 'hidden' || r.width <= 0 || r.height <= 0 || r.bottom <= 0 || r.top >= innerHeight) continue;
    const text = [...e.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent).join('').trim() || (e.tagName === 'INPUT' ? (e.value || e.placeholder || '') : '');
    // where the glyphs themselves are: an element's box says nothing of its text
    let ink = null;
    for (const n of e.childNodes) {
      if (n.nodeType !== 3 || !n.textContent.trim()) continue;
      const range = document.createRange(); range.selectNodeContents(n);
      for (const q of range.getClientRects()) ink = ink ? [Math.min(ink[0], q.left), Math.min(ink[1], q.top), Math.max(ink[2], q.right), Math.max(ink[3], q.bottom)] : [q.left, q.top, q.right, q.bottom];
    }
    const style = {};
    const want = { color: 'color', background: 'background-color', image: 'background-image', font: 'font-family', size: 'font-size', weight: 'font-weight', line: 'line-height', spacing: 'letter-spacing', radius: 'border-radius', border: 'border-top', borderBottom: 'border-bottom', padding: 'padding', margin: 'margin', gap: 'gap', shadow: 'box-shadow', opacity: 'opacity' };
    for (const [k, p] of Object.entries(want)) {
      let v = cs.getPropertyValue(p);
      if (!v || v === 'none' || v === 'normal' && k !== 'weight' || v === '0px' || v === 'rgba(0, 0, 0, 0)' || v.startsWith('0px none') || (k === 'opacity' && v === '1')) continue;
      if (k === 'image') v = v.slice(0, 160);
      style[k] = v;
    }
    out.push({
      id: out.length + 1,
      el: e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (typeof e.className === 'string' && e.className.trim() ? '.' + e.className.trim().split(/\s+/).join('.') : ''),
      box: [num(r.left), num(r.top), num(r.width), num(r.height)],
      ...(text ? { text } : {}),
      ...(ink ? { ink: [num(ink[0]), num(ink[1]), num(ink[2] - ink[0]), num(ink[3] - ink[1])] } : {}),
      ...(e.tagName.toLowerCase() === 'svg' ? { svg: e.outerHTML } : {}),
      ...(e.disabled ? { disabled: true } : {}),
      style,
    });
  }
  return out;
}

(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const server = await serve(), base = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch({ args: ['--font-render-hinting=none'] });   // glyph widths as on a phone, not rounded to desktop hinting
  for (const size of S.sizes) {
    for (const st of S.states) {
      if (ONLY && !ONLY.includes(st.name)) continue;
      const { ctx, page } = await open(browser, base, st.kb ? { ...size, height: size.height - st.kb } : size, st);
      for (const s of st.steps) await step(page, s);
      if (st.alerts) await page.evaluate(n => { window.hdAlertN = n; hdToolsRefresh(); }, st.alerts);
      await page.waitForTimeout(st.name === 'menu' || st.keepToast ? 450 : 250);
      if (!st.keepToast) await page.evaluate(() => document.querySelectorAll('.swal2-container').forEach(e => e.remove()));
      await page.evaluate(() => { if (document.activeElement) document.activeElement.blur(); });
      const name = `${size.id}_${st.name}`;
      const elements = await page.evaluate(collect);
      // the dot follows a connection this run does not have: green, or grey when offline (set last: the page resets it)
      await page.evaluate(v => {
        window.syncRefresh = window.setSyncText = () => {};   // no timer may repaint it before the picture
        document.querySelectorAll('.sync-dot').forEach(d => { d.dataset.state = v; delete d.dataset.pend; });
      }, st.dot || (st.offline ? 'off' : 'ok'));
      await page.screenshot({ path: path.join(OUT, name + '.png'), animations: 'disabled' });
      fs.writeFileSync(path.join(OUT, name + '.json'), JSON.stringify({ state: st.name, size, elements }, null, 1) + '\n');
      if (ANNOTATE) {
        await page.evaluate(els => {
          const layer = document.createElement('div'); layer.id = 'parityMarks'; layer.style.cssText = 'position:fixed;inset:0;z-index:2147483647;pointer-events:none;direction:ltr';
          for (const e of els) {
            const [x, y, w, h] = e.box, d = document.createElement('div');
            d.style.cssText = `position:absolute;left:${x}px;top:${y}px;width:${w}px;height:${h}px;outline:1px solid rgba(255,0,128,.55)`;
            d.innerHTML = `<span style="position:absolute;left:0;top:0;font:7px/8px monospace;background:#ff0080;color:#fff">${e.id}</span>`;
            layer.appendChild(d);
          }
          document.body.appendChild(layer);
        }, elements);
        await page.screenshot({ path: path.join(OUT, name + '.marked.png'), animations: 'disabled' });
      }
      await ctx.close();
    }
  }
  await browser.close(); server.close();
  console.log('web states recorded in', OUT);
})().catch(e => { console.error(e); process.exit(1); });

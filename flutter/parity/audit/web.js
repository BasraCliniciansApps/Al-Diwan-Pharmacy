// Opens the real web app (this repository's files) with the audit's data.
const fs = require('fs'), path = require('path'), http = require('http');
const D = require('./data.js');
const ROOT = path.resolve(__dirname, '../../..');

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
  const ctx = await browser.newContext({ viewport: { width: Math.round(size.width), height: size.height }, deviceScaleFactor: size.dpr, isMobile: true, hasTouch: true, serviceWorkers: 'block', timezoneId: 'Asia/Baghdad', locale: 'en-US', reducedMotion: 'reduce' });
  await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
  const page = await ctx.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.clock.setFixedTime(new Date(D.NOW));
  await page.addInitScript(d => {
    try {
      localStorage.setItem('diwanDevTag', 'ABC');
      localStorage.setItem('diwanInvoicesLocal', JSON.stringify(d.invoices));
      localStorage.setItem('diwanPurchasesLocal', JSON.stringify(d.un ? d.purchases.concat(d.unifyLists) : d.purchases));
      localStorage.setItem('diwanSuppliers', JSON.stringify(d.suppliers));
      localStorage.setItem('diwanLedgerLocal', JSON.stringify(d.xf ? d.ledger.concat(d.xferLedger) : d.ex ? d.ledger.concat(d.expLedger) : d.sm ? d.ledger.concat(d.xferLedger, d.expLedger, d.fin ? d.finLedger : []) : d.ledger));
    } catch (e) { /* none */ }
  }, { ...D, un: /^un_/.test(st.name), xf: /^xf_/.test(st.name), ex: /^ex_/.test(st.name), sm: /^sm_/.test(st.name), fin: /^sm_fin_/.test(st.name) });
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForTimeout(800);
  await page.evaluate(async ({ products, stock, cost, who, login }) => {
    const copy = o => JSON.parse(JSON.stringify(o));
    const s = document.getElementById('splashView'); if (s) s.remove();
    if (login) { showView('login'); return; }
    userRole = who.role; userName = who.name; userPerms = who.perms;
    currentUser = { uid: 'u1', email: 'demo@demo.invalid' };
    costSplitOn = true; setupMode = false;
    cloudPub = copy(products); stockMap = copy(stock); costMap = who.role === 'owner' ? copy(cost) : {};
    rebuildProducts();
    document.body.classList.add('admin-mode');
    if (typeof applyRoleUI === 'function') applyRoleUI();
    document.body.classList.toggle('can-stockedit', can('stockEdit'));
    window.hdAlertN = 0;
    await document.fonts.ready;
    document.body.dataset.view = 'home';
    showView('home');
  }, { products: D.products, stock: D.stock, cost: D.cost, who: st.seller ? D.SELLER : D.OWNER, login: !!st.login });
  await page.waitForTimeout(250);
  return { ctx, page, errors };
}
module.exports = { serve, open, ROOT };

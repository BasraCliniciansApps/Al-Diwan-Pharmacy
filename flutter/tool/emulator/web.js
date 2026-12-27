// The REAL web app (admin.html) served locally and signed in to the emulators.
// No request may reach a real Firebase project.
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const { PASSWORD, users } = require('./data.js');
const ROOT = path.resolve(__dirname, '../../..');
const DOCS = 'http://127.0.0.1:8080/v1/projects/demo-diwan/databases/(default)/documents';
const assert = (c, m) => { if (!c) throw new Error('web check failed: ' + m); };

async function serve() {
  const types = { '.js': 'text/javascript', '.html': 'text/html', '.css': 'text/css', '.json': 'application/json' };
  const server = http.createServer((q, r) => {
    const f = path.join(ROOT, decodeURIComponent(q.url.split('?')[0]));
    if (!f.startsWith(ROOT + path.sep) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  await new Promise(res => server.listen(0, '127.0.0.1', res));
  return server;
}

// A fresh browser profile with the owner signed in and the catalogue loaded.
async function openWeb(server, who = 'owner') {
  const base = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ serviceWorkers: 'block' });
  const bad = [];
  await ctx.route('**/*', r => {
    const u = new URL(r.request().url());
    if (u.hostname === '127.0.0.1' || u.hostname === 'localhost' || (u.hostname === 'www.gstatic.com' && u.pathname.startsWith('/firebasejs/'))) return r.continue();
    // Everything else is cut off. The web also counts documents with a plain
    // REST call to googleapis; it is blocked too, and must name the demo project.
    if (/al-d1/.test(u.href) || (/firestore|identitytoolkit|securetoken|firebaseio|firebaseapp/.test(u.href) && !u.pathname.startsWith('/v1/projects/demo-diwan/'))) bad.push(u.href);
    return r.abort();
  });
  const page = await ctx.newPage();
  page.on('pageerror', e => console.log('web page error:', e.message));
  await page.addInitScript(() => {
    let fb;
    Object.defineProperty(window, 'firebase', {
      configurable: true,
      get: () => fb,
      set: v => {
        fb = v;
        const init = v.initializeApp.bind(v);
        v.initializeApp = (cfg, name) => {
          const app = init({ ...cfg, apiKey: 'fake-key', projectId: 'demo-diwan', authDomain: 'demo-diwan.firebaseapp.com', storageBucket: 'demo-diwan.appspot.com' }, name);
          app.firestore().useEmulator('127.0.0.1', 8080);
          app.auth().useEmulator('http://127.0.0.1:9099', { disableWarnings: true });
          return app;
        };
      },
    });
  });
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForFunction(() => window.firebase && firebase.apps.length && typeof auth !== 'undefined' && auth, null, { timeout: 60000 });
  assert(await page.evaluate(() => firebase.app().options.projectId) === 'demo-diwan', 'the page must use the demo project');
  await page.evaluate(([e, p]) => auth.signInWithEmailAndPassword(e, p), [users[who].email, PASSWORD]);
  if (who === 'owner') await page.waitForFunction(() => userRole === 'owner' && products.some(p => p.id === 1 && p.qty !== undefined) && Object.keys(stockMap).length >= 40, null, { timeout: 90000 });
  else await page.waitForFunction(() => userRole !== 'owner' && typeof userPerms !== 'undefined' && userPerms && userPerms.customers, null, { timeout: 90000 });
  await page.evaluate(() => {
    Swal.fire = async () => ({ isConfirmed: true }); Swal.isVisible = () => false;
    posBeep = () => {}; spAltAsk = async () => null;
  });
  return { browser, page, bad };
}

module.exports = { ROOT, DOCS, assert, serve, openWeb };

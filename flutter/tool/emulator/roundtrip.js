// The other half of the round trip: the REAL web app (admin.html) signed in to
// the same emulators. No request may reach a real Firebase project.
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const { PASSWORD, users } = require('./data.js');
const ROOT = path.resolve(__dirname, '../../..');
const DOCS = 'http://127.0.0.1:8080/v1/projects/demo-diwan/databases/(default)/documents';
const assert = (c, m) => { if (!c) throw new Error('web check failed: ' + m); };

const decode = v => 'integerValue' in v ? Number(v.integerValue) : 'mapValue' in v ? fields(v.mapValue) : 'arrayValue' in v ? (v.arrayValue.values || []).map(decode) : 'nullValue' in v ? null : Object.values(v)[0];
const fields = m => Object.fromEntries(Object.entries(m.fields || {}).map(([k, v]) => [k, decode(v)]));
const encode = v => typeof v === 'boolean' ? { booleanValue: v } : typeof v === 'number' ? { integerValue: String(v) } : typeof v === 'string' ? { stringValue: v } : { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, encode(x)])) } };
const get = async doc => { const r = await fetch(DOCS + '/' + doc, { headers: { authorization: 'Bearer owner' } }); if (r.status === 404) return null; assert(r.ok, doc + ' ' + r.status); return fields(await r.json()); };
const say = async (step, data) => { const r = await fetch(DOCS + '/rt_signal/' + step, { method: 'PATCH', headers: { authorization: 'Bearer owner', 'content-type': 'application/json' }, body: JSON.stringify({ fields: encode(data).mapValue.fields }) }); assert(r.ok, 'signal ' + step); };
const hear = async step => { for (let i = 0; i < 1800; i++) { const d = await get('rt_signal/' + step); if (d) return d; await new Promise(r => setTimeout(r, 500)); } throw new Error('timed out waiting for ' + step); };
const stockOf = async ids => Object.fromEntries(await Promise.all(ids.map(async id => { const s = await get('pharmacy_stock/' + id); return [String(id), { qty: s.qty || 0, loose: s.loose || 0 }]; })));

(async () => {
  const types = { '.js': 'text/javascript', '.html': 'text/html', '.css': 'text/css', '.json': 'application/json' };
  const server = http.createServer((q, r) => {
    const f = path.join(ROOT, decodeURIComponent(q.url.split('?')[0]));
    if (!f.startsWith(ROOT + path.sep) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  await new Promise(res => server.listen(0, '127.0.0.1', res));
  const base = 'http://127.0.0.1:' + server.address().port;
  // the first signal: the phone has sold
  const first = await hear('flutter1');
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
  await page.evaluate(([e, p]) => auth.signInWithEmailAndPassword(e, p), [users.owner.email, PASSWORD]);
  await page.waitForFunction(() => userRole === 'owner' && products.some(p => p.id === 1 && p.qty !== undefined) && Object.keys(stockMap).length >= 40, null, { timeout: 90000 });
  await page.evaluate(() => {
    Swal.fire = async () => ({ isConfirmed: true }); Swal.isVisible = () => false;
    posBeep = () => {}; spAltAsk = async () => null;
  });
  // waits until the web's own stock equals the server's (its listener delivered)
  const synced = async stock => page.waitForFunction(s => Object.entries(s).every(([id, v]) => { const p = products.find(x => x.id === +id); return p && (parseInt(p.qty) || 0) === v.qty && (parseInt(p.loose) || 0) === v.loose; }), stock, { timeout: 60000 });
  const issued = async () => page.evaluate(() => loadInvoices(0));   // the web refetches every 3 minutes; force it
  const invoice = id => page.evaluate(i => { const b = billAll.find(x => x.id === i); return b && { total: invTotalOf(b), items: b.items.length, cancelled: !!b.cancelled, no: b.no }; }, id);
  const webSell = (lines) => page.evaluate(async ls => {
    bill = emptyInvoice(); writeInvoiceFields();
    ls.forEach(([pid, unit, n]) => posAdd(pid, unit, n));
    await issueInvoice(false, true);
    await new Promise(r => setTimeout(r, 1500));
    return bill.issued ? bill.id : null;
  }, lines);

  const start = await stockOf([1, 2, 3, 33, 34]);   // after the two phone sales
  await synced(start);
  await issued();
  for (const [id, total] of [[first.a, first.totalA], [first.b, first.totalB]]) {
    const inv = await invoice(id);
    assert(inv && inv.total === total && inv.items >= 2 && !inv.cancelled, 'the phone invoice shows in «الصادرة»: ' + JSON.stringify(inv));
  }
  console.log('web: phone invoices listed');
  // the batches the phone wrote add up to the quantity, and the web holds the same
  const two = await get('pharmacy_stock/2');
  const units = Object.values(two.bt || {}).reduce((s, b) => s + (b.q || 0) * 10 + (b.l || 0), 0);
  assert(units === two.qty * 10 + (two.loose || 0), 'batches after the phone sales: ' + JSON.stringify(two));
  const webUnits = await page.evaluate(() => getBatches(products.find(p => p.id === 2)).reduce((s, b) => s + b.q * 10 + b.l, 0));
  assert(webUnits === units, 'the web sees the same batches');
  assert(await page.evaluate(async () => { await invCheckUnsent(); return !(window.INV_UNSENT || []).length; }), 'nothing is marked «لم تُزامن»');
  // cancel a
  await page.evaluate(async id => { await cancelInvoiceRun(billAll.find(x => x.id === id)); await new Promise(r => setTimeout(r, 1500)); }, first.a);
  // edit b: item 33 from 3 to 1
  await page.evaluate(async id => {
    bill = JSON.parse(JSON.stringify(billAll.find(x => x.id === id))); writeInvoiceFields();
    editIssuedInvoice(); posQtySet('33|pack', 1);
    await saveInvoiceEdit(false);
    await new Promise(r => setTimeout(r, 1500));
  }, first.b);
  let now = await stockOf([1, 2, 3, 33, 34]);
  assert(now['1'].qty === start['1'].qty + 2, 'cancel returned item 1');
  assert(now['2'].qty * 10 + now['2'].loose === start['2'].qty * 10 + start['2'].loose + 4, 'cancel returned the strips');
  assert(now['33'].qty === start['33'].qty + 2, 'edit returned two of item 33');
  assert(now['3'].qty === start['3'].qty, 'edit kept item 3');
  // the web sells
  const c = await webSell([[1, 'pack', 3], [3, 'pack', 1]]);
  assert(c, 'web sale issued');
  now = await stockOf([1, 2, 3, 33]);
  assert(now['1'].qty === start['1'].qty - 1 && now['3'].qty === start['3'].qty - 1, 'web sale stock');
  await say('web1', { c, stock: now });
  console.log('web: cancelled, edited, sold');

  await hear('flutter2');
  const restored = await stockOf([1, 2, 3, 33]);
  assert(restored['1'].qty === start['1'].qty + 2 && restored['3'].qty === start['3'].qty, 'phone cancel restored the web sale: ' + JSON.stringify(restored));
  await synced(restored);
  await issued();
  assert((await invoice(c)).cancelled, 'the web shows the invoice cancelled');
  await page.evaluate(async id => { await cancelInvoiceRun(billAll.find(x => x.id === id)); await new Promise(r => setTimeout(r, 1500)); }, c);
  assert(JSON.stringify(await stockOf([1, 2, 3, 33])) === JSON.stringify(restored), 'a second cancel on the web returns nothing');
  await say('web2', { stock: restored });
  console.log('web: saw the phone cancel');

  for (let i = 0; i < 2; i++) {
    await hear('alt_flutter' + i);
    await synced(await stockOf([34]));
    assert(await webSell([[34, 'pack', 1]]), 'web sale ' + i);
    await say('alt_web' + i, { stock: await stockOf([34]) });
  }
  assert((await stockOf([34]))['34'].qty === start['34'].qty - 4, 'alternating sales add up');
  await hear('done');
  assert(!bad.length, 'requests to a real backend were attempted: ' + bad.join(' '));
  console.log('web: round trip ok');
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

// Golden cases for «مسدَّد للمذاخر»: the REAL web lgPayForm, lgPayCalc and lgSave
// run in headless Chrome: the fields are typed into the form the web builds, and
// the document it writes is recorded by a fake database. Synthetic data only, no
// network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_supplier_pay_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00.000Z';

// type: [field, text] in the order a person types; by / stmt as chosen
const S = (name, type, more) => ({ name, supplier: 'Sample Store', date: '2026-12-20', type, by: 'accounts', no: '', note: '', stmt: false, ...more });
const E = [
  S('net_only', [['swPG', '1000']]),
  S('percent', [['swPG', '97000'], ['swPP', '3']]),
  S('percent_drops_fraction', [['swPG', '100000'], ['swPP', '3']]),
  S('percent_half', [['swPG', '1000.5'], ['swPP', '2.5']]),
  S('percent_first', [['swPP', '10'], ['swPG', '900']]),
  S('typed_discount', [['swPG', '9000'], ['swPD', '500']]),
  S('typed_over_percent', [['swPG', '9000'], ['swPP', '5'], ['swPD', '1000']]),
  S('typed_then_amount_changes', [['swPG', '9000'], ['swPD', '500'], ['swPG', '4000']]),
  S('typed_then_percent', [['swPG', '9000'], ['swPD', '500'], ['swPP', '4']]),
  S('typed_emptied', [['swPG', '9000'], ['swPP', '5'], ['swPD', '']]),
  S('typed_zero', [['swPG', '9000'], ['swPD', '0']]),
  S('percent_zero', [['swPG', '9000'], ['swPP', '0']]),
  S('percent_hundred', [['swPG', '9000'], ['swPP', '100']]),
  S('all_fields', [['swPG', '2500']], { supplier: 'مذخر تجريبي', by: 'me', no: ' R-7 ', note: ' ملاحظة ', stmt: true }),
];

(async () => {
  const types = { '.js': 'text/javascript', '.html': 'text/html', '.css': 'text/css', '.json': 'application/json' };
  const server = http.createServer((q, r) => {
    const f = path.join(ROOT, decodeURIComponent(q.url.split('?')[0]));
    if (!f.startsWith(ROOT + path.sep) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  await new Promise(res => server.listen(0, '127.0.0.1', res));
  const base = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const out = [];
  for (const sc of E) {
    const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block' });
    await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
    const page = await ctx.newPage();
    await page.clock.setFixedTime(new Date(NOW));
    await page.goto(base + '/admin.html', { waitUntil: 'load' });
    await page.waitForTimeout(1200);
    const res = await page.evaluate(async sc => {
      const writes = [];
      db = { collection: c => ({ doc: id => ({ id, parent: { id: c }, set: async data => { writes.push({ path: c + '/' + id, data: JSON.parse(JSON.stringify(data)) }); } }) }) };
      isFirebaseReady = true; currentUser = { uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2', email: 'owner@demo.invalid' }; userRole = 'owner'; fv = () => ({ serverTimestamp: () => ({ $serverTs: 1 }) });
      window.firebase = { firestore: { FieldValue: { serverTimestamp: () => ({ $serverTs: 1 }) } } };
      puSuppliers = [{ id: 's1', name: sc.supplier }]; lgAll = [];
      lgPayRender = () => {};
      let refused = null;
      Swal = { showValidationMessage: m => { refused = m; }, close: () => {}, isVisible: () => false, fire: async o => {
        if (!o.preConfirm) return { isConfirmed: true };
        const box = document.createElement('div'); box.innerHTML = o.html; document.body.appendChild(box);
        if (o.didOpen) o.didOpen(box);
        const type = (id, v) => { const el = document.getElementById(id); el.value = v; el.dispatchEvent(new Event('input', { bubbles: true })); };
        type('swPS', sc.supplier); document.getElementById('swPDt').value = sc.date;
        sc.type.forEach(([id, v]) => type(id, v));
        document.getElementById('swPBy').value = sc.by; document.getElementById('swPNo').value = sc.no; document.getElementById('swPNote').value = sc.note; document.getElementById('swPSt').checked = sc.stmt;
        const shown = { disc: document.getElementById('swPD').value, gross: document.getElementById('swPN').textContent };
        const value = o.preConfirm(); box.remove(); window.__shown = shown;
        return { isConfirmed: !!value, value };
      } };
      await lgPayForm('pay', null);
      await new Promise(r => setTimeout(r, 300));
      const w = writes.filter(x => x.path.startsWith('pharmacy_ledger/'));
      if (refused || w.length !== 1) return { error: refused || ('writes ' + w.length) };
      return { path: w[0].path, doc: w[0].data, shown: window.__shown };
    }, sc);
    if (res.error) throw new Error(sc.name + ': ' + res.error);
    out.push({ ...sc, ...res });
    await ctx.close();
  }
  await browser.close();
  server.close();
  fs.writeFileSync(path.join(OUT, 'supplier_pay.json'), JSON.stringify(out));
  console.log('wrote', out.length, 'cases');
  for (const c of out) console.log(c.name, c.doc.gross, c.doc.disc, c.doc.pct, c.doc.net, c.shown.disc, c.shown.gross);
  console.log(JSON.stringify(out[out.length - 1].doc));
})().catch(e => { console.error(e); process.exit(1); });

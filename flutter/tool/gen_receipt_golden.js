// Golden text for printing: the REAL web rcHtml (receipt.js), the captured
// #billSheet and cuPrint, run in headless Chrome on synthetic data. With
// WEB_SHOTS=<dir> it also saves the web's own images, to compare by eye.
// Usage: node flutter/tool/gen_receipt_golden.js   (needs `playwright`)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const SHOTS = process.env.WEB_SHOTS;

const meta = { addr: 'البصرة - شارع تجريبي', phone: '0700 000 0000', lic: '12345', exp: '1', cl: '0', ret: 'الأدوية المباعة لا تُرد ولا تُستبدل بعد الاستلام', foot: 'شكراً لثقتكم' };
const products = [{ id: 1, name: 'Amoxil', subType: 'شريط', subCount: 10 }, { id: 2, name: 'Sample', subType: '2', subCount: 10 }];
const item = (name, qty, price, more) => ({ pid: 9, name, qty, price, unit: 'pack', partType: '', ...more });
const two = [item('Augmentin 625mg | Tab', 2, 5750, { exp: '2027-03' }), item('باراسيتامول شراب للأطفال Paracetamol 120mg/5ml', 1, 1500)];
const inv = more => ({ id: 'i1', no: 'INV-1ABC-0042', date: '2026-12-26', issuedTs: '2026-12-26T14:05:00.000Z', issued: true, cancelled: false, items: two, discount: '', paid: '', customer: '', doctor: '', notes: '', to: '', ...more });
const cases = {
  cash: [inv({})],
  credit: [inv({ paid: 0, customer: 'زبون تجريبي', doctor: 'د. سامي' })],
  partial: [inv({ paid: 5000, customer: 'زبون تجريبي', notes: 'ملاحظة تجريبية: يؤخذ بعد الأكل' })],
  paid_text: [inv({ paid: '5000', customer: 'زبون تجريبي' })],
  overpaid: [inv({ paid: 20000, customer: 'زبون تجريبي' })],
  discount: [inv({ discount: '500', to: 'شركة تجريبية' })],
  discount_over: [inv({ discount: 999999 })],
  parts: [inv({ items: [item('Amoxil 500', 3, 250, { pid: 1, unit: 'part', partType: 'شريط' }), item('Sample two', 1, 300, { pid: 2, unit: 'part', partType: '2' }), item('Gone product', 2, 100, { pid: 77, unit: 'part', partType: 'جزء' }), item('Gone named', 0.5, 999.5, { pid: 78, unit: 'part', partType: 'شريط' })] })],
  long_names: [inv({ items: [item('Very long English product name with many words | 500mg Film Coated Tablets | Manufacturer Name International', 1, 125000), item('مستحضر تجريبي باسم طويل جداً يحتوي على كلمات كثيرة لاختبار التفاف السطر Vitamin C 1000', 12, 2750)], customer: 'زبون باسم طويل جداً لاختبار التفاف السطر في الفاتورة' })] ,
  exp_off: [inv({}), { exp: '0' }],
  clear_on: [inv({ paid: 1000, customer: 'زبون تجريبي', notes: 'ملاحظة' }), { cl: '1' }],
  cancelled: [inv({ cancelled: true, customer: 'زبون تجريبي' })],
  empty_meta: [inv({}), { addr: '', phone: '', lic: '', ret: '', foot: '' }],
  total_zero: [inv({ items: [item('Free sample', 1, 0)] })],
  sixty: [inv({ items: Array.from({ length: 60 }, (_, i) => item('Sample item number ' + (i + 1), 1 + (i % 3), 250 * (1 + (i % 7)), i % 4 ? {} : { exp: '2027-0' + (1 + i % 9) })) })],
};
const stmt = [
  { id: 'a', no: 'INV-1ABC-0001', issued: true, customer: 'زبون تجريبي', date: '2026-10-01', issuedTs: '1', items: [{ qty: 3, price: 5000 }], paid: 7000, payments: [{ pid: 'p1', at: '2026-11-02', amount: 2000, by: 'المدير' }] },
  { id: 'b', no: 'INV-1ABC-0002', issued: true, customer: 'زبون تجريبي', date: '2026-11-05', issuedTs: '2', items: [{ qty: 2, price: 12750 }], paid: '0' },
  { id: 'c', no: 'INV-1ABC-0003', issued: true, customer: 'زبون تجريبي', date: '2026-12-20', issuedTs: '3', items: [{ qty: 1, price: 999.5 }], paid: '' },
];
const words = [0, 1, 2, 3, 10, 11, 19, 20, 21, 99, 100, 101, 200, 300, 999, 1000, 1001, 2000, 3000, 10000, 11000, 21500, 100000, 101000, 1000000, 2000000, 3000000, 11000000, 1000000000, 2000000000, 3000000000, 12345678901, 999999999999, 1e12, -5, 0.4, 999.5];
const codes = ['INV-1ABC-0042', 'INV-2XYZ-9999', 'INV-XAB7Q2-0001', 'A', ''];

(async () => {
  const types = { '.js': 'text/javascript', '.html': 'text/html', '.css': 'text/css', '.json': 'application/json', '.woff2': 'font/woff2', '.jpg': 'image/jpeg', '.png': 'image/png' };
  const server = http.createServer((q, r) => {
    const f = path.join(ROOT, decodeURIComponent(q.url.split('?')[0]));
    if (!f.startsWith(ROOT + path.sep) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { r.writeHead(404); return r.end(); }
    r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
  });
  await new Promise(res => server.listen(0, '127.0.0.1', res));
  const base = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block', viewport: { width: 900, height: 1200 } });
  await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
  const page = await ctx.newPage();
  await page.clock.setFixedTime(new Date('2026-12-26T09:00:00Z'));
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForTimeout(2000);
  await page.evaluate(p => { products.length = 0; products.push(...p); }, products);

  const out = { meta, products, cases: {} };
  out.words = await page.evaluate(ws => ws.map(n => [n, numberToArabicWords(n)]), words);
  out.codes = await page.evaluate(cs => cs.filter(Boolean).map(c => [c, lblBits(c)]), codes);
  const save = (name, url) => fs.writeFileSync(path.join(SHOTS, name + '.png'), Buffer.from(url.split(',')[1], 'base64'));
  if (SHOTS) fs.mkdirSync(SHOTS, { recursive: true });

  for (const [name, [invoice, over]] of Object.entries(cases)) {
    const m = { ...meta, ...over };
    const r = await page.evaluate(([b, m]) => {
      localStorage.setItem(BILL_LS.meta, JSON.stringify(m));
      bill = JSON.parse(JSON.stringify(b));
      const txt = e => e ? e.textContent.replace(/\s+/g, ' ').trim() : '';
      // thermal
      const host = document.createElement('div'); host.innerHTML = rcHtml(576, 'icon.jpg');
      const t = [];
      const walk = e => {
        const c = e.classList;
        if (c.contains('rc-hd')) { t.push('logo'); t.push('shop|' + txt(e.querySelector('.rc-shop'))); e.querySelectorAll('.rc-sm').forEach(x => { if (x.classList.contains('rc-contact')) x.querySelectorAll('span').forEach(s => t.push('contact|' + txt(s))); else t.push('addr|' + txt(x)); }); }
        else if (c.contains('rc-ln')) t.push('line');
        else if (c.contains('rc-ti')) t.push('title|' + txt(e));
        else if (c.contains('rc-cx')) t.push('cancelled|' + txt(e));
        else if (c.contains('rc-r')) t.push('row|' + txt(e.querySelector('span')) + '|' + txt(e.querySelector('b')) + (c.contains('rc-bd') ? '|bold' : ''));
        else if (c.contains('rc-it')) { t.push('item|' + txt(e.querySelector('.rc-nm i')) + '|' + txt(e.querySelector('.rc-nm span'))); if (e.querySelector('.rc-ex')) t.push('exp|' + txt(e.querySelector('.rc-ex'))); t.push('qp|' + txt(e.querySelector('.rc-qp span')) + '|' + txt(e.querySelector('.rc-qp b'))); }
        else if (c.contains('rc-tot')) t.push('total|' + txt(e.querySelector('span')) + '|' + txt(e.querySelector('b')));
        else if (c.contains('rc-w')) t.push('words|' + txt(e));
        else if (c.contains('rc-nt')) t.push('notes|' + txt(e));
        else if (c.contains('rc-ft')) t.push((c.contains('rc-th') ? 'thanks|' : 'ret|') + txt(e));
        else if (c.contains('rc-bc')) t.push('barcode|' + txt(e.querySelector('bdi')));
        else if (!c.contains('rc-end')) throw new Error('unknown block ' + e.className);
      };
      [...host.firstElementChild.children].forEach(walk);
      // A4: the sheet as it is captured
      writeInvoiceFields(); renderInvoiceRows(); renderInvMeta();
      const sheet = document.getElementById('billSheet');
      const bv = document.getElementById('billView'), pane = document.getElementById('billPane-new');
      bv.style.cssText += ';display:block !important;position:fixed !important;left:0 !important;top:0 !important;width:820px !important;height:auto !important;overflow:visible !important;';
      pane.style.cssText += ';display:block !important;';
      document.body.classList.add('capturing-bill');
      const shown = e => e && getComputedStyle(e).display !== 'none';
      const q = s => sheet.querySelector(s), a = [];
      a.push('logo', 'shop|' + txt(q('.bill-ph-name')));
      if (txt(q('#billPhLine1'))) a.push('addr|' + txt(q('#billPhLine1')));
      if (txt(q('#billPhLine2'))) a.push('contact|' + txt(q('#billPhLine2')));
      a.push('title|' + txt(q('.bill-title')), 'no|' + txt(q('.bill-no')) + ' ' + q('#billNo').value);
      const field = (label, value) => a.push('field|' + label + '|' + value.trim().replace(/\s+/g, ' '));
      field(txt(q('.bill-to span')), q('#billTo').value);
      field(txt(q('.bill-date span')), txt(q('#billDateTxt')));
      field(txt(q('#billCustomer').parentElement.querySelector('span')), q('#billCustomer').value);
      field(txt(q('#billDoctor').parentElement.querySelector('span')), q('#billDoctor').value);
      a.push('head|' + [...sheet.querySelectorAll('.bill-table thead th')].filter(shown).map(txt).join('|'));
      sheet.querySelectorAll('#billRows tr').forEach(tr => {
        const exp = tr.querySelector('.bill-exp');
        a.push('row|' + txt(tr.querySelector('.c-n')) + '|' + tr.querySelector('.c-name textarea').value + '|' + (shown(exp) ? txt(exp).replace('📅 ', '') : '') + '|' + txt(tr.querySelector('.c-qty .bill-pv')) + '|' + txt(tr.querySelector('.c-price .bill-pv')) + '|' + txt(tr.querySelector('.c-sum')));
      });
      sheet.querySelectorAll('.bill-trow').forEach(x => { if (!shown(x)) return; const pv = x.querySelector('.bill-pv'), b = x.querySelector('b'); a.push('trow|' + txt(x.querySelector('span')) + '|' + txt(pv || b)); });
      if (txt(q('#billWords'))) a.push('words|' + txt(q('#billWords')));
      field(txt(q('.bill-notes span')), q('#billNotes').value);
      sheet.querySelectorAll('.bill-sign-label').forEach(x => a.push('sign|' + txt(x)));
      if (txt(q('#billRetTxt'))) a.push('ret|' + txt(q('#billRetTxt')));
      if (txt(q('#billFootTxt'))) a.push('foot|' + txt(q('#billFootTxt')));
      if (sheet.classList.contains('cancelled')) a.push('cancelled|ملغاة');
      document.body.classList.remove('capturing-bill');
      return { thermal: t, a4: a };
    }, [invoice, m]);
    out.cases[name] = { invoice, meta: m, ...r };
    if (SHOTS) {
      for (const w of [576, 384]) save('web-' + name + '-' + w, await page.evaluate(x => rcCapture(x), w).catch(e => { console.log(name, e.message); return 'data:,'; }));
      save('web-' + name + '-a4', await page.evaluate(() => pvCaptureBillRaw()));
    }
  }

  const s = await page.evaluate(([set, m]) => {
    localStorage.setItem(BILL_LS.meta, JSON.stringify(m));
    billAll = JSON.parse(JSON.stringify(set)).reverse();
    cuCur = cuKeyOf(billAll[0]);
    let got; const old = openReport; openReport = o => { got = o; }; cuPrint(); openReport = old;
    const h = document.createElement('div'); h.innerHTML = got.html;
    const txt = e => e ? e.textContent.replace(/\s+/g, ' ').trim() : '';
    const t = ['logo', 'shop|' + txt(h.querySelector('.bill-ph-name'))];
    h.querySelectorAll('.bill-ph-line').forEach(x => { if (txt(x)) t.push('line|' + txt(x)); });
    t.push('title|' + txt(h.querySelector('.bill-title')), 'date|' + txt(h.querySelector('.bill-title-box .pu-mtitle')), 'name|' + txt(h.querySelector('div.pu-mtitle[style]')));
    h.querySelectorAll('tr').forEach(tr => t.push('tr|' + [...tr.children].map(txt).join('|')));
    t.push('due|' + txt(h.lastElementChild));
    return { lines: t, fileName: got.fileName, html: got.html };
  }, [stmt, meta]);
  out.statement = { invoices: stmt, lines: s.lines, fileName: s.fileName };
  if (SHOTS) {
    await page.evaluate(html => { document.querySelectorAll('body > *').forEach(e => { e.style.display = 'none'; }); openReport({ title: 'كشف', html }); }, s.html);
    await page.locator('#reportViewer .rv-sheet').screenshot({ path: path.join(SHOTS, 'web-statement.png') });
  }
  // ESC/POS: the web's own pngToEscPos, cut out of native.js, on a synthetic
  // picture with greys around the threshold.
  const src = fs.readFileSync(path.join(ROOT, 'native.js'), 'utf8').match(/async function pngToEscPos\([\s\S]*?return btoa\(bin\);\s*\n    \}/);
  if (!src) throw new Error('pngToEscPos not found in native.js');
  out.escpos = [];
  for (const [w, h] of [[384, 130], [576, 300]]) {
    const r = await page.evaluate(async ([code, w, h]) => {
      const cv = document.createElement('canvas'); cv.width = w; cv.height = h; const cx = cv.getContext('2d');
      const img = cx.createImageData(w, h);
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const i = (y * w + x) * 4, v = (x * 7 + y * 13 + ((x * y) % 11)) % 256; img.data[i] = img.data[i + 1] = img.data[i + 2] = v; img.data[i + 3] = 255; }
      cx.putImageData(img, 0, 0);
      return await (0, eval)('(' + code + ')')(cv.toDataURL('image/png'), w);
    }, [src[0], w, h]);
    out.escpos.push({ width: w, height: h, bytes: r });
  }
  fs.writeFileSync(path.join(OUT, 'receipt.json'), JSON.stringify(out, null, 1) + '\n');
  console.log('receipt golden:', Object.keys(out.cases).length, 'cases');
  await browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

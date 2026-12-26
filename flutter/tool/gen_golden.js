// Golden cases for the Dart ports: the REAL web functions run in headless Chrome.
// Only seed.js and synthetic data. No network outside this machine, no Firebase.
// Usage: node flutter/tool/gen_golden.js   (needs the `playwright` package)
const fs = require('fs'), path = require('path'), http = require('http');
const { chromium } = require('playwright');
const ROOT = path.resolve(__dirname, '../..'), OUT = path.resolve(__dirname, '../test/golden');
const NOW = '2026-12-26T09:00:00Z';

let seed = 7;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const pick = a => a[Math.floor(rnd() * a.length)];
const maybe = (p, o, k, v) => { if (rnd() < p) o[k] = v; };

function stockProducts(n) {
  const dates = ['2026-10', '2026-12', '2027-01', '2027-03', '2027-05', '2027-06', '2027-07', '2028-02', '2029-11', '2027-13', '', 'x'];
  const out = [];
  for (let i = 0; i < n; i++) {
    const p = { id: 500000 + i, name: 'Item ' + i, price: pick([0, 250, 1000, 6500, 12750, '3000', 99999, null]) };
    maybe(.85, p, 'qty', pick([0, 1, 2, 3, 7, 40, -2, '5', '2abc', null, 2.7]));
    maybe(.5, p, 'loose', pick([0, 1, 3, 9, 25, -1, '4', null]));
    maybe(.45, p, 'subCount', pick([0, 1, 2, 8, 10, 30, '10']));
    maybe(.4, p, 'subType', pick(['Strip', '8', '2.5', 'حبة', '']));
    maybe(.3, p, 'minQty', pick([0, 1, 5, '3', '', null]));
    maybe(.08, p, 'arch', true);
    maybe(.3, p, 'inStock', rnd() < .5);
    maybe(.3, p, 'subPrice', pick([0, 250, 500, 1750, '750']));
    maybe(.2, p, 'subManual', pick([true, false, 6500, 1000, 0, null]));
    const kind = rnd();
    if (kind < .35) p.expiryDates = Array.from({ length: Math.floor(rnd() * 4) }, () => pick(dates));
    else if (kind < .5) p.expiryDate = pick(dates);
    if (rnd() < .45) {
      const bt = {};
      for (let k = 0, m = 1 + Math.floor(rnd() * 4); k < m; k++) {
        const d = pick(['none', '2026_11', '2027_02', '2027_06', '2028_01', '2029_03']);
        const pr = rnd() < .2 ? pick([7000, 13750]) : 0;
        const e = { q: pick([0, 1, 2, 5, '3']), l: pick([0, 0, 2, 7]) };
        if (rnd() < .12) { e.q = 0; e.l = 0; e.d = 1; }
        if (!pr && rnd() < .08) e.pr = 5500;
        bt[pr ? d + '~' + pr : d] = e;
      }
      p.bt = bt;
    }
    out.push(p);
  }
  return out;
}

const INGREDIENTS = ['', null, '   ', 'Paracetamol', 'paracetamol 500mg', 'PARACETAMOL  500 MG', 'Paracetamol + Caffeine', 'caffeine/paracetamol', 'Caffeine، Paracetamol', 'caffeine & Paracetamol', 'Paracetamol and Caffeine 65 mg', 'Mandelic acid', 'Amoxicillin + Clavulanic acid', 'clavulanic  acid, amoxicillin 875mg', 'Zinc 2%', 'zinc 2,5 %', 'Vitamin D3 1000 IU', 'vitamin d3', 'B12 500mcg', 'Gentamicin', '+', '500 mg'];

function altProducts(n) {
  return Array.from({ length: n }, (_, i) => {
    const p = { id: 600000 + i, name: 'Alt ' + i };
    const v = pick(INGREDIENTS.slice(3, 15)); if (i % 11) p.activeIngredient = v;
    maybe(.85, p, 'price', pick([0, 1000, 1000, 2500, '3000', '', null, 750]));
    maybe(.7, p, 'qty', pick([0, 0, 1, 5, '2', null]));
    maybe(.2, p, 'loose', pick([0, 3]));
    maybe(.3, p, 'inStock', rnd() < .5);
    maybe(.1, p, 'arch', true);
    return p;
  });
}

const PRICING = [null, {}, { rate: 1310, round: 0 }, { rate: '1450', round: '500', boundary: 'lower' }, { rate: -1, round: null, boundary: 'x', bookNo: 5 },
  { brackets: [{ max: 10, pct: 50 }, { max: null, pct: 5 }] }, { brackets: [{ max: 10, pct: 50 }, { max: 5, pct: 20 }, { pct: 5 }] },
  { brackets: [{ max: 1, pct: null }, { pct: 1 }] }, { brackets: [{ pct: 3 }] }, { rate: 1500, round: 1000, bookNo: '9', bookDate: '2024-01-05' }];
const COSTS = [0, -5, '', null, 'abc', 1, 249, 1000, 4999, 5000, 7500, 7501, 7509, 12000, 22500, 37500, 75000, 75001, 200000, '12000', 3333.33];

const inputs = {
  ingredients: INGREDIENTS,
  pricing: PRICING, costs: COSTS,
  products: stockProducts(170),
  formCfgs: [null, { added: [{ id: 'cfx1', txt: 'Lozenge Stick', g: 'Oral Care' }, { id: 'cfo2', txt: 'My Device', g: 'Topical', oth: 1 }], ren: { capsr: 'Long Capsule (LC)' }, mov: { ovule: 'Topical' }, hid: ['razor'] }],
  meta: ['', null, '40 ml | Fluid Cream', 'Tablets | Film Coated 30', 'ml | Syrup 100', 'Syrup | 100ml', 'Cream | 30 g', 'g | abc 5', '30', 'x | y | z', 'CAPSULES | Soft 60', 'Drops|15 ml'],
  nums: [0, -0, 1, 999, 1000, 1234567, 6500.5, 1.005, 2.675, 0.004, 0.005, -1234.5, -0.001, 1e9, 123456789.987, '7500', '', null, 'abc', 3.14159, 100.1, 2 / 3],
  norm: ['', null, 'Panadol Extra', 'الأسبرين ٥٠٠ ملغ', 'إبرة أنسولين', 'مَرْهَم لِلْحُرُوق', 'كَبْسُـولَة', 'ﻻﻼﷲ', 'Ｐａｎａｄｏｌ ５００', 'Créme Éclat', 'µg ²³ ½ ™ ℡ ㎎ ㎖', 'ى ة ؤ ئ آ ٱ', 'ال الم المضاد الحيوي والالتهاب', 'A-B_c/d+e(f)', '   spaced    out  ', 'ＳＰＦ５０+', 'İstanbul Œuvre ß', '۱۲۳', 'undefined', 12345],
  queries: ['', 'uveblock', 'uvblock', 'UVEBLOCK spf', 'sun', 'sunblock cream', 'sunblok', 'واقي', 'واقى الشمس', 'للبشرة الدهنية', 'حب الشباب', 'isis', 'ardene sebuma', 'cream 50', 'shampoo', 'شامبو', 'قشرة', 'zzzz', 'xq', 'panadol', 'بانادول', 'صداع', 'paracetamol', 'amoxicillin', 'التهاب', 'augmentin', 'augmantin', '6291041500213', '629104150', 'gel', 'clean', 'moisturiser', 'moisturizer', 'und', 'null', 'vitamin c', 'فيتامين', 'فطريات', 'ketoconazole', 'ketoconazol', 'spf 50 oil free', 'مرطب', 'ترطيب', 'brufen', 'ibuprofen', 'سعال', 'zinc', 'acne', 'item 5', 'oral'],
  extra: [
    { id: 900001, name: 'Panadol Extra 500mg Tablets', brand: 'GSK', meta: '24 | Tablet', activeIngredient: 'Paracetamol + Caffeine', barcode: '6291041500213', barcodes: ['5000347000012', '6291041500213'] },
    { id: 900002, name: 'Augmentin 1g Tablet', brand: 'GSK', keywords: 'مضاد حيوي التهاب', details: null, category: 'مضادات', extraCategories: ['فموي', 5, ''] },
    { id: 900003, name: 'Brufen 400 mg', meta: 'Tablets | Film 30', barcodes: ['(01)06291041500213(17)270500'] },
    { id: 900004, name: 'Ketoconazole 2% Shampoo (Nizoral)', brand: 'J&J', details: 'علاج القشرة والفطريات', barcode: '012345678905' },
    { id: 900005, name: 'أسبرين ١٠٠ ملغ', brand: '', arch: true },
    { id: 900006, name: 'Vitamin C 1000', brand: 'X', meta: '20 | Effervescent Tablets', barcode: '96385074' },
  ],
  codes: ['', ' 6291041500213 ', '5000347000012', '5000347000013', '012345678905', '0012345678905', '96385074', '06291041500213', 'ABC-123', 'a b!c', '1234567', '12345678901234567890123456789012345678901234567890',
    '(01)06291041500213(17)270500(10)AB12(21)999', ']d20106291041500213172712001 0LOT'.replace(' ', ''), '010629104150021317270300' + '10LOT7\x1d21SER9', '01062910415002131799990010X', '0106291041500213', '01062910415002', '(10)x', ']C1010629104150021321abc', '1', '0000000000000'],
};

inputs.altProducts = altProducts(90);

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
  const ctx = await browser.newContext({ timezoneId: 'UTC', locale: 'en-US', serviceWorkers: 'block' });
  await ctx.route('**/*', r => r.request().url().startsWith(base) ? r.continue() : r.abort());
  const page = await ctx.newPage();
  await page.clock.setFixedTime(new Date(NOW));
  await page.goto(base + '/admin.html', { waitUntil: 'load' });
  await page.waitForTimeout(2500);
  await page.evaluate(async () => { await drugDbLoad(); if (!window.DRUGDB || !DRUGDB.lk) throw new Error('drugdb'); });

  const run = (fn) => page.evaluate(fn, inputs);
  const files = {};

  files.price = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    for (const cfg of I.pricing) {
      add('normPricingCfg', [cfg], normPricingCfg(cfg));
      pricingCfg = normPricingCfg(cfg);
      add('syndBookText', [cfg], syndBookText());
      for (const cost of I.costs) add('syndCalc', [cost, cfg], syndCalc(cost));
      for (const [cost, pct] of [[1000, 25], [1000, 0], [990, 1], [12345, '17.5'], [500, -1], [0, 10], [1000, ''], [1000, null], [3000, 'x']]) add('markupCalc', [cost, pct, cfg], markupCalc(cost, pct));
    }
    for (const price of [0, 1000, 6500, '12750', 999, 3001, null]) for (const cnt of [0, 1, 2, 3, 10, '8', 30]) add('subPriceCalc', [price, cnt], subPriceCalc(price, cnt));
    for (const p of I.products) {
      add('subManualState', [p], subManualState(p) === undefined ? null : subManualState(p));
      add('subPriceOf', [p], subPriceOf(p));
      add('btPartPrice', [p, 13750], btPartPrice(p, 13750));
      if (p.id % 5 === 0) add('btPartPrice', [p, 0], btPartPrice(p, 0));
    }
    return c;
  });

  files.stock = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    const copy = o => JSON.parse(JSON.stringify(o));
    lowStockThreshold = 2; alertMonths = [1, 3, 6];
    for (const p of I.products) {
      add('normalizeStockFields', [p], normalizeStockFields(copy(p)));
      add('stockInfo', [p], { in: isInStock(p), low: isLowStock(p), min: getMinQty(p), label: stockLabel(p), sc: subCountOf(p), retail: hasRetail(p), dates: getProductExpiryDates(p), short: qtyShort(p) });
      add('getBatches', [p], getBatches(p));
      add('btDateOnly', [p], btDateOnly(p));
      add('alertKinds', [p], alertKinds(p));
      if (p.bt) add('btFmt', [p], getBatches(p).map(b => btFmt(b, p)));
    }
    for (const d of ['', null, 'x', '2026', '2026-12', '2026-11', '2027-01', '2027-03', '2027-04', '2027-06', '2027-07', '2027-13', '2027-00', '2030-05', '2026-12-15', '12-2027']) {
      add('getExpiryStatus', [d], getExpiryStatus(d));
      add('expiryDaysOf', [d], expiryDaysOf(d));
    }
    for (const [e, pr] of [['2027-03', 0], ['', 13750], [null, undefined], ['2027-03', 13750.6], ['2027-03', -4], ['2027-03', '500']]) add('btKey', [e, pr === undefined ? null : pr], btKey(e, pr));
    for (const k of ['2027_03', 'none', '2027_03~13750', 'none~500', '2028_11~']) add('btKeyParts', [k], { date: btDate(k), pr: btPr(k, { pr: 250.4 }) });
    for (const size of [40, 170]) {
      products = I.products.slice(0, size);
      add('getExpiringProducts', [size], getExpiringProducts().map(x => [x.product.id, x.date, x.status.days]));
    }
    return c;
  });

  files.display = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    for (const m of I.meta) add('fixMetaOrder', [m], fixMetaOrder(m));
    for (const n of I.nums) add('fmtNum', [n], fmtNum(n));
    const extra = [];
    const names = ['Effervescent powder sachets', 'Capsule XR', 'vaginal ovule', 'Eye Drops 10ml', 'Nasal spray', 'Test strips glucose', 'Contact lens solution', 'Baby diapers', 'شفرة حلاقة', 'Syrup', 'Unknown thing', 'Ampoule 2ml', 'Ointment', 'Mouth wash', 'Lozenges', 'Hand sanitizer', 'Suppository', 'Inhaler', 'Sunscreen', 'Gel'];
    names.forEach((n, i) => extra.push({ id: i + 1, name: n, meta: ['', '10 | Tablet', '100 ml'][i % 3], brand: ['', 'Acme'][i % 2] }));
    for (const f of ['none', 'other', 'capsr', 'ovule', 'razor', 'cfx1', 'cfo2', 'nope', '']) extra.push({ id: 100 + extra.length, name: 'Thing', meta: '30', brand: 'B', form: f, formOther: f === 'other' ? 'My Device' : undefined, subCount: 10, subType: '8' });
    extra.push({ id: 400, name: ' Spaced ', form: 'other', formOther: '  ', subCount: 2 }, { id: 401, form: 'other', formOther: 'Nothing Known' });
    const all = defaultProducts.concat(extra.map(x => JSON.parse(JSON.stringify(x))));
    for (const cfg of I.formCfgs) {
      if (cfg) formCfgImport(cfg);
      for (const p of (cfg ? all.filter((x, i) => i % 3 === 0 || x.id < 500) : all)) {
        const b = getFormBadge(p);
        add('display', [p, cfg], { badge: b.txt, cls: b.cls, form: dispForm(p), pack: packLine(p), name: dispName(p, false), part: dispName(p, true), size: subSizeOf(p), type: subTypeOf(p) });
      }
    }
    return c;
  });

  files.search = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    for (const s of I.norm) add('normSearch', [s], normSearch(s));
    for (const [a, b] of [['abc', 'abc'], ['abc', 'abd'], ['panadol', 'pandol'], ['panadol', 'panadool'], ['kitten', 'sitting'], ['', 'ab'], ['abcdef', 'ab'], ['augmentin', 'augmantin'], ['shampoo', 'sampo']]) for (const m of [1, 2]) add('editDistanceWithin', [a, b, m], editDistanceWithin(a, b, m));
    for (const n of I.extra.map(p => p.name).concat(defaultProducts.slice(0, 40).map(p => p.name), ['A.B. Vitamin D3 1000 IU caps', 'Co-Amoxiclav 625mg F.C. tablets', 'بانادول ٥٠٠'])) add('dhBaseKey', [n], dhBaseKey(n));
    const set = defaultProducts.concat(I.extra);
    products = set; SEARCH_IDX = new WeakMap();
    const input = document.getElementById('searchInput'), old = input.value;
    for (const q of I.queries) {
      input.value = q;
      const qn = normSearch(input.value), qt = qn ? qn.split(' ') : [];
      add('search', [q], getFiltered().map(p => [p.id, searchScore(p, qn, qt)]));
    }
    input.value = old;
    for (const p of I.extra) add('indexAll', [p], searchIndexOf(p).all);
    return c;
  });
  files.search.unshift({ fn: 'products', in: [], out: await run(I => defaultProducts.concat(I.extra)) });

  files.barcode = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    products = I.extra;
    for (const code of I.codes) {
      add('cleanBarcode', [code], cleanBarcode(code));
      add('gtinOk', [cleanBarcode(code)], gtinOk(cleanBarcode(code)));
      add('parseGS1', [code], parseGS1(code));
      add('barcodeKeys', [code], [...barcodeKeys(code)]);
      const f = findByBarcode(code);
      add('findByBarcode', [code], f ? f.id : null);
    }
    for (const v of ['270500', '271300', '2701', '', null, 'ab']) add('gs1Exp', [v], gs1Exp(v));
    for (const p of I.extra) add('barcodesOf', [p], barcodesOf(p));
    return c;
  });
  files.barcode.unshift({ fn: 'products', in: [], out: inputs.extra });

  files.discount = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    const card = document.getElementById('scCard');
    const cfgs = [{}, { mode: 'exact' }, { mode: 'safe', margin: 10, step: 1 }, { margin: '0', step: 0 }];
    const prods = [[6500, 5000], [6500, 6500], [5000, 6000], [1000, 0], [0, 100], [12750, 9999], ['8000', '4000'], [10000, 9700]].map(([price, costPrice], i) => ({ id: 700 + i, name: 'D' + i, price, costPrice }));
    pricingCfg = normPricingCfg(null);
    for (const cfg of cfgs) {
      localStorage.setItem('diwanScan', JSON.stringify(cfg));
      for (const p of prods) {
        add('scLimit', [p, cfg], { exact: scExact(p), limit: scLimitFor(p) === undefined ? null : scLimitFor(p) });
        for (const owner of [true, false]) {
          const q = Object.assign({}, p); if (!owner) { delete q.costPrice; q.dlim = [null, 0, 10, '15', -5, undefined, 20.5, ''][p.id - 700]; if (q.dlim === undefined) delete q.dlim; }
          for (const [from, v] of [['d', '0'], ['d', '5'], ['d', '10'], ['d', '23.1'], ['d', '50'], ['d', '-3'], ['d', ''], ['p', '6000'], ['p', '4999'], ['p', '0'], ['p', '20000'], ['p', 'x']]) {
            userRole = owner ? 'owner' : 'staff'; products = [q]; scCur = q.id;
            card.innerHTML = '<input id="scD"><input id="scP"><div id="scOut"></div>';
            document.getElementById(from === 'd' ? 'scD' : 'scP').value = v;
            scCalc(from);
            const out = document.getElementById('scOut'), b = out.querySelector('b'), sp = out.querySelector(':scope > span'), det = out.querySelector(':scope > div');
            const price = Number(q.price) || 0;
            add('scCalc', [q, from, v, owner, cfg], price > 0 && b ? { cls: out.className.split(' ')[1], msg: b.textContent, line: sp.textContent, det: det ? det.textContent : '' } : null);
          }
        }
      }
    }
    userRole = 'owner'; localStorage.removeItem('diwanScan'); card.innerHTML = '';
    return c;
  });

  files.merge = await run(I => {
    const c = [];
    const pub = [], stock = {}, cost = {};
    I.products.slice(0, 60).forEach((p, i) => {
      const a = { id: p.id, name: p.name, price: p.price, department: 'قسم', meta: I.meta[i % I.meta.length], subCount: p.subCount, _su: 1 };
      const s = { id: p.id, _su: 2 }; for (const k of ['qty', 'loose', 'bt', 'minQty', 'expiryDates', 'expiryDate']) if (p[k] !== undefined) s[k] = p[k];
      pub.push(a); if (i % 7) stock[p.id] = s; if (i % 3 === 0) cost[p.id] = { id: p.id, costPrice: 100 * i, markupPct: 5, _su: 3 };
    });
    const input = JSON.parse(JSON.stringify([pub, stock, cost]));
    cloudPub = JSON.parse(JSON.stringify(pub)); stockMap = stock; costMap = cost;
    rebuildProducts();
    c.push({ fn: 'rebuildProducts', in: input, out: products });
    const keys = ['newest', 'oldest', 'modified', 'qtyLow', 'qtyHigh', 'priceHigh', 'priceLow', 'expiry'];
    const list = I.products.slice(0, 80).map((p, i) => Object.assign({ mt: [0, 5, 9][i % 3] }, p));
    for (const k of keys) c.push({ fn: 'sort', in: [k, list], out: list.slice().sort(SORTS[k].cmp).map(p => p.id) });
    return c;
  });

  files.alts = await run(I => {
    const c = [], add = (fn, a, out) => c.push({ fn, in: a, out });
    for (const s of I.ingredients) add('ingredientKey', [s], ingredientKey(s));
    const set = I.altProducts;
    add('products', [], set);
    products = set;
    for (const p of set) add('getAlternatives', [p.id], getAlternatives(p).map(x => x.id));
    return c;
  });

  fs.mkdirSync(OUT, { recursive: true });
  let total = 0;
  for (const [name, cases] of Object.entries(files)) {
    total += cases.length;
    fs.writeFileSync(path.join(OUT, name + '.json'), '[\n' + cases.map(x => JSON.stringify(x)).join(',\n') + '\n]\n');
    console.log(name, cases.length);
  }
  console.log('total', total);
  await browser.close(); server.close();
  if (total < 300) process.exit(1);
})().catch(e => { console.error(e); process.exit(1); });

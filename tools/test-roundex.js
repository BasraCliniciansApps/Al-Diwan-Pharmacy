// استثناء المواد من تسوية السعر
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 844 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(3500);
  const r = await pg.evaluate(async () => { const o = {}, w = ms => new Promise(r => setTimeout(r, ms));
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; Swal.fire = async () => ({ isConfirmed: true }); window.askSure = async () => true; saveProductsPub = async () => true;
    const syr = { id: 990001, name: 'ZZ Syringe', brand: 'B', qty: 10, price: 125, pricing: 'free' }, oth = { id: 990002, name: 'ZZ Other', brand: 'B', qty: 10, price: 3000, pricing: 'free' };
    products.push(syr, oth); showView('bill'); billTab('settings'); await w(600);
    o.box = document.querySelectorAll('.rn-box').length > 0;
    const q = document.querySelector('.rn-q'); q.value = 'ZZ Syringe'; q.dispatchEvent(new Event('input', { bubbles: true })); await w(200);
    o.found = !!document.querySelector('.rn-r');
    await rnAdd(990001); o.flag = syr.noRound === true; o.listed = document.querySelector('.rn-list').textContent.includes('ZZ Syringe');
    // التسوية: السرنجة لا تدخل المواد المؤهلة، والأخرى تدخل
    bill = emptyInvoice(); bill.items = [{ pid: 990001, name: 'ZZ Syringe', qty: 1, price: 125 }, { pid: 990002, name: 'ZZ Other', qty: 1, price: 3000 }];
    o.elig = qiEligible().join(',');
    await rnRemove(990001); o.removed = !syr.noRound; o.elig2 = qiEligible().join(',');
    return o; });
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) { console.log(JSON.stringify(r)); process.exitCode = 1; } };
  ok('settings box rendered', r.box); ok('search finds product', r.found); ok('flag set + listed', r.flag && r.listed);
  ok('excluded item not eligible for rounding', r.elig === '1'); ok('removal clears flag', r.removed); ok('both eligible after removal', r.elig2 === '0,1'); ok('no page errors', errs.length === 0);
  if (errs.length) console.log(errs); await b.close(); })();

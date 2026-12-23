// واجهة الحاسبة: نموذج mg/kg السريع مع جرعة التحميل والمدة والحد الأقصى، ثم النتيجة، وحفظ التعديل بلا فقدان
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 844 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const o = {}; userRole = 'owner'; const $ = id => document.getElementById(id), set = (i, v) => { $(i).value = v; };
    products.push({ id: 987655, name: 'Zithromax 200mg/5ml Suspension', price: 1000, qty: 5 }); const pid = 987655;
    showView('dose'); await dcInit(); dcTab('rules'); dcChoose('r', pid); set('dcSa', '200'); set('dcSp', '5'); await dcSaveStrength();
    dcQkNew(); set('dcQk-dmin', '5'); set('dcQk-basis', 'dose'); dcQkHdr(); dcQkFr(2); dcQkFr(3); dcQkFr(1);
    set('dcQk-capday', '500'); set('dcQk-days', '5'); $('dcQk-lon').checked = true; dcQkLoad(); o.loadFields = !!$('dcQk-lmin');
    set('dcQk-lmin', '10'); set('dcQk-lcap', '500'); dcQkSave(); o.err = ($('dcQkErr') || {}).innerText || '';
    const it = JSON.parse(lsGet('diwanDoseRules')).items[pid]; const rule = it.rules[0]; o.saved = !!(rule && rule.load && rule.days === 5 && rule.maxDay && rule.maxDay.amt === 500); o.freq = JSON.stringify(rule.freq); o.lfreq = JSON.stringify(rule.load && rule.load.freq);
    o.ruleTxt = document.querySelector('#doseBody').innerText.includes('Loading (day 1)');
    dcTab('calc'); dcChoose('c', pid); $('dcW').value = '15'; dcCalc(); o.res = $('dcRes').innerText; o.hasDay1 = o.res.includes('Day 1') && o.res.includes('Day 2 to day 5');
    o.total = /Total for 5 days/.test(o.res); o.max = /Max per day/.test(o.res);
    return o; });
  console.log(JSON.stringify(r, null, 1));
  const ok = (n, c) => { console.log((c ? 'PASS ' : 'FAIL ') + n); if (!c) process.exitCode = 1; };
  ok('quick form shows loading fields when toggled', r.loadFields); ok('rule saved with load, days and max per day', r.saved && !r.err); ok('rule card shows the loading line', r.ruleTxt);
  ok('result shows day 1 and day 2 to day 5 blocks', r.hasDay1); ok('result shows the course total and max per day in mL', r.total && r.max);
  await p.screenshot({ path: '/tmp/dose-load-calc.png', fullPage: true });
  // تعديل القاعدة لا يفقد التحميل والمدة
  const r2 = await p.evaluate(async () => { const $ = id => document.getElementById(id); dcTab('rules'); dcChoose('r', 987655); dcEdit(0); $('dcF-label').value = 'Edited'; await dcSaveRule(); const rule = JSON.parse(lsGet('diwanDoseRules')).items[987655].rules[0]; return { keep: !!(rule.load && rule.days === 5), label: rule.label }; });
  ok('editing the rule keeps loading dose and duration', r2.keep && r2.label === 'Edited');
  await p.evaluate(() => { dcTab('rules'); dcQkNew(); document.getElementById('dcQk-lon').checked = true; dcQkLoad(); }); await p.screenshot({ path: '/tmp/dose-load-form.png', fullPage: true });
  ok('no page errors', !errs.length); if (errs.length) console.log(errs); await b.close(); })();

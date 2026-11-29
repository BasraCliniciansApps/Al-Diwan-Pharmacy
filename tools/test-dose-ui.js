const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 800 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner';
    products.push({ id: 987654, name: 'Panadol 120mg/5ml Suspension', price: 1000, qty: 5 }); const pid = 987654;
    showView('dose'); await dcInit(); out.view = currentView; out.tabs = document.querySelectorAll('#doseBody .dc-tabs button').length;
    dcTab('rules'); dcChoose('r', pid);
    document.getElementById('dcSa').value = '120'; document.getElementById('dcSp').value = '5'; dcSaveStrength();
    dcNew(); const set = (i, v) => { document.getElementById(i).value = v; };
    set('dcF-label', 'Fever'); set('dcF-ageMin', '0'); set('dcF-ageMax', '12'); set('dcF-dmin', '15'); set('dcF-fmin', '3'); set('dcF-rsrc', 'UpToDate'); set('dcF-rdate', '2026-11-01'); set('dcF-tw', '10'); set('dcF-ta', '24'); set('dcF-te', '150');
    await dcSaveRule(); const it = JSON.parse(lsGet('diwanDoseRules')).items[pid]; out.rules = it.rules.length; out.err = (document.getElementById('dcFErr') || {}).innerText || '';
    dcTab('calc'); dcChoose('c', pid); out.msg1 = document.getElementById('dcRes') ? 'res' : 'nores';
    out.needOwner = document.querySelector('#doseBody').innerText.includes('الوزن');
    document.getElementById('dcAge').value = '3'; document.getElementById('dcW').value = '10'; dcCalc();
    out.res = document.getElementById('dcRes').innerText.slice(0, 200); return out; });
  console.log(JSON.stringify(r, null, 1)); console.log(errs.length ? errs : 'no page errors'); await p.screenshot({ path: process.env.TMPDIR ? process.env.TMPDIR + '/dose.png' : '/tmp/dose.png' }); await b.close(); })();

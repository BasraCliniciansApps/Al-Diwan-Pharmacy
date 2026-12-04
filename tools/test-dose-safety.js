// الجزء 8: تغيير التركيز يُرجع القواعد المعتمدة بوحدة المنتج لمسودة، وفصل الربط لا ينقل اعتماداً على تركيز مختلف، وتغيير المسار يلغي الاعتماد
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext({ viewport: { width: 390, height: 800 } })).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const out = {}; userRole = 'owner'; const orig = Swal.fire; Swal.fire = async () => ({ isConfirmed: true });
    products.push({ id: 96001, name: 'Src 125mg/5ml Suspension', qty: 1 }, { id: 96002, name: 'Dst 250mg/5ml Suspension', qty: 1 });
    showView('dose'); await dcInit(); dcTab('rules');
    const get = pid => JSON.parse(lsGet('diwanDoseRules')).items[pid];
    // مصدر: تركيز 125/5 وقاعدة معتمدة بالمل
    dcChoose('r', 96001); document.getElementById('dcSa').value = '125'; document.getElementById('dcSp').value = '5'; await dcSaveStrength();
    const it = get(96001); const rule = { id: 'rX', label: 'T', route: 'PO', status: 'verified', verifiedAt: 'x', pop: {}, dose: { kind: 'fixed', min: 5, max: '', unit: 'mL', basis: 'dose' }, freq: { type: 'perday', min: 2, max: 2 }, ref: { src: 'S', date: '2026-01-01', page: '' } };
    const raw = JSON.parse(lsGet('diwanDoseRules')); raw.items[96001].rules = [rule]; lsSet('diwanDoseRules', JSON.stringify(raw)); await dcReload(); dcTab('rules'); dcChoose('r', 96001);
    // 1) تغيير التركيز → مسودة
    document.getElementById('dcSa').value = '250'; document.getElementById('dcSp').value = '5'; await dcSaveStrength();
    out.demoted = get(96001).rules[0].status === 'draft';
    // 2) فصل الربط: مصدر معتمد بتركيز 125، الهدف 250 → مسودة
    const raw2 = JSON.parse(lsGet('diwanDoseRules')); raw2.items[96001].strength = { a: 125, au: 'mg', per: 5, pu: 'mL' }; raw2.items[96001].rules[0].status = 'verified';
    raw2.items[96002] = { pid: 96002, strength: { a: 250, au: 'mg', per: 5, pu: 'mL' }, linkedTo: 96001, rules: [] }; lsSet('diwanDoseRules', JSON.stringify(raw2)); await dcReload(); dcTab('rules'); dcChoose('r', 96002); dcDetach();
    out.detach = get(96002).rules.length === 1 && get(96002).rules[0].status === 'draft' && !get(96002).linkedTo;
    // 3) تغيير المسار يلغي الاعتماد
    const raw3 = JSON.parse(lsGet('diwanDoseRules')); raw3.items[96001].rules[0].status = 'verified'; lsSet('diwanDoseRules', JSON.stringify(raw3)); await dcReload(); dcTab('rules'); dcChoose('r', 96001); dcEdit(0);
    document.getElementById('dcF-route').value = 'IV'; await dcSaveRule(); out.route = get(96001).rules[0].status === 'draft' && get(96001).rules[0].route === 'IV';
    Swal.fire = orig; return out; });
  console.log(JSON.stringify(r)); const ok = r.demoted && r.detach && r.route && !errs.length; console.log(ok ? 'PASS dose safety' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

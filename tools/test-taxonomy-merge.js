// الجزء 6: ضم مادة مرافقة لا يضيّع الربط، وإزالة التصنيف الأساسي لا تترك المادة بلا تصنيف، والتوحيد لا يغيّر مادة سطر مضاف لمادة أخرى
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    window.cloudReady = () => false; window.writesAllowed = () => true; window.renderAll = () => { }; window.renderCatalog = () => { };
    window.saveProductsDelta = async () => true; window.moveToTrash = async () => { }; window.logAction = () => { };
    window.puSaveRecord = async () => { }; window.saveInvoiceRecord = async () => { };
    products.push({ id: 94001, name: 'SRC', qty: 2, loose: 0, subGid: 'g1', link: { pid: 94009, qty: 1 } }, { id: 94002, name: 'DST', qty: 3, loose: 0 }, { id: 94003, name: 'HOST', qty: 1, loose: 0, link: { pid: 94001, qty: 2 } }, { id: 94009, name: 'COMP', qty: 5, loose: 0 });
    const s = products.find(x => x.id === 94001), d = products.find(x => x.id === 94002);
    await catMerge(s, d, true);
    const host = products.find(x => x.id === 94003), dd = products.find(x => x.id === 94002);
    const out = { hostLink: host.link && host.link.pid, hostQty: host.link && host.link.qty, dLink: dd.link && dd.link.pid, dGid: dd.subGid, dQty: dd.qty, alias: lgAliasMap().get(94001) };
    // tmApply
    const q = { category: 'A', extraCategories: ['B', 'C'], department: 'D', extraDepartments: [] };
    tmApply('cat', q, 'A', ''); out.promoted = q.category + '|' + q.extraCategories.join(',');
    lgAll = lgAll.filter(e => e.kind !== 'alias');
    return out; });
  console.log(JSON.stringify(r));
  const ok = r.hostLink === 94002 && r.hostQty === 2 && r.dLink === 94009 && r.dGid === 'g1' && r.dQty === 5 && r.alias === 94002 && r.promoted === 'B|C' && !errs.length;
  console.log(ok ? 'PASS taxonomy/merge links' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

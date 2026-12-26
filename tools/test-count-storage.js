// الجرد: فحص تخزين القوائم يعمل ويعرض الحالة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => { cnLists = [{ id: 'Z', name: 'z', rows: [], groups: [], trash: [] }]; cnStoreLocal(); cnStorageCheck(); await new Promise(r => setTimeout(r, 600)); const t = document.querySelector('.swal2-popup') ? document.querySelector('.swal2-popup').innerText : ''; return t; });
  console.log(r.replace(/\n/g, ' | ').slice(0, 300));
  const ok = r.includes('1 قائمة') && r.includes('سليم') && !errs.length;
  console.log(ok ? 'PASS storage check' : 'FAIL ' + errs.join('|')); await b.close(); process.exit(ok ? 0 : 1); })();

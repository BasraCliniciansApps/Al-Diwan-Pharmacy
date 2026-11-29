const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(2500);
  const r = await p.evaluate(async () => {
    const mk = n => { const all = Array.from({ length: n }, (_, i) => ({ id: 'p' + String(i).padStart(5, '0'), data: () => ({ id: 'p' + i }) })); let calls = 0;
      const col = () => { let lim = 1e9, after = null; const q = { limit(n) { lim = n; return q; }, startAfter(d) { after = d; return q; }, async get() { calls++; let s = after ? all.filter(x => x.id > after.id) : all; s = s.slice(0, lim); return { size: s.length, docs: s, forEach: f => s.forEach(f) }; } }; return q; };
      return { db: { collection: col }, calls: () => calls }; };
    const out = {};
    for (const n of [0, 499, 500, 657, 1000, 1001, 2300]) { const f = mk(n); db = f.db; const s = await fsGetAllPaged('x'); const ids = new Set(); s.forEach(d => ids.add(d.id)); out[n] = [s.size, ids.size, f.calls()]; }
    return out; });
  console.log(JSON.stringify(r)); const ok = Object.entries(r).every(([n, v]) => v[0] == n && v[1] == n); console.log(ok ? 'PASS paged read returns every doc exactly once' : 'FAIL', errs.length ? errs : ''); await b.close(); })();

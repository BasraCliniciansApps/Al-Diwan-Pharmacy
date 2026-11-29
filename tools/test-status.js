const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3000);
  const r = await p.evaluate(async () => { const d = document.getElementById('aboutStatus'); d.open = true; await shStatusFill(); const t = document.getElementById('aboutStatusBody'); return { bars: t.querySelectorAll('.ss-bar').length, rows: t.querySelectorAll('.qk-row').length, txt: t.innerText.slice(0, 700) }; });
  console.log(JSON.stringify(r, null, 1)); console.log(errs.length ? errs : 'no page errors'); await b.close(); })();

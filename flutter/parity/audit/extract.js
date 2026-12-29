// Records the audit's states of the web app: a picture, every visible element
// with its box and styles, and every control of the surface on top (also those
// below the fold). A state that cannot be reached is reported, never fatal.
//   node flutter/parity/audit/extract.js [outDir]
const fs = require('fs'), path = require('path');
const { chromium } = require('playwright');
const D = require('./data.js'), W = require('./web.js'), states = require('./states.js');
const OUT = path.resolve(process.argv[2] || path.join(W.ROOT, 'flutter/build/audit/web'));
const ONLY = process.env.ONLY ? process.env.ONLY.split(',') : null;

function inspect() {
  // the surface on top: what is under a point near the bottom middle and top
  const vis = e => { const s = getComputedStyle(e); const r = e.getBoundingClientRect(); return s.display !== 'none' && s.visibility !== 'hidden' && +s.opacity > 0.01 && r.width > 0 && r.height > 0; };
  const top = [...document.body.children].filter(e => vis(e) && getComputedStyle(e).position === 'fixed' && e.getBoundingClientRect().height > innerHeight * 0.5 && e.getBoundingClientRect().top < innerHeight)
    .sort((a, b) => (+getComputedStyle(a).zIndex || 0) - (+getComputedStyle(b).zIndex || 0)).pop();
  const scope = document.querySelector('.swal2-container') || top || document.body;
  const controls = [];
  for (const e of scope.querySelectorAll('button, input, select, textarea, a[href], summary, [onclick], label.setup-sw, [role=button], h1, h2, h3, h4')) {
    if (!vis(e) || e.closest('[hidden]')) continue;
    if (e.parentElement && e.parentElement.closest('button, a[href], summary')) continue;
    let p = e, shown = true; while (p && p !== document.body) { if (!vis(p)) { shown = false; break; } p = p.parentElement; }
    if (!shown) continue;
    const label = (e.getAttribute('aria-label') || e.innerText || e.placeholder || e.value || e.title || (e.closest('label') || {}).innerText || e.id || '').replace(/\s+/g, ' ').trim().slice(0, 90);
    controls.push(`${e.tagName.toLowerCase()}${e.type && e.tagName === 'INPUT' ? ':' + e.type : ''} ${label}`);
  }
  const elements = [];
  for (const e of document.body.querySelectorAll('*')) {
    if (e.closest('svg') && e.tagName.toLowerCase() !== 'svg') continue;
    const cs = getComputedStyle(e), r = e.getBoundingClientRect();
    if (cs.display === 'none' || cs.visibility === 'hidden' || r.width <= 0 || r.height <= 0 || r.bottom <= 0 || r.top >= innerHeight) continue;
    const text = [...e.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent).join('  ').trim() || (e.tagName === 'INPUT' ? (e.value || e.placeholder || '') : '');
    // where the glyphs are, and whether anything lies over the element
    let ink = null;
    for (const n of e.childNodes) {
      if (n.nodeType !== 3 || !n.textContent.trim()) continue;
      // without the spaces around the words: the app's text runs have none
      const range = document.createRange(); range.setStart(n, n.textContent.search(/\S/)); range.setEnd(n, n.textContent.trimEnd().length);
      for (const q of range.getClientRects()) ink = ink ? [Math.min(ink[0], q.left), Math.min(ink[1], q.top), Math.max(ink[2], q.right), Math.max(ink[3], q.bottom)] : [q.left, q.top, q.right, q.bottom];
    }
    const cx = Math.min(Math.max(r.left + r.width / 2, 1), innerWidth - 1), cy = Math.min(Math.max(r.top + r.height / 2, 1), innerHeight - 1), at = document.elementFromPoint(cx, cy);
    // the inside of a folded <details> is laid out but not drawn
    const shown = !!at && (e === at || e.contains(at) || at.contains(e)) && (!e.checkVisibility || e.checkVisibility());
    elements.push({ ...(typeof e.className === 'string' && e.className ? { cls: e.className } : {}), ...(ink ? { ink: [ink[0], ink[1], ink[2] - ink[0], ink[3] - ink[1]].map(v => Math.round(v * 100) / 100) } : {}), shown, el: e.tagName.toLowerCase() + (e.id ? '#' + e.id : ''), box: [r.left, r.top, r.width, r.height].map(v => Math.round(v * 100) / 100), ...(text ? { text } : {}),
      style: { color: cs.color, background: cs.backgroundColor, font: cs.fontFamily, size: cs.fontSize, weight: cs.fontWeight, radius: cs.borderRadius, border: cs.borderTop } });
  }
  return { controls, elements };
}

(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const server = await W.serve(), base = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch({ args: ['--font-render-hinting=none'] });
  const problems = [];
  for (const size of D.sizes) {
    for (const st of states) {
      if (ONLY && !ONLY.includes(st.name)) continue;
      if (size.id === 'w400' && !new RegExp(D.gated).test(st.name)) continue;
      const name = `${size.id}_${st.name}`;
      let ctx;
      try {
        const o = await W.open(browser, base, size, st);
        ctx = o.ctx;
        const { page, errors } = o;
        for (const js of st.web) {
          // not awaited: a dialog's promise ends only when it is closed
          const failed = await page.evaluate(js => { try { const r = (0, eval)(js); if (r && r.catch) r.catch(() => {}); return null; } catch (e) { return String(e); } }, js);
          if (failed) problems.push(`${name}: ${js}: ${failed}`);
          await page.waitForTimeout(450);
        }
        if (st.scroll) await page.evaluate(() => { for (const e of document.querySelectorAll('*')) if (e.scrollHeight > e.clientHeight + 8 && /auto|scroll/.test(getComputedStyle(e).overflowY)) e.scrollTop = e.scrollHeight; window.scrollTo(0, 99999); });
        await page.waitForTimeout(350);
        await page.evaluate(() => { if (document.activeElement) document.activeElement.blur(); document.querySelectorAll('.swal2-toast').forEach(e => (e.closest('.swal2-container') || e).remove()); });
        const { controls, elements } = await page.evaluate(inspect);
        await page.screenshot({ path: path.join(OUT, name + '.png'), animations: 'disabled' });
        fs.writeFileSync(path.join(OUT, name + '.json'), JSON.stringify({ state: st.name, size, errors, controls, elements }) + '\n');
        if (errors.length) problems.push(`${name}: page errors: ${[...new Set(errors)].slice(0, 3).join(' | ')}`);
      } catch (e) {
        problems.push(`${name}: ${String(e).split('\n')[0]}`);
      }
      if (ctx) await ctx.close();
    }
  }
  await browser.close(); server.close();
  fs.writeFileSync(path.join(OUT, 'problems.txt'), problems.join('\n') + '\n');
  console.log(problems.join('\n') || 'all states reached');
})().catch(e => { console.error(e); process.exit(1); });

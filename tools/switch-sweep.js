// يفحص كل أنواع مفاتيح التبديل داخل حاويات مختلفة (عادية، نوافذ SweetAlert، نماذج): يجب أن يكون المفتاح 52×32 والتسمية بجانبه لا تحته.
const { chromium } = require('playwright');
const URL = process.env.AURL || 'http://localhost:8765/admin.html';
const CLS = ['setup-sw', 'pu-chk', 'cn-sw', 'spo-sw', 'qi-credit', 'lb-r', 'fm-rx', 'inv-sw'];
const WRAP = [['plain', h => `<div>${h}</div>`], ['dw-text', h => `<div class="dw-text"><div class="sw-form">${h}</div></div>`], ['swal', h => `<div class="swal2-popup"><div class="swal2-html-container"><div class="sw-form">${h}</div></div></div>`], ['pu-form', h => `<div class="pu-form">${h}</div>`], ['bill-field', h => `<div class="bill-field">${h}</div>`]];
(async () => {
  const b = await chromium.launch(); const ctx = await b.newContext({ viewport: { width: 360, height: 780 }, isMobile: true, hasTouch: true });
  const p = await ctx.newPage(); await p.goto(URL, { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(2500);
  const bad = await p.evaluate(([CLS, WRAP]) => {
    const out = []; const host = document.createElement('div'); host.style.cssText = 'position:fixed;inset:0;z-index:99999;background:#fff;overflow:auto;direction:rtl'; document.body.appendChild(host);
    const mk = { plain: h => `<div>${h}</div>`, 'dw-text': h => `<div class="dw-text"><div class="sw-form">${h}</div></div>`, swal: h => `<div class="swal2-popup"><div class="swal2-html-container"><div class="sw-form">${h}</div></div></div>`, 'pu-form': h => `<div class="pu-form">${h}</div>`, 'bill-field': h => `<div class="bill-field">${h}</div>` };
    for (const c of CLS) for (const w of WRAP) {
      host.innerHTML = mk[w](`<label class="${c}"><input type="checkbox" id="__t"><span>نص تجريبي للتسمية</span></label>`);
      const i = host.querySelector('#__t'), cs = getComputedStyle(i), r = i.getBoundingClientRect(), s = host.querySelector('span').getBoundingClientRect();
      if (cs.appearance !== 'none' && cs.webkitAppearance !== 'none') continue;
      const sw = Math.round(r.width) === 52 && Math.round(r.height) === 32, row = Math.abs((r.top + r.height / 2) - (s.top + s.height / 2)) < 6;
      if (!sw || !row) out.push(`${c} in ${w}: ${Math.round(r.width)}x${Math.round(r.height)} ${row ? '' : 'LABEL-BELOW'}`);
    }
    return out;
  }, [CLS, WRAP.map(x => x[0])]);
  console.log(bad.length ? bad.join('\n') : 'OK'); console.log('SWITCH_VIOLATIONS=' + bad.length); await b.close(); process.exit(bad.length ? 1 : 0);
})();

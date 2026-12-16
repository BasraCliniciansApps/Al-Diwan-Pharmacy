const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 1200, height: 800 } }); let fail = 0;
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4000);
  const r = await pg.evaluate(async () => {
    document.getElementById('loginModal').style.display = 'none'; userRole = 'owner';
    const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    window.pvCaptureBill = async () => png;
    let called = 0, html = '';
    const ap = document.body.appendChild.bind(document.body);
    document.body.appendChild = function (el) { const x = ap(el); if (el.tagName === 'IFRAME') { el.contentWindow.print = () => { called++; html = el.contentWindow.document.documentElement.outerHTML; }; } return x; };
    window.NAT = undefined; let rc = 0; window.rcStyle = () => 'intl'; window.rcCapture = async w => { rc = w; return png; };
    await p2PrintBy('thermal'); await new Promise(r => setTimeout(r, 500));
    return { called, hasImg: /<img id="r"/.test(html), rc, page: (html.match(/@page\{[^}]*\}/) || [''])[0], swal: !!document.querySelector('.swal2-popup.swal2-show') };
  });
  const ok = r.called === 1 && r.hasImg && r.rc === 576 && /79\.5mm auto/.test(r.page) && !r.swal; if (!ok) fail++; console.log((ok ? 'ok ' : 'FAIL ') + JSON.stringify(r));
  console.log('fail=' + fail); await b.close(); process.exit(fail ? 1 : 0); })();

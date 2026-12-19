// تحديث الشاشات المفتوحة فوراً بعد أي تغيير في المواد (ورقة المادة، النواقص، الجرد...) بدون خروج ودخول
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 390, height: 780 } }), errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4000);
  const r = await pg.evaluate(async () => { const wait = ms => new Promise(r => setTimeout(r, ms)); document.getElementById('loginModal').style.display = 'none'; userRole = 'owner'; writesAllowed = () => true;
    window.saveSingleProductToCloud = async () => true; const o = {};
    products.push({ id: 96001, name: 'LIVE-A', price: 3000, qty: 4, loose: 0, costPrice: 1000, expiryDate: '2029-01', expiryDates: ['2029-01'] });
    // 1) ورقة المادة: تغيير السعر وحفظه محلياً يظهر فوراً
    openSheet(96001); await wait(600); o.before = /3,000|3٬000|3000/.test(document.querySelector('.sheet-price') ? document.querySelector('.sheet-price').textContent : '');
    products.find(x => x.id === 96001).price = 4500; saveLocal(); await wait(900);
    o.sheetNow = /4,500|4٬500|4500/.test(document.querySelector('.sheet-price').textContent);
    // 2) قمع حفظ المواد (البيع/الجرد/الوارد...) مغلَّف ليُنبّه الشاشات
    o.funnelWrapped = ['saveProductsDelta', 'saveProductsPub', 'saveProductsBatch'].every(n => typeof window[n] === 'function' && window[n].__lvf === 1) && saveLocal.__lvf === 1;
    closeSheet();
    // 3) شاشة النواقص المفتوحة: تُعاد عند تغيّر مادة (بما فيه البدائل subGid)
    const ov = document.createElement('div'); ov.id = 'ndOv'; ov.style.cssText = 'position:fixed;inset:0;display:block'; ov.innerHTML = '<div id="ndBox"></div>'; document.body.appendChild(ov);
    window.ndScr = 'list'; let n = 0; window.ndRender = () => { n++; };
    window.__liveRefresh.reset(); window.__liveRefresh.poke(10); await wait(400); const n0 = n;
    products.find(x => x.id === 96001).subGid = 'G-LIVE'; saveLocal(); await wait(1000); o.ndRerender = n > n0;
    // 4) أثناء الكتابة في حقل داخل الشاشة: لا يُعاد الرسم، ثم يُعاد عند مغادرة الحقل
    const inp = document.createElement('input'); ov.appendChild(inp); inp.focus(); const n1 = n; products.find(x => x.id === 96001).subGid = 'G-LIVE2'; saveLocal(); await wait(900); o.heldWhileTyping = n === n1;
    inp.blur(); await wait(1200); o.afterBlur = n > n1; ov.remove();
    return o; });
  const bad = Object.entries(r).filter(([k, v]) => !v).map(([k]) => k);
  console.log((bad.length ? 'FAIL ' + bad.join(',') : 'ok ') + JSON.stringify(r)); if (errs.length) console.log(errs); console.log('fail=' + (bad.length ? 1 : 0)); await b.close(); process.exit(bad.length ? 1 : 0); })();

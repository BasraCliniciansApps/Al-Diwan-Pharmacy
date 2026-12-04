// الضغط السريع على +/− لا يضيع ولا يضاعف بيع جهاز آخر إذا أُعيد بناء المادة من السحابة خلال المهلة
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 300)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(4000);
  const r = await p.evaluate(async () => {
    userRole = 'owner'; window.writesAllowed = () => true; const calls = []; window.saveProductsDelta = async es => { es.forEach(e => calls.push({ dq: e.dq, qty: e.p.qty })); return true; };
    products.push({ id: 920001, name: 'Q', qty: 10, loose: 0, price: 1 });
    quickQty(920001, -1);                                              // 9 محلياً
    const i = products.findIndex(x => x.id === 920001); products[i] = { id: 920001, name: 'Q', qty: 8, loose: 0, price: 1 };   // الجهاز الآخر باع 2 فأُعيد البناء (8)
    quickQty(920001, -1);                                              // ضغطة ثانية بعد إعادة البناء
    await new Promise(r => setTimeout(r, 1500));
    return { calls, now: products.find(x => x.id === 920001).qty };
  });
  console.log(JSON.stringify(r), errs.length ? errs : 'no page errors');
  const ok = r.calls.length === 1 && r.calls[0].dq === -2 && r.now === 6; console.log(ok ? 'PASS quick qty keeps both clicks and the other device sale' : 'FAIL'); await b.close(); process.exit(ok ? 0 : 1);
})();

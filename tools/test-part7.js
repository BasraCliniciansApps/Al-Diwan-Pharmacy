// الجزء 7: حذف المصروف ناعم، خصم المادة المأخوذة بمفتاح ثابت (لا تكرار)، الطلبات القديمة لا تُحتسب «واصلة»
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    window.cloudReady = () => false; window.writesAllowed = () => true; window.renderAll = () => { }; window.logAction = () => { };
    const out = {};
    // 1) حذف ناعم
    exAll = [{ id: 'e1', date: '2026-12-01', cat: 'إيجار', amount: 5000, upd: '2026-12-01T00:00:00Z' }]; exStore();
    const orig = Swal.fire; Swal.fire = async () => ({ isConfirmed: true });
    await exDel('e1'); Swal.fire = orig;
    out.softDel = exLocal().some(e => e.id === 'e1' && e.del === true); out.hidden = !exAll.find(e => e.id === 'e1' && !e.del);
    exOpenFlag = false; out.calc = exCalc({ from: '2026-12-01', to: '2026-12-31' }).expTot === 0;
    // 2) مفتاح ثابت
    const keys = []; const p0 = { id: 95001, name: 'X', qty: 10, loose: 0 }; products.push(p0);
    window.saveProductsDelta = async (en, op) => { keys.push(op.key); return true; };
    await fuStock({ id: 'f1', pid: 95001, qty: 1, loose: 0, person: 'a' }, -1); await fuStock({ id: 'f1', pid: 95001, qty: 1, loose: 0, person: 'a' }, -1);
    out.keyStable = keys[0] === keys[1] && keys[0] === 'fu:f1:out:0';
    await fuStock({ id: 'f1', pid: 95001, qty: 1, loose: 0, cyc: 1 }, -1); out.keyCycle = keys[2] === 'fu:f1:out:1';
    // 3) طلبات قديمة
    const old = new Date(Date.now() - 40 * 864e5).toISOString(), now = new Date().toISOString();
    ndOrdersSave([{ id: 'o1', status: 'sent', date: old.slice(0, 10), at: old, items: [{ pid: 1, qty: 5 }] }, { id: 'o2', status: 'sent', date: now.slice(0, 10), at: now, items: [{ pid: 2, qty: 5 }] }]);
    out.open = ndOpenOrders().map(o => o.id).join(',');
    ndOrdersSave([]); products.pop();
    // 4) حذف معلّق: فشل حذف السحابة لا يُعيد السجل
    window.cloudReady = () => true; window.fsWrite = async () => { throw new Error('off'); }; db = { collection: () => ({ doc: () => ({ delete: () => 0 }) }) };
    fuAll = [{ id: 'q1', type: 'loan', status: 'open' }]; fuStore();
    const rr = await fuRemove('q1'); out.pend = rr === false && dqGet('diwanFuDelQ').includes('q1') && !fuAll.length;
    window.fsWrite = async () => 1; await dqFlush('diwanFuDelQ', 'pharmacy_followups'); out.flushed = !dqGet('diwanFuDelQ').length;
    // 5) عكس البونص بمفتاح ثابت لكل دورة
    const bk = []; window.saveProductsDelta = async (en, op) => { bk.push(op && op.key); return true; };
    products.push({ id: 95002, name: 'Y', qty: 10, loose: 0 });
    const be = { id: 'b9', kind: 'breq', applied: true, pid: 95002, qty: 2, gen: 3 };
    await lgBreqStockRevert(be); await lgBreqStockRevert(be); out.breqKey = bk[0] === 'breq:b9:rev:3' && bk[0] === bk[1]; products.pop();
    return out; });
  console.log(JSON.stringify(r));
  const ok = r.softDel && r.hidden && r.calc && r.keyStable && r.keyCycle && r.open === 'o2' && r.pend && r.flushed && r.breqKey && !errs.length;
  console.log(ok ? 'PASS part7' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

// فاتورة وصلت السحابة ثم حُذفت من جهاز آخر (المدير): تُزال نسختها المحلية (مع نسخة بالسلة) ولا يُعاد رفعها؛ غير المرفوعة وقيد الإصدار لا تُمسّ
const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), p = await (await b.newContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(String(e).slice(0, 200)));
  await p.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await p.waitForTimeout(3500);
  const r = await p.evaluate(async () => {
    const mk = (id, no) => ({ id, no, issued: true, issuedAt: '2026-12-13', issuedTs: '2026-12-13T14:56:00.000Z', date: '2026-12-13', items: [], total: 17500 });
    const A = mk('A', 'INV-0203'), B = mk('B', 'INV-0207'), C = mk('C', 'INV-0204'), D = mk('D', 'INV-0208'), E = mk('E', 'INV-0209'); E.syncIssue = { kind: 'deduct' };
    localStorage.setItem(BILL_LS.list, JSON.stringify([A, B, C, D, E]));
    localStorage.setItem(INV_SENT_K, JSON.stringify({ A: invSig(A), C: invSig(C), E: invSig(E) }));   // A وC وE وصلت سابقاً؛ B لم تُرفع؛ D لم تُرصد
    window.__inflightIds = new Set(['D']);
    const map = new Map([A, B, C, D, E].map(x => [x.id, x]));
    const n = invDropRemoteDeleted(new Set(['C']), map);   // السحابة فيها C فقط
    const list = JSON.parse(localStorage.getItem(BILL_LS.list)).map(x => x.id).sort().join('');
    const sent = Object.keys(JSON.parse(localStorage.getItem(INV_SENT_K))).sort().join('');
    // minDate: فاتورة أقدم من نافذة اللقطة لا تُعدّ محذوفة
    localStorage.setItem(BILL_LS.list, JSON.stringify([A])); localStorage.setItem(INV_SENT_K, JSON.stringify({ A: invSig(A) }));
    const n2 = invDropRemoteDeleted(new Set(), new Map(), '2026-12-14');
    const kept2 = JSON.parse(localStorage.getItem(BILL_LS.list)).length;
    return { n, list, sent, mapKeys: [...map.keys()].sort().join(''), n2, kept2 }; });
  console.log(JSON.stringify(r));
  const ok = r.n === 1 && r.list === 'BCDE' && r.sent === 'CE' && r.mapKeys === 'BCDE' && r.n2 === 0 && r.kept2 === 1 && !errs.length;
  console.log(ok ? 'PASS حذف المدير يُزال محلياً ولا تُمسّ غير المرفوعة/قيد الإصدار/الأقدم من النافذة' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

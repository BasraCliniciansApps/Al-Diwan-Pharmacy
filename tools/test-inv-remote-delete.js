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
    // نافذة limit(300): ما يساوي حدّ التاريخ لا يُعدّ محذوفاً؛ والأحدث منه يُعدّ
    const F = Object.assign(mk('F', 'INV-F'), { date: '2026-12-10' }), G = Object.assign(mk('G', 'INV-G'), { date: '2026-12-12' }), H = Object.assign(mk('H', 'INV-H'), { date: '' });
    localStorage.setItem(BILL_LS.list, JSON.stringify([F, G, H])); localStorage.setItem(INV_SENT_K, JSON.stringify({ F: invSig(F), G: invSig(G), H: invSig(H) }));
    const n3 = invDropRemoteDeleted(new Set(), new Map(), '2026-12-10', true);
    const list3 = JSON.parse(localStorage.getItem(BILL_LS.list)).map(x => x.id).sort().join('');
    // مستخدم آخر: لا تُمسّ فواتير غير مستخدمه
    const U1 = Object.assign(mk('U1', 'INV-U1'), { byUid: 'me' }), U2 = Object.assign(mk('U2', 'INV-U2'), { byUid: 'other' });
    localStorage.setItem(BILL_LS.list, JSON.stringify([U1, U2])); localStorage.setItem(INV_SENT_K, JSON.stringify({ U1: invSig(U1), U2: invSig(U2) }));
    const n4 = invDropRemoteDeleted(new Set(), new Map(), '', false, 'me');
    const list4 = JSON.parse(localStorage.getItem(BILL_LS.list)).map(x => x.id).join('');
    const trash = JSON.parse(localStorage.getItem(LS_TRASH) || '[]').some(x => x.id === 'invoice_A') && JSON.parse(localStorage.getItem(LS_TRASH) || '[]').some(x => x.id === 'invoice_U1');
    // تعذّر حفظ نسخة السلة: لا تُزال الفاتورة
    const orig = window.trashPut; window.trashPut = async () => {};
    const V = mk('V', 'INV-V'); localStorage.setItem(BILL_LS.list, JSON.stringify([V])); localStorage.setItem(INV_SENT_K, JSON.stringify({ V: invSig(V) }));
    const n5 = invDropRemoteDeleted(new Set(), new Map()); window.trashPut = orig;
    const kept5 = JSON.parse(localStorage.getItem(BILL_LS.list)).length;
    return { n3, list3, n4, list4, trash, n5, kept5, n, list, sent, mapKeys: [...map.keys()].sort().join(''), n2, kept2 }; });
  console.log(JSON.stringify(r));
  const ok = r.n === 1 && r.list === 'BCDE' && r.sent === 'CE' && r.mapKeys === 'BCDE' && r.n2 === 0 && r.kept2 === 1 && r.n3 === 1 && r.list3 === 'FH' && r.n4 === 1 && r.list4 === 'U2' && r.trash && r.n5 === 0 && r.kept5 === 1 && !errs.length;
  console.log(ok ? 'PASS حذف المدير يُزال محلياً ولا تُمسّ غير المرفوعة/قيد الإصدار/الأقدم من النافذة' : 'FAIL ' + JSON.stringify(errs)); await b.close(); process.exit(ok ? 0 : 1); })();

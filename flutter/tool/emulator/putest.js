const { DOCS, assert, serve, openWeb } = require('./web.js');
const H = { authorization: 'Bearer owner' };
const S = v => ({ stringValue: v }), I = n => ({ integerValue: String(n) });
const url = id => DOCS + '/pharmacy_purchases/' + id;
const val = v => v === undefined ? undefined : 'mapValue' in v ? Object.fromEntries(Object.entries(v.mapValue.fields || {}).map(([k, x]) => [k, val(x)])) : 'arrayValue' in v ? (v.arrayValue.values || []).map(val) : 'integerValue' in v || 'doubleValue' in v ? Number(Object.values(v)[0]) : Object.values(v)[0];
const get = async id => { const r = await fetch(url(id), { headers: H }); if (!r.ok) return null; const f = (await r.json()).fields; return Object.fromEntries(Object.entries(f).map(([k, x]) => [k, val(x)])); };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const until = async (ok, what) => { for (let i = 0; i < 80; i++) { if (await ok()) return true; await sleep(500); } console.log('timed out: ' + what); return false; };
const check = (name, c, extra) => { console.log((c ? 'PASS ' : 'FAIL ') + name + (c ? '' : ' ' + JSON.stringify(extra))); if (!c) process.exitCode = 1; };
const seed = async id => { const r = await fetch(url(id), { method: 'PATCH', headers: H, body: JSON.stringify({ fields: { id: S(id), supplier: S('مذخر تجريبي'), no: S('N-' + id), date: S('2026-12-20'), createdTs: S('2026-12-20T10:00:00.000Z'), items: { arrayValue: { values: [{ mapValue: { fields: { name: S('x'), qty: I(10), cost: I(1000) } } }] } }, paid: I(0), returnAmt: I(0), _su: { timestampValue: new Date().toISOString() } } }) }); assert(r.ok, 'seed ' + r.status); };
// what the phone app will write: an update of paid/payments only
const phonePay = async (id, pid, amount) => { const d = await (await fetch(url(id), { headers: H })).json(); const pays = (d.fields.payments?.arrayValue?.values || []).concat([{ mapValue: { fields: { at: S('2026-12-27'), amount: I(amount), pid: S(pid), src: S('m') } } }]); const paid = Number(Object.values(d.fields.paid)[0]) + amount;
  const r = await fetch(url(id) + '?updateMask.fieldPaths=paid&updateMask.fieldPaths=payments', { method: 'PATCH', headers: H, body: JSON.stringify({ fields: { paid: I(paid), payments: { arrayValue: { values: pays } } } }) }); assert(r.ok, 'phone pay ' + r.status); };
const load = (page) => page.evaluate(async () => { await puLoad(); });
const answer = (page, fn, id, value) => page.evaluate(async ([f, i, v]) => { const old = Swal.fire; Swal.fire = async () => ({ isConfirmed: true, value: v }); await window[f](i); Swal.fire = old; await new Promise(r => setTimeout(r, 2500)); }, [fn, id, value]);
const stmt = (page, id) => page.evaluate(async i => { const r = puAll.find(x => x.id === i); r.stmt = !r.stmt; await puSaveRecord(r); await new Promise(r => setTimeout(r, 2500)); }, id);
const sum = r => ({ paid: r.paid, n: (r.payments || []).length, pids: (r.payments || []).map(p => p.pid || '-') });

(async () => {
  const server = await serve();
  const ids = ['P1', 'P2', 'P3', 'P4', 'P5', 'P6'];
  for (const id of ids) await seed('pu' + id);
  for (const who of ['owner', 'buyer']) {
    const w = await openWeb(server, who); const p = w.page;
    await load(p);
    check(who + ': lists loaded', await p.evaluate(() => puAll.length >= 6));
    const [a, b, c, d] = who === 'owner' ? ['puP1', 'puP2', 'puP3', 'puP4'] : ['puP5', 'puP6', 'puP5', 'puP6'];
    // the web copy is now stale; the phone pays
    await phonePay(a, 'm-' + who + '1', 3000);
    await stmt(p, a); let r = await get(a);
    check(who + ': statement tick from a stale copy keeps the phone payment', r.paid === 3000 && r.payments.length === 1 && r.stmt === true, sum(r));
    await stmt(p, a); r = await get(a); check(who + ': saving again does not add it twice', r.paid === 3000 && r.payments.length === 1, sum(r));
    await phonePay(b, 'm-' + who + '2', 2000);
    await answer(p, 'puPay', b, '1000'); r = await get(b);
    const base = who === 'owner' ? 3000 : null;
    check(who + ': web payment from a stale copy adds to the phone payment', r.payments.some(x => x.pid === 'm-' + who + '2') && r.payments.some(x => !x.pid && x.amount === 1000) && r.paid === r.payments.reduce((s, x) => s + x.amount, 0), sum(r));
    check(who + ': the web copy learns the merged total', await p.evaluate(([i, v]) => puAll.find(x => x.id === i).paid === v, [b, r.paid]));
    await phonePay(c, 'm-' + who + '3', 500);
    await answer(p, 'puSetReturn', c, '2000'); r = await get(c);
    check(who + ': return amount from a stale copy keeps the phone payment', r.returnAmt === 2000 && r.payments.some(x => x.pid === 'm-' + who + '3') && r.paid === r.payments.reduce((s, x) => s + x.amount, 0), sum(r));
    // offline on the web while the phone pays
    const before = (await get(d)).paid;
    await p.context().setOffline(true);
    await stmt(p, d);
    check(who + ': offline change waits', await p.evaluate(i => puQ().includes(i), d));
    await phonePay(d, 'm-' + who + '4', 700);
    await p.context().setOffline(false);
    await until(async () => (await get(d)).stmt === true, 'queued write');
    r = await get(d);
    check(who + ': the queued write keeps a payment made meanwhile', r.stmt === true && r.paid === before + 700 && r.payments.some(x => x.pid === 'm-' + who + '4'), sum(r));
    await until(() => p.evaluate(() => puQ().length === 0), 'queue empty');
    check(who + ': queue is empty', await p.evaluate(() => puQ().length === 0));
    // two quick saves of one list arrive in order
    await p.evaluate(async i => { const x = puAll.find(z => z.id === i); x.notes = 'one'; puSaveRecord(x); x.notes = 'two'; await puSaveRecord(x); await new Promise(r => setTimeout(r, 4000)); }, a);
    check(who + ': quick saves end with the latest', (await get(a)).notes === 'two', (await get(a)).notes);
    if (who === 'owner') {
      for (const [id, typed, want] of [['puE1', null, 3000], ['puE2', '1000', 4000]]) {
        await seed(id);
        const pid = await p.evaluate(() => products[0].id);
        const item = { mapValue: { fields: { pid: I(pid), name: S('x'), qty: I(10), cost: I(1000), expiry: S('2030-01'), applied: { booleanValue: false } } } };
        assert((await fetch(url(id) + '?updateMask.fieldPaths=items', { method: 'PATCH', headers: H, body: JSON.stringify({ fields: { items: { arrayValue: { values: [item] } } } }) })).ok);
        const pull = () => p.evaluate(async i => { const d = (await db.collection('pharmacy_purchases').doc(i).get({ source: 'server' })).data(); puAll = puAll.filter(x => x.id !== i); puAll.unshift(d); }, id);
        await pull();
        check('the list is there for editing ' + id, await p.evaluate(i => { puEdit(i); return !!pu && pu.editId === i && pu.paidWas === 0; }, id));
        await sleep(1500);
        await phonePay(id, 'm-' + id, 3000);
        await pull();   // the list refreshes while the form is open
        await p.evaluate(async t => { if (t !== null) document.getElementById('puPaid').value = t; const old = Swal.fire; Swal.fire = async () => ({ isConfirmed: true }); await puSave0(); Swal.fire = old; }, typed);
        await until(async () => !!(await get(id)).editedAt, 'edit saved ' + id);
        const r = await get(id);
        check('edit after a phone payment keeps it' + (typed ? ' and adds what the user typed' : ''), r.paid === want && r.payments.some(x => x.pid === 'm-' + id) && r.paid === r.payments.reduce((a, x) => a + x.amount, 0), sum(r));
      }
    }
    check(who + ': no request reached a real backend', !w.bad.length, w.bad);
    await w.browser.close();
  }
  server.close();
  console.log(process.exitCode ? 'RESULT: FAILED' : 'RESULT: ALL PASSED');
})().catch(e => { console.error(e); process.exit(1); });

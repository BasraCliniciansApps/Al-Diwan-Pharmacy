const { DOCS, assert, serve, openWeb } = require('./web.js');
const H = { authorization: 'Bearer owner' };
const raw = async id => { const r = await fetch(DOCS + '/pharmacy_invoices/' + id, { headers: H }); if (!r.ok) return null; return (await r.json()).fields; };
const num = v => v === undefined ? NaN : Number(Object.values(v)[0]);
const pays = f => ((f.payments || {}).arrayValue?.values || []).length;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const until = async (ok, what) => { for (let i = 0; i < 120; i++) { if (await ok()) return; await sleep(500); } throw new Error('timed out: ' + what); };
const check = (name, c, extra) => { console.log((c ? 'PASS ' : 'FAIL ') + name + (c ? '' : ' ' + JSON.stringify(extra))); if (!c) process.exitCode = 1; };
const legacy = async id => {   // as an old device stored it: paid is a string
  const s = v => ({ stringValue: v });
  const r = await fetch(DOCS + '/pharmacy_invoices/' + id, { method: 'PATCH', headers: H, body: JSON.stringify({ fields: {
    id: s(id), no: s('INV-' + id), issued: { booleanValue: true }, customer: s('زبون ' + id), date: s('2026-12-26'), issuedTs: s('2026-12-26T10:00:00.000Z'), _su: { timestampValue: new Date().toISOString() },
    items: { arrayValue: { values: [{ mapValue: { fields: { name: s('x'), qty: { integerValue: '1' }, price: { integerValue: '10000' } } } }] } }, paid: s('5000'), total: { integerValue: '10000' }, byUid: s('VrZUN6AMvTPMklvhlZcwKlqJciY2') } }) });
  assert(r.ok, 'seed ' + r.status);
};
const sell = (page, pid, who, down) => page.evaluate(async ([id, c, d]) => {
  bill = emptyInvoice(); writeInvoiceFields(); p2.done = false; p2.zero = false; p2.paid = ''; p2.recv = '';
  posAdd(id, 'pack', 10); bill.customer = c; writeInvoiceFields(); p2CrPaid(d); await p2Issue(false);
  await new Promise(r => setTimeout(r, 2000)); return bill.issued ? bill.id : null;
}, [pid, who, down]);
const pay = (page, id, how, amt) => page.evaluate(async ([i, h, a]) => {
  if (!billAll.some(x => x.id === i)) await loadInvoices(0);
  const b = billAll.find(x => x.id === i), answers = [{ isConfirmed: true, value: a }, { isConfirmed: true }], old = Swal.fire;
  Swal.fire = async () => answers.shift() || { isConfirmed: true };
  if (h === 'payDebt') await payDebt(i); else { cuEnsureDom(); cuCur = cuKeyOf(b); await cuPay(); }
  Swal.fire = old;
  const n = billAll.find(x => x.id === i); return { paid: n.paid, remaining: invRemaining(n), queued: invPayQ().length, err: window.INV_PAYERR || '' };
}, [id, how, amt]);

(async () => {
  const server = await serve();
  for (const id of ['L1', 'L2', 'L3', 'L4']) await legacy(id);
  const a = await openWeb(server);
  await a.page.evaluate(() => { window.p2AskInfo = async () => true; });
  for (const [how, pid] of [['payDebt', 40], ['cuPay', 39]]) {
    const id = await sell(a.page, pid, 'زبون ' + how, '5000'); assert(id, 'sale');
    await until(async () => !!(await raw(id)), 'sale on server');
    check(how + ': new sale stores paid as a number', !!(await raw(id)).paid.integerValue, (await raw(id)).paid);
    const local = await pay(a.page, id, how, '2000');
    await until(async () => pays(await raw(id)) === 1, 'payment');
    const f = await raw(id);
    check(how + ': 5000 down + 2000 = 7000 in the cloud', num(f.paid) === 7000 && local.paid === 7000, { cloud: f.paid, local });
  }
  await a.page.evaluate(() => loadInvoices(0));
  await pay(a.page, 'L1', 'payDebt', '2000');
  check('old string paid is added to, not replaced', num((await raw('L1')).paid) === 7000, (await raw('L1')).paid);
  await a.page.evaluate(async () => { const p = invNewPay(1000); await invPayPush('L1', p); await invPayPush('L1', p); });
  let f = await raw('L1'); check('the same payment sent twice counts once', num(f.paid) === 8000 && pays(f) === 2, f.paid);

  const c = await openWeb(server, 'cashier');
  const r = await pay(c.page, 'L2', 'cuPay', '2000');
  f = await raw('L2'); check('customers-only account can pay under the published rules', num(f.paid) === 7000 && r.queued === 0, { paid: f.paid, r });

  await Promise.all([a.page.evaluate(() => loadInvoices(0)), c.page.evaluate(() => loadInvoices(0))]);
  await Promise.all([pay(a.page, 'L3', 'payDebt', '1000'), pay(c.page, 'L3', 'payDebt', '1500')]);
  await until(async () => pays(await raw('L3')) === 2, 'both payments').catch(() => {});
  f = await raw('L3'); check('two devices paying together both count', num(f.paid) === 7500 && pays(f) === 2, f);

  await a.page.context().setOffline(true);
  const off = await pay(a.page, 'L4', 'payDebt', '2000');
  check('offline payment is queued and shown locally', off.queued === 1 && off.paid === 7000, off);
  check('offline payment has not reached the cloud', num((await raw('L4')).paid) === 5000);
  await a.page.context().setOffline(false);
  await until(async () => pays(await raw('L4')) === 1, 'queued payment sent');
  await a.page.evaluate(async () => { await invPayRetry(); await invPayRetry(); });
  f = await raw('L4'); const left = await a.page.evaluate(() => invPayQ().length);
  check('queued payment applied exactly once after reconnect', num(f.paid) === 7000 && pays(f) === 1 && left === 0, { paid: f.paid, left });

  check('no request reached a real backend', !a.bad.length && !c.bad.length, a.bad.concat(c.bad));
  await a.browser.close(); await c.browser.close(); server.close();
  console.log(process.exitCode ? 'RESULT: FAILED' : 'RESULT: ALL PASSED');
})().catch(e => { console.error(e); process.exit(1); });

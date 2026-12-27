// Probe of a suspected web defect, driven through the real web functions: a sale
// with a down payment (stored paid:"5000") followed by a payment of 2000. The web
// sends paid: increment(2000). Prints the answer; fails only if it cannot run.
const { DOCS, assert, serve, openWeb } = require('./web.js');

const raw = async id => { const r = await fetch(DOCS + '/pharmacy_invoices/' + id, { headers: { authorization: 'Bearer owner' } }); assert(r.ok, 'read ' + r.status); return (await r.json()).fields; };
const until = async (ok, what) => { for (let i = 0; i < 120; i++) { if (await ok()) return; await new Promise(r => setTimeout(r, 500)); } throw new Error('timed out: ' + what); };

// pos2.js: add 10000, type 5000 in «المبلغ المدفوع», issue
const sell = (page, pid, customer) => page.evaluate(async ([id, who]) => {
  bill = emptyInvoice(); writeInvoiceFields(); p2.done = false; p2.zero = false; p2.paid = ''; p2.recv = '';
  posAdd(id, 'pack', 10);
  bill.customer = who; writeInvoiceFields();
  p2CrPaid('5000');
  await p2Issue(false);
  await new Promise(r => setTimeout(r, 2000));
  return bill.issued ? bill.id : null;
}, [pid, customer]);

(async () => {
  const server = await serve();
  const { browser, page, bad } = await openWeb(server);
  await page.evaluate(() => { window.p2AskInfo = async () => true; });
  const results = [];
  for (const [name, pid] of [['payDebt', 40], ['cuPay', 39]]) {
    const id = await sell(page, pid, 'زبون ' + name);
    assert(id, 'web credit sale issued');
    await until(async () => { const r = await fetch(DOCS + '/pharmacy_invoices/' + id, { headers: { authorization: 'Bearer owner' } }); return r.ok; }, 'sale on the server');
    const before = await raw(id);
    const local = await page.evaluate(async ([i, how]) => {
      const b = billAll.find(x => x.id === i);
      const answers = [{ isConfirmed: true, value: '2000' }, { isConfirmed: true }];
      const old = Swal.fire;
      Swal.fire = async () => answers.shift() || { isConfirmed: true };
      if (how === 'payDebt') await payDebt(i);
      else { cuEnsureDom(); cuCur = cuKeyOf(b); await cuPay(); }
      Swal.fire = old;
      const now = billAll.find(x => x.id === i);
      return { paid: now.paid, remaining: invRemaining(now) };
    }, [id, name]);
    await until(async () => ((await raw(id)).payments || {}).arrayValue?.values?.length === 1, 'payment on the server');
    const after = await raw(id);
    results.push({ name, id, before: before.paid, after: after.paid, amount: after.payments.arrayValue.values[0].mapValue.fields.amount, local });
  }
  await browser.close();
  // what a device that loads the invoice from the cloud shows
  const second = await openWeb(server);
  await second.page.evaluate(() => loadInvoices(0));
  for (const r of results) {
    r.otherDevice = await second.page.evaluate(i => { const b = billAll.find(x => x.id === i); return { paid: b.paid, total: invTotalOf(b), remaining: invRemaining(b) }; }, r.id);
    console.log('WEB PAY PROBE', r.name, JSON.stringify(r));
  }
  const lost = results.every(r => Number(Object.values(r.after)[0]) === 2000);
  const right = results.every(r => Number(Object.values(r.after)[0]) === 7000);
  console.log('WEB PAY BUG REPRODUCED: ' + (lost ? 'YES (cloud paid = 2000, should be 7000)' : right ? 'NO (cloud paid = 7000)' : 'UNCLEAR'));
  assert(!bad.length && !second.bad.length, 'requests to a real backend were attempted: ' + bad.concat(second.bad).join(' '));
  await second.browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

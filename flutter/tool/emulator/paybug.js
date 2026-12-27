// Regression check of the web payment defect fixed in v1273, driven through the
// real web functions: a sale with a down payment followed by a payment of 2000.
// The down payment is also stored as text, as invoices issued before the fix
// have it. Fails CI unless the cloud ends at 7000.
const { assert, serve, openWeb, rawInvoice, until, sellOnCredit, storeAsText, webPay } = require('./web.js');

(async () => {
  const server = await serve();
  const { browser, page, bad } = await openWeb(server);
  const results = [];
  for (const [name, pid] of [['payDebt', 40], ['cuPay', 39]]) {
    const id = await sellOnCredit(page, pid, 'زبون ' + name);
    const issued = (await rawInvoice(id)).paid;
    assert(Number(Object.values(issued)[0]) === 5000 && !('stringValue' in issued), 'a new web sale stores the down payment as a number: ' + JSON.stringify(issued));
    await storeAsText(id, '5000');
    const before = (await rawInvoice(id)).paid;
    const local = await webPay(page, id, name, 2000);
    await until(async () => ((await rawInvoice(id)).payments || {}).arrayValue?.values?.length === 1, 'payment on the server');
    const after = await rawInvoice(id);
    results.push({ name, id, before, after: after.paid, amount: after.payments.arrayValue.values[0].mapValue.fields.amount, local });
  }
  await browser.close();
  // what a device that loads the invoice from the cloud shows
  const second = await openWeb(server);
  await second.page.evaluate(() => loadInvoices(0));
  for (const r of results) {
    r.otherDevice = await second.page.evaluate(i => { const b = billAll.find(x => x.id === i); return { paid: b.paid, total: invTotalOf(b), remaining: invRemaining(b) }; }, r.id);
    console.log('WEB PAY PROBE', r.name, JSON.stringify(r));
  }
  const fixed = results.every(r => !('stringValue' in r.after) && Number(Object.values(r.after)[0]) === 7000 && r.otherDevice.remaining === 3000);
  console.log('WEB PAY BUG REPRODUCED: ' + (fixed ? 'NO (cloud paid = 7000)' : 'YES (cloud paid should be the number 7000)'));
  assert(fixed, 'the web loses or mistypes the down payment again');
  assert(!bad.length && !second.bad.length, 'requests to a real backend were attempted: ' + bad.concat(second.bad).join(' '));
  await second.browser.close(); server.close();
})().catch(e => { console.error(e); process.exit(1); });

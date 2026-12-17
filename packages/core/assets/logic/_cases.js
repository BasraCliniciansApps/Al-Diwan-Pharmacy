/* Parity cases: deterministic inputs -> JSON. Same file runs in Node (V8 golden) and QuickJS. */
function __runCases() {
  var out = {};
  var costs = []; for (var c = 250; c <= 3000000; c += 1750) costs.push(c);
  out.synd = costs.map(function (c) { return syndCalc(c); });
  out.markup = costs.slice(0, 600).map(function (c, i) { return markupCalc(c, (i % 90) + 0.5); });
  var sub = []; for (var p = 500; p <= 400000; p += 3250) for (var n = 0; n <= 12; n += 2) sub.push([p, n, subPriceCalc(p, n)]);
  out.sub = sub;
  var inv = []; for (var i = 0; i < 800; i++) { var items = []; for (var j = 0; j < (i % 6) + 1; j++) items.push({ qty: ((i * 7 + j) % 9) + 0.5 * (j % 2), price: String(((i * 131 + j * 977) % 90000) + 250) }); inv.push(invTotalOf({ items: items, discount: (i * 313) % 40000 })); }
  out.inv = inv;
  var bt = []; for (var k = 0; k < 300; k++) bt.push(btFromArr([{ e: '2027-0' + ((k % 9) + 1) + '-01', q: k % 7, l: k % 5, pr: (k * 250) % 20000 }, { e: '2027-0' + ((k % 9) + 1) + '-01', q: 1, l: 0, pr: (k * 250) % 20000 }, { e: '', q: 2, l: 1 }]));
  out.bt = bt;
  return JSON.stringify(out);
}

// Seeds the LOCAL emulator (127.0.0.1:8085) with the synthetic M1 fixture. Never touches the cloud.
// Usage: node tools/desktop/emulator/seed.js build/m1/fixture.json
const fs = require('fs');
const fx = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const base = 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents';
const enc = v => v === null ? { nullValue: null } : typeof v === 'boolean' ? { booleanValue: v } : typeof v === 'number' ? (Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v }) : typeof v === 'string' ? { stringValue: v } : Array.isArray(v) ? { arrayValue: { values: v.map(enc) } } : { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)])) } };
const w = (coll, id, d) => { const o = { ...d }; delete o._su; return { update: { name: `projects/demo-diwan-test/databases/(default)/documents/${coll}/${id}`, fields: Object.fromEntries(Object.entries(o).map(([k, x]) => [k, enc(x)])) } }; };
(async () => {
  const all = [...fx.pub.map(p => w('pharmacy_products', p.id, p)), ...Object.values(fx.stock).map(s => w('pharmacy_stock', s.id, s)), ...Object.values(fx.cost).map(c => w('pharmacy_cost', c.id, c))];
  for (let i = 0; i < all.length; i += 400) {
    const r = await fetch(base + ':commit', { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer owner' }, body: JSON.stringify({ writes: all.slice(i, i + 400) }) });
    if (!r.ok) throw new Error(await r.text());
  }
  console.log('seeded', all.length, 'docs');
})();

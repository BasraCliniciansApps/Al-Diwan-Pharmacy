// Synthetic data for the emulators (project demo-diwan). Test accounts exist
// only inside the emulator. Used by seed.js and roundtrip.js.
const PASSWORD = 'demo-pass-123';
const users = {
  buyer: { uid: 'buyUid0000001', email: 'buyer@demo.invalid', name: 'مشتريات', perms: { purchases: true }, ord: 8 },
  owner: { uid: 'VrZUN6AMvTPMklvhlZcwKlqJciY2', email: 'owner@demo.invalid' },
  seller: { uid: 'sellerUid0001', email: 'seller@demo.invalid', name: 'بائع', perms: { sell: true, cancelOwn: true }, ord: 2 },
  own: { uid: 'ownUid0000001', email: 'own@demo.invalid', name: 'بائع فواتيره', perms: { sell: true, ownInv: true }, ord: 3 },
  invlist: { uid: 'invUid0000001', email: 'invlist@demo.invalid', name: 'جرد', perms: { sell: true, invList: true }, ord: 4 },
  cashier: { uid: 'cashUid000001', email: 'cashier@demo.invalid', name: 'محاسب', perms: { customers: true }, ord: 6 },
  editor: { uid: 'edUid00000001', email: 'editor@demo.invalid', name: 'محرر المخزون', perms: { stockEdit: true, stockView: true }, ord: 7 },
  buyer: { uid: 'buyUid0000001', email: 'buyer@demo.invalid', name: 'مشتريات', perms: { purchases: true }, ord: 8 },
  disabled: { uid: 'offUid0000001', email: 'disabled@demo.invalid', name: 'معطل', perms: { sell: true }, ord: 5, active: false },
};
const products = [];
const P = (id, pub, stock) => products.push({ id, pub: { id, name: 'Sample ' + id, price: 1000, inStock: true, ...pub }, stock: { id, counted: true, ...stock } });
P(1, { price: 1500 }, { qty: 50 });
P(2, { price: 5000, subCount: 10, subType: 'Strip' }, { qty: 20, loose: 2, bt: { '2027_03': { q: 5, l: 2 }, '2028_08': { q: 15, l: 0 } }, expiryDates: ['2027-03', '2028-08'], expiryDate: '2027-03' });
P(3, { price: 12000 }, { qty: 20, bt: { '2027_03': { q: 4, l: 0 }, '2027_06~13750': { q: 16, l: 0 } }, expiryDates: ['2027-03', '2027-06'], expiryDate: '2027-03' });
// 26 sells by the strip (stock changes)
for (let i = 4; i <= 40; i++) P(i, i === 26 ? { subCount: 10, subType: 'Strip', subPrice: 250 } : {}, { qty: 30 });
module.exports = { PASSWORD, users, products };

// Seeds the Firebase emulators. Refuses to run without them.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const { PASSWORD, users, products } = require('./data.js');
if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) throw new Error('emulator hosts are not set');
initializeApp({ projectId: 'demo-diwan' });
const db = getFirestore(), auth = getAuth();
(async () => {
  for (const [key, u] of Object.entries(users)) {
    await auth.createUser({ uid: u.uid, email: u.email, password: PASSWORD });
    if (key !== 'owner') await db.collection('pharmacy_users').doc(u.uid).set({ name: u.name, perms: u.perms, ord: u.ord, active: u.active !== false });
  }
  for (const p of products) {
    await db.collection('pharmacy_products').doc(String(p.id)).set({ ...p.pub, _su: FieldValue.serverTimestamp() });
    await db.collection('pharmacy_stock').doc(String(p.id)).set({ ...p.stock, _su: FieldValue.serverTimestamp() });
  }
  // an old history longer than one download page; only the very oldest owes money
  let batch = db.batch();
  for (let i = 0; i < 450; i++) {
    const id = 'old' + String(1000 + i), at = new Date(Date.UTC(2025, 0, 1, 0, i));
    batch.set(db.collection('pharmacy_invoices').doc(id), { id, no: 'INV-OLD-' + i, issued: true, customer: i ? 'زبون قديم ' + (i % 20) : 'أقدم زبون', date: at.toISOString().slice(0, 10), issuedTs: at.toISOString(), items: [{ name: 'Old', qty: 1, price: 4000 }], paid: i ? '' : '1000', total: 4000, byUid: users.owner.uid, _su: Timestamp.fromDate(at) });
    if (i % 200 === 199) { await batch.commit(); batch = db.batch(); }
  }
  await batch.commit();
  await db.collection('pharmacy').doc('susync').set({ on: true });
  await db.collection('pharmacy').doc('metadata').set({ lowStockThreshold: 2, departments: ['Sample'], subCategories: ['Sample cat'] });
  await db.collection('pharmacy').doc('sentinel').set({ tag: 'emulator-ok' });
  console.log('seeded', products.length, 'products');
})().catch(e => { console.error(e); process.exit(1); });

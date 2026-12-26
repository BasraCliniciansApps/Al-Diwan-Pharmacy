// Seeds the Firebase emulators. Refuses to run without them.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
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
  await db.collection('pharmacy').doc('susync').set({ on: true });
  await db.collection('pharmacy').doc('metadata').set({ lowStockThreshold: 2 });
  await db.collection('pharmacy').doc('sentinel').set({ tag: 'emulator-ok' });
  console.log('seeded', products.length, 'products');
})().catch(e => { console.error(e); process.exit(1); });

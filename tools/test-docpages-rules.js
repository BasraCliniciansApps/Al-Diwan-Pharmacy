// اختبار قواعد R4 على محاكي Firestore. يحتاج: firebase-tools و @firebase/rules-unit-testing وJava.
// التشغيل: NODE_PATH=/tmp/rt/node_modules node tools/test-docpages-rules.js   (يشغّل المحاكي عبر firebase emulators:exec)
const fs = require('fs'), path = require('path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const OWNER = 'VrZUN6AMvTPMklvhlZcwKlqJciY2';
(async () => {
  const env = await initializeTestEnvironment({ projectId: 'diwan-rules-test', firestore: { rules: fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8'), host: '127.0.0.1', port: +(process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080').split(':')[1] } });
  const pub = env.unauthenticatedContext().firestore(), own = env.authenticatedContext(OWNER).firestore(), oth = env.authenticatedContext('someone').firestore();
  const F = require('firebase/compat/app').default; require('firebase/compat/firestore');
  const ST = () => F.firestore.FieldValue.serverTimestamp(), INC = n => F.firestore.FieldValue.increment(n);
  let pass = 0, fail = 0; const T = async (name, p, expectOk = true) => { try { if (expectOk) await assertSucceeds(p); else await assertFails(p); pass++; console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, String(e.message).slice(0, 160)); } };
  const tok = 'abcdefghjkmn', tok2 = 'zzzzzzzzzzzz';
  await env.withSecurityRulesDisabled(async c => { const d = c.firestore(); await d.doc('doctor_pages/' + tok).set({ v: 1, name: 'x', items: {} }); await d.doc('doctor_pages/' + tok2).set({ v: 1, name: 'off', off: true, items: {} }); });
  // doctor_pages
  await T('عام: get لصفحة فعالة', pub.doc('doctor_pages/' + tok).get());
  await T('عام: get لصفحة موقوفة مرفوض', pub.doc('doctor_pages/' + tok2).get(), false);
  await T('عام: get لوثيقة غير موجودة مسموح (لا توجد)', pub.doc('doctor_pages/nonexistent1').get());
  await T('عام: list مرفوض', pub.collection('doctor_pages').get(), false);
  await T('حساب آخر: list مرفوض', oth.collection('doctor_pages').get(), false);
  await T('عام: كتابة مرفوضة', pub.doc('doctor_pages/' + tok).set({ v: 1 }), false);
  await T('مالك: list', own.collection('doctor_pages').get());
  await T('مالك: كتابة', own.doc('doctor_pages/newone').set({ v: 1, name: 'a', items: {} }));
  // misses
  const m = (t, k) => pub.doc('doctor_pages/' + t + '/misses/' + k);
  const body = (o = {}) => ({ kind: 'n', name: 'بنادول', count: 1, lastAt: ST(), day: '2026-12-13', ...o });
  await T('misses: إنشاء صحيح', m(tok, 'n_بنادول').set(body()));
  await T('misses: إنشاء بحقل زائد مرفوض', m(tok, 'n_a1').set(body({ extra: 1 })), false);
  await T('misses: ناقص حقل مرفوض', m(tok, 'n_a2').set({ kind: 'n', name: 'x', count: 1, lastAt: ST() }), false);
  await T('misses: count=5 عند الإنشاء مرفوض', m(tok, 'n_a3').set(body({ count: 5 })), false);
  await T('misses: lastAt من العميل مرفوض', m(tok, 'n_a4').set(body({ lastAt: F.firestore.Timestamp.fromMillis(1) })), false);
  await T('misses: مفتاح بلا n_ مرفوض', m(tok, 'x_a5').set(body()), false);
  await T('misses: اسم أطول من 80 مرفوض', m(tok, 'n_a6').set(body({ name: 'ا'.repeat(81) })), false);
  await T('misses: day بصيغة خاطئة مرفوض', m(tok, 'n_a7').set(body({ day: 'اليوم' })), false);
  await T('misses: kind غير n مرفوض', m(tok, 'n_a8').set(body({ kind: 'r' })), false);
  await T('misses: صفحة موقوفة مرفوض', m(tok2, 'n_a9').set(body()), false);
  await T('misses: وثيقة أم غير موجودة مرفوض', m('nonexistent1', 'n_b1').set(body()), false);
  await T('misses: تحديث فوري (قبل 20 ث) مرفوض', m(tok, 'n_بنادول').set({ count: INC(1), lastAt: ST(), day: '2026-12-13' }, { merge: true }), false);
  // محاكاة مرور 20 ثانية: نكتب مستنداً قديماً بقواعد معطلة ثم نحدّث
  await env.withSecurityRulesDisabled(async c => { await c.firestore().doc('doctor_pages/' + tok + '/misses/n_old').set({ kind: 'n', name: 'قديم', count: 3, lastAt: F.firestore.Timestamp.fromMillis(Date.now() - 60000), day: '2026-12-12' }); });
  await T('misses: تحديث بعد فاصل مع count+1', m(tok, 'n_old').set({ count: INC(1), lastAt: ST(), day: '2026-12-13' }, { merge: true }));
  await env.withSecurityRulesDisabled(async c => { await c.firestore().doc('doctor_pages/' + tok + '/misses/n_old2').set({ kind: 'n', name: 'قديم', count: 3, lastAt: F.firestore.Timestamp.fromMillis(Date.now() - 60000), day: '2026-12-12' }); });
  await T('misses: تحديث بقفزة count+5 مرفوض', m(tok, 'n_old2').set({ count: INC(5), lastAt: ST(), day: '2026-12-13' }, { merge: true }), false);
  await env.withSecurityRulesDisabled(async c => { await c.firestore().doc('doctor_pages/' + tok + '/misses/n_old3').set({ kind: 'n', name: 'قديم', count: 3, lastAt: F.firestore.Timestamp.fromMillis(Date.now() - 60000), day: '2026-12-12' }); });
  await T('misses: تحديث بالحقول الثلاثة فقط (بلا name) مقبول', m(tok, 'n_old3').set({ count: INC(1), lastAt: ST(), day: '2026-12-13' }, { merge: true }));
  await T('misses: تحديث بتغيير الاسم مرفوض (affectedKeys)', m(tok, 'n_old2').set({ name: 'آخر', count: INC(1), lastAt: ST(), day: '2026-12-13' }, { merge: true }), false);
  await T('misses: عام لا يقرأ', m(tok, 'n_old').get(), false);
  await T('misses: عام لا يسرد', pub.collection('doctor_pages/' + tok + '/misses').get(), false);
  await T('misses: عام لا يحذف', m(tok, 'n_old').delete(), false);
  await T('misses: مالك يقرأ', own.doc('doctor_pages/' + tok + '/misses/n_old').get());
  await T('misses: مالك يسرد', own.collection('doctor_pages/' + tok + '/misses').get());
  await T('misses: مالك يحذف', own.doc('doctor_pages/' + tok + '/misses/n_old').delete());
  // pharmacy_search_misses (R4 تشديد) مع الاستخدامات الحالية في التطبيق
  const sm = (id, pubC = pub) => pubC.doc('pharmacy_search_misses/' + id);
  await T('legacy: طلب توفر dn_ (doctor.html)', sm('dn_123').set({ dr: 1, kind: 'n', pid: '123', name: 'دواء', note: '', qty: null, count: INC(1), lastAt: new Date().toISOString() }, { merge: true }));
  await T('legacy: طلب مادة dq_', sm('dq_abc').set({ dr: 1, kind: 'q', pid: null, name: 'دواء', note: 'ملاحظة', qty: 3, count: INC(1), lastAt: new Date().toISOString() }, { merge: true }));
  await T('legacy: بحث فاشل ds_', sm('ds_abc').set({ dr: 1, kind: 's', pid: null, name: 'بحث', note: '', qty: null, count: INC(1), lastAt: new Date().toISOString() }, { merge: true }));
  await T('بحث زبون (data.js) بمعرّف cs_ مرمّز', sm('cs_%D8%A8%D8%AD%D8%AB').set({ query: 'بحث', count: INC(1), lastAt: new Date().toISOString() }, { merge: true }));
  await T('بحث زبون بمعرّف قديم بلا بادئة مرفوض', sm('%D8%A8%D8%AD%D8%AB').set({ query: 'بحث', count: INC(1), lastAt: new Date().toISOString() }, { merge: true }), false);
  await T('معرّف فيه علامة اقتباس مرفوض (XSS مخزنة)', sm("dn_a'b").set({ dr: 1, kind: 'n', name: 'م', count: 1, lastAt: new Date().toISOString() }), false);
  await T('معرّف فيه قوس مرفوض', sm('ds_a(b)').set({ dr: 1, kind: 's', name: 'م', count: 1, lastAt: new Date().toISOString() }), false);
  await T('معرّف بادئة غير معروفة مرفوض', sm('zz_abc').set({ dr: 1, kind: 's', name: 'م', count: 1, lastAt: new Date().toISOString() }), false);
  await T('معرّف أطول من 200 بعد البادئة مرفوض', sm('ds_' + 'a'.repeat(201)).set({ dr: 1, kind: 's', name: 'م', count: 1, lastAt: new Date().toISOString() }), false);
  await T('legacy: rx_ من الجمهور مرفوض', sm('rx_1').set({ dr: 1, kind: 'r', rid: '1', count: 1, lastAt: new Date().toISOString() }, { merge: true }), false);
  await T('legacy: rs_ من الجمهور مرفوض', sm('rs_1').set({ dr: 1, kind: 'rs', rid: '1', doctor: 'د', name: 'د', count: 1, lastAt: new Date().toISOString() }), false);
  await T('legacy: dx_ من الجمهور مرفوض', sm('dx_1').set({ dr: 1, kind: 'x', name: 'م', count: INC(1), lastAt: new Date().toISOString() }, { merge: true }), false);
  await T('legacy: kind=r بمعرّف عادي مرفوض', sm('ds_zzz').set({ dr: 1, kind: 'r', name: 'م', count: 1, lastAt: new Date().toISOString() }), false);
  await T('legacy: حقل غير مسموح مرفوض', sm('ds_q1').set({ dr: 1, kind: 's', name: 'م', count: 1, lastAt: new Date().toISOString(), evil: 'x' }), false);
  await T('legacy: اسم أطول من 200 مرفوض', sm('ds_q2').set({ dr: 1, kind: 's', name: 'م'.repeat(201), count: 1, lastAt: new Date().toISOString() }), false);
  await T('legacy: عام لا يقرأ', sm('ds_abc').get(), false);
  await T('legacy: عام لا يحذف', sm('ds_abc').delete(), false);
  await T('مالك: يكتب rx_ (استيراد/قبول)', sm('rx_9', own).set({ dr: 1, kind: 'r', rid: '9', items: [], st: 'new', count: 1, lastAt: new Date().toISOString() }, { merge: true }));
  await T('مالك: يقرأ ويحذف', sm('rx_9', own).delete());
  await T('مالك: استعلام dr==1', own.collection('pharmacy_search_misses').where('dr', '==', 1).get());
  // عدم كسر R3: pharmacy/doctor وpharmacy_moves
  await T('R3: pharmacy/doctor قراءة عامة', pub.doc('pharmacy/doctor').get());
  await T('R3: pharmacy/doctor كتابة عامة مرفوضة', pub.doc('pharmacy/doctor').set({ a: 1 }), false);
  await T('R3: pharmacy/doctor كتابة المالك', own.doc('pharmacy/doctor').set({ a: 1 }));
  await T('R3: pharmacy_products قراءة عامة', pub.doc('pharmacy_products/1').get());
  await T('R3: pharmacy_stock عامة مرفوضة', pub.doc('pharmacy_stock/1').get(), false);
  console.log('\nالنتيجة:', pass, 'نجح،', fail, 'فشل'); await env.cleanup(); process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(2); });

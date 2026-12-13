// اختبار منطق sw.js: مفتاح كاش صفحات التنقل (doctor.html لا يكتب فوق admin.html) وملفات الغلاف والإصدار
// تشغيل: node tools/test-doctor-sw.js
const fs = require('fs'), vm = require('vm'), path = require('path');
const src = fs.readFileSync(path.join(__dirname, '..', 'sw.js'), 'utf8');
let fail = 0;
const ok = (n, c, d) => { console.log((c ? 'PASS ' : 'FAIL ') + n + (c || d === undefined ? '' : '  ' + JSON.stringify(d))); if (!c) fail++; };

const BASE = 'http://localhost/';
const stores = new Map(); let online = true, fetched = [];
const keyOf = (k, ignoreSearch) => { const u = new URL(typeof k === 'string' ? k : k.url, BASE); if (ignoreSearch) u.search = ''; return u.href; };
const mkCache = name => { if (!stores.has(name)) stores.set(name, new Map()); const m = stores.get(name);
    return { put: async (k, r) => { m.set(keyOf(k), r); }, match: async (k, o) => { const t = keyOf(k, o && o.ignoreSearch); for (const [kk, v] of m) if (keyOf(kk, o && o.ignoreSearch) === t) return v; return undefined; }, keys: async () => [...m.keys()], delete: async k => m.delete(k) }; };
const caches = { open: async n => mkCache(n), keys: async () => [...stores.keys()], delete: async n => stores.delete(n),
    match: async (k, o) => { for (const n of stores.keys()) { const r = await mkCache(n).match(k, o); if (r) return r; } return undefined; } };
const mkRes = tag => ({ status: 200, tag, clone() { return this; } });
const listeners = {};
const sandbox = { self: { addEventListener: (t, f) => { listeners[t] = f; }, location: { origin: 'http://localhost' }, clients: { claim: async () => { } }, skipWaiting: async () => { } },
    caches, URL, Response: { error: () => ({ status: 0, tag: 'error' }) }, Request: function () { }, setTimeout, clearTimeout, Promise, console,
    fetch: async (req) => { const u = typeof req === 'string' ? req : req.url; fetched.push(u); if (!online) throw new Error('offline'); return mkRes('net:' + new URL(u, BASE).pathname); } };
vm.createContext(sandbox); vm.runInContext(src, sandbox);

const nav = url => { let p; const ev = { request: { method: 'GET', url, mode: 'navigate', destination: 'document' }, respondWith: x => { p = x; } }; listeners.fetch(ev); return p; };
(async () => {
    const VER = (src.match(/const VERSION = '(diwan-v\d+)'/) || [])[1];
    ok('VERSION معرَّف بصيغة diwan-vNNNN', !!VER);
    ['./docpages.js', './docpages-ui.js', './qr.js', './fuzzy.js', './doctor.html', './docpage.js'].forEach(f => ok('SHELL_FILES يحوي ' + f, src.includes("'" + f + "'")));
    const shell = VER + '-shell'; const c = mkCache(shell);
    await c.put('./admin.html', mkRes('ADMIN-ORIGINAL'));
    // 1) فتح doctor.html (برابط فيه رمز) ← يُكتب تحت مفتاحه لا فوق admin.html
    const r1 = await nav(BASE + 'doctor.html?d=abcdefghjk23');
    await new Promise(r => setTimeout(r, 30));
    const adm = await c.match('./admin.html'), doc = await c.match('./doctor.html');
    ok('فتح doctor.html لا يكتب فوق admin.html', adm && adm.tag === 'ADMIN-ORIGINAL', adm && adm.tag);
    ok('مدخل doctor.html يُخزَّن بمساره', doc && doc.tag === 'net:/doctor.html', doc && doc.tag);
    ok('الاستجابة المعادَة هي صفحة الطبيب', r1 && r1.tag === 'net:/doctor.html');
    // 2) فتح admin.html وpos.html
    await nav(BASE + 'admin.html'); await new Promise(r => setTimeout(r, 30));
    const adm2 = await c.match('./admin.html'); ok('فتح admin.html يحدّث مدخله', adm2.tag === 'net:/admin.html');
    await nav(BASE + 'pos.html'); await new Promise(r => setTimeout(r, 30));
    ok('pos.html بمفتاحه ولا يلمس admin.html', (await c.match('./pos.html')).tag === 'net:/pos.html' && (await c.match('./admin.html')).tag === 'net:/admin.html');
    // 3) بلا إنترنت: كل صفحة تعود من مدخلها
    online = false;
    const o1 = await nav(BASE + 'doctor.html?d=abcdefghjk23'), o2 = await nav(BASE + 'doctor.html#d=xyz'), o3 = await nav(BASE + 'admin.html'), o4 = await nav(BASE);
    ok('بلا إنترنت: doctor.html من كاشه (مع ?d= وبدونه)', o1.tag === 'net:/doctor.html' && o2.tag === 'net:/doctor.html', [o1.tag, o2.tag]);
    ok('بلا إنترنت: admin.html والجذر من كاش admin', o3.tag === 'net:/admin.html' && o4.tag === 'net:/admin.html', [o3.tag, o4.tag]);
    // 4) صفحة طبيب بلا كاش ولا إنترنت: لا نعرض admin.html بدلاً منها
    stores.get(shell).delete(keyOf('./doctor.html'));
    const o5 = await nav(BASE + 'doctor.html?d=abc').catch(e => ({ tag: 'rejected' }));
    const o6 = await nav(BASE + 'doctor.html#d=bad!').catch(e => ({ tag: 'rejected' }));
    ok('رمز مشوّه في الرابط لا يغيّر مفتاح كاش التنقل (لا admin.html)', o6.tag !== 'net:/admin.html' && o6.tag !== 'ADMIN-ORIGINAL', o6.tag);
    ok('doctor.html بلا كاش ولا إنترنت لا تعيد admin.html', o5.tag !== 'net:/admin.html' && o5.tag !== 'ADMIN-ORIGINAL', o5.tag);
    console.log(fail ? 'FAILED ' + fail : 'ALL OK'); process.exit(fail ? 1 : 0);
})();

// اختبار نظام التصميم (المرحلة 1): (أ) تباين الرموز، (ب) اكتمال الرموز وربط الملف،
// (ج) "ratchet": عدّ القيم الخارجة عن النظام في style.css لا يجوز أن يزيد عن tools/design-baseline.json
// تشغيل: node tools/test-design-tokens.js            (تحقق)
//        node tools/test-design-tokens.js --update    (خفض خط الأساس بعد تنظيف، لا يرفعه أبداً)
const fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..');
const rd = f => fs.readFileSync(path.join(root, f), 'utf8');
let fail = 0;
const ok = (n, c, d) => { console.log((c ? 'PASS ' : 'FAIL ') + n + (d !== undefined ? '  ' + JSON.stringify(d) : '')); if (!c) fail++; };

// ---------- (أ) التباين ----------
const tokens = rd('tokens.css');
const tv = {}; tokens.replace(/--(ds-[a-z0-9-]+):\s*([^;]+);/g, (_, k, v) => { tv[k] = v.trim(); });
const lum = h => { h = h.replace('#', ''); const c = [0, 2, 4].map(i => parseInt(h.substr(i, 2), 16) / 255).map(x => x <= .03928 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4)); return .2126 * c[0] + .7152 * c[1] + .0722 * c[2]; };
const cr = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + .05) / (Math.min(x, y) + .05); };
const pairs = [
  ['ds-text', 'ds-surface', 7], ['ds-text', 'ds-bg', 7],
  ['ds-text-sub', 'ds-surface', 4.5], ['ds-text-sub', 'ds-bg', 4.5], ['ds-text-sub', 'ds-surface-alt', 4.5],
  ['ds-text-mute', 'ds-surface', 4.5], ['ds-text-mute', 'ds-bg', 4.5], ['ds-text-mute', 'ds-surface-alt', 4.5],
  ['ds-gold-text', 'ds-surface', 4.5], ['ds-gold-text', 'ds-gold-soft', 4.5],
  ['ds-warning-text', 'ds-surface', 4.5], ['ds-info-text', 'ds-surface', 4.5], ['ds-success-text', 'ds-surface', 4.5],
  ['ds-danger', 'ds-surface', 4.5],
  ['ds-border-control', 'ds-surface', 3], ['ds-border-control', 'ds-bg', 3], ['ds-border-control', 'ds-surface-alt', 3],
  ['ds-navy', 'ds-gold', 4.5],
];
pairs.forEach(([a, b, min]) => { const r = cr(tv[a], tv[b]); ok(`contrast ${a} on ${b} >= ${min}`, r >= min, +r.toFixed(2)); });

// ---------- (ب) اكتمال الرموز ----------
['ds-fs-xs','ds-fs-sm','ds-fs-md','ds-fs-lg','ds-fs-xl','ds-fs-2xl','ds-sp-1','ds-sp-2','ds-sp-3','ds-sp-4','ds-sp-5','ds-sp-6','ds-r-sm','ds-r-md','ds-r-lg','ds-r-pill','ds-shadow-sm','ds-shadow-md','ds-shadow-lg','ds-tap','ds-field-h','ds-btn-h-sm','ds-btn-h-md','ds-btn-h-lg']
  .forEach(k => ok('token ' + k, !!tv[k]));
ok('min font >= 12px', parseInt(tv['ds-fs-xs']) >= 12);
ok('tap target >= 44px', parseInt(tv['ds-tap']) >= 44);
ok('tokens.css linked in admin.html before style.css', /tokens\.css[\s\S]*style\.css/.test(rd('admin.html')) && rd('admin.html').indexOf('tokens.css') < rd('admin.html').indexOf('style.css'));
ok('tokens.css precached in sw.js', /'\.\/tokens\.css'/.test(rd('sw.js')));
ok('tokens.css has no rules besides :root', !/\}\s*[^\s}][^{]*\{/.test(tokens.replace(/\/\*[\s\S]*?\*\//g, '')));

// ---------- (ج) ratchet ----------
const css = rd('style.css').replace(/\/\*[\s\S]*?\*\//g, '');
const uniq = (re, pick) => { const s = new Set(); let m; while ((m = re.exec(css))) s.add(pick(m)); return s.size; };
const metrics = {
  hexColors: uniq(/#[0-9a-fA-F]{3,8}\b/g, m => m[0].toLowerCase()),
  fontSizes: uniq(/font-size\s*:\s*([^;}]+)/g, m => m[1].trim()),
  radii: uniq(/border-radius\s*:\s*([^;}]+)/g, m => m[1].trim()),
  shadows: uniq(/box-shadow\s*:\s*([^;}]+)/g, m => m[1].trim()),
  important: (css.match(/!important/g) || []).length,
  fontsBelow12: (() => { let n = 0, m; const re = /font-size\s*:\s*([\d.]+)(px|rem|em)/g; while ((m = re.exec(css))) { const px = m[2] === 'px' ? +m[1] : +m[1] * 16; if (px < 12) n++; } return n; })(),
};
const bp = path.join(__dirname, 'design-baseline.json');
if (!fs.existsSync(bp)) { fs.writeFileSync(bp, JSON.stringify(metrics, null, 1) + '\n'); console.log('baseline created', metrics); }
const base = JSON.parse(fs.readFileSync(bp, 'utf8'));
Object.keys(base).forEach(k => ok(`ratchet ${k}: ${metrics[k]} <= ${base[k]}`, metrics[k] <= base[k]));
if (process.argv.includes('--update')) {
  const nb = {}; Object.keys(base).forEach(k => nb[k] = Math.min(base[k], metrics[k]));
  fs.writeFileSync(bp, JSON.stringify(nb, null, 1) + '\n'); console.log('baseline lowered', nb);
}
console.log('fail=' + fail); process.exit(fail ? 1 : 0);

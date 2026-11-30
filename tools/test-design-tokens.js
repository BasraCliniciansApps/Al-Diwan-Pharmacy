// اختبار نظام التصميم (المرحلة 1): (أ) تباين الرموز، (ب) اكتمال الرموز وربط الملف،
// (ج) "ratchet": عدّ القيم الخارجة عن النظام في style.css لا يجوز أن يزيد عن tools/design-baseline.json
// تشغيل: node tools/test-design-tokens.js            (تحقق)
//        node tools/test-design-tokens.js --update    (خفض خط الأساس بعد تنظيف، لا يرفعه أبداً)
//        node tools/test-design-tokens.js --init      (إنشاء خط الأساس لأول مرة فقط)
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
  ['ds-surface', 'ds-success-solid', 4.5], ['ds-surface', 'ds-danger-solid', 4.5], ['ds-surface', 'ds-warning-solid', 4.5], ['ds-surface', 'ds-info-solid', 4.5],
  ['ds-success-on-soft', 'ds-success-soft', 4.5], ['ds-danger-on-soft', 'ds-danger-soft', 4.5], ['ds-warning-on-soft', 'ds-warning-soft', 4.5], ['ds-info-on-soft', 'ds-info-soft', 4.5],
  ['ds-focus', 'ds-surface', 3], ['ds-focus', 'ds-bg', 3], ['ds-focus-on-dark', 'ds-navy', 3],
  ['ds-text-on-dark', 'ds-navy', 7], ['ds-text-on-dark-mute', 'ds-navy', 4.5],
  ['ds-disabled-text', 'ds-disabled-bg', 3],
  ['ds-surface', 'ds-border-control', 3],
];
pairs.forEach(([a, b, min]) => { const r = cr(tv[a], tv[b]); ok(`contrast ${a} on ${b} >= ${min}`, r >= min, +r.toFixed(2)); });

// ---------- (ب) اكتمال الرموز ----------
['ds-fs-xs','ds-fs-sm','ds-fs-md','ds-fs-lg','ds-fs-xl','ds-fs-2xl','ds-sp-1','ds-sp-2','ds-sp-3','ds-sp-4','ds-sp-5','ds-sp-6','ds-r-sm','ds-r-md','ds-r-lg','ds-r-pill','ds-shadow-sm','ds-shadow-md','ds-shadow-lg','ds-tap','ds-field-h','ds-btn-h-sm','ds-btn-h-md','ds-btn-h-lg']
  .forEach(k => ok('token ' + k, !!tv[k]));
['ds-success-solid','ds-success-soft','ds-focus','ds-disabled-bg','ds-overlay','ds-dur','ds-fw-bold','ds-switch-w','ds-content-max','ds-z-swal'].forEach(k => ok('token ' + k, !!tv[k]));
ok('btn-h-sm >= 44', parseInt(tv['ds-btn-h-sm']) >= 44);
ok('min font >= 12px', parseInt(tv['ds-fs-xs']) >= 12);
ok('tap target >= 44px', parseInt(tv['ds-tap']) >= 44);
['app.template.html', 'admin.html', 'pos.html'].forEach(f => { const h = rd(f); ok('tokens.css linked before style.css in ' + f, h.indexOf('tokens.css') > -1 && h.indexOf('tokens.css') < h.indexOf('style.css')); });
ok('tokens.css precached in sw.js', /'\.\/tokens\.css'/.test(rd('sw.js')));
{ const sel = (tokens.replace(/\/\*[\s\S]*?\*\//g, '').match(/[^{}]+(?=\{)/g) || []).map(x => x.trim()); ok('tokens.css has only :root and reduced-motion rules', sel.every(x => x === ':root' || x === '@media (prefers-reduced-motion: reduce)'), sel); }

// ---------- (ج) ratchet: العدّ بالمرات (لا بالقيم الفريدة) بعد توحيد الصيغة، ولا يُحسب ما كان داخل var(--...) ----------
const norm = v => v.trim().toLowerCase().replace(/\s+/g, ' ').replace(/(^|[^\d])0+\./g, '$1.');
const cnt = (text, re, pick) => { let n = 0, m; re.lastIndex = 0; while ((m = re.exec(text))) { if (!pick || pick(m)) n++; } return n; };
const px = (n, u) => u === 'px' ? +n : u === 'rem' || u === 'em' ? +n * 16 : NaN;
const cssSrc = rd('style.css').replace(/\/\*[\s\S]*?\*\//g, '');
const jsFiles = fs.readdirSync(root).filter(f => /\.js$/.test(f) && !/^(drugdb|seed|sw|rxprint)/.test(f) && !/min\.js$/.test(f));
const jsSrc = jsFiles.map(rd).join('\n');
const htmlSrc = ['admin.html', 'app.template.html', 'invoice.html.part', 'purchase.html.part'].map(rd).join('\n');
const small = (text, re) => cnt(text, re, m => px(m[1], m[2]) < 12);
const metrics = {
  hexColors: cnt(cssSrc, /#[0-9a-fA-F]{3,8}\b/g),
  fontSizeDecl: cnt(cssSrc, /font-size\s*:\s*[^;}]+/g, m => !/var\(--ds-/.test(m[0])),
  radiusDecl: cnt(cssSrc, /border-radius\s*:\s*[^;}]+/g, m => !/var\(--/.test(m[0])),
  shadowDecl: cnt(cssSrc, /box-shadow\s*:\s*[^;}]+/g, m => !/var\(--/.test(m[0])),
  important: cnt(cssSrc, /!important/g),
  zRaw: cnt(cssSrc, /z-index\s*:\s*-?\d{3,}/g),
  fontsBelow12: small(cssSrc, /font-size\s*:\s*([\d.]+)(px|rem|em)/g),
  jsHex: cnt(jsSrc, /#[0-9a-fA-F]{6}\b/g),
  inlineStyle: cnt(jsSrc + htmlSrc, /style\s*=\s*["'\\]|\.style\.cssText/g),
  inlineFontBelow12: small(jsSrc + htmlSrc, /font-size\s*:\s*([\d.]+)(px|rem|em)/g),
};
const bp = path.join(__dirname, 'design-baseline.json');
if (process.argv.includes('--init')) { fs.writeFileSync(bp, JSON.stringify(metrics, null, 1) + '\n'); console.log('baseline initialised', metrics); process.exit(0); }
ok('baseline file exists', fs.existsSync(bp));
const base = fs.existsSync(bp) ? JSON.parse(fs.readFileSync(bp, 'utf8')) : {};
Object.keys(metrics).forEach(k => ok(`ratchet ${k}: ${metrics[k]} <= ${base[k]}`, base[k] !== undefined && metrics[k] <= base[k]));
if (process.argv.includes('--update')) {
  const nb = {}; Object.keys(metrics).forEach(k => nb[k] = base[k] === undefined ? metrics[k] : Math.min(base[k], metrics[k]));
  fs.writeFileSync(bp, JSON.stringify(nb, null, 1) + '\n'); console.log('baseline lowered', nb);
}
console.log('fail=' + fail); process.exit(fail ? 1 : 0);

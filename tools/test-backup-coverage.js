// يفحص أن كل مفتاح تخزين محلي (diwan*) يكتبه التطبيق إما داخل النسخة الاحتياطية أو في قائمة الاستثناء المبرَّرة أدناه.
// عند إضافة ميزة تخزّن مفتاحاً جديداً يفشل هذا الاختبار حتى يُقرَّر: يُنسخ احتياطياً (BK_LOCAL_KEYS) أو يُستثنى بسبب.
const fs = require('fs'), path = require('path');
const dir = path.join(__dirname, '..');
const files = fs.readdirSync(dir).filter(f => f.endsWith('.js') && !/^(admin|pos|sw)\.js$/.test(f));
const src = {}; files.forEach(f => { src[f] = fs.readFileSync(path.join(dir, f), 'utf8'); });
const all = Object.values(src).join('\n');
const wl = new Set((all.match(/const BK_LOCAL_KEYS = \[([\s\S]*?)\];/)[1].match(/'([^']+)'/g) || []).map(x => x.slice(1, -1)));
const consts = {}; for (const m of all.matchAll(/\b([A-Z_][A-Z0-9_]*)\s*=\s*'(diwan[A-Za-z0-9_]*)'/g)) consts[m[1]] = m[2];
const used = new Set();
for (const m of all.matchAll(/(?:lsGet|lsPut|lsSet|lsJson|lsDel|getItem|setItem|removeItem)\(\s*'(diwan[A-Za-z0-9_]*)/g)) used.add(m[1]);
for (const m of all.matchAll(/(?:lsGet|lsPut|lsSet|lsJson|lsDel|getItem|setItem|removeItem)\(\s*([A-Z_][A-Z0-9_]*)\b/g)) if (consts[m[1]]) used.add(consts[m[1]]);
for (const m of all.matchAll(/\b(?:BILL_LS|PU_LS|LG_LS|AI_LS)\s*=\s*\{([^}]*)\}/g)) for (const k of m[1].matchAll(/'(diwan[A-Za-z0-9_]*)'/g)) used.add(k[1]);
// مفاتيح تُنسخ بحقول مهيكلة أخرى في الملف (ليست ضمن extras)
const STRUCT = { diwanDepts: 'departments', diwanDeptSubs: 'deptSubs', diwanSubCats: 'subCategories', diwanSubTypes: 'subTypes', diwanTaxLegacy: 'taxLegacy', diwanPricing: 'pricingCfg', diwanLowThreshold: 'lowStockThreshold', diwanAlertMonths: 'alertMonths', diwanFormCfg: 'formCfg', diwanLearn: 'learn', diwanScan: 'scan', diwanDoseRules: 'doseRules', diwanSuppliers: 'suppliers', diwanPurchasesLocal: 'purchases', diwanInvoicesLocal: 'invoices', diwanLedgerLocal: 'ledger', diwanTrashLocal: 'trash', diwanProducts: 'products', diwanInvoiceSeq: 'invoiceSettings', diwanInvoiceMeta: 'invoiceSettings', diwanInvoiceSig: 'invoiceSettings', diwanInvoiceStamp: 'invoiceSettings' };
// مستثناة عمداً (مع السبب)
const EXC = {
  secret: ['diwan_gh_token', 'diwanGeminiKey', 'diwanOaiKey'],   // مفاتيح سرية: لا تُكتب في ملف قد يُشارَك
  aiPrefs: ['diwanAiEngine', 'diwanAiWebSearch', 'diwanFbAiModel', 'diwanGeminiModel', 'diwanOaiBase', 'diwanOaiModel', 'diwanOaiProv'],   // مرتبطة بالمفاتيح السرية وبالجهاز
  cacheOrSync: ['diwanCnLoadedAt', 'diwanDocPublic', 'diwanLd_', 'diwanLd_inv', 'diwanFull_inv', 'diwanInvAt', 'diwanInvOwnAt', 'diwanInvCloud', 'diwanInvSent', 'diwanInvFix', 'diwanLastSync', 'diwanCfgAt', 'diwanPushedAt', 'diwanPushedOnce', 'diwanSalesCache', 'diwanSuFull', 'diwanSuFix947', 'diwanFlight_', 'diwanCap_', 'diwanClockOff', 'diwanRoleCache', 'diwanSess', 'diwanRecvClean', 'diwanRecvOnly', 'diwanInvNoOlder', 'diwanSearchMisses', 'diwanDeadSold', 'diwanNoStamp', 'diwanMovesOff'],   // ذاكرة مؤقتة وأختام مزامنة تُعاد بناؤها من السحابة
  deviceOnly: ['diwanCnAutoLog', 'diwanAutoBk2', 'diwanAutoBkOff', 'diwanLastAutoBackup', 'diwanLastFullBackup', 'diwanImgBk', 'diwanCloudBkErr', 'diwanBootLog', 'diwanLogLocal', 'diwanAlive', 'diwanBcNative', 'diwanBcNatBad', 'diwanNomedia', 'diwanInstallDismissed', 'diwanLanMode', 'diwanWaMode', 'diwanDevTag', 'diwanDhAiTried', 'diwanDocSeen', 'diwanFuSeen', 'diwanAbsSnooze', 'diwanClearQ', 'diwanUsage', 'diwanUsageBy', 'diwanBonus', 'diwanQuickEdit', 'diwanLgPaySeg', 'diwanPuOrd', 'diwanNative'],   // خاصة بالجهاز (إعدادات الطابعة وعنوانها) أو حالة عرض أو عدّادات
  drafts: ['diwanFormDraft', 'diwanInvDraft', 'diwanInvoiceDraft', 'diwanPurchDraft', 'diwanHeldBills', 'diwanPoSupplier', 'diwanNeedsPush'],   // مسودات وفواتير معلّقة مؤقتة
};
const exc = new Set(Object.values(EXC).flat());
const missing = [...used].filter(k => !wl.has(k) && !STRUCT[k] && !exc.has(k)).sort();
const wlOnly = [...wl].filter(k => !used.has(k));
console.log('used=' + used.size + ' inBackup=' + [...used].filter(k => wl.has(k)).length + ' structured=' + [...used].filter(k => STRUCT[k]).length + ' excluded=' + [...used].filter(k => exc.has(k)).length);
if (wlOnly.length) console.log('INFO whitelist keys not seen in code: ' + wlOnly.join(', '));
missing.forEach(k => console.log('FAIL مفتاح غير مغطى بالنسخة الاحتياطية: ' + k));
console.log('fail=' + missing.length); process.exit(missing.length ? 1 : 0);

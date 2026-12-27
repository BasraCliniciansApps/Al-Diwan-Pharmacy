// The states of the sales screen, set up in the REAL web page. Synthetic data only.
// Each state: {name, who, setup(page)}. See extract.js.
const P = (id, name, x) => ({ id, name, brand: 'SAMPLE', meta: '30 | Tablet', price: 5000, pricing: 'manual', inStock: true, barcode: '', barcodes: [], ...x });
const products = [
  P(1, 'FiSH baby Clean wipes Perfume Free', { barcodes: ['6291041500213'], brand: 'FiSH', meta: '80 | Wipes', price: 3000, pricing: 'free' }),
  P(2, 'Sample Retail 500mg', { price: 6000, subCount: 10, subType: 'شريط', subPrice: 750, subManual: false, sellPri: 'pack', pricing: 'free' }),
  P(3, 'Sample Two Dates Syrup', { meta: '100 ml | Syrup', price: 4500 }),
  P(4, 'Sample Expired Cream', { meta: '30 g | Cream', price: 2500 }),
  P(5, 'Sample Label Price 1g', { price: 7250, pricing: 'syndicate' }),
];
const stock = {
  1: { id: 1, qty: 18, loose: 0, counted: true, bt: { '2029_03': { q: 18, l: 0 } }, expiryDates: ['2029-03'], expiryDate: '2029-03' },
  2: { id: 2, qty: 3, loose: 4, counted: true, bt: { '2028_05': { q: 3, l: 4 } }, expiryDates: ['2028-05'], expiryDate: '2028-05' },
  3: { id: 3, qty: 5, loose: 0, counted: true, bt: { '2027_02': { q: 2, l: 0 }, '2028_09': { q: 3, l: 0 } }, expiryDates: ['2027-02', '2028-09'], expiryDate: '2027-02' },
  4: { id: 4, qty: 2, loose: 0, counted: true, bt: { '2026_03': { q: 2, l: 0 } }, expiryDates: ['2026-03'], expiryDate: '2026-03' },
  5: { id: 5, qty: 1, loose: 0, counted: false, bt: { '2028_01': { q: 1, l: 0 } }, expiryDates: ['2028-01'], expiryDate: '2028-01' },
};
const cost = { 1: { id: 1, costPrice: 2000 }, 2: { id: 2, costPrice: 4000 }, 3: { id: 3, costPrice: 3000 }, 4: { id: 4, costPrice: 1500 }, 5: { id: 5, costPrice: 5000 } };
const OWNER = { role: 'owner', name: 'المدير', perms: {} };
const SELLER = { role: 'staff', name: 'بائع', perms: { sell: true, stockView: true } };
const NOW = '2026-12-26T09:00:00Z';

// steps run in the page, after the data is in place and the screen is open
const add = (...ids) => ids.map(id => ['add', id]);
const states = [
  { name: 'empty', steps: [] },
  { name: 'one', steps: add(1) },
  { name: 'several', steps: add(1, 2, 3, 5) },
  { name: 'retail_part', steps: [['add', 2], ['unit', 2, 'part']] },
  { name: 'two_batches', steps: [['add', 3], ['qty', 3, 4]] },
  { name: 'short', steps: [['add', 1], ['qty', 1, 40]], keepToast: true },
  { name: 'expired_dialog', steps: add(4), keepToast: true },
  { name: 'held_open_first', steps: [['add', 1], ['held']] },
  { name: 'held_closed', steps: [['add', 1], ['hold'], ['add', 3], ['hold'], ['add', 2]] },
  { name: 'held_open', steps: [['add', 1], ['hold'], ['add', 3], ['hold'], ['add', 2], ['held']] },
  { name: 'search', steps: [['type', 'sample']] },
  { name: 'search_none', steps: [['type', 'zzzz']] },
  { name: 'auto_cam_on', steps: [['autocam']] },
  { name: 'disc_sheet', steps: [['add', 1], ['pill', 'disc']] },
  { name: 'disc_applied', steps: [['add', 1], ['add', 3], ['pill', 'disc'], ['chip', '10'], ['pill', 'disc']] },
  { name: 'credit_sheet', steps: [['add', 1], ['pill', 'cr']] },
  { name: 'credit_on', steps: [['add', 1], ['pill', 'cr'], ['crzero'], ['pill', 'cr']] },
  { name: 'calc_sheet', steps: [['add', 1], ['pill', 'calc']] },
  { name: 'calc_change', steps: [['add', 1], ['pill', 'calc'], ['note', 5000]] },
  { name: 'rounding_offered', steps: [['add', 2], ['add', 3]] },
  { name: 'rounding_applied', steps: [['add', 2], ['add', 3], ['round']] },
  { name: 'delete_dialog', steps: [['add', 1], ['del']], keepToast: true },
  { name: 'cancel_dialog', steps: [['add', 1], ['cancel']], keepToast: true },
  { name: 'empty_issue_toast', steps: [['issue']], keepToast: true },
  { name: 'info_dialog', steps: [['add', 1], ['issueprint']], keepToast: true },
  { name: 'credit_warn', steps: [['add', 1], ['pill', 'cr'], ['crzero'], ['pill', 'cr'], ['issue']], keepToast: true },
  { name: 'done', steps: [['add', 1], ['done']] },
  { name: 'held_drop_dialog', steps: [['add', 1], ['hold'], ['held'], ['drop']], keepToast: true },
  { name: 'menu', steps: [['add', 1], ['menu']] },
  { name: 'seller_one', who: SELLER, steps: add(1) },
  { name: 'seller_disc', who: SELLER, steps: [['add', 1], ['pill', 'disc']] },
  { name: 'offline', steps: add(1), offline: true },
  { name: 'alerts_badge', steps: add(1), alerts: 789 },
  { name: 'print_mode', steps: [['native'], ['add', 1], ['issueprint'], ['skip']], keepToast: true },
  { name: 'unknown_code', steps: [['type', '999999999'], ['enter']], keepToast: true },
  { name: 'batch_window', steps: [['add', 3], ['batch']], keepToast: true },
  { name: 'stock_window', steps: [['add', 3], ['stock']], keepToast: true },
  // an item never counted, in setup mode, with «طلب جرد المادة» on
  { name: 'count_button', steps: [['countmode'], ['add', 5]] },
  { name: 'dot_error', steps: add(1), dot: 'err' },
  { name: 'dot_busy', steps: add(1), dot: 'busy' },
  // the eye: the frame is compared; the receipt inside it is drawn by each side's printing module
  { name: 'preview', steps: [['add', 1], ['peek']], keepToast: true },
  { name: 'edit', steps: [['add', 1], ['add', 3], ['edit']] },
  { name: 'edit_data', steps: [['add', 1], ['edit'], ['fold']] },
  // the camera window: no camera in either harness, the picture stays dark
  { name: 'camera', steps: [['scan']], keepToast: true },
  { name: 'camera_read', steps: [['scan'], ['read', '6291041500213']], keepToast: true },
  { name: 'camera_unknown', steps: [['scan'], ['readunknown', '999999999']], keepToast: true },
  { name: 'missed_form', steps: [['type', 'zzzz'], ['miss', 'zzzz']], keepToast: true },
  // the keyboard takes 300 px: Android shortens the window for both
  { name: 'keyboard', steps: add(1, 2, 3), kb: 300 },
  { name: 'keyboard_search', steps: [['type', 'sample']], kb: 300 },
];

// The owner's phone (1080 px wide, DPR 2.625) and the two asked widths.
const sizes = [
  { id: 'w360', width: 360, height: 740, dpr: 3 },
  { id: 'w400', width: 400, height: 800, dpr: 2.7 },
  { id: 'w411', width: 411.43, height: 806, dpr: 2.625 },
];
module.exports = { products, stock, cost, OWNER, SELLER, NOW, states, sizes };

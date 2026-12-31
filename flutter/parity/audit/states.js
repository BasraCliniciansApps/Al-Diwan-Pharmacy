// The audit's states: how each is reached in the REAL web page. The app's side
// is in ../../audit/audit_test.dart, under the same names. `web` entries run in
// the page one after another; `scroll` is the selector scrolled to its end.
module.exports = [
  { name: 'login', login: true, web: [] },
  { name: 'home', web: [] },
  { name: 'home_bottom', web: ['window.scrollTo(0, 99999)'] },
  { name: 'home_seller', seller: true, web: [] },
  { name: 'stock', web: ["showView('stock')"] },
  { name: 'stock_search', web: ["showView('stock')", "const q = document.getElementById('searchInput'); q.value = 'sample'; q.dispatchEvent(new Event('input', { bubbles: true }))"] },
  { name: 'stock_sort', web: ["showView('stock')", 'openSortSheet()'] },
  { name: 'stock_filter', web: ["showView('stock')", 'openFilterSheet()'] },
  { name: 'item_owner', web: ["showView('stock')", 'openSheet(2)'] },
  { name: 'item_owner_bottom', web: ["showView('stock')", 'openSheet(2)'], scroll: true },
  { name: 'item_seller', seller: true, web: ["showView('stock')", 'openSheet(2)'] },
  { name: 'inspector', web: ["showView('scan')"] },
  { name: 'inspector_item', web: ["showView('scan')", 'scPick(3)'] },
  { name: 'calc', web: ['pcOpen()'] },
  { name: 'scanner', web: ['window.startBarcodeCamera = async () => {}; scanBarcodeToSearch()'] },
  { name: 'settings', web: ['openCategoryManager()'] },
  { name: 'print_settings', web: ["window.NAT = { is: true, printBill() {}, cfg: () => ({ conn: 'bt', paper: 80 }), setCfg() {} }", "showView('bill'); billTab('settings')"] },
  { name: 'issued', web: ["showView('bill')"] },
  { name: 'invoice', web: ["showView('bill')", "billOpenSaved('e2')"] },
  { name: 'edit_data', web: ["showView('bill')", "billOpenSaved('e2')", "quickEditInvoice()"] },
  { name: 'customers', web: ['cuOpen()'] },
  { name: 'customer', web: ['cuOpen()', 'cuDetail(0)'] },
  { name: 'customer_pay', web: ['cuOpen()', 'cuDetail(0)', 'cuPay()'] },
  { name: 'item_edit', web: ["showView('stock')", 'openFormModal(2)'] },
  { name: 'item_count', web: ["showView('stock')", 'openSheet(2)', 'openCountDialog(2)'] },
  { name: 'new_item', web: ["showView('stock')", 'openFormModal()'] },
  { name: 'new_item_bottom', web: ["showView('stock')", 'openFormModal()'], scroll: true },
  { name: 'pu_debt', web: ["showView('purch'); puTab('debt')"] },
  { name: 'pu_suppliers', web: ["showView('purch'); puTab('sup')"] },
  // the incoming section's «وارد جديد» (29/12/2026): the app has the section's
  // tabs at the bottom (Saad's one change), so gate.py moves the web's page up
  // by its strip of tabs. AT puts an element where the page's content begins.
  ...(() => {
    const go = "showView('purch'); puTab('new')";
    const at = (sel, y = 168.19) => `window.scrollBy(0, document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect().top - ${y})`;
    // the cards have a scroll of their own (52vh): SEL to its top
    const inner = sel => `{ const b = $b('puItems'); b.scrollTop += document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect().top - b.getBoundingClientRect().top; }`;
    const online = 'window.writesAllowed = () => true';
    const two = ["ptPick(1); $b('ptQty').value = 12; $b('ptBonus').value = 2; $b('ptCost').value = 2000; $b('ptExp').value = '0329'; ptCommit()",
      "ptPick(3); $b('ptQty').value = 5; ptCommit()"];
    const head = "$b('puSupplier').value = 'Sample Store'; $b('puNo').value = 'B-77'; puChanged()";
    const cards = "puSetView('cards')";
    const bottom = 'window.scrollTo(0, 99999)';
    return [
      { name: 'in_new', web: [go] },
      { name: 'in_new_bottom', web: [go, bottom] },
      { name: 'in_search', web: [go, "const q = $b('puSearch'); q.value = 'sample'; puSearchInput()", at('#puPane-new .bill-add')] },
      { name: 'in_search_none', web: [go, "const q = $b('puSearch'); q.value = 'zzz'; puSearchInput()", at('#puPane-new .bill-add')] },
      { name: 'in_pt_res', web: [go, "$b('ptName').value = 'sample'; ptNameInput()", at('#puViewBar')] },
      { name: 'in_pt_new', web: [go, "$b('ptName').value = 'Brand New 5mg'; ptNameInput(); ptNew()", at('#puViewBar')] },
      { name: 'in_table', web: [go, ...two, at('#puCount')] },
      { name: 'in_table_open', web: [go, ...two, 'ptToggle(0)', at('#puCount')] },
      { name: 'in_table_bottom', web: [go, ...two, bottom] },
      { name: 'in_ret', web: [go, ...two, 'ptRet(0)'] },
      { name: 'in_del', web: [go, ...two, 'puRemoveItem(1)'] },
      { name: 'in_cards', web: [go, ...two, cards, at('#puCount')] },
      { name: 'in_cards_empty', web: [go, cards, at('#puViewBar')] },
      { name: 'in_card_open', web: [go, ...two, cards, 'puToggle(0)', at('#puViewBar', 230), inner('#puItem-0')] },
      { name: 'in_card_price', web: [go, ...two, cards, 'puToggle(0)', at('#puViewBar', 230), inner('#puItem-0 .pu-xb-add')] },
      { name: 'in_card_retail', web: [go, cards, 'puAddProduct(2)', at('#puViewBar', 230), inner('#puItem-0 .pu-price')] },
      { name: 'in_card_batch', web: [go, ...two, cards, 'puToggle(0)', 'puXbAdd(0)', at('#puViewBar', 230), inner('#puItem-0 .pu-xb')] },
      { name: 'in_card_pct', web: [go, ...two, cards, 'puToggle(1)', "puPriceMode(1, 'percent'); puItemEdit(1, 'pmarkup', '25')", at('#puViewBar', 230), inner('#puItem-1 .pu-price')] },
      { name: 'in_totals', web: [go, ...two, head, 'puTotToggle(true)', "$b('puReturn').value = 1000; $b('puPaid').value = 5000; puChanged()", bottom] },
      { name: 'in_cash', web: [go, ...two, head, "$b('puCash').checked = true; puChanged()", 'puTotToggle(true)', bottom] },
      { name: 'in_clear', web: [go, ...two, 'puNew()'] },
      { name: 'in_save_nosup', web: [go, 'puSave()'] },
      { name: 'in_save_nono', web: [go, "$b('puSupplier').value = 'Sample Store'; puChanged()", 'puSave()'] },
      { name: 'in_save_none', web: [go, head, 'puSave()'] },
      { name: 'in_save_nocost', web: [go, online, head, "ptPick(4); $b('ptQty').value = 2; $b('ptExp').value = '0128'; ptCommit()", "puItemEdit(0, 'cost', '')", 'puSave()'] },
      { name: 'in_save_noexp', web: [go, online, head, ...two, 'puSave()'] },
      { name: 'in_save_dup', web: [go, online, "$b('puSupplier').value = 'Sample Store'; $b('puNo').value = 'A-101'; puChanged()", two[0], 'puSave()'] },
      { name: 'in_save_price', web: [go, online, head, two[0], "puSetView('cards'); puToggle(0); puItemEdit(0, 'pprice', '3500')", 'puSave()'] },
    ];
  })(),
  // the incoming section's «السجلات» tab (29/12/2026): the hub and «سجل الطلبيات»
  ...(() => {
    const hub = "showView('purch'); puTab('hub')", month = "showView('purch'); puTab('month')";
    const opts = "document.querySelector('#puPane-month details.lg-opts').open = true";
    return [
      { name: 'hb_hub', web: [hub] },
      { name: 'hb_hub_bottom', web: [hub, 'window.scrollTo(0, 99999)'] },
      { name: 'hb_month', web: [month] },
      { name: 'hb_month_opts', web: [month, opts] },
      { name: 'hb_month_bottom', web: [month, 'window.scrollTo(0, 99999)'] },
      { name: 'hb_month_nov', web: [month, "$b('puMonth').value = '2026-11'; $b('puMonth').dispatchEvent(new Event('input', { bubbles: true }))"] },
      { name: 'hb_month_group', web: [month, opts, "$b('puGroup').checked = true; renderPuMonth()"] },
      { name: 'hb_month_year', web: [month, opts, "$b('puPType').value = 'year'; $b('puPType').dispatchEvent(new Event('change', { bubbles: true }))"] },
      { name: 'hb_month_year_bottom', web: [month, "$b('puPType').value = 'year'; $b('puPType').dispatchEvent(new Event('change', { bubbles: true }))", 'window.scrollTo(0, 99999)'] },
      { name: 'hb_month_close', web: [month, "lgToggleClose('2026-12')"] },
      { name: 'hb_month_seq', web: [month, "lgSeqMove('stmt', 2)"] },
    ];
  })(),
  // «السجلات» → «المردود للمذاخر» (29/12/2026)
  ...(() => {
    const ret = "showView('purch'); puTab('ret')";
    const opts = "document.querySelector('#puPane-ret details.lg-opts').open = true";
    return [
      { name: 'rt_list', web: [ret] },
      { name: 'rt_opts', web: [ret, opts] },
      { name: 'rt_bottom', web: [ret, 'window.scrollTo(0, 99999)'] },
      { name: 'rt_pending', web: [ret, opts, "$b('lgret-st').value = 'pending'; lgRenderRet('ret')"] },
      { name: 'rt_month', web: [ret, opts, "$b('lgret-m').value = '2026-12'; lgRenderRet('ret')"] },
      { name: 'rt_none', web: [ret, opts, "$b('lgret-q').value = 'zzz'; lgRenderRet('ret')"] },
      { name: 'rt_open', web: [ret, "lgRetOpen('r3')"] },
      { name: 'rt_open_unrec', web: [ret, "lgRetOpen('r2')"] },
      { name: 'rt_open_done', web: [ret, "lgRetOpen('r1')"] },
      { name: 'rt_cn', web: [ret, "lgSetCn('r3')"] },
      { name: 'rt_cn_edit', web: [ret, "lgSetCn('r1')"] },
      { name: 'rt_deduct', web: [ret, "lgSetDeduct('r2')"] },
      { name: 'rt_edit', web: [ret, "lgEditRet('r1')"] },
      { name: 'rt_edit_items', web: [ret, "lgEditRet('r3')"] },
      { name: 'rt_del', web: [ret, "lgDelRet('r3')"] },
      { name: 'rt_del_plain', web: [ret, "lgDelRet('r1')"] },
      { name: 'rt_new', web: [ret, 'lgOpenReturn({})'] },
      { name: 'rt_new_list', web: [ret, "lgOpenReturn({ listId: 'pu000001' })"] },
      { name: 'rt_new_nosup', web: [ret, 'lgOpenReturn({})', 'lgrSave()'] },
      { name: 'rt_new_bottom', web: [ret, "lgOpenReturn({ listId: 'pu000001' })", "document.querySelector('#lgRet .lg-body').scrollTop = 99999"] },
      { name: 'rt_new_qty', web: [ret, "lgOpenReturn({ listId: 'pu000001' })", "const q = document.querySelector('#lgrLines .lg-line input'); q.value = '2'; q.dispatchEvent(new Event('input', { bubbles: true }))"] },
      { name: 'rt_new_bon', web: [ret, "lgOpenReturn({ listId: 'pu000001' })", 'lgrBonTog(0, true)'] },
      { name: 'rt_new_search', web: [ret, 'lgOpenReturn({})', "$b('lgrSearch').value = 'Sample'; lgrSearchInput()"] },
      { name: 'rt_new_closed', web: [ret, "lgOpenReturn({ listId: 'pu000003' })", "document.querySelector('#lgRet .lg-body').scrollTop = 99999"] },
      { name: 'rt_new_noamt', web: [ret, 'lgOpenReturn({})', "$b('lgrSup').value = 'Sample Store'; lgrSupChanged()", 'lgrSave()'] },
      { name: 'rt_new_over', web: [ret, "lgOpenReturn({ listId: 'pu000002' })", "const q = document.querySelector('#lgrLines .lg-line input'); q.value = '9'; q.dispatchEvent(new Event('input', { bubbles: true }))", 'lgrSave()'] },
      { name: 'rt_new_short', web: [ret, 'lgOpenReturn({})', "$b('lgrSup').value = 'Sample Store'; lgrSupChanged()", 'lgrAddProd(2)', "const q = document.querySelector('#lgrLines .lg-line input'); q.value = '5'; q.dispatchEvent(new Event('input', { bubbles: true }))", 'lgrSave()'] },
    ];
  })(),
  // «السجلات» → «المردود غير المقطوع» (29/12/2026)
  ...(() => {
    const un = "showView('purch'); puTab('unrec')";
    const opts = "document.querySelector('#puPane-unrec details.lg-opts').open = true";
    const year = y => `$b('lgunrec-y').value = '${y}'; $b('lgunrec-y').dispatchEvent(new Event('input', { bubbles: true }))`;
    return [
      { name: 'rt_un_list', web: [un] },
      { name: 'rt_un_opts', web: [un, opts] },
      { name: 'rt_un_bottom', web: [un, 'window.scrollTo(0, 99999)'] },
      { name: 'rt_un_year', web: [un, opts, year(2026)] },
      { name: 'rt_un_year_none', web: [un, opts, year(2025)] },
      { name: 'rt_un_none', web: [un, opts, "$b('lgunrec-q').value = 'zzz'; $b('lgunrec-q').dispatchEvent(new Event('input', { bubbles: true }))"] },
      { name: 'rt_un_sup', web: [un, opts, "$b('lgunrec-sup').value = 'Sample Store'; $b('lgunrec-sup').dispatchEvent(new Event('change', { bubbles: true }))"] },
      { name: 'rt_un_open', web: [un, "lgRetOpen('r2')"] },
    ];
  })(),
  // «السجلات» → «التسديد والحسابات» (29/12/2026): the receipts, the payments, the balances
  ...(() => {
    const pay = "showView('purch'); puTab('pay')";
    const seg = s => `lgPaySegSet('${s}')`;
    const opts = "document.querySelector('#puPane-pay details.lg-opts').open = true";
    const type = t => `$b('lgpType').value = '${t}'; $b('lgpType').dispatchEvent(new Event('change', { bubbles: true }))`;
    const month = m => `$b('lgpMonth').value = '${m}'; $b('lgpMonth').dispatchEvent(new Event('input', { bubbles: true }))`;
    const sup = n => `$b('lgpSup').value = '${n}'; $b('lgpSup').dispatchEvent(new Event('change', { bubbles: true }))`;
    const val = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('input', { bubbles: true }))`;
    const ok = "Swal.clickConfirm()";
    return [
      { name: 'py_recv', web: [pay, seg('recv')] },
      { name: 'py_recv_opts', web: [pay, seg('recv'), opts] },
      { name: 'py_recv_year', web: [pay, seg('recv'), opts, type('year')] },
      { name: 'py_recv_all', web: [pay, seg('recv'), type('all')] },
      { name: 'py_recv_none', web: [pay, seg('recv'), opts, month('2026-10')] },
      { name: 'py_sup', web: [pay, seg('sup')] },
      { name: 'py_sup_opts', web: [pay, seg('sup'), opts] },
      { name: 'py_sup_nov', web: [pay, seg('sup'), opts, month('2026-11')] },
      { name: 'py_sup_filter', web: [pay, seg('sup'), opts, type('all'), sup('Sample Store')] },
      { name: 'py_bal', web: [pay, seg('bal')] },
      { name: 'py_bal_bottom', web: [pay, seg('bal'), 'window.scrollTo(0, 99999)'] },
      { name: 'py_open_recv', web: [pay, seg('recv'), "lgPayOpen('v1')"] },
      { name: 'py_open_sup', web: [pay, seg('sup'), "lgPayOpen('y2')"] },
      { name: 'py_form_recv', web: [pay, seg('recv'), 'lgPayAdd()'] },
      { name: 'py_form_recv_none', web: [pay, seg('recv'), 'lgPayAdd()', ok, '0'] },
      { name: 'py_form_sup', web: [pay, seg('sup'), 'lgPayAdd()'] },
      { name: 'py_form_sup_calc', web: [pay, seg('sup'), 'lgPayAdd()', val('swPG', '98000'), val('swPP', '2')] },
      { name: 'py_form_sup_nosup', web: [pay, seg('sup'), 'lgPayAdd()', ok, '0'] },
      { name: 'py_form_edit', web: [pay, seg('sup'), "lgPayForm('pay', lgAll.find(x => x.id === 'y2'))"] },
      { name: 'py_del', web: [pay, seg('sup'), "lgPayDel('y2')"] },
    ];
  })(),
  // «البونص» (30/12/2026): the free items from the lists, the representatives' gifts and the imported ones
  ...(() => {
    const go = "showView('purch'); puTab('bonus')";
    const opts = "document.querySelector('#puPane-bonus details.lg-opts').open = true";
    const type = t => `$b('lgbType').value = '${t}'; $b('lgbType').dispatchEvent(new Event('change', { bubbles: true }))`;
    const month = m => `$b('lgbMonth').value = '${m}'; $b('lgbMonth').dispatchEvent(new Event('input', { bubbles: true }))`;
    const sup = n => `$b('lgbSup').value = '${n}'; $b('lgbSup').dispatchEvent(new Event('change', { bubbles: true }))`;
    const val = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('input', { bubbles: true }))`;
    return [
      { name: 'bn_list', web: [go] },
      { name: 'bn_bottom', web: [go, 'window.scrollTo(0, 99999)'] },
      { name: 'bn_opts', web: [go, opts] },
      { name: 'bn_year', web: [go, opts, type('year')] },
      { name: 'bn_all', web: [go, type('all')] },
      { name: 'bn_all_bottom', web: [go, type('all'), 'window.scrollTo(0, 99999)'] },
      { name: 'bn_sup', web: [go, opts, sup('Sample Store')] },
      { name: 'bn_none', web: [go, opts, month('2026-10')] },
      { name: 'bn_line', web: [go, "lgBonusLine('pu000001', 0)"] },
      { name: 'bn_line_bo', web: [go, "lgBonusLine('pu000007', 0)"] },
      { name: 'bn_line_del', web: [go, "lgBonusLine('pu000007', 0)", 'Swal.clickDeny()', '0'] },
      { name: 'bn_req_new', web: [go, 'lgBreqAdd()'] },
      { name: 'bn_req_pick', web: [go, 'lgBreqAdd()', val('swQN', 'Sample Retail 500mg'), val('swQQ', '3')] },
      { name: 'bn_req_unknown', web: [go, 'lgBreqAdd()', val('swQN', 'Unknown Item')] },
      { name: 'bn_req_none', web: [go, 'lgBreqAdd()', 'Swal.clickConfirm()', '0'] },
      { name: 'bn_req_edit', web: [go, "lgBreqAdd('q1')"] },
      { name: 'bn_req_del', web: [go, "lgBreqAdd('q1')", 'Swal.clickDeny()', '0'] },
      { name: 'bn_imp_del', web: [go, 'lgBreqDelImported()'] },
    ];
  })(),
  // «سجل ربط البونص» (30/12/2026): the imported bonus and the lists it came with
  ...(() => {
    const go = "showView('purch'); puTab('blink')";
    const opts = "document.querySelector('#puPane-blink details.lg-opts').open = true";
    const sel = (id, v) => `$b('${id}').value = '${v}'; $b('${id}').dispatchEvent(new Event('change', { bubbles: true }))`;
    const val = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('input', { bubbles: true }))`;
    return [
      { name: 'bl_list', web: [go] },
      { name: 'bl_opts', web: [go, opts] },
      { name: 'bl_linked', web: [go, opts, sel('blSt', 'linked')] },
      { name: 'bl_all', web: [go, sel('blSt', 'all')] },
      { name: 'bl_all_bottom', web: [go, sel('blSt', 'all'), 'window.scrollTo(0, 99999)'] },
      { name: 'bl_sup', web: [go, opts, sel('blSt', 'all'), sel('blSup', 'Sample Store')] },
      { name: 'bl_search', web: [go, opts, val('blQ', 'old')] },
      { name: 'bl_none', web: [go, opts, val('blQ', 'zzz')] },
      { name: 'bl_link', web: [go, "blLink('m2')"] },
      // (no state for the list's search: on the web «.dw-text label { display:
      // flex !important }» keeps every list shown, whatever is typed; the app filters)
      { name: 'bl_link_none', web: [go, "blLink('m2')", 'Swal.clickConfirm()', '0'] },
      { name: 'bl_link_rep', web: [go, "blLink('m2')", 'blMode(2)'] },
      { name: 'bl_link_rep_none', web: [go, "blLink('m2')", 'blMode(2)', 'Swal.clickConfirm()', '0'] },
      { name: 'bl_change', web: [go, sel('blSt', 'all'), "blLink('m3')"] },
      { name: 'bl_unlink', web: [go, sel('blSt', 'all'), "blUnlink('m3')"] },
      { name: 'bl_del', web: [go, "blDel('m2')"] },
    ];
  })(),
  // «سجل توحيد الوارد» (30/12/2026): the incoming lists' items by name, made
  // one under an item of the stock or a new name (with unifyLists, data.js)
  ...(() => {
    const go = "showView('purch'); puTab('unify')";
    const opts = "document.querySelector('#puPane-unify details.lg-opts').open = true";
    const sel = (id, v) => `$b('${id}').value = '${v}'; $b('${id}').dispatchEvent(new Event('change', { bubbles: true }))`;
    const val = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('input', { bubbles: true }))`;
    const tick = i => `document.querySelectorAll('#un-list .un-row input')[${i}].click()`;
    const two = [go, tick(1), tick(2)];
    return [
      { name: 'un_list', web: [go] },
      { name: 'un_opts', web: [go, opts] },
      { name: 'un_done', web: [go, opts, sel('unSt', 'done')] },
      { name: 'un_all', web: [go, sel('unSt', 'all')] },
      { name: 'un_all_bottom', web: [go, sel('unSt', 'all'), 'window.scrollTo(0, 99999)'] },
      { name: 'un_search', web: [go, opts, val('unQ', 'gsk')] },
      { name: 'un_none', web: [go, opts, val('unQ', 'zzz')] },
      { name: 'un_sel', web: two },
      { name: 'un_sel_bottom', web: [...two, 'window.scrollTo(0, 99999)'] },
      { name: 'un_selall', web: [go, 'unSelAll()'] },
      { name: 'un_apply', web: [...two, 'unApply()'] },
      { name: 'un_apply_find', web: [...two, 'unApply()', val('unS', 'sample')] },
      { name: 'un_apply_pick', web: [...two, 'unApply()', val('unS', 'sample'), "document.querySelector('input[name=unPick]').click()"] },
      { name: 'un_apply_nores', web: [...two, 'unApply()', val('unS', 'zzzq')] },
      { name: 'un_apply_none', web: [...two, 'unApply()', 'Swal.clickConfirm()', '0'] },
      { name: 'un_apply_new', web: [...two, 'unApply()', 'unMode(2)'] },
      { name: 'un_apply_new_none', web: [...two, 'unApply()', 'unMode(2)', val('unN', ''), 'Swal.clickConfirm()', '0'] },
    ];
  })(),
  // «المستحقات» (30/12/2026): what each supplier is still owed, by its lists,
  // with «تسديد» for one list and «تسديد للمذخر» for all its lists
  ...(() => {
    const go = "showView('purch'); puTab('debt')";
    return [
      { name: 'dt_list', web: [go] },
      // no «dt_bottom»: the six lists fit on the phone's screen, nothing to scroll
      { name: 'dt_pay', web: [go, "document.querySelector('#puDebtList .bill-card .bill-pay').click()"] },
      { name: 'dt_pay_sup', web: [go, "document.querySelector('#puDebtList .pu-group-h .bill-pay').click()"] },
      { name: 'dt_open', web: [go, "document.querySelector('#puDebtList .bill-card-main').click()"] },
    ];
  })(),
  // «المذاخر»: the suppliers' cards, the add and edit dialogs, the close question
  // and the purchase prices of one item
  ...(() => {
    const go = "showView('purch'); puTab('sup')";
    const card = "document.querySelector('#puSupList2 .bill-card .bill-tb-btn').click()";
    return [
      { name: 'pl_empty', web: ["showView('purch'); puTab('pull')"] },
      { name: 'pl_brand', web: ["showView('purch'); puTab('pull')", "const s = document.getElementById('pullBrand'); s.selectedIndex = 1; pullBrandChange()"] },
      { name: 'pl_items', web: ["showView('purch'); puTab('pull')", "const s = document.getElementById('pullBrand'); s.selectedIndex = 1; pullBrandChange()", 'pullToggleList()'] },
      { name: 'pl_report', web: ["showView('purch'); puTab('pull')", "const s = document.getElementById('pullBrand'); s.selectedIndex = 1; pullBrandChange()", 'pullShow()'] },
      { name: 'sp_list', web: [go] },
      // no «sp_bottom»: the page fits on the phone's screen, nothing to scroll
      { name: 'sp_add', web: [go, "puEditSupplier('')"] },
      { name: 'sp_add_none', web: [go, "puEditSupplier('')", 'Swal.clickConfirm()'] },
      { name: 'sp_edit', web: [go, card] },
      { name: 'sp_close', web: [go, card, 'Swal.clickDeny()'] },
      { name: 'sp_backfill', web: ["showView('purch'); puTab('sup')", 'puBackfill()'] },
      { name: 'sp_cmp', web: [go, "const i = document.getElementById('puCmpSearch'); i.value = 'sample'; puCmpInput()"] },
      { name: 'sp_cmp_show', web: [go, "const i = document.getElementById('puCmpSearch'); i.value = 'sample'; puCmpInput()", "document.querySelector('#puCmpResults > *').click()"] },
    ];
  })(),
  // «الملخص المالي» (30/12/2026): the year's orders, receipts, write-offs and
  // transfers, the profit by stocktake and from the invoices (with xferLedger
  // and expLedger, data.js)
  ...(() => {
    const go = "showView('purch'); puTab('sum')";
    const opts = "document.querySelector('#puPane-sum details.lg-opts').open = true";
    const pick = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('change', { bubbles: true }))`;
    return [
      { name: 'sm_list', web: [go] },
      { name: 'sm_mid', web: [go, 'window.scrollTo(0, 900)'] },
      { name: 'sm_bottom', web: [go, 'window.scrollTo(0, 99999)'] },
      { name: 'sm_opts', web: [go, opts] },
      { name: 'sm_opts_bottom', web: [go, opts, "document.querySelector('#lgsSet').scrollIntoView({ block: 'end' })"] },
      { name: 'sm_year', web: [go, opts, pick('lgsYear', '2025')] },
      // the year's own settings (v1279, v1280: finLedger): the margin taken from 2025, the
      // opening from 2025's stocktake; 2025 itself; the stocktake kept from the stock now
      { name: 'sm_fin_opts', web: [go, opts] },
      { name: 'sm_fin_bottom', web: [go, 'window.scrollTo(0, 99999)'] },
      { name: 'sm_fin_year', web: [go, opts, pick('lgsYear', '2025')] },
      { name: 'sm_fin_commit', web: [go, opts, "document.querySelector('#lgsSet .lg-commit button').click()"] },
      { name: 'sm_view_off', web: [go, "lgSumViewSet('unrec', false)", "lgSumViewSet('bonus', false)", "lgSumViewSet('act', false)"] },
    ];
  })(),
  // «المنتهي والتالف» (30/12/2026): expired and damaged items written off
  // (with expLedger, data.js)
  ...(() => {
    const go = "showView('purch'); puTab('exp')";
    const opts = "document.querySelector('#puPane-exp details.lg-opts').open = true";
    const sel = (id, v) => `$b('${id}').value = '${v}'; $b('${id}').dispatchEvent(new Event('change', { bubbles: true }))`;
    const val = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('input', { bubbles: true }))`;
    const sheet = "{ const b = document.querySelector('#lgX .lg-body'); b.scrollTop = b.scrollHeight; }";
    return [
      { name: 'ex_list', web: [go] },
      { name: 'ex_opts', web: [go, opts] },
      { name: 'ex_year', web: [go, opts, sel('lgeType', 'year')] },
      { name: 'ex_all', web: [go, sel('lgeType', 'all')] },
      { name: 'ex_all_bottom', web: [go, sel('lgeType', 'all'), 'window.scrollTo(0, 99999)'] },
      { name: 'ex_why', web: [go, opts, sel('lgeWhy', 'كسر')] },
      { name: 'ex_none', web: [go, opts, val('lgeMonth', '2026-10')] },
      { name: 'ex_open', web: [go, "lgExpOpen('e2')"] },
      { name: 'ex_del', web: [go, "lgDelEvent('e1')"] },
      { name: 'ex_del_nostock', web: [go, "lgDelEvent('e2')"] },
      { name: 'ex_new', web: [go, "lgxOpen('exp', {})"] },
      { name: 'ex_new_exp', web: [go, "lgxOpen('exp', {})", 'lgxAddProd(4)'] },
      { name: 'ex_new_line', web: [go, "lgxOpen('exp', {})", 'lgxAddProd(4)', 'lgxAddProd(3)'] },
      { name: 'ex_new_line_bottom', web: [go, "lgxOpen('exp', {})", 'lgxAddProd(4)', 'lgxAddProd(3)', sheet] },
      { name: 'ex_new_search', web: [go, "lgxOpen('exp', {})", val('lgxSearch', 'sample')] },
      { name: 'ex_new_none', web: [go, "lgxOpen('exp', {})", 'lgxSave()'] },
      { name: 'ex_edit', web: [go, "lgxOpen('exp', { edit: 'e2' })"] },
      { name: 'ex_edit_bottom', web: [go, "lgxOpen('exp', { edit: 'e2' })", sheet] },
    ];
  })(),
  // «المناقلة بين الصيدليات» (30/12/2026): transfers and payments with other
  // pharmacies (with xferLedger, data.js)
  ...(() => {
    const go = "showView('purch'); puTab('xfer')";
    const opts = "document.querySelector('#puPane-xfer details.lg-opts').open = true";
    const sel = (id, v) => `$b('${id}').value = '${v}'; $b('${id}').dispatchEvent(new Event('change', { bubbles: true }))`;
    const val = (id, v) => `const x = document.getElementById('${id}'); x.value = '${v}'; x.dispatchEvent(new Event('input', { bubbles: true }))`;
    const sheet = "{ const b = document.querySelector('#lgX .lg-body'); b.scrollTop = b.scrollHeight; }";
    return [
      { name: 'xf_list', web: [go] },
      { name: 'xf_opts', web: [go, opts] },
      { name: 'xf_year', web: [go, opts, sel('lgfType', 'year')] },
      { name: 'xf_all', web: [go, sel('lgfType', 'all')] },
      { name: 'xf_all_bottom', web: [go, sel('lgfType', 'all'), 'window.scrollTo(0, 99999)'] },
      { name: 'xf_ph', web: [go, opts, sel('lgxfSel', 'صيدلية النور')] },
      { name: 'xf_none', web: [go, opts, val('lgfMonth', '2026-10')] },
      { name: 'xf_open', web: [go, "lgXferOpen('x2')"] },
      { name: 'xf_open_pay', web: [go, "lgXferOpen('p1')"] },
      { name: 'xf_del', web: [go, "lgDelEvent('x1')"] },
      { name: 'xf_del_pay', web: [go, "lgDelEvent('p1')"] },
      { name: 'xf_pharm', web: [go, 'lgAddPharmacy()'] },
      { name: 'xf_pharm_none', web: [go, 'lgAddPharmacy()', 'Swal.clickConfirm()', '0'] },
      { name: 'xf_pay', web: [go, 'lgXpayForm()'] },
      { name: 'xf_pay_none', web: [go, 'lgXpayForm()', 'Swal.clickConfirm()', '0'] },
      { name: 'xf_new', web: [go, "lgxOpen('xfer', { pharmacy: '' })"] },
      { name: 'xf_new_line', web: [go, "lgxOpen('xfer', { pharmacy: '' })", 'lgxAddProd(2)', 'lgxAddProd(3)'] },
      { name: 'xf_new_line_bottom', web: [go, "lgxOpen('xfer', { pharmacy: '' })", 'lgxAddProd(2)', 'lgxAddProd(3)', sheet] },
      { name: 'xf_new_search', web: [go, "lgxOpen('xfer', { pharmacy: '' })", val('lgxSearch', 'sample')] },
      { name: 'xf_new_none', web: [go, "lgxOpen('xfer', { pharmacy: '' })", 'lgxSave()'] },
    ];
  })(),
  // «قائمة بونص (إدخال كامل)» (30/12/2026): «وارد جديد» as a gift list (puGiftNew);
  // the cards (the quick table is hidden for a gift on the web)
  ...(() => {
    const go = "showView('purch'); puTab('new')";
    const at = (sel, y = 168.19) => `window.scrollBy(0, document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect().top - ${y})`;
    const inner = sel => `{ const b = $b('puItems'); b.scrollTop += document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect().top - b.getBoundingClientRect().top; }`;
    const online = 'window.writesAllowed = () => true';
    const cards = "puSetView('cards')";
    const gift = [go, cards, 'puGiftNew()'];
    const add2 = ['puAddProduct(1)', 'puAddProduct(3)'];
    const sup = "$b('puSupplier').value = 'مندوب تجريبي'; puChanged()";
    const two = ["ptPick(1); $b('ptQty').value = 12; $b('ptBonus').value = 2; $b('ptCost').value = 2000; $b('ptExp').value = '0329'; ptCommit()",
      "ptPick(3); $b('ptQty').value = 5; ptCommit()"];
    const bottom = 'window.scrollTo(0, 99999)';
    const edit = [go, cards, "puEdit('pu000008')"];
    return [
      { name: 'gf_new', web: [...gift] },
      { name: 'gf_new_bottom', web: [...gift, bottom] },
      { name: 'gf_items', web: [...gift, ...add2, at('#puCount')] },
      { name: 'gf_card_open', web: [...gift, ...add2, 'puToggle(0)', at('#puGiftBar', 230), inner('#puItem-0')] },
      { name: 'gf_card_price', web: [...gift, ...add2, at('#puGiftBar', 230), inner('#puItem-1 .pu-price')] },
      { name: 'gf_card_retail', web: [...gift, 'puAddProduct(2)', at('#puGiftBar', 230), inner('#puItem-0 .pu-price')] },
      { name: 'gf_bottom', web: [...gift, ...add2, bottom] },
      { name: 'gf_save_nosup', web: [...gift, 'puSave()'] },
      { name: 'gf_save_none', web: [...gift, sup, 'puSave()'] },
      { name: 'gf_save_noexp', web: [...gift, online, sup, ...add2, 'puSave()'] },
      { name: 'gf_save_price', web: [...gift, online, sup, 'puAddProduct(1)', "puItemEdit(0, 'expiry', '2029-03'); puItemEdit(0, 'pprice', '3500')", 'puSave()'] },
      { name: 'gf_to_normal', web: [...gift, ...add2, 'puGiftToNormal()'] },
      { name: 'gf_start_ask', web: [go, ...two, 'puGiftNew()'] },
      { name: 'gf_edit', web: [...edit] },
      { name: 'gf_edit_bottom', web: [...edit, bottom] },
      { name: 'gf_edit_del', web: [...edit, 'puGiftCancel()'] },
      { name: 'gf_edit_cancel', web: [...edit, 'puCancelEdit()'] },
    ];
  })(),
  // the incoming section's «الفواتير» tab (29/12/2026): moved up by the strip of
  // tabs as «وارد جديد» is
  ...(() => {
    const go = "showView('purch'); puTab('log')";
    const at = (sel, y = 168.19) => `window.scrollBy(0, document.querySelector(${JSON.stringify(sel)}).getBoundingClientRect().top - ${y})`;
    const find = q => `$b('puLogSearch').value = ${JSON.stringify(q)}; renderPuLog()`;
    const online = 'window.writesAllowed = () => true';
    return [
      { name: 'lg_list', web: [go] },
      { name: 'lg_list_bottom', web: [go, 'window.scrollTo(0, 99999)'] },
      { name: 'lg_all', web: [go, "$b('puLogMonth').value = ''; renderPuLog()"] },
      { name: 'lg_nov', web: [go, "$b('puLogMonth').value = '2026-11'; renderPuLog()"] },
      { name: 'lg_search', web: [go, find('A-102')] },
      { name: 'lg_search_item', web: [go, find('syrup')] },
      { name: 'lg_none', web: [go, find('zzz')] },
      { name: 'lg_sel', web: [go, 'puSelStart()'] },
      { name: 'lg_sel_one', web: [go, 'puSelStart()', "puSelToggle('pu000001')"] },
      { name: 'lg_sel_all', web: [go, 'puSelStart()', 'puSelAllShown()', at('#puLogList')] },
      { name: 'lg_sel_out', web: [go, 'puSelStart()', "puSelToggle('pu000001')", "puSelOut('csv')"] },
      { name: 'lg_open', web: [go, "puOpen('pu000001')"] },
      { name: 'lg_open_bottom', web: [go, "puOpen('pu000001')", "document.querySelector('.swal2-container').scrollTop = 99999"] },
      { name: 'lg_open_more', web: [go, "puOpen('pu000006')"] },
      { name: 'lg_open_cancelled', web: [go, "puOpen('pu000004')"] },
      { name: 'lg_seq', web: [go, "puSeqEdit('pu000001')"] },
      { name: 'lg_return', web: [go, "puSetReturn('pu000001')"] },
      { name: 'lg_pay', web: [go, "puPay('pu000001')"] },
      { name: 'lg_pay_none', web: [go, "puPay('pu000005')"] },
      { name: 'lg_cancel', web: [go, "puCancel('pu000001')"] },
      { name: 'lg_delete', web: [go, online, "puDeletePermanently('pu000004')"] },
      { name: 'lg_apply', web: [go, "puApplyDialog('pu000006')"] },
      // «تعديل الفاتورة»: the list in «وارد جديد», to be saved over itself
      { name: 'lg_edit', web: [go, "puEdit('pu000006')"] },
      { name: 'lg_edit_bottom', web: [go, "puEdit('pu000006')", 'window.scrollTo(0, 99999)'] },
      { name: 'lg_edit_cancel', web: [go, "puEdit('pu000006')", 'puCancelEdit()'] },
    ];
  })(),
  // «استيراد فاتورة المذخر» (31/12/2026): the sheet of «وارد جديد»'s import button,
  // and the full page that reviews what was read. The reader is stubbed (NAT.ocr
  // answers the synthetic words of data.js) and a picture is «chosen» from the
  // gallery as impui.js's own file input would give it.
  ...(() => {
    const D = require('./data.js');
    const go = "showView('purch'); puTab('new')";
    const sup = "$b('puSupplier').value = 'Sample Store'; puChanged()";
    const mem = `puSuppliers.find(s => s.name === 'Sample Store').impMap = ${JSON.stringify(D.impMap)}`;
    const read = words => `(() => { window.NAT = Object.assign(window.NAT || {}, { ocrOk: () => true, ocr: () => Promise.resolve({ words: ${JSON.stringify(words)} }) });
      const c = document.createElement('canvas'); c.width = 8; c.height = 8;
      c.toBlob(b => { const f = new File([b], 'inv.png', { type: 'image/png' }), ce = document.createElement;
        document.createElement = function (t) { const e = ce.apply(document, arguments); if (String(t).toLowerCase() === 'input') { document.createElement = ce; e.click = () => { const dt = new DataTransfer(); dt.items.add(f); e.files = dt.files; e.onchange(); }; } return e; };
        impOpen(); document.querySelector('#impOv [data-src=gal]').click(); }); })()`;
    const review = [go, sup, mem, read(D.impWords), '0'];
    const act = (cls, a) => `document.querySelector('#impList .imp-row.${cls} [data-act=${a}]').click()`;
    const ready = "for (let i = 0; i < 5; i++) { const b = document.querySelector('#impList .imp-row.imp-y [data-act=ok]'); if (!b) break; b.click(); }";
    return [
      { name: 'im_sheet', web: [go, sup, 'impOpen()'] },
      { name: 'im_nosup', web: [go, 'impOpen()'] },
      { name: 'im_none', web: [go, sup, read(D.impNone), '0'] },
      { name: 'im_review', web: [...review] },
      { name: 'im_review_bottom', web: [...review, "$b('impList').scrollTop = 99999"] },
      { name: 'im_ready', web: [...review, ready, act('imp-r', 'skip'), "$b('impList').scrollTop = 99999"] },
      { name: 'im_close', web: [...review, "document.querySelector('#impOv .imp-hd [data-act=close]').click()"] },
      { name: 'im_pick', web: [...review, act('imp-r', 'pick')] },
      { name: 'im_pick_search', web: [...review, act('imp-r', 'pick'), "const q = $b('impQ'); q.value = 'sample'; q.dispatchEvent(new Event('input', { bubbles: true }))"] },
    ];
  })(),
  // المخزن (31/12/2026): the list page, its sort and filter sheets, the chips
  // of the active filters, the empty states and the card's quick −/+.
  ...(() => {
    const go = "showView('stock')";
    const q = v => `const q = document.getElementById('searchInput'); q.value = '${v}'; q.dispatchEvent(new Event('input', { bubbles: true }))`;
    const dd = k => `openFilterSheet(); toggleDD('${k}')`;
    return [
      { name: 'st_list', web: [go] },
      { name: 'st_bottom', web: [go, 'window.scrollTo(0, 99999)'] },
      { name: 'st_seller', seller: true, web: [go] },
      { name: 'st_search', web: [go, q('sample')] },
      { name: 'st_search_none', web: [go, q('zzzz')] },
      { name: 'st_sort', web: [go, 'openSortSheet()'] },
      { name: 'st_sort_on', web: [go, "setStockSort('priceHigh')", 'openSortSheet()'] },
      { name: 'st_sorted', web: [go, "setStockSort('priceHigh')"] },
      { name: 'st_filter', web: [go, 'openFilterSheet()'] },
      { name: 'st_filter_form', web: [go, dd('form')] },
      { name: 'st_filter_tree', web: [go, dd('tree')] },
      { name: 'st_filter_brand', web: [go, dd('brand')] },
      { name: 'st_filter_on', web: [go, 'openFilterSheet()', 'toggleInStockFilter()', "toggleDD('form')", "toggleFilter('form', 'Tablet')"] },
      { name: 'st_filter_seller', seller: true, web: [go, 'openFilterSheet()'] },
      { name: 'st_chips', web: [go, "filInStock = true; filForms.add('Tablet'); filBrands.add('SAMPLE'); renderAll()"] },
      { name: 'st_filter_none', web: [go, "filForms.add('كريم (Cream)'); filBrands.add('SAMPLE'); renderAll()"] },
      // the save itself is the app's own (a guarded write): the web's waits 900 ms
      { name: 'st_qty', web: [go, 'window.flushQty = async () => {}', 'quickQty(5, 1)', 'quickQty(5, 1)', 'quickQty(4, -1)'] },
    ];
  })(),
  // بطاقة المادة (31/12/2026): the item's sheet, its count dialog, delete,
  // merge and picture dialogs.
  ...(() => {
    const go = "showView('stock')";
    const sh = id => [go, `openSheet(${id})`];
    return [
      { name: 'it_owner', web: sh(2) },
      { name: 'it_bottom', web: [...sh(2), "document.getElementById('bottomSheet').scrollTop = 99999"] },
      { name: 'it_dates', web: sh(3) },
      { name: 'it_expired', web: sh(4) },
      { name: 'it_label', web: sh(5) },
      { name: 'it_plain', web: sh(1) },
      { name: 'it_pricing', web: [...sh(2), "document.querySelector('#bottomSheet details.pcd').open = true", "document.getElementById('bottomSheet').scrollTop = 99999"] },
      { name: 'it_seller', seller: true, web: sh(2) },
      { name: 'it_count', web: [...sh(2), 'openCountDialog(2)'] },
      { name: 'it_count_plain', web: [...sh(3), 'openCountDialog(3)'] },
      { name: 'it_del', web: [...sh(2), 'deleteItem(2)'] },
      { name: 'it_merge', web: [...sh(2), 'catMergeStart(2)'] },
      { name: 'it_merge_search', web: [...sh(2), 'catMergeStart(2)', "const q = document.getElementById('catMgSearch'); q.value = 'sample'; q.dispatchEvent(new Event('input', { bubbles: true }))"] },
      { name: 'it_merge_confirm', web: [...sh(2), 'catMergeStart(2)', 'catMergeConfirm(3)'] },
      { name: 'it_img', web: [...sh(2), 'sheetImgTap(2)'] },
    ];
  })(),
  // تعديل الصنف (31/12/2026): the item's full form, top to bottom
  ...(() => {
    const ed = id => ["showView('stock')", `openFormModal(${id})`];
    // the form's own scroller, else the page
    const at = f => `{ const m = document.getElementById('formModal'); const sc = [m, ...m.querySelectorAll('*')].find(e => e.scrollHeight > e.clientHeight + 20 && /auto|scroll/.test(getComputedStyle(e).overflowY)); if (sc) sc.scrollTop = ${f}; else window.scrollTo(0, ${f}); }`;
    return [
      { name: 'ie_top', web: ed(2) },
      { name: 'ie_s1', web: [...ed(2), at(700)] },
      { name: 'ie_s2', web: [...ed(2), at(1400)] },
      { name: 'ie_s3', web: [...ed(2), at(2100)] },
      { name: 'ie_s4', web: [...ed(2), at(2800)] },
      { name: 'ie_bottom', web: [...ed(2), at(99999)] },
      { name: 'ie_plain', web: ed(1) },
      { name: 'ie_chip', web: [...ed(2), "document.getElementById('fBarcode').value = '6291041500220'; addFormBarcode()"] },
    ];
  })(),
  { name: 'unsynced', web: ["showView('bill'); billTab('sync')"] },
  // step C, batch 1: the invoices page's other tabs and dialogs, the header tools
  { name: 'bill_search', web: ["showView('bill')", "const q = document.getElementById('billListSearch'); q.value = 'retail'; renderIssuedList()"] },
  { name: 'bill_none', web: ["showView('bill')", "const q = document.getElementById('billListSearch'); q.value = 'zzz'; renderIssuedList()"] },
  { name: 'bill_bottom', web: ["showView('bill')", 'window.scrollTo(0, 99999)'] },
  { name: 'bill_delete', web: ["showView('bill')", "deleteInvoicePermanently('e3')"] },
  { name: 'bill_prev_empty', web: ["showView('bill'); billTab('prev')"] },
  { name: 'bill_cancelled', web: ["showView('bill')", "billOpenSaved('e3')"] },
  { name: 'bill_print_ask', web: ["window.NAT = { is: true, printBill() {}, cfg: () => ({ conn: 'bt', paper: 80 }), setCfg() {} }", "showView('bill')", "billOpenSaved('e2')", 'prevAsk()'] },
  { name: 'bill_sync_item', web: ["showView('bill')", "billAll[0].syncIssue = { kind: 'deduct', code: 'unavailable', ents: [1] }; billTab('sync')"] },
  { name: 'bill_debt', web: ["showView('bill'); billTab('debt')"] },
  { name: 'bill_pay', web: ["showView('bill'); billTab('debt')", "payDebt('e2')"] },
  { name: 'bill_reports', web: ["showView('bill'); billTab('reports'); setReportRange('month')"] },
  { name: 'bill_reports_bottom', web: ["showView('bill'); billTab('reports'); setReportRange('month')", 'window.scrollTo(0, 99999)'] },
  { name: 'bill_reports_empty', web: ["showView('bill'); billTab('reports'); setReportRange('today')"] },
  { name: 'bill_settings_open', web: ["window.NAT = { is: true, printBill() {}, cfg: () => ({ conn: 'bt', paper: 80 }), setCfg() {} }", "showView('bill'); billTab('settings')", "document.querySelectorAll('#billPane-settings details').forEach(d => d.open = true)"] },
  { name: 'head_search', web: ["showView('bill')", 'hdSearch()'] },
  { name: 'head_search_results', web: ["showView('bill')", 'hdSearch()', "const q = document.getElementById('hsIn'); q.value = 'sample'; q.dispatchEvent(new Event('input', { bubbles: true }))"] },
  { name: 'head_menu', web: ["showView('bill')", 'hdMore()'] },
];

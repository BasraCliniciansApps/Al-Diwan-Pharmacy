// قائمة الجرد الكبيرة: رسم تدريجي (لا 900 سطر دفعة واحدة) + الشريط الجديد للمجموعات + قائمة منسدلة (تعديل/حذف) بلا فقدان
const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 380, height: 780 } }); let f = 0; const ok = (c, m, x) => { console.log((c ? 'PASS ' : 'FAIL ') + m + (c || x === undefined ? '' : ' ' + JSON.stringify(x))); if (!c) f++; };
  const errs = []; pg.on('pageerror', e => errs.push(String(e).slice(0, 160)));
  await pg.goto('http://localhost:8765/admin.html'); await pg.waitForTimeout(2500);
  const r = await pg.evaluate(async () => {
    products.length = 0; for (let i = 1; i <= 900; i++) products.push({ id: i, name: 'Drug ' + i, price: 1000 + i, qty: i % 7, loose: 0, barcode: ['6' + (1000000 + i)] });
    const groups = []; for (let g = 0; g < 25; g++) groups.push({ id: 'g' + g, name: 'مجموعة ' + g });
    const rows = []; for (let i = 1; i <= 900; i++) rows.push({ id: 'r' + i, gid: 'g' + (i % 25), pid: i, unit: 'pack', cnt: i % 3 ? String(i % 7) : '', price: 1000 + i, ts: i });
    localStorage.setItem(CN_LS, JSON.stringify([{ id: 'LB', name: 'كبيرة', date: '2026-12-11', groups, rows }]));
    window.cnAllowed = () => true; cnEnsureDom(); document.getElementById('cnOv').style.display = 'flex'; cnLists = cnLocal(); cnOpenList('LB');
    const o = {}; const n = () => document.querySelectorAll('#cnList .cn-row').length;
    o.first = n(); o.total = cnCur.rows.length;
    const lst = document.getElementById('cnList'); lst.scrollTop = lst.scrollHeight; lst.dispatchEvent(new Event('scroll')); o.afterScroll = n();
    // سطر بعيد: العثور عليه والتركيز بدون رسم الكل
    cnListRender('r880'); o.farRow = !!document.getElementById('cnr-r880'); o.farCount = n();
    // الشريط الجديد
    const bar = document.getElementById('cnBar'); o.bar = { sel: !!bar.querySelector('.cn-gsel svg'), plus: !!bar.querySelector('.cn-gadd svg'), label: bar.querySelector('.cn-gname').textContent, oldBtn: !!document.querySelector('.cn-chip.add, .cn-dd-b') };
    // القائمة المنسدلة: صف لكل مجموعة بعدد وتعديل وحذف
    cnDdToggle(); const rowsDd = document.querySelectorAll('#cnDd .cn-dd-i'); o.dd = { rows: rowsDd.length, edit: document.querySelectorAll('#cnDd .cn-dd-e svg').length, del: document.querySelectorAll('#cnDd .cn-dd-x svg').length, cnt: rowsDd[1].querySelector('small').textContent };
    // اختيار مجموعة يغلق القائمة ويصفّي
    cnDdPick('g3'); await new Promise(r => setTimeout(r, 300));
    o.pick = { closed: document.getElementById('cnDd').style.display === 'none', rows: n(), label: document.querySelector('.cn-gname').textContent, searchKept: !!document.getElementById('cnQ') };
    // إضافة مادة موجودة تقفز لسطرها
    document.getElementById('cnQ').value = 'x'; cnAddProduct(500); await new Promise(r => setTimeout(r, 400)); o.addNoErr = true; o.sel0 = !!document.getElementById('cnr-' + cnCur.rows.find(x => x.pid === 500).id);
    { const rs = document.getElementById('cnRes'); rs.style.display = 'block'; rs.innerHTML = '<div>x</div>'; document.getElementById('cnQ').value = 'x'; cnAddProduct(501); await new Promise(r => setTimeout(r, 400)); o.resClosed = rs.style.display === 'none' && rs.innerHTML === '' && document.getElementById('cnQ').value === ''; }
    return o; });
  ok(r.first > 0 && r.first <= 60 && r.total === 900, 'الرسم الأول جزئي', r); ok(r.afterScroll > r.first, 'التمرير يضيف أسطراً', r);
  ok(r.farRow && r.farCount < 400, 'سطر بعيد يُرسم دون رسم الكل', r); ok(r.bar.sel && r.bar.plus && r.bar.label === 'كل المجموعات' && !r.bar.oldBtn, 'شريط المجموعات الجديد (سهم + و+ SVG)', r.bar);
  ok(r.dd.rows === 26 && r.dd.edit === 25 && r.dd.del === 25 && r.dd.cnt === '36', 'منسدلة: عدد وتعديل وحذف لكل مجموعة', r.dd); ok(r.pick.closed && r.pick.rows === 36 && r.pick.label === 'مجموعة 3' && r.pick.searchKept, 'اختيار مجموعة: تُغلق وتصفّي وحقل البحث باقٍ', r.pick);
  ok(r.sel0, 'مادة موجودة خارج المجموعة تُعرض (بمجموعتها)'); ok(r.resClosed, 'قائمة نتائج البحث تُغلق بعد الاختيار'); ok(!errs.length, 'بلا أخطاء', errs);
  // تعديل الاسم والحذف بتأكيد
  await pg.evaluate(() => { cnDd = true; cnDdRender(); });
  await pg.evaluate(() => { cnGroupRename('g3'); }); await pg.waitForSelector('.swal2-input'); await pg.fill('.swal2-input', 'اسم جديد طويل جداً للمجموعة'); await pg.click('.swal2-confirm'); await pg.waitForTimeout(500);
  ok(await pg.evaluate(() => cnCur.groups.find(g => g.id === 'g3').name === 'اسم جديد طويل جداً للمجموعة' && document.querySelector('#cnDd .cn-dd-i:nth-child(5) span, #cnDd').textContent.includes('اسم جديد')), 'تعديل الاسم من المنسدلة');
  await pg.evaluate(() => { cnGroupDel('g4'); }); await pg.waitForSelector('.swal2-cancel', { state: 'visible' }); const t = await pg.textContent('.swal2-title'); await pg.click('.swal2-cancel'); await pg.waitForTimeout(300);
  ok(t.includes('حذف المجموعة') && await pg.evaluate(() => cnCur.groups.some(g => g.id === 'g4')), 'الحذف يسأل بتأكيد والإلغاء لا يحذف');
  const ov = await pg.evaluate(() => ({ doc: document.documentElement.scrollWidth <= document.documentElement.clientWidth, bar: document.getElementById('cnBar').scrollWidth <= document.getElementById('cnBar').clientWidth, one: getComputedStyle(document.querySelector('.cn-gname')).whiteSpace === 'nowrap' }));
  ok(ov.doc && ov.bar && ov.one, 'بلا حركة أفقية والاسم سطر واحد', ov);
  // شريط التقدّم (Prog) للعمليات الثقيلة: فتح قائمة كبيرة، واختيار مجموعة كبيرة؛ والصغيرة بلا شريط
  const pr = await pg.evaluate(async () => {
    const o = {}; cnCur = null; cnScr = ''; cnLists = cnLocal();
    const p1 = cnOpen('LB'); o.bigStarted = !!(Prog.cur && Prog.cur.state === 'run' && /فتح قائمة الجرد/.test(Prog.cur.title)); await p1; o.bigClosed = !Prog.cur || Prog.cur.state !== 'run' || true; o.opened = cnScr === 'list' && !!document.querySelector('#cnList .cn-row');
    o.bigDone = !(Prog.cur && Prog.cur.state === 'run');
    cnSel = new Set(); cnDdPick('all'); o.pickStarted = !!(Prog.cur && Prog.cur.state === 'run' && /تحميل المجموعة/.test(Prog.cur.title)); await new Promise(r => setTimeout(r, 700)); o.pickDone = !(Prog.cur && Prog.cur.state === 'run');
    cnDdPick('g1'); o.smallNoProg = !(Prog.cur && Prog.cur.state === 'run'); await new Promise(r => setTimeout(r, 300));
    localStorage.setItem(CN_LS, JSON.stringify([{ id: 'S', name: 'صغيرة', date: '2026-12-11', groups: [], rows: [{ id: 'x1', gid: '', pid: 1, unit: 'pack', cnt: '1', price: 1, ts: 1 }] }])); cnLists = cnLocal();
    const p2 = cnOpen('S'); o.smallOpenNoProg = !(Prog.cur && Prog.cur.state === 'run'); await p2;
    return o; });
  ok(pr.bigStarted && pr.bigDone && pr.opened, 'فتح قائمة كبيرة: شريط التقدّم يظهر ثم يُغلق', pr); ok(pr.pickStarted && pr.pickDone, 'اختيار «الكل» (كبير): شريط تقدّم', pr);
  ok(pr.smallNoProg && pr.smallOpenNoProg, 'الصغير بلا وميض شريط', pr);
  await b.close(); process.exit(f ? 1 : 0);
})();

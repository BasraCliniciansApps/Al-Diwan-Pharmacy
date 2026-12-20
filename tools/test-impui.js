// اختبار واجهة الاستيراد من الطرف للطرف: PDF رقمي ← مراجعة ← إضافة إلى الوارد ← ذاكرة المذخر
const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:390,height:800}});const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(1500);
await p.evaluate(()=>{
 document.getElementById('loginModal').style.display='none';userRole='owner';
 products.push({id:7001,name:'Amikacin 500mg/2ml',subCount:1,qty:5},{id:7002,name:'Sorafine Cremogel Zeta',qty:2},{id:7003,name:'CRESTOR 10mg',qty:1});
 saveProductsDelta=async()=>true; puPriceReview=async()=>new Map();
 pu=emptyPurchase(); showView('purch'); puTab('new'); puInitNew(); document.getElementById('puSupplier').value='سيادة'; puReadFields();
 window.__saved=[]; puSaveSupplierRec=async s=>{__saved.push(JSON.parse(JSON.stringify(s)));puSuppliers=puSuppliers.filter(x=>x.id!==s.id);puSuppliers.push(s)};
 puSuppliers.push({id:'s1',name:'سيادة',phone:''});
 impOpen();});
const [fc]=await Promise.all([p.waitForEvent('filechooser'),p.click('[data-src="pdf"]')]);
await fc.setFiles('/tmp/inv1.pdf');
await p.waitForSelector('#impList .imp-row',{timeout:15000});
const st=await p.$$eval('#impList .imp-row',a=>a.map(r=>r.className.replace('imp-row ','')+'|'+r.querySelector('.imp-pn').textContent));
console.log(st.join('\n'));
// تحديد الصفراء/الحمراء
const rowsInfo=await p.$$eval('#impList .imp-row',a=>a.map(r=>r.className));
for(let i=0;i<rowsInfo.length;i++){ if(rowsInfo[i].split(' ').includes('imp-y')) await p.click(`.imp-row[data-i="${i}"] [data-act="ok"]`); }
const redIdx=rowsInfo.findIndex(c=>c.split(' ').includes('imp-r')); if(redIdx>=0) await p.click(`.imp-row[data-i="${redIdx}"] [data-act="skip"]`);
// تاريخ سريع
const exps=await p.$$('#impList [data-f="exp"]');
await exps[0].fill('');await exps[0].type('1228');
const f1=await p.evaluate(()=>document.activeElement&&document.activeElement.getAttribute('data-f')+':'+document.activeElement.closest('.imp-row').dataset.i);
console.log('focus after 1228 ->',f1);
console.log((await p.$$eval('#impList .imp-row',a=>a.map(r=>r.className))).join(','));const foot=await p.textContent('#impFoot'); console.log('foot:',foot.replace(/\s+/g,' '));
await p.screenshot({path:'/tmp/imp1.png'});
await p.click('[data-act="apply"]'); await p.waitForTimeout(500);
const R=await p.evaluate(()=>({items:pu.items.map(i=>[i.pid,i.qty,i.bonus,i.cost,i.expiry]),saved:__saved.map(s=>Object.keys(s.impMap||{}).length)}));
console.log(JSON.stringify(R));
const ok=!errs.length && R.items.length>=3 && R.items.find(i=>i[0]===7001)[2]===3 && R.items.find(i=>i[0]===7001)[4]==='2028-12';
console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

// تقرير الأطباء في «المطلوبة»: تجميع حسب الطبيب والمادة + حقل الطبيب في نموذج التسجيل
const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(1500);
const R=await p.evaluate(async()=>{
 document.getElementById('loginModal').style.display='none';userRole='owner';
 const d=todayLocalISO();
 fmAll=[{id:'a',item:'Methergin tablet',alt:'none',qty:1,date:d,dr:'أحمد  علي',rx:true},{id:'b',item:'Methergin tablet',alt:'none',qty:2,date:d,dr:'أحمد علي'},{id:'c',item:'Duphaston',alt:'none',qty:1,date:d,dr:'سارة'},{id:'d',item:'Methergin tablet',alt:'none',qty:1,date:d}];
 fmPer=30; const g=fmDrGroups(); const html=fmDrHtml(); const names=fmDrNames();
 fmQuick(null,''); await new Promise(r=>setTimeout(r,500)); const hasField=!!document.getElementById('fmDr'); const opts=document.querySelectorAll('#fmDrList option').length; Swal.close();
 return {g:g.map(x=>[x.name,x.n,x.qty,x.list.map(i=>i.name+'x'+i.n).join('|')]),names,hasField,opts,htmlHas:html.includes('د. أحمد')};
});
console.log(JSON.stringify(R));
const ok=!errs.length&&R.g.length===2&&R.g[0][1]===2&&R.g[0][2]===3&&R.hasField&&R.opts===2&&R.htmlHas;
console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

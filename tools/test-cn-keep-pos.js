// تحويل مادة إلى «مجرودة» من بطاقة التعديل: تبقى في موقعها بقائمة الجرد (لا تنتقل لآخرها) إلا إذا اختير موضع آخر
const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(2000);
const r=await p.evaluate(async()=>{document.getElementById('loginModal').style.display='none';userRole='owner';
 const mk=(id,c)=>({id,name:'P'+id,qty:3,loose:0,counted:c,price:1000});
 const ps=[mk(9001,true),mk(9002,false),mk(9003,true)];ps.forEach(x=>products.push(x));
 const row=(i,pid)=>({id:'r'+i,gid:'',pid,unit:'pack',cnt:pid===9002?'':'3',sq:3,price:'1000',ts:1000+i});
 const l={id:'cK',name:'K',apply:false,rows:[row(1,9001),row(2,9002),row(3,9003)],groups:[]};cnLists=[l];
 const ord=()=>cnProdOrder(l,'').join(',');
 const o={before:ord()};
 cnFm={pid:9002,list:'cK',group:'',ref:null,below:true,dirty:true,had:true,counted:true,cp:'',cu:''};await cnFormApply(1);o.after=ord();
 cnFm={pid:9002,list:'cK',group:'',ref:null,below:true,dirty:true,had:true,counted:true,cp:'',cu:'',posSet:true};await cnFormApply(1);o.moved=ord();
 return o});
console.log(JSON.stringify(r));
const ok=r.before==='9001,9002,9003'&&r.after==='9001,9002,9003'&&r.moved==='9001,9003,9002'&&!errs.length;console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

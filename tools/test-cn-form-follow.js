const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(1500);
const r=await p.evaluate(()=>{document.getElementById('loginModal').style.display='none';userRole='owner';
const pr={id:991,name:'ZZ',qty:2,loose:0,counted:true,price:1000};products.push(pr);
const l={id:'cT',name:'T',apply:true,rows:[{id:'r1',gid:'',pid:991,unit:'pack',cnt:'2',sq:2,price:'1000'}],groups:[]};cnLists=[l];
document.body.insertAdjacentHTML('beforeend','<div id="fCnBox"></div><div id="fs-cnt"></div>');
pr.qty=1; cnFormLoad(pr);
const shown=(document.getElementById('fCnP')||{}).value, stored=l.rows[0].cnt;
// قائمة غير معتمدة: عدد مختلف عن النظام يبقى ثابتاً
const l2={id:'cU',name:'U',apply:false,rows:[{id:'r2',gid:'',pid:991,unit:'pack',cnt:'5',sq:2,price:'1000'}],groups:[]};cnLists=[l2];pr.qty=1;cnFormLoad(pr);
return {shown,stored,fixed:(document.getElementById('fCnP')||{}).value}});
console.log(JSON.stringify(r));
const ok=r.shown==='1'&&r.stored==='2'&&r.fixed==='5'&&!errs.length;console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

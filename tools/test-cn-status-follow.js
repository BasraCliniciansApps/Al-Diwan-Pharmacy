const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(1500);
const r=await p.evaluate(()=>{document.getElementById('loginModal').style.display='none';userRole='owner';
const pr={id:992,name:'ZZ2',qty:10,loose:0,counted:true,price:1000};products.push(pr);
const l={id:'cV',name:'V',apply:true,rows:[{id:'r1',gid:'',pid:992,unit:'pack',cnt:'10',sq:10,price:'1000'}],groups:[]};cnLists=[l];
const a=cnStatus(l).cur; pr.qty=7; const b=cnStatus(l).cur;
const l2={id:'cW',name:'W',apply:false,rows:[{id:'r2',gid:'',pid:992,unit:'pack',cnt:'9',sq:10,price:'1000'}],groups:[]};cnLists=[l2];const c=cnStatus(l2).cur;
return {a,b,c,cnt:l.rows[0].cnt}});
console.log(JSON.stringify(r));const ok=r.a===10000&&r.b===7000&&r.c===9000&&r.cnt==='7'&&!errs.length;console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

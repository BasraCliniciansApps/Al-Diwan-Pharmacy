const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(1500);
await p.evaluate(()=>{document.getElementById('loginModal').style.display='none';userRole='owner';
products.push({id:981,name:'AAA',qty:1,counted:true,price:1},{id:982,name:'BBB',qty:1,counted:true,price:1});
const l={id:'cT',name:'T',apply:true,groups:[],rows:[{id:'k1',gid:'',pid:981,unit:'pack',cnt:'1',price:'1'}],trash:[{id:'t1',gid:'',pid:982,unit:'pack',cnt:'1',price:'1',_at:2},{id:'t2',gid:'',pid:982,unit:'part',cnt:'1',price:'1',_at:2},{id:'t3',gid:'',pid:983,nm:'CCC',unit:'pack',cnt:'',price:'1',_at:1}]};
cnListRender=()=>{};cnLists=[l];cnCur=l;window.__l=l;cnRestoreRows();});
await p.waitForSelector('.swal2-popup');
const title=await p.textContent('.swal2-title'), n=await p.$$eval('input[data-pid]',a=>a.length);
await p.evaluate(()=>{document.querySelector('input[data-pid="983"]').checked=false});
await p.click('.swal2-confirm');await p.waitForTimeout(300);
const r=await p.evaluate(()=>({rows:__l.rows.map(r=>r.pid+r.unit),trash:__l.trash.map(t=>t.pid)}));
console.log(title,n,JSON.stringify(r));
const ok=n===2&&title.includes('2')&&r.rows.join()==='981pack,982pack,982part'&&r.trash.join()==='983'&&!errs.length;console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

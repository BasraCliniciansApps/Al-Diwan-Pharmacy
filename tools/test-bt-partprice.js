const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
await p.goto('http://localhost:8765/admin.html');await p.waitForTimeout(1500);
const r=await p.evaluate(()=>{
 const m={price:13500,subCount:20,subPrice:1000,subManual:13500}, a={price:13500,subCount:20,subPrice:750,subManual:false}, l={price:13500,subCount:20,subPrice:1000};
 return [btPartPrice(m,13250),btPartPrice(a,13250),btPartPrice(a,13750),btPartPrice(l,13250),btPartPrice(m,0)];});
console.log(JSON.stringify(r));
const ok=r.join()==='1000,750,750,1000,1000'&&!errs.length;console.log(ok?'PASS':'FAIL',errs.join('|'));process.exit(ok?0:1)})()

const { chromium } = require('playwright');
(async () => { const b = await chromium.launch(), pg = await b.newPage(); let fail = 0;
  await pg.addInitScript(() => {
    window.__calls = [];
    const rec = n => async o => { window.__calls.push(n); return n === 'isConnected' ? { state: false } : {}; };
    const TP = {}; ['connect', 'isConnected', 'begin', 'limitWidth', 'align', 'image', 'write', 'feedCutPaper', 'disconnect'].forEach(m => TP[m] = rec(m));
    const DU = { list: async () => ({ devices: [] }), print: async () => { window.__calls.push('usbPrint'); } };
    window.Capacitor = { isNativePlatform: () => true, Plugins: { CapacitorThermalPrinter: TP, DiwanUsb: DU }, registerPlugin: () => null, getPlatform: () => 'android' };
  });
  await pg.goto('http://localhost:8765/admin.html', { waitUntil: 'domcontentloaded' }); await pg.waitForTimeout(4500);
  const r = await pg.evaluate(async () => {
    const out = {}; const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    out.is = !!(window.NAT && NAT.is);
    NAT.setCfg({ conn: 'bt', printer: 'AA:BB', autoDisc: undefined }); window.__calls.length = 0;
    await NAT.printPngs([png], { width: 384 }); out.on = window.__calls.slice();
    NAT.setCfg({ autoDisc: false }); window.__calls.length = 0; await NAT.printPngs([png], { width: 384 }); out.off = window.__calls.slice();
    NAT.setCfg({ autoDisc: true }); window.__calls.length = 0; try { await NAT.printPngs([png], { width: 384, h: null }); } catch (e) {} out.on2 = window.__calls.slice();
    return out; });
  const ok1 = r.is && r.on[r.on.length - 1] === 'disconnect' && r.on.includes('write');
  const ok2 = r.is && !r.off.includes('disconnect') && r.off.includes('write');
  if (!ok1) fail++; if (!ok2) fail++;
  console.log((ok1 ? 'ok ' : 'FAIL ') + 'disconnect after print: ' + JSON.stringify(r.on)); console.log((ok2 ? 'ok ' : 'FAIL ') + 'setting off: ' + JSON.stringify(r.off));
  console.log('fail=' + fail); await b.close(); process.exit(fail ? 1 : 0); })();

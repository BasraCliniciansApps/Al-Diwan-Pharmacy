// The sale sounds, rendered from the web's own posBeep (pos.js): the code is
// read from the file and run on an OfflineAudioContext, so the oscillators and
// the gain envelope are the web's, not a copy of them.
//   node flutter/tool/gen_sounds.js          writes assets/sounds/
//   node flutter/tool/gen_sounds.js --check  fails if the files differ from a
//                                            fresh render (1 step of 16 bits)
const fs = require('fs'), path = require('path');
const { chromium } = require('playwright');

const RATE = 48000; // the usual rate of an Android AudioContext
const root = path.resolve(__dirname, '../..'), out = path.join(__dirname, '../assets/sounds');
const src = fs.readFileSync(path.join(root, 'pos.js'), 'utf8');
const from = src.indexOf('const POS_SND'), to = src.indexOf('function posScanDup');
if (from < 0 || to < from) throw new Error('posBeep not found in pos.js');
const code = src.slice(from, src.lastIndexOf('\n//', to));

const wav = pcm => {
  const b = Buffer.alloc(44 + pcm.length * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + pcm.length * 2, 4); b.write('WAVEfmt ', 8);
  b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22);
  b.writeUInt32LE(RATE, 24); b.writeUInt32LE(RATE * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34);
  b.write('data', 36); b.writeUInt32LE(pcm.length * 2, 40);
  pcm.forEach((v, i) => b.writeInt16LE(v, 44 + i * 2));
  return b;
};

(async () => {
  const check = process.argv.includes('--check');
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const sounds = await page.evaluate(async ({ code, RATE }) => {
    const all = {};
    const kinds = new Function(code + '\nreturn Object.keys(POS_SND);')();
    for (const kind of kinds) {
      let vibrate = null, ctx = null;
      const T = new Function(code + '\nreturn POS_SND;')()[kind];
      // every oscillator stops 20 ms after its pulse
      const length = Math.round(RATE * (Math.max(...T.p.map(([, ms, at]) => at + ms)) + 20) / 1000);
      const context = function () {
        ctx = new OfflineAudioContext(1, length, RATE);
        Object.defineProperty(ctx, 'state', { get: () => 'running' });
        return ctx;
      };
      Object.defineProperty(navigator, 'vibrate', { configurable: true, value: v => { vibrate = [].concat(v); return true; } });
      const posBeep = new Function('window', 'navigator', code + '\nreturn posBeep;')({ AudioContext: context }, navigator);
      posBeep(kind);
      if (!ctx || !vibrate) throw new Error('posBeep did not play ' + kind);
      const data = (await ctx.startRendering()).getChannelData(0);
      all[kind] = { pulses: T.p, vibrate, pcm: Array.from(data, v => Math.max(-32768, Math.min(32767, Math.round(v * 32767)))) };
    }
    return all;
  }, { code, RATE });
  await browser.close();

  const info = { rate: RATE, sounds: {} };
  let bad = 0;
  for (const [kind, s] of Object.entries(sounds)) {
    info.sounds[kind] = { pulses: s.pulses, vibrate: s.vibrate, samples: s.pcm.length };
    const file = path.join(out, kind + '.wav'), fresh = wav(s.pcm);
    if (!check) { fs.writeFileSync(file, fresh); }
    const have = fs.readFileSync(file);
    let worst = have.length === fresh.length && have.subarray(0, 44).equals(fresh.subarray(0, 44)) ? 0 : Infinity;
    for (let i = 44; worst !== Infinity && i < have.length; i += 2) worst = Math.max(worst, Math.abs(have.readInt16LE(i) - fresh.readInt16LE(i)));
    const peak = Math.max(...s.pcm.map(Math.abs)) / 32767;
    console.log(`${kind}: ${s.pcm.length} samples, peak ${peak.toFixed(3)}, vibrate [${s.vibrate}], largest difference from the file ${worst}`);
    if (worst > 1) bad++;
  }
  const json = JSON.stringify(info) + '\n', jsonFile = path.join(out, 'sounds.json');
  if (!check) fs.writeFileSync(jsonFile, json);
  else if (fs.readFileSync(jsonFile, 'utf8') !== json) { console.error('sounds.json differs from pos.js'); bad++; }
  if (bad) { console.error('the sale sounds no longer match pos.js'); process.exit(1); }
})();

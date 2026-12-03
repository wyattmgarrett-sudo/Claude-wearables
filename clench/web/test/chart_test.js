// Headless test for signal-chart.html: fake Bluetooth band, real packet bytes.
// Run:  (cd clench/web && python3 -m http.server 8801 &)  then  node test/chart_test.js
const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch({ args: ['--no-sandbox'] });
  const p = await b.newPage({ viewport: { width: 1200, height: 900 } });
  const errors = []; p.on('pageerror', e => errors.push(e.message)); p.on('console', m => m.type() === 'error' && errors.push(m.text()));
  await p.addInitScript(() => {
    const mk = () => Object.assign(new EventTarget(), { value: null, writes: [],
      async startNotifications() {}, async writeValueWithoutResponse(v) { this.writes.push(Array.from(v)); },
      async readValue() { return this.value; } });
    const chars = {}; ['event', 'signal', 'control', 'status'].forEach(k => chars['6e7b100' + { event: 2, signal: 3, control: 4, status: 5 }[k] + '-4a2c-4d1e-9c3b-2f1a5d8e7c10'] = mk());
    const stat = new DataView(new Uint8Array([0, 1, 0x06, 0xFF, 1, 30, 0, 4, 0]).buffer); // right band, calibrated + sensor ok
    chars['6e7b1005-4a2c-4d1e-9c3b-2f1a5d8e7c10'].value = stat;
    window.__fake = chars;
    navigator.bluetooth = { requestDevice: async () => ({ name: 'Clench-R', addEventListener() {}, gatt: { connect: async () => ({ getPrimaryService: async () => ({ getCharacteristic: async u => chars[u] }) }) } }) };
  });
  await p.goto('http://localhost:8801/signal-chart.html');
  await p.click('#connect'); await p.waitForFunction(() => window.__chart.channels.length === 1);
  const result = await p.evaluate(async () => {
    const f = window.__fake, ch = window.__chart.channels[0];
    const fire = (c, bytes) => { const e = new Event('characteristicvaluechanged'); Object.defineProperty(e, 'target', { value: { value: new DataView(new Uint8Array(bytes).buffer) } }); c.dispatchEvent(e); };
    // 3 s of rest then a double clench worth of signal, 20 samples per packet, with one dropped packet
    let seq = 0, t = 0;
    const le = v => [v & 255, v >> 8];
    for (let k = 0; k < 150; k++) {
      if (k === 100) seq++;                         // simulate a dropped packet
      const s = []; for (let i = 0; i < 20; i++) { t++; const burst = (t > 1200 && t < 1350) || (t > 1450 && t < 1600); s.push(Math.round(2048 + (Math.random() - 0.5) * (burst ? 400 : 10))); }
      const bytes = [...le(seq++), 20, 0]; s.forEach(v => bytes.push(...le(v)));
      fire(f['6e7b1003-4a2c-4d1e-9c3b-2f1a5d8e7c10'], bytes);
    }
    fire(f['6e7b1002-4a2c-4d1e-9c3b-2f1a5d8e7c10'], [0, 1, 7, 2, ...le(1250), ...le(300)]);
    document.querySelector('[data-a=stream]').click();
    document.querySelector('[data-a=rest]').click();
    document.querySelector('[data-b="1"]').click();
    document.querySelector('[data-a=timing]').click();
    await new Promise(r => setTimeout(r, 300));
    return { side: ch.status.side, packets: ch.packets, drops: ch.drops, events: ch.events.length, count: ch.count,
             writes: f['6e7b1004-4a2c-4d1e-9c3b-2f1a5d8e7c10'].writes, info: ch.infoEl.textContent };
  });
  console.log(JSON.stringify(result));
  const ok = result.side === 1 && result.packets === 150 && result.drops === 1 && result.events === 1 && result.count === 3000 &&
    JSON.stringify(result.writes) === JSON.stringify([[1, 1], [2], [5, 1], [8, 194, 1, 80, 0]]) && errors.length === 0;
  await p.screenshot({ path: '/tmp/chart_mock.png' });
  // demo mode
  const p2 = await b.newPage({ viewport: { width: 1200, height: 900 } });
  await p2.goto('http://localhost:8801/signal-chart.html'); await p2.click('#demo'); await p2.waitForTimeout(6500);
  await p2.screenshot({ path: '/tmp/chart_demo.png' });
  console.log(ok ? 'CHART TEST PASSED' : 'CHART TEST FAILED', errors);
  await b.close(); process.exit(ok ? 0 : 1);
})();

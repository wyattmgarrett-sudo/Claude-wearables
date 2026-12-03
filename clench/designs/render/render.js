// Renders designs/render/scenes/*.json to PNG with three.js in headless Chromium.
// Usage: python3 -m http.server 8765 (from this folder) in another shell, then
//        node render.js hero close exploded v0_print
const { chromium } = require('playwright');
(async () => {
  const names = process.argv.slice(2);
  const browser = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--no-sandbox'] });
  for (const n of names) {
    const page = await browser.newPage({ viewport: { width: 1800, height: 1050 } });
    page.on('console', m => { if (m.type() === 'error') console.log('console:', m.text()); });
    page.on('pageerror', e => console.log('pageerror:', e.message));
    await page.goto(`http://localhost:8765/render.html?scene=${n}`);
    await page.waitForFunction('window.__ready === true', null, { timeout: 120000 });
    await page.locator('canvas').screenshot({ path: `../${n}.png` });
    console.log('rendered', n);
    await page.close();
  }
  await browser.close();
})();

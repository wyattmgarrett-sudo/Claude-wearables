const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch({ args: ['--no-sandbox'] });
  const p = await b.newPage({ viewport: { width: 1600, height: 1000 }, deviceScaleFactor: 1 });
  await p.goto('http://localhost:8765/../sheets.html'.replace('/../','/'));
  for (const [id, name] of [['s1','01_system_overview'],['s2','02_how_it_is_worn'],['s3','03_pod_layout'],['s4','04_casing_concepts']]) {
    await p.locator('#' + id).screenshot({ path: `../${name}.png` });
    console.log(name);
  }
  await b.close();
})();

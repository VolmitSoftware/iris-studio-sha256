// Exercise the file-only wizard and download an ordinary Iris pack.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

async function check() {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:1450,height:950}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.setDefaultTimeout(15000);
  const click = name => page.getByRole('button',{name,exact:true}).first().click();
  const toggle = name => page.getByText(name,{exact:true}).first().click();
  const fill = (name,value) => page.getByLabel(name,{exact:true}).first().fill(String(value));
  const wait = pattern => page.getByText(pattern).first().waitFor();
  const shot = name => page.screenshot({path:'build/coast-'+name+'.png'});
  const frame = name => page.getByRole('img',{name,exact:true}).first().waitFor();
  try {
    await page.goto(pathToFileURL('build/preview/index.html').href);
    await click('Create dimension');
    await fill('Dimension name','Caldera coast');
    await click('Foundation');
    await click('Blank');
    await click('Geography');
    await fill('Low offset',8);
    await fill('High offset',54);
    await fill('Land chance',0.6);
    await click('Regions');
    await click('Choose Climate for starter');
    await click('Tropical');
    await click('Water');
    await toggle('Rivers, ponds and lakes');
    await fill('Density (0–1)',1);
    await click('Ocean lava');
    await toggle('Dedicated ocean and shore biomes');
    await fill('Shallow depth',9);
    await fill('Deep depth',140);
    await wait(/Ocean floor Y.*below the build floor/);
    await fill('Deep depth',31);
    await fill('Minimum shore width',7);
    await click('Choose Shore layers');
    await click('Sandstone');
    await click('Fit current region');
    await wait(/512 blocks.*Seed 1337/);
    await wait(/Approximate water sketch/);
    await shot('rivers');
    await click('Surface');
    await frame('Biome map');
    await wait(/Lava basin.*%/);
    await wait(/Basalt margin.*%/);
    await shot('surface');
    await click('3D');
    await frame('Water region');
    await wait(/Region 0, 0.*512 × 512 blocks/);
    const pixels = name => page.locator('[aria-label="'+name+'"] canvas').first().evaluate(c=>c.toDataURL());
    const water = await pixels('Water region');
    await shot('world');
    await click('Review');
    await frame('Review region');
    assert(await pixels('Review region') === water,'Review changed the terrain');
    await shot('review');
    await click('Create project');
    await click('Export dimension');
    const zip = page.waitForEvent('download');
    await click('Save ZIP');
    await (await zip).saveAs('build/coast-export.zip');
    assert.deepEqual(errors,[]);
    console.log('Blank → tropical rainfall, lava coast, sandstone beach, water map, surface, identical 3D and Review, ZIP.');
  } catch (e) {
    await shot('error');
    console.error(errors,(await page.locator('body').innerText()).slice(-1500));
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(e=>{console.error(e);process.exitCode=1;});

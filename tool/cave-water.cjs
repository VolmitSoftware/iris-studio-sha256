// Use the local fixture from desktop/check_cave_pools.dart --mixed --images.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

async function check() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:1460,height:940}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(15000);
  const click = name => page.getByRole('button',{name,exact:true}).first().click();
  const wait = pattern => page.getByText(pattern).first().waitFor();
  const shot = name => page.screenshot({path:'build/cave-water-'+name+'.png'});
  const selector = '[aria-label="Hydrology caves"] canvas';
  const pixels = () => page.locator(selector).first().evaluate(c=>c.toDataURL());
  const change = old => page.waitForFunction(([selector,old])=>{
    const c = document.querySelector(selector);
    return c && c.toDataURL()!==old;
  },[selector,old]);
  try {
    await page.goto(pathToFileURL('build/preview/index.html').href);
    const file = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await file).setFiles('build/pools-mixed.zip');
    await click('Hydrology');
    await click('Caves');
    await click('Region caves');
    await wait(/Region 0, 0.*512 × 512 blocks/);
    await click('Fluids only');
    const deep = await pixels();
    await shot('deep');
    await click('Map');
    await wait(/Cave pool.*%/);
    await wait(/Lava.*%/);
    await shot('mixed');
    await click('Region caves');
    assert.equal((await pixels())===deep,true);
    await click('One fluid for all depths');
    await change(deep);
    await wait(/Offline sketch/);
    await shot('shallow');
    await click('Map');
    await wait(/Cave pool.*%/);
    assert.equal(await page.getByText(/Lava.*%/).count(),0);
    await click('Region caves');
    const shallow = await pixels();
    await click('Undo');
    await change(shallow);
    assert.equal((await pixels())===deep,true);
    assert.deepEqual(errors,[]);
    console.log('Verified deep lava pools, water-only edit, map materials, camera return and undo.');
  } catch (e) {
    await shot('failed');
    console.log(errors,(await page.locator('body').innerText()).slice(-1420));
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(e=>{console.error(e);process.exitCode=1;});

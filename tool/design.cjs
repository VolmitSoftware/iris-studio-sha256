// Offline, against the same file bundle that ships to authors.
const { chromium } = require('playwright');
const { pathToFileURL } = require('node:url');
const { resolve } = require('node:path');
const assert = require('node:assert/strict');
const fs = require('node:fs');

async function check() {
  const browser = await chromium.launch({ executablePath: process.env.BROWSER });
  const page = await browser.newPage({ viewport: { width: 1360, height: 880 }, offline: true });
  page.setDefaultTimeout(4500);
  const errors = [];
  const trace = [];
  const button = name => page.getByRole('button', { name, exact: true }).first();
  const click = async name => {
    trace.push(name);
    await page.getByRole('button',{name, exact:true}).last().click();
  };
  const field = name => page.locator('input[name="' + name + '"]').first();
  const fill = (name, value) => page.getByLabel(name,{exact:true}).first().fill(value);
  const enter = async (name, value) => {
    await field(name).fill(value);
    await field(name).press('Enter');
  };
  const file = async path => {
    await field('Search pack').fill(path);
    await click(path);
  };
  const find = query => field('Find a setting').fill(query);
  const shot = async name => {
    if (process.env.IRIS_CAPTURES) await page.screenshot({path:'build/tool-' + name + '.png'});
  };
  fs.mkdirSync('build', {recursive:true});
  page.on('pageerror', e => errors.push(e.message));
  try {
    await page.goto(pathToFileURL(resolve('web/build/index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','River Fields');
    await click('Review');
    await click('Create project');
    await click('Palettes');
    await shot('palette-default');
    await click('Material templates');
    await click('Replace with Forest floor');
    await enter('Weight 1','11');
    await enter('Maximum thickness','3');
    await click('Add block');
    await fill('Find a block','oak_log');
    await click('oak_log');
    await click('x');
    await click('Use block');
    await click('Layer 2');
    await click('Duplicate layer');
    await click('Move layer up');
    await click('Remove layer');
    await click('Layer 1');
    await shot('palette');
    await click('Sea floor');
    await click('Material templates');
    await click('Append Reef bed');
    await click('Only this layer');
    await shot('sea');
    await page.setViewportSize({width:390,height:844});
    await shot('palette-phone');
    await page.setViewportSize({width:1360,height:880});
    await click('Surface');
    await click('Block 1 settings');
    assert.equal(await field('weight').inputValue(),'11');
    await click('Export dimension');
    const archive = page.waitForEvent('download');
    await click('Save ZIP');
    await (await archive).saveAs('build/tools.zip');
    assert.deepEqual(errors, []);console.log('Tool checks passed');
  } catch (e) {
    console.log('Last actions', trace.slice(-7), errors);
    await page.screenshot({path:'build/tool-failed.png'});
    console.log(await page.evaluate(()=>document.body.innerText.slice(-850)));
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(e=>{ console.error(e); process.exitCode=1; });

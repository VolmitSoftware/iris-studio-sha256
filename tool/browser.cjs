// Run against the static files with Chromium offline. No test server.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const fs = require('node:fs');

async function check() {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  let page;
  try {
    page = await browser.newPage({viewport:{width:1280,height:900},offline:true});
    page.setDefaultTimeout(5000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const choose = name => page.getByRole('button', {name, exact: true}).first();
    const click = async label => {
      const control = choose(label);
      if (await control.count()) return control.click();
      await page.getByText(label, {exact:true}).first().click();
    };
    const field = name => page.locator('input[name="' + name + '"]').first();
    const find = key => field('Find a setting').fill(key);
    const submit = async (key, value) => {
      const entry = field(key);
      await entry.fill(value);
      await entry.press('Enter');
    };
    const file = async path => {
      await field('Search pack').fill(path);
      await choose(path).click();
    };
    const fill = (name,text) => page.getByLabel(name,{exact:true}).first().fill(text);
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'web/build', 'index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Test Valley');
    await click('Foundation');
    if (process.env.IRIS_FROM_BLANK) {
      assert(process.env.IRIS_MODEL,'The full blank workflow requires a fixed model.');
      await click('Blank');
    } else await click('Rolling hills');
    await click('World settings');
    await fill('Sea level','66');
    await click('Geography');
    await fill('High offset','48');
    if (process.env.IRIS_FROM_BLANK) {
      await fill('Low offset','-5');
      await fill('Terrain scale','1.25');
    }
    await click('Regions');
    await fill('Rainfall','1.45');
    await fill('Region identifier','uplands');
    await click('Add region');
    await click('Biomes');
    await fill('Biome identifier','autumn');
    await click('Frozen');
    await click('Add biome');
    await click('Materials');
    await click('Starter surface · grass block');
    await fill('Find a block','oak_log');
    await click('oak_log');
    await click('x');
    await click('Use block');
    await click('Water');
    await click('Rivers, ponds and lakes');
    await click('Underground');
    await click('Caverns with stone pillars');
    await click('Vegetation');
    await click('Procedural trees');
    await click('Poppies');
    await click('Structures');
    if (process.env.IRIS_MODEL) {
      const chooser = page.waitForEvent('filechooser');
      await click('Import a fixed model (.iob)');
      await (await chooser).setFiles(resolve(process.env.IRIS_MODEL));
      await click('Build a jigsaw structure');
    }
    await click('Night spawner with zombie drops');
    await click('Review');
    await click('Create project');
    await click('World settings');
    await submit('name','Renamed');
    await click('Undo');
    assert.equal(await field('name').inputValue(), 'Test Valley');
    await click('Redo');
    assert.equal(await field('name').inputValue(), 'Renamed');
    await find('fullbright');
    await choose('Add fullbright').click();
    await click('On');
    await find('regions');
    await choose('regions').click();
    await choose('Open regions/starter.json').click();
    await click('Design');
    await fill('Biome key','dune');
    await click('Desert');
    await click('Design');
    await fill('Tree key','ridge');
    await click('Tall spruce');
    await file('biomes/dune.json');
    await choose('layers').click();
    await choose('#1').click();
    await choose('palette').click();
    await choose('#1').click();
    await choose('Edit block').click();
    await fill('Find a block','oak_stairs');
    await click('oak_stairs');
    await click('east');
    await click('Use block');
    await choose('data').click();
    await choose('Add waterlogged').click();
    await click('false');
    await click('Root');
    await click('History');
    await click('Overview');
    await click('Export dimension');
    fs.mkdirSync('build',{recursive:true});
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    await (await download).saveAs('build/browser.zip');
    await page.reload();
    await page.getByText(/test-valley/).first().click();
    await click('World settings');
    assert.equal(await field('name').inputValue(),'Renamed');
    await click('Project menu');
    await click('Projects');
    await click('Browse blocks');
    await fill('Find a block','oak_stairs');
    await click('oak_stairs');
    await click('east');
    await click('Back');
    await page.setViewportSize({width:390,height:844});
    await page.waitForTimeout(250);
    assert.equal(await page.evaluate(()=>document.body.scrollWidth <= innerWidth),true);
    assert.deepEqual(errors,[]);
    console.log('Offline wizard, templates, model states, undo, persistence and ZIP export passed.');
  } catch (e) {
    if (page) {
      console.log(await page.evaluate(()=>document.body.innerText.slice(0,2300)));
      await page.screenshot({path:'build/failure.png'});
    }
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(error => {console.error(error);process.exitCode=1;});

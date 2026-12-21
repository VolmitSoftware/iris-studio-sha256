// Run against the static files with Chromium offline. No test server.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const fs = require('node:fs');

async function check() {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  try {
    const page = await browser.newPage({viewport:{width:1280,height:900},offline:true});
    page.setDefaultTimeout(10000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const click = label => page.getByText(label,{exact:true}).first().click();
    const fill = (name,text) => page.getByLabel(name,{exact:true}).first().fill(text);
    await page.goto(pathToFileURL(resolve('web/build/index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Test Valley');
    await click('Foundation');
    await click('Rolling hills');
    await click('World settings');
    await fill('Sea level','66');
    await click('Geography');
    await fill('High offset','48');
    await click('Regions');
    await fill('Region identifier','uplands');
    await click('Add region');
    await click('Biomes');
    await fill('Biome identifier','autumn');
    await click('Frozen');
    await click('Add biome');
    await click('Materials');
    await click('Starter surface · grass block');
    await fill('Find a block','oak_log');
    await click('oak log');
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
    await fill('name','Renamed');
    await click('Set');
    await click('Undo');
    await click('Redo');
    await click('Resources');
    await click('regions/starter.json');
    await fill('Biome key','dune');
    await click('Desert');
    await fill('Tree key','ridge');
    await click('Tall spruce');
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
    assert.equal(await page.getByLabel('name',{exact:true}).first().inputValue(),'Renamed');
    await click('Projects');
    await click('Browse blocks');
    await fill('Find a block','oak_stairs');
    await click('oak stairs');
    await click('east');
    await click('Back');
    await page.setViewportSize({width:390,height:844});
    await page.waitForTimeout(250);
    assert.equal(await page.evaluate(()=>document.body.scrollWidth <= innerWidth),true);
    assert.deepEqual(errors,[]);
    console.log('Offline wizard, templates, model states, undo, persistence and ZIP export passed.');
  } finally {
    await browser.close();
  }
}
check().catch(error => {console.error(error);process.exitCode=1;});

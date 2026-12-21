// Exercise the bundled IrisDimensions catalog without opening a server.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const {execFileSync} = require('node:child_process');
const assert = require('node:assert/strict');

async function main() {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:1360,height:906}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.setDefaultTimeout(8500);
  const button = name => page.getByRole('button',{name,exact:true}).last();
  const click = name => button(name).click();
  const search = (name,value) => page.locator('input[name="'+name+'"]').last().fill(value);
  const fill = (name,value) => page.getByLabel(name,{exact:true}).last().fill(value);
  const shot = name => page.screenshot({path:'build/landscape-'+name+'.png'});
  const archive = 'build/wild-garden.zip';
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    await click('Underworld');
    await click('Soul glass barrens');
    await click('Pale Pines');
    await shot('underworld');
    await click('Use Underworld');
    await fill('Dimension name','Wild Garden');
    await click('Regions');
    assert.equal(await button('Golden orchards').count(),0);
    await click('Foundation');
    await click('Standard Overworld');
    await click('Regions');
    assert.equal(await button('Soul glass barrens').count(),0);
    await click('Clear regions');
    await click('Restore defaults');
    await click('Clear regions');
    await search('Find a region or biome','travertine');
    await click('Golden orchards');
    await search('Find a region or biome','mushroom');
    await click('Giant mushroom beds');
    await click('Biomes');
    for (const name of ['Meadows','Temperate Flower Forest','Cherry Forest']) {
      await click('Toggle '+name+' in Golden orchards');
    }
    assert.equal(await button('Toggle Golden Poplar Grove in Golden orchards').count(),0);
    await page.setViewportSize({width:390,height:844});
    // Wait for Arcane's responsive layout to replace the desktop sidebar.
    await page.waitForFunction(()=>document.body.scrollWidth <= innerWidth);
    await shot('phone');
    assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
    await page.setViewportSize({width:1360,height:906});
    await click('Vegetation');
    const toggle = page.getByText('Regional vegetation and objects',{exact:true}).first();
    await toggle.click();
    await click('Review');
    await click('Review files');
    assert.equal(await page.getByText(/^objects\//).count(),0);
    await click('Vegetation');
    await toggle.click();
    await click('Review');
    await click('Create project');
    await click('World settings');
    await click('Overview');
    await click('My templates');
    await click('Browse Iris templates');
    await click('Underworld');
    await click('Biomes');
    await search('Find an Iris template','emberbark woods');
    await shot('components');
    await click('Use biomes/estranged/emberbark-woods.json');
    await fill('New resource key','glow');
    await click('Choose placement');
    await click('regions/starter.json');
    await shot('use');
    await click('Add to project');
    await click('Export dimension');
    const save = page.waitForEvent('download');
    await click('Save ZIP');
    await (await save).saveAs(archive);
    const read = path => JSON.parse(execFileSync('unzip',['-p',archive,'wild-garden/'+path+'.json'],{encoding:'utf8'}));
    assert.deepEqual(read('dimensions/wild-garden').regions,['starter','wild/orchards','wild/fungi']);
    assert.deepEqual(read('regions/wild/orchards').landBiomes,['temperate/golden-poplar-grove']);
    assert.deepEqual(read('regions/starter').landBiomes,['starter','glow']);
    assert.equal(read('biomes/glow').name,'Underworld Emberbark Woods');
    const files = execFileSync('unzip',['-Z1',archive],{encoding:'utf8'});
    assert.doesNotMatch(files,/temperate\/meadows.json|wild\/summits|catalog.json|service-account/);
    assert.match(files,/\/objects\/trees\/poplar\/.*\.iob/);
    assert.match(files,/\/biomes\/carving\/chalk-gardens.json/);
    assert.match(files,/\/procedural\/trees\/estranged\/emberbark.json/);
    assert.deepEqual(errors,[]);
    console.log('Verified region search, biome filtering, vegetation, mobile flow and cross-pack component placement.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-1000));
    await shot('failed');
    throw e;
  } finally { await browser.close(); }
}
main().catch(e=>{console.error(e);process.exitCode=1;});

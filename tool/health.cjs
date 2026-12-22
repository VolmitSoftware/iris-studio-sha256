const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  // Use a small imported pack so the test can also run in a clean checkout.
  const buffer = execFileSync('python3', ['-c', `
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer, 'w') as z:
    def write(name, doc):
        z.writestr('coast/' + name + '.json', json.dumps(doc))
    write('dimensions/coast', {'regions':['first', 'second']})
    write('regions/first', {'landBiomes':[{'biome':'coast/lost','weight':4}]})
    write('regions/second', {'landBiomes':['coast/lost']})
    write('biomes/dunes', {'layers':[{'palette':[
        {'block':'minecraft:oak_stairs','data':{'facing':'sideways'}}
    ]}], 'futureSetting': 18})
`]);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:1320,height:870}});
  page.setDefaultTimeout(6000);
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  const button = name => page.getByRole('button',{name,exact:true}).last();
  const click = name => button(name).click();
  const blocked = async () => {
    await button('Review issues').waitFor();
    for (const name of ['Save ZIP','Git handoff']) assert.equal(await button(name).count(),0);
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const picker = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'coast.zip',mimeType:'application/zip',buffer});
    await click('3D world');
    await click('Project issues');
    const filter = page.locator('input[name="Filter results"]');
    await filter.fill('coast/lost');
    assert.equal(await button('Ignore warning').count(),0);
    await filter.fill('sideways');
    await click('Ignore warning');
    await click('Show ignored (1)');
    await click('Restore warning');
    await page.getByText(/has no listed state facing=sideways/).last().click();
    await page.locator('input[name="Find a setting"]').waitFor();
    assert.equal(await page.locator('input[name="Find a setting"]').first().inputValue(),'facing');
    await click('Export dimension');
    await blocked();
    await click('Review issues');
    await page.locator('input[name="Filter results"]').fill('first');
    await click('Repair');
    await click('Create missing resource');
    assert.equal(await page.getByLabel('Resource key',{exact:true}).last().inputValue(),'coast/lost');
    await click('Create biomes');
    await click('Export dimension');
    await button('Save ZIP').waitFor();
    await click('Undo');
    await blocked();
    await click('Repair');
    await page.getByText('Update all 2 matching references',{exact:true}).click();
    await page.setViewportSize({width:390,height:844});
    await click('Choose replacement');
    await click('biomes/dunes.json');
    await button('Apply replacement').waitFor();
    assert.equal(await page.evaluate(()=>document.body.scrollWidth <= innerWidth),true);
    await page.screenshot({path:'build/repair-mobile.png'});
    await page.setViewportSize({width:1320,height:870});
    await page.screenshot({path:'build/repair.png'});
    await click('Apply replacement');
    await button('Save ZIP').waitFor();
    await click('Undo');
    await blocked();
    await click('Redo');
    await click('Block compatibility (1)');
    await page.getByText(/has no listed state facing=sideways/).last().click();
    await page.locator('input[name="Find a setting"]').waitFor();
    assert.equal(await page.locator('input[name="Find a setting"]').first().inputValue(),'facing');
    await click('Export dimension');
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    const path = await (await download).path();
    const read = name => JSON.parse(execFileSync('unzip',['-p',path,'coast/'+name+'.json'],{encoding:'utf8'}));
    assert.deepEqual(read('regions/first').landBiomes,[{biome:'dunes',weight:4}]);
    assert.deepEqual(read('regions/second').landBiomes,['dunes']);
    assert.equal(read('biomes/dunes').layers[0].palette[0].data.facing,'sideways');
    assert.equal(read('biomes/dunes').futureSetting,18);
    assert.deepEqual(errors,[]);
    console.log('Verified export checks, file creation, multi-file repair, history and nonblocking state warnings.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-1100));
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

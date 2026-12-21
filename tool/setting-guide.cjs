// File-only regression check for the two inspector modes and draft isolation.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as archive:
    def write(path, **values):
        archive.writestr('coast/'+path+'.json',json.dumps(values))
    write('dimensions/coast',regions=['first'],terrainSamplingStep=3,continentZoom=12)
    write('regions/first',landBiomes=['dunes'])
    write('biomes/dunes',generators=[dict(generator='sand',min=2,max=21)])
    write('generators/sand',composite=[dict(style=dict(style='SIMPLEX',zoom=1),offsetX=4)])
`]);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:906}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(8500);
  const button = name=>page.getByRole('button',{name,exact:true}).last();
  const click = name=>button(name).click();
  const field = name=>page.locator('input[name="'+name+'"]').first();
  const filter = text=>field('Find a setting').fill(text);
  const slider = page.getByRole('slider',{name:'Adjust value'}).last();
  const shot = name=>page.screenshot({path:'build/guide-'+name+'.png'});
  const compare = name=>page.waitForFunction(name=>{
    const src = title=>document.querySelectorAll('img[alt="'+title+' '+name+' sketch"]').item(
        document.querySelectorAll('img[alt="'+title+' '+name+' sketch"]').length-1
      )?.src;
    return src('Current') && src('Preview') && src('Current')!==src('Preview');
  },name);
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const picker = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'coast.zip',mimeType:'application/zip',buffer});
    await click('Export dimension');
    assert.equal(await button('Save ZIP').count(),0);
    await page.getByText(/terrainSamplingStep must be one of/).last().click();
    assert.equal(await field('Find a setting').inputValue(),'terrainSamplingStep');
    assert.equal(await slider.count(),0);
    await click('Set terrainSamplingStep to 4');
    await click('Guided');
    await page.getByText('/terrainSamplingStep',{exact:true}).waitFor();
    await shot('advanced');
    await filter('continentZoom');
    assert.equal(await slider.getAttribute('max'),'512');
    await click('Advanced');
    assert.equal(Number(await slider.getAttribute('max')),4);
    assert.equal(await field('continentZoom').inputValue(),'12');
    await click('Archipelago');
    await click('Discard');
    assert.equal(await field('continentZoom').inputValue(),'12');
    await filter('landChance');
    await click('Archipelago');
    await compare('Land and water');
    await shot('land');
    assert.equal(await field('landChance').count(),0);
    await click('Expand comparison');
    await click('Continental');
    await page.locator('img[alt="Preview Land and water sketch"]').nth(1).waitFor();
    await shot('expanded');
    await click('Apply value');
    assert.equal(await field('landChance').inputValue(),'0.83');
    await click('Undo');
    await filter('landChance');
    assert.equal(await field('landChance').count(),0);
    await click('Redo');
    await filter('landChance');
    assert.equal(await field('landChance').inputValue(),'0.83');
    await field('Search pack').fill('generators/sand.json');
    await click('generators/sand.json');
    await click('composite');
    await click('#1');
    await click('style');
    await filter('zoom');
    await click('Double');
    await compare('Noise');
    await shot('noise');
    await click('Apply value');
    await click('Guided');
    await page.getByText('/composite/0/style/zoom',{exact:true}).waitFor();
    await click('Root');
    await click('Design');
    await field('Layer offsetX').waitFor();
    await click('Advanced');
    assert.equal(await field('Layer offsetX').count(),0);
    await click('More parameters');
    assert.equal(await field('Layer offsetX').inputValue(),'4');
    await click('Settings');
    await page.setViewportSize({width:390,height:844});
    await filter('zoom');
    await click('Details zoom');
    await click('Half');
    await compare('Noise');
    assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
    await shot('mobile');
    await click('Apply value');
    await click('Project menu');
    await click('Switch to Advanced');
    await click('Details zoom');
    await page.getByText('/zoom',{exact:true}).waitFor();
    await click('Close');
    await page.setViewportSize({width:1360,height:906});
    await click('Export dimension');
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    const archive = await (await download).path();
    const doc = key=>JSON.parse(execFileSync('unzip',['-p',archive,'coast/'+key+'.json'],{encoding:'utf8'}));
    assert.deepEqual(doc('dimensions/coast'),{regions:['first'],terrainSamplingStep:4,continentZoom:12,landChance:.83});
    assert.deepEqual(doc('generators/sand'),{composite:[{style:{style:'SIMPLEX',zoom:2},offsetX:4}],zoom:.5});
    assert.deepEqual(errors,[]);
    console.log('Verified setting previews, sampling repair, exact paths, undo, mobile and exported values.');
  } catch (error) {
    await shot('failure');
    console.error(errors,(await page.locator('body').innerText()).slice(-650));
    throw error;
  } finally { await browser.close(); }
}
main().catch(error=>{console.error(error);process.exitCode=1;});

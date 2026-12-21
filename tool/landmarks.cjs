// Create a mixed set of landmarks offline, including an existing-project copy.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const {execFileSync} = require('node:child_process');
const assert = require('node:assert/strict');

async function check() {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:1350,height:915}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(8000);
  const button = name => page.getByRole('button',{name,exact:true}).last();
  const click = name => button(name).click();
  const fill = (name,value) => page.getByLabel(name,{exact:true}).last().fill(value);
  const shot = name => page.screenshot({path:'build/landmark-'+name+'.png'});
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Old Roads');
    await click('Foundation');
    await click('Blank');
    await click('Structures');
    await click('Browse landmarks');
    await click('Watchtowers');
    const preview=page.locator('img[alt="Watchtowers preview"]').last();
    const original=await preview.getAttribute('src');
    await click('Model 2');
    assert.notEqual(await preview.getAttribute('src'),original);
    await click('Rotate landmark');
    assert(await preview.evaluate(async img=>{
      await img.decode();
      const canvas=document.createElement('canvas');
      canvas.width=img.naturalWidth; canvas.height=img.naturalHeight;
      const ctx=canvas.getContext('2d');
      ctx.drawImage(img,0,0);
      return ctx.getImageData(0,0,canvas.width,canvas.height).data.some((v,i)=>i%4===3 && v>0);
    }),'The landmark preview is transparent');
    await click('Add set');
    await shot('tower');
    await click('Underworld');
    await click('Soul crystals');
    await click('Add set');
    await page.setViewportSize({width:390,height:844});
    await page.waitForFunction(()=>document.body.scrollWidth<=innerWidth);
    await shot('mobile');
    await click('Use selection');
    await page.setViewportSize({width:1350,height:915});
    await click('Browse landmarks');
    await click('Remove set');
    await click('Cancel');
    await button('Remove Soul crystals').waitFor();
    await fill('Spacing in chunks','19');
    await click('Distribution');
    await shot('starts');
    await click('Review');
    await click('Create project');
    await click('World settings');
    await click('Overview');
    await click('My templates');
    await click('Browse Iris templates');
    await click('Structures');
    await click('Use structures/wild/broken-mill.json');
    await fill('New resource key','old-mill');
    await click('Choose placement');
    await click('regions/starter.json');
    await click('Add to project');
    await click('Export dimension');
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    const archive = 'build/old-roads.zip';
    await (await download).saveAs(archive);
    const read = path => JSON.parse(execFileSync('unzip',['-p',archive,'old-roads/'+path+'.json'],{encoding:'utf8'}));
    const group = read('dimensions/old-roads').structures[0];
    assert.deepEqual(group.structures,['wild/watchtowers','wild/soul-crystals']);
    assert.equal(group.spacing,19);
    assert.equal(read('jigsaw-pools/wild/watchtowers').pieces.length,2);
    assert.equal(read('jigsaw-pools/wild/soul-crystals').pieces.length,3);
    assert.deepEqual(read('regions/starter').structures[0].structures,['old-mill']);
    assert.deepEqual(errors,[]);
    console.log('Verified mobile selection, model variants, cross-pack placement, template reuse and export.');
  } catch(e) {
    await shot('failure');
    console.error(errors,(await page.locator('body').innerText()).slice(-550));
    throw e;
  } finally {await browser.close();}
}
check().catch(e=>{console.error(e.message);process.exitCode=1;});

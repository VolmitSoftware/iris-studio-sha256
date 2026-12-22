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
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/preview','index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Old Roads');
    await click('Foundation');
    await click('Blank');
    await click('Structures');
    await click('Browse landmarks');
    await click('Watchtowers');
    const preview=page.locator('[aria-label="Watchtowers preview"] canvas').first();
    await preview.waitFor();
    const original=await preview.evaluate(c=>c.toDataURL());
    await click('Model 2');
    await page.waitForFunction(data=>document.querySelector('[aria-label="Watchtowers preview"] canvas')?.toDataURL()!==data,original);
    await preview.locator('..').click({button:'right'});
    assert(await preview.evaluate(canvas=>{
      const ctx=canvas.getContext('2d');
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
    const field=page.locator('img[alt="Structure distribution field"]').first();
    await field.waitFor();
    const originalStarts=await field.getAttribute('src');
    await fill('World seed','281');
    await page.waitForFunction(src=>document.querySelector('img[alt="Structure distribution field"]')?.src!==src,originalStarts);
    await button('Review region').waitFor();
    const marker=await field.evaluate(async img=>{
      await img.decode();
      const c=document.createElement('canvas');
      c.width=img.naturalWidth; c.height=img.naturalHeight;
      const ctx=c.getContext('2d');
      ctx.drawImage(img,0,0);
      const {data}=ctx.getImageData(0,0,c.width,c.height);
      for(let y=10;y<c.height-10;y++) for(let x=10;x<c.width/3;x++){
        const index=4*(y*c.width+x);
        if(data[index]===255 && data[index+1]===192 && data[index+2]===78) {
          return {x:x/c.width,y:(y+3)/c.height};
        }
      }
    });
    assert(marker,'Expected a marker west of zero');
    const bounds=await field.boundingBox();
    await page.mouse.click(bounds.x+marker.x*bounds.width,bounds.y+marker.y*bounds.height);
    const selection=await page.getByText(/^Chunk -[0-9]+, -?[0-9]+$/).first().innerText();
    const [rx,rz]=selection.match(/-?\d+/g).map(n=>Math.floor(Number(n)/32));
    await shot('starts');
    await click('Review region');
    await page.getByText(new RegExp('Region '+rx+', '+rz+'.*Seed 281')).first().waitFor();
    await click('Create project');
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
    const archive = 'build/placement-roads.zip';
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

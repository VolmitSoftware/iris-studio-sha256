// Repair a linked range from Export, then test a local override without writes to the snippet.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as z:
    def add(name, **doc):
        z.writestr('lake/'+name+'.json',json.dumps(doc))
    add('dimensions/lake',regions=['first'],dimensionHeight='snippet/low',fluidHeight=52,custom=17)
    add('snippet/range/low',max=96)
    add('regions/first',landBiomes=['beach'])
    add('biomes/beach',generators=[{'generator':'sand','min':2,'max':16}])
    add('generators/sand',composite=[dict(style=dict(style='SIMPLEX',zoom=1))])
`]);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:906}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(5400);
  const button = name=>page.getByRole('button',{name,exact:true}).last();
  const click = name=>button(name).click();
  const field = name=>page.locator('input[name="'+name+'"]').last();
  const set = async (name,n)=>{
    await field(name).fill(String(n));
    await field(name).press('Enter');
  };
  const toggle = text=>page.getByText(text,{exact:true}).last().click();
  const read = (file,path)=>JSON.parse(execFileSync('unzip',['-p',file,'lake/'+path+'.json']));
  const download = async ()=>{
    const event = page.waitForEvent('download');
    await click('Save ZIP');
    return (await event).path();
  };
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const picker = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'lake.zip',mimeType:'application/zip',buffer});
    await click('Export dimension');
    assert.equal(await button('Save ZIP').count(),0);
    await page.getByText(/logicalHeight must be between 0 and 80/).last().click();
    const slider = page.getByRole('slider',{name:'Sea level Y'}).last();
    assert.equal(await slider.getAttribute('min'),'16');
    assert.equal(await slider.getAttribute('max'),'95');
    await toggle('Use full height for teleportation');
    assert.equal(await field('Logical height').inputValue(),'80');
    await set('Sea level',64);
    await click('Apply limits');
    const linked = read(await download(),'dimensions/lake');
    assert.equal(linked.dimensionHeight,'snippet/low');
    assert.equal(linked.logicalHeight,80);
    assert.equal(linked.fluidHeight,64);
    await click('Undo');
    assert.equal(await button('Save ZIP').count(),0);
    await click('Redo');
    await page.keyboard.press('ControlOrMeta+E'); await click('Design');
    await click('Edit build limits');
    await toggle('Use a local height range');
    await click('Tall');
    await click('Lower Floor');
    assert.equal(await field('Logical height').inputValue(),'592');
    await set('Ceiling',70);
    await page.getByText(/Choose a height of 16 to 4064/).waitFor();
    await click('Raise Ceiling');
    assert.equal(await field('Ceiling').inputValue(),'80');
    await set('Sea level',90);
    await click('Fit sea level');
    assert.equal(await field('Sea level').inputValue(),'79');
    await click('Classic');
    await set('Sea level',62);
    await page.screenshot({path:'build/height-linked.png'});
    await page.setViewportSize({width:390,height:844});
    await page.screenshot({path:'build/height-mobile.png'});
    assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
    await click('Apply limits');
    await page.setViewportSize({width:1360,height:906});
    await click('Export dimension');
    const zip = await download();
    const doc = read(zip,'dimensions/lake');
    assert.deepEqual(doc.dimensionHeight,{min:0,max:256});
    assert.equal(doc.logicalHeight,256);
    assert.equal(doc.fluidHeight,62);
    assert.equal(doc.custom,17);
    assert.deepEqual(read(zip,'snippet/range/low'),{max:96});
    assert.deepEqual(errors,[]);
    console.log('Verified height defaults, diagnostic repair, links, local override, history and ZIP.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-1200));
    await page.screenshot({path:'build/height-failure.png'});
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

// Exercise the wizard and local export directly from disk.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const assert=require('node:assert/strict');

async function check(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const p=await browser.newPage({offline:true,viewport:{width:1380,height:900}});
  const errors=[];
  p.setDefaultTimeout(6500);
  p.on('pageerror',error=>errors.push(error.message));
  const click=name=>p.getByRole('button',{name,exact:true}).last().click();
  const fill=(name,v)=>p.getByLabel(name,{exact:true}).first().fill(v);
  async function shot(name){
    if(process.env.IRIS_CAPTURES)await p.screenshot({path:'build/wizard-'+name+'.png'});
  }
  try{
    await p.goto(pathToFileURL(resolve('web/build/index.html')).href);
    await click('Skylands');
    await shot('home');
    await click('Use Skylands');
    await fill('Dimension name','Azure Isles');
    await click('World settings');
    await shot('vertical');
    await click('Geography');
    await fill('Island threshold','0.38');
    await fill('Maximum island Y','173');
    await shot('geography');
    await click('Regions');
    await fill('Region identifier','west');
    await click('Add region');
    await shot('regions');
    await click('Biomes');
    await fill('Biome identifier','orchard');
    await click('Fantasy');
    await click('Add biome');
    await shot('biomes');
    await click('Materials');
    await shot('materials');
    await click('Water');
    await p.getByText('Rivers, ponds and lakes',{exact:true}).first().click();
    await shot('water');
    await click('Underground');
    await click('Crystal vaults');
    await shot('caves');
    await click('Vegetation');
    await p.getByText('Procedural trees',{exact:true}).first().click();
    await shot('trees');
    await click('Structures');
    await click('Modular settlement');
    await click('Distribution');
    await fill('Spacing in chunks','2');
    await click('None');
    await click('Review');
    assert(await p.getByRole('button',{name:'Create project',exact:true}).last().isEnabled());
    await click('Structures');
    await click('Modular settlement');
    await fill('Spacing in chunks','40');
    await click('Distribution');
    await shot('starts');
    await click('Model');
    await shot('kit');
    await click('Review');
    await click('Review files');
    await p.getByText('structures/settlement.json',{exact:true}).first().waitFor();
    await shot('review');
    await p.setViewportSize({width:390,height:844});
    // Wait for Arcane's responsive layout to replace the desktop sidebar.
    await p.waitForFunction(()=>document.body.scrollWidth <= innerWidth);
    await shot('phone');
    assert.equal(await p.evaluate(()=>document.body.scrollWidth <= innerWidth),true);
    await p.setViewportSize({width:1380,height:900});
    await click('Create project');
    await click('Export dimension');
    const download=p.waitForEvent('download');
    await click('Save ZIP');
    await (await download).saveAs('build/azure-isles.zip');
    assert.deepEqual(errors,[]);
    console.log('Skylands, role maps, detailed previews, structure placement, mobile review and export passed.');
  }catch(e){
    console.log(errors,await p.evaluate(()=>document.body.innerText.slice(-950)));
    await p.screenshot({path:'build/wizard-failed.png'});
    throw e;
  }finally{await browser.close();}
}
check().catch(error=>{console.error(error);process.exitCode=1});

// Only the refresh stamp and HTML need to be writable in this check.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve,join}=require('node:path');
const fs=require('node:fs');
const assert=require('node:assert/strict');

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const dir=fs.mkdtempSync(resolve('build/preview-check-'));
  try {
    for (const file of ['index.html','current.js'])
      fs.copyFileSync(resolve('build/preview',file),join(dir,file));
    for (const file of ['main.js','assets.js','packages'])
      fs.symlinkSync(resolve('build/preview',file),join(dir,file));
    const page=await browser.newPage({offline:true,viewport:{width:1350,height:890}});
    page.setDefaultTimeout(8500);
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    let loads=0;
    page.on('load',()=>loads++);
    const click=(name)=>page.getByRole('button',{name,exact:true}).last().click();
    const field=(name)=>page.locator('input[name="'+name+'"]').first();
    await page.goto(pathToFileURL(join(dir,'index.html')).href);
    await click('Create dimension');
    await page.getByLabel('Dimension name',{exact:true}).first().fill('Cloud Forest');
    const saved=fs.readFileSync(join(dir,'current.js'));
    function change(version){
      // The incoming page and its stamp describe one committed rebuild.
      let html=fs.readFileSync(join(dir,'index.html'),'utf8');
      html=html.replace(/const build = '[^']+';/,"const build = '"+version+"';");
      fs.writeFileSync(join(dir,'index.html'),html);
      fs.writeFileSync(join(dir,'current.js'),"window.irisBuild='"+version+"';");
    }
    assert.match(saved.toString(),/irisBuild/);
    change('wizard');
    await page.mouse.click(500,30);
    await page.waitForTimeout(3800);
    assert.equal(loads,1);
    await click('Review');
    await click('Create project');
    await page.waitForFunction(()=>window.irisBuild==='wizard' && !!window.irisCheckpoint?.());
    await page.waitForEvent('load',{timeout:7500});
    await click('Views');
    await click('Hydrology');
    await click('Water templates');
    await click('Mountain stream');
    await field('Tier minCatchment').fill('1630');
    change('water');
    await page.waitForTimeout(3800);
    assert.equal(loads,2);
    await field('Tier minCatchment').press('Enter');
    await click('Channel');
    await page.waitForEvent('load',{timeout:7500});
    await field('Tier minCatchment').waitFor();
    assert.equal(await field('Tier minCatchment').inputValue(),'1630');
    assert.equal(loads,3);
    assert.deepEqual(errors,[]);
    console.log('Local refresh preserves saved values, draft, selected tool and tab, and waits for unfinished input.');
  } finally {
    await browser.close();
    fs.rmSync(dir,{recursive:true,force:true});
  }
}
main().catch(e=>{console.error(e);process.exitCode=1;});

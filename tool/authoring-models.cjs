// Exercises the shipped file runtime with networking disabled.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const assert=require('node:assert/strict');

async function check(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1500,height:960}});
  const errors=[];
  const watch=p=>{ p.setDefaultTimeout(7000); p.on('pageerror',e=>errors.push(e.message)); };
  watch(page);
  const button=(name,p=page)=>p.getByRole('button',{name,exact:true}).first();
  const click=(name,p)=>button(name,p).click();
  const canvas=(name,p=page)=>p.locator('[aria-label="'+name+'"] canvas').first();
  const pixels=(name,p)=>canvas(name,p).evaluate(c=>c.toDataURL());
  const shot=(name,p=page)=>p.screenshot({path:'build/authoring-'+name+'.png'});
  const pop=async ()=>{
    const opened=page.waitForEvent('popup');
    await click('Pop out Preview');
    const win=await opened;
    watch(win);
    await button('Dock Preview',win).waitFor();
    return win;
  };
  async function rotate(name,p=page){
    const c=canvas(name,p);
    await c.waitFor();
    await c.scrollIntoViewIfNeeded();
    const original=await pixels(name,p);
    const area=await c.boundingBox();
    const x=area.x+area.width/2,y=area.y+area.height/2;
    await p.mouse.move(x,y);
    await p.mouse.down({button:'right'});
    await p.mouse.move(x+39,y-21,{steps:8});
    await p.mouse.up({button:'right'});
    await p.waitForTimeout(280);
    assert.notEqual((await pixels(name,p))===original,true,name+' did not rotate');
    for(const axis of ['X','Z']) {
      await p.getByRole('slider',{name:axis+' range',exact:true}).first().waitFor();
    }
  }
  try{
    await page.goto(pathToFileURL('build/preview/index.html').href);
    const file=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await file).setFiles('build/crossroads.zip');
    await click('Palettes');
    const palette='Palette cross-section';
    await rotate(palette);
    const before=await pixels(palette);
    const win=await pop();
    assert.equal((await pixels(palette,win))===before,true,'Palette lost its view after detaching');
    await click('Material templates');
    await click('Replace with Forest floor');
    const after=await pixels(palette,win);
    assert.notEqual(after===before,true,'Palette stayed stale after editing');
    await shot('palette',win);
    await click('Jigsaw replay');
    await click('Textured model');
    const name='Assembled structure';
    await rotate(name);
    const uncut=await pixels(name);
    await click('Cutaway');
    await page.waitForTimeout(180);
    assert.notEqual((await pixels(name))===uncut,true,'Cutaway did not change the model');
    await shot('assembly');
    const assembly=await pop();
    const snapshot=await pixels(name,assembly);
    await click('Next seed');
    await page.waitForTimeout(300);
    assert.notEqual((await pixels(name,assembly))===snapshot,true,'Changing assembly seed did not redraw the window');
    assert.equal((await pixels(palette,win))===after,true,'The other window changed');
    await shot('assembly-window',assembly);
    await click('Placement');
    const field=page.getByRole('img',{name:'Structure distribution',exact:true}).first();
    await field.waitFor();
    await field.scrollIntoViewIfNeeded();
    const box=await field.boundingBox();
    const x=box.x+box.width*.3, y=box.y+box.height*.3;
    await page.mouse.move(x,y);
    await page.mouse.down();
    await page.mouse.move(x+box.width*.3,y+box.height*.35,{steps:5});
    await page.mouse.up();
    await page.getByText(/Selection.*candidate/).first().waitFor();
    await shot('placements');
    await page.mouse.click(x,y,{button:'right'});
    await page.getByText(/Selection.*candidate/).first().waitFor({state:'hidden'});
    const src=await page.locator('img[alt="Structure distribution field"]').first().getAttribute('src');
    await page.mouse.wheel(0,-190);
    await page.waitForFunction(src=>document.querySelector('img[alt="Structure distribution field"]')?.src!==src,src);
    await button('View in 3D').waitFor();
    await click('Jigsaw connections');
    await click('3D piece');
    await rotate('3D piece');
    await shot('piece');
    await click('Connections');
    await button('Add connector').waitFor();
    await click('Dock Preview',assembly);
    await click('Dock Preview',win);
    assert.deepEqual(errors,[]);
    console.log('Verified independent model views, free orbit, cuts, material edits, assembly seed and connector editing.');
  } catch(error){
    await shot('error');
    console.error(errors,(await page.locator('body').innerText()).slice(-1300));
    throw error;
  } finally {await browser.close();}
}
check().catch(error=>{console.error(error);process.exitCode=1;});

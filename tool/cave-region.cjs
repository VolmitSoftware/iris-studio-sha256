// Open the local editor as a file. No listener, account or preview link.
const { chromium } = require('playwright');
const { pathToFileURL } = require('node:url');
const assert = require('node:assert/strict');

async function check() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1420,height:920}});
  const errors = [];
  const listen = p => {
    p.on('pageerror', e=>errors.push(e.message));
    p.setDefaultTimeout(9000);
  };
  listen(page);
  const button = (name,p=page) => p.getByRole('button',{name,exact:true}).first();
  const click = (name,p) => button(name,p).click();
  const canvas = p=>p.locator('[role="img"] canvas').first();
  const pixels = p=>canvas(p).evaluate(c=>c.toDataURL());
  const shot = (file,p=page)=>p.screenshot({path:'build/cave-'+file+'.png'});
  const field = name=>page.locator('input[name="'+name+'"]').first();
  const previews = [];
  try {
    await page.goto(pathToFileURL('build/preview/index.html').href);
    const zip = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await zip).setFiles('build/browser.zip');
    await click('Cave explorer');
    const slider = page.getByRole('slider',{name:'Cave region slice'});
    await slider.waitFor();
    await shot('region');
    const original = await pixels(page);
    for (const axis of ['X','Z','Y']) {
      const ruler=axis==='Y' ? slider : page.getByRole('slider',{name:axis+' range',exact:true}).first();
      const box=await ruler.boundingBox();
      await page.mouse.click(box.x+box.width*.46,box.y+box.height*(axis==='Y' ? .85 : .56));
      await page.waitForTimeout(240);
      assert.notEqual(await pixels(page),original);
      await click('All');
    }
    await click('Section');
    await page.waitForFunction(()=>document.querySelector('[role="img"] canvas')?.width===512);
    const start=Number(await slider.getAttribute('aria-valuenow'));
    await slider.press('ArrowDown');
    await page.waitForTimeout(180);
    assert.equal(Number(await slider.getAttribute('aria-valuenow')),start-1);
    await shot('section');
    await click('X');
    await page.waitForFunction(()=>document.querySelector('[role="img"] canvas')?.height===384);
    await click('3D');
    const pending = page.waitForEvent('popup');
    await click('Pop out Region caves');
    const region = await pending;
    listen(region);
    await button('Dock Region caves',region).waitFor();
    await canvas(region).waitFor();
    await shot('detached',region);
    await page.getByRole('slider',{name:'Cave slice'}).waitFor();
    const before = await pixels(page);
    const bounds = await canvas(page).boundingBox();
    await page.mouse.move(bounds.x+bounds.width/2,bounds.y+bounds.height/2);
    await page.mouse.down({button:'right'});
    await page.mouse.move(bounds.x+bounds.width/2+105,bounds.y+bounds.height/2+40,{steps:6});
    await page.mouse.up({button:'right'});
    await page.waitForTimeout(300);
    assert.notEqual(await pixels(page),before);
    await shot('design');
    await click('Across X');
    await click('Previous slice');
    await click('3D cutaway');
    await click('Pack');
    const earlier=await pixels(region);
    for (const file of ['biomes/starter.json','objects/landmark.iob','caves/halls.json']) {
      await field('Search pack').fill(file);
      await click(file);
      await click('Preview');
      await button('Save preview PNG').waitFor();
      const next = page.waitForEvent('popup');
      await click('Pop out Preview');
      const popup = await next;
      previews.push(popup);
      listen(popup);
      await button('Dock Preview',popup).waitFor();
      assert((await popup.title()).includes(file));
      await canvas(popup).waitFor();
      assert.equal(await button('Preview').count(),0);
      await shot('window-'+previews.length,popup);
    }
    const cave = previews[2];
    const old = await pixels(cave);
    await click('Design');
    await field('Cavern size').fill('36');
    await field('Cavern size').press('Enter');
    await cave.waitForFunction(previous=>document.querySelector('[role="img"] canvas').toDataURL()!==previous,old);
    await region.waitForFunction(previous=>document.querySelector('[role="img"] canvas').toDataURL()!==previous,earlier);
    await click('Dock Region caves',region);
    await click('Dock Preview',previews[1]);
    await page.waitForTimeout(300);
    assert.deepEqual(previews.map(p=>p.isClosed()),[false,true,false]);
    assert.deepEqual(errors,[]);
    console.log('Verified region cuts, cave orbit and sections, three concurrent windows, live edits and docking.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-830));
    await shot('failed');
    for(const p of previews) if(!p.isClosed()) console.error((await p.locator('body').innerHTML()).slice(0,740));
    throw e;
  } finally { await browser.close(); }
}
check().catch(e=>{console.error(e);process.exitCode=1;});

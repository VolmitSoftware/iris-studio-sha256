// Use the local file preview and the Test Valley ZIP from tool/browser.cjs.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main(){
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:910}});
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  page.setDefaultTimeout(7000);
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).click();
  const field=name=>page.locator('input[name="'+name+'"]').last();
  const search=field('Search files, settings and actions');
  const shot=name=>page.screenshot({path:'build/workspace-'+name+'.png'});
  const type=async text=>{
    await page.keyboard.press('Control+k');
    await page.waitForFunction(()=>document.activeElement?.name==='Search files, settings and actions');
    await page.keyboard.type(text);
    assert.equal(await search.inputValue(),text);
  };
  const go=async text=>{
    await type(text);
    await search.press('Enter');
    await search.waitFor({state:'hidden'});
  };
  try {
    await page.goto(pathToFileURL(resolve('build/preview/index.html')).href);
    const picker=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles(resolve('build/browser.zip'));
    await button('Search everywhere').waitFor();
    await type('oak');
    await search.press('ArrowDown');
    await shot('find');
    await search.press('Enter');
    assert.equal(await field('Find a setting').inputValue(),'block');
    await page.getByText('biomes/starter.json',{exact:true}).first().waitFor();
    await go('oak_stairs');
    await go('generators/terrain.json');
    await click('Design');
    await go('structures/landmark.json');
    await click('Switch to generators/terrain.json');
    await button('Create heightmap').waitFor();
    await click('Switch to biomes/dune.json');
    assert.equal(await field('Find a setting').inputValue(),'block');
    await shot('tabs');
    await click('Close generators/terrain.json');
    assert.equal(await button('Switch to generators/terrain.json').count(),0);
    await click('Search everywhere');
    await click('Settings');
    await search.fill('rarity');
    await click('Available keys');
    assert.equal(await field('Search keys, paths and values').inputValue(),'rarity');
    await page.keyboard.press('Escape');
    await page.setViewportSize({width:390,height:844});
    await click('Open editors');
    await click('structures/landmark.json');
    await shot('phone');
    await go('Cave explorer');
    await button('Cave templates').waitFor();
    await click('Search everywhere');
    await search.fill('oak_stairs');
    await shot('mobile-search');
    await search.press('Enter');
    assert.equal(await field('Find a setting').inputValue(),'block');
    await page.waitForFunction(()=>!!window.irisCheckpoint?.());
    const snapshot=await page.evaluate(()=>JSON.parse(window.irisCheckpoint()));
    assert.equal(snapshot.editors['biomes/dune.json'].selected,'block');
    assert.equal(snapshot.editors['generators/terrain.json'],undefined);
    await page.evaluate(state=>sessionStorage.setItem('iris.reload',JSON.stringify(state)),snapshot);
    await page.reload();
    await button('Open editors').waitFor();
    assert.equal(await field('Find a setting').inputValue(),'block');
    assert.deepEqual(errors,[]);
    console.log('Verified keyboard search, optional settings, editor tabs, mobile navigation and refresh.');
  }catch(error){
    await shot('failed');
    console.error(errors,(await page.locator('body').innerText()).slice(0,350));
    throw error;
  }finally{await browser.close();}
}
main().catch(error=>{console.error(error);process.exitCode=1;});

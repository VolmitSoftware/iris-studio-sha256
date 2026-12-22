// Standalone offline test. Use a pack with more files than the tab limit.
const { chromium } = require('playwright');
const { execFileSync } = require('node:child_process');
const { pathToFileURL } = require('node:url');
const assert = require('node:assert/strict');

async function check() {
  const buffer = execFileSync('python3', ['-c', `
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer, 'w') as z:
    z.writestr('ridge/dimensions/ridge.json', '{"regions":["main"]}')
    z.writestr('ridge/regions/main.json', '{"landBiomes":["test-01"]}')
    for i in range(1, 19):
        z.writestr(f'ridge/biomes/test-{i:02}.json', json.dumps({'name':f'Biome {i}'}))
`]);
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:1380,height:870}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.setDefaultTimeout(7000);
  const button = name => page.getByRole('button',{name,exact:true}).first();
  const click = name => button(name).click();
  const file = i => 'biomes/test-' + String(i).padStart(2,'0') + '.json';
  const tab = i => button('Switch to ' + file(i));
  const snapshot = async () => {
    await page.waitForFunction(() => !!window.irisCheckpoint?.());
    return page.evaluate(() => JSON.parse(window.irisCheckpoint()));
  };
  const group = async (i, action) => {
    await tab(i).click({button:'right'});
    if (i===14) await page.screenshot({path:'build/pack-tabs-menu.png'});
    await page.getByText(action,{exact:true}).click();
  };
  try {
    await page.goto(pathToFileURL('build/preview/index.html').href);
    await page.setViewportSize({width:1960,height:1140});
    await button('Use Standard Overworld').waitFor();
    await page.getByRole('slider',{name:'Sample slice'}).waitFor();
    await page.screenshot({path:'build/welcome-template.png'});
    await page.setViewportSize({width:1380,height:870});
    const picker = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'ridge.zip',mimeType:'application/zip',buffer});
    await click('3D world');
    const halves=async()=>{
      const a=await button('Views').boundingBox(), b=await button('Pack').boundingBox();
      assert(Math.abs(a.width-b.width)<1 && a.width>95);
      assert(Math.abs(a.x+a.width+1-b.x)<1);
      return [a,b];
    };
    const views=await halves();
    await button('Refresh region').waitFor();
    const ruler=page.getByRole('slider',{name:'Region slice',exact:true});
    await ruler.waitFor();
    assert.equal(await ruler.getAttribute('aria-orientation'),'vertical');
    const limit=Number(await ruler.getAttribute('aria-valuemax'));
    await ruler.press('ArrowDown');
    await page.getByText('Y '+(limit-1),{exact:true}).waitFor();
    await ruler.press('Shift+ArrowDown');
    await page.getByText('Y '+(limit-9),{exact:true}).waitFor();
    await click('Surface');
    await page.setViewportSize({width:2560,height:1410});
    const status=page.getByText(/512 × 512 blocks.*Approximate terrain/).first();
    await status.waitFor();
    await page.waitForTimeout(200);
    const controls = await button('Save region PNG').boundingBox();
    const info = await status.boundingBox();
    assert(info.y>=controls.y+controls.height && info.y+info.height<=1410-26);
    const axis=await ruler.boundingBox();
    assert(axis.height>1150 && axis.y+axis.height<=controls.y);
    await page.screenshot({path:'build/world-tall.png'});
    await click('East region');
    await page.getByText('Preparing terrain…',{exact:true}).first().waitFor();
    await page.screenshot({path:'build/region-loading.png'});
    await ruler.waitFor();
    await page.setViewportSize({width:1380,height:870});
    await page.waitForTimeout(200);
    assert.equal(await button('Replay layers').count(),0);
    await page.screenshot({path:'build/pack-tabs-world.png'});
    await click('Pack');
    assert.deepEqual(await halves(),views);
    const search = page.locator('input[name="Search pack"]');
    await search.fill('test-');
    for (let i = 1; i <= 15; i++) await click(file(i));
    await click(file(1));
    await click(file(16));
    const first = await snapshot();
    assert.equal(Object.keys(first.editors).length,15);
    assert.ok(first.editors[file(1)]);
    assert.equal(first.editors[file(2)],undefined);
    await click('Design');
    await click('Views');
    await button('Refresh region').waitFor();
    assert.equal(await button('Open editors').count(),0);
    assert.equal(await button('Design').count(),0);
    assert.equal(await search.count(),0);
    await click('Pack');
    assert.equal((await snapshot()).file,file(16));
    assert.equal((await snapshot()).pane,'Design');
    await group(14,'Close tabs to the right');
    const right = await snapshot();
    assert.equal(right.file,file(14));
    assert.equal(Object.keys(right.editors).length,13);
    await group(11,'Close tabs to the left');
    assert.deepEqual(Object.keys((await snapshot()).editors),[11,12,13,14].map(file));
    await tab(12).click({button:'middle'});
    await group(13,'Close other tabs');
    const last = await snapshot();
    assert.deepEqual(Object.keys(last.editors),[file(13)]);
    assert.equal(last.file,file(13));
    await click('Views');
    await ruler.waitFor();
    for(const name of ['X range','Z range','Region slice']){
      await page.getByRole('slider',{name,exact:true}).press('Shift+ArrowDown');
      await page.waitForTimeout(170);
    }
    const scene=await snapshot();
    assert.equal(scene.chunkX,32);
    for (const key of ['x','y','z']) {
      assert.equal(scene.region.bounds[key][1],scene.region.limits[key][1]-8);
    }
    await click('Projects');
    await page.getByText('ridge',{exact:true}).first().waitFor();
    await page.reload();
    await page.getByText('ridge',{exact:true}).first().click();
    await ruler.waitFor();
    const restored=await snapshot();
    assert.equal(restored.chunkX,32);
    assert.deepEqual(restored.region,scene.region);
    await click('Pack');
    assert.equal((await snapshot()).file,file(13));
    assert.deepEqual(Object.keys((await snapshot()).editors),[file(13)]);
    assert.deepEqual(errors,[]);
    console.log('Verified 3D world, Pack restoration, LRU eviction and tab context actions.');
  } catch (e) {
    console.error(errors);
    await page.screenshot({path:'build/pack-tabs-failed.png'});
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(e => {console.error(e); process.exitCode = 1;});

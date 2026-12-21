// File-only test. Start with a hand-formatted resource and inspect the saved ZIP.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  const path = 'procedural/trees/canopy.json';
  const source = '{\n    "parts": [{"stem":{"length":[8,10], "taper":[[0,1.3],[0.4,0.8],[1,0.45]]}}]\n}\n';
  const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer, 'w') as z:
    z.writestr('valley/dimensions/valley.json', '{"regions":["first"]}')
    z.writestr('valley/regions/first.json', '{"landBiomes":["hills"]}')
    z.writestr('valley/biomes/hills.json','{"generators":[{"generator":"hills"}]}')
    z.writestr('valley/generators/hills.json','{}')
    z.writestr('valley/'+sys.argv[1],sys.argv[2])
    z.writestr('valley/procedural/broken.json', '{"parts":[{"stem":{"length":[1],"taper":[[],[1,0]]}}]}')
`,path,source]);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:906}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(5500);
  const button = name=>page.getByRole('button',{name,exact:true}).last();
  const click = name=>button(name).click();
  const field = name=>page.locator('input[name="'+name+'"]').first();
  const inspect = page.locator('textarea[name="JSON source"]');
  const open = async file=>{
    await field('Search pack').fill(file);
    await click(file);
    for (const key of ['parts','#1','stem']) await click(key);
  };
  const edit = async key=>{
    await field('Find a setting').fill(key);
    await click('Details '+key);
    await click('Edit curve');
  };
  const drag = async (to, value)=>{
    const graph = page.getByRole('img',{name:'taper curve'});
    const {x,y,width} = await graph.boundingBox();
    const move = (t,v)=>page.mouse.move(x+(8+560*t)*width/576,y+(8+164*(1-v/1.3))*width/576,{steps:4});
    await move(.4,.8);
    await page.mouse.down();
    await move(to,value);
    await page.waitForFunction(()=>document.querySelector('input[name="Position 2"]').value!=='0.4');
    await page.mouse.up();
    const point = await Promise.all(['Position 2','Value 2'].map(async key=>Number(await field(key).inputValue())));
    assert(Math.abs(point[0]-Math.min(to,.999))<.004);
    assert(Math.abs(point[1]-value)<.02);
    return point;
  };
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const picker = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'valley.zip',mimeType:'application/zip',buffer});
    await click('Pack');
    await open(path);
    await edit('taper');
    await drag(1.08,.3);
    await click('Cancel');
    await click('Source');
    assert(await inspect.evaluate(el=>el.readOnly));
    assert.equal(await inspect.inputValue(),source);
    await click('Selection');
    await page.getByText('/parts/0/stem/taper',{exact:true}).waitFor();
    assert.deepEqual(JSON.parse(await inspect.inputValue())[1],[.4,.8]);
    await click('Settings');
    await edit('taper');
    const point = await drag(.68,1.1);
    await page.screenshot({path:'build/curve-drag.png'});
    await click('Apply taper');
    await click('Source');
    const current = async()=>JSON.parse(await inspect.inputValue()).parts[0].stem.taper[1];
    assert.deepEqual(await current(),point);
    await click('Undo');
    assert.equal(await inspect.inputValue(),source);
    await click('Redo');
    assert.deepEqual(await current(),point);
    await page.setViewportSize({width:390,height:844});
    await page.screenshot({path:'build/curve-source-mobile.png'});
    assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
    await page.setViewportSize({width:1360,height:906});
    await click('Export dimension');
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    const file = await (await download).path();
    const exported = JSON.parse(execFileSync('unzip',['-p',file,'*'+path]));
    assert.deepEqual(exported.parts[0].stem.taper[1],point);
    await click('Pack');
    await open('procedural/broken.json');
    for (const [key,reset] of [['length','Reset range'],['taper','Reset points']]) {
      await edit(key);
      await click(reset);
      await click('Apply '+key);
    }
    assert.deepEqual(errors,[]);
    console.log('Curve edits, cancel, history, source, ZIP and malformed inputs passed',point);
  } catch(e) {
    await page.screenshot({path:'build/curve-failure.png'});
    console.error(errors);
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

// Use an already running, disposable desktop share of the supplied ZIP.
const {chromium} = require('playwright');
const {readFileSync} = require('node:fs');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

async function main() {
  const code = readFileSync(process.env.IRIS_PREVIEW_FILE,'utf8').trim();
  assert(/^IRP1\.\d+\.[A-Za-z0-9_-]{43}$/.test(code));
  const [,port,secret] = code.split('.');
  const url = 'http://127.0.0.1:'+port+'/iris/v1/preview';
  const request = (origin='null') => fetch(url,{
    method:'POST',body:JSON.stringify({project:'wrong'}),
    headers:{origin,'content-type':'application/json',authorization:'Bearer '+secret},
  });
  assert.equal((await request('https://untrusted.invalid')).status,403);
  assert.equal((await request()).status,409);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1360,height:920}});
  page.setDefaultTimeout(10000);
  const errors=[],maps=[];
  page.on('request',r=>{
    if(r.url()!==url || r.method()!=='POST') return;
    const data=r.postDataJSON();
    if(data.map) maps.push(data);
  });
  const idle=()=>page.getByRole('button',{name:'End preview link',exact:true}).first().waitFor({timeout:98000});
  page.on('pageerror',e=>errors.push(e.name));
  await page.route('**/*',r=> r.request().url().startsWith('file:') || r.request().url()===url ?
    r.continue() : r.abort());
  const click = name=>page.getByRole('button',{name,exact:true}).last().click();
  const wait = re=>page.getByText(re).first().waitFor({timeout:98000});
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const pick=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await pick).setFiles(process.env.IRIS_PREVIEW_PACK);
    const fromMap=process.env.IRIS_PAIR_FROM_MAP==='1';
    await click(fromMap?'Position':'3D world');
    await click('Pair desktop preview');
    await page.getByLabel('Preview code',{exact:true}).last().fill(code);
    await click('Connect preview');
    if(fromMap) {
      await idle();
      await wait(/Iris · Desktop/);
      assert.equal(maps.at(-1).seed,1337);
      await click('3D world');
    }
    await wait(/Desktop connected|Cannot reach|projects differ|Preview unavailable/);
    await page.getByText('Desktop connected',{exact:true}).first().waitFor();
    assert.equal((await request()).status,401);
    await wait(/Chunk 0, 0.*Seed 1337/);
    const image = page.locator('[aria-label^="Iris chunk at Y"] canvas').first();
    const before=await image.evaluate(c=>c.toDataURL());
    await click('Rotate');
    await page.waitForFunction(data => document.querySelector('canvas')?.toDataURL() !== data,before);
    const fill=(name,value)=>page.getByLabel(name,{exact:true}).last().fill(value);
    await fill('Slice at Y','22');
    await click('Surface');
    await fill('Chunk X','-7');
    await fill('Chunk Z','12');
    await fill('World seed','-246');
    await click('Generate chunk');
    await wait(/Chunk -7, 12.*Seed -246/);
    await page.screenshot({path:'build/paired-chunk.png'});
    const download = page.waitForEvent('download');
    await click('Save screenshot');
    assert((await download).suggestedFilename().endsWith('-7-12.png'));
    await click('Biomes');
    await idle();
    await wait(/Noise by rarity or list weight/);
    await wait(/Iris · Desktop/);
    assert.equal(maps.at(-1).seed,-246);
    assert.equal(maps.at(-1).map.size,640);
    await click('Both');
    await idle();
    assert.equal(maps.at(-1).map.display,'BOTH');
    await click('Regions');
    await idle();
    await wait(/Region noise in view/);
    const edit=page.getByRole('button',{name:/^Edit regions\/.+\.json$/}).first();
    const file=(await edit.getAttribute('aria-label')).slice(5);
    const row=edit.locator('xpath=preceding::*[@role="button" or self::button][1]');
    await row.click();
    await idle();
    assert.equal(maps.at(-1).map.highlight,file);
    await click('Clear highlight');
    await idle();
    await click('Preview region');
    await click(file.slice(8,-5));
    await idle();
    assert.equal(maps.at(-1).map.region,file.slice(8,-5));
    await click('Position');
    await fill('Block X','-512');
    await fill('Block Z','123');
    await click('Go to position');
    await idle();
    assert.equal(maps.at(-1).map.x,-512);
    assert.equal(maps.at(-1).map.z,123);
    await page.screenshot({path:'build/paired-region.png'});
    await click('Position');
    const saveMap=page.waitForEvent('download');
    await click('Save map');
    const png=readFileSync(await (await saveMap).path());
    assert.equal(png.subarray(1,4).toString(),'PNG');
    assert.equal(png.readUInt32BE(16),640);
    await page.keyboard.press('Escape');
    await click('Height');
    await click('Land biomes');
    await click('Rivers');
    await idle();
    await wait(/Water features/i);
    assert.equal(maps.at(-1).map.layer,'RIVER');
    await click('Edit hydrology');
    await click('Sample water');
    await idle();
    await page.getByRole('button',{name:'Save water image',exact:true}).last().waitFor();
    assert.equal(maps.at(-1).map.size,384);
    await click('Rivers map');
    await idle();
    await click('End preview link');
    await wait(/Assignment sketch.*offline/);
    await click('3D world');
    await page.getByRole('button',{name:'Pair desktop preview',exact:true}).last().waitFor();
    assert.deepEqual(errors,[]);
    console.log('Verified project matching, origin refusal, one-use preview pairing, generation, rotation, slicing, PNG, map labels, picks, region selection, layer changes, water and offline fallback.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-620));
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});

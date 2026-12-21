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
  const errors=[];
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
    await click('3D world');
    await click('Pair desktop preview');
    await page.getByLabel('Preview code',{exact:true}).last().fill(code);
    await click('Connect preview');
    await wait(/Desktop connected|Cannot reach|projects differ|Preview unavailable/);
    await page.getByText('Desktop connected',{exact:true}).first().waitFor();
    assert.equal((await request()).status,401);
    await wait(/Chunk 0, 0.*Seed 1337/);
    const image = page.locator('img[alt="Generated chunk"]').first();
    const before=await image.getAttribute('src');
    await click('Rotate');
    assert(before!==await image.getAttribute('src'));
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
    await click('End preview link');
    await page.getByRole('button',{name:'Pair desktop preview',exact:true}).last().waitFor();
    assert.deepEqual(errors,[]);
    console.log('Verified project matching, origin refusal, one-use preview pairing, generation, rotation, slicing, PNG and disconnect.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-620));
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});

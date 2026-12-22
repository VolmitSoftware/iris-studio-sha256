// Run against an isolated Studio desktop share of Test Valley. Include the
// optional island expression and coast image map for scalar field coverage.
const {chromium} = require('playwright');
const {readFileSync} = require('node:fs');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

async function main() {
  const code = readFileSync(process.env.IRIS_PREVIEW_FILE,'utf8').trim();
  assert(/^IRP1\.\d+\.[A-Za-z0-9_-]{43}$/.test(code));
  const url = 'http://127.0.0.1:'+code.split('.')[1]+'/iris/v1/preview';
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1360,height:920}});
  page.setDefaultTimeout(10000);
  const errors=[],sent=[];
  page.on('pageerror',e=>errors.push(e.name));
  page.on('request',r=>{
    if(r.url()!==url || r.method()!=='POST') return;
    const data=r.postDataJSON();
    if (!data.project && !data.stop) sent.push(data);
  });
  await page.route('**/*',r=> r.request().url().startsWith('file:') || r.request().url()===url ?
    r.continue() : r.abort());
  const click = name=>page.getByRole('button',{name,exact:true}).last().click();
  const wait = re=>page.getByText(re,{exact:true}).first().waitFor();
  const enter = async(name,value)=>{
    const input=page.locator('input[name="'+name+'"]').first();
    await input.fill(value);
    await input.press('Enter');
  };
  const idle = ()=>page.getByRole('button',{name:'End preview link',exact:true}).first().waitFor({timeout:98000});
  const sample = async (button,kind,expectation) => {
    const before=sent.length;
    await click(button);
    await idle();
    const data=sent.at(-1);
    assert(sent.length>before);
    assert.equal(data.tool,kind);
    const text=await page.locator('body').innerText();
    assert(!text.includes('FormatException'));
    if(expectation) await wait(expectation);
    console.log('Verified',button,data.path || 'combined');
  };
  const shot = name=>page.screenshot({path:'build/paired-'+name+'.png'});
  try {
    await page.goto(pathToFileURL(resolve('build/preview/index.html')).href);
    const pick=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await pick).setFiles(process.env.IRIS_PREVIEW_PACK);
    await click('Noise');
    await click('Pair desktop preview');
    await page.getByLabel('Preview code',{exact:true}).last().fill(code);
    await click('Connect preview');
    await idle();
    assert.equal(sent.length,0);
    await click('View');
    await enter('Center X','-525');
    await enter('Preview seed','-84');
    await sample('Sample with Iris','noise','Iris');
    assert.equal(sent.at(-1).x,-525);
    assert.equal(sent.at(-1).seed,-84);
    await shot('noise');
    if(process.env.IRIS_SCALAR_MAPS) {
      await click('expressions/island.json');
      await sample('Sample with Iris','noise','Iris');
      assert.equal(sent.at(-1).path,'expressions/island.json');
      await click('Image maps');
      await sample('Sample with Iris','noise','Iris samples');
      assert.equal(sent.at(-1).path,'image-maps/coast.json');
      await shot('image');
    }
    await click('Cave explorer');
    await click('Cave design');
    await sample('Sample design','cave',/Iris.*halls.*seed/);
    await sample('Combined carving','cave',/Iris.*Combined carving.*seed/);
    await click('Difference');
    await shot('caves');
    await click('Jigsaw replay');
    await enter('Assembly seed','-11');
    await sample('Assemble','assembly',/Iris\s+·/);
    assert.equal(sent.at(-1).layout,-11);
    await click('Textured model');
    await shot('assembly');
    await click('Object designer');
    await click('Variants');
    await enter('Preview seed','-123');
    await sample('Generate variants','models',/Iris · \d+ variants/);
    assert.equal(sent.at(-1).seed,-123);
    await shot('models');
    await click('Objects');
    await sample('Render model','models');
    assert.equal(sent.at(-1).path,'objects/landmark.iob');
    const index=sent.length;
    await click('Compare objects');
    await page.getByText('Iris',{exact:true}).first().waitFor({timeout:98000});
    assert.equal(sent.length-index,1);
    assert.equal(sent[index].tool,'models');
    assert(sent[index].path.startsWith('procedural/'));
    assert.equal(sent[index].seed,null);
    await shot('compare');
    await click('Objects');
    await click('End preview link');
    await click('Compare objects');
    await wait('Sketch');
    await click('Cave explorer');
    await wait(/Shape sketch/);
    await click('Noise');
    await wait('Sketch');
    assert.deepEqual(errors,[]);
    console.log('Verified disconnect and return to local sketches.');
  } catch(e) {
    console.error(errors, sent.at(-1), (await page.locator('body').innerText()).slice(0,560));
    await shot('tool-failure');
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});

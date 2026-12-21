// Exercise real IndexedDB saves and offline archive export.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const {execFileSync} = require('node:child_process');
const assert = require('node:assert/strict');

async function main() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1380,height:870}});
  page.setDefaultTimeout(6000);
  const errors=[];
  page.on('pageerror', e=>errors.push(e.message));
  const click = name=>page.getByRole('button',{name,exact:true}).last().click();
  const input = name=>page.locator('input[name="'+name+'"]').first();
  const saved = ()=>page.getByText('Draft saved',{exact:true}).first().waitFor();
  const reopen = async()=>{
    await saved();
    await page.reload();
    await page.getByText(/cloud-forest/).first().click();
    await click('World settings');
    await click('History');
  };
  const rename = async name=>{
    await click('World settings');
    await input('name').fill(name);
    await input('name').press('Enter');
    await click('World settings');
    await click('History');
  };
  const nameVersion = async name=>{
    await click('Name version');
    await page.getByLabel('Version name',{exact:true}).first().fill(name);
    await click('Save version');
    await saved();
  };
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    await click('Create dimension');
    await page.getByLabel('Dimension name',{exact:true}).first().fill('Cloud Forest');
    await click('Review');
    await click('Create project');
    await click('World settings');
    await click('History');
    await nameVersion('First coast');
    await rename('Moon coast');
    await nameVersion('Moon');
    await reopen();
    await click('Review First coast');
    await page.getByText(/Moon coast.*Cloud Forest/).first().waitFor();
    await page.screenshot({path:'build/revisions.png'});
    await click('Restore this file');
    await click('Undo');
    await reopen();
    await click('Next revision');
    await click('World settings');
    assert.equal(await input('name').inputValue(),'Cloud Forest');
    await click('Undo');
    await click('Undo');
    await rename('Birch trees');
    await reopen();
    await click('Review Moon');
    await page.getByText(/Birch trees.*Moon coast/).first().waitFor();
    const download = page.waitForEvent('download');
    await click('Save version ZIP');
    const path = await (await download).path();
    const unzip = (...args)=>execFileSync('unzip',args,{encoding:'utf8'});
    assert.doesNotMatch(unzip('-Z1',path),/history|journal|bookmark/i);
    assert.equal(JSON.parse(unzip('-p',path,'cloud-forest/dimensions/cloud-forest.json')).name,'Moon coast');
    await click('Restore version');
    await click('World settings');
    assert.equal(await input('name').inputValue(),'Moon coast');
    assert.deepEqual(errors,[]);
    console.log('Verified version history, saved cursor, branching, file restore and clean historical ZIP.');
  } catch(e) {
    console.error(errors, (await page.locator('body').innerText()).slice(-1100));
    throw e;
  } finally {
    await browser.close();
  }
}
main().catch(e=>{console.error(e);process.exitCode=1;});

// A launch opens the pairing form without contacting a server or passing a code.
const {chromium} = require('playwright');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    const page=await browser.newPage({offline:true,viewport:{width:1120,height:820}});
    const errors=[],requests=[];
    page.setDefaultTimeout(9000);
    page.on('pageerror',e=>errors.push(e.message));
    page.on('request',r=>{if(r.url().includes('/iris/v1/')) requests.push(r.url());});
    const url=pathToFileURL(resolve('build/hosting/index.html')).href;
    await page.goto(url+'#connect');
    const input=page.getByLabel('Studio code',{exact:true}).last();
    await input.waitFor();
    assert.equal(await input.inputValue(),'');
    assert.equal(page.url(),url);
    await page.getByRole('button',{name:'Cancel',exact:true}).last().click();
    await page.reload();
    await page.getByRole('button',{name:'Connect to server',exact:true}).last().waitFor();
    assert.equal(await input.count(),0);
    await page.evaluate(() => { location.hash = 'connect'; });
    await input.waitFor();
    assert.equal(await input.inputValue(),'');
    assert.equal(page.url(),url);
    await page.getByRole('button',{name:'Cancel',exact:true}).last().click();
    await page.evaluate(() => { location.hash = 'connect?code=ignored'; });
    await page.waitForFunction(() => location.hash === '#connect?code=ignored');
    assert.equal(await input.count(),0);
    assert.deepEqual(requests,[]);
    assert.deepEqual(errors,[]);
    console.log('Verified local launch, empty pairing review, no exchange and clean reload.');
  } finally {
    await browser.close();
  }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});

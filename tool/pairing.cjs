// Uses a disposable Studio code from an already running local Iris instance.
const {chromium} = require('playwright');
const {readFileSync,existsSync} = require('node:fs');
const {pathToFileURL} = require('node:url');
const {execFileSync} = require('node:child_process');
const {writeFileSync} = require('node:fs');
const {resolve,dirname} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  const file = process.env.IRIS_PAIR_FILE;
  assert(file,'Set IRIS_PAIR_FILE to the single-use .pair file.');
  const code = readFileSync(file,'utf8').trim();
  const {directUrl,tokenId,secret,folders:[key]} = JSON.parse(Buffer.from(code.slice(5),'base64url'));
  assert(/^http:\/\/127\.0\.0\.1:\d+$/.test(directUrl));
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1360,height:906}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.name));
  page.on('response', r => {if (r.url().startsWith(directUrl)) console.log(r.status(),new URL(r.url()).pathname);});
  page.on('requestfailed', r=>console.log('Failed request',r.failure().errorText));
  await page.route('**/*', route=>{
    const url=route.request().url();
    return url.startsWith('file:') || url.startsWith(directUrl+'/iris/v1/') ? route.continue() : route.abort();
  });
  const button = name => page.getByRole('button',{name,exact:true}).last();
  const click = name => button(name).click();
  page.setDefaultTimeout(9000);
  let bearer;
  page.on('request',r=>{
    if (r.url()===directUrl+'/iris/v1/project') bearer = r.headers().authorization?.slice(7);
  });
  const original=new Map();
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    await click('Connect to server');
    const chooser=page.waitForEvent('filechooser');
    await click('Open .pair file');
    await (await chooser).setFiles(file);
    await click('Open server draft');
    await click('Server snapshot');
    assert(!existsSync(file));
    await click('Check for updates');
    await page.getByText('Your draft includes the latest server changes.').waitFor();
    const replay=await fetch(directUrl+'/iris/v1/pair',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({tokenId,secret})});
    assert.equal(replay.status,410);
    const unauth=await fetch(directUrl+'/iris/v1/project');
    assert.equal(unauth.status,401);
    await click('Mark reviewed');
    await click('World settings');
    const input = page.locator('input[name="name"]').first();
    await input.fill('Local Highlands');
    await input.press('Enter');
    await page.getByText('Draft saved',{exact:true}).first().waitFor();
    await click('Server snapshot');
    const fixture=process.env.IRIS_DISPOSABLE_FIXTURE;
    if (fixture) {
      // Only opt into writes for a disposable, explicitly selected test copy.
      assert.equal(key,'standard');
      const root=resolve(fixture);
      assert.equal(root,resolve(dirname(file),'packs/standard'));
      assert(root.includes('/instances/iris-editor-paper-26-4/'));
      for (const type of ['dimensions/standard','regions/starter']) {
        const target=resolve(root,type+'.json');
        const bytes=readFileSync(target);
        original.set(target,bytes);
        writeFileSync(target,JSON.stringify({...JSON.parse(bytes),name:'Incoming Highlands'}));
      }
      await click('Check for updates');
      await page.getByText(/Conflict .*Update/).first().waitFor();
      await page.getByText(/Local Highlands.*Incoming Highlands/).first().waitFor();
      await click('Compare regions/starter.json');
      await page.setViewportSize({width:390,height:844});
      await page.waitForFunction(()=>document.body.scrollWidth<=innerWidth);
      await page.screenshot({path:'build/pair-phone.png'});
      await page.setViewportSize({width:1360,height:906});
      await click('Import selected (1)');
      await click('Undo');
      await click('Redo');
      await click('Server snapshot');
    }
    await click('Disconnect');
    await click('Export dimension');
    const download=page.waitForEvent('download');
    await click('Save ZIP');
    const zip=await (await download).path();
    const read=entry=>execFileSync('unzip',['-p',zip,...entry],{maxBuffer:256<<20});
    assert.equal(JSON.parse(read([key+'/dimensions/'+key+'.json'])).name,'Local Highlands');
    if(fixture) assert.equal(JSON.parse(read([key+'/regions/starter.json'])).name,'Incoming Highlands');
    const files=read([]);
    assert(bearer && [secret,bearer,tokenId].every(value=>!files.includes(value)));
    const storage=JSON.stringify(await page.context().storageState({indexedDB:true}));
    assert([secret,bearer,tokenId].every(value=>!storage.includes(value)));
    await page.reload();
    await page.getByText(new RegExp(key)).first().click();
    await click('World settings');
    assert.equal(await input.inputValue(),'Local Highlands');
    assert.equal(await button('Server snapshot').count(),0);
    console.log('Single-use pairing, snapshot refresh, local save and clean ZIP passed.');
    assert.deepEqual(errors,[]);
  } catch(e) {
    console.log((await page.locator('body').innerText()).replace(/IRS1\.\S+/g,'').slice(-700));
    throw e;
  } finally {
    for(const [target,bytes] of original) writeFileSync(target,bytes);
    await browser.close();
  }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});

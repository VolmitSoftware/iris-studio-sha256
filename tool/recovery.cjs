// Exercise a delayed IndexedDB acknowledgement and aborted draft writes offline.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:906}});
  page.setDefaultTimeout(6000);
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  const button = name=>page.getByRole('button',{name,exact:true}).last();
  const click = name=>button(name).click();
  const projects = async()=>{await click('Projects');};
  const name = page.locator('input[name="name"]').first();
  const rename = async(value, mode)=>{
    await page.evaluate(mode=>window.writeMode=mode,mode);
    await name.fill(value);
    await name.press('Enter');
  };
  const saved = ()=>page.getByText('Draft saved',{exact:true}).waitFor();
  await page.addInitScript(()=>{
    const original = IDBDatabase.prototype.transaction;
    IDBDatabase.prototype.transaction = function(...args) {
      const tx = original.apply(this,args);
      if (tx.mode==='readwrite' && tx.objectStoreNames.contains('files')) {
        if (window.writeMode==='abort') queueMicrotask(()=>tx.abort());
        if (window.writeMode==='hold') {
          const descriptor = Object.getOwnPropertyDescriptor(IDBTransaction.prototype,'oncomplete');
          Object.defineProperty(tx,'oncomplete',{set(callback) {
            descriptor.set.call(tx,event=>{window.releaseSave=()=>callback.call(tx,event);});
          }});
        }
      }
      return tx;
    };
  });
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    await click('Create dimension');
    await page.getByLabel('Dimension name',{exact:true}).first().fill('Snow Bay');
    await click('Review');
    await click('Create project');
    await button('Search everywhere').waitFor();
    await page.keyboard.press('Control+e');
    await saved();
    await rename('Coast','hold');
    await projects();
    await click('Keep editing');
    await page.evaluate(()=>window.releaseSave());
    await saved();
    assert.equal(await name.inputValue(),'Coast');
    await rename('Harbour','abort');
    await click('Unsaved');
    await click('Keep editing');
    await projects();
    await click('Retry save');
    await button('Save recovery ZIP').waitFor();
    await page.setViewportSize({width:390,height:844});
    await page.screenshot({path:'build/unsaved-mobile.png'});
    assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
    const event = page.waitForEvent('download');
    await click('Save recovery ZIP');
    const file = await event;
    assert.equal(file.suggestedFilename(),'snow-bay-recovery.zip');
    const raw = execFileSync('unzip',['-p',await file.path(),'snow-bay/dimensions/snow-bay.json']);
    assert.equal(JSON.parse(raw).name,'Harbour');
    await button('Close after backup').waitFor();
    await click('Keep editing');
    await page.setViewportSize({width:1360,height:906});
    await button("Export dimension").waitFor();
    await projects();
    await page.evaluate(()=>window.writeMode='ok');
    await click('Retry save');
    await page.getByText('snow-bay',{exact:true}).first().click();
    await name.waitFor();
    assert.equal(await name.inputValue(),'Harbour');
    await rename('Inlet','hold');
    await projects();
    await page.getByText('Saving draft',{exact:true}).waitFor();
    await page.evaluate(()=>window.releaseSave());
    await page.getByText('snow-bay',{exact:true}).first().click();
    await name.waitFor();
    assert.equal(await name.inputValue(),'Inlet');
    assert.deepEqual(errors,[]);
    console.log('Verified delayed saves, interrupted switches, storage failure, ZIP recovery, retry and reopening.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-1000));
    await page.screenshot({path:'build/recovery-failure.png'});
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

// Export the browser snapshot offline and exercise the real Git reader.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve,join}=require('node:path');
const {execFileSync}=require('node:child_process');
const fs=require('node:fs');
const assert=require('node:assert/strict');

async function main(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const dir=fs.mkdtempSync(resolve('build/git-check-'));
  const page=await browser.newPage({offline:true,viewport:{width:1360,height:920}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(8500);
  const click=name=>page.getByRole('button',{name,exact:true}).last().click();
  const git=(...args)=>execFileSync('git',args,{cwd:dir});
  try{
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const chooser=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles(resolve('build/tools.zip'));
    await click('Export dimension');
    await click('Git handoff');
    const pending=page.waitForEvent('download');
    await click('Save Git bundle');
    const bundle=resolve('build/river-fields.bundle');
    await (await pending).saveAs(bundle);
    assert(!errors.length);
    git('clone','--quiet',bundle,'copy');
    git('-C','copy','fsck','--strict');
    git('-C','copy','bundle','verify',bundle);
    const zip=resolve('build/tools.zip');
    execFileSync('unzip',['-q',zip,'-d',dir]);
    const original=join(dir,'river-fields');
    const expected=fs.readdirSync(original,{recursive:true}).filter(s=>fs.statSync(join(original,s)).isFile()).sort();
    const files=git('-C','copy','ls-files','-z').toString().split('\0').filter(Boolean).sort();
    assert.deepEqual(files,expected);
    for(const file of files) assert(fs.readFileSync(join(original,file)).equals(fs.readFileSync(join(dir,'copy',file))),file);
    if(fs.existsSync('build/night-watch.iris')){
      await page.reload();
      const compiled=page.waitForEvent('filechooser');
      await click('Open ZIP');
      await (await compiled).setFiles(resolve('build/night-watch.iris'));
      await click('Entities and loot');
      await page.getByRole('button',{name:'entities/rangers.json',exact:true}).first().waitFor();
    }
    console.log(files.length+' files match in the offline bundle, clone and strict verification passed.');
  }catch(e){
    console.error(errors,(await page.locator('body').innerText()).slice(-800));
    throw e;
  }finally{
    await browser.close();
    fs.rmSync(dir,{recursive:true,force:true});
  }
}
main().catch(e=>{console.error(e);process.exitCode=1;});

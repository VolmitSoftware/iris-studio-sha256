const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const {execFileSync}=require('node:child_process');
const assert=require('node:assert/strict');

async function main(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1320,height:900}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(5000);
  const click=name=>page.getByRole('button',{name,exact:true}).last().click();
  const fill=(name,v)=>page.getByLabel(name,{exact:true}).last().fill(v);
  const download=async(name,path)=>{
    const pending=page.waitForEvent('download');
    await click(name);
    await (await pending).saveAs(path);
  };
  const save=async name=>{
    await click('Save as template');
    await fill('Template name',name);
    await fill('Collection','Uplands');
    await click('Parameter name');
    await click('Save template');
    await page.getByText('Saved '+name+' in My templates.').first().waitFor();
  };
  try {
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Brook');
    await click('Foundation');
    await click('Rolling hills');
    await click('Review');
    await click('Create project');
    await click('World settings');
    await page.locator('input[name="Search pack"]').first().fill('biomes/starter.json');
    await click('biomes/starter.json');
    await click('Manage resource');
    await save('Grassy hills');
    await click('Overview');
    await click('My templates');
    await click('Favorite Grassy hills');
    await click('Favorites');
    await click('Open template Grassy hills');
    await download('Export template ZIP','build/hills-template.zip');
    await fill('New resource key','autumn');
    await fill('name','Autumn hills');
    await click('Choose placement');
    await click('regions/starter.json');
    await page.screenshot({path:'build/template-use.png'});
    await click('Add to project');
    await click('Export dimension');
    await save('Entire world');
    await page.reload();
    await click('My templates');
    await page.screenshot({path:'build/template-list.png'});
    await click('Open template Entire world');
    await fill('New dimension key','woodlands');
    await fill('name','Woodlands');
    await click('Create from template');
    await click('Export dimension');
    await download('Save ZIP','build/woodlands.zip');
    const read=path=>JSON.parse(execFileSync('unzip',['-p','build/woodlands.zip','woodlands/'+path],{encoding:'utf8'}));
    assert.equal(read('dimensions/woodlands.json').name,'Woodlands');
    const biome=read('biomes/autumn.json');
    assert.equal(biome.name,'Autumn hills');
    assert.deepEqual(read('regions/starter.json').landBiomes,['starter','autumn']);
    assert.equal(biome.generators[0].generator,'terrain-2');
    assert.equal(read('biomes/starter.json').generators[0].generator,'terrain');
    await click('Overview');
    await click('My templates');
    const choose=page.waitForEvent('filechooser');
    await click('Import template ZIP');
    await (await choose).setFiles(resolve('build/hills-template.zip'));
    await page.getByText('Imported',{exact:true}).first().waitFor();
    await click('Open template Grassy hills');
    await click('Organize');
    await click('Remove template');
    await click('Confirm removal');
    await page.getByText('Grassy hills',{exact:true}).first().waitFor();
    assert.deepEqual(errors,[]);
    console.log('Verified template storage, favorites, imported bundle, independent project and retargeted biome dependencies.');
  }catch(e){
    console.error(errors,(await page.locator('body').innerText()).slice(-1500));
    throw e;
  }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

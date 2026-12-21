const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const {execFileSync}=require('node:child_process');
const assert=require('node:assert/strict');
async function main(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1440,height:912}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(4500);
  const click=async name=>{
    const button=page.getByRole('button',{name,exact:true}).last();
    if(await button.count())return button.click();
    await page.getByText(name,{exact:true}).last().click();
  };
  const fill=(name,v)=>page.getByLabel(name,{exact:true}).last().fill(v);
  const submit=async(name,v)=>{
    const input=page.locator('input[name="'+name+'"]').first();
    await input.fill(v);
    await input.press('Enter');
  };
  const choose=async(name,v)=>{
    await click('Choose '+name);
    await page.locator('input[name="Search choices"]').first().fill(v);
    await click(v);
  };
  try{
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Night Watch');
    if(process.env.IRIS_MODEL){
      await click('Structures');
      const chooser=page.waitForEvent('filechooser');
      await click('Import a fixed model (.iob)');
      await (await chooser).setFiles(resolve(process.env.IRIS_MODEL));
    }
    await click('Review');
    await click('Create project');
    await click('Entities and loot');
    await click('Create spawn group');
    await click('Night patrol');
    await fill('Spawn key','rangers');
    await fill('Name tag','Ranger');
    await click('Replace vanilla drops');
    await choose('Spawn in','biomes/starter.json');
    await choose('Drop item','minecraft:amethyst_shard');
    await page.screenshot({path:'build/population-setup.png'});
    await click('Create linked resources');
    await submit('spawns 1 rarity','3');
    await submit('Light max','7');
    await click('Night');
    await page.screenshot({path:'build/population-group.png'});
    await click('Follow entities/rangers.json');
    await choose('Helmet','minecraft:iron_helmet');
    await submit('helmet rarity','2');
    await page.screenshot({path:'build/population-entity.png'});
    await click('Follow loot/rangers.json');
    await click('Add supplies');
    await submit('maxPicked','3');
    await submit('Drop 1 maxAmount','7');
    await page.screenshot({path:'build/population-loot.png'});
    if(process.env.IRIS_MODEL){
      await click('Create spawn group');
      await click('Cave spiders');
      await fill('Spawn key','web');
      await click('Use object marker');
      await click('Initial population');
      await click('Create linked resources');
      await submit('exhaustionChance','0.25');
      await click('Tag placement block');
      await page.getByRole('button',{name:/biomes\/starter.json.*#1/}).first().click();
      await page.getByText('Blocks in this placement',{exact:true}).first().waitFor();
      await page.screenshot({path:'build/population-marker.png'});
      await page.getByRole('button',{name:/^Mark /}).first().click();
    }
    await click('Export dimension');
    const download=page.waitForEvent('download');
    await click('Save ZIP');
    await (await download).saveAs('build/night-watch.zip');
    const read=path=>JSON.parse(execFileSync('unzip',['-p','build/night-watch.zip','night-watch/'+path+'.json'],{encoding:'utf8'}));
    const group=read('spawners/rangers');
    assert.deepEqual(group.timeBlock,{startHour:18,endHour:6});
    assert.deepEqual(group.allowedLightLevels,{min:0,max:7});
    assert.equal(group.spawns[0].rarity,3);
    assert.deepEqual(read('biomes/starter').entitySpawners,['rangers']);
    assert.equal(read('entities/rangers').helmet.type,'minecraft:iron_helmet');
    assert.equal(read('entities/rangers').helmet.rarity,2);
    assert.equal(read('entities/rangers').customName,'Ranger');
    const loot=read('loot/rangers').loot;
    assert.equal(loot[0].type,'minecraft:amethyst_shard');
    assert.equal(loot[0].maxAmount,7);
    assert.equal(loot.length,4);
    if(process.env.IRIS_MODEL){
      assert.equal(read('biomes/starter').objects[0].markers[0].marker,'web');
      assert.equal(read('markers/web').exhaustionChance,.25);
      assert.equal(read('spawners/web').initialSpawns[0].entity,'web');
    }
    assert.deepEqual(errors,[]);
    console.log('Verified spawn windows, per-biome placement, equipment, loot and object markers.');
  }catch(e){
    console.error(errors,(await page.locator('body').innerText()).slice(-1500));
    throw e;
  }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

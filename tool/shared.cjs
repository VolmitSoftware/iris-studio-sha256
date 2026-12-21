const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const {execFileSync}=require('node:child_process');
const assert=require('node:assert/strict');
async function main(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1410,height:916}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(7000);
  const click=name=>page.getByRole('button',{name,exact:true}).last().click();
  const fill=(s,v)=>page.getByLabel(s,{exact:true}).last().fill(v);
  const submit=async(s,v)=>{
    const field=page.locator('input[name="'+s+'"]').first();
    await field.fill(v);
    await field.press('Enter');
  };
  try{
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const pick=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await pick).setFiles(resolve('build/amber-hills.zip'));
    await click('Blocks and mods');
    await click('New blocks');
    await fill('Resource key','stair');
    await click('Create blocks');
    await click('Edit block and states');
    await fill('Find a block','oak_stairs');
    await click('oak_stairs');
    await click('east');
    await click('Use block');
    await click('Choose State facing');
    await click('south');
    await click('Choose backup');
    await fill('Find a block','cobblestone');
    await click('cobblestone');
    await click('Use block');
    await page.screenshot({path:'build/block-design.png'});
    await click('New block');
    await fill('Resource key','upper');
    await click('Create blocks');
    await click('Edit block and states');
    await click('Pack blocks (2)');
    assert.equal(await page.getByRole('button',{name:'stone',exact:true}).count(),0);
    await fill('Find a block','stair');
    await click('stair');
    await page.getByText('Inherits minecraft:oak_stairs[facing=south]',{exact:true}).waitFor();
    await click('top');
    await click('Use block');
    await click('Open blocks/stair.json');
    await page.getByText(/Used by.*1/i).first().waitFor();
    await click('Views');
    await click('Blocks and mods');
    await click('New in Blocks and mods');
    await click('mods');
    await fill('Resource key','season');
    await click('Create mods');
    await submit('overrideFluidHeight','71');
    await click('Add biomeReplacers');
    // Large template libraries virtualize rows outside the visible choices.
    const choose = async key => {
      await page.locator('input[name="Search choices"]').last().fill(key);
      await click(key);
    };
    await choose('starter');
    await choose('pines');
    await click('Inject biome');
    await choose('regions/starter.json');
    await choose('biomes/amber.json');
    await click('Replace blocks');
    await fill('Find a block','oak_log');
    await click('oak_log');
    await click('x');
    await click('Use block');
    await fill('Find a block','birch_log');
    await click('birch_log');
    await click('Use block');
    await submit('Block rule 1 chance','0.75');
    await click('Place object in biome');
    await page.locator('input[name="Search choices"]').last().fill('biomes/pines.json');
    await click('biomes/pines.json');
    await page.locator('input[name="Search choices"]').last().fill('procedural/trees/canopy.json');
    await click('procedural/trees/canopy.json');
    await submit('Biome 1 placement 1 density','3');
    await click('Place object in region');
    await choose('regions/north.json');
    await page.locator('input[name="Search choices"]').last().fill('procedural/biomes/pines.json');
    await click('procedural/biomes/pines.json');
    await submit('Region 1 placement 1 chance','0.35');
    await page.screenshot({path:'build/mod-design.png'});
    await click('Export dimension');
    const pending=page.waitForEvent('download');
    await click('Save ZIP');
    await (await pending).saveAs('build/shared.zip');
    const read=file=>JSON.parse(execFileSync('unzip',['-p','build/shared.zip','amber-hills/'+file+'.json'],{encoding:'utf8'}));
    const block=read('blocks/stair');
    assert.equal(block.data.facing,'south');
    assert.equal(block.backup.block,'minecraft:cobblestone');
    assert.deepEqual(read('blocks/upper'),{block:'stair',data:{half:'top'}});
    const mod=read('mods/season');
    assert.equal(mod.overrideFluidHeight,71);
    assert.deepEqual(mod.biomeReplacers,[{find:['starter'],replace:'pines'}]);
    assert.deepEqual(mod.biomeInjectors,[{region:'starter',inject:['amber']}]);
    assert.deepEqual(mod.blockReplacers,[{
      find:[{block:'minecraft:oak_log',data:{axis:'x'}}],
      replace:{palette:[{block:'minecraft:birch_log'}]},exact:true,chance:0.75,
    }]);
    assert.deepEqual(mod.biomeObjectPlacementInjectors,[
      {biome:'pines',place:[{place:['procedural/trees/canopy'],chance:0.1,density:3}]},
    ]);
    assert.deepEqual(mod.regionObjectPlacementInjectors,[
      {biome:'north',place:[{place:['procedural/biomes/pines'],chance:0.35,density:1}]},
    ]);
    assert.deepEqual(errors,[]);
    console.log('Verified reusable block states, backup materials, mod injections and replacement rules.');
  }catch(e){
    console.error(errors,(await page.locator('body').innerText()).slice(-920));
    throw e;
  }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});

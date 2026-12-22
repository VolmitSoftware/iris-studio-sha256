// Test the detached viewer without a server or paired engine.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function main() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  try {
    const p = await browser.newPage({offline:true,viewport:{width:1360,height:906}});
    const errors = [];
    p.on('pageerror', e => errors.push(e.message));
    p.setDefaultTimeout(12000);
    const click = name => p.getByRole('button',{name,exact:true}).last().click();
    await p.goto(pathToFileURL(resolve('build/preview/index.html')).href);
    const picker = p.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles(resolve('build/browser.zip'));
    await click('Pack');
    const field = name => p.locator('input[name="'+name+'"]').first();
    const y = async name => (await field(name).boundingBox()).y;
    assert(Math.abs(await y('Search pack')-await y('Find a setting'))<=44);
    const toggle = p.getByRole('switch',{name:'fullbright',exact:true});
    await toggle.click({position:{x:78,y:12}});
    assert.equal(await toggle.isChecked(),false);
    await toggle.click({position:{x:78,y:12}});
    await click('Undo');
    assert.equal(await toggle.isChecked(),true);
    await toggle.press('Space');
    assert.equal(await toggle.isChecked(),false);
    await click('Views');
    await click('3D world');
    await click('Live region');
    await click('Pack');
    await p.getByText(/Approximate terrain/).first().waitFor();
    await p.screenshot({path:'build/live-dock.png'});
    const popup = p.waitForEvent('popup');
    await click('Pop out live region');
    const t = await popup;
    t.on('pageerror', e => errors.push(e.message));
    t.setDefaultTimeout(14000);
    await t.waitForFunction(() => document.querySelector('canvas')?.width === 1024);
    await t.mouse.move(400,330);
    await t.mouse.wheel(0,-220);
    await t.waitForFunction(() => new DOMMatrix(document.querySelector('canvas').style.transform).a>1.5);
    const slider = t.getByRole('slider',{name:'Region slice'});
    const ruler=await slider.boundingBox();
    await t.mouse.click(ruler.x+10,ruler.y+12+(319-135)*(ruler.height-24)/383);
    await t.waitForFunction(()=>document.querySelector('[aria-label="Region slice"]').getAttribute('aria-valuenow')==='135');
    await t.waitForTimeout(210);
    await t.waitForFunction(() => new DOMMatrix(document.querySelector('canvas').style.transform).a>1.5);
    await t.evaluate(() => {
      window.frame = document.querySelector('canvas');
      window.original = frame.toDataURL();
      window.camera = frame.style.transform;
    });
    await field('Find a setting').fill('fluidHeight');
    await field('fluidHeight').fill('105');
    await field('fluidHeight').press('Enter');
    await t.waitForFunction(() => frame.width === 1024 && frame.toDataURL() !== original);
    assert(await t.evaluate(() => {
      const current = new DOMMatrix(frame.style.transform), old = new DOMMatrix(camera);
      // The CSS scale includes fit and backing resolution. Horizontal
      // translation around the pointer isolates the user's wheel zoom.
      return frame === document.querySelector('canvas') &&
        old.e < -100 && Math.abs(current.e-old.e) < 1;
    }));
    assert.equal(await slider.getAttribute('aria-valuenow'),'135');
    await t.screenshot({path:'build/live-detached.png'});
    await t.mouse.move(400,330);
    await t.mouse.wheel(0,-560);
    await t.waitForFunction(() => document.querySelector('canvas').style.clipPath);
    await t.getByRole('button',{name:'Dock Live region'}).click();
    await p.getByRole('slider',{name:'Region slice'}).waitFor();
    await click('Close live region');
    assert.equal(await p.getByRole('slider',{name:'Region slice'}).count(),0);
    assert.deepEqual(errors,[]);
    console.log('Aligned filters, segmented switches, live edits, slice, zoom, detail and docking passed.');
  } finally {
    await browser.close();
  }
}
main().catch(e => { console.error(e); process.exitCode = 1; });

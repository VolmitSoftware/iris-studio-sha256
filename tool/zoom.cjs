// Offline regression check for region and single-location camera detail.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function check(browser, density) {
  const page = await browser.newPage({
    offline: true, deviceScaleFactor: density, viewport: {width:1360,height:906}
  });
  const errors = [];
  page.setDefaultTimeout(12000);
  page.on('pageerror', e => errors.push(e.message));
  const click = name => page.getByRole('button',{name,exact:true}).last().click();
  const canvas = page.locator('canvas').first();
  const slider = page.getByRole('slider',{name:'Sample slice'});
  const waitForDetail = () => page.waitForFunction(() =>
    base.nextElementSibling?.width > 0 && base.style.clipPath);
  await page.goto(pathToFileURL(resolve('build/preview/index.html')).href);
  await page.waitForFunction(() => document.querySelector('canvas')?.width === 1024);
  await canvas.evaluate(c => {
    window.base = c;
    window.paints = [0,0];
    const proto = CanvasRenderingContext2D.prototype, paint = proto.putImageData;
    proto.putImageData = function(...args) {
      if (this.canvas.parentNode === base.parentNode) paints[this.canvas === base ? 0 : 1]++;
      return paint.apply(this,args);
    };
  });
  const box = await canvas.boundingBox();
  // Chromium converts synthetic wheel deltas from physical to CSS pixels.
  const wheel = delta => page.mouse.wheel(0, delta * density);
  const x = box.x + box.width*.489, y = box.y + box.height*.40;
  await page.mouse.move(x,y);
  await wheel(-1120);
  await waitForDetail();
  assert.equal(await canvas.evaluate(c=>c.width),1024);
  const stats = await page.evaluate(() => {
    const patch = window.patch = base.nextElementSibling;
    const pixels = patch.getContext('2d').getImageData(0,0,patch.width,patch.height);
    const fit = Math.min(base.clientWidth / base.width,base.clientHeight / base.height);
    const zoom = new DOMMatrix(base.style.transform).a;
    const scale = patch.width * fit * zoom / patch.getBoundingClientRect().width;
    return [Math.round(scale),new Set(new Uint32Array(pixels.data.buffer)).size,paints];
  });
  assert(stats[0] >= 16 && stats[1] > 500, JSON.stringify(stats));
  await page.mouse.down();
  await page.mouse.move(x+24,y-13,{steps:5});
  await page.mouse.up();
  await page.waitForTimeout(300);
  assert.deepEqual(await page.evaluate(()=>paints), stats[2], 'short pans reuse both images');
  await wheel(-1000);
  await page.waitForFunction(()=>patch.style.imageRendering==='pixelated' &&
    patch.width * Math.min(base.clientWidth / base.width,base.clientHeight / base.height) *
    new DOMMatrix(base.style.transform).a / patch.getBoundingClientRect().width > 31.9);
  if (density === 1) await page.screenshot({path:'build/zoom-redwood.png'});
  const ruler=await slider.boundingBox();
  const min=Number(await slider.getAttribute('aria-valuemin')),max=Number(await slider.getAttribute('aria-valuemax'));
  for(const value of [60,18,75]){
    const y=ruler.y+12+(max-value)*(ruler.height-24)/(max-min);
    await page.mouse.click(ruler.x+10,y);
  }
  await page.waitForFunction(()=>!base.style.clipPath);
  await waitForDetail();
  assert.match(await canvas.evaluate(c=>c.parentNode.getAttribute('aria-label')), /Y 75$/);
  await page.mouse.move(x,y);
  await page.mouse.down({button:'right'});
  await page.mouse.move(x+6,y-3);
  await page.mouse.up({button:'right'});
  await page.waitForFunction(()=>!base.style.clipPath);
  await waitForDetail();
  await page.mouse.move(x,y);
  await wheel(1170);
  await page.waitForFunction(()=>new DOMMatrix(base.style.transform).a < 4);
  if (density === 2) {
    // Retina still needs the extra detail at 3.68x.
    await waitForDetail();
    await wheel(300);
  }
  await click('Fit view');
  await page.waitForFunction(()=>base.style.transform.endsWith('scale(1)'));
  assert(await canvas.evaluate(c=>c===base));
  await click('Location 1');
  await page.waitForFunction(()=>document.querySelector('canvas')?.width===640);
  await page.mouse.move(x,box.y+box.height/2);
  await wheel(-1000);
  await page.waitForFunction(()=>{
    const c = document.querySelector('canvas');
    return c.width===640 && c.style.imageRendering==='pixelated' && c.nextElementSibling?.width>0 && c.style.clipPath;
  });
  assert.deepEqual(errors,[]);
  await page.close();
  console.log('Zoom, pan, scrub, rotate, fit and chunk detail passed at pixel ratio', density);
}
(async () => {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  try { await Promise.all([check(browser,1), check(browser,2)]); }
  finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1});

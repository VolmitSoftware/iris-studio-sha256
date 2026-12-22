// File-only preview check. --download also tests the public client's first
// launch from disk, followed by a reload with the network disabled.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

async function check(browser, download) {
  const page = await browser.newPage({offline: !download, viewport: {width: 1360, height: 906}});
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.setDefaultTimeout(30000);
  const folder = download ? 'hosting' : 'preview';
  await page.goto(pathToFileURL(resolve('build', folder, 'index.html')).href);
  const sample = async () => {
    await page.getByText(/^Minecraft \d/).first().waitFor();
    const canvas = page.locator('canvas').first();
    await canvas.waitFor();
    const box = await canvas.boundingBox();
    await page.mouse.move(box.x + box.width * .489, box.y + box.height * .40);
    await page.mouse.wheel(0, -940);
    await page.waitForFunction(() => document.querySelector('canvas')?.style.clipPath);
    // Compare actual pixels under the redwood in the Standard Overworld.
    return canvas.evaluate(c => {
      const detail=c.nextElementSibling;
      const pixels = detail.getContext('2d').getImageData(detail.width/2-160, detail.height/2-120, 320, 240).data;
      if (new Set(new Uint32Array(pixels.buffer)).size < 300) {
        throw Error('Expected textured terrain under the redwood');
      }
      return pixels;
    });
  };
  const initial = await sample();
  await page.context().setOffline(true);
  await page.reload();
  assert.deepEqual(await sample(), initial);
  await page.screenshot({path: 'build/' + folder + '-redwood.png'});
  assert.deepEqual(errors, []);
  await page.close();
  console.log(folder + ' rendered identical textured terrain after an offline reload.');
}

(async () => {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  try {
    await check(browser, false);
    if (process.argv.includes('--download')) await check(browser, true);
  } finally {
    await browser.close();
  }
})().catch(error => {console.error(error); process.exitCode = 1;});

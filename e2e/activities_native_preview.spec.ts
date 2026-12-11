import { test, expect } from '@playwright/test';

test('native Activities projector and mobile flow with fictional roster', async ({page}, info) => {
  test.setTimeout(120_000);
  const external: string[] = [];
  page.on('request', request => {
    const u = new URL(request.url());
    if (u.protocol === 'https:' || (u.protocol === 'http:' && u.hostname !== '127.0.0.1' && u.hostname !== 'localhost')) external.push(u.hostname);
  });
  const button = (name: string | RegExp) => page.getByRole('button', {name, exact: typeof name === 'string'});
  await page.setViewportSize({width:1440,height:900});
  await page.goto('/');
  await page.waitForSelector('flt-semantics-host', {state:'attached', timeout:25000});
  await expect(button('Team builder')).toBeVisible();
  // Semantics can exist while CanvasKit fails to draw every text glyph.
  // Check actual rendered pixels inside the tile, not just accessible labels.
  const tile = await button('Team builder').screenshot();
  const inkPixels = await page.evaluate(async (data) => {
    const image = new Image();
    image.src = 'data:image/png;base64,' + data;
    await image.decode();
    const canvas = document.createElement('canvas');
    canvas.width = image.width; canvas.height = image.height;
    const ctx = canvas.getContext('2d')!;
    ctx.drawImage(image, 0, 0);
    const y = Math.floor(image.height * 0.45);
    const pixels = ctx.getImageData(0, y, image.width, image.height-y).data;
    let count = 0;
    for (let i=0; i<pixels.length; i+=4) {
      if (pixels[i]>200 && pixels[i+1]>200 && pixels[i+2]>200 && pixels[i+3]>240) count++;
    }
    return count;
  }, tile.toString('base64'));
  expect(inkPixels, 'Activity title must visibly render in the canvas').toBeGreaterThan(35);
  await page.screenshot({path:info.outputPath('01-hub.png')});
  await button('Team builder').click();
  await button('Randomise').click();
  await expect(button('Scoreboard')).toBeVisible();
  await page.screenshot({path:info.outputPath('02-teams.png')});
  await button('Scoreboard').click();
  await button('Add one point to team 1').click();
  await expect(page.getByLabel('Team 1 score: 1', {exact:true})).toBeVisible();
  await button('Activities').click();
  await button('Name wheel').click();
  await button('Spin').click();
  await expect(page.getByLabel(/^Selected: /)).toBeVisible({timeout:15000});
  const first = await page.getByLabel(/^Selected: /).getAttribute('aria-label');
  await page.screenshot({path:info.outputPath('03-wheel.png')});
  await button('Activities').click();
  await button('Race arena').click();
  await button('Start race').click();
  await expect(page.getByLabel(/^Selected: /)).toBeVisible({timeout:20000});
  expect(await page.getByLabel(/^Selected: /).getAttribute('aria-label')).not.toBe(first);
  await page.screenshot({path:info.outputPath('04-race.png')});
  await button('Activities').click();
  await button('Scoreboard').click();
  await expect(page.getByLabel('Team 1 score: 1', {exact:true})).toBeVisible();
  await page.screenshot({path:info.outputPath('05-scores.png')});
  await page.setViewportSize({width:390,height:844});
  await button('Activities').click();
  await button('Lucky draw').click();
  await button('Draw a name').click();
  await expect(page.getByLabel(/^Selected: /)).toBeVisible();
  await page.screenshot({path:info.outputPath('06-phone.png')});
  expect(external).toEqual([]);
});

import { test, expect } from '@playwright/test';

test('native Activities projector and mobile flow with fictional roster', async ({page}, info) => {
  test.setTimeout(120_000);
  const external: string[] = [];
  page.on('request', request => {
    const u = new URL(request.url());
    if (u.protocol === 'https:' || (u.protocol === 'http:' && u.hostname !== '127.0.0.1' && u.hostname !== 'localhost')) external.push(u.hostname);
  });
  const button = (name: string | RegExp) => page.getByRole('button', {name, exact: typeof name === 'string'});
  // Flutter replaces semantics nodes on navigation. Wait until the new
  // canvas/semantics layout is stable before pointer interaction.
  async function tap(name: string) {
    const target = button(name);
    await expect(target).toBeVisible();
    await page.evaluate(() => new Promise<void>(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
    await target.click({trial:true});
    await target.click();
  }
  await page.setViewportSize({width:1440,height:900});
  await page.emulateMedia({colorScheme:'dark'});
  await page.addInitScript(() => {
    const proto = AudioContext.prototype;
    const original = proto.createOscillator;
    const evidence = window as unknown as {activityAudioCues: number};
    evidence.activityAudioCues = 0;
    proto.createOscillator = function () {
      evidence.activityAudioCues++;
      return original.call(this);
    };
  });
  await page.goto('/');
  await page.waitForSelector('flt-semantics-host', {state:'attached', timeout:25000});
  await expect(button('Team builder')).toBeVisible();
  // Semantics can exist while CanvasKit fails to draw every text glyph.
  // Check actual rendered pixels inside the tile, not just accessible labels.
  async function countInk(light: boolean) {
    const tile = await button('Team builder').screenshot();
    return page.evaluate(async ({data, light}) => {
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
      if (pixels[i+3]>240 && (light
        ? pixels[i]<100 && pixels[i+1]<125 && pixels[i+2]<150
        : pixels[i]>200 && pixels[i+1]>200 && pixels[i+2]>200)) count++;
    }
    return count;
    }, {data:tile.toString('base64'),light});
  }
  expect(await countInk(false), 'Dark activity title must visibly render').toBeGreaterThan(35);
  await page.screenshot({path:info.outputPath('01-hub-dark.png')});
  await tap('Appearance: Follow app');
  await expect(button('Appearance: Light')).toBeVisible();
  expect(await countInk(true), 'Light activity title must visibly render').toBeGreaterThan(35);
  await page.screenshot({path:info.outputPath('01-hub-light.png')});
  await tap('Appearance: Light');
  await expect(button('Appearance: Dark')).toBeVisible();
  await tap('Team builder');
  await tap('Randomise');
  await expect(button('Scoreboard')).toBeVisible();
  await page.screenshot({path:info.outputPath('02-teams.png')});
  await tap('Scoreboard');
  await tap('Add one point to team 1');
  await expect(page.getByText('Team 1 score: 1', {exact:true})).toBeVisible();
  await tap('Activities');
  await tap('Name wheel');
  await expect(button('Projector view')).toBeVisible();
  await expect(button('Sound off')).toBeVisible();
  await page.screenshot({path:info.outputPath('02b-wheel-before-sound.png')});
  await tap('Sound off');
  await expect(button('Sound on')).toBeVisible();
  await tap('Volume: 50%');
  await expect(page.getByRole('button', {name:'Test sound'})).toBeVisible();
  await page.getByRole('button', {name:'Test sound'}).click();
  await page.getByRole('button', {name:'Done',exact:true}).click();
  await tap('Spin');
  await expect(page.locator('flt-semantics span').filter({hasText: /^Selected: \S/})).toBeVisible({timeout:15000});
  const first = await page.locator('flt-semantics span').filter({hasText: /^Selected: \S/}).textContent();
  await page.screenshot({path:info.outputPath('03-wheel.png')});
  expect(await page.evaluate(() => (window as unknown as {activityAudioCues:number}).activityAudioCues)).toBeGreaterThan(3);
  await tap('Sound on');
  await expect(button('Sound off')).toBeVisible();
  const mutedCues = await page.evaluate(() => (window as unknown as {activityAudioCues:number}).activityAudioCues);
  await tap('Activities');
  await tap('Name wheel');
  await page.getByRole('checkbox',{name:'Custom entries',exact:true}).click();
  await tap('Edit entries');
  await page.getByRole('checkbox',{name:'Speaking prompts',exact:true}).click();
  await page.getByRole('button',{name:'Save entries',exact:true}).click();
  await tap('Spin');
  const custom = page.locator('flt-semantics span').filter({hasText: /^Selected: \S/});
  await expect(custom).toBeVisible({timeout:15000});
  expect(await custom.textContent()).toMatch(/^Selected: (Describe a picture|Tell a short story|Ask a question|Give an opinion|Explain a word|Make a sentence)$/);
  await page.screenshot({path:info.outputPath('03b-custom-wheel.png')});
  await page.getByRole('checkbox',{name:'Student names',exact:true}).click();
  await tap('Activities');
  await tap('Race arena');
  await tap('Projector view');
  await expect(button('Exit stage')).toBeVisible();
  await expect(button('Lane view')).toBeVisible();
  await tap('Lane view');
  await expect(button('Arena view')).toBeVisible();
  await tap('Arena view');
  await page.screenshot({path:info.outputPath('04a-stage.png')});
  await tap('Start race');
  await expect(page.locator('flt-semantics span').filter({hasText: /^Selected: \S/})).toBeVisible({timeout:20000});
  expect(first).toMatch(/^Selected: \S/);
  expect(await page.locator('flt-semantics span').filter({hasText: /^Selected: \S/}).textContent()).toMatch(/^Selected: \S/);
  expect(await page.locator('flt-semantics span').filter({hasText: /^Selected: \S/}).textContent()).not.toBe(first);
  await page.screenshot({path:info.outputPath('04-race.png')});
  expect(await page.evaluate(() => (window as unknown as {activityAudioCues:number}).activityAudioCues)).toBe(mutedCues);
  await tap('Exit stage');
  await tap('Activities');
  await tap('Scoreboard');
  await expect(page.getByText('Team 1 score: 1', {exact:true})).toBeVisible();
  await page.screenshot({path:info.outputPath('05-scores.png')});
  await page.setViewportSize({width:390,height:844});
  await tap('Activities');
  await tap('Lucky draw');
  await tap('Draw a name');
  await expect(page.locator('flt-semantics span').filter({hasText: /^Selected: \S/})).toBeVisible();
  await page.screenshot({path:info.outputPath('06-phone.png')});
  expect(external).toEqual([]);
});


// Final release gate: prove the entire catalogue is inside the desktop viewport,
// and exercise the actual rendered quiz and leaderboard, not only Dart state.
test('complete catalogue and quiz championship flow', async ({page}, info) => {
  test.setTimeout(90000);
  const button = (name: string) => page.getByRole('button', {name, exact:true});
  const catalogue = ['Name wheel','Race arena','Lucky draw','Team builder','Partner match',
    'Speaking order','Scoreboard','Mystery challenge','Chance tools','Quiz Arena'];
  async function tap(name: string) {
    const target=button(name);
    await expect(target).toBeVisible();
    await page.evaluate(() => new Promise<void>(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
    await target.click({trial:true});
    await target.click();
  }
  await page.setViewportSize({width:1440,height:900});
  await page.emulateMedia({colorScheme:'dark'});
  await page.goto('/');
  await page.waitForSelector('flt-semantics-host',{state:'attached',timeout:25000});
  for(const name of catalogue) await expect(button(name)).toBeInViewport({ratio:.99});
  await page.screenshot({path:info.outputPath('07-complete-desktop-catalogue.png')});
  await page.setViewportSize({width:1280,height:720});
  for(const name of catalogue) await expect(button(name)).toBeInViewport({ratio:.99});
  await page.screenshot({path:info.outputPath('08-complete-short-catalogue.png')});
  await tap('Team builder');
  await tap('Randomise');
  await tap('Activities');
  await tap('Quiz Arena');
  await tap('Try sample quiz');
  await tap('Start quiz');
  await tap('Projector view');
  await expect(button('Exit stage')).toBeVisible();
  await tap('Answer A: Solid');
  await tap('Reveal answer');
  await expect(page.getByText('Correct answer: Solid',{exact:true})).toBeVisible();
  await tap('Team 1 +1');
  await expect(button('Team 1 · awarded')).toBeDisabled();
  await page.screenshot({path:info.outputPath('09-quiz-revealed.png')});
  await tap('Next question');
  await expect(page.getByText('Plants need light for photosynthesis.',{exact:true})).toBeVisible();
  await tap('Exit stage');
  await tap('Activities');
  await tap('Scoreboard');
  await expect(page.getByText('Team 1 score: 1',{exact:true})).toBeVisible();
  await tap('Projector view');
  await expect(page.getByText('Classroom Championship',{exact:true})).toBeVisible();
  await expect(page.getByText('Team 1 score: 1',{exact:true})).toBeVisible();
  await page.screenshot({path:info.outputPath('10-championship.png')});
  await tap('Exit stage');
  await tap('Activities');
  await page.setViewportSize({width:390,height:844});
  await button('Quiz Arena').scrollIntoViewIfNeeded();
  await tap('Quiz Arena');
  await expect(page.getByText('Plants need light for photosynthesis.',{exact:true})).toBeVisible();
  await page.screenshot({path:info.outputPath('11-quiz-phone.png')});
});

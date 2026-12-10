import { chromium, expect } from '@playwright/test';
import { mkdir } from 'node:fs/promises';

const browser = await chromium.launch({channel: 'chrome'});
const evidence = 'equipment-evidence';
await mkdir(evidence, {recursive:true});
async function openTeacher(name, viewport) {
  const context = await browser.newContext({viewport});
  // Keep this self-contained even when a bundled web font requests a CDN.
  await context.route(/^https?:\/\//, route =>
    new URL(route.request().url()).hostname === '127.0.0.1' ? route.continue() : route.abort());
  const page = await context.newPage();
  page.setDefaultTimeout(45000);
  await page.clock.setFixedTime(new Date('2026-12-10T12:00:00Z'));
  await page.goto('http://127.0.0.1:7357');
  await page.getByRole('button',{name:/Open demo/}).first().click();
  await page.getByRole('button',{name:/^(Open )?(Week )?Planner$/i}).first().click();
  await page.getByRole('button',{name:'Equipment',exact:true}).click();
  await page.getByRole('button',{name:'Sign in as '+name}).click();
  await expect(page.getByText('P1 · 1 iPad · 1 laptop',{exact:true})).toBeVisible();
  return page;
}

try {
  const a = await openTeacher('teacher-a',{width:1440,height:960});
  const b = await openTeacher('teacher-b',{width:390,height:844});
  const reserve = page => page.getByRole('button',{name:'Reserve devices'});
  await reserve(a).click();
  await expect(a.getByText('Booking reserved',{exact:true})).toBeVisible();
  await reserve(b).click();
  await expect(b.getByText('Availability changed. Review both device counts.')).toBeVisible();
  await b.screenshot({path:evidence+'/phone-conflict.png'});
  await a.getByRole('button',{name:'Cancel booking'}).click();
  await expect(a.getByText('Booking cancelled',{exact:true})).toBeVisible();
  for (const page of [a,b]) {
    await expect(page.getByText('P1 · 1 iPad · 1 laptop',{exact:true})).toBeVisible({timeout:15000});
  }
  await a.screenshot({path:evidence+'/desktop-cancelled.png'});
  await reserve(b).click();
  await expect(b.getByText('Booking reserved',{exact:true})).toBeVisible();
  await b.screenshot({path:evidence+'/phone-reserved.png'});
  await a.getByRole('button',{name:'2026-12-10'}).click();
  await a.getByRole('button',{name:/December 17, 2026/}).click();
  await a.getByRole('button',{name:'OK',exact:true}).click();
  await expect(a.getByText('Bookings closed')).toBeVisible();
  await expect(reserve(a)).toBeDisabled();
} finally {
  for (const [i,context] of browser.contexts().entries()) {
    await context.pages()[0]?.screenshot({path:evidence+'/last-view-'+i+'.png'}).catch(()=>{});
    console.log(await context.pages()[0]?.locator('body').ariaSnapshot().catch(()=> ''));
  }
  await browser.close();
}

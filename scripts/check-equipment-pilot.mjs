import { chromium, expect } from '@playwright/test';
import { mkdir } from 'node:fs/promises';

const executablePath = process.env.EQUIPMENT_PILOT_BROWSER_PATH;
const browser = await chromium.launch(
  executablePath ? { executablePath } : { channel: 'chrome' },
);
const evidence = 'equipment-evidence';
await mkdir(evidence, {recursive:true});
async function navigate(page, label, subtitle) {
  const direct = page.getByRole('button',{name:new RegExp('^(Open )?'+label+'$','i')}).first();
  if (await direct.isVisible()) {
    await direct.click();
    return;
  }
  await page.keyboard.press('Alt+n');
  await page.getByText(new RegExp(label+'\\s+'+subtitle,'i')).last().click();
}

async function openTeacher(name, viewport) {
  const context = await browser.newContext({viewport,serviceWorkers:'block'});
  // Keep this self-contained even when a bundled web font requests a CDN.
  await context.route(/^https?:\/\//, route =>
    new URL(route.request().url()).hostname === '127.0.0.1' ? route.continue() : route.abort());
  const page = await context.newPage();
  page.setDefaultTimeout(45000);
  await page.clock.setFixedTime(new Date('2026-12-10T12:00:00Z'));
  await page.goto('http://127.0.0.1:7357');
  await page.getByRole('button',{name:/Open demo/}).first().click();
  await expect(page).toHaveURL(/\/os\/home/, {timeout:60000});
  await navigate(page,'Planner','Timetable');
  await page.getByRole('button',{name:'Equipment',exact:true}).click();
  await page.getByRole('button',{name:'Sign in as '+name}).click();
  if (name === 'equipment-admin') {
    await expect(page.getByRole('button',{name:'Add equipment',exact:true})).toBeEnabled();
  } else {
    await expect(page.getByRole('checkbox',{name:'P1 · 1 iPad · 1 laptop',exact:true})).toBeVisible();
  }
  return page;
}

try {
  const a = await openTeacher('teacher-a',{width:1440,height:960});
  const b = await openTeacher('teacher-b',{width:390,height:844});
  const reserve = page => page.getByRole('button',{name:'Reserve devices'});
  // Lose the first acknowledgement after the transaction has actually committed.
  const otherA = await openTeacher('teacher-a',{width:1280,height:900});
  let dropped = false;
  await a.route('http://127.0.0.1:7358/booking', async route => {
    if (!dropped && route.request().postDataJSON()?.action === 'reserve') {
      const reply = await route.fetch();
      expect(reply.ok()).toBe(true);
      dropped = true;
      return route.abort();
    }
    return route.continue();
  });
  await reserve(a).click();
  await expect(a.getByRole('button',{name:'Retry request'})).toBeVisible();
  await reserve(b).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('Availability changed. Review both device counts.');
  await b.screenshot({path:evidence+'/phone-conflict.png'});
  await otherA.getByRole('button',{name:'Cancel booking'}).click();
  await expect.poll(() => otherA.locator('body').ariaSnapshot()).toContain('Booking cancelled');
  await a.getByRole('button',{name:'Retry request'}).click();
  await expect.poll(() => a.locator('body').ariaSnapshot()).toContain('class-teacher-a · P1 · cancelled');
  await expect.poll(() => a.locator('body').ariaSnapshot()).not.toContain('Booking reserved');
  for (const page of [a,b]) {
    await expect(page.getByRole('checkbox',{name:'P1 · 1 iPad · 1 laptop',exact:true})).toBeVisible({timeout:15000});
  }
  await a.screenshot({path:evidence+'/desktop-cancelled.png'});
  await reserve(b).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('Booking reserved');
  await b.screenshot({path:evidence+'/phone-reserved.png'});
  const enterCustodyText = async (dialog, name, value) => {
    const field = dialog.getByRole('textbox', {name, exact: true});
    await field.click();
    await expect(field).toBeFocused();
    // DOM focus arrives before Flutter applies its text-input connection on a frame.
    await field.evaluate(() => new Promise(resolve => {
      requestAnimationFrame(() => requestAnimationFrame(resolve));
    }));
    await field.pressSequentially(value);
    await expect(field).toHaveValue(value);
  };
  // Use the visible category control for the full phone browser journey.
  // Text search remains separately exercised by the Flutter widget test.
  const filterInventory = async (page, current, choice, count) => {
    await page.bringToFront();
    await page.getByRole('button', {name: current, exact:true}).click();
    await page.getByText(choice, {exact:true}).click();
    if(count != null) {
      await expect.poll(() => page.locator('body').ariaSnapshot()).toContain(count+' matching items');
    }
  };
  const custody = async (action, expected, reminderText) => {
    await b.getByRole('button',{name:'Manage devices'}).click();
    const dialog = b.getByRole('alertdialog');
    if(action==='Pick up' && !(await b.evaluate(()=>typeof window.BarcodeDetector==='function'))) {
      await dialog.getByRole('button',{name:'Scan label',exact:true}).click();
      await expect(dialog.getByText('Camera scanning unavailable. Enter the device code.')).toBeVisible();
      console.log('PASS unsupported native camera decoding: manual fallback retained; no physical camera test');
    }
    if (action !== 'Pick up') {
      await dialog.getByRole('radio',{name:action,exact:true})
        .or(dialog.getByRole('checkbox',{name:action,exact:true}))
        .or(dialog.getByRole('button',{name:action,exact:true})).first().click();
    }
    const deviceCode = action === 'Pick up' ? 'IPAD-01' : 'GF-EQ:IPAD-01';
    await enterCustodyText(dialog, 'Device code', deviceCode);
    if(action==='Assign in class') {
      await dialog.getByRole('button',{name:/Lead student/}).click();
      const option=b.getByRole('menuitem',{name:'student-teacher-b',exact:true});
      await option.click();
      await expect(option).toBeHidden();
    }
    if (action === 'Return') {
      await expect(dialog.getByRole('textbox', {name: 'Charging slot', exact: true})).toHaveCount(0);
      if (reminderText) await expect(dialog.getByText(reminderText, {exact: true})).toBeVisible();
      await dialog.getByRole('button',{name:'Confirm return',exact:true}).click();
    } else {
      await dialog.getByRole('button',{name:'Confirm',exact:true}).click();
    }
    await expect.poll(() => b.locator('body').ariaSnapshot()).toContain(expected);
  };
  await custody('Pick up','IPAD-01 · collected');
  await custody('Assign in class','IPAD-01 · assigned · student-teacher-b');
  await custody('Return','IPAD-01 · returned','Please return iPad 01 to slot A01');
  await b.screenshot({path:evidence+'/phone-returned.png'});
  const admin = await openTeacher('equipment-admin',{width:390,height:844});
  await admin.getByRole('button',{name:'Add equipment',exact:true}).click();
  const inventoryDialog=admin.getByRole('alertdialog');
  await enterCustodyText(inventoryDialog,'Hardware ID','IPAD-03');
  await enterCustodyText(inventoryDialog,'Storage slot','A03');
  await enterCustodyText(inventoryDialog,'Reason','Synthetic addition');
  await inventoryDialog.getByRole('checkbox',{name:'I checked the condition and placed the item in this slot'}).click();
  await inventoryDialog.getByRole('button',{name:'Confirm inventory change'}).click();
  await expect.poll(() => admin.locator('body').ariaSnapshot()).toContain('Inventory update confirmed.');
  await expect(b.getByRole('checkbox',{name:'P2 · 2 iPad · 1 laptop',exact:true})).toBeVisible({timeout:20000});
  await filterInventory(admin,'Filter by category','Show iPad',3);
  await admin.getByRole('button',{name:'Mark repaired · IPAD-02',exact:true}).click();
  await enterCustodyText(inventoryDialog,'Storage slot','A02');
  await enterCustodyText(inventoryDialog,'Reason','Verified repair');
  await inventoryDialog.getByRole('checkbox',{name:'I checked the condition and placed the item in this slot'}).click();
  await inventoryDialog.getByRole('button',{name:'Confirm inventory change'}).click();
  await expect(b.getByRole('checkbox',{name:'P2 · 3 iPad · 1 laptop',exact:true})).toBeVisible({timeout:20000});
  await filterInventory(admin,'Filter: iPad','Show all categories',null);
  await admin.getByRole('button',{name:'Add category',exact:true}).click();
  await enterCustodyText(inventoryDialog,'Category ID','pencil_set');
  await enterCustodyText(inventoryDialog,'Category name','Colouring pencils');
  await enterCustodyText(inventoryDialog,'Reason','Synthetic category');
  await inventoryDialog.getByRole('button',{name:'Save category'}).click();
  await expect(b.getByRole('checkbox',{name:'P2 · 3 iPad · 1 laptop · 0 Colouring pencils',exact:true})).toBeVisible({timeout:20000});
  await admin.getByRole('button',{name:'Add equipment',exact:true}).click();
  await enterCustodyText(inventoryDialog,'Hardware ID','PENCIL-01');
  await inventoryDialog.getByRole('button',{name:/Resource type/}).click();
  const supplyOption=admin.getByRole('menuitem',{name:'Colouring pencils',exact:true});
  await supplyOption.click();
  await expect(supplyOption).toBeHidden();
  await enterCustodyText(inventoryDialog,'Storage slot','P01');
  await enterCustodyText(inventoryDialog,'Reason','Synthetic pencil set');
  await inventoryDialog.getByRole('checkbox',{name:'I checked the condition and placed the item in this slot'}).click();
  await inventoryDialog.getByRole('button',{name:'Confirm inventory change'}).click();
  await expect(b.getByRole('checkbox',{name:'P2 · 3 iPad · 1 laptop · 1 Colouring pencils',exact:true})).toBeVisible({timeout:20000});
  await b.getByRole('button',{name:'Fewer iPads',exact:true}).click();
  await b.getByRole('button',{name:'More Colouring pencils',exact:true}).click();
  await reserve(b).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('Booking reserved');
  await b.getByRole('button',{name:'Manage devices',exact:true}).click();
  const suppliesDialog=b.getByRole('alertdialog');
  await enterCustodyText(suppliesDialog,'Device code','PENCIL-01');
  await suppliesDialog.getByRole('button',{name:'Confirm',exact:true}).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('PENCIL-01 · collected');
  await admin.bringToFront();
  await admin.getByRole('button',{name:/Booking calendar & exceptions/}).click();
  await expect.poll(() => admin.locator('body').ariaSnapshot()).toContain('PENCIL-01 · In custody');
  await expect.poll(() => admin.locator('body').ariaSnapshot()).toContain('Teacher: teacher-b');
  await admin.getByRole('button',{name:'Back',exact:true}).click();
  // Returning from the overview refreshes inventory; explicitly refresh again
  // only after the first refresh has settled.
  await expect(admin.getByRole('button',{name:'Refresh inventory',exact:true})).toBeEnabled();
  await admin.getByRole('button',{name:'Refresh inventory',exact:true}).click();
  await expect.poll(() => admin.locator('body').ariaSnapshot()).toContain('1 in custody');
  await filterInventory(admin,'Filter by category','Show Colouring pencils',1);
  await admin.getByRole('button',{name:'History · PENCIL-01',exact:true}).click();
  await expect.poll(() => admin.getByRole('alertdialog').ariaSnapshot()).toContain('Teacher: teacher-b');
  await expect.poll(() => admin.getByRole('alertdialog').ariaSnapshot()).toContain('Class: class-teacher-b');
  await admin.getByRole('alertdialog').getByRole('button',{name:'Close',exact:true}).click();
  await b.bringToFront();
  await b.getByRole('button',{name:'Manage devices',exact:true}).click();
  await suppliesDialog.getByRole('radio',{name:'Return',exact:true})
    .or(suppliesDialog.getByRole('checkbox',{name:'Return',exact:true}))
    .or(suppliesDialog.getByRole('button',{name:'Return',exact:true})).first().click();
  await enterCustodyText(suppliesDialog,'Device code','GF-EQ:PENCIL-01');
  await expect(suppliesDialog.getByText('Please return PENCIL-01 to slot P01', {exact: true})).toBeVisible();
  await expect(suppliesDialog.getByRole('textbox', {name: 'Charging slot', exact: true})).toHaveCount(0);
  await suppliesDialog.getByRole('button',{name:'Confirm return',exact:true}).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('PENCIL-01 · returned');
  await admin.bringToFront();
  await admin.getByRole('button',{name:'Refresh inventory',exact:true}).click();
  await expect.poll(() => admin.locator('body').ariaSnapshot()).toContain('0 in custody');
  await admin.getByRole('button',{name:'History · PENCIL-01',exact:true}).click();
  await expect.poll(() => admin.getByRole('alertdialog').ariaSnapshot()).toContain('No outstanding custody');
  await expect.poll(() => admin.getByRole('alertdialog').ariaSnapshot()).toContain('Returned');
  await expect.poll(() => admin.getByRole('alertdialog').ariaSnapshot()).toContain('Slot placement: not verified');
  await admin.getByRole('alertdialog').getByRole('button',{name:'Close',exact:true}).click();
  await admin.getByRole('button',{name:'Print labels',exact:true}).click();
  await expect(admin.getByText('Colouring pencils (1)',{exact:true})).toBeVisible();
  await admin.getByText('Cancel',{exact:true}).click();
  await admin.screenshot({path:evidence+'/phone-admin-inventory.png'});
  // A different class in P2 must not inherit the P1 class or allow mixed-class booking.
  await b.bringToFront();
  await b.getByRole('checkbox',{name:/^P2 ·/}).click();
  await expect(reserve(b)).toBeDisabled();
  await b.getByRole('checkbox',{name:/^P1 ·/}).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('Linked class: Science B · Science');
  await reserve(b).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('class-teacher-b-second · P2 · reserved');
  await b.getByRole('button',{name:'Cancel booking',exact:true}).click();
  await expect.poll(() => b.locator('body').ariaSnapshot()).toContain('class-teacher-b-second · P2 · cancelled');
  await a.bringToFront();
  await a.getByRole('button',{name:'2026-12-10'}).click();
  await a.getByRole('button',{name:/December 17, 2026/}).click();
  await a.getByRole('button',{name:'OK',exact:true}).click();
  await expect.poll(() => a.locator('body').ariaSnapshot()).toContain('Bookings closed');
  await expect(reserve(a)).toBeDisabled();
  await navigate(a,'Home','Teaching dashboard');
  await expect(a).toHaveURL(/\/os\/home/);
  await a.getByRole('button',{name:'Open Classroom',exact:true}).first().click();
  await expect(a.getByText('Fit to screen').first()).toBeVisible({timeout:45000});
  await navigate(a,'Gradebook','Scores');
  await expect(a).toHaveURL(/gradebook/);
  await a.screenshot({path:evidence+'/gradebook.png'});
  await navigate(a,'Whiteboard & PDF','Teaching Studio');
  await expect(a).toHaveURL(/whiteboard|studio/);
  const studio=a.frameLocator('iframe[src*="/teaching-studio/"]');
  await expect(studio.locator('canvas.interactive')).toBeVisible({timeout:45000});
  console.log('PASS embedded Teaching Studio canvas loaded');
  await a.screenshot({path:evidence+'/studio.png'});
} finally {
  for (const [i,context] of browser.contexts().entries()) {
    await context.pages()[0]?.screenshot({path:evidence+'/last-view-'+i+'.png'}).catch(()=>{});
    console.log(await context.pages()[0]?.locator('body').ariaSnapshot().catch(()=> ''));
  }
  await browser.close();
}

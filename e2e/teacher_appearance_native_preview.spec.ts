import { test, expect } from '@playwright/test';

// Independent browser fixture: native Flutter sample screens from
// lib/teacher_appearance_review_main.dart, NEVER production Firebase.
test('@appearance-native actual Flutter account menu is clickable at desktop and mobile sizes', async ({ page }, testInfo) => {
  test.setTimeout(100_000);
  const externalCompleted: string[] = [];
  const academicBackendRequests: string[] = [];
  const launchErrors: string[] = [];
  page.on('console', message => {
    if (message.type() === 'error') launchErrors.push('console: ' + message.text());
  });
  page.on('pageerror', error => launchErrors.push('pageerror: ' + error.message));
  page.on('requestfailed', request =>
    launchErrors.push('requestfailed: ' + request.url() + ' ' +
      (request.failure()?.errorText ?? 'unknown')));
  page.on('request', request => {
    const host = new URL(request.url()).hostname;
    if (['firestore.googleapis.com', 'identitytoolkit.googleapis.com',
        'securetoken.googleapis.com', 'firebasestorage.googleapis.com'].includes(host)) {
      academicBackendRequests.push(host);
    }
  });
  page.on('requestfinished', request => {
    const url = new URL(request.url());
    if (url.protocol === 'https:' && url.hostname !== '127.0.0.1') {
      externalCompleted.push(url.hostname);
    }
  });

  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/os/home');
  try {
    await page.waitForSelector('flt-semantics-host',
      { state: 'attached', timeout: 25_000 });
  } catch (error) {
    console.error('Native Flutter preview startup diagnostics:', launchErrors);
    console.error('Page URL:', page.url());
    console.error('Page title:', await page.title());
    console.error('Body text:', (await page.locator('body').innerText()).slice(0, 1600));
    await page.screenshot({ path: testInfo.outputPath('flutter-startup-failure.png') });
    throw error;
  }
  await expect(page.getByText('Good evening, Teacher.', { exact: true })).toBeVisible();
  // The HTML launch curtain can briefly fade after the semantics tree appears.
  await page.waitForTimeout(1800);
  await page.screenshot({ path: testInfo.outputPath('01-native-desktop-home.png') });

  await page.getByRole('button', { name: /Account and settings/i }).first().click();
  await expect(page.getByRole('button', { name: /Appearance & colours/i })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Sign out/i })).toBeVisible();
  await page.screenshot({ path: testInfo.outputPath('02-native-desktop-account-menu.png') });

  await page.getByRole('button', { name: /Appearance & colours/i }).click();
  await expect(page.getByText('Choose your look')).toBeVisible();
  await page.getByRole('button', { name: 'Warm Frost', exact: true }).click();
  await page.getByRole('button', { name: 'Wallpaper', exact: true }).click();
  const neonBoxes = page.getByRole('button', { name: /Neon boxes/i });
  await expect(neonBoxes).toBeVisible();
  await neonBoxes.click();
  await page.getByRole('button', { name: 'Customise', exact: true }).click();
  await expect(page.getByText('Choose a component')).toBeVisible();
  await page.getByRole('button', { name: 'Edit Top toolbar', exact: true }).click();
  // The toolbar-specific swatch only exists after the preview selects that component.
  // Flutter Web can combine static text into other semantics nodes.
  const toolbarTint = page.getByRole('button', { name: 'Top toolbar colour #C5E1CC', exact: true });
  await expect(toolbarTint).toBeVisible();
  await toolbarTint.click();
  await expect(page.getByRole('button', { name: 'Top toolbar colour #C5E1CC selected', exact: true })).toBeVisible();
  await page.screenshot({ path: testInfo.outputPath('03a-native-component-inspector.png') });
  await page.getByRole('button', { name: 'Display', exact: true }).click();
  await page.getByRole('button', { name: 'Light', exact: true }).click();
  await page.mouse.move(790, 665);
  await page.waitForTimeout(160);
  await page.screenshot({ path: testInfo.outputPath('03-native-desktop-light-neon.png') });
  await page.getByRole('button', { name: 'Apply', exact: true }).click();

  await page.getByRole('button', { name: 'Gradebook' }).click();
  await expect(page.getByRole('group', { name: 'J2 Science · Sample Gradebook' })).toBeVisible();
  await expect(page.getByRole('columnheader', { name: 'Homework' })).toBeVisible();
  await page.screenshot({ path: testInfo.outputPath('04-native-gradebook.png') });

  await page.setViewportSize({ width: 390, height: 844 });
  await page.reload();
  await page.waitForSelector('flt-semantics-host', { state: 'attached', timeout: 25_000 });
  await page.getByRole('button', { name: /Account and settings/i }).first().click();
  await expect(page.getByRole('button', { name: /Appearance & colours/i })).toBeVisible();
  await page.getByRole('button', { name: /Appearance & colours/i }).click();
  await page.getByRole('button', { name: 'Wallpaper', exact: true }).click();
  const phoneBackground = page.getByRole('button', { name: 'Neon boxes background', exact: true });
  await expect(phoneBackground).toBeVisible();
  await phoneBackground.click();
  // Flutter Web includes the Tooltip text in the accessible name (e.g.
  // 'cyan Use cyan colour'); match the unique action suffix instead.
  const cyan = page.getByRole('button', { name: /(?:^| )Use cyan colour$/ });
  // The controls pane is lazy-built and independently scrollable on a phone.
  await page.mouse.move(195, 620);
  for (let i = 0; i < 12 && !(await cyan.isVisible()); i++) {
    await page.mouse.wheel(0, 220);
    await page.waitForTimeout(150);
  }
  await expect(cyan).toBeVisible();
  await cyan.click();
  await page.screenshot({ path: testInfo.outputPath('05-native-phone-appearance.png') });
  await page.getByRole('button', { name: 'Apply', exact: true }).click();

  // CSP must stop all remote connections; no real Firebase API calls.
  expect(academicBackendRequests).toEqual([]);
  expect(externalCompleted).toEqual([]);
});

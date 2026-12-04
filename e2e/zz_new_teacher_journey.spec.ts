import { test, expect, type Locator, type Page } from '@playwright/test';
import { ensureFlutterSemantics } from './helpers';

test('@new-teacher commercial journey: sign up, class, timetable sync, teach, close/reopen, export', async ({ browser, page, request }) => {
  test.setTimeout(600_000);
  const project = 'demo-gradeflow-v2-staging';
  const email = `new-teacher-${Date.now()}@example.invalid`;
  const password = 'CommercialPass123!';
  const unexpectedCloudRequests: string[] = [];

  async function guardCloudRequests(target: Page) {
    await target.context().route(
      /^https?:\/\/(identitytoolkit|securetoken|firestore)\.googleapis\.com\//,
      async (route) => {
        unexpectedCloudRequests.push(route.request().url());
        await route.abort('blockedbyclient');
      },
    );
  }

  async function type(field: Locator, text: string) {
    for (let attempt = 0; attempt < 3; attempt++) {
      await field.click();
      await field.press('ControlOrMeta+A');
      await field.pressSequentially(text, { delay: 18 });
      if (await field.inputValue() === text) return;
    }
    await expect(field).toHaveValue(text);
  }

  async function open(target: Page, path: string) {
    await target.goto(path);
    await ensureFlutterSemantics(target);
  }

  await guardCloudRequests(page);

  // 1. Create a brand-new teacher account via real Firebase Auth (emulator).
  await open(page, '/');
  await page.getByRole('button', { name: 'Create account', exact: true }).click();
  await type(page.getByRole('textbox', { name: 'Name' }).first(), 'Commercial Teacher');
  await type(page.getByRole('textbox', { name: 'Email' }).first(), email);
  await type(page.getByRole('textbox', { name: 'Password' }).first(), password);

  const signUpResponse = page.waitForResponse(
    (r) => r.url().includes('accounts:signUp') && r.status() === 200,
  );
  await page.getByRole('button', { name: 'Create account', exact: true }).first().click();
  const uid = (await (await signUpResponse).json()).localId as string;
  expect(uid).toBeTruthy();

  await expect.poll(() => new URL(page.url()).pathname).toBe('/os/home');
  console.log('Journey 1/6: real Firebase Email/Password account created:', uid);

  const userDocRoot =
    `http://127.0.0.1:8180/v1/projects/${project}/databases/(default)/documents/users/${uid}`;

  async function getCollection(subpath: string) {
    const resp = await request.get(`${userDocRoot}/${subpath}`, {
      headers: { Authorization: 'Bearer owner' },
    });
    expect(resp.ok()).toBeTruthy();
    return (await resp.json()).documents ?? [];
  }

  // 2. Create a class and import students.
  await open(page, '/classes');
  await page.getByRole('button', { name: 'Create Class', exact: true }).first().click();
  await type(page.getByRole('textbox', { name: /^Class Name/ }), 'Journey Science 3A');
  await type(page.getByRole('textbox', { name: /^Subject/ }), 'Science');
  await page.getByRole('button', { name: 'Create', exact: true }).click();
  await expect(page.locator('flt-semantics-host').getByText('Class created', { exact: true })).toBeVisible();

  const classes = await getCollection('classes');
  const createdClass = classes.find(
    (d: any) => d.fields?.className?.stringValue === 'Journey Science 3A',
  );
  expect(createdClass).toBeTruthy();
  const classId = createdClass.fields.classId.stringValue as string;

  await open(page, `/os/class/${classId}/students`);
  await page.getByRole('button', { name: 'Paste from spreadsheet', exact: true }).click();
  const rows = page.getByRole('textbox', { name: /Roster rows/ });
  const rosterTsv =
    'studentId\tchineseName\tenglishFirstName\tenglishLastName\n' +
    'j-101\t學生甲\tAlex\tLin\n' +
    'j-102\t學生乙\tMaya\tChen';
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.evaluate((text) => navigator.clipboard.writeText(text), rosterTsv);
  for (let attempt = 0; attempt < 3; attempt++) {
    await rows.click();
    await rows.press('ControlOrMeta+A');
    await rows.press('ControlOrMeta+V');
    if (await rows.inputValue() === rosterTsv) break;
  }
  await expect(rows).toHaveValue(rosterTsv);
  await rows.press('Tab');
  await page.getByRole('button', { name: 'Preview', exact: true }).click();
  await page.getByRole('button', { name: 'Import 2 students', exact: true }).click();
  await expect(page.locator('flt-semantics-host').getByText(/Imported 2 students/)).toBeVisible();
  expect(await getCollection(`classes/${classId}/students`)).toHaveLength(2);
  console.log('Journey 2/6: class created and 2 students imported to Firestore');

  // 3. Import a real CSV timetable and verify owner-scoped Firestore sync.
  await open(page, '/os/planner');
  const csvBody =
    'Time,Monday,Tuesday,Wednesday,Thursday,Friday\n' +
    '08:10-09:00,Journey Science 3A,Journey Science 3A,Journey Science 3A,Journey Science 3A,Journey Science 3A\n';
  const [fileChooser] = await Promise.all([
    page.waitForEvent('filechooser'),
    page.getByRole('button', { name: 'Import timetable', exact: true }).first().click(),
  ]);
  await fileChooser.setFiles({
    name: 'journey-timetable.csv',
    mimeType: 'text/csv',
    buffer: Buffer.from(csvBody, 'utf8'),
  });
  await page.getByRole('button', { name: 'Confirm and save', exact: true }).click();

  await expect.poll(async () => {
    const syncResp = await request.get(
      `${userDocRoot}/teacherTimetableSync/current`,
      { headers: { Authorization: 'Bearer owner' } },
    );
    if (!syncResp.ok()) return null;
    const doc = await syncResp.json();
    return doc.fields?.ownerId?.stringValue ?? null;
  }).toBe(uid);
  console.log('Journey 3/6: timetable imported and synced to Firestore under /users/{uid}');

  // 4. Teach: verify Classroom and self-hosted Teaching Studio load cleanly.
  await open(page, `/os/class/${classId}/classroom`);
  await expect(page.getByText('Fit to screen').first()).toBeVisible();
  await page.goto('/teaching-studio/');
  await expect(page.getByRole('heading', { name: 'Teaching Studio', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Save board', exact: true })).toBeEnabled();
  console.log('Journey 4/6: Classroom and Teaching Studio verified');

  // 5. Close and reopen on a completely fresh browser context (zero local cache).
  const freshContext = await browser.newContext({
    viewport: { width: 1440, height: 900 },
  });
  const freshPage = await freshContext.newPage();
  try {
    await guardCloudRequests(freshPage);
    await open(freshPage, '/');
    await type(freshPage.getByRole('textbox', { name: 'Email' }).first(), email);
    await type(freshPage.getByRole('textbox', { name: 'Password' }).first(), password);
    const signInResponse = freshPage.waitForResponse(
      (r) => r.url().includes('accounts:signInWithPassword') && r.status() === 200,
    );
    await freshPage.getByRole('button', { name: /^Sign in$/i }).first().click();
    expect((await (await signInResponse).json()).localId).toBe(uid);
    await expect.poll(() => new URL(freshPage.url()).pathname).toBe('/os/home');

    await open(freshPage, '/classes');
    await expect(
      freshPage.getByRole('group', { name: /Journey Science 3A/ }),
    ).toBeVisible();

    await open(freshPage, '/os/planner');
    await expect(
      freshPage.locator('flt-semantics-host').getByText(/Journey Science 3A/).first(),
    ).toBeVisible();
    console.log('Journey 5/6: fresh-browser sign-in hydrated class and synced timetable');

    // 6. Grade & Export: enter a real score in the NEW Native Gradebook and export Excel (.xlsx).
    await open(freshPage, `/os/class/${classId}/gradebook`);
    await expect(
      freshPage.getByRole('button', { name: 'Export Excel', exact: true }),
    ).toBeVisible();
    await expect(
      freshPage.getByRole('columnheader', { name: 'Final', exact: true }),
    ).toBeVisible();

    const studentRow = freshPage.getByRole('row', { name: /Alex Lin/ });
    const examInput = studentRow.getByRole('textbox').first();
    await type(examInput, '85');
    await examInput.press('Enter');
    await expect.poll(async () => {
      const resp = await request.get(
        `${userDocRoot}/classes/${classId}/exams/j-101`,
        { headers: { Authorization: 'Bearer owner' } },
      );
      if (!resp.ok()) return null;
      const f = (await resp.json()).fields?.examScore;
      return f ? Number(f.doubleValue ?? f.integerValue) : null;
    }).toBe(85);

    const downloadPromise = freshPage.waitForEvent('download');
    await freshPage.getByRole('button', { name: 'Export Excel', exact: true }).click();
    const download = await downloadPromise;
    expect(download.suggestedFilename().toLowerCase()).toContain('.xlsx');
    console.log('Journey 6/6: Native Gradebook score saved and Excel exported:', download.suggestedFilename());
  } finally {
    await freshContext.close();
  }

  expect(
    unexpectedCloudRequests,
    'Emulator journey contacted live Firebase endpoints',
  ).toEqual([]);
});

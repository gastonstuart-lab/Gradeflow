import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { createRequire } from 'node:module';

const repoRoot = 'C:\\Users\\Stuart\\Projects\\Gradeflow';
const outDir = 'C:\\Users\\Stuart\\.gemini\\antigravity\\brain\\fc76c0d3-e92c-4c17-b581-57bfc2d0cb74\\scratch\\after_v2';
mkdirSync(outDir, { recursive: true });

const requireFromRepo = createRequire(resolve(repoRoot, 'package.json'));
const requireFromStaging = createRequire(resolve(repoRoot, 'staging-tests/package.json'));
const { chromium } = requireFromRepo('playwright');
const { initializeApp, deleteApp } = requireFromStaging('firebase/app');
const { getAuth, connectAuthEmulator, createUserWithEmailAndPassword } = requireFromStaging('firebase/auth');
const { getFirestore, connectFirestoreEmulator, doc, setDoc } = requireFromStaging('firebase/firestore');

const PROJECT_ID = 'demo-gradeflow-v2-staging';
const EMAIL = 'p0-recovery@example.invalid';
const PASSWORD = 'FakePassword-Teacher123!';
const CLASS_ID = 'class-p0-20-browser';

async function seed20StudentClass() {
  const app = initializeApp(
    {
      apiKey: 'emulator-only-not-a-real-api-key',
      appId: '1:1234567890:web:local-emulator',
      authDomain: `${PROJECT_ID}.firebaseapp.com`,
      projectId: PROJECT_ID,
    },
    'p0-seed',
  );
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  const db = getFirestore(app);
  connectFirestoreEmulator(db, '127.0.0.1', 8180);

  try {
    const { user } = await createUserWithEmailAndPassword(auth, EMAIL, PASSWORD);
    const uid = user.uid;
    const now = new Date().toISOString();
    const classPath = ['users', uid, 'classes', CLASS_ID];
    await setDoc(doc(db, ...classPath), {
      classId: CLASS_ID,
      className: 'Synthetic Physics 10B',
      subject: 'Physics',
      schoolYear: '2026-2027',
      term: 'Semester 1',
      teacherId: uid,
      courseworkWeightPercent: 40,
      createdAt: now,
      updatedAt: now,
      isArchived: false,
    });

    for (let i = 1; i <= 20; i++) {
      const sid = `syn-${String(i).padStart(2, '0')}`;
      await setDoc(doc(db, ...classPath, 'students', sid), {
        studentId: sid,
        classId: CLASS_ID,
        chineseName: `測試生${i}`,
        englishFirstName: 'Synthetic',
        englishLastName: `Pupil${String(i).padStart(2, '0')}`,
        seatNo: String(i),
        createdAt: now,
        updatedAt: now,
      });
      const examScore =
        i === 1
          ? 85
          : i === 2
            ? 78
            : i === 3
              ? 80
              : 70 + ((i * 6) % 29);
      await setDoc(doc(db, ...classPath, 'exams', sid), {
        studentId: sid,
        examScore,
        createdAt: now,
        updatedAt: now,
      });
    }

    const cats = [
      ['cat-part', 'Participation', 25, (i) => (i === 1 ? 80 : i === 2 ? 75 : i === 3 ? 82 : 72 + ((i * 5) % 27))],
      ['cat-hw', 'Homework', 25, (i) => (i === 1 ? 100 : i === 2 ? 85 : i === 3 ? 88 : 74 + ((i * 7) % 25))],
      ['cat-quiz', 'Quizzes', 25, (i) => (i === 1 ? 92 : i === 2 ? 0 : i === 3 ? null : 68 + ((i * 9) % 30))],
      ['cat-cw', 'Classwork', 25, (i) => (i === 1 ? 90 : i === 2 ? 80 : i === 3 ? 84 : 76 + ((i * 4) % 23))],
    ];
    for (const [cid, name, weightPercent, scoreForStudent] of cats) {
      await setDoc(doc(db, ...classPath, 'categories', cid), {
        categoryId: cid,
        classId: CLASS_ID,
        name,
        weightPercent,
        aggregationMethod: 'average',
        aggregationParam: null,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      });
      const itemId = `item-${cid}`;
      await setDoc(doc(db, ...classPath, 'gradeItems', itemId), {
        gradeItemId: itemId,
        categoryId: cid,
        classId: CLASS_ID,
        name: `${name} 1`,
        maxScore: 100,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      });
      for (let i = 1; i <= 20; i++) {
        const score = scoreForStudent(i);
        if (score === null) continue; // Explicit blank / missing score on syn-03 Quizzes
        const sid = `syn-${String(i).padStart(2, '0')}`;
        await setDoc(doc(db, ...classPath, 'gradeItems', itemId, 'scores', sid), {
          studentId: sid,
          gradeItemId: itemId,
          score,
          createdAt: now,
          updatedAt: now,
        });
      }
    }
    console.log('Seeded 20-student synthetic class for uid:', uid);
    return uid;
  } finally {
    await deleteApp(app);
  }
}

async function waitForServer(url, timeoutMs = 30000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const res = await fetch(url);
      if (res.ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 400));
  }
  throw new Error(`Timed out waiting for ${url}`);
}

async function main() {
  const server = spawn('node', ['staging-tests/serve-complete-app.mjs'], {
    cwd: repoRoot,
    stdio: 'pipe',
  });
  let browser;
  try {
    await waitForServer('http://127.0.0.1:7357/');
    await seed20StudentClass();

    browser = await chromium.launch({ headless: true });
    const context = await browser.newContext({
      viewport: { width: 1440, height: 900 },
      acceptDownloads: true,
    });
    const page = await context.newPage();

    const forbidden = [];
    await page.route(
      /https:\/\/(identitytoolkit|securetoken|firestore|cloudfunctions)\.googleapis\.com\//,
      (route) => {
        forbidden.push(new URL(route.request().url()).hostname);
        return route.abort();
      },
    );

    async function ready() {
      const enable = page.locator('button[aria-label="Enable accessibility"]').first();
      if (await enable.isVisible({ timeout: 5000 }).catch(() => false)) {
        await enable.click();
      }
      await page.waitForSelector('flt-semantics-host', {
        state: 'attached',
        timeout: 30000,
      });
    }

    async function type(field, value) {
      for (let attempt = 0; attempt < 3; attempt++) {
        await field.click();
        await field.press('ControlOrMeta+A');
        if (value) await field.pressSequentially(value, { delay: 20 });
        else await field.press('Backspace');
        if ((await field.inputValue()) === value) return;
      }
      assert.equal(await field.inputValue(), value);
    }

    await page.goto('http://127.0.0.1:7357/');
    await ready();

    await type(page.getByRole('textbox', { name: 'Email' }).first(), EMAIL);
    await type(page.getByRole('textbox', { name: 'Password' }).first(), PASSWORD);
    const signIn = page.waitForResponse(
      (r) =>
        r.url().startsWith('http://127.0.0.1:9099/') &&
        r.url().includes('accounts:signInWithPassword'),
    );
    await page.getByRole('button', { name: /^Sign in$/i }).first().click();
    const uid = (await (await signIn).json()).localId;
    assert.equal(typeof uid, 'string');
    await page.waitForFunction(() => window.location.pathname === '/os/home', {
      timeout: 30000,
    });

    await page.goto(`http://127.0.0.1:7357/os/class/${CLASS_ID}/gradebook`);
    await ready();

    // Wait for PeriodGradebookWorkspace + NativeGradebookView (with 20 students & Export Excel).
    await page.getByRole('button', { name: 'Export Excel', exact: true }).waitFor({
      state: 'visible',
      timeout: 45000,
    });
    await page.getByText('20 students', { exact: true }).first().waitFor({ state: 'visible' });
    await page.getByRole('columnheader', { name: 'Final', exact: true }).waitFor({
      state: 'visible',
    });
    assert.equal(await page.getByRole('slider').count(), 0, 'Must have zero Sliders');
    // Confirm populated active grades: syn-01 numeric, syn-02 explicit 0, syn-03 explicit blank.
    const syn02Init = page.getByRole('row', { name: /Synthetic Pupil02/ });
    await syn02Init.getByRole('cell', { name: '0', exact: true }).first().waitFor({ state: 'visible' });
    const syn03Init = page.getByRole('row', { name: /Synthetic Pupil03/ });
    await syn03Init.getByRole('cell', { name: '—', exact: true }).first().waitFor({ state: 'visible' });

    // Capture initial-load populated active-period screenshots across all 4 viewports BEFORE rollover.
    for (const [name, width, height] of [
      ['after_v2_desktop_1440x900.png', 1440, 900],
      ['after_v2_surface_1280x800.png', 1280, 800],
      ['after_v2_mobile_390x844.png', 390, 844],
      ['after_v2_narrow_360x800.png', 360, 800],
    ]) {
      await page.setViewportSize({ width, height });
      await page.waitForTimeout(500);
      const docOverflow = await page.evaluate(
        () => document.documentElement.scrollWidth - window.innerWidth,
      );
      assert.ok(docOverflow <= 0, `${name} outer horizontal overflow: ${docOverflow}`);
      await page.screenshot({ path: resolve(outDir, name) });
      console.log(`Captured ${name} (outer overflow=${docOverflow})`);
    }

    // Verify mobile overflow menu opens cleanly at 360x800 with moved actions reachable.
    await page.getByLabel('More actions').first().click();
    await page.getByText('New grading period').first().waitFor({ state: 'visible', timeout: 10000 });
    await page.getByText('Private participation').first().waitFor({ state: 'visible' });
    await page.getByText('Edit category weights').first().waitFor({ state: 'visible' });
    await page.getByText('Reload').first().waitFor({ state: 'visible' });
    await page.keyboard.press('Escape');
    await page.waitForTimeout(300);

    // Return to desktop 1440x900 for functional grading, persistence, rollover, and export verification.
    await page.setViewportSize({ width: 1440, height: 900 });
    await page.waitForTimeout(400);

    // Verify GPA / Exam split -> 70/30, reload, confirm persisted via Cloud Function!
    await page.getByRole('button', { name: 'GPA / Exam split', exact: true }).click();
    await type(
      page.getByRole('textbox', { name: 'Coursework / GPA percentage', exact: true }),
      '70',
    );
    await page.getByRole('button', { name: 'Apply to this class', exact: true }).click();
    await page.getByText('GPA 70% + Exam 30%', { exact: true }).first().waitFor({
      state: 'visible',
      timeout: 20000,
    });

    // Edit Quizzes score on syn-01 -> 96 (Quizzes=96, HW=100, CW=90, Part=80 -> GPA 91.50, Exam 85 -> Final 89.55).
    await page.getByRole('checkbox', { name: 'Quizzes', exact: true }).click();
    const quizField = page
      .getByRole('row', { name: /Synthetic Pupil01/ })
      .getByRole('textbox')
      .first();
    await type(quizField, '96');
    await quizField.press('Enter');
    await page.getByText('All changes saved').first().waitFor({ state: 'visible', timeout: 20000 });

    await page.reload();
    await ready();
    await page.getByRole('button', { name: 'Export Excel', exact: true }).waitFor({
      state: 'visible',
      timeout: 30000,
    });
    await page.getByText('GPA 70% + Exam 30%', { exact: true }).first().waitFor({ state: 'visible' });
    const syn01Row = page.getByRole('row', { name: /Synthetic Pupil01/ });
    await syn01Row.getByRole('cell', { name: '91.50', exact: true }).waitFor({ state: 'visible' });
    await syn01Row.getByRole('cell', { name: '89.55', exact: true }).waitFor({ state: 'visible' });

    // Start a new grading period (rollover via Cloud Function rolloverGradingPeriod!).
    await page.getByRole('button', { name: 'New grading period', exact: true }).click();
    await page.getByRole('button', { name: 'Archive current & start', exact: true }).click();
    await page.getByRole('row', { name: /Synthetic Pupil01/ }).getByRole('cell', { name: '—', exact: true }).first().waitFor({
      state: 'visible',
      timeout: 30000,
    });

    // Export active period XLSX and inspect actual cells.
    const activeDownloadPromise = page.waitForEvent('download');
    await page.getByRole('button', { name: 'Export Excel', exact: true }).click();
    const activeDl = await activeDownloadPromise;
    assert.ok(activeDl.suggestedFilename().startsWith(`gradebook_${CLASS_ID}_`));
    const activePath = resolve(outDir, 'active-period.xlsx');
    await activeDl.saveAs(activePath);
    const activeXlsx = JSON.parse(
      execFileSync('C:\\Python314\\python.exe', ['staging-tests/inspect-gradebook-xlsx.py', activePath], {
        cwd: repoRoot,
        encoding: 'utf8',
      }),
    );
    const activeDefaultSheet = Object.keys(activeXlsx).find((k) => k !== 'Periods');
    assert.equal(activeXlsx[activeDefaultSheet].rows.length, 21, 'Active XLSX must have header + 20 students');
    assert.equal(activeXlsx[activeDefaultSheet].formulas.length, 0);

    // Switch to archived period, verify read-only (0 textboxes), capture archived screenshot at 1280x800, export historical XLSX!
    await page.getByRole('button', { name: /· Active/ }).first().click();
    await page.getByRole('menuitem', { name: /· Archived/ }).or(page.getByRole('option', { name: /· Archived/ })).first().click();
    await page.getByRole('button', { name: 'Export historical Excel', exact: true }).waitFor({ state: 'visible', timeout: 20000 });
    await page.getByText('Archived period · Read only', { exact: true }).first().waitFor({ state: 'visible' });
    assert.equal(await page.getByRole('textbox').count(), 0, 'Archived period must have 0 textboxes');

    await page.setViewportSize({ width: 1280, height: 800 });
    await page.waitForTimeout(500);
    await page.screenshot({ path: resolve(outDir, 'after_v2_archived_1280x800.png') });
    console.log('Captured after_v2_archived_1280x800.png');
    await page.setViewportSize({ width: 1440, height: 900 });
    await page.waitForTimeout(300);

    const histDownloadPromise = page.waitForEvent('download');
    await page.getByRole('button', { name: 'Export historical Excel', exact: true }).click();
    const histDl = await histDownloadPromise;
    assert.ok(histDl.suggestedFilename().startsWith(`historical_${CLASS_ID}_`));
    const histPath = resolve(outDir, 'historical-period.xlsx');
    await histDl.saveAs(histPath);
    const histXlsx = JSON.parse(
      execFileSync('C:\\Python314\\python.exe', ['staging-tests/inspect-gradebook-xlsx.py', histPath], {
        cwd: repoRoot,
        encoding: 'utf8',
      }),
    );
    const histDefaultSheet = Object.keys(histXlsx).find((k) => k !== 'Periods');
    assert.equal(histXlsx[histDefaultSheet].rows.length, 21, 'Historical XLSX must have header + 20 students');
    // Look up columns by header name: Classwork=90, Homework=100, Participation=80, Quizzes=96, GPA=91.5, Exam=85, Final=89.55
    const histHeaders = histXlsx[histDefaultSheet].rows[0];
    const syn01XlsxRow = histXlsx[histDefaultSheet].rows[1];
    assert.equal(syn01XlsxRow[0], 'syn-01');
    const col = (prefix) => histHeaders.findIndex((h) => String(h).startsWith(prefix));
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Classwork')]) - 90) < 1e-4);
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Homework')]) - 100) < 1e-4);
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Participation')]) - 80) < 1e-4);
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Quizzes')]) - 96) < 1e-4);
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Process Score')]) - 91.5) < 1e-4);
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Exam Score')]) - 85) < 1e-4);
    assert.ok(Math.abs(Number(syn01XlsxRow[col('Final Grade')]) - 89.55) < 1e-4);

    assert.deepEqual(forbidden, [], 'Must make zero production Firebase calls');
    console.log('ALL P0 BROWSER/EMULATOR ACCEPTANCE CHECKS PASSED!');
  } catch (err) {
    if (browser) {
      const pages = browser.contexts().flatMap((c) => c.pages());
      if (pages.length > 0) {
        await pages[0].screenshot({ path: resolve(outDir, 'debug_failure.png') }).catch(() => {});
        console.log('DEBUG TEXT:', await pages[0].locator('flt-semantics-host').innerText().catch(() => 'none'));
      }
    }
    throw err;
  } finally {
    if (browser) await browser.close();
    server.kill();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

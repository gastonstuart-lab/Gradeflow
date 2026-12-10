import { test, expect } from '@playwright/test';
import { readFile } from 'node:fs/promises';

function worksheet() {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 5 0 R >> >> /Contents 6 0 R >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 5 0 R >> >> /Contents 7 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    ...[1, 2].map(n => { const stream = `BT /F1 22 Tf 55 770 Td (Fictional worksheet page ${n}) Tj ET\n`; return `<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}endstream`; }),
  ];
  let pdf = '%PDF-1.7\n'; const offsets = [0];
  objects.forEach((object, index) => { offsets.push(Buffer.byteLength(pdf)); pdf += `${index + 1} 0 obj\n${object}\nendobj\n`; });
  const xref = Buffer.byteLength(pdf);
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  pdf += offsets.slice(1).map(offset => `${String(offset).padStart(10, '0')} 00000 n \n`).join('');
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(pdf);
}

async function openMenu(scope, name) {
  const trigger = scope.getByRole('button', { name, exact: true });
  if (await trigger.getAttribute('aria-expanded') !== 'true') await trigger.click();
}

async function ready(page, testInfo) {
  const outside = [];
  page.on('pageerror', error => console.log('BROWSER_ERROR:', error.message));
  page.on('console', message => { if (message.type() === 'error') console.log('BROWSER_CONSOLE:', message.text()); });
  page.on('requestfailed', request => console.log('REQUEST_FAILED:', request.url(), request.failure()?.errorText));
  page.on('request', request => { const url = new URL(request.url());
    if (url.protocol.startsWith('http') && url.hostname !== '127.0.0.1') outside.push(url.origin);
  });
  page.on('dialog', dialog => dialog.accept());
  await page.goto('/?classId=fictional-class');
  await expect(page.getByRole('link', { name: 'Home', exact: true })).toHaveAttribute('href', '/os/home');
  await expect(page.getByRole('link', { name: 'Gradebook', exact: true })).toHaveAttribute('href', '/os/class/fictional-class/gradebook');
  await expect(page.getByRole('link', { name: 'Classroom', exact: true })).toHaveAttribute('target', '_blank');
  await openMenu(page, 'File');
  await expect(page.getByRole('button', { name: 'Save board', exact: true })).toBeEnabled();
  await page.getByRole('button', { name: 'File', exact: true }).click();
  if (testInfo.project.name.endsWith('dark')) {
    await openMenu(page, 'View');
    await page.getByRole('button', { name: 'Dark theme', exact: true }).click();
  }
  return outside;
}

async function saveScene(page) {
  await openMenu(page, 'File');
  const [download] = await Promise.all([page.waitForEvent('download'), page.getByRole('button', { name: 'Save board', exact: true }).click()]);
  return JSON.parse(await readFile(await download.path(), 'utf8'));
}

test('pen drawing, editable save/open, invalid-file preservation and image export', async ({ page }, testInfo) => {
  const outside = await ready(page, testInfo);
  const canvas = page.locator('canvas.interactive');
  await expect(canvas).toBeVisible();
  const box = await canvas.boundingBox();
  const x = box.x + box.width * .45, y = box.y + box.height * .5;
  await page.mouse.click(x, y); await page.keyboard.press('p');
  const pen = await page.context().newCDPSession(page);
  await pen.send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', buttons: 1, pointerType: 'pen', force: .2 });
  for (let i = 1; i <= 25; i++) await pen.send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: x + i * 5, y: y + Math.sin(i / 5) * 35, button: 'left', buttons: 1, pointerType: 'pen', force: .2 + i / 40 });
  await pen.send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: x + 125, y: y + Math.sin(5) * 35, button: 'left', buttons: 0, pointerType: 'pen', force: 0 });
  const scene = await saveScene(page);
  expect(scene.type).toBe('excalidraw');
  const strokes = scene.elements.filter(e => e.type === 'freedraw' && !e.isDeleted);
  expect(strokes.length).toBeGreaterThan(0);
  expect(strokes[0].points.length).toBeGreaterThan(5);
  expect(strokes[0].pressures.length).toBeGreaterThan(0);
  if (testInfo.project.name.startsWith('surface')) {
    await pen.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: x + 150, y: y + 60, radiusX: 30, radiusY: 20 }] });
    await pen.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: x + 180, y: y + 90, radiusX: 30, radiusY: 20 }] });
    await pen.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
    const afterPalm = await saveScene(page);
    expect(afterPalm.elements.filter(e => e.type === 'freedraw' && !e.isDeleted)).toHaveLength(strokes.length);
  }
  await page.getByTestId('board-file').setInputFiles({ name: 'bad.excalidraw', mimeType: 'application/json', buffer: Buffer.from('{}') });
  await expect(page.getByRole('status', { name: 'Save and file status' })).toContainText('Could not open');
  const preserved = await saveScene(page);
  expect(preserved.elements.filter(e => !e.isDeleted).map(e => e.id)).toEqual(scene.elements.filter(e => !e.isDeleted).map(e => e.id));
  await page.getByTestId('board-file').setInputFiles({ name: 'lesson.excalidraw', mimeType: 'application/json', buffer: Buffer.from(JSON.stringify(scene)) });
  await expect(page.getByRole('status', { name: 'Save and file status' })).toContainText('Opened lesson.excalidraw');
  await openMenu(page, 'File');
  const [png] = await Promise.all([page.waitForEvent('download'), page.getByRole('button', { name: 'Export PNG', exact: true }).click()]);
  const bytes = await readFile(await png.path());
  expect(bytes.subarray(1, 4).toString()).toBe('PNG');
  await openMenu(page, 'Teaching tools');
  await page.getByRole('button', { name: 'Start', exact: true }).click();
  await expect(page.getByLabel('Time remaining')).not.toHaveText('05:00');
  await page.getByRole('button', { name: 'Pause', exact: true }).click();
  await page.screenshot({ path: testInfo.outputPath('whiteboard.png') });
  expect(outside).toEqual([]);
});

test('real PDF editor writes ink and saves a two-page annotated copy', async ({ page }, testInfo) => {
  const outside = await ready(page, testInfo);
  await page.getByRole('button', { name: 'Annotate PDF', exact: true }).click();
  await page.getByTestId('pdf-file').setInputFiles({ name: 'fictional-worksheet.pdf', mimeType: 'application/pdf', buffer: worksheet() });
  const frame = page.frameLocator('iframe[title="PDF annotation editor"]');
  try { await expect(frame.locator('#numPages')).toContainText('2'); }
  catch (error) { console.log('PDF_ACCESSIBILITY:', await frame.locator('body').ariaSnapshot()); throw error; }
  await expect(frame.locator('#editorInkButton')).toBeVisible();
  await frame.locator('#editorInkButton').click();
  const paper = frame.locator('.page[data-page-number="1"]');
  await expect(paper.locator('canvas')).toBeVisible();
  const bounds = await paper.boundingBox();
  await page.mouse.move(bounds.x + bounds.width * .25, bounds.y + bounds.height * .25);
  await page.mouse.down();
  for (let i = 1; i <= 20; i++) await page.mouse.move(bounds.x + bounds.width * (.25 + i * .01), bounds.y + bounds.height * .25 + Math.sin(i / 3) * 15);
  await page.mouse.up();
  await frame.locator('#editorInkButton').click();
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  const editor = page.locator('iframe[title="PDF annotation editor"]');
  const originalHeight = (await editor.boundingBox()).height;
  await openMenu(page, 'View');
  await page.getByRole('button', { name: 'Hide controls', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Show controls ▾', exact: true })).toBeVisible();
  const focused = await editor.boundingBox();
  expect(focused.y).toBe(0);
  expect(focused.height).toBe(testInfo.project.use.viewport.height);
  expect(focused.height).toBeGreaterThan(originalHeight);
  await page.getByRole('button', { name: 'Show controls ▾', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Open PDF', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Hide controls ▴', exact: true }).click();
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await page.screenshot({ path: testInfo.outputPath('pdf-focus-mode.png') });
  await page.getByRole('button', { name: 'Show controls ▾', exact: true }).click();
  await openMenu(page, 'View');
  await page.getByRole('button', { name: 'Leave focus mode', exact: true }).click();
  const [download] = await Promise.all([page.waitForEvent('download'), frame.locator('#downloadButton').click()]);
  const saved = await readFile(await download.path());
  expect(saved.subarray(0, 5).toString()).toBe('%PDF-');
  const info = await frame.locator('body').evaluate(async (_, data) => {
    const pdfjs = await import('/pdfjs/build/pdf.mjs');
    const loading = pdfjs.getDocument({ data: new Uint8Array(data), isEvalSupported: false });
    const doc = await loading.promise;
    try {
      const page = await doc.getPage(1);
      const annotations = await page.getAnnotations();
      const text = await page.getTextContent();
      return { pages: doc.numPages, ink: annotations.filter(a => a.annotationType === 15).length, text: text.items.map(item => item.str || '').join(' ') };
    } finally { await loading.destroy(); }
  }, Array.from(saved));
  expect(info.pages).toBe(2); expect(info.ink).toBeGreaterThan(0);
  expect(info.text).toContain('Fictional worksheet page 1');
  await page.screenshot({ path: testInfo.outputPath('pdf-annotation.png') });
  expect(outside).toEqual([]);
});

test('native fullscreen enters and exits without losing the loaded worksheet', async ({ page }, testInfo) => {
  const outside = await ready(page, testInfo);
  await page.getByTestId('pdf-file').setInputFiles({ name: 'fullscreen.pdf', mimeType: 'application/pdf', buffer: worksheet() });
  const frame = page.frameLocator('iframe[title="PDF annotation editor"]');
  await expect(frame.locator('#numPages')).toContainText('2');
  await frame.locator('#editorInkButton').click();
  const paper = frame.locator('.page[data-page-number="1"]');
  await expect(paper.locator('canvas')).toBeVisible();
  const box = await paper.boundingBox();
  const x = box.x + box.width * .25, y = box.y + box.height * .25;
  await page.mouse.move(x, y); await page.mouse.down();
  await page.mouse.move(x + 80, y + 10, { steps: 10 }); await page.mouse.up();
  await frame.locator('#editorInkButton').click();
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await page.getByRole('button', { name: 'Full screen', exact: true }).click();
  await expect.poll(() => page.evaluate(() => document.fullscreenElement === document.documentElement)).toBe(true);
  await page.getByRole('button', { name: 'Show controls ▾', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Exit full screen', exact: true })).toBeVisible();
  await openMenu(page, 'View');
  await page.getByRole('button', { name: 'Leave focus mode', exact: true }).click();
  await expect.poll(() => page.evaluate(() => document.fullscreenElement === null)).toBe(true);
  await expect(page.getByRole('button', { name: 'Full screen', exact: true })).toBeVisible();
  await expect(frame.locator('#numPages')).toContainText('2');
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  expect(outside).toEqual([]);
});

test('denied fullscreen keeps the explanation visible and focus mode available', async ({ page }, testInfo) => {
  await ready(page, testInfo);
  await page.evaluate(() => {
    document.documentElement.requestFullscreen = () => Promise.reject(new DOMException('Denied', 'NotAllowedError'));
  });
  await page.getByRole('button', { name: 'Full screen', exact: true }).click();
  await expect(page.getByRole('status', { name: 'Save and file status' })).toBeVisible();
  await expect(page.getByRole('status', { name: 'Save and file status' })).toContainText('Browser full screen is unavailable');
  await openMenu(page, 'View');
  await expect(page.getByRole('button', { name: 'Hide controls', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Hide controls', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Show controls ▾', exact: true })).toBeVisible();
  expect(await page.evaluate(() => document.fullscreenElement)).toBeNull();
});

test('PDF handwriting stays separate and pen eraser deletes only touched ink with undo', async ({ page }, testInfo) => {
  const pageErrors = [];
  page.on('pageerror', error => pageErrors.push(error.message));
  const outside = await ready(page, testInfo);
  await page.getByTestId('pdf-file').setInputFiles({ name: 'pen-check.pdf', mimeType: 'application/pdf', buffer: worksheet() });
  const frame = page.frameLocator('iframe[title="PDF annotation editor"]');
  await expect(frame.locator('#numPages')).toContainText('2');
  await frame.locator('#editorInkButton').click();
  const paper = frame.locator('.page[data-page-number="1"]');
  const box = await paper.boundingBox();
  const origin = { x: box.x + box.width * .2, y: box.y + box.height * .2 };
  const pen = await page.context().newCDPSession(page);
  async function stroke(points) {
    const [first, ...rest] = points;
    await pen.send('Input.dispatchMouseEvent', { type: 'mousePressed', x: first[0], y: first[1], button: 'left', buttons: 1, pointerType: 'pen', force: .5 });
    for (const [x, y] of rest) await pen.send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'left', buttons: 1, pointerType: 'pen', force: .5 });
    const [x, y] = points.at(-1);
    await pen.send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', buttons: 0, pointerType: 'pen' });
  }
  const { x, y } = origin;
  await stroke([[x, y], [x + 40, y + 40], [x + 80, y + 80], [x + 120, y + 40], [x + 160, y]]);
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await stroke([[x + 200, y], [x + 230, y], [x + 260, y]]);
  // Start inside the first stroke's bounding box, in empty space.
  await stroke([[x + 80, y + 15], [x + 90, y + 15], [x + 100, y + 15]]);
  await expect(paper.locator('.inkEditor')).toHaveCount(3);
  await expect(paper.locator('.selectedEditor')).toHaveCount(0);
  await expect(frame.locator('#editorInkButton')).toHaveClass(/toggled/);
  async function eraser(type, px, py, buttons) {
    const iframe = await page.locator('iframe[title="PDF annotation editor"]').boundingBox();
    await frame.locator('body').evaluate((_, args) => {
      const target = document.elementFromPoint(args.x, args.y);
      target.dispatchEvent(new PointerEvent(args.type, { bubbles: true, cancelable: true, pointerId: 91, pointerType: 'pen', button: args.type === 'pointermove' ? -1 : 5, buttons: args.buttons, clientX: args.x, clientY: args.y }));
    }, { type, x: px - iframe.x, y: py - iframe.y, buttons });
  }
  // An eraser hovering in a selection box must not erase anything.
  await eraser('pointermove', x + 80, y + 35, 0);
  await expect(paper.locator('.inkEditor')).toHaveCount(3);
  await eraser('pointerdown', x + 80, y + 35, 32);
  await eraser('pointerup', x + 80, y + 35, 0);
  await expect(paper.locator('.inkEditor')).toHaveCount(3);
  await eraser('pointerdown', x + 10, y + 7, 32);
  await eraser('pointerup', x + 10, y + 7, 0);
  await expect(paper.locator('.inkEditor')).toHaveCount(2);
  await frame.locator('body').press('Control+z');
  await expect(paper.locator('.inkEditor')).toHaveCount(3);
  await frame.locator('body').press('Control+Shift+z');
  await expect(paper.locator('.inkEditor')).toHaveCount(2);
  // A fast eraser sweep must not jump over a thin stroke between events.
  await eraser('pointerdown', x + 200, y - 20, 32);
  await eraser('pointermove', x + 260, y + 20, 32);
  await eraser('pointerup', x + 260, y + 20, 0);
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await frame.locator('body').press('Control+z');
  await expect(paper.locator('.inkEditor')).toHaveCount(2);
  // Flip back to the tip and continue without selecting the pen again.
  await stroke([[x, y + 120], [x + 30, y + 120], [x + 60, y + 120]]);
  await expect(paper.locator('.inkEditor')).toHaveCount(3);
  const [download] = await Promise.all([page.waitForEvent('download'), frame.locator('#downloadButton').click()]);
  const saved = await readFile(await download.path());
  await page.getByTestId('pdf-file').setInputFiles({ name: 'saved-pen-check.pdf', mimeType: 'application/pdf', buffer: saved });
  await expect(frame.locator('#numPages')).toContainText('2');
  const annotations = await frame.locator('body').evaluate(async () => {
    const doc = window.PDFViewerApplication.pdfDocument;
    return (await (await doc.getPage(1)).getAnnotations()).filter(a => a.annotationType === 15).map(a => a.inkLists.length);
  });
  expect(annotations).toEqual([1, 1, 1]);
  await frame.locator('#editorInkButton').click();
  await expect(paper.locator('.inkEditor')).toHaveCount(3);
  await eraser('pointerdown', x + 230, y, 32);
  await eraser('pointerup', x + 230, y, 0);
  await expect(paper.locator('.inkEditor')).toHaveCount(2);
  await page.screenshot({ path: testInfo.outputPath('independent-pdf-ink.png') });
  expect(pageErrors).toEqual([]);
  expect(outside).toEqual([]);
});



test('quick PDF ink controls change native pen settings and erase a single stroke', async ({ page }, testInfo) => {
  const outside = await ready(page, testInfo);
  await page.getByTestId('pdf-file').setInputFiles({ name: 'quick-tools.pdf', mimeType: 'application/pdf', buffer: worksheet() });
  const frame = page.frameLocator('iframe[title="PDF annotation editor"]');
  const tools = frame.getByRole('group', { name: 'Quick PDF ink tools' });
  await expect(tools).toBeVisible();
  await tools.getByRole('button', { name: 'Pen', exact: true }).click();
  await expect(tools.getByRole('button', { name: 'Pen', exact: true })).toHaveAttribute('aria-pressed', 'true');
  const colour = tools.getByLabel('Pen colour', { exact: true });
  const thickness = tools.getByLabel('Pen thickness', { exact: true });
  await expect(colour).toBeEnabled();
  await expect(thickness).toBeEnabled();
  await colour.fill('#e02020');
  await expect(frame.locator('#editorInkColor')).toHaveValue('#e02020');
  const width = await thickness.getAttribute('max');
  await thickness.fill(width);
  await expect(frame.locator('#editorInkThickness')).toHaveValue(width);
  const paper = frame.locator('.page[data-page-number="1"]');
  const box = await paper.boundingBox();
  const x = box.x + box.width * .25, y = box.y + box.height * .30;
  await page.mouse.move(x, y); await page.mouse.down();
  await page.mouse.move(x + 80, y, { steps: 10 }); await page.mouse.up();
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await tools.getByRole('button', { name: 'Eraser', exact: true }).click();
  await expect(tools.getByRole('button', { name: 'Eraser', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await page.mouse.move(x + 40, y); await page.mouse.down(); await page.mouse.up();
  await expect(paper.locator('.inkEditor')).toHaveCount(0);
  await frame.locator('body').press('Control+z');
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await tools.getByRole('button', { name: 'Pen', exact: true }).click();
  await expect(colour).toBeEnabled();
  await page.screenshot({ path: testInfo.outputPath('pdf-quick-tools.png') });
  expect(outside).toEqual([]);
});


test('embedded workspace retains drawing and PDF ink when its viewport is hidden', async ({ page }) => {
  await page.route('**/synthetic-workspace', route => route.fulfill({
    contentType: 'text/html',
    body: '<button onclick="document.querySelector(\'iframe\').style.visibility=\'hidden\'">Planner</button>' +
      '<button onclick="document.querySelector(\'iframe\').style.visibility=\'visible\'">Whiteboard</button>' +
      '<iframe title="Workspace studio" style="display:block;width:95vw;height:82vh;border:0" src="/?workspace=1&classId=synthetic-class"></iframe>',
  }));
  await page.goto('/synthetic-workspace');
  const studio = page.frameLocator('iframe[title="Workspace studio"]');
  const canvas = studio.locator('canvas.interactive');
  await expect(canvas).toBeVisible();
  await expect(studio.getByRole('link', { name: 'Home', exact: true })).toHaveCount(0);
  const bounds = await canvas.boundingBox();
  const x = bounds.x + bounds.width * .45, y = bounds.y + bounds.height * .5;
  await page.mouse.click(x, y);
  await page.keyboard.press('p');
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + 100, y + 30, { steps: 20 });
  await page.mouse.up();

  await page.getByRole('button', { name: 'Planner', exact: true }).click();
  await page.getByRole('button', { name: 'Whiteboard', exact: true }).click();
  await openMenu(studio, 'File');
  const [board] = await Promise.all([
    page.waitForEvent('download'),
    studio.getByRole('button', { name: 'Save board', exact: true }).click(),
  ]);
  const scene = JSON.parse(await readFile(await board.path(), 'utf8'));
  expect(scene.elements.some(e => e.type === 'freedraw' && !e.isDeleted)).toBe(true);

  await studio.getByRole('button', { name: 'Annotate PDF', exact: true }).click();
  await studio.getByTestId('pdf-file').setInputFiles({
    name: 'fictional-worksheet.pdf', mimeType: 'application/pdf', buffer: worksheet(),
  });
  const pdf = studio.frameLocator('iframe[title="PDF annotation editor"]');
  await expect(pdf.locator('#numPages')).toContainText('2');
  await pdf.locator('#editorInkButton').click();
  const paper = pdf.locator('.page[data-page-number="1"]');
  await expect(paper.locator('canvas')).toBeVisible();
  const paperBounds = await paper.boundingBox();
  await page.mouse.move(paperBounds.x + paperBounds.width * .25, paperBounds.y + paperBounds.height * .25);
  await page.mouse.down();
  await page.mouse.move(paperBounds.x + paperBounds.width * .45, paperBounds.y + paperBounds.height * .27, { steps: 20 });
  await page.mouse.up();
  await pdf.locator('#editorInkButton').click();
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
  await page.getByRole('button', { name: 'Planner', exact: true }).click();
  await page.getByRole('button', { name: 'Whiteboard', exact: true }).click();
  await expect(paper.locator('.inkEditor')).toHaveCount(1);
});

test('compact Studio menus preserve canvas area and an active timer', async ({ page }, testInfo) => {
  await ready(page, testInfo);
  const bar = page.locator('.compact-studio-bar');
  const editors = page.locator('.editors');
  const initial = await editors.boundingBox();
  expect((await bar.boundingBox()).height).toBeLessThanOrEqual(100);
  await expect(page.getByRole('button', { name: 'Save board', exact: true })).toBeHidden();
  await openMenu(page, 'File');
  await expect(page.getByRole('button', { name: 'Save board', exact: true })).toBeEnabled();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('button', { name: 'Save board', exact: true })).toBeHidden();
  await openMenu(page, 'Teaching tools');
  await page.getByLabel('Timer duration').selectOption('60');
  await page.getByRole('button', { name: 'Start', exact: true }).click();
  await expect(page.getByLabel('Time remaining')).not.toHaveText('01:00');
  await page.getByRole('button', { name: 'Teaching tools', exact: true }).click();
  await expect(page.getByLabel('Activity timer summary', { exact: true })).toBeVisible();
  expect((await editors.boundingBox()).height).toBeCloseTo(initial.height, 0);
  await openMenu(page, 'Teaching tools');
  await page.getByRole('button', { name: 'Pin tools', exact: true }).click();
  await expect(page.locator('.teaching-pinned')).toBeVisible();
  await page.getByRole('button', { name: 'Annotate PDF', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Pause', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Pause', exact: true }).click();
  await page.getByRole('button', { name: 'Unpin tools', exact: true }).click();
  await expect(page.locator('#studio-teaching-panel')).toBeHidden();
  await page.getByRole('button', { name: 'Whiteboard', exact: true }).click();
  await page.screenshot({ path: testInfo.outputPath('compact-studio.png') });
});

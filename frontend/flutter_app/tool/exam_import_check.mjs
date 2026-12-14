// Browser integration against an actual recorded Datalab response; no paid OCR replay.
// RECALLAI_LIVE_EXAM points to a JSON returned by /exam-import/extract.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { chromium } = require(process.env.RECALLAI_PLAYWRIGHT || '../../react_reference/node_modules/@playwright/test');
const output = path.resolve(process.env.RECALLAI_REVIEW_DIR || 'validation/exam-import');
fs.mkdirSync(output, { recursive: true });
const errors = [];
const browser = await chromium.launch({ channel: 'msedge', headless: true });
const base = process.env.RECALLAI_DEMO_URL || 'http://127.0.0.1:3000';
async function enable(page) {
  await page.locator('flutter-view').waitFor({ timeout: 60000 });
  const placeholder = page.locator('flt-semantics-placeholder');
  if (await placeholder.count()) await placeholder.evaluate(e => e.click());
  await page.waitForTimeout(500);
}
async function click(page, label) {
  const target = page.getByText(label, { exact: true }).or(page.getByLabel(label, { exact: true })).last();
  for (let i = 0; i < 40; i++) {
    const box = await target.count() ? await target.boundingBox() : null;
    if (box && box.y >= 85 && box.y + box.height < page.viewportSize().height - 85) break;
    await page.mouse.move(page.viewportSize().width * .75, page.viewportSize().height * .6);
    await page.mouse.wheel(0, box && box.y < 85 ? -400 : 400);
    await page.waitForTimeout(100);
  }
  await target.click({ timeout: 10000 });
  await page.waitForTimeout(300);
}
async function top(page) {
  await page.mouse.move(page.viewportSize().width * .75, 300);
  await page.mouse.wheel(0, -20000);
  await page.waitForTimeout(300);
}
try {
  for (const [name, width, height] of [['desktop', 1440, 1000], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
    page.on('pageerror', error => errors.push({ name, message: error.message }));
    await page.goto(`${base}/#/demo/exam-import`);
    await enable(page);
    await page.screenshot({ path: path.join(output, `${name}-upload.png`), fullPage: true });
    await click(page, 'Thử đề mẫu có công thức, bảng và hình');
    await top(page);
    await page.screenshot({ path: path.join(output, `${name}-review.png`), fullPage: true });
    // The Flutter canvas scrolls internally; capture lower questions separately.
    await page.mouse.move(width * .75, height * .6);
    await page.mouse.wheel(0, 750);
    await page.waitForTimeout(300);
    await page.screenshot({ path: path.join(output, `${name}-content.png`), fullPage: true });
    await page.close();
  }
  if (process.env.RECALLAI_LIVE_EXAM) {
    const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
    page.on('pageerror', error => errors.push({ name: 'recorded-ocr', message: error.message }));
    await page.route('**/api/v1/exam-import/extract', route => route.fulfill({
      contentType: 'application/json', body: fs.readFileSync(process.env.RECALLAI_LIVE_EXAM, 'utf8'),
      headers: { 'access-control-allow-origin': '*' },
    }));
    await page.goto(`${base}/#/exam-import`);
    await enable(page);
    const chooser = page.waitForEvent('filechooser');
    await click(page, 'Chọn PDF / ảnh');
    await (await chooser).setFiles(fileURLToPath(new URL('../../../backend/recallai/tests/fixtures/exam_import_demo.png', import.meta.url)));
    await page.waitForTimeout(200);
    await click(page, 'Đọc đề bằng Datalab');
    await page.getByText('3 câu nhận diện', { exact: false }).first().waitFor();
    await top(page);
    await page.screenshot({ path: path.join(output, 'recorded-ocr-review.png'), fullPage: true });
    await page.close();
  }
  fs.writeFileSync(path.join(output, 'browser-results.json'), JSON.stringify({
    errors, viewports: [1440,390], responseReplay: Boolean(process.env.RECALLAI_LIVE_EXAM),
  }, null, 2));
  console.log(JSON.stringify({ errors, screenshots: output }));
  if (errors.length) process.exitCode = 1;
} finally { await browser.close(); }

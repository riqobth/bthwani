const { chromium } = require('playwright');
const { readFileSync } = require('node:fs');
const { createHash } = require('node:crypto');
const { homedir } = require('node:os');
const { join } = require('node:path');
const assert = require('node:assert/strict');

async function verify() {
  const key = createHash('sha256').update(process.cwd()).digest('hex').slice(0, 12);
  const file = join(homedir(), '.local/state/bthwani', key, 'merchant.txt');
  const [email, password] = readFileSync(file, 'utf8').trim().split('\n');
  const browser = await chromium.launch({ headless: true });
  try {
    const context = await browser.newContext();
    const page = await context.newPage();
    const url = 'http://127.0.0.1:60279/';
    await page.goto(url);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByText('دخول', { exact: true }).click();
    const name = 'مسودة اختبار ' + Date.now();
    const requests = [];
    await page.route(url + 'stores', async route => {
      if (route.request().method() !== 'POST') return route.continue();
      requests.push(route.request().postDataJSON());
      if (requests.length !== 1) return route.continue();
      const response = await route.fetch({ maxRedirects: 0 });
      assert.equal(response.status(), 200);
      // Lose the response only after the real server has committed the draft.
      await route.abort();
    });
    await page.getByLabel('اسم المتجر الجديد').fill(name);
    await page.getByText('إنشاء مسودة', { exact: true }).click();
    await page.getByText('إعادة تأكيد الطلب نفسه', { exact: true }).click();
    await page.getByText(name, { exact: true }).first().waitFor();
    assert.equal(requests.length, 2);
    assert.deepEqual(requests[0], requests[1]);
    await page.reload();
    const draft = page.getByText(name, { exact: true });
    await draft.first().waitFor();
    assert.equal(await draft.count(), 1);
    const other = await page.context().newPage();
    await other.goto(url);
    await other.getByText('تسجيل الخروج', { exact: true }).click();
    await other.getByLabel('البريد الإلكتروني').waitFor();
    await page.bringToFront();
    await page.evaluate(() => window.dispatchEvent(new Event('focus')));
    await page.getByLabel('البريد الإلكتروني').waitFor();
    assert.equal(await draft.count(), 0);
    console.log('PASS browser draft retry, durable read and cross-tab logout on focus');
  } finally {
    await browser.close();
  }
}
verify().catch(error => {
  console.error(error.name, error.message.split('\n')[0]);
  process.exitCode = 1;
});

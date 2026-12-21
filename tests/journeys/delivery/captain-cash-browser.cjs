const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { readFileSync } = require('node:fs');

(async () => {
 const [origin, [email, password], orderId] = JSON.parse(readFileSync(0, 'utf8'));
 const browser = await launchBrowser(), coverage = new BrowserCoverage();
 try {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
  await serveFixtureRole(page, origin, 'captain');
  await coverage.start(page, 'captain', origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(email);
  await page.getByLabel('كلمة المرور', { exact: true }).fill(password);
  await page.getByText('دخول', { exact: true }).click();
  await page.getByRole('button', { name: 'المزيد', exact: true }).click();
  await page.getByRole('button', { name: 'العهدة', exact: true }).click();
  await page.getByText('تغطية محجوزة للطلبات (YER)', { exact: true }).waitFor();
  await page.getByText('طلب #' + orderId, { exact: true }).waitFor();
  await page.getByRole('button', { name: 'تأكيد استلام النقد', exact: true }).click();
  await page.getByText('النقد يحتفظ به الكابتن', { exact: true }).waitFor();
  await page.getByText('تغطية الطلبات المتاحة (YER)', { exact: true }).waitFor();
  await page.getByRole('button', { name: 'تحديث العهدة', exact: true }).click();
  await page.getByText('النقد يحتفظ به الكابتن', { exact: true }).waitFor();
  console.log('PASS Captain cash retention, coverage and refresh');
 } finally {
  try { await coverage.finishAll(); } finally { await browser.close(); }
 }
})().catch(error => { console.error(error.message); process.exitCode = 1; });

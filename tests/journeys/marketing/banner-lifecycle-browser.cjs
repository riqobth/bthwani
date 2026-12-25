const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');

let stage = 'home';
async function foreground(page) {
  await page.evaluate(() => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, value: 'hidden' });
    document.dispatchEvent(new Event('visibilitychange'));
    Object.defineProperty(document, 'visibilityState', { configurable: true, value: 'visible' });
    document.dispatchEvent(new Event('visibilitychange'));
    delete document.visibilityState;
  });
}
function deferred() {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
}
async function frame(page) {
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
}

(async () => {
  const [origin, bannerId, campaignId] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
  const title = page.getByText('Lifecycle banner', { exact: true });
  const home = url => url.pathname === '/content/banners';
  const listing = url => url.pathname === '/content/banners/page';
  const button = name => page.getByRole('button', { name, exact: true });
  const releases = [];
  try {
    await serveFixtureRole(page, origin, 'customer');
    await page.goto(origin);
    await title.waitFor();

    stage = 'home expiry and failure';
    const expiredRefresh = deferred(), allowFailure = deferred();
    releases.push(allowFailure);
    let reads = 0;
    await page.route(home, async route => {
      if (reads++ > 0) {
        expiredRefresh.resolve();
        await allowFailure.promise;
        await route.fulfill({ status: 503 });
        return;
      }
      const response = await route.fetch(), rows = await response.json();
      await route.fulfill({ response, json: rows.map(row => row.id === bannerId
        ? { ...row, endsAt: new Date(Date.now() + 2500).toISOString() } : row) });
    });
    await foreground(page);
    await title.waitFor();
    await expiredRefresh.promise;
    await title.waitFor({ state: 'detached', timeout: 8000 });
    allowFailure.resolve();
    await frame(page);
    assert.equal(await title.count(), 0, 'expired banner stays hidden during failure');
    await page.unroute(home);

    stage = 'home stale response';
    const oldStarted = deferred(), oldFinished = deferred(), allowOld = deferred();
    releases.push(allowOld);
    reads = 0;
    await page.route(home, async route => {
      if (reads++ > 0) { await route.fulfill({ status: 503 }); return; }
      const response = await route.fetch();
      oldStarted.resolve();
      await allowOld.promise;
      await route.fulfill({ response });
      oldFinished.resolve();
    });
    await foreground(page);
    await oldStarted.promise;
    await foreground(page);
    await title.waitFor({ state: 'detached' });
    allowOld.resolve();
    await oldFinished.promise;
    await frame(page);
    assert.equal(await title.count(), 0, 'late response cannot restore withdrawn content');
    await page.unroute(home);
    await foreground(page);
    await title.waitFor();

    stage = 'illustrated page expiry and recovery';
    const pageRefresh = deferred(), allowPageFailure = deferred();
    releases.push(allowPageFailure);
    reads = 0;
    await page.route(listing, async route => {
      if (reads++ > 0) {
        pageRefresh.resolve();
        await allowPageFailure.promise;
        await route.fulfill({ status: 503 });
        return;
      }
      const response = await route.fetch(), result = await response.json();
      await route.fulfill({ response, json: { ...result, items: result.items.map(row => row.id === bannerId
        ? { ...row, endsAt: new Date(Date.now() + 2500).toISOString() } : row) } });
    });
    await button('جميع اللافتات المصوّرة').click();
    await title.waitFor();
    await button('اللافتات التالية').waitFor();
    await pageRefresh.promise;
    await title.waitFor({ state: 'detached', timeout: 8000 });
    assert.equal(await button('اللافتات التالية').count(), 1, 'cursor survives local expiry');
    allowPageFailure.resolve();
    await page.getByText('تعذّر تحديث اللافتات.', { exact: true }).waitFor();
    assert.equal(await title.count(), 0);
    await page.unroute(listing);
    await button('إعادة المحاولة').click();
    await title.waitFor();
    const continuation = page.waitForResponse(r => listing(new URL(r.url())) && new URL(r.url()).searchParams.has('before'));
    await button('اللافتات التالية').click();
    assert.equal((await continuation).status(), 200);
    await page.getByText('Other banner 1', { exact: true }).waitFor();
    assert.equal(await title.count(), 0, 'next page excludes the first-page banner');
    await button('العودة إلى أول اللافتات').click();
    await title.waitFor();

    stage = 'campaign page expiry and recovery';
    await button('العودة إلى السوق').click();
    const campaign = page.getByTestId('marketing-campaign-' + campaignId);
    await campaign.waitFor();
    const campaignPage = url => url.pathname === '/public/marketing/campaigns/page';
    let campaignReads = 0;
    await page.route(campaignPage, async route => {
      if (campaignReads++ > 0) { await route.fulfill({ status: 503 }); return; }
      const response = await route.fetch(), result = await response.json();
      await route.fulfill({ response, json: { ...result, items: result.items.map(row => ({ ...row,
        endsAt: new Date(Date.now() + 2500).toISOString() })) } });
    });
    await button('جميع العروض المروّجة').click();
    await campaign.waitFor();
    await page.getByText('تعذّر تحديث العروض.', { exact: true }).waitFor({ timeout: 8000 });
    assert.equal(await campaign.count(), 0);
    await page.unroute(campaignPage);
    await button('إعادة المحاولة').click();
    await campaign.waitFor();
    console.log('PASS home expiry, stale response, banner and campaign page expiry, failure, retry and cursor navigation');
  } finally {
    for (const release of releases) release.resolve();
    await browser.close();
  }
})().catch(error => { console.error(stage, error.message); process.exitCode = 1; });

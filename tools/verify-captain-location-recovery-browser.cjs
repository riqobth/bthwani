// Verify explicit, foreground-only recovery with the local synthetic Captain.
const assert = require("node:assert/strict");
const { chromium, login, audit } = require("./browser-synthetic-session.cjs");

(async () => {
  const browser = await chromium.launch({ channel: "chrome", args: ["--no-sandbox", "--no-proxy-server", "--mute-audio"] });
  try {
    const { page, origin, context } = await login(browser, "captain");
    await context.grantPermissions(["geolocation"], { origin });
    await context.setGeolocation({ latitude: 15.3694, longitude: 44.191 });
    const renderWarnings = [];
    page.on("console", event => {
      if (event.type() === "error" && event.text().includes("Unexpected text node")) renderWarnings.push(event.text());
    });
    let reads = 0, writes = 0;
    await context.route("**/captain/location-freshness?*", async route => {
      reads++;
      if (reads === 1) return route.fulfill({ status: 503, json: {} });
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      if (reads <= 3) {
        const body = await response.json();
        return route.fulfill({ response, json: { ...body, available: true, isStale: true, staleLocationExcluded: true } });
      }
      return route.fulfill({ response });
    });
    await context.route("**/captain/location-heartbeat", async route => {
      writes++;
      if (writes === 1) return route.fulfill({ status: 503, json: {} });
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      return route.abort("failed");
    });
    await page.goto(origin);
    await page.getByText("تعذّر التحقق من حداثة موقعك.", { exact: true }).waitFor({ timeout: 60000 });
    await page.getByRole("button", { name: "إعادة التحقق" }).click();
    const update = page.getByRole("button", { name: "تحديث موقعي", exact: true });
    await update.waitFor({ timeout: 60000 });
    assert.equal(writes, 0);
    await audit(page, update.locator("../.."));
    await update.click();
    await page.getByText("تعذّر تأكيد تحديث الموقع. أعد المحاولة.", { exact: true }).waitFor();
    await update.click();
    await page.getByText("تم تأكيد تحديث موقعك.", { exact: true }).waitFor();
    assert.equal(writes, 2);
    assert.equal(await update.count(), 0);
    assert.deepEqual(renderWarnings, []);
    await context.close();
    console.log("PASS Captain location recovery, explicit action, failure, lost response readback and RTL/axe");
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });

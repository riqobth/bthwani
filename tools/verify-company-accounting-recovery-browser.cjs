// Verify lost-response recovery without posting financial data to the server.
const assert = require("node:assert/strict");
const { chromium, login } = require("./browser-synthetic-session.cjs");

(async () => {
  const browser = await chromium.launch({ channel: "chrome", args: ["--no-sandbox", "--no-proxy-server"] });
  try {
    const { origin, page } = await login(browser, "operator");
    const ids = [];
    await page.route("**/*", async route => {
      if (route.request().method() !== "POST") return route.continue();
      if (!new URL(route.request().url()).pathname.endsWith("/operator/company/accounting/entries")) return route.abort();
      ids.push(route.request().postDataJSON().commandId);
      if (ids.length === 1) return route.fulfill({ status: 503, json: {} });
      return route.fulfill({ status: 200, json: { id: 1 } });
    });
    await page.goto(origin + "/#/company-accounting", { waitUntil: "domcontentloaded" });
    const open = page.getByRole("button", { name: "تسجيل قيد", exact: true });
    await open.waitFor({ timeout: 60000 });
    const fill = async () => {
      await open.click();
      const modal = page.locator(".ant-modal:visible").filter({ hasText: "تسجيل قيد جديد" });
      await modal.getByLabel(/المبلغ بالوحدة الصغرى/).fill("100");
      const response = page.waitForResponse(r => r.request().method() === "POST" &&
        new URL(r.url()).pathname.endsWith("/operator/company/accounting/entries"));
      await modal.getByRole("button", { name: "ترحيل", exact: true }).click();
      await response;
    };
    await fill();
    assert.equal(ids.length, 1);
    await page.reload();
    await page.getByText(/محاولة مالية غير مؤكدة/).waitFor({ timeout: 60000 });
    await fill();
    await page.getByText(/محاولة مالية غير مؤكدة/).waitFor({ state: "hidden" });
    assert.equal(ids.length, 2);
    assert.equal(ids[0], ids[1]);
    console.log("PASS company accounting retries the same command after reload");
  } finally { await browser.close(); }
})().catch(error => { console.error(error.stack); process.exitCode = 1; });

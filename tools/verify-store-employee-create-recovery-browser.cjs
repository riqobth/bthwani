// Run against a local synthetic merchant owner workspace.
const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const { chromium, login } = require("./browser-synthetic-session.cjs");

(async () => {
  const browser = await chromium.launch({ channel: "chrome", args: ["--no-sandbox", "--no-proxy-server"] });
  try {
    const { context, origin, page } = await login(browser, "merchant");
    const me = await context.request.get(origin + "/me");
    const scope = me.headers()["x-merchant-context"];
    assert.match(scope || "", /^[a-f0-9]{64}$/);
    const headers = { Origin: origin, Referer: origin + "/", "X-Merchant-Context": scope };
    const stores = await (await context.request.get(origin + "/me/store-workspaces", { headers })).json();
    const store = stores.find(item => item.access === "owner");
    assert.ok(store);
    const url = origin + "/merchant/stores/" + store.storeId + "/employees";
    const name = "موظف استعادة " + randomUUID().slice(0, 8);
    const openPanel = async () => {
      await page.goto(origin);
      await page.getByRole("button", { name: "تغيير المتجر" }).click({ timeout: 60000 });
      await page.getByRole("button", { name: store.name, exact: true }).click();
      await page.getByRole("button", { name: "الموظفون", exact: true }).click();
      return page.getByTestId("store-employees-panel");
    };
    const ids = [];
    await page.route("**/merchant/stores/" + store.storeId + "/employees", async route => {
      if (route.request().method() !== "POST") return route.continue();
      ids.push(route.request().postDataJSON().commandId);
      if (ids.length === 1) {
        const response = await route.fetch();
        assert.ok(response.ok(), "Initial synthetic creation must commit");
        return route.abort();
      }
      return route.continue();
    });
    let panel = await openPanel();
    await panel.getByLabel("الاسم الكامل").fill(name);
    await panel.getByLabel("المسمى الوظيفي").fill("محاسب");
    await panel.getByRole("button", { name: "حفظ سجل الموظف" }).click();
    await panel.getByText(/تعذر تأكيد الإضافة/).waitFor({ timeout: 30000 });
    panel = await openPanel();
    await panel.getByRole("button", { name: "إعادة المحاولة" }).click();
    await panel.getByText("تم حفظ سجل الموظف دون إنشاء حساب دخول أو منح صلاحيات.").waitFor({ timeout: 30000 });
    assert.equal(ids.length, 2);
    assert.equal(ids[0], ids[1]);
    const rows = await (await context.request.get(url, { headers })).json();
    assert.equal(rows.items.filter(item => item.fullName === name).length, 1);
    console.log("PASS store employee creation survives lost response and reload without duplication");
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error.stack); process.exitCode = 1; });

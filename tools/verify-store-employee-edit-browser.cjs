// Run against the local synthetic profile with a merchant owner account.
const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const { chromium, login, audit } = require("./browser-synthetic-session.cjs");

(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
  try {
    const { context, origin, page } = await login(browser, "merchant");
    const me = await context.request.get(`${origin}/me`);
    const scope = me.headers()["x-merchant-context"];
    assert.match(scope || "", /^[a-f0-9]{64}$/);
    const headers = {
      Origin: origin,
      Referer: `${origin}/`,
      "X-Merchant-Context": scope,
    };
    const workspaces = await (
      await context.request.get(`${origin}/me/store-workspaces`, { headers })
    ).json();
    const store = workspaces.find((item) => item.access === "owner");
    assert.ok(store, "Synthetic owner workspace required");
    const url = `${origin}/merchant/stores/${store.storeId}/employees`;
    const name = `موظف اختبار ${randomUUID().slice(0, 8)}`;
    const created = await context.request.post(url, {
      headers,
      data: {
        commandId: randomUUID(),
        fullName: name,
        jobTitle: "محاسب",
        department: "المالية",
        phone: "",
        employmentStatus: "active",
        startDate: "2026-01-01",
        notes: "ملاحظة محفوظة",
        documents: [{ title: "عقد", kind: "contract", refCode: "TEST" }],
      },
    });
    assert.ok(
      created.ok(),
      `Synthetic employee creation failed: ${created.status()}`,
    );
    const employee = await created.json();
    await page.goto(origin);
    await page
      .getByRole("button", { name: "تغيير المتجر" })
      .click({ timeout: 60000 });
    await page.getByRole("button", { name: store.name, exact: true }).click();
    await page.getByRole("button", { name: "الموظفون", exact: true }).click();
    const panel = page.getByTestId("store-employees-panel");
    const card = panel.getByText(name, { exact: true }).locator("../..");
    await card.getByRole("button", { name: "التفاصيل" }).click();
    await panel.getByRole("button", { name: "تعديل السجل" }).click();
    const editor = page.getByTestId("store-employee-editor");
    await audit(page, editor);
    await editor.getByLabel("المسمى الوظيفي").fill("محاسب أول");
    await editor.getByRole("button", { name: "في إجازة" }).click();
    await editor.getByRole("button", { name: "حفظ التعديل" }).click();
    await panel.getByText("تم تحديث سجل الموظف.").waitFor();
    const detail = await (
      await context.request.get(`${url}/${employee.id}`, { headers })
    ).json();
    assert.equal(detail.jobTitle, "محاسب أول");
    assert.equal(detail.employmentStatus, "on_leave");
    assert.deepEqual(detail.documents, employee.documents);
    assert.equal(detail.notes, employee.notes);
    await panel.getByRole("button", { name: "تعديل السجل" }).click();
    const external = await context.request.put(`${url}/${employee.id}`, {
      headers,
      data: {
        commandId: randomUUID(),
        expectedRevision: detail.revision,
        fullName: detail.fullName,
        jobTitle: "محاسب محدث",
        department: detail.department,
        phone: detail.phone,
        startDate: detail.startDate,
        employmentStatus: detail.employmentStatus,
        notes: detail.notes,
        documents: detail.documents,
      },
    });
    assert.ok(external.ok());
    await editor.getByLabel("القسم").fill("الإدارة");
    await editor.getByRole("button", { name: "حفظ التعديل" }).click();
    await editor
      .getByRole("button", { name: "تحميل النسخة الحديثة وترك التعديل" })
      .click();
    await panel
      .getByText(/محاسب محدث/)
      .first()
      .waitFor();
    assert.equal(await editor.count(), 0);
    await panel.getByRole("button", { name: "تعديل السجل" }).click();
    await editor.getByLabel("القسم").fill("الإدارة");
    const commandIds = [];
    await page.route(
      `**/merchant/stores/${store.storeId}/employees/${employee.id}`,
      async (route) => {
        if (route.request().method() !== "PUT") return route.continue();
        commandIds.push(route.request().postDataJSON().commandId);
        if (commandIds.length === 1) {
          const response = await route.fetch();
          assert.ok(response.ok());
          return route.abort();
        }
        return route.continue();
      },
    );
    await editor.getByRole("button", { name: "حفظ التعديل" }).click();
    await panel.getByText(/تعذر تأكيد الحفظ/).waitFor();
    await editor.getByRole("button", { name: "حفظ التعديل" }).click();
    await panel.getByText("تم تحديث سجل الموظف.").waitFor();
    assert.equal(commandIds.length, 2);
    assert.equal(commandIds[0], commandIds[1]);
    const recovered = await (
      await context.request.get(`${url}/${employee.id}`, { headers })
    ).json();
    assert.equal(recovered.department, "الإدارة");
    console.log(
      "PASS store employee edit, document preservation, conflict and lost-response recovery, Arabic RTL and axe",
    );
  } finally {
    await browser.close();
  }
})().catch((error) => {
  console.error(error.stack);
  process.exitCode = 1;
});

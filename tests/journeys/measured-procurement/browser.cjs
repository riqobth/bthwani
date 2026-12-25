const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { BrowserCoverage } = require("../_shared/browser-coverage.cjs");
const { launchBrowser } = require("../_shared/browser-launch.cjs");
const { serveFixtureRole } = require("../_shared/fixture-role-bundle.cjs");
const { openMerchantSection } = require("../_shared/merchant-navigation.cjs");

async function verify() {
  const [origin, credentials, store, item, storeName, branchName] = JSON.parse(
    readFileSync(0, "utf8"),
  );
  const browser = await launchBrowser(),
    coverage = new BrowserCoverage();
  const page = await browser.newPage({
    viewport: { width: 1200, height: 850 },
  });
  const button = (name) => page.getByRole("button", { name, exact: true });
  let stage = "merchant login";
  page.setDefaultTimeout(15000);
  try {
    await serveFixtureRole(page, origin, "merchant");
    await coverage.start(page, "merchant", origin);
    await page.goto(`${origin}/`);
    await page
      .getByLabel("البريد الإلكتروني", { exact: true })
      .fill(credentials[0]);
    await page.getByLabel("كلمة المرور", { exact: true }).fill(credentials[1]);
    await button("دخول").click();
    await button("نظرة عامة").waitFor();
    const open = async () => {
      await openMerchantSection(page, "المنتجات والمخزون", storeName);
      await button("عروض القياس المتغير").click();
      await page
        .getByRole("button", { name: /مخزون القياس — أرز واجهة المشتريات/ })
        .click();
      await button("إدارة مخزون القياس").click();
      await button("أوامر شراء الموردين").click();
    };
    stage = "review measured purchase";
    await open();
    await page
      .getByText("المورد المختار · مورد المشتريات", { exact: true })
      .waitFor();
    await page.getByLabel("الكمية غ", { exact: true }).fill("1000");
    await button("مراجعة العملية").click();
    if (process.env.BTHWANI_PROCUREMENT_SCREENSHOT) {
      await button("تأكيد العملية").scrollIntoViewIfNeeded();
      await page.screenshot({ path: process.env.BTHWANI_PROCUREMENT_SCREENSHOT });
    }
    const path =
      origin +
      "/stores/" +
      store +
      "/variable-offers/" +
      item +
      "/purchase-commands";
    let first, replay, created;
    await page.route(path, async (route) => {
      first = route.request().postDataJSON();
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      created = await response.json();
      await route.abort("failed");
    });
    stage = "recover original purchase after lost reply";
    await button("تأكيد العملية").click();
    await page
      .getByText("لم تتأكد النتيجة. أعد تأكيد الحركة نفسها بعد استعادة الوصول.")
      .waitFor();
    assert.ok(created);
    await page.unroute(path);
    await coverage.checkpoint(page);
    await page.reload();
    await openMerchantSection(page, "المنتجات والمخزون", storeName);
    await page.getByText("المورد · مورد المشتريات", { exact: true }).waitFor();
    await page.route(path, async (route) => {
      replay = route.request().postDataJSON();
      await route.continue();
    });
    const response = page.waitForResponse(
      (r) => r.url() === path && r.request().method() === "POST",
    );
    await button("إعادة تأكيد حركة المخزون نفسها").click();
    assert.equal((await response).status(), 200);
    assert.deepEqual(replay, first);
    await page.unroute(path);
    await page.getByText("تم تسجيل عملية الشراء.").waitFor();
    await button("أوامر شراء الموردين").click();
    stage = "receive a partial lot at the selected branch";
    await button("استلام من هذا الأمر").click();
    await page.getByLabel("الكمية غ", { exact: true }).fill("300");
    await page
      .getByLabel("مرجع التسليم", { exact: true })
      .fill("browser-delivery");
    await button(branchName).click();
    await button("تتبع دفعة").click();
    await page.getByLabel("رمز الدفعة", { exact: true }).fill("BROWSER-LOT");
    await button("مراجعة العملية").click();
    await button("تأكيد العملية").click();
    await page.getByText("تم تسجيل عملية الشراء.").waitFor();
    await page.getByText(/استُلم 300 من 1000 غ/).waitFor();
    stage = "record a rejected delivery and cancel the remainder";
    await button("تسجيل رفض تسليم").click();
    await page.getByLabel("الكمية غ", { exact: true }).fill("100");
    await page
      .getByLabel("مرجع التسليم", { exact: true })
      .fill("browser-rejected");
    await page.getByLabel("سبب الرفض", { exact: true }).fill("تالف");
    await button("مراجعة العملية").click();
    await button("تأكيد العملية").click();
    await page.getByText("تم تسجيل عملية الشراء.").waitFor();
    await button("إلغاء المتبقي").click();
    await button("مراجعة العملية").click();
    await button("تأكيد العملية").click();
    await page.getByText(/المتبقي 0 غ · الملغى 700 غ/).waitFor();
    await button("سجل الرفض").click();
    await page.getByText(/browser-rejected.*تالف/).waitFor();
    await button("سجل الاستلامات").click();
    await page.getByText(/browser-delivery/).waitFor();
    stage = "manage supplier admission";
    await button("اختيار وإدارة الموردين").click();
    await button("إضافة مورد").click();
    await page.getByLabel("اسم المورد", { exact: true }).fill("مورد إضافي");
    await button("مراجعة العملية").click();
    await button("تأكيد العملية").click();
    await page.getByText("تم تسجيل المورد.").waitFor();
    await button("اختيار وإدارة الموردين").click();
    await button("تعطيل المورد · مورد إضافي").click();
    await button("مراجعة العملية").click();
    await button("تأكيد العملية").click();
    await page.getByText("تم تسجيل المورد.").waitFor();
    await button("اختيار وإدارة الموردين").click();
    await button("تفعيل المورد · مورد إضافي").click();
    await button("مراجعة العملية").click();
    await button("تأكيد العملية").click();
    await page.getByText("تم تسجيل المورد.").waitFor();
    await coverage.checkpoint(page);
    console.log(
      JSON.stringify({
        requestId: first.requestId,
        orderId: created.receipt.id,
      }),
    );
  } catch (error) {
    throw new Error(
      stage +
        ": " +
        error.message +
        "\n" +
        (
          await page
            .locator("body")
            .innerText()
            .catch(() => "")
        ).slice(-5000),
    );
  } finally {
    try {
      await coverage.finishAll();
    } finally {
      await browser.close();
    }
  }
}
verify().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});

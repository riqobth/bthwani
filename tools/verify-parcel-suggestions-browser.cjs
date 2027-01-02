const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    require("node:path").join(
      process.cwd(),
      ".git/bthwani-browser-tools/node_modules/playwright-core",
    ),
);
const fs = require("node:fs");
const assert = require("node:assert/strict");
const { screenshotPath } = require("./browser-artifacts.cjs");
(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
  try {
    const context = await browser.newContext({
      locale: "ar",
      viewport: { width: 390, height: 844 },
    });
    const origin = `http://customer.localhost:${process.env.BTHWANI_PORT || "60279"}`;
    if (!process.env.BTHWANI_SYNTHETIC_STATE || !process.env.BTHWANI_AXE_PATH)
      throw Error("Provide local synthetic state and axe path");
    const [identifier, password] = fs
      .readFileSync(
        require("node:path").join(
          process.env.BTHWANI_SYNTHETIC_STATE,
          "customer.txt",
        ),
        "utf8",
      )
      .trim()
      .split("\n");
    const flow = await (
      await context.request.get(`${origin}/self-service/login/browser`, {
        headers: { Accept: "application/json" },
      })
    ).json();
    const csrf_token = flow.ui.nodes.find(
      (n) => n.attributes.name === "csrf_token",
    ).attributes.value;
    const login = await context.request.post(
      `${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,
      {
        headers: {
          Accept: "application/json",
          Origin: origin,
          Referer: `${origin}/`,
        },
        data: { method: "password", identifier, password, csrf_token },
        maxRedirects: 0,
      },
    );
    assert.ok(login.ok() || login.status() === 303);
    const page = await context.newPage();
    await page.goto(`${origin}/?account=1`, { waitUntil: "domcontentloaded" });
    await page
      .getByRole("button", { name: "وصل لي", exact: true })
      .click({ timeout: 60000 });
    const group = page.getByTestId("parcel-item-suggestions");
    await group.waitFor({ timeout: 60000 });
    const assertFits = async () => {
      const viewport = page.viewportSize();
      assert.ok(viewport);
      const bounds = await page.getByTestId("customer-parcel-request-form")
        .locator('[role="button"], input, textarea').evaluateAll(elements =>
          elements.map(element => {
            const rect = element.getBoundingClientRect();
            return { top: rect.top, bottom: rect.bottom, left: rect.left, right: rect.right };
          }));
      assert.ok(bounds.every(rect => rect.top >= 0 && rect.bottom <= viewport.height &&
        rect.left >= 0 && rect.right <= viewport.width), "Form controls must fit without scrolling");
    };
    await assertFits();
    await page.screenshot({ path: screenshotPath("bthwani-parcel-compact-main.png") });
    for (const name of ["مستندات", "أطعمة", "إلكترونيات", "ملابس", "أخرى"])
      assert.equal(
        await group.getByRole("button", { name, exact: true }).count(),
        1,
      );
    await group.getByRole("button", { name: "مستندات", exact: true }).click();
    assert.equal(
      await group
        .getByRole("button", { name: "مستندات", exact: true })
        .getAttribute("aria-pressed"),
      "true",
    );
    const description = page.getByRole("textbox", {
      name: "وصف الغرض",
    });
    assert.equal(await description.inputValue(), "مستندات");
    await description.fill("مستندات — ملفات الجامعة");
    await page.getByRole("button", { name: "طلباتي السابقة" }).click();
    await page.getByRole("button", { name: "طلب جديد" }).click();
    await group.waitFor();
    assert.equal(await description.inputValue(), "مستندات — ملفات الجامعة");
    const clothing = group.getByRole("button", { name: "ملابس", exact: true });
    await clothing.focus();
    await clothing.press("Space");
    await page.waitForFunction(() => Array.from(document.querySelectorAll('input,textarea'))
      .some(element => element.value === "ملابس — ملفات الجامعة"));
    assert.equal(await description.inputValue(), "ملابس — ملفات الجامعة");
    await group.getByRole("button", { name: "أخرى", exact: true }).click();
    assert.equal(await description.inputValue(), "ملفات الجامعة");
    assert.equal(
      await group
        .getByRole("button", { name: "أخرى", exact: true })
        .getAttribute("aria-pressed"),
      "true",
    );
    await group.getByRole("button", { name: "مستندات", exact: true }).click();
    const form = page.getByTestId("customer-parcel-request-form");
    await form.getByRole("textbox", { name: "عنوان الاستلام" }).fill("المنزل التجريبي");
    await form.getByRole("button", { name: "تحديد موقع الاستلام" }).click();
    await assertFits();
    await page.screenshot({ path: screenshotPath("bthwani-parcel-inline-pin.png") });
    await form.getByRole("textbox", { name: "عنوان التسليم" }).waitFor();
    await form.getByRole("button", { name: "استخدام موقع تجريبي" }).click();
    await form.getByRole("button", { name: "تحديد موقع الاستلام" }).click();
    await form.getByRole("button", { name: "تعديل موقع الاستلام يدويًا" }).click();
    await form.getByRole("textbox", { name: "خط العرض" }).fill("15.4");
    await form.getByRole("textbox", { name: "خط الطول" }).fill("44.2");
    await form.getByRole("button", { name: "تم تحديد النقطة" }).click();
    await form.getByRole("textbox", { name: "عنوان الاستلام" }).fill("المنزل التجريبي المعدل");
    await form.getByRole("button", { name: "تحديد موقع الاستلام" }).click();
    await form.getByRole("button", { name: "تم تحديد النقطة" }).click();
    await form.getByRole("textbox", { name: "عنوان التسليم" }).fill("المكتب التجريبي");
    await form.getByRole("button", { name: "تحديد موقع التسليم" }).click();
    await form.getByRole("button", { name: "استخدام موقع تجريبي" }).click();
    await page.getByRole("textbox", { name: "اسم المستلم" }).fill("مستلم تجريبي");
    await page.getByRole("button", { name: "تبديل المكانين" }).click();
    assert.equal(await page.getByRole("textbox", { name: "اسم المستلم" }).inputValue(), "");
    assert.equal(await form.getByRole("textbox", { name: "عنوان الاستلام" }).inputValue(), "المكتب التجريبي");
    await page.getByRole("button", { name: "إضافة تفاصيل وصول اختيارية" }).click();
    await page.getByRole("textbox", { name: "تفاصيل وصول الاستلام (اختياري)" }).fill("المدخل الشرقي");
    await form.getByRole("button", { name: "تم", exact: true }).click();
    await page.getByText("تفاصيل الوصول مضافة").waitFor();
    const viewport = page.viewportSize();
    const submit = await form.getByRole("button", { name: "إرسال طلب التوصيل" }).boundingBox();
    assert.ok(viewport && submit && submit.y + submit.height <= viewport.height, "Submit must fit in the viewport");
    await page.setViewportSize({ width: 320, height: 568 });
    await form.getByRole("button", { name: "تحديد موقع الاستلام" }).click();
    await form.getByRole("textbox", { name: "عنوان التسليم" }).waitFor();
    await assertFits();
    await form.getByRole("button", { name: "إغلاق تحديد الموقع" }).click();
    await form.getByRole("button", { name: "نوع الغرض" }).waitFor();
    await assertFits();
    await form.getByRole("button", { name: "نوع الغرض" }).click();
    await assertFits();
    await form.getByRole("button", { name: "مستندات", exact: true }).click();
    await form.getByRole("button", { name: "متابعة" }).click();
    await assertFits();
    await form.getByRole("textbox", { name: "اسم المستلم" }).fill("مستلم");
    await form.getByRole("button", { name: "رجوع" }).click();
    await page.setViewportSize({ width: 390, height: 844 });
    assert.equal(await page.locator("html").getAttribute("dir"), "rtl");
    await page.addScriptTag({ path: process.env.BTHWANI_AXE_PATH });
    const violations = await page.evaluate(async () =>
      (
        await window.axe.run(document, {
          runOnly: {
            type: "tag",
            values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"],
          },
        })
      ).violations.map((v) => v.id),
    );
    assert.deepEqual(violations, []);
    console.log(
      "PASS local Arabic suggestions, selection, editable description, switching and other",
    );
  } finally {
    await browser.close();
  }
})().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});

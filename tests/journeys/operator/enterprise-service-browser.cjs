const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { randomBytes } = require("node:crypto");
const { BrowserCoverage } = require("../_shared/browser-coverage.cjs");
const { launchBrowser } = require("../_shared/browser-launch.cjs");
const { serveFixtureRole } = require("../_shared/fixture-role-bundle.cjs");
const { openOperatorSection } = require("../_shared/operator-navigation.cjs");

// The harness supplies an isolated, newly requested service with a required PDF.
async function verify() {
  const [origin, [email, password], requestId] = JSON.parse(
    readFileSync(0, "utf8"),
  );
  assert.ok(Number.isSafeInteger(requestId) && requestId > 0);
  const browser = await launchBrowser();
  const coverage = new BrowserCoverage();
  try {
    const page = await browser.newPage({
      viewport: { width: 1280, height: 800 },
    });
    await serveFixtureRole(page, origin, "operator");
    await coverage.start(page, "operator", origin);
    await page.goto(origin);
    await page.getByLabel("البريد الإلكتروني").fill(email);
    await page.getByLabel("كلمة المرور").fill(password);
    await page.getByRole("button", { name: "دخول", exact: true }).click();

    await openOperatorSection(page, "السياسات");
    await page
      .getByRole("button", { name: "إنشاء سياسة خدمة", exact: true })
      .click();
    const code = `ui_${randomBytes(6).toString("hex")}`;
    const name = `سياسة اختبار ${code}`;
    const draft = page.getByRole("dialog");
    assert.equal(
      await draft
        .getByRole("switch", { name: "تفعيل الخدمة" })
        .getAttribute("aria-checked"),
      "false",
    );
    await draft.getByLabel("رمز الخدمة", { exact: true }).fill(code);
    await draft.getByLabel("اسم الخدمة", { exact: true }).fill(name);
    await draft
      .getByLabel("رموز الوثائق المطلوبة، مفصولة بفاصلة", { exact: true })
      .fill("permit");
    await draft
      .getByLabel("شروط العرض", { exact: true })
      .fill("شروط عرض اختبار");
    await draft
      .getByLabel("شروط الإلغاء", { exact: true })
      .fill("شروط إلغاء اختبار");
    await draft
      .getByRole("button", { name: "مراجعة السياسة", exact: true })
      .click();
    const policyPath = (url) =>
      url.pathname === "/operator/logistics/service-policies";
    const policyAttempts = [];
    let blockPolicyReads = false;
    await page.route(policyPath, async (route) => {
      if (route.request().method() === "GET" && blockPolicyReads) return route.abort();
      if (route.request().method() !== "PUT") return route.continue();
      policyAttempts.push(route.request().postDataJSON());
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      assert.equal((await response.json()).active, false);
      blockPolicyReads = true;
      await route.abort();
    });
    await page
      .getByRole("button", { name: "تأكيد حفظ السياسة", exact: true })
      .click();
    await page.getByText(/تعذّر التحقق من الطلبات المحفوظة/).waitFor();
    const checkpoints = () => page.evaluate(() => Object.keys(localStorage)
      .filter(k => k.startsWith("bthwani.service-write.v1."))
      .map(k => JSON.parse(localStorage.getItem(k))));
    const savedPolicy = await checkpoints();
    assert.equal(savedPolicy.length, 1);
    assert.deepEqual(Object.keys(savedPolicy[0]).sort(), ["code", "digest", "kind", "revision"]);
    assert.equal(JSON.stringify(savedPolicy).includes("شروط عرض اختبار"), false);
    blockPolicyReads = false;
    await page.reload();
    await openOperatorSection(page, "السياسات");
    await page.getByText(/تم التحقق من نتيجة الحفظ من السجل الحالي/).waitFor();
    assert.equal(policyAttempts.length, 1);
    assert.deepEqual(await checkpoints(), []);
    await page.unroute(policyPath);

    await openOperatorSection(page, "طلبات الخدمات");
    const row = page
      .getByRole("row")
      .filter({ has: page.getByText(`#${requestId}`, { exact: true }) });
    await row.getByRole("button", { name: "عرض الطلب", exact: true }).click();
    const detail = page
      .locator(".ant-card")
      .filter({
        has: page.getByText(`طلب الخدمة #${requestId}`, { exact: true }),
      })
      .last();
    await detail.getByText("manifest", { exact: true }).waitFor();
    const downloading = page.waitForEvent("download");
    await detail
      .getByRole("button", { name: "تنزيل PDF", exact: true })
      .click();
    const document = await downloading;
    assert.match(
      document.suggestedFilename(),
      /^service-document-[0-9]+\.pdf$/,
    );
    const file = await document.createReadStream();
    const chunks = [];
    for await (const chunk of file) chunks.push(chunk);
    assert.ok(
      Buffer.concat(chunks).subarray(0, 5).equals(Buffer.from("%PDF-")),
    );

    await detail
      .getByRole("button", { name: "إصدار عرض سعر", exact: true })
      .click();
    const quote = page.getByRole("dialog");
    await quote.getByLabel("العملة", { exact: true }).fill("YER");
    await quote.getByLabel("المبلغ", { exact: true }).fill("١٧٫٥٠");
    await quote
      .getByLabel("نطاق العرض", { exact: true })
      .fill("نطاق عرض اختبار");
    const yemenTomorrow = new Date(Date.now() + 27 * 3600000)
      .toISOString()
      .slice(0, 16);
    await quote
      .getByLabel("انتهاء العرض بتوقيت اليمن", { exact: true })
      .fill(yemenTomorrow);
    await quote
      .getByRole("button", { name: "مراجعة العرض", exact: true })
      .click();
    const quotePath = (url) =>
      url.pathname ===
      `/operator/logistics/service-requests/${requestId}/quote`;
    const quoteAttempts = [];
    let committed;
    await page.route(quotePath, async (route) => {
      if (route.request().method() !== "POST") return route.continue();
      quoteAttempts.push(route.request().postDataJSON());
      if (quoteAttempts.length === 1) return route.abort();
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      committed = await response.json();
      await route.abort();
    });
    await page
      .getByRole("button", { name: "تأكيد إصدار العرض", exact: true })
      .click();
    await page.getByText(/نتيجة عرض الطلب .* غير محسومة/).waitFor();
    assert.equal(quoteAttempts[0].amountMinor, 1750);
    const savedQuote = await checkpoints();
    assert.equal(savedQuote.length, 1);
    assert.deepEqual(Object.keys(savedQuote[0]).sort(), ["digest", "id", "kind", "requestId", "revision"]);
    assert.equal(JSON.stringify(savedQuote).includes("نطاق عرض اختبار"), false);
    await page.reload();
    await openOperatorSection(page, "طلبات الخدمات");
    await page.getByText(/نتيجة عرض الطلب .* غير محسومة/).waitFor();
    await page
      .getByRole("button", { name: "استعادة الطلب", exact: true })
      .click();
    const recovered = page.getByRole("dialog");
    await recovered.getByLabel("العملة", { exact: true }).fill("YER");
    await recovered.getByLabel("المبلغ", { exact: true }).fill("١٧٫٥٠");
    await recovered.getByLabel("نطاق العرض", { exact: true }).fill("نطاق مختلف");
    await recovered.getByLabel("انتهاء العرض بتوقيت اليمن", { exact: true }).fill(yemenTomorrow);
    await recovered.getByRole("button", { name: "مراجعة العرض", exact: true }).click();
    await recovered.getByText(/القيم لا تطابق العرض السابق/).waitFor();
    await recovered.getByLabel("نطاق العرض", { exact: true }).fill("نطاق عرض اختبار");
    await recovered.getByRole("button", { name: "مراجعة العرض", exact: true }).click();
    await page.getByRole("button", { name: "تأكيد إصدار العرض", exact: true }).click();
    await page.getByText(/يتطابق المحتوى الحالي مع الطلب المحفوظ/).waitFor();
    assert.deepEqual(quoteAttempts[0], quoteAttempts[1]);
    assert.equal(committed.quote.scope, "نطاق عرض اختبار");
    await page.reload();
    await openOperatorSection(page, "طلبات الخدمات");
    await page.getByText(/يتطابق المحتوى الحالي مع الطلب المحفوظ/).waitFor();
    await page.getByRole("button", { name: "تأكيد مراجعة الإصدار الحالي", exact: true }).click();
    await page.getByText(/تمت مراجعة الإصدار الحالي/).waitFor();
    assert.deepEqual(await checkpoints(), []);
    assert.equal(quoteAttempts.length, 2);
    await page.getByRole("row").filter({has: page.getByText(`#${requestId}`, {exact: true})})
      .getByRole("button", {name: "عرض الطلب", exact: true}).click();
    await page.getByText("نطاق عرض اختبار", {exact: false}).first().waitFor();
    console.log(
      "PASS Operator service policy, private document, quote and lost-response recovery",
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
  console.error("Enterprise service Operator browser:", error.message);
  process.exitCode = 1;
});

const assert = require("node:assert/strict");
const { readFileSync, mkdirSync } = require("node:fs");
const path = require("node:path");
const { randomBytes } = require("node:crypto");
const { BrowserCoverage } = require("../_shared/browser-coverage.cjs");
const { launchBrowser } = require("../_shared/browser-launch.cjs");
const { serveFixtureRole } = require("../_shared/fixture-role-bundle.cjs");
const { openOperatorSection } = require("../_shared/operator-navigation.cjs");
const { default: AxeBuilder } = require("@axe-core/playwright");

async function accessibility(page, region, state) {
  await region.waitFor({ state: "visible" });
  // Ant Design dialogs animate their opacity. Contrast must be checked after
  // the transition and fonts have settled.
  await page.evaluate(async () => {
    await document.fonts.ready;
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    const running = document.getAnimations().filter(animation =>
      animation.playState === "running" && Number.isFinite(animation.effect?.getComputedTiming().endTime));
    await Promise.allSettled(running.map(animation => animation.finished));
  });
  await region.evaluate(element => element.setAttribute("data-axe-enterprise", "active"));
  try {
    const result = await new AxeBuilder({ page }).include('[data-axe-enterprise="active"]')
      .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"]).analyze();
    const directory = process.env.BTHWANI_ENTERPRISE_OPERATOR_SCREENSHOT_DIR;
    if (directory) {
      mkdirSync(directory, { recursive: true });
      await page.screenshot({ path: path.join(directory, `${state}.png`) });
    }
    assert.deepEqual(result.violations.map(v => ({
      state, id: v.id, nodes: v.nodes.map(n => ({ target: n.target, html: n.html, summary: n.failureSummary })),
    })), []);
    console.log("PASS Operator enterprise WCAG 2.2 AA", state);
  } finally {
    await region.evaluate(element => element.removeAttribute("data-axe-enterprise"));
  }
}

// The harness supplies an isolated, newly requested service with a required PDF.
async function verify() {
  const [origin, [email, password], requestId, customerToken] = JSON.parse(
    readFileSync(0, "utf8"),
  );
  assert.ok(Number.isSafeInteger(requestId) && requestId > 0);
  assert.ok(typeof customerToken === "string" && customerToken.length > 0);
  const browser = await launchBrowser();
  const coverage = new BrowserCoverage();
  let page;
  try {
    const context = await browser.newContext({
      viewport: { width: 1280, height: 800 },
    });
    page = await context.newPage();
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
    await accessibility(page, draft.filter({ hasText: "إنشاء سياسة خدمة" }), "policy-form");
    await draft
      .getByRole("button", { name: "مراجعة السياسة", exact: true })
      .click();
    await accessibility(page, page.getByRole("dialog").filter({ hasText: "تأكيد إصدار سياسة الخدمة" }),
      "policy-confirmation");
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
    await accessibility(page, detail, "request-details");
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
    await accessibility(page, quote.filter({ hasText: "إعداد عرض الخدمة" }), "quote-form");
    await quote
      .getByRole("button", { name: "مراجعة العرض", exact: true })
      .click();
    await accessibility(page, page.getByRole("dialog").filter({ hasText: "تأكيد إصدار العرض" }),
      "quote-confirmation");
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

    // The Customer accepts the precise quote before the Operator can attest execution.
    const acceptedResponse = await fetch(`${origin}/logistics/service-requests/${requestId}/accept-quote`, {
      method: "POST",
      headers: {"Content-Type": "application/json", "X-Session-Token": customerToken,
        "X-BTHWANI-Service-Projection": "2"},
      body: JSON.stringify({revision: committed.revision}),
    });
    assert.equal(acceptedResponse.status, 200);
    const accepted = await acceptedResponse.json();
    await page.getByRole("button", {name: "تحديث الطلبات", exact: true}).click();
    await page.getByRole("button", {name: "تسجيل بدء التنفيذ", exact: true}).waitFor();
    const executionPath = url => url.pathname === `/operator/logistics/service-requests/${requestId}/execution`;
    const executionAttempts = [];
    let started;
    let signalReplay, releaseReplay;
    const replayArrived = new Promise(resolve => { signalReplay = resolve; });
    const replayGate = new Promise(resolve => { releaseReplay = resolve; });
    await page.route(executionPath, async route => {
      if (route.request().method() !== "POST") return route.continue();
      const command = route.request().postDataJSON();
      executionAttempts.push(command);
      if (executionAttempts.length === 1) {
        const response = await route.fetch();
        assert.equal(response.status(), 200);
        started = await response.json();
        return route.abort();
      }
      if (executionAttempts.length === 2) {
        signalReplay();
        await replayGate;
      }
      if (executionAttempts.length === 3) return route.abort();
      return route.continue();
    });
    await page.getByRole("button", {name: "تسجيل بدء التنفيذ", exact: true}).click();
    await accessibility(page, page.getByRole("dialog").filter({hasText: "تأكيد أمر تنفيذ الخدمة"}),
      "execution-start-confirmation");
    await page.getByRole("button", {name: "تأكيد أمر التنفيذ", exact: true}).click();
    await page.getByText(/لم تتأكد نتيجة التنفيذ/).waitFor();
    assert.equal(started.event.action, "start");
    assert.equal(started.event.acceptedQuoteRevision, accepted.acceptedQuoteRevision);
    const savedStart = await page.evaluate(() => Object.keys(localStorage)
      .filter(k => k.startsWith("bthwani.service-execution.v1.")).map(k => JSON.parse(localStorage.getItem(k))));
    assert.equal(savedStart.length, 1);
    assert.deepEqual(Object.keys(savedStart[0]).sort(), ["action", "commandId", "id", "revision"]);
    await page.reload();
    await openOperatorSection(page, "طلبات الخدمات");
    await page.getByText(`أمر تنفيذ غير محسوم للطلب #${requestId}`, {exact: true}).waitFor();
    const replayStart = page.waitForResponse(r => executionPath(new URL(r.url())) && r.request().method() === "POST");
    await page.getByRole("button", {name: "إعادة إرسال أمر التنفيذ نفسه", exact: true}).click();
    await replayArrived;
    try {
      const otherRow = page.getByRole("row")
        .filter({has: page.getByRole("button", {name: "عرض الطلب", exact: true})})
        .filter({hasNot: page.getByText(`#${requestId}`, {exact: true})}).first();
      const otherId = (await otherRow.getByRole("cell").first().textContent()).trim();
      await otherRow.getByRole("button", {name: "عرض الطلب", exact: true}).click();
      await page.getByText(`طلب الخدمة ${otherId}`, {exact: true}).waitFor();
      releaseReplay();
      const response = await replayStart;
      assert.equal(response.status(), 200);
      assert.deepEqual((await response.json()).event, started.event);
      await page.waitForFunction(() => !Object.keys(localStorage)
        .some(k => k.startsWith("bthwani.service-execution.v1.")));
      await page.getByText(`طلب الخدمة ${otherId}`, {exact: true}).waitFor();
      assert.equal(await page.getByText(`طلب الخدمة #${requestId}`, {exact: true}).count(), 0);
    } finally { releaseReplay(); }
    assert.deepEqual(executionAttempts[0], executionAttempts[1]);
    await row.getByRole("button", {name: "عرض الطلب", exact: true}).click();
    await page.getByRole("button", {name: "تسجيل اكتمال التنفيذ", exact: true}).waitFor();
    await page.getByRole("button", {name: "تسجيل اكتمال التنفيذ", exact: true}).click();
    await page.getByRole("button", {name: "تأكيد أمر التنفيذ", exact: true}).click();
    await page.getByText(/لم تتأكد نتيجة التنفيذ/).waitFor();
    await page.reload();
    await openOperatorSection(page, "طلبات الخدمات");
    await page.getByText(`أمر تنفيذ غير محسوم للطلب #${requestId}`, {exact: true}).waitFor();
    const replayComplete = page.waitForResponse(r => executionPath(new URL(r.url())) && r.request().method() === "POST");
    await page.getByRole("button", {name: "إعادة إرسال أمر التنفيذ نفسه", exact: true}).click();
    const completeResponse = await replayComplete;
    assert.equal(completeResponse.status(), 200);
    const completed = await completeResponse.json();
    assert.equal(completed.event.action, "complete");
    assert.equal(completed.request.status, "completed");
    assert.deepEqual(executionAttempts[2], executionAttempts[3]);
    assert.notEqual(executionAttempts[0].commandId, executionAttempts[2].commandId);
    await page.getByText(/سُجّل أمر تنفيذ الخدمة وتأكدت نتيجته/).waitFor();
    console.log(
      "PASS Operator service policy, private document, quote, execution and lost-response recovery",
    );
  } catch (error) {
    const directory = process.env.BTHWANI_ENTERPRISE_OPERATOR_SCREENSHOT_DIR;
    if (page && directory) {
      mkdirSync(directory, { recursive: true });
      await page.screenshot({ path: path.join(directory, "failure.png") });
    }
    throw error;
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

const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { randomUUID, randomBytes } = require("node:crypto");
const { default: AxeBuilder } = require("@axe-core/playwright");
const { launchBrowser } = require("../_shared/browser-launch.cjs");
const { serveFixtureRole } = require("../_shared/fixture-role-bundle.cjs");
const { openOperatorSection } = require("../_shared/operator-navigation.cjs");
const { BrowserCoverage } = require("../_shared/browser-coverage.cjs");

async function login(page, credentials) {
  await page
    .getByLabel("البريد الإلكتروني", { exact: true })
    .fill(credentials[0]);
  await page.getByLabel("كلمة المرور", { exact: true }).fill(credentials[1]);
  await page.getByRole("button", { name: "دخول", exact: true }).click();
}
async function customerLogin(page, credentials) {
  await login(page, credentials);
  await page
    .getByRole("button", { name: "تسجيل الخروج", exact: true })
    .waitFor();
  await page
    .getByRole("button", { name: "طلب خدمة جديدة", exact: true })
    .waitFor();
}
async function openCustomer(page, id) {
  await page.getByRole("button", { name: new RegExp(`#${id} ·`) }).click();
  await page.getByText(`طلب الخدمة #${id}`, { exact: true }).waitFor();
  await page.getByText("مراسلات طلب الخدمة", { exact: true }).waitFor();
}
async function openOperator(page, id) {
  await page
    .getByRole("row")
    .filter({ has: page.getByText(`#${id}`, { exact: true }) })
    .getByRole("button", { name: "عرض الطلب", exact: true })
    .click();
  await page.getByText(`طلب الخدمة #${id}`, { exact: true }).waitFor();
  await page.getByText("مراسلات طلب الخدمة", { exact: true }).waitFor();
}
async function axe(page, role) {
  let selector = '[data-testid="customer-enterprise"]';
  if (role === "operator") {
    selector = "[data-axe-correspondence]";
    await page
      .getByText("مراسلات طلب الخدمة", { exact: true })
      .evaluate((el) => {
        const region = el.closest(".ant-space");
        if (!region) throw new Error("Missing correspondence region");
        region.setAttribute("data-axe-correspondence", "");
      });
  }
  const result = await new AxeBuilder({ page })
    .include(selector)
    .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"])
    .analyze();
  assert.deepEqual(
    result.violations.map((v) => ({
      id: v.id,
      nodes: v.nodes.map((n) => n.target),
    })),
    [],
  );
  console.log("PASS correspondence WCAG 2.2 AA", role);
}
async function loseAndRetry(page, path, label, body) {
  const attempts = [];
  let committed;
  await page.route(
    (u) => u.pathname === path,
    async (route) => {
      if (route.request().method() !== "POST") return route.continue();
      attempts.push(route.request().postDataJSON());
      if (attempts.length === 1) {
        const response = await route.fetch();
        assert.equal(response.status(), 200, await response.text());
        committed = await response.json();
        return route.abort();
      }
      if (attempts.length === 2)
        return route.fulfill({ status: 429, json: { code: "rate_limited" } });
      return route.continue();
    },
  );
  await page.getByLabel(label, { exact: true }).fill(body);
  await page
    .getByRole("button", { name: "إرسال الرسالة", exact: true })
    .click();
  await page
    .getByText("لم تتأكد نتيجة الإرسال. أعد محاولة الرسالة نفسها.", {
      exact: true,
    })
    .waitFor();
  await page
    .getByRole("button", { name: "إعادة محاولة الرسالة نفسها", exact: true })
    .click();
  await page
    .getByText("بلغت حد الإرسال المؤقت. أعد محاولة الرسالة نفسها لاحقًا.", {
      exact: true,
    })
    .waitFor();
  assert.deepEqual(attempts[0], attempts[1]);
  const replay = page.waitForResponse(
    (r) =>
      new URL(r.url()).pathname === path && r.request().method() === "POST",
  );
  await page
    .getByRole("button", { name: "إعادة محاولة الرسالة نفسها", exact: true })
    .click();
  const result = await replay;
  assert.equal(result.status(), 200);
  assert.deepEqual(await result.json(), committed);
  assert.deepEqual(attempts[0], attempts[2]);
  await page.getByText("سُجّلت الرسالة.", { exact: true }).waitFor();
  await page.getByText(body, { exact: true }).waitFor();
  await page.unrouteAll({ behavior: "wait" });
  return committed;
}

(async () => {
  const [url, customer, other, operator] = JSON.parse(readFileSync(0, "utf8"));
  assert.match(url, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  assert.notEqual(customer[0], other[0]);
  const browser = await launchBrowser();
  const coverage = new BrowserCoverage();
  try {
    const customerContext = await browser.newContext({
      viewport: { width: 390, height: 844 },
    });
    const operatorContext = await browser.newContext({
      viewport: { width: 1280, height: 800 },
    });
    const buyer = await customerContext.newPage(),
      admin = await operatorContext.newPage();
    await coverage.start(buyer, "customer", url);
    await coverage.start(admin, "operator", url);
    await serveFixtureRole(buyer, url, "customer");
    await serveFixtureRole(admin, url, "operator");
    await buyer.goto(`${url}/?enterprise=1`);
    await customerLogin(buyer, customer);
    await admin.goto(url);
    await login(admin, operator);
    await openOperatorSection(admin, "طلبات الخدمات");
    const api = customerContext.request,
      op = operatorContext.request;
    const code = `correspondence_ui_${randomBytes(6).toString("hex")}`;
    const policy = {
      code,
      revision: 0,
      name: "خدمة المراسلات التجريبية",
      active: true,
      requiresLocations: false,
      requiredDocumentKinds: [],
      quoteTerms: "شروط اختبار",
      cancellationTerms: "إلغاء اختبار",
    };
    const published = await op.put(
      `${url}/operator/logistics/service-policies`,
      { headers: { Origin: url }, data: policy },
    );
    assert.equal(published.status(), 200, await published.text());
    const created = await api.post(`${url}/logistics/service-requests`, {
      headers: { Origin: url },
      data: {
        requestId: randomUUID(),
        policyCode: code,
        policyRevision: 1,
        description: "طلب مراسلات الاختبار",
      },
    });
    assert.equal(created.status(), 200, await created.text());
    const id = (await created.json()).id;
    const path = `/logistics/service-requests/${id}`;
    const customerMessages = `${path}/correspondence/messages`;
    const operatorMessages = `/operator${customerMessages}`;
    await coverage.checkpoint(buyer);
    await buyer.reload();
    await openCustomer(buyer, id);
    await admin
      .getByRole("button", { name: "تحديث الطلبات", exact: true })
      .click();
    await openOperator(admin, id);
    const privateCustomer = `رسالة العميل ${randomUUID()}`,
      privateOperator = `رد المشغّل ${randomUUID()}`;
    const sent = await loseAndRetry(
      buyer,
      customerMessages,
      "رسالة إلى المشغّل",
      privateCustomer,
    );
    assert.equal(sent.serviceRequestId, id);
    assert.equal(sent.role, "customer");
    await admin
      .getByRole("button", { name: "تحديث المراسلات", exact: true })
      .click();
    await admin.getByText(privateCustomer, { exact: true }).waitFor();
    const reply = await loseAndRetry(
      admin,
      operatorMessages,
      "رسالة إلى العميل",
      privateOperator,
    );
    assert.equal(reply.serviceRequestId, id);
    assert.equal(reply.role, "operator");
    await buyer
      .getByRole("button", { name: "تحديث المراسلات", exact: true })
      .click();
    await buyer.getByText(privateOperator, { exact: true }).waitFor();
    await axe(buyer, "customer");
    await axe(admin, "operator");
    await admin.setViewportSize({ width: 390, height: 844 });
    await admin.getByText(privateOperator, { exact: true }).waitFor();
    await axe(admin, "operator");
    await admin.setViewportSize({ width: 1280, height: 800 });
    const history = await (await api.get(url + customerMessages)).json();
    assert.equal(history.items.length, 2);
    assert.deepEqual(
      history.items.map((m) => m.id),
      [reply.id, sent.id],
    );
    await buyer
      .getByLabel("رسالة إلى المشغّل", { exact: true })
      .fill("مسودة خاصة لا تظهر لحساب آخر");
    await buyer
      .getByRole("button", { name: "تسجيل الخروج", exact: true })
      .click();
    await buyer.getByLabel("البريد الإلكتروني", { exact: true }).waitFor();
    await customerLogin(buyer, other);
    assert.equal((await api.get(url + customerMessages)).status(), 404);
    assert.equal(
      await buyer.getByText(privateCustomer, { exact: true }).count(),
      0,
    );
    assert.equal(
      await buyer.getByText(privateOperator, { exact: true }).count(),
      0,
    );
    assert.equal(
      await buyer.getByRole("button", { name: new RegExp(`#${id} ·`) }).count(),
      0,
    );
    await buyer
      .getByRole("button", { name: "تسجيل الخروج", exact: true })
      .click();
    await customerLogin(buyer, customer);
    await openCustomer(buyer, id);
    await buyer.getByText(privateOperator, { exact: true }).waitFor();
    assert.equal(
      await buyer.getByLabel("رسالة إلى المشغّل", { exact: true }).inputValue(),
      "",
    );
    const cancelled = await api.post(`${url + path}/cancel`, {
      headers: { Origin: url },
      data: { revision: 1 },
    });
    assert.equal(cancelled.status(), 200, await cancelled.text());
    await buyer
      .getByRole("button", { name: "العودة إلى الطلبات", exact: true })
      .click();
    await openCustomer(buyer, id);
    await buyer
      .getByText("أُغلقت المراسلة لهذا الطلب. يبقى السجل متاحًا للقراءة.", {
        exact: true,
      })
      .waitFor();
    await buyer.getByText(privateCustomer, { exact: true }).waitFor();
    assert.equal(
      await buyer.getByLabel("رسالة إلى المشغّل", { exact: true }).count(),
      0,
    );
    await admin
      .getByRole("button", { name: "إغلاق التفاصيل", exact: true })
      .click();
    await admin
      .getByRole("button", { name: "تحديث الطلبات", exact: true })
      .click();
    await openOperator(admin, id);
    await admin
      .getByText("أُغلقت المراسلة لهذا الطلب. يبقى السجل متاحًا للقراءة.", {
        exact: true,
      })
      .waitFor();
    await admin.getByText(privateOperator, { exact: true }).waitFor();
    assert.equal(
      await admin.getByLabel("رسالة إلى العميل", { exact: true }).count(),
      0,
    );
    console.log(
      "PASS Customer and Operator correspondence lost-response replay, isolation, closure and responsive layout",
    );
  } finally {
    try {
      await coverage.finishAll();
    } finally {
      await browser.close();
    }
  }
})().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});

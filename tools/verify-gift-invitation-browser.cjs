// Local synthetic Customer registration, invitation claim and payer confirmation.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const { execFileSync } = require("node:child_process");
const path = require("node:path");
const { randomUUID } = require("node:crypto");
const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    path.join(
      process.cwd(),
      ".git/bthwani-browser-tools/node_modules/playwright-core",
    ),
);
const state = process.env.BTHWANI_SYNTHETIC_STATE,
  axe = process.env.BTHWANI_AXE_PATH,
  port = process.env.BTHWANI_PORT || "60279";
if (!state || !axe || !/^\d+$/.test(port))
  throw Error("Provide synthetic state, axe path and local port");
const origin = "http://customer.localhost:" + port;
async function authenticate(browser, fresh) {
  const context = await browser.newContext({
    locale: "ar",
    viewport: { width: 1440, height: 1000 },
  });
  const page = await context.newPage();
  const email = fresh ? randomUUID() + "@example.invalid" : undefined;
  if (fresh) {
    await page.goto(origin + "/?account=1");
    await page.getByLabel("البريد الإلكتروني").fill(email);
    await page
      .getByLabel("كلمة المرور", { exact: true })
      .fill(randomUUID() + "aA1!");
    await page.getByRole("button", { name: "إنشاء حساب جديد" }).click();
    await page
      .getByRole("button", { name: "إكمال إنشاء الحساب" })
      .click({ timeout: 60000 });
  } else {
    const [identifier, password] = fs
      .readFileSync(path.join(state, "customer.txt"), "utf8")
      .trim()
      .split("\n");
    const flow = await (
      await context.request.get(origin + "/self-service/login/browser", {
        headers: { Accept: "application/json" },
      })
    ).json();
    const csrf_token = flow.ui.nodes.find(
      (n) => n.attributes.name === "csrf_token",
    ).attributes.value;
    const response = await context.request.post(
      origin + "/self-service/login?flow=" + encodeURIComponent(flow.id),
      {
        headers: {
          Accept: "application/json",
          Origin: origin,
          Referer: origin + "/",
        },
        data: { method: "password", identifier, password, csrf_token },
        maxRedirects: 0,
      },
    );
    assert.ok(response.ok() || response.status() === 303);
    await page.goto(origin + "/?account=1");
  }
  return { context, page, email };
}
async function verificationCode(email, flowId) {
  const container = "bthwani-live-" + path.basename(state) + "-mail-sink-1";
  for (let i = 0; i < 30; i++) {
    try {
      const message = execFileSync(
        "docker",
        ["exec", container, "/mail-sink", "read", email],
        { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] },
      );
      // The registration flow can send an earlier message to the same inbox.
      const decoded = message
        .replace(/=\r?\n/g, "")
        .replace(/=([0-9A-F]{2})/g, (_, hex) =>
          String.fromCharCode(Number.parseInt(hex, 16)),
        );
      const code = decoded.includes(flowId)
        ? decoded.match(/following code:\s*(\d{6})\b/)
        : null;
      if (code) return code[1];
    } catch {}
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw Error("Synthetic verification message unavailable");
}
async function gifts(page) {
  await page
    .getByRole("button", { name: "رصيدي", exact: true })
    .click({ timeout: 60000 });
  await page
    .getByRole("button", { name: "أرصدة الهدايا", exact: true })
    .click();
  await page
    .getByText("أرصدة هداياي", { exact: true })
    .waitFor({ timeout: 60000 });
}
async function audit(page) {
  assert.equal(await page.locator("html").getAttribute("dir"), "rtl");
  await page.addScriptTag({ path: axe });
  assert.deepEqual(
    await page.evaluate(async () =>
      (
        await window.axe.run(document, {
          runOnly: {
            type: "tag",
            values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"],
          },
        })
      ).violations.map((v) => v.id),
    ),
    [],
  );
}
(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
  try {
    const payer = await authenticate(browser, false);
    await gifts(payer.page);
    await payer.page.getByLabel("قيمة الهدية (الوحدة الصغرى)").fill("100");
    const issued = payer.page.waitForResponse(
      (r) =>
        r.request().method() === "POST" &&
        new URL(r.url()).pathname === "/finance/gift-credits",
    );
    await payer.page.getByRole("button", { name: "إصدار رصيد الهدية" }).click();
    const initial = await (await issued).json();
    assert.equal(initial.payerDebited, false);
    await payer.page
      .getByRole("button", { name: "إنشاء أو تجديد دعوة المستلم" })
      .click({ timeout: 30000 });
    const tokenField = payer.page.getByLabel("رمز دعوة المستلم", {
      exact: true,
    });
    await tokenField.waitFor();
    const token = await tokenField.inputValue();
    assert.match(token, /^[A-Za-z0-9_-]{43}$/);
    await audit(payer.page);
    const recipient = await authenticate(browser, true);
    await recipient.page
      .getByRole("button", { name: "رصيدي", exact: true })
      .click({ timeout: 60000 });
    await recipient.page
      .getByRole("button", { name: "أرصدة الهدايا", exact: true })
      .click();
    await recipient.page
      .getByLabel("رمز دعوة الهدية", { exact: true })
      .fill(token);
    await audit(recipient.page);
    const claimed = recipient.page.waitForResponse(
      (r) =>
        r.request().method() === "POST" &&
        new URL(r.url()).pathname === "/finance/gift-credit-invitations/claim",
    );
    await recipient.page
      .getByRole("button", { name: "المطالبة بالهدية" })
      .click();
    const claim = await claimed;
    assert.equal(claim.status(), 403);
    await recipient.page.getByLabel("بريد الحساب").fill(recipient.email);
    const sentResponse = recipient.page.waitForResponse(
      (r) =>
        r.request().method() === "POST" &&
        new URL(r.url()).pathname === "/self-service/verification",
    );
    await recipient.page
      .getByRole("button", { name: "إرسال رمز التحقق" })
      .click();
    const sent = await sentResponse;
    assert.ok(sent.ok());
    const flowId = (await sent.json()).id;
    await recipient.page.getByLabel("رمز التحقق", { exact: true }).waitFor();
    const code = await verificationCode(recipient.email, flowId);
    await recipient.page.getByLabel("رمز التحقق", { exact: true }).fill(code);
    const verification = recipient.page.waitForResponse(
      (r) =>
        r.request().method() === "POST" &&
        new URL(r.url()).pathname === "/self-service/verification",
    );
    await recipient.page
      .getByRole("button", { name: "تحقق من الحساب" })
      .click();
    const verified = await verification;
    assert.equal(
      verified.request().postDataJSON().code === code,
      true,
      "Submitted code differs from synthetic message",
    );
    const result = await verified.json();
    assert.ok(
      verified.ok() && result.state === "passed_challenge",
      "Verification returned " +
        verified.status() +
        " state " +
        result.state +
        " message IDs " +
        JSON.stringify((result.ui?.messages || []).map((m) => m.id)),
    );
    await recipient.page
      .getByText("تم التحقق من الحساب. يمكنك المطالبة بالهدية الآن.")
      .waitFor();
    const retry = recipient.page.waitForResponse(
      (r) =>
        r.request().method() === "POST" &&
        new URL(r.url()).pathname === "/finance/gift-credit-invitations/claim",
    );
    await recipient.page
      .getByRole("button", { name: "المطالبة بالهدية" })
      .click();
    const accepted = await retry;
    assert.ok(accepted.ok(), "Verified claim returned " + accepted.status());
    assert.equal((await accepted.json()).giftId, initial.id);
    await recipient.page
      .getByText("تم ربط الدعوة بحسابك. ينتظر الرصيد تأكيد المشتري.")
      .waitFor();
    assert.equal(
      await recipient.page
        .getByRole("button", { name: "عرض هدية #" + initial.id, exact: true })
        .count(),
      0,
    );
    assert.equal(
      await recipient.page
        .getByRole("button", { name: "تأكيد الدفع وتفعيل الهدية" })
        .count(),
      0,
    );
    await payer.page.getByRole("button", { name: "تحديث حالة الدعوة" }).click();
    await payer.page.getByText(/المستلم #[0-9]+/).waitFor();
    const confirmed = payer.page.waitForResponse(
      (r) =>
        r.request().method() === "POST" &&
        new URL(r.url()).pathname ===
          "/finance/gift-credits/" + initial.id + "/verify-recipient",
    );
    await payer.page
      .getByRole("button", { name: "تأكيد الدفع وتفعيل الهدية" })
      .click();
    const paid = await confirmed;
    assert.ok(paid.ok());
    const active = await paid.json();
    assert.equal(active.state, "active");
    assert.equal(active.payerDebited, true);
    assert.equal(
      active.recipientPersonId,
      (await (await recipient.context.request.get(origin + "/me")).json())
        .personId,
    );
    await recipient.page.getByRole("button", { name: "تحديث الأرصدة" }).click();
    await recipient.page
      .getByRole("button", { name: "عرض هدية #" + initial.id, exact: true })
      .click();
    await recipient.page
      .getByText("نشط وجاهز للاستخدام", { exact: true })
      .waitFor();
    console.log(
      "PASS fresh registration, invitation claim, payer consent, recipient readback, RTL and axe; gift " +
        initial.id,
    );
  } finally {
    await browser.close();
  }
})().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});

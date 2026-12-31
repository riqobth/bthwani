// Focused browser verification for classifieds (Issue #107).
// Run after ./dev live up customer operator and seeding infra/dev/demo/classifieds.sql.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    path.join(
      process.cwd(),
      ".git/bthwani-browser-tools/node_modules/playwright-core",
    ),
);

const state =
  process.env.BTHWANI_SYNTHETIC_STATE ||
  "/home/bthwani-dev/.local/state/bthwani/7cf4ae679517-development";
const axePath =
  process.env.BTHWANI_AXE_PATH ||
  "/tmp/bthwani-axe/node_modules/axe-core/axe.min.js";
const port = process.env.BTHWANI_PORT || "60279";

async function login(browser, role, viewport) {
  const context = await browser.newContext({ locale: "ar", viewport });
  const origin = `http://${role}.localhost:${port}`;
  const [identifier, password] = fs
    .readFileSync(path.join(state, `${role}.txt`), "utf8")
    .trim()
    .split("\n");
  const flow = await (
    await context.request.get(`${origin}/self-service/login/browser`, {
      headers: { Accept: "application/json" },
    })
  ).json();
  const csrfToken = flow.ui.nodes.find(
    (node) => node.attributes.name === "csrf_token",
  ).attributes.value;
  const response = await context.request.post(
    `${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,
    {
      headers: {
        Accept: "application/json",
        Origin: origin,
        Referer: `${origin}/`,
      },
      data: { method: "password", identifier, password, csrf_token: csrfToken },
      maxRedirects: 0,
    },
  );
  assert.ok(response.ok() || response.status() === 303, `${role} login failed`);
  return { context, origin, page: await context.newPage() };
}

async function checkAxe(page) {
  if (!fs.existsSync(axePath)) return;
  await page.addScriptTag({ path: axePath });
  const violations = await page.evaluate(async () => {
    const res = await window.axe.run(document.body, {
      runOnly: { type: "tag", values: ["wcag2a", "wcag2aa"] },
    });
    return res.violations
      .filter((v) => v.impact === "critical" || v.impact === "serious")
      .map((v) => `${v.id}: ${v.help} (${v.nodes.length})`);
  });
  assert.deepEqual(violations, [], `Axe violations: ${violations.join("; ")}`);
}

(async () => {
  const browser = await chromium.launch({
    headless: true,
    executablePath: process.env.BTHWANI_CHROME || "/usr/bin/google-chrome",
  });
  try {
    // 1) Customer browse + privacy check
    const customer = await login(browser, "customer", {
      width: 1280,
      height: 800,
    });
    await customer.page.goto(`${customer.origin}/?market=1`, {
      waitUntil: "networkidle",
    });
    await customer.page.waitForSelector("text=السوق المفتوح", {
      timeout: 20000,
    });
    await customer.page.waitForSelector("text=هاتف ذكي مستعمل بحالة ممتازة", {
      timeout: 20000,
    });

    const dir = await customer.page.evaluate(
      () => document.documentElement.dir,
    );
    assert.equal(dir, "rtl", "Customer page must be RTL");

    const bodyText = await customer.page.innerText("body");
    assert.ok(
      !bodyText.includes("+967770001107"),
      "Seller phone MUST NOT appear in listing cards",
    );
    assert.ok(
      !bodyText.includes("طاولة مكتب خشبية قيد المراجعة"),
      "Pending listing MUST NOT appear publicly",
    );

    // Open listing detail & verify phone still hidden until contact method button is tapped
    await customer.page.getByText("هاتف ذكي مستعمل بحالة ممتازة").click();
    await customer.page.waitForSelector("text=وسائل التواصل المعتمدة:", {
      timeout: 10000,
    });
    const detailTextBefore = await customer.page.innerText("body");
    assert.ok(
      !detailTextBefore.includes("+967770001107"),
      "Seller phone MUST NOT appear before tapping contact method",
    );

    // Tap WhatsApp contact method -> phone retrieved from authorized endpoint
    await customer.page.getByRole("button", { name: "واتساب" }).click();
    await customer.page.waitForSelector("text=+967770001107", {
      timeout: 10000,
    });

    // Check API privacy directly
    const pubResp = await customer.context.request.get(
      `${customer.origin}/classifieds/listings`,
    );
    if (pubResp.ok()) {
      const pubJson = await pubResp.json();
      assert.ok(
        !JSON.stringify(pubJson).includes("contactPhone"),
        "Public API MUST NOT leak contactPhone",
      );
    }

    await checkAxe(customer.page);
    await customer.context.close();

    // 2) Operator moderation queue check
    const operator = await login(browser, "operator", {
      width: 1440,
      height: 900,
    });
    await operator.page.goto(`${operator.origin}/#/classifieds`, {
      waitUntil: "networkidle",
    });
    await operator.page.waitForSelector("text=طاولة مكتب خشبية قيد المراجعة", {
      timeout: 20000,
    });
    const opText = await operator.page.innerText("body");
    assert.ok(
      !opText.includes("+967770001109"),
      "Seller phone MUST NOT appear in Operator moderation queue",
    );
    await operator.context.close();

    console.log("CLASSIFEDS_BROWSER_VERIFY: PASS");
  } finally {
    await browser.close();
  }
})().catch((err) => {
  console.error(err);
  process.exit(1);
});

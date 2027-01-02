const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    require("node:path").join(
      process.cwd(),
      ".git/bthwani-browser-tools/node_modules/playwright-core",
    ),
);
const fs = require("node:fs");
const assert = require("node:assert/strict");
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
      name: "ماذا تريد إرساله؟ · مطلوب",
    });
    assert.equal(await description.inputValue(), "مستندات");
    await description.fill("مستندات — ملفات الجامعة");
    await group.getByRole("button", { name: "ملابس", exact: true }).click();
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
    await group.scrollIntoViewIfNeeded();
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

// Local synthetic Customer journey. Supply origin, login, Store ID, Offer ID and title on stdin.
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { launchBrowser } = require("../_shared/browser-launch.cjs");
const { BrowserCoverage } = require("../_shared/browser-coverage.cjs");
const { serveFixtureRole } = require("../_shared/fixture-role-bundle.cjs");

async function run() {
  const [origin, [email, password], store, item, title] = JSON.parse(
    readFileSync(0, "utf8"),
  );
  const fixture = process.argv[2] === "--fixture";
  assert.match(
    origin,
    fixture
      ? /^http:\/\/127\.0\.0\.1:[0-9]+$/
      : /^http:\/\/customer\.localhost:[0-9]+$/,
  );
  const browser = await launchBrowser();
  const coverage = new BrowserCoverage();
  let page,
    stage = "sign in";
  try {
    page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    if (fixture) {
      await serveFixtureRole(page, origin, "customer");
      await coverage.start(page, "customer", origin);
    }
    const navigate = async (url) => {
      if (fixture) {
        await coverage.finishAll();
        await coverage.start(page, "customer", origin);
      }
      await page.goto(url);
    };
    await navigate(origin);
    await page.getByRole("button", { name: "حسابي", exact: true }).click();
    await page.getByLabel("البريد الإلكتروني").fill(email);
    await page.getByLabel("كلمة المرور").fill(password);
    await page.getByText("دخول", { exact: true }).click();
    await page.getByText("تسجيل الخروج", { exact: true }).waitFor();
    stage = "open Store";
    await navigate(`${origin}/store/${store}`);
    const card = page.getByTestId(`market-offer-${item}`);
    await card.waitFor();
    const save = card.getByRole("button", {
      name: `حفظ ${title} في المفضلة`,
      exact: true,
    });
    const endpoint = `${origin}/me/favorite-offers/${item}`;
    // Simulate a committed save whose response was lost.
    let writeStatus;
    await page.route(
      endpoint,
      async (route) => {
        writeStatus = (await route.fetch()).status();
        await route.abort("failed");
      },
      { times: 1 },
    );
    stage = "save favorite with lost response";
    await save.click();
    await page
      .getByText("لم تتأكد حالة مفضلة المنتجات.", { exact: true })
      .waitFor();
    assert.equal(
      writeStatus,
      200,
      "synthetic save must commit before simulating response loss",
    );
    await page
      .getByRole("button", { name: "تحديث مفضلة المنتجات", exact: true })
      .click();
    await card
      .getByRole("button", { name: `إزالة ${title} من المفضلة`, exact: true })
      .waitFor();
    stage = "open favorites";
    await page
      .getByRole("button", { name: "المفضلة", exact: true })
      .first()
      .click();
    await page.getByText("المنتجات المفضلة", { exact: true }).waitFor();
    await page.getByRole("button", { name: title, exact: true }).click();
    await page
      .getByRole("button", { name: "إغلاق التفاصيل", exact: true })
      .waitFor();
    await page
      .getByRole("button", { name: "إغلاق التفاصيل", exact: true })
      .click();
    stage = "Store favorites";
    await navigate(`${origin}/store/${store}`);
    await card.waitFor();
    await page
      .getByRole("button", { name: "المفضلة", exact: true })
      .last()
      .click();
    await card.waitFor();
    await card
      .getByRole("button", { name: `إزالة ${title} من المفضلة`, exact: true })
      .click();
    await page
      .getByText("لا توجد منتجات مفضلة متاحة في هذا المتجر.", { exact: true })
      .waitFor();
    stage = "popular";
    const popular = await page.request.get(
      `${origin}/public/stores/${store}/popular-offers`,
    );
    assert.equal(popular.status(), 200);
    const ids = await popular.json();
    await page
      .getByRole("button", { name: "الأكثر طلبًا", exact: true })
      .click();
    await page
      .getByText("حسب عدد الطلبات المكتملة خلال آخر 30 يومًا.", { exact: true })
      .waitFor();
    if (ids.length) await page.getByTestId(`market-offer-${ids[0]}`).waitFor();
    else
      await page
        .getByText("لا توجد منتجات متاحة لها طلبات مكتملة خلال آخر 30 يومًا.", {
          exact: true,
        })
        .waitFor();
    stage = "invoice";
    await page
      .getByRole("button", { name: "كل المنتجات", exact: true })
      .click();
    await card
      .getByRole("button", { name: `إضافة ${title}`, exact: true })
      .click();
    await page.getByRole("button", { name: /^عرض الفاتورة/ }).click();
    await page
      .getByRole("button", { name: "إغلاق الفاتورة", exact: true })
      .click();
    console.log(
      "PASS Customer favorite save/readback, list, remove, popularity and invoice dock",
    );
  } catch (error) {
    if (page)
      await page.screenshot({ path: "/tmp/bthwani-offers-failure.png" });
    throw new Error(`${stage}: ${error.message}`);
  } finally {
    try {
      await coverage.finishAll();
    } finally {
      await browser.close();
    }
  }
}
run().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});

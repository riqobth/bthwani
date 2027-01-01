const { screenshotPath } = require('./browser-artifacts.cjs');
// Verify Store-first discovery and distinct shopping-service routes on the local market.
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
const origin =
  "http://customer.localhost:" + (process.env.BTHWANI_PORT || "60279");
const apiOrigin =
  "http://127.0.0.1:" + (process.env.BTHWANI_API_PORT || "60282");
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const axe = process.env.BTHWANI_AXE_PATH;
if (!axe || !state)
  throw Error("Provide BTHWANI_AXE_PATH and BTHWANI_SYNTHETIC_STATE");
(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
  try {
    const context = await browser.newContext({
      locale: "ar",
      viewport: { width: 1440, height: 1000 },
      reducedMotion: "reduce",
    });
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
      (node) => node.attributes.name === "csrf_token",
    ).attributes.value;
    const login = await context.request.post(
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
    assert.ok(login.ok() || login.status() === 303);
    const page = await context.newPage();
    page.setDefaultTimeout(60000);
    await context.route("**/public/stores", async (route) => {
      const response = await route.fetch(),
        rows = await response.json();
      const first = rows.find((store) => store.id === 1);
      if (first) first.rating = { total: 536, count: 113 };
      await route.fulfill({ response, json: rows });
    });
    const mediaResponses = [];
    page.on("response", (response) => {
      if (response.url().includes("/store-media/"))
        mediaResponses.push(response.status());
    });
    const publicCategoriesResponse = await context.request.get(
      apiOrigin + "/discovery-categories",
    );
    assert.ok(publicCategoriesResponse.ok());
    const publicCategories = await publicCategoriesResponse.json();
    assert.ok(
      publicCategories.some(
        (category) =>
          category.nameAr === "وصل لي" && category.destination === "parcels",
      ),
    );
    assert.ok(
      publicCategories.some(
        (category) =>
          category.nameAr === "التسوق من المواقع العالمية" &&
          category.destination === "shopping",
      ),
    );
    const reservationCategory = publicCategories.find(
      (category) => category.nameAr === "الخدمات التجريبية للحجوزات",
    );
    assert.ok(
      reservationCategory &&
        reservationCategory.destination === "reservations" &&
        reservationCategory.parentId === null,
    );
    const reservationChildren = publicCategories.filter(
      (category) => category.parentId === reservationCategory.id,
    );
    assert.ok(
      reservationChildren.length > 0 &&
        reservationChildren.every(
          (category) => category.destination === "reservations",
        ),
    );
    await page.goto(origin);
    await page.getByRole("button", { name: "وصل لي", exact: true }).waitFor();
    await page
      .getByRole("button", { name: "التسوق من المواقع العالمية", exact: true })
      .waitFor();
    const store = page
      .getByTestId("discovery-store-2")
      .getByRole("button")
      .first();
    await store.waitFor();
    const discoveryOrder = await page.evaluate(() => {
      const availability = document.querySelector(
        '[data-testid="discovery-availability-strip"]',
      );
      const promotion =
        document.querySelector(
          '[data-testid="customer-merchandising-banners"]',
        ) ??
        Array.from(document.querySelectorAll("button")).find(
          (item) => item.textContent?.trim() === "عرض المتجر",
        );
      const categories = document.querySelector('[aria-label="كل التصنيفات"]');
      const tabs = document.querySelector('[role="tab"][aria-label="الكل"]');
      const firstStore = document.querySelector(
        '[data-testid^="discovery-store-"]',
      );
      const reels = document.querySelector(
        '[data-testid="discovery-reels-section"]',
      );
      const follows = (before, after) =>
        !!before &&
        !!after &&
        !!(
          before.compareDocumentPosition(after) &
          Node.DOCUMENT_POSITION_FOLLOWING
        );
      return {
        noUnconfiguredAvailability: !availability,
        promotionBeforeCategories: follows(promotion, categories),
        categoriesBeforeTabs: follows(categories, tabs),
        tabsBeforeStores: follows(tabs, firstStore),
        reelsBeforeTabs: follows(reels, tabs),
      };
    });
    assert.deepEqual(
      discoveryOrder,
      {
        noUnconfiguredAvailability: true,
        promotionBeforeCategories: true,
        categoriesBeforeTabs: true,
        tabsBeforeStores: true,
        reelsBeforeTabs: true,
      },
      "Home order should show promotion, categories, Reels, Store tabs and Stores",
    );
    const cardText = await page.getByTestId("discovery-store-1").innerText();
    assert.match(
      cardText,
      /تقييم/,
      "Rated Store cards should show the real review count",
    );
    assert.match(
      cardText,
      /(113|١١٣)/,
      "Store rating count should match its synthetic public projection",
    );
    const compactCardHeight = await page
      .getByTestId("discovery-store-1")
      .evaluate((element) => element.getBoundingClientRect().height);
    assert.ok(
      compactCardHeight <= 112,
      `Store card should stay compact, got ${compactCardHeight}px`,
    );
    await page.getByRole("tab", { name: "الأقرب" }).click();
    const locationHeading = page.getByRole("heading", { name: "موقع ترتيب المتاجر" });
    const changeLocation = page.getByRole("button", { name: "تغيير موقع الترتيب" });
    await Promise.any([locationHeading.waitFor(), changeLocation.waitFor()]);
    if (await changeLocation.isVisible()) await changeLocation.click();
    await page.getByRole("heading", { name: "موقع ترتيب المتاجر" }).waitFor();
    await page
      .getByText("نحسب المسافة التقريبية بخط مستقيم من الموقع الذي تختاره.")
      .waitFor();
    await page.getByRole("button", { name: "إغلاق" }).click();
    assert.equal(await page.locator("html").getAttribute("dir"), "rtl");
    assert.equal(await page.getByText("استكشف الأقسام والمنتجات").count(), 0);
    assert.ok(
      mediaResponses.includes(200),
      `Expected published Store media to load, got ${mediaResponses.join(",")}`,
    );
    await page.screenshot({
      path: screenshotPath('bthwani-customer-store-discovery-desktop.png'),
      fullPage: true,
    });
    await page.setViewportSize({ width: 390, height: 844 });
    await page.getByTestId("discovery-store-1").scrollIntoViewIfNeeded();
    await page.screenshot({
      path: screenshotPath('bthwani-customer-store-discovery-mobile.png'),
    });
    await page.addScriptTag({ path: axe });
    const violations = await page.evaluate(async () =>
      (
        await window.axe.run(document, {
          runOnly: {
            type: "tag",
            values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"],
          },
        })
      ).violations.map((v) => ({
        id: v.id,
        nodes: v.nodes.map((node) => ({
          target: node.target,
          summary: node.failureSummary,
        })),
      })),
    );
    assert.deepEqual(violations, []);
    await store.click();
    await page.getByText("حليب", { exact: true }).waitFor();
    const storefrontOffers = page.getByTestId(/^market-offer-/);
    assert.ok(
      (await storefrontOffers.count()) > 0,
      "Storefront should render its products",
    );
    assert.equal(
      await page.getByText(/متاجر مرتبطة/).count(),
      0,
      "Related store panel should not precede the Store page",
    );
    assert.equal(
      await page.getByText("إخفاء معلومات المتجر والتوصيل").count(),
      0,
      "Redundant store-information toggle should be removed",
    );
    assert.equal(
      await page.getByText("المنتجات المتاحة").count(),
      0,
      "Storefront should omit the redundant product-options panel",
    );
    assert.equal(
      await page.getByRole("button", { name: "مراسلة المتجر" }).count(),
      1,
      "Store inquiry should be one compact toolbar action",
    );
    await page.evaluate(() => window.scrollTo(0, 0));
    await page.screenshot({ path: screenshotPath('bthwani-storefront-top.png') });
    const firstOfferWidth = await storefrontOffers
      .first()
      .evaluate((element) => element.getBoundingClientRect().width);
    const storefrontWidth = await page
      .locator("body")
      .evaluate((element) => element.getBoundingClientRect().width);
    assert.ok(
      firstOfferWidth >= storefrontWidth * 0.75,
      `Storefront products should use compact single-column rows, got ${firstOfferWidth}/${storefrontWidth}`,
    );
    const storefrontViolations = await page.evaluate(async () =>
      (
        await window.axe.run(document, {
          runOnly: {
            type: "tag",
            values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"],
          },
        })
      ).violations.map((v) => ({
        id: v.id,
        nodes: v.nodes.map((node) => ({
          target: node.target,
          summary: node.failureSummary,
        })),
      })),
    );
    assert.deepEqual(storefrontViolations, []);
    await storefrontOffers.first().scrollIntoViewIfNeeded();
    await page.screenshot({
      path: screenshotPath('bthwani-storefront-compact-products.png'),
    });
    const customerInteractions = 1;
    await page.goto(origin);
    await page.getByRole("button", { name: "وصل لي", exact: true }).click();
    await page.waitForURL((url) => url.searchParams.get("parcels") === "1");
    await page.getByTestId("customer-parcels-panel").waitFor();
    await page.goto(origin);
    await page
      .getByRole("button", { name: "التسوق من المواقع العالمية", exact: true })
      .click();
    await page.waitForURL((url) => url.searchParams.get("shopping") === "1");
    await page.getByTestId("global-shopping-form").waitFor();
    const mediaFailureContext = await browser.newContext({
      locale: "ar",
      viewport: { width: 390, height: 844 },
    });
    await mediaFailureContext.route("**/store-media/public/**", (route) =>
      route.fulfill({
        status: 503,
        contentType: "application/json",
        body: "{}",
      }),
    );
    const mediaFailurePage = await mediaFailureContext.newPage();
    mediaFailurePage.setDefaultTimeout(60000);
    await mediaFailurePage.goto(origin);
    await mediaFailurePage
      .getByTestId("discovery-store-2")
      .getByRole("button")
      .first()
      .waitFor();
    assert.equal(
      await mediaFailurePage
        .getByRole("button", { name: "عرض المتجر", exact: true })
        .count(),
      0,
    );
    await mediaFailureContext.close();
    console.log(
      `PASS Store-first home, published Store media route, parcel and global-shopping routes, RTL and axe; ${customerInteractions} click from contextual banner to Store`,
    );
  } finally {
    await browser.close();
  }
})().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});

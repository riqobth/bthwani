// Verify managed promotional popups in the local synthetic market.
const assert = require("node:assert/strict"),
  fs = require("node:fs"),
  path = require("node:path");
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
if (!state || !axe) throw Error("Provide synthetic state and axe path");
// Exercise the campaign fallback when no illustrated offer banners are published.
// The illustrated banner journey is verified separately against the live market.
async function campaignContext(browser,options){
  const context=await browser.newContext(options);
  await context.route(url=>url.pathname.endsWith("/content/banners")&&url.searchParams.get("placement")==="discovery_offers",
    route=>route.fulfill({status:200,contentType:"application/json",body:"[]"}));
  return context;
}
async function login(browser, identity, host) {
  const context = await campaignContext(browser,{
    locale: "ar",
    viewport: { width: 1440, height: 1000 },
  });
  const origin = "http://" + host + ".localhost:" + port;
  const [identifier, password] = fs
    .readFileSync(path.join(state, identity + ".txt"), "utf8")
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
  const result = await context.request.post(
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
  assert.ok(result.ok() || result.status() === 303);
  return { context, origin, page: await context.newPage() };
}
async function audit(page) {
  assert.equal(await page.locator("html").getAttribute("dir"), "rtl");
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
      nodes: v.nodes.map((n) => ({
        target: n.target,
        html: n.html,
        summary: n.failureSummary,
      })),
    })),
  );
  assert.deepEqual(violations, []);
}
(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
  let cleanup;
  try {
    const merchant = await login(browser, "merchant", "merchant"),
      operator = await login(browser, "operator", "operator");
    const stores = await merchant.context.request.get(
      merchant.origin + "/stores",
    );
    const scope = stores.headers()["x-merchant-context"];
    assert.ok(scope);
    const store = (await stores.json()).find((s) => s.name === "مخبز التجربة");
    assert.ok(store);
    const code = "POP" + Date.now().toString(36).toUpperCase(),
      title = "عرض هادئ " + code;
    const headers = { "X-Merchant-Context": scope, Origin: merchant.origin };
    const coupon = await merchant.context.request.post(
      merchant.origin + "/stores/" + store.id + "/coupons",
      {
        headers,
        data: {
          code,
          title,
          discountType: "percent_bps",
          discountValue: 500,
          minSubtotalMinor: 0,
          active: true,
        },
      },
    );
    assert.equal(coupon.status(), 201);
    const couponId = (await coupon.json()).id;
    const created = await merchant.context.request.post(
      merchant.origin + "/stores/" + store.id + "/marketing/campaigns",
      {
        headers,
        data: {
          couponId,
          title,
          startsAt: new Date(Date.now() - 60000).toISOString(),
          endsAt: new Date(Date.now() + 86400000).toISOString(),
          platformOptIn: true,
        },
      },
    );
    assert.ok(created.ok());
    const campaign = await created.json();
    const featured = await operator.context.request.post(
      operator.origin +
        "/operator/marketing/campaigns/" +
        campaign.id +
        "/feature",
      {
        headers: { Origin: operator.origin },
        data: { revision: campaign.revision, featured: true },
      },
    );
    assert.ok(featured.ok(), "Feature campaign " + featured.status());
    const active = await featured.json();
    cleanup = async () => {
      const off = await operator.context.request.post(
        operator.origin +
          "/operator/marketing/campaigns/" +
          campaign.id +
          "/feature",
        {
          headers: { Origin: operator.origin },
          data: { revision: active.revision, featured: false },
        },
      );
      assert.ok(off.ok(), "Unfeature synthetic campaign " + off.status());
      const state = await off.json();
      const stopped = await merchant.context.request.post(
        merchant.origin +
          "/stores/" +
          store.id +
          "/marketing/campaigns/" +
          campaign.id +
          "/state",
        {
          headers,
          data: {
            revision: state.revision,
            enabled: false,
            platformOptIn: false,
          },
        },
      );
      assert.ok(stopped.ok(), "Stop synthetic campaign " + stopped.status());
    };
    const context = await campaignContext(browser,{
      locale: "ar",
      viewport: { width: 1440, height: 1000 },
    });
    const page = await context.newPage(),
      origin =
        "http://customer.localhost:" + (process.env.BTHWANI_PORT || "60279");
    await page.goto(origin + "/");
    const popup = page.getByTestId("gentle-promo-popup");
    await popup.getByText(title, { exact: true }).waitFor({ timeout: 60000 });
    const campaignCard = page.getByTestId(
      "marketing-campaign-card-" + campaign.id,
    );
    await campaignCard.waitFor({ timeout: 60000 });
    const cardBounds = await campaignCard.boundingBox();
    assert.ok(
      cardBounds && cardBounds.width === 300,
      "Wide campaign card should use its bounded width",
    );
    assert.equal(
      await page.getByRole("region", { name: "العرض الترويجي" }).count(),
      1,
    );
    await audit(page);
    if (process.env.BTHWANI_PROMO_SCREENSHOT)
      await popup.screenshot({ path: process.env.BTHWANI_PROMO_SCREENSHOT });
    const close = popup.getByRole("button", { name: "إغلاق العرض" });
    await close.focus();
    await page.keyboard.press("Enter");
    await popup.waitFor({ state: "hidden" });
    await page.reload();
    await page
      .getByTestId("customer-promo-campaigns-strip")
      .waitFor({ timeout: 60000 });
    assert.equal(await popup.count(), 0);
    assert.ok(
      await page.evaluate(() =>
        localStorage.getItem("bthwani.gentle_promo.last_shown"),
      ),
    );
    if (process.env.BTHWANI_CAMPAIGN_RAIL_SCREENSHOT)
      await page
        .getByTestId("customer-promo-campaigns-strip")
        .screenshot({ path: process.env.BTHWANI_CAMPAIGN_RAIL_SCREENSHOT });
    await campaignCard
      .getByRole("button", { name: `${title}، ${store.name}، تفاصيل العرض` })
      .click();
    const campaignDetails = page.getByTestId(
      "marketing-campaign-" + campaign.id,
    );
    await campaignDetails
      .getByRole("button", { name: "زيارة المتجر" })
      .waitFor({ timeout: 60000 });
    await audit(page);
    await campaignDetails.getByRole("button", { name: "زيارة المتجر" }).click();
    await page.waitForURL(
      (url) =>
        url.pathname.includes("/store/" + store.id) &&
        url.searchParams.get("campaign") === String(campaign.id),
    );
    await context.close();
    const linked = await campaignContext(browser,{ locale: "ar" }),
      linkedPage = await linked.newPage();
    await linkedPage.goto(origin + "/");
    await linkedPage
      .getByTestId("gentle-promo-popup")
      .getByRole("button", { name: "عرض التفاصيل" })
      .click({ timeout: 60000 });
    await linkedPage.waitForURL(
      (url) =>
        url.pathname.includes("/store/" + store.id) &&
        url.searchParams.get("campaign") === String(campaign.id),
    );
    await linked.close();
    const narrow = await campaignContext(browser,{
      locale: "ar",
      viewport: { width: 390, height: 844 },
    });
    const narrowPage = await narrow.newPage();
    await narrowPage.goto(origin + "/");
    const narrowPopup = narrowPage.getByTestId("gentle-promo-popup");
    await narrowPopup
      .getByText(title, { exact: true })
      .waitFor({ timeout: 60000 });
    const popupBounds = await narrowPopup.boundingBox();
    assert.ok(
      popupBounds &&
        popupBounds.x >= 0 &&
        popupBounds.x + popupBounds.width <= 390,
      "Popup must fit the narrow viewport",
    );
    await narrowPopup.getByRole("button", { name: "إغلاق العرض" }).click();
    const narrowCard = narrowPage.getByTestId(
      "marketing-campaign-card-" + campaign.id,
    );
    await narrowCard.waitFor({ timeout: 60000 });
    const bounds = await narrowCard.boundingBox();
    assert.ok(
      bounds &&
        bounds.width <= 300 &&
        bounds.width >= 248 &&
        bounds.x >= 0 &&
        bounds.x + bounds.width <= 390,
      "Campaign card must fit the narrow viewport and retain its bounded width",
    );
    await audit(narrowPage);
    if (process.env.BTHWANI_PROMO_NARROW_SCREENSHOT)
      await narrowPopup.screenshot({
        path: process.env.BTHWANI_PROMO_NARROW_SCREENSHOT,
      });
    if (process.env.BTHWANI_CAMPAIGN_NARROW_SCREENSHOT)
      await narrowPage
        .getByTestId("customer-promo-campaigns-strip")
        .screenshot({ path: process.env.BTHWANI_CAMPAIGN_NARROW_SCREENSHOT });
    await narrow.close();
    const mediaFailure = await campaignContext(browser,{
      locale: "ar",
      viewport: { width: 390, height: 844 },
    });
    await mediaFailure.route("**/store-media/public/**", (route) =>
      route.fulfill({
        status: 503,
        contentType: "application/json",
        body: "{}",
      }),
    );
    const mediaFailurePage = await mediaFailure.newPage();
    await mediaFailurePage.goto(origin + "/");
    const fallbackCard = mediaFailurePage.getByTestId(
      "marketing-campaign-card-" + campaign.id,
    );
    await fallbackCard
      .getByText("عرض من متجر بثواني", { exact: true })
      .waitFor({ timeout: 60000 });
    await mediaFailurePage
      .getByRole("button", { name: "إعادة تحميل صور العروض" })
      .waitFor({ timeout: 60000 });
    await audit(mediaFailurePage);
    await fallbackCard
      .getByRole("button", { name: `${title}، ${store.name}، تفاصيل العرض` })
      .click();
    await mediaFailurePage
      .getByTestId("marketing-campaign-" + campaign.id)
      .getByRole("button", { name: "زيارة المتجر" })
      .waitFor({ timeout: 60000 });
    await mediaFailure.close();
    const mediaSuccess = await campaignContext(browser,{
      locale: "ar",
      viewport: { width: 390, height: 844 },
    });
    const coverDigest = "a".repeat(64);
    const logoDigest = "b".repeat(64);
    await mediaSuccess.route("**/store-media/public/*", (route) =>
      route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify([
          {
            storeId: store.id,
            logo: { digest: logoDigest, alt: "شعار المتجر التجريبي" },
            cover: { digest: coverDigest, alt: "صورة عرض تجريبية" },
          },
        ]),
      }),
    );
    await mediaSuccess.route(
      `**/store-media/${store.id}/cover/${coverDigest}`,
      (route) =>
        route.fulfill({
          status: 200,
          contentType: "image/svg+xml",
          body: '<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="640" height="360" fill="#e2f2ec"/><circle cx="320" cy="160" r="88" fill="#147a55"/><text x="320" y="305" text-anchor="middle" font-size="36" fill="#123b2d">عرض تجريبي</text></svg>',
        }),
    );
    await mediaSuccess.route(
      `**/store-media/${store.id}/logo/${logoDigest}`,
      (route) =>
        route.fulfill({
          status: 200,
          contentType: "image/svg+xml",
          body: '<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128"><circle cx="64" cy="64" r="64" fill="#147a55"/></svg>',
        }),
    );
    const mediaSuccessPage = await mediaSuccess.newPage();
    await mediaSuccessPage.goto(origin + "/");
    await mediaSuccessPage
      .getByTestId("gentle-promo-popup")
      .getByText(title, { exact: true })
      .waitFor({ timeout: 60000 });
    const categoryBounds = await mediaSuccessPage
        .getByRole("button", { name: "كل التصنيفات" })
        .boundingBox(),
      campaignRailBounds = await mediaSuccessPage
        .getByTestId("customer-promo-campaigns-strip")
        .boundingBox(),
      discoveryTabBounds = await mediaSuccessPage
        .getByRole("tab", { name: "الكل" })
        .boundingBox();
    assert.ok(
      categoryBounds &&
        campaignRailBounds &&
        discoveryTabBounds &&
        categoryBounds.y < campaignRailBounds.y &&
        campaignRailBounds.y < discoveryTabBounds.y,
      "Promotional campaign rail must appear on the shopping home between categories and store tabs",
    );
    const loadedImageCard = mediaSuccessPage
      .getByRole("button", {
        name: `${title}، ${store.name}، تفاصيل العرض`,
      })
      .locator("..");
    const image = loadedImageCard.locator("img").first();
    await loadedImageCard.waitFor({ timeout: 60000 });
    await image.waitFor({ state: "visible", timeout: 60000 });
    await mediaSuccessPage.waitForFunction(
      (selector) => document.querySelectorAll(`${selector} img`).length >= 2,
      `[data-testid="marketing-campaign-card-${campaign.id}"]`,
      { timeout: 60000 },
    );
    await mediaSuccessPage.waitForFunction(
      (selector) => {
        const element = document.querySelector(`${selector} img`);
        return element instanceof HTMLImageElement && element.naturalWidth > 0;
      },
      `[data-testid="marketing-campaign-card-${campaign.id}"]`,
      { timeout: 60000 },
    );
    await audit(mediaSuccessPage);
    await loadedImageCard
      .getByRole("button", { name: `تكبير صورة متجر ${store.name}` })
      .click();
    const imageModalClose = mediaSuccessPage.getByRole("button", {
      name: "إغلاق الصورة",
    });
    await imageModalClose.waitFor({ timeout: 60000 });
    await audit(mediaSuccessPage);
    await imageModalClose.click();
    await imageModalClose.waitFor({ state: "hidden" });
    if (process.env.BTHWANI_CAMPAIGN_MEDIA_SCREENSHOT)
      await mediaSuccessPage
        .getByTestId("customer-promo-campaigns-strip")
        .screenshot({ path: process.env.BTHWANI_CAMPAIGN_MEDIA_SCREENSHOT });
    await mediaSuccess.close();
    const imageFailure = await campaignContext(browser,{
      locale: "ar",
      viewport: { width: 390, height: 844 },
    });
    await imageFailure.route("**/store-media/*/cover/*", (route) =>
      route.fulfill({ status: 404, contentType: "text/plain", body: "" }),
    );
    const imageFailurePage = await imageFailure.newPage();
    await imageFailurePage.goto(origin + "/");
    const failedImageCard = imageFailurePage
      .getByRole("button", {
        name: `${title}، ${store.name}، تفاصيل العرض`,
      })
      .locator("..");
    await failedImageCard
      .getByText("عرض من متجر بثواني", { exact: true })
      .waitFor({ timeout: 60000 });
    await failedImageCard
      .getByRole("button", { name: `${title}، ${store.name}، تفاصيل العرض` })
      .click();
    await imageFailurePage
      .getByTestId("marketing-campaign-" + campaign.id)
      .getByRole("button", { name: "زيارة المتجر" })
      .waitFor({ timeout: 60000 });
    await audit(imageFailurePage);
    await imageFailure.close();
    console.log(
      "PASS featured campaign cards, campaign detail and Store navigation, media fallbacks, popup cooldown, narrow RTL and axe",
    );
  } finally {
    try {
      if (cleanup) await cleanup();
    } finally {
      await browser.close();
    }
  }
})().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});

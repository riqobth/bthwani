const { screenshotPath } = require('./browser-artifacts.cjs');
// Run after ./dev live up all --reservations-demo.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    path.join(process.cwd(), ".git/bthwani-browser-tools/node_modules/playwright-core"),
);

const state = process.env.BTHWANI_SYNTHETIC_STATE;
const axePath = process.env.BTHWANI_AXE_PATH;
const screenshotDirectory = process.env.BTHWANI_RESERVATION_SCREENSHOT_DIR;
const port = process.env.BTHWANI_PORT || "60279";
if (!state || !axePath || !/^\d+$/.test(port)) {
  throw new Error("Provide synthetic state, axe path and local port");
}

const offerTitle = "عرض اختبار الحجوزات في بيئة التطوير";
const offerPriceMinor = 2_800_000;
const customerName = "عميل اختبار الحجوزات الآلي";
const customerPhone = "+967711234567";
let stage = "login";
let customer;
let operator;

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

async function checkAxe(page, selector) {
  await page.addScriptTag({ path: axePath });
  const violations = await page.locator(selector).evaluate(async (element) =>
    (await window.axe.run(element, {
      runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"] },
    })).violations.map((violation) => violation.id),
  );
  assert.deepEqual(violations, []);
}

function adenDate(offsetDays) {
  const target = new Date(Date.now() + offsetDays * 86_400_000);
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Aden",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(target);
  const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  return `${values.year}-${values.month}-${values.day}`;
}

function addDays(value, amount) {
  const date = new Date(`${value}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + amount);
  return date.toISOString().slice(0, 10);
}

async function captureStep(page, name) {
  if (!screenshotDirectory) return;
  fs.mkdirSync(screenshotDirectory, { recursive: true });
  await page.screenshot({
    path: path.join(screenshotDirectory, name),
    fullPage: true,
  });
}

async function merchantReservations(merchant, storeId) {
  const response = await merchant.context.request.get(
    `${merchant.origin}/merchant/stores/${storeId}/reservations?after=0`,
  );
  assert.equal(response.status(), 200);
  return response.json();
}

async function openOperatorReservationAssignments(operator) {
  await operator.page.goto(operator.origin);
  const platformGroup = operator.page.getByRole("button", {
    name: "إدارة المنصة",
    exact: true,
  });
  if ((await platformGroup.getAttribute("aria-expanded")) !== "true")
    await platformGroup.click();
  await operator.page
    .getByRole("button", { name: "تصنيفات الصفحة الرئيسية", exact: true })
    .click();
  await operator.page
    .getByRole("tab", { name: "ربط تصنيفات الحجوزات", exact: true })
    .click();
}

async function setOperatorReservationEligibility(operator, storeName, enabled) {
  const assignmentRow = operator.page
    .getByRole("row")
    .filter({ hasText: storeName });
  await assignmentRow.waitFor({ timeout: 30_000 });
  await assignmentRow
    .getByRole("button", { name: "تغيير", exact: true })
    .click();
  const dialog = operator.page.getByRole("dialog").last();
  const categorySelect = dialog.getByRole("combobox");
  await categorySelect.click();
  if (enabled) {
    await categorySelect.fill("أماكن الإقامة التجريبية");
    await operator.page
      .getByRole("option", { name: "أماكن الإقامة التجريبية", exact: true })
      .waitFor({ state: "attached", timeout: 30_000 });
    await categorySelect.press("ArrowDown");
    await categorySelect.press("Enter");
  } else {
    await categorySelect.fill("");
    await operator.page
      .getByText("بدون تصنيف حجوزات", { exact: true })
      .last()
      .click();
  }
  await dialog
    .getByRole("button", { name: "حفظ الربط", exact: true })
    .click();
  await operator.page
    .getByText("تم حفظ تصنيف الحجوزات.", { exact: true })
    .waitFor({ timeout: 30_000 });
}

(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
  try {
    const merchant = await login(browser, "merchant", {
      width: 1440,
      height: 1000,
    });
    const storesResponse = await merchant.context.request.get(
      `${merchant.origin}/stores`,
    );
    assert.equal(storesResponse.status(), 200);
    const stores = await storesResponse.json();
    const store = stores.find((item) => item.name === "منتجع التسوق والإقامة التجريبي");
    assert.ok(store, "The combined reservations demo Store was not prepared");
    const bookingOnlyStore = stores.find((item) => item.name === "شاليه التجربة");
    assert.ok(bookingOnlyStore, "The booking-only chalet demo Store was not prepared");
    const shoppingOnlyStore = stores.find((item) => item.name === "مخبز التجربة");
    assert.ok(shoppingOnlyStore, "The shopping-only bakery demo Store was not prepared");

    stage = "Guest reservation category discovery and direct search";
    const guestContext = await browser.newContext({ locale: "ar", viewport: { width: 390, height: 844 } });
    const guestPage = await guestContext.newPage();
    await guestPage.goto(`http://customer.localhost:${port}/?reservations=1`);
    await guestPage.getByRole("button", { name: "الخدمات التجريبية للحجوزات", exact: true }).waitFor({ timeout: 30_000 });
    assert.equal(await guestPage.locator("html").getAttribute("dir"), "rtl");
    const parentCategory = guestPage.getByRole("button", { name: "الخدمات التجريبية للحجوزات", exact: true });
    await parentCategory.focus();
    await guestPage.keyboard.press("Enter");
    await guestPage.getByRole("button", { name: "أماكن الإقامة التجريبية", exact: true }).waitFor();
    await guestPage.getByRole("button", { name: "أماكن الإقامة التجريبية", exact: true }).click();
    const guestOffers = guestPage.locator('[data-testid^="customer-reservation-offer-"]');
    await guestOffers.first().waitFor();
    assert.ok(await guestOffers.count() >= 3, "A reservation child category must show its eligible demo offers");
    assert.equal(await guestPage.getByRole("heading", { name: "جلسة تصوير تجريبية", exact: true }).count(), 0);
    await checkAxe(guestPage, "body");
    assert.equal(await guestPage.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth), true, "RTL category rail must not overflow horizontally");
    await captureStep(guestPage, "customer-mobile-reservation-category.png");
    await guestPage.getByRole("button", { name: "مسح البحث والتصنيف", exact: true }).click();
    await guestPage.getByLabel("ابحث داخل عروض الحجوزات").fill("جلسة تصوير تجريبية");
    const searchButton = guestPage.getByRole("button", { name: "بحث", exact: true });
    await searchButton.focus();
    await guestPage.keyboard.press("Enter");
    await guestPage.getByRole("heading", { name: "جلسة تصوير تجريبية", exact: true }).waitFor();
    assert.equal(await guestOffers.count(), 1, "Direct reservation search must run without a category selection");
    assert.equal(await guestPage.getByRole("heading", { name: "إقامة تجريبية في شاليه صنعاء", exact: true }).count(), 0);
    await guestPage.setViewportSize({ width: 1280, height: 900 });
    assert.equal(await guestPage.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth), true, "Wide RTL Customer discovery must not overflow horizontally");
    await checkAxe(guestPage, "body");
    await captureStep(guestPage, "customer-guest-reservation-search.png");
    await guestPage.getByRole("button", { name: "عرض التفاصيل والحجز", exact: true }).click();
    await guestPage.getByRole("button", { name: "إرسال طلب الحجز", exact: true }).click();
    await guestPage.getByText("سجّل الدخول من إدارة الحساب لإرسال طلب الحجز.", { exact: true }).waitFor();
    await guestContext.close();

    let workspace = await merchantReservations(merchant, store.id);
    if (!workspace.eligible) {
      stage = "Operator enabling reservation eligibility";
      operator = await login(browser, "operator", {
        width: 1440,
        height: 1000,
      });
      await openOperatorReservationAssignments(operator);
      await setOperatorReservationEligibility(operator, store.name, true);
      workspace = await merchantReservations(merchant, store.id);
      assert.equal(workspace.eligible, true);
    }

    stage = "Merchant booking-only Store navigation";
    await merchant.page.goto(merchant.origin);
    const reservationWorkspacePattern =
      `**/merchant/stores/${bookingOnlyStore.id}/reservations**`;
    await merchant.page.route(reservationWorkspacePattern, async (route) => {
      await new Promise((resolve) => setTimeout(resolve, 750));
      try {
        await route.continue();
      } catch (error) {
        if (!/already handled/i.test(String(error))) throw error;
      }
    });
    await merchant.page
      .getByRole("button", { name: "تغيير المتجر" })
      .click();
    await merchant.page
      .getByTestId("merchant-header-menu")
      .getByRole("button", { name: bookingOnlyStore.name, exact: true })
      .click();
    await merchant.page
      .getByRole("status")
      .filter({ hasText: "جارٍ التحقق من أهلية الحجوزات لهذا المتجر…" })
      .waitFor({ timeout: 10_000 });
    await merchant.page
      .getByRole("button", { name: "العروض والحجوزات", exact: true })
      .waitFor({ timeout: 60_000 });
    await merchant.page.unroute(reservationWorkspacePattern);
    assert.equal(
      await merchant.page
        .getByRole("button", { name: "الطلبات", exact: true })
        .count(),
      0,
      "A booking-only Store must not show shopping Orders navigation",
    );
    assert.equal(
      await merchant.page
        .getByRole("button", { name: "المنتجات والمخزون", exact: true })
        .count(),
      0,
      "A booking-only Store must not show shopping Products and Inventory navigation",
    );

    stage = "Merchant Store selection and booking tools";
    await merchant.page
      .getByRole("button", { name: "تغيير المتجر" })
      .click();
    await merchant.page
      .getByTestId("merchant-header-menu")
      .getByRole("button", { name: store.name, exact: true })
      .click();
    await merchant.page
      .getByRole("button", { name: "العروض والحجوزات", exact: true })
      .click({ timeout: 60_000 });
    const merchantPanel = merchant.page.getByTestId(
      "merchant-reservations-workspace",
    );
    await merchantPanel.waitFor({ timeout: 60_000 });
    assert.equal(await merchant.page.locator("html").getAttribute("dir"), "rtl");
    await checkAxe(merchant.page, '[data-testid="merchant-reservations-workspace"]');

    stage = "Merchant offer recovery and price conversion";
    workspace = await merchantReservations(merchant, store.id);
    let offer = workspace.offers.find((item) => item.title === offerTitle);
    if (!offer) {
      await merchantPanel.getByLabel("اسم العرض").fill(offerTitle);
      await merchantPanel
        .getByLabel("وصف العرض")
        .fill("عرض محلي لقياس رحلة الطلب وموافقة التاجر.");
      await merchantPanel
        .getByLabel("الشروط")
        .fill("تتطلب الإقامة موافقة التاجر. لا يوجد دفع عند إرسال الطلب.");
      await merchantPanel
        .getByLabel("السعر لكل يوم بالريال اليمني")
        .fill("28000");
      await merchantPanel.getByLabel("السعة المتاحة لهذا العرض").fill("2");

      let firstPayload;
      let firstWrite = true;
      await merchant.page.route(
        `**/merchant/stores/${store.id}/reservation-offers`,
        async (route) => {
          if (route.request().method() !== "POST") return route.continue();
          const payload = route.request().postDataJSON();
          if (firstWrite) {
            firstWrite = false;
            firstPayload = payload;
            const committed = await route.fetch();
            assert.equal(committed.status(), 201);
            assert.equal((await committed.json()).unitPriceMinor, offerPriceMinor);
            return route.abort("failed");
          }
          assert.deepEqual(payload, firstPayload);
          return route.continue();
        },
      );
      await merchantPanel.getByRole("button", { name: "نشر العرض" }).click();
      await merchantPanel
        .getByText("لم نتأكد من نتيجة العملية. أعد محاولة العملية نفسها بأمان.")
        .waitFor({ timeout: 30_000 });
      await merchantPanel
        .getByRole("button", { name: "إعادة تأكيد العملية نفسها" })
        .click();
      await merchantPanel
        .getByText("نُشر العرض وأصبح ظاهرًا للعملاء.")
        .waitFor({ timeout: 30_000 });
      await merchant.page.unrouteAll({ behavior: "wait" });
      workspace = await merchantReservations(merchant, store.id);
      offer = workspace.offers.find((item) => item.title === offerTitle);
      assert.ok(offer, "The Merchant offer did not survive the retry");
    }
    assert.equal(offer.state, "published");
    assert.equal(offer.unitPriceMinor, offerPriceMinor);
    assert.equal(
      workspace.offers.filter((item) => item.title === offerTitle).length,
      1,
      "Retry must not create a duplicate offer",
    );

    stage = "Customer discovery and offer details";
    customer = await login(browser, "customer", {
      width: 390,
      height: 844,
    });
    let failCustomerReadOnce = true;
    await customer.page.route("**/me/reservations**", async (route) => {
      if (route.request().method() === "GET" && failCustomerReadOnce) {
        failCustomerReadOnce = false;
        return route.fulfill({
          status: 503,
          contentType: "application/json",
          body: '{"code":"unavailable"}',
        });
      }
      return route.continue();
    });
    await customer.page.goto(customer.origin);
    await customer.page
      .getByRole("button", { name: "تغيير الخدمة", exact: true })
      .waitFor({ timeout: 30_000 });
    await customer.page
      .getByRole("button", { name: "تغيير الخدمة", exact: true })
      .click();
    await customer.page
      .getByRole("button", { name: "العروض والحجوزات", exact: true })
      .click();
    await customer.page.waitForURL(/reservations=1/, { timeout: 30_000 });
    const offerCard = customer.page.getByTestId(
      `customer-reservation-offer-${offer.id}`,
    );
    await offerCard.waitFor({ timeout: 60_000 });
    await checkAxe(customer.page, `[data-testid="customer-reservation-offer-${offer.id}"]`);
    await customer.page
      .getByText("تعذر تحميل حجوزاتك. أعد المحاولة.", { exact: true })
      .waitFor({ timeout: 30_000 });
    assert.equal(
      await customer.page
        .getByText("لا توجد لديك حجوزات بعد.", { exact: true })
        .count(),
      0,
      "A failed private read must not be presented as an empty booking history",
    );
    assert.equal(
      await customer.page.getByText("جارٍ تحميل حجوزاتك…", { exact: true }).count(),
      0,
      "A failed private read must not remain presented as loading",
    );
    await captureStep(customer.page, "customer-private-read-failure.png");
    await customer.page
      .getByRole("button", { name: "تحديث العروض والحجوزات", exact: true })
      .click();
    await customer.page
      .getByText("تعذر تحميل حجوزاتك. أعد المحاولة.", { exact: true })
      .waitFor({ state: "hidden", timeout: 30_000 });
    await customer.page.unrouteAll({ behavior: "wait" });
    assert.equal(await customer.page.locator("html").getAttribute("dir"), "rtl");
    await offerCard
      .getByRole("button", { name: "عرض التفاصيل والحجز" })
      .click();
    await customer.page.getByText("شروط العرض", { exact: true }).waitFor();
    await customer.page
      .getByText("لا يتم تحصيل مبلغ عند إرسال الطلب.", { exact: false })
      .waitFor();
    await checkAxe(customer.page, "body");

    stage = "Customer request and exact retry";
    const startDate = adenDate(180);
    const endDate = addDays(startDate, 1);
    await customer.page.getByLabel("تاريخ الوصول").fill(startDate);
    await customer.page.getByLabel("تاريخ المغادرة").fill(endDate);
    await customer.page.getByLabel("عدد الوحدات").fill("1");
    await customer.page.getByLabel("اسم صاحب الطلب").fill(customerName);
    await customer.page.getByLabel("رقم الهاتف مع مفتاح الدولة").fill(customerPhone);
    await customer.page
      .getByRole("checkbox", {
        name: "أوافق على مشاركة رقم هاتفي مع التاجر بخصوص هذا الطلب.",
      })
      .click();

    const existingCustomerPage = await customer.context.request.get(
      `${customer.origin}/me/reservations?after=0`,
    );
    assert.equal(existingCustomerPage.status(), 200);
    const existingCustomerReservations = await existingCustomerPage.json();
    let reservation = existingCustomerReservations.items.find(
      (item) =>
        item.offerId === offer.id &&
        item.contactName === customerName &&
        item.state !== "cancelled",
    );
    if (!reservation || reservation.state === "cancelled") {
      let firstPayload;
      let firstWrite = true;
      await customer.page.route("**/me/reservations", async (route) => {
        if (route.request().method() !== "POST") return route.continue();
        const payload = route.request().postDataJSON();
        if (firstWrite) {
          firstWrite = false;
          firstPayload = payload;
          const committed = await route.fetch();
          assert.equal(committed.status(), 201);
          return route.abort("failed");
        }
        assert.deepEqual(payload, firstPayload);
        return route.continue();
      });
      await customer.page
        .getByRole("button", { name: "إرسال طلب الحجز" })
        .click();
      await customer.page
        .getByText("لم يصل تأكيد الإرسال. أعد المحاولة لإعادة إرسال الطلب نفسه بأمان.")
        .waitFor({ timeout: 30_000 });
      await customer.page
        .getByRole("button", { name: "إعادة المحاولة الآمنة" })
        .click();
      await customer.page
        .getByText("تم إرسال طلب الحجز إلى التاجر.", { exact: false })
        .waitFor({ timeout: 30_000 });
      await customer.page.unrouteAll({ behavior: "wait" });
      const customerPage = await customer.context.request.get(
        `${customer.origin}/me/reservations?after=0`,
      );
      assert.equal(customerPage.status(), 200);
      const matching = (await customerPage.json()).items.filter(
        (item) =>
          item.offerId === offer.id &&
          item.contactName === customerName &&
          item.state !== "cancelled",
      );
      assert.equal(matching.length, 1, "Retry must preserve one reservation");
      reservation = matching[0];
    }
    assert.equal(reservation.state, "requested");
    assert.equal(reservation.unitPriceMinor, offerPriceMinor);
    assert.equal(reservation.totalMinor, offerPriceMinor);

    stage = "Merchant approval and Customer readback";
    const merchantNotifsRes = await merchant.context.request.get(
      `${merchant.origin}/merchant/stores/${store.id}/reservation-notifications`,
    );
    assert.equal(merchantNotifsRes.status(), 200);
    const merchantNotifsText = await merchantNotifsRes.text();
    assert.ok(!merchantNotifsText.includes(customerPhone), "Reservation notifications must not expose customer phone");
    const merchantNotifs = JSON.parse(merchantNotifsText);
    assert.ok(
      merchantNotifs.items.some((item) => item.reservationId === reservation.id && item.kind === "requested"),
      "Merchant must receive a requested reservation notification",
    );
    const attentionRes = await merchant.context.request.get(
      `${merchant.origin}/merchant/stores/${store.id}/reservation-attention`,
    );
    assert.equal(attentionRes.status(), 200);
    assert.ok((await attentionRes.json()).pendingCount >= 1, "Pending attention count must include the new request");

    await merchant.page
      .getByRole("button", { name: "تحديث الحجوزات", exact: true })
      .click();
    const merchantReservation = merchant.page.getByTestId(
      `merchant-reservation-${reservation.id}`,
    );
    await merchantReservation.waitFor({ timeout: 30_000 });
    const firstReservation = merchant.page.locator(
      '[data-testid^="merchant-reservation-"]:not([data-testid^="merchant-reservation-offer-"])',
    ).first();
    assert.equal(
      await firstReservation.getAttribute("data-testid"),
      `merchant-reservation-${reservation.id}`,
      "New reservation requests must precede completed history",
    );
    await merchantReservation.scrollIntoViewIfNeeded();
    await captureStep(merchant.page, "merchant-reservation-requested.png");
    await merchantReservation
      .getByRole("button", { name: "تأكيد الحجز", exact: true })
      .click();
    await merchantReservation.getByText("مؤكد", { exact: true }).waitFor({
      timeout: 30_000,
    });
    const customerNotifsRes = await customer.context.request.get(
      `${customer.origin}/me/reservation-notifications`,
    );
    assert.equal(customerNotifsRes.status(), 200);
    const customerNotifsText = await customerNotifsRes.text();
    assert.ok(!customerNotifsText.includes(customerPhone), "Customer reservation notifications must not expose phone");
    const confirmedEvent = JSON.parse(customerNotifsText).items.find(
      (item) => item.reservationId === reservation.id && item.kind === "confirmed",
    );
    assert.ok(confirmedEvent, "Customer must receive a confirmed reservation notification");
    const markReadRes = await customer.context.request.post(
      `${customer.origin}/me/reservation-notifications/${confirmedEvent.id}/read`,
      { headers: { Origin: customer.origin, Referer: `${customer.origin}/` } },
    );
    assert.equal(markReadRes.status(), 200);
    assert.equal((await markReadRes.json()).read, true);
    await merchantReservation.scrollIntoViewIfNeeded();
    await captureStep(merchant.page, "merchant-reservation-confirmed.png");
    await customer.page.reload();
    const customerReservation = customer.page.getByTestId(
      `customer-reservation-${reservation.id}`,
    );
    await customerReservation.waitFor({ timeout: 30_000 });
    await customerReservation.getByText("مؤكد", { exact: true }).waitFor();
    const firstCustomerReservation = customer.page.locator(
      '[data-testid^="customer-reservation-"]:not([data-testid^="customer-reservation-offer-"])',
    ).first();
    assert.equal(
      await firstCustomerReservation.getAttribute("data-testid"),
      `customer-reservation-${reservation.id}`,
      "Active Customer bookings must precede cancelled history",
    );
    await checkAxe(customer.page, `[data-testid="customer-reservation-${reservation.id}"]`);
    await captureStep(customer.page, "customer-reservation-confirmed.png");

    stage = "Customer cancellation and Merchant contact expiry";
    await customerReservation
      .getByRole("button", { name: "إلغاء الحجز", exact: true })
      .click();
    await customerReservation
      .getByRole("button", { name: "تأكيد الإلغاء", exact: true })
      .click();
    await customerReservation.getByText("ملغي", { exact: true }).waitFor({
      timeout: 30_000,
    });
    await captureStep(customer.page, "customer-reservation-cancelled.png");
    const finalWorkspace = await merchantReservations(merchant, store.id);
    const finalReservation = finalWorkspace.reservations.find(
      (item) => item.id === reservation.id,
    );
    assert.equal(finalReservation.state, "cancelled");
    assert.equal(finalReservation.contactName, null);
    assert.equal(finalReservation.contactPhone, null);

    stage = "Concurrent confirmation race on capacity-1 chalet";
    const chaletOffersRes = await customer.context.request.get(
      `${customer.origin}/reservations/offers?after=0`,
    );
    assert.equal(chaletOffersRes.status(), 200);
    const chaletOffer = (await chaletOffersRes.json()).items.find(
      (item) => item.storeId === bookingOnlyStore.id && item.capacity === 1,
    );
    assert.ok(chaletOffer, "Capacity-1 booking-only chalet offer missing");
    const raceStart = adenDate(240);
    const raceEnd = addDays(raceStart, 1);
    const makeRaceReq = async () => {
      const id = require("node:crypto").randomUUID();
      const res = await customer.context.request.post(`${customer.origin}/me/reservations`, {
        headers: { Origin: customer.origin, Referer: `${customer.origin}/` },
        data: {
          requestId: id,
          offerId: chaletOffer.id,
          expectedOfferRevision: chaletOffer.revision,
          mode: chaletOffer.mode,
          startDate: raceStart,
          endDate: raceEnd,
          startLocal: null,
          quantity: 1,
          contactName: customerName,
          phone: customerPhone,
          contactConsentVersion: "reservation-contact-v1",
        },
      });
      assert.equal(res.status(), 201, "Race reservation request creation failed");
      return await res.json();
    };
    const [raceA, raceB] = [await makeRaceReq(), await makeRaceReq()];
    const confirmRace = (item) =>
      merchant.context.request.post(
        `${merchant.origin}/merchant/stores/${bookingOnlyStore.id}/reservations/${item.id}/decision`,
        {
          headers: { Origin: merchant.origin, Referer: `${merchant.origin}/` },
          data: {
            requestId: require("node:crypto").randomUUID(),
            expectedRevision: item.revision,
            action: "confirm",
            reason: "",
          },
        },
      );
    const [resA, resB] = await Promise.all([confirmRace(raceA), confirmRace(raceB)]);
    const raceStatuses = [resA.status(), resB.status()].sort((a, b) => a - b);
    assert.deepEqual(
      raceStatuses,
      [200, 409],
      `Concurrent confirms on capacity-1 offer must yield [200, 409], got ${JSON.stringify(raceStatuses)}`,
    );
    const winner = resA.status() === 200 ? await resA.json() : await resB.json();
    const loser = resA.status() === 200 ? raceB : raceA;
    await merchant.context.request.post(
      `${merchant.origin}/merchant/stores/${bookingOnlyStore.id}/reservations/${winner.id}/decision`,
      {
        headers: { Origin: merchant.origin, Referer: `${merchant.origin}/` },
        data: { requestId: require("node:crypto").randomUUID(), expectedRevision: winner.revision, action: "cancel", reason: "" },
      },
    );
    await merchant.context.request.post(
      `${merchant.origin}/merchant/stores/${bookingOnlyStore.id}/reservations/${loser.id}/decision`,
      {
        headers: { Origin: merchant.origin, Referer: `${merchant.origin}/` },
        data: { requestId: require("node:crypto").randomUUID(), expectedRevision: loser.revision, action: "decline", reason: "تعارض في الموعد" },
      },
    );

    stage = "Operator reservation eligibility and Customer discovery";
    if (!operator)
      operator = await login(browser, "operator", {
        width: 1440,
        height: 1000,
      });
    await openOperatorReservationAssignments(operator);
    await setOperatorReservationEligibility(operator, store.name, false);
    workspace = await merchantReservations(merchant, store.id);
    assert.equal(workspace.eligible, false);
    assert.equal(workspace.categoryId, null);
    await merchant.page.reload();
    await merchant.page
      .getByRole("button", { name: "تغيير المتجر" })
      .waitFor({ timeout: 30_000 });
    await merchant.page
      .getByRole("button", { name: "تغيير المتجر" })
      .click();
    await merchant.page
      .getByTestId("merchant-header-menu")
      .getByRole("button", { name: store.name, exact: true })
      .click();
    await merchant.page
      .getByRole("button", { name: "العروض والحجوزات", exact: true })
      .click({ timeout: 30_000 });
    await merchant.page
      .getByText(
        "استقبال طلبات الحجز الجديدة متوقف حاليًا لهذا المتجر. تبقى السجلات السابقة متاحة للمتابعة والرفض أو الإلغاء عند الحاجة.",
        { exact: true },
      )
      .waitFor({ timeout: 30_000 });
    assert.equal(
      await merchant.page
        .getByText("إضافة عرض", { exact: true })
        .count(),
      0,
      "An ineligible Store must hide the offer creation form while keeping history readable",
    );
    await merchant.page
      .getByRole("button", { name: "تغيير المتجر" })
      .click();
    await merchant.page
      .getByTestId("merchant-header-menu")
      .getByRole("button", { name: shoppingOnlyStore.name, exact: true })
      .click();
    await merchant.page
      .getByRole("button", { name: "المنتجات والمخزون", exact: true })
      .waitFor({ timeout: 30_000 });
    assert.equal(
      await merchant.page
        .getByRole("button", { name: "العروض والحجوزات", exact: true })
        .count(),
      0,
      "A shopping-only Store without booking history must not show Merchant booking tools",
    );
    let publicOffers = await customer.context.request.get(
      `${customer.origin}/reservations/offers?after=0`,
    );
    assert.equal(publicOffers.status(), 200);
    assert.ok(
      !(await publicOffers.json()).items.some((item) => item.id === offer.id),
      "An ineligible Store must disappear from Customer discovery",
    );

    await setOperatorReservationEligibility(operator, store.name, true);
    workspace = await merchantReservations(merchant, store.id);
    assert.equal(workspace.eligible, true);
    publicOffers = await customer.context.request.get(
      `${customer.origin}/reservations/offers?after=0`,
    );
    assert.equal(publicOffers.status(), 200);
    assert.ok((await publicOffers.json()).items.some((item) => item.id === offer.id));

    stage = "Customer landscape navigation does not cover reservations";
    await customer.page.setViewportSize({ width: 844, height: 390 });
    await customer.page.goto(`${customer.origin}/?reservations=1`);
    await customer.page
      .getByTestId(`customer-reservation-offer-${offer.id}`)
      .waitFor({ timeout: 30_000 });
    const landscapeLayout = await customer.page.evaluate(() => {
      const scroll = [...document.querySelectorAll("*")].find((element) => {
        const style = getComputedStyle(element);
        return style.overflowY === "auto" && element.scrollHeight > element.clientHeight + 40;
      });
      const homeButton = [...document.querySelectorAll('[aria-label="الرئيسية"]')][0];
      let navigation = homeButton;
      for (let element = homeButton; element; element = element.parentElement) {
        const rect = element.getBoundingClientRect();
        if (rect.width >= window.innerWidth * 0.8 && rect.height >= 60 && rect.height <= 90) {
          navigation = element;
          break;
        }
      }
      return {
        scrollBottom: scroll?.getBoundingClientRect().bottom ?? Number.NaN,
        navigationTop: navigation?.getBoundingClientRect().top ?? Number.NaN,
      };
    });
    assert.ok(
      Number.isFinite(landscapeLayout.scrollBottom) &&
        Number.isFinite(landscapeLayout.navigationTop) &&
        landscapeLayout.navigationTop >= landscapeLayout.scrollBottom - 1,
      `Landscape navigation must not overlay the scrollable booking page: ${JSON.stringify(landscapeLayout)}`,
    );
    await captureStep(customer.page, "customer-landscape-reservations.png");

    const screenshot =
      process.env.BTHWANI_RESERVATION_SCREENSHOT ||
      screenshotPath('bthwani-reservations-customer.png');
    await customer.page.screenshot({ path: screenshot, fullPage: true });
    console.log(
      "PASS Merchant offer recovery, Customer request/approval/cancellation, Operator eligibility, discovery, RTL and axe",
    );
    console.log(`Screenshot saved outside the repository at ${screenshot}`);
  } catch (error) {
    console.error(`Failed at ${stage}: ${error.message}`);
    if (stage.startsWith("Customer")) {
      console.error(`Customer URL: ${customer?.page.url() ?? "not opened"}`);
      if (customer) {
        console.error(
          `Customer page text: ${(await customer.page.locator("body").innerText().catch(() => "<unavailable>")).slice(0, 6000)}`,
        );
        await customer.page.screenshot({ path: screenshotPath('bthwani-reservations-failure.png') }).catch(() => {});
      }
    }
    if (stage.startsWith("Operator")) {
      console.error(`Operator URL: ${operator?.page.url() ?? "not opened"}`);
      if (operator)
        console.error(
          `Operator page text: ${(await operator.page.locator("body").innerText().catch(() => "<unavailable>")).slice(0, 5000)}`,
        );
      await operator?.page.screenshot({ path: screenshotPath('bthwani-reservations-operator-failure.png') }).catch(() => {});
    }
    throw error;
  } finally {
    await browser.close();
  }
})().catch(() => {
  process.exitCode = 1;
});

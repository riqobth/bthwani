// Local synthetic Store media publication. Supply origins and credentials on stdin.
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { deflateSync } = require("node:zlib");
const { launchBrowser } = require("../_shared/browser-launch.cjs");
const { openMerchantSettings } = require("../_shared/merchant-navigation.cjs");
const { openOperatorSection } = require("../_shared/operator-navigation.cjs");
const { serveFixtureRole } = require("../_shared/fixture-role-bundle.cjs");
const { BrowserCoverage } = require("../_shared/browser-coverage.cjs");

function png() {
  const crc32 = (bytes) => {
    let crc = 0xffffffff;
    for (const b of bytes) {
      crc ^= b;
      for (let i = 0; i < 8; i++)
        crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
    }
    return (crc ^ 0xffffffff) >>> 0;
  };
  const chunk = (type, data) => {
    const tag = Buffer.from(type),
      len = Buffer.alloc(4),
      crc = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    crc.writeUInt32BE(crc32(Buffer.concat([tag, data])));
    return Buffer.concat([len, tag, data, crc]);
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(16, 0);
  header.writeUInt32BE(16, 4);
  header[8] = 8;
  header[9] = 2;
  const pixels = Buffer.alloc(16 * (1 + 16 * 3), 0x72);
  for (let row = 0; row < 16; row++) pixels[row * (1 + 16 * 3)] = 0;
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(pixels)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}
async function run() {
  const input = JSON.parse(readFileSync(0, "utf8"));
  const fixture = process.argv[2] === "--fixture";
  const [
    merchantOrigin,
    operatorOrigin,
    customerOrigin,
    merchantLogin,
    operatorLogin,
    id,
    name,
  ] = fixture
    ? [input[0], input[0], input[0], input[1], input[2], input[3], input[4]]
    : input;
  for (const origin of [merchantOrigin, operatorOrigin, customerOrigin])
    assert.match(
      origin,
      fixture
        ? /^http:\/\/127\.0\.0\.1:[0-9]+$/
        : /^http:\/\/(merchant|operator|customer)\.localhost:[0-9]+$/,
    );
  const coverage = new BrowserCoverage();
  const browser = await launchBrowser();
  try {
    const merchant = await browser.newPage({
      viewport: { width: 1100, height: 850 },
    });
    if (fixture) {
      await serveFixtureRole(merchant, merchantOrigin, "merchant");
      await coverage.start(merchant, "merchant", merchantOrigin);
    }
    await merchant.goto(merchantOrigin);
    await merchant
      .getByLabel("البريد الإلكتروني", { exact: true })
      .fill(merchantLogin[0]);
    await merchant
      .getByLabel("كلمة المرور", { exact: true })
      .fill(merchantLogin[1]);
    await merchant.getByText("دخول", { exact: true }).click();
    await openMerchantSettings(merchant, "مظهر المتجر", name);
    const endpoint = `${merchantOrigin}/stores/${id}/media`;
    const initial = await merchant.request.get(endpoint);
    assert.equal(initial.status(), 200);
    const state = await initial.json();
    assert.equal(
      state.revision,
      "0",
      "Use a fresh synthetic Store media fixture",
    );
    const response = () =>
      merchant.waitForResponse(
        (r) => r.url() === endpoint && r.request().method() === "POST",
      );
    const chooser = merchant.waitForEvent("filechooser");
    await merchant
      .getByRole("button", { name: "اختيار صورة", exact: true })
      .click();
    await (await chooser).setFiles({
      name: "fixture.png",
      mimeType: "image/png",
      buffer: png(),
    });
    await merchant
      .getByLabel("وصف الصورة لقراء الشاشة")
      .fill("شعار اختبار المتجر");
    await merchant
      .getByLabel("مرجع حق الاستخدام")
      .fill("Synthetic browser fixture");
    await merchant
      .getByRole("button", { name: "أؤكد حق استخدام هذه الصورة وفق المرجع" })
      .click();
    let pending = response();
    await merchant
      .getByRole("button", { name: "حفظ الصورة في المسودة", exact: true })
      .click();
    let r = await pending;
    assert.equal(r.status(), 200);
    const digest = (await r.json()).draft.logo.digest;
    const publicImage = `${customerOrigin}/store-media/${id}/logo/${digest}`;
    assert.equal(
      (await merchant.request.get(publicImage)).status(),
      404,
      "draft must remain private",
    );
    await merchant.getByRole("button", { name: "الغلاف", exact: true }).click();
    const coverChooser = merchant.waitForEvent("filechooser");
    await merchant
      .getByRole("button", { name: "اختيار صورة", exact: true })
      .click();
    await (await coverChooser).setFiles({
      name: "cover.png",
      mimeType: "image/png",
      buffer: png(),
    });
    await merchant
      .getByLabel("وصف الصورة لقراء الشاشة")
      .fill("غلاف اختبار المتجر");
    await merchant
      .getByLabel("مرجع حق الاستخدام")
      .fill("Synthetic cover fixture");
    await merchant
      .getByRole("button", { name: "أؤكد حق استخدام هذه الصورة وفق المرجع" })
      .click();
    // The server commits, but the browser does not receive the response.
    await merchant.route(
      endpoint,
      async (route) => {
        await route.fetch();
        await route.abort("failed");
      },
      { times: 1 },
    );
    await merchant
      .getByRole("button", { name: "حفظ الصورة في المسودة", exact: true })
      .click();
    await merchant.getByText(/تعذر تأكيد العملية/).waitFor();
    await merchant
      .getByRole("button", { name: "إعادة تحميل الصور", exact: true })
      .click();
    await merchant.getByText(/الصورة المحفوظة حاليًا/).waitFor();
    assert.equal(
      await merchant.getByLabel("وصف الصورة لقراء الشاشة").inputValue(),
      "غلاف اختبار المتجر",
    );
    await merchant
      .getByRole("button", { name: "إلغاء الاختيار", exact: true })
      .click();
    const coverState = await (await merchant.request.get(endpoint)).json();
    const coverImage = `${customerOrigin}/store-media/${id}/cover/${coverState.draft.cover.digest}`;
    assert.equal((await merchant.request.get(coverImage)).status(), 404);
    pending = response();
    await merchant
      .getByRole("button", { name: "إرسال الصور للمراجعة", exact: true })
      .click();
    assert.equal((await pending).status(), 200);
    const operator = await browser.newPage({
      viewport: { width: 1200, height: 850 },
    });
    if (fixture) {
      await serveFixtureRole(operator, operatorOrigin, "operator");
      await coverage.start(operator, "operator", operatorOrigin);
    }
    await operator.goto(operatorOrigin);
    await operator
      .getByLabel("البريد الإلكتروني", { exact: true })
      .fill(operatorLogin[0]);
    await operator
      .getByLabel("كلمة المرور", { exact: true })
      .fill(operatorLogin[1]);
    await operator.getByRole("button", { name: "دخول", exact: true }).click();
    await openOperatorSection(operator, "اعتماد المتاجر");
    await operator.getByLabel("البحث في قائمة مراجعة المتاجر").fill(String(id));
    await operator
      .getByRole("button", { name: `مراجعة مظهر المتجر #${id}`, exact: true })
      .click();
    const dialog = operator.getByRole("dialog");
    await dialog
      .getByText("الحالة قيد المراجعة", { exact: true })
      .last()
      .waitFor();
    await dialog
      .getByText("مرجع حق الاستخدام Synthetic cover fixture", { exact: true })
      .waitFor();
    await dialog
      .getByRole("button", { name: "نشر الصور المراجعة", exact: true })
      .click();
    await operator
      .getByText("نشر الصور والوصف وحقوق الاستخدام التي تمت مراجعتها؟", {
        exact: true,
      })
      .waitFor();
    const operatorEndpoint = `${operatorOrigin}/operator/stores/${id}/media`;
    const published = operator.waitForResponse(
      (response) =>
        response.url() === operatorEndpoint &&
        response.request().method() === "POST",
    );
    await operator
      .locator(".ant-popconfirm:visible .ant-btn-primary")
      .last()
      .click();
    const publication = await (await published).json();
    await dialog.getByText("الحالة منشور", { exact: true }).last().waitFor();
    const image = await merchant.request.get(publicImage);
    assert.equal(image.status(), 200);
    assert.match(image.headers()["content-type"], /^image\/png/);
    assert.equal((await merchant.request.get(coverImage)).status(), 200);
    const customer = await browser.newPage({
      viewport: { width: 390, height: 844 },
    });
    if (fixture) {
      await serveFixtureRole(customer, customerOrigin, "customer");
      await coverage.start(customer, "customer", customerOrigin);
    }
    await customer.goto(`${customerOrigin}/store/${id}`);
    await customer.getByText(name, { exact: true }).first().waitFor();
    await customer.getByRole("img", { name: "شعار اختبار المتجر" }).waitFor();
    await customer
      .getByRole("button", { name: "كل المنتجات", exact: true })
      .waitFor();
    if (process.env.BTHWANI_STORE_MEDIA_PREVIEW)
      await customer.screenshot({
        path: process.env.BTHWANI_STORE_MEDIA_PREVIEW,
      });
    await merchant
      .getByRole("button", { name: "إزالة الصورة من المسودة", exact: true })
      .click();
    pending = response();
    await merchant
      .getByRole("button", {
        name: "تأكيد إزالة الصورة من المسودة",
        exact: true,
      })
      .click();
    assert.equal(
      (await pending).status(),
      409,
      "stale Merchant revision must be rejected",
    );
    await merchant.getByText(/تغيرت المسودة/).waitFor();
    await merchant
      .getByRole("button", { name: "إعادة تحميل الصور", exact: true })
      .click();
    await merchant
      .getByRole("button", { name: "إزالة الصورة من المسودة", exact: true })
      .click();
    pending = response();
    await merchant
      .getByRole("button", {
        name: "تأكيد إزالة الصورة من المسودة",
        exact: true,
      })
      .click();
    assert.equal((await pending).status(), 200);
    await merchant.getByRole("button", { name: "الشعار", exact: true }).click();
    await merchant
      .getByRole("button", { name: "إزالة الصورة من المسودة", exact: true })
      .click();
    pending = response();
    await merchant
      .getByRole("button", {
        name: "تأكيد إزالة الصورة من المسودة",
        exact: true,
      })
      .click();
    assert.equal((await pending).status(), 200);
    pending = response();
    await merchant
      .getByRole("button", { name: "إرسال الصور للمراجعة", exact: true })
      .click();
    assert.equal((await pending).status(), 200);
    if (fixture) {
      await coverage.checkpoint(operator);
      await coverage.start(operator, "operator", operatorOrigin);
    }
    await operator.reload();
    await openOperatorSection(operator, "اعتماد المتاجر");
    await operator.getByLabel("البحث في قائمة مراجعة المتاجر").fill(String(id));
    await operator
      .getByRole("button", { name: `مراجعة مظهر المتجر #${id}`, exact: true })
      .click();
    await dialog
      .getByText("الحالة قيد المراجعة", { exact: true })
      .last()
      .waitFor();
    await dialog
      .getByRole("button", { name: "نشر الصور المراجعة", exact: true })
      .click();
    await operator
      .getByText("نشر الصور والوصف وحقوق الاستخدام التي تمت مراجعتها؟", {
        exact: true,
      })
      .waitFor();
    await operator
      .locator(".ant-popconfirm:visible .ant-btn-primary")
      .last()
      .click();
    await dialog.getByText("الحالة منشور", { exact: true }).last().waitFor();
    assert.equal(
      (await merchant.request.get(publicImage)).status(),
      404,
      "withdrawn image must be unavailable",
    );
    assert.equal((await merchant.request.get(coverImage)).status(), 404);
    await dialog.getByLabel("إصدار الصور السابق").click();
    await operator
      .getByText(`إصدار ${publication.publishedRevision}`, { exact: true })
      .click();
    await dialog
      .getByText(`معاينة الإصدار ${publication.publishedRevision}`, {
        exact: true,
      })
      .waitFor();
    await dialog
      .getByText("مرجع حق الاستخدام Synthetic cover fixture", { exact: true })
      .waitFor();
    const restoreMedia = dialog
      .getByRole("button", { name: "استرجاع الإصدار", exact: true })
      .and(operator.locator("button:enabled"));
    assert.equal(await restoreMedia.count(), 1);
    await restoreMedia.click();
    await operator
      .getByText("استعادة هذا الإصدار ونشره؟", { exact: true })
      .waitFor();
    await operator
      .locator(".ant-popconfirm:visible .ant-btn-primary")
      .last()
      .click();
    await dialog.getByText("الحالة منشور", { exact: true }).last().waitFor();
    assert.equal((await merchant.request.get(coverImage)).status(), 200);
    console.log(
      "PASS private logo and cover, lost response readback, conflict, review, withdrawal and historical restoration",
    );
  } finally {
    try {
      await coverage.finishAll();
    } finally {
      await browser.close();
    }
  }
}
run().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});

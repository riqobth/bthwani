import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, next) {
    try {
      return next(specifier, context);
    } catch (error) {
      if (specifier.startsWith(".") && !/\.[a-z]+$/i.test(specifier)) {
        return next(`${specifier}.ts`, context);
      }
      throw error;
    }
  },
});

const { catalogExportChunks } = await import("../catalog/imports/catalog-export.ts");
const { orderExportChunks } = await import("./order-export.ts");

test("catalogExportChunks supports column selection and rejects invalid columns", () => {
  const items = [
    {
      title: "قهوة يمنية",
      unit: "كجم",
      priceMinor: 2500,
      currency: "YER",
      stockQty: 12,
      available: true,
    },
  ];
  const [csv] = catalogExportChunks(items, undefined, ["title", "priceMinor", "currency"]);
  assert.ok(csv?.startsWith("\uFEFFtitle,priceMinor,currency\r\n"));
  assert.ok(csv?.includes('"قهوة يمنية",2500,YER'));
  assert.ok(!csv?.includes("stockQty"));

  assert.throws(() => catalogExportChunks(items, undefined, []));
  assert.throws(() =>
    catalogExportChunks(items, undefined, ["title", "title"]),
  );
  assert.throws(() =>
    catalogExportChunks(
      [{ ...items[0], title: "=SUM(A1:A2)" }],
      undefined,
      ["title"],
    ),
  );
});

test("orderExportChunks supports column selection and excludes customer contact PII", () => {
  const orderWithInjectedPii = {
    id: 42,
    status: "completed",
    handoverMethod: "bthwani",
    deliveryStatus: "delivered",
    deliverySource: "bthwani",
    totalMinor: 5000,
    currency: "YER",
    items: [{ itemId: 1, quantity: 2 }],
    customerPhone: "+967777000111",
    customerEmail: "secret@example.invalid",
    deliveryAddress: "Secret Street 99",
    recipientPhone: "+967777222333",
  };

  const [csv] = orderExportChunks(
    [orderWithInjectedPii],
    ["id", "status", "totalMinor", "currency", "itemCount"],
  );
  assert.ok(csv?.startsWith("\uFEFFid,status,totalMinor,currency,itemCount\r\n"));
  assert.ok(csv?.includes('42,"completed",5000,YER,1'));
  assert.ok(!csv?.includes("+967777000111"));
  assert.ok(!csv?.includes("secret@example.invalid"));
  assert.ok(!csv?.includes("Secret Street 99"));
  assert.ok(!csv?.includes("+967777222333"));

  assert.throws(() => orderExportChunks([orderWithInjectedPii], []));
  assert.throws(() =>
    orderExportChunks([orderWithInjectedPii], ["customerPhone"]),
  );
});

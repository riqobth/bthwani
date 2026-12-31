import assert from "node:assert/strict";
import test from "node:test";
import { classifiedContactTarget } from "./classified-contact-target.ts";

test("opens a seller-selected phone method with the canonical number", () => {
  assert.equal(
    classifiedContactTarget("phone", "+967 777-123-456"),
    "tel:+967777123456",
  );
});

test("opens a seller-selected SMS method with the same number", () => {
  assert.equal(
    classifiedContactTarget("sms", "+967777123456"),
    "sms:+967777123456",
  );
});

test("opens WhatsApp with the seller's international number", () => {
  assert.equal(
    classifiedContactTarget("whatsapp", "+967777123456"),
    "https://wa.me/967777123456",
  );
});

test("does not build a contact target for invalid methods or numbers", () => {
  assert.equal(classifiedContactTarget("chat", "+967777123456"), null);
  assert.equal(classifiedContactTarget("phone", "777123456"), null);
  assert.equal(classifiedContactTarget("whatsapp", "+000777123456"), null);
  assert.equal(classifiedContactTarget("sms", "+967123"), null);
});

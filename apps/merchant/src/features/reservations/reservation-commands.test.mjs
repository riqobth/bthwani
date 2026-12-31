import assert from "node:assert/strict";
import test from "node:test";
import { parseMoneyInput } from "../../../../../packages/api-client/src/domains/finance/money-display.ts";
import { isMerchantReservationCommand } from "./reservation-commands.ts";

const requestId = "a7ed51bb-a430-43d8-9540-235554b2e196";
const offer = {
  requestId,
  title: "إقامة تجريبية",
  description: "",
  terms: "يتطلب الحجز موافقة التاجر",
  categoryId: 3,
  mode: "date_range",
  appointmentDurationMinutes: null,
  priceUnit: "day",
  unitPriceMinor: 4_500_000,
  currency: "YER",
  capacity: 2,
  state: "published",
};

test("recovers a complete stored offer command and rejects changed command data", () => {
  const command = { kind: "create_offer", input: offer };
  assert.equal(isMerchantReservationCommand(command), true);
  assert.equal(
    isMerchantReservationCommand({
      ...command,
      input: { ...offer, unitPriceMinor: Number.MAX_SAFE_INTEGER + 1 },
    }),
    false,
  );
  assert.equal(
    isMerchantReservationCommand({
      ...command,
      input: { ...offer, requestId: "00000000-0000-0000-0000-000000000000" },
    }),
    false,
  );
});

test("accepts each supported Merchant command with its exact identities", () => {
  const update = {
    ...offer,
    expectedRevision: "2",
    state: "paused",
  };
  const start = "2027-03-01T09:00:00Z";
  const end = "2027-03-01T10:00:00Z";
  const commands = [
    { kind: "update_offer", offerId: 7, input: update },
    {
      kind: "create_block",
      offerId: 7,
      input: {
        requestId,
        startsAtUtc: start,
        endsAtUtc: end,
        quantity: 1,
        expectedAvailabilityRevision: "4",
      },
    },
    {
      kind: "remove_block",
      offerId: 7,
      blockId: 8,
      input: {
        requestId,
        expectedRevision: "3",
        expectedAvailabilityRevision: "4",
      },
    },
    {
      kind: "decision",
      reservationId: 9,
      input: {
        requestId,
        expectedRevision: "1",
        action: "confirm",
        reason: "",
      },
    },
  ];
  for (const command of commands)
    assert.equal(isMerchantReservationCommand(command), true, command.kind);
  assert.equal(
    isMerchantReservationCommand({
      ...commands[3],
      input: { ...commands[3].input, reason: null },
    }),
    false,
  );
  assert.equal(
    isMerchantReservationCommand({
      ...commands[1],
      input: { ...commands[1].input, endsAtUtc: start },
    }),
    false,
  );
});

test("Merchant price input in YER becomes the existing currency minor units", () => {
  assert.equal(parseMoneyInput("45000", "YER"), 4_500_000);
  assert.equal(parseMoneyInput("28000.50", "YER"), 2_800_050);
  assert.equal(parseMoneyInput("45000", "USD"), 4_500_000);
  assert.equal(parseMoneyInput("28.005", "YER"), null);
});

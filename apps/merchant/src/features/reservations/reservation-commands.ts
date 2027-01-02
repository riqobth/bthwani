import type {
  CreateReservationBlockInput,
  CreateReservationOfferInput,
  RemoveReservationBlockInput,
  ReservationTransitionInput,
  UpdateReservationOfferInput,
} from "@bthwani/api-client";

export type MerchantReservationCommand =
  | { kind: "create_offer"; input: CreateReservationOfferInput }
  | {
      kind: "update_offer";
      offerId: number;
      input: UpdateReservationOfferInput;
    }
  | {
      kind: "create_block";
      offerId: number;
      input: CreateReservationBlockInput;
    }
  | {
      kind: "remove_block";
      offerId: number;
      blockId: number;
      input: RemoveReservationBlockInput;
    }
  | {
      kind: "decision";
      reservationId: number;
      input: ReservationTransitionInput;
    };

const record = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const exactKeys = (value: Record<string, unknown>, keys: string[]) =>
  Object.keys(value).length === keys.length &&
  keys.every((key) => Object.hasOwn(value, key));
const positiveId = (value: unknown): value is number =>
  Number.isSafeInteger(value) && Number(value) > 0;
const revision = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[1-9][0-9]{0,18}$/.test(value) &&
  BigInt(value) <= 9_223_372_036_854_775_807n;
const cleanText = (value: unknown, max: number, required: boolean) =>
  typeof value === "string" &&
  (!required || value.trim().length > 0) &&
  value.trim() === value &&
  Array.from(value).length <= max &&
  !/[\p{Cc}\uFFFD]/u.test(value);
const capacity = (value: unknown) =>
  Number.isSafeInteger(value) && Number(value) >= 1 && Number(value) <= 1_000_000;
const nonNilUuid = (value: unknown) =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
    value,
  ) &&
  value !== "00000000-0000-0000-0000-000000000000";
const isoUtc = (value: unknown): value is string =>
  typeof value === "string" &&
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(value) &&
  Number.isFinite(Date.parse(value)) &&
  new Date(value).toISOString().replace(/\.\d{3}Z$/, "Z") === value;

function validOfferInput(
  value: unknown,
  update: boolean,
): value is CreateReservationOfferInput | UpdateReservationOfferInput {
  if (!record(value)) return false;
  const keys = [
    "requestId",
    ...(update ? ["expectedRevision"] : []),
    "title",
    "description",
    "terms",
    "categoryId",
    "mode",
    "appointmentDurationMinutes",
    "priceUnit",
    "unitPriceMinor",
    "currency",
    "capacity",
    "state",
  ];
  if (
    !exactKeys(value, keys) ||
    !nonNilUuid(value.requestId) ||
    (update && !revision(value.expectedRevision)) ||
    !cleanText(value.title, 120, true) ||
    !cleanText(value.description, 5000, false) ||
    !cleanText(value.terms, 5000, true) ||
    !positiveId(value.categoryId) ||
    !Number.isSafeInteger(value.unitPriceMinor) ||
    Number(value.unitPriceMinor) < 0 ||
    value.currency !== "YER" ||
    !capacity(value.capacity) ||
    !["draft", "published", "paused"].includes(String(value.state))
  )
    return false;
  if (value.mode === "date_range")
    return value.appointmentDurationMinutes === null && value.priceUnit === "day";
  return (
    value.mode === "appointment" &&
    Number.isSafeInteger(value.appointmentDurationMinutes) &&
    Number(value.appointmentDurationMinutes) >= 1 &&
    Number(value.appointmentDurationMinutes) <= 1440 &&
    (value.priceUnit === "hour" || value.priceUnit === "booking") &&
    (value.priceUnit !== "hour" || Number(value.appointmentDurationMinutes) % 60 === 0)
  );
}

export function isMerchantReservationCommand(
  value: unknown,
): value is MerchantReservationCommand {
  if (!record(value) || !record(value.input)) return false;
  switch (value.kind) {
    case "create_offer":
      return exactKeys(value, ["kind", "input"]) && validOfferInput(value.input, false);
    case "update_offer":
      return (
        exactKeys(value, ["kind", "offerId", "input"]) &&
        positiveId(value.offerId) &&
        validOfferInput(value.input, true)
      );
    case "create_block": {
      const input = value.input;
      return (
        exactKeys(value, ["kind", "offerId", "input"]) &&
        positiveId(value.offerId) &&
        exactKeys(input, [
          "requestId",
          "startsAtUtc",
          "endsAtUtc",
          "quantity",
          "expectedAvailabilityRevision",
        ]) &&
        nonNilUuid(input.requestId) &&
        isoUtc(input.startsAtUtc) &&
        isoUtc(input.endsAtUtc) &&
        Date.parse(input.endsAtUtc) > Date.parse(input.startsAtUtc) &&
        capacity(input.quantity) &&
        revision(input.expectedAvailabilityRevision)
      );
    }
    case "remove_block":
      return (
        exactKeys(value, ["kind", "offerId", "blockId", "input"]) &&
        positiveId(value.offerId) &&
        positiveId(value.blockId) &&
        exactKeys(value.input, [
          "requestId",
          "expectedRevision",
          "expectedAvailabilityRevision",
        ]) &&
        nonNilUuid(value.input.requestId) &&
        revision(value.input.expectedRevision) &&
        revision(value.input.expectedAvailabilityRevision)
      );
    case "decision":
      return (
        exactKeys(value, ["kind", "reservationId", "input"]) &&
        positiveId(value.reservationId) &&
        exactKeys(value.input, [
          "requestId",
          "expectedRevision",
          "action",
          "reason",
        ]) &&
        nonNilUuid(value.input.requestId) &&
        revision(value.input.expectedRevision) &&
        ["confirm", "decline", "cancel"].includes(String(value.input.action)) &&
        typeof value.input.reason === "string" &&
        cleanText(value.input.reason, 500, false) &&
        (value.input.action !== "decline" || value.input.reason.length > 0)
      );
    default:
      return false;
  }
}

import type { UpdateCatalogItemInput } from "@bthwani/api-client";

export type StaffCatalogCommand = {
  requestId: string;
  input: UpdateCatalogItemInput;
};
export function validStaffCatalogCommand(
  value: unknown,
): value is StaffCatalogCommand {
  if (!value || typeof value !== "object") return false;
  const v = value as Partial<StaffCatalogCommand>,
    i = v.input;
  return (
    Object.keys(v).length === 2 &&
    typeof v.requestId === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(
      v.requestId,
    ) &&
    !!i &&
    Object.keys(i).length === 4 &&
    Number.isSafeInteger(i.priceMinor) &&
    i.priceMinor > 0 &&
    typeof i.currency === "string" &&
    /^[A-Z]{3}$/.test(i.currency) &&
    typeof i.available === "boolean" &&
    typeof i.revision === "string" &&
    /^[1-9][0-9]{0,18}$/.test(i.revision)
  );
}

export function observedCatalogOutcome(
  item: {
    revision: string;
    priceMinor: number;
    currency: string;
    available: boolean;
  },
  input: UpdateCatalogItemInput,
) {
  if (item.revision === input.revision) return "unchanged";
  return item.priceMinor === input.priceMinor &&
    item.currency === input.currency &&
    item.available === input.available
    ? "matches"
    : "changed";
}

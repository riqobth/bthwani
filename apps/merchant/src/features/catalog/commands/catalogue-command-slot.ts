import {
  isNonNilUuid,
  normalizeGTIN,
  validDraftText,
  validProductContent,
  validCatalogueOffer,
  type CataloguePromotionInput,
  type CatalogueProposalInput,
  type ProductCategoryRequestCreate,
  type CatalogueOfferInput,
} from "@bthwani/api-client";
import { createCommandSlot, type CommandStorage } from "../../../commands/command-slot";

type CatalogueCommands = {
  offer: CatalogueOfferInput;
  proposal: CatalogueProposalInput;
  promotion: CataloguePromotionInput;
  category: ProductCategoryRequestCreate;
};
type Kind = keyof CatalogueCommands;

const prefixes: Record<Kind, string> = {
  offer: "bthwani.merchant.shared-catalogue.v1.",
  proposal: "bthwani.merchant.catalogue-proposal.v1.",
  promotion: "bthwani.merchant.catalogue-promotion.v1.",
  category: "bthwani.merchant.category-request.v1.",
};

function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}
function id(value: unknown): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value > 0;
}
function request(value: unknown): value is string {
  return isNonNilUuid(value) && value === value.toLowerCase();
}
function text(value: unknown, required = true): value is string {
  return (
    typeof value === "string" &&
    (!required || !!value) &&
    value.trim() === value &&
    Array.from(value).length <= 120 &&
    validDraftText(value)
  );
}
function valid(kind: Kind, value: unknown): boolean {
  if (!record(value) || !request(value.requestId)) return false;
  if (kind === "offer") {
    const keys = [
      "requestId",
      "variantId",
      "unit",
      "priceMinor",
      "currency",
      "stockQty",
      "available",
      "measurement",
    ];
    return (
      Object.keys(value).every((key) => keys.includes(key)) &&
      validCatalogueOffer(value as CatalogueOfferInput)
    );
  }
  if (kind === "promotion") {
    return (
      Object.keys(value).length === 4 &&
      typeof value.revision === "string" && /^[1-9][0-9]{0,17}$/.test(value.revision) &&
      id(value.variantId) &&
      value.consent === true
    );
  }
  if (kind === "category") {
    return (
      Object.keys(value).length === 3 &&
      text(value.nameAr) &&
      (value.parentId === null || id(value.parentId))
    );
  }
  if (
    Object.keys(value).length !== (value.content === undefined ? 8 : 9) ||
    (value.content !== undefined && !validProductContent(value.content)) ||
    (value.scope !== "store" && value.scope !== "shared") ||
    !text(value.title) ||
    !text(value.brand, false) ||
    !text(value.label) ||
    !id(value.categoryId) ||
    typeof value.gtin !== "string" ||
    (value.gtin !== "" && normalizeGTIN(value.gtin) !== value.gtin) ||
    !record(value.attributes)
  )
    return false;
  return Object.entries(value.attributes).every(
    ([key, item]) =>
      text(key) &&
      (typeof item === "boolean" ||
        typeof item === "string" ||
        (typeof item === "number" && Number.isFinite(item))),
  );
}

// Existing storage keys are retained so an interrupted request remains recoverable.
export function catalogueCommandSlot<K extends Kind>(
  kind: K,
  scope: string,
  storeId: number,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<CatalogueCommands[K]>({
    prefix: prefixes[kind] + (environment ? environment + "." : ""),
    scope,
    entityKey: storeId,
    storage,
    validate: (value): value is CatalogueCommands[K] => valid(kind, value),
    requestId: (value) => value.requestId,
  });
}
export type CatalogueCommandKind = Kind;

import type { LotCountCommand } from "./contracts";
import { isNonNilUuid, validStockLotCountInput } from "@bthwani/api-client";
import { createCommandSlot, type CommandStorage } from "../command-slot";
export function lotCountSlot(
  scope: string,
  root: string,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<LotCountCommand>({
    prefix: "bthwani.merchant.lot-count.v1.",
    scope,
    entityKey: root,
    storage,
    environment,
    validate: (value): value is LotCountCommand => {
      const v = value as LotCountCommand;
      return (
        !!v &&
        typeof v === "object" &&
        Object.keys(v).length === 4 &&
        Number.isSafeInteger(v.storeId) &&
        v.storeId > 0 &&
        Number.isSafeInteger(v.itemId) &&
        v.itemId > 0 &&
        isNonNilUuid(v.stockId) &&
        validStockLotCountInput(v.input)
      );
    },
    requestId: (v) => v.input.requestId,
  });
}

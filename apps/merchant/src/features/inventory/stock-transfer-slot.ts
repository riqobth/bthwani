import {
  validStockTransferInput,
  type StockTransferInput,
} from "@bthwani/api-client";
import { createCommandSlot, type CommandStorage } from "../command-slot";

export type PendingStockTransfer = {
  storeId: number;
  itemId: number;
  input: StockTransferInput;
};

function valid(value: unknown): value is PendingStockTransfer {
  const v = value as PendingStockTransfer;
  return (
    !!v &&
    typeof v === "object" &&
    Object.keys(v).length === 3 &&
    Number.isSafeInteger(v.storeId) &&
    v.storeId > 0 &&
    Number.isSafeInteger(v.itemId) &&
    v.itemId > 0 &&
    !!v.input &&
    typeof v.input === "object" &&
    Object.keys(v.input).length === 5 &&
    validStockTransferInput(v.input)
  );
}

export function stockTransferSlot(
  scope: string,
  stockId: string,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<PendingStockTransfer>({
    prefix: "bthwani.merchant.stock-transfer.v1.",
    scope,
    entityKey: stockId,
    storage,
    environment,
    validate: valid,
    requestId: (value) => value.input.requestId,
  });
}

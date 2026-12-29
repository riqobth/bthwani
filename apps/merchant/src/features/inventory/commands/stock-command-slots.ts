import {
  isNonNilUuid,
  type StockCountInput,
  type StockLotAdjustmentInput,
  type UnsafeLotStopInput,
  type StockReceiptInput,
  type StockTransferInput,
  validStockCountInput,
  validStockLotAdjustment,
  validUnsafeLotStop,
  validStockLotCountInput,
  validStockReceiptInput,
  validStockShipmentInput,
  validReportShipmentDiscrepancyInput,
  validReviewShipmentDiscrepancyInput,
  validStockTransferInput,
} from "@bthwani/api-client";
import { type CommandStorage, createCommandSlot } from "../../../commands/command-slot";
import type { DiscrepancyCommand, LotCountCommand, ShipmentCommand } from "../contracts";

type ItemCommand<T> = { storeId: number; itemId: number; input: T };

function isItemCommand<T>(
  value: unknown,
  validInput: (input: unknown) => input is T,
): value is ItemCommand<T> {
  if (!value || typeof value !== "object") return false;
  const command = value as ItemCommand<unknown>;
  return (
    Object.keys(command).length === 3 &&
    Number.isSafeInteger(command.storeId) &&
    command.storeId > 0 &&
    Number.isSafeInteger(command.itemId) &&
    command.itemId > 0 &&
    validInput(command.input)
  );
}

function itemSlot<T extends { requestId: string }>(
  prefix: string,
  scope: string,
  entityKey: string,
  storage: CommandStorage,
  environment: string | undefined,
  validInput: (input: unknown) => input is T,
  matches: (input: T) => boolean = () => true,
) {
  return createCommandSlot<ItemCommand<T>>({
    prefix,
    scope,
    entityKey,
    storage,
    environment,
    validate: (value): value is ItemCommand<T> =>
      isItemCommand(value, validInput) && matches(value.input),
    requestId: (command) => command.input.requestId,
  });
}

function isTransfer(input: unknown): input is StockTransferInput {
  return (
    !!input &&
    typeof input === "object" &&
    Object.keys(input).length === 5 &&
    validStockTransferInput(input as StockTransferInput)
  );
}

export function stockTransferSlot(
  scope: string,
  stockId: string,
  storage: CommandStorage,
  environment?: string,
) {
  return itemSlot(
    "bthwani.merchant.stock-transfer.v1.",
    scope,
    stockId,
    storage,
    environment,
    isTransfer,
  );
}

export function stockCountSlot(
  scope: string,
  stockId: string,
  storage: CommandStorage,
  environment?: string,
) {
  return itemSlot<StockCountInput>(
    "bthwani.merchant.stock-count.v1.",
    scope,
    stockId,
    storage,
    environment,
    validStockCountInput,
    (input) => input.stockId === stockId,
  );
}

export function stockReceiptSlot(
  scope: string,
  stockId: string,
  storage: CommandStorage,
  environment?: string,
  branchId?: string,
) {
  return itemSlot<StockReceiptInput>(
    "bthwani.merchant.stock-receipt.v1.",
    scope,
    branchId ? `${stockId}.${branchId}` : stockId,
    storage,
    environment,
    validStockReceiptInput,
    (input) => input.stockId === stockId && input.branchId === branchId,
  );
}

export function stockLotSlot(
  scope: string,
  root: string,
  storage: CommandStorage,
  environment?: string,
) {
  // A lot can belong to a branch stock location under the central stock.
  return itemSlot<StockLotAdjustmentInput>(
    "bthwani.merchant.stock-lot.v1.",
    scope,
    root,
    storage,
    environment,
    validStockLotAdjustment,
  );
}

export function unsafeLotSlot(scope:string,root:string,storage:CommandStorage,environment?:string) {
  return itemSlot<UnsafeLotStopInput>("bthwani.merchant.unsafe-lot.v1.",scope,root,storage,environment,validUnsafeLotStop);
}

export function shipmentSlot(
  scope: string,
  stockId: string,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<ShipmentCommand>({
    prefix: "bthwani.merchant.stock-shipment.v1.",
    scope,
    entityKey: stockId,
    storage,
    environment,
    validate: (value): value is ShipmentCommand => {
      if (!value || typeof value !== "object") return false;
      const command = value as ShipmentCommand;
      return (
        Object.keys(command).length === 4 &&
        Number.isSafeInteger(command.storeId) &&
        command.storeId > 0 &&
        Number.isSafeInteger(command.itemId) &&
        command.itemId > 0 &&
        command.stockId === stockId &&
        validStockShipmentInput(command.input) &&
        (command.input.action !== "dispatch" || command.input.stockId === stockId)
      );
    },
    requestId: (command) => command.input.requestId,
  });
}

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
      if (!value || typeof value !== "object") return false;
      const command = value as LotCountCommand;
      return (
        Object.keys(command).length === 4 &&
        Number.isSafeInteger(command.storeId) &&
        command.storeId > 0 &&
        Number.isSafeInteger(command.itemId) &&
        command.itemId > 0 &&
        isNonNilUuid(command.stockId) &&
        validStockLotCountInput(command.input)
      );
    },
    requestId: (command) => command.input.requestId,
  });
}

export function discrepancySlot(scope: string, stockId: string, storage: CommandStorage, environment?: string) {
  return createCommandSlot<DiscrepancyCommand>({
    prefix: "bthwani.merchant.shipment-discrepancy.v1.",
    scope, entityKey: stockId, storage, environment,
    validate: (value): value is DiscrepancyCommand => {
      if (!value || typeof value !== "object") return false;
      const command = value as DiscrepancyCommand;
      return Number.isSafeInteger(command.storeId) && command.storeId > 0 &&
        Number.isSafeInteger(command.itemId) && command.itemId > 0 &&
        command.stockId === stockId && isNonNilUuid(command.shipmentId) &&
        (command.kind === "report"
          ? Object.keys(command).length === 6 && validReportShipmentDiscrepancyInput(command.input)
          : command.kind === "review" && Object.keys(command).length === 7 &&
            isNonNilUuid(command.discrepancyId) && validReviewShipmentDiscrepancyInput(command.input));
    },
    requestId: command => command.input.requestId,
  });
}

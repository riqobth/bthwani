import {
  isNonNilUuid,
  type PurchaseBatchInput,
  validPurchaseBatchInput,
  validPurchaseCancellationInput,
  validPurchaseLotInput,
  validPurchaseOrderInput,
  validRejectionInput,
  validStockReceiptInput,
  validSupplierInput,
} from "@bthwani/api-client";
import { type CommandStorage, createCommandSlot } from "../../../commands/command-slot";
import type { PurchaseCommand } from "../contracts";

function validPurchaseCommand(value: unknown): value is PurchaseCommand {
  if (!value || typeof value !== "object") return false;
  const command = value as PurchaseCommand;
  if (
    !Number.isSafeInteger(command.storeId) ||
    command.storeId < 1 ||
    !Number.isSafeInteger(command.itemId) ||
    command.itemId < 1 ||
    !isNonNilUuid(command.stockId)
  )
    return false;

  switch (command.kind) {
    case "create":
      return (
        Object.keys(command).length === 5 &&
        validPurchaseOrderInput(command.input) &&
        (command.input.reviewedStockId === undefined ||
          command.input.reviewedStockId === command.stockId)
      );
    case "reject":
      return (
        Object.keys(command).length === 6 &&
        isNonNilUuid(command.orderId) &&
        validRejectionInput(command.input) &&
        command.input.stockId === command.stockId
      );
    case "cancel":
      return (
        Object.keys(command).length === 6 &&
        isNonNilUuid(command.orderId) &&
        validPurchaseCancellationInput(command.input) &&
        command.input.stockId === command.stockId
      );
    case "receive":
      return (
        Object.keys(command).length === (command.lot ? 7 : 6) &&
        isNonNilUuid(command.orderId) &&
        validStockReceiptInput(command.input) &&
        command.input.stockId === command.stockId &&
        (!command.lot ||
          (typeof command.lot === "object" &&
            Object.keys(command.lot).every((key) => key === "lotCode" || key === "expiresOn") &&
            validPurchaseLotInput({ ...command.input, ...command.lot })))
      );
    case "supplier":
      return Object.keys(command).length === 5 && validSupplierInput(command.input);
    case "supplier-status":
      return (
        Object.keys(command).length === 5 &&
        !!command.input &&
        Object.keys(command.input).length === 4 &&
        isNonNilUuid(command.input.requestId) &&
        isNonNilUuid(command.input.supplierId) &&
        typeof command.input.revision === "string" &&
        /^[1-9][0-9]{0,18}$/.test(command.input.revision) &&
        (command.input.revision.length < 19 || command.input.revision <= "9223372036854775807") &&
        typeof command.input.active === "boolean"
      );
    default:
      return false;
  }
}

export function purchaseOrderSlot(
  scope: string,
  stockId: string,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<PurchaseCommand>({
    prefix: "bthwani.merchant.purchase-order.v1.",
    scope,
    entityKey: stockId,
    storage,
    environment,
    validate: (value): value is PurchaseCommand =>
      validPurchaseCommand(value) && value.stockId === stockId,
    requestId: (command) => command.input.requestId,
  });
}

export function purchaseBatchSlot(
  scope: string,
  storeId: number,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<PurchaseBatchInput>({
    prefix: "bthwani.merchant.purchase-batch.v1.",
    scope,
    entityKey: storeId,
    storage,
    environment,
    validate: validPurchaseBatchInput,
    requestId: (command) => command.requestId,
  });
}

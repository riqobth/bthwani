import {
  validVariableOfferInput,
  type CreateVariableOfferInput,
  type UpdateVariableOfferInput,
} from "@bthwani/api-client";
import { createCommandSlot, type CommandStorage } from "../../../commands/command-slot";

export type MeasuredOfferCommand =
  | { action: "create"; input: CreateVariableOfferInput }
  | { action: "update"; itemId: number; input: UpdateVariableOfferInput };

function valid(value: unknown): value is MeasuredOfferCommand {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const command = value as Partial<MeasuredOfferCommand>;
  if (command.action === "create")
    return (
      Object.keys(command).length === 2 &&
      validVariableOfferInput(command.input)
    );
  return (
    command.action === "update" &&
    Object.keys(command).length === 3 &&
    Number.isSafeInteger(command.itemId) &&
    Number(command.itemId) > 0 &&
    validVariableOfferInput(command.input, true)
  );
}

export function measuredOfferSlot(
  scope: string,
  storeId: number,
  storage: CommandStorage,
  environment?: string,
) {
  return createCommandSlot<MeasuredOfferCommand>({
    prefix:
      "bthwani.merchant.measured-offer.v1." +
      (environment ? environment + "." : ""),
    scope,
    entityKey: storeId,
    storage,
    validate: valid,
    requestId: (command) => command.input.requestId,
  });
}

import { Platform } from "react-native";
import { nativeCommandEnvironment } from "../../../commands/command-slot";
import { nativeCommandStorage, webCommandStorage } from "../../../commands/command-storage";
import {
  catalogueCommandSlot,
  type CatalogueCommandKind,
} from "./catalogue-command-slot";
import { measuredOfferSlot } from "../offers/measured-offer-slot";

function commandContext(scope: string | undefined, storeId: number) {
  if (
    !scope ||
    !/^[a-f0-9]{64}$/.test(scope) ||
    !Number.isSafeInteger(storeId) ||
    storeId < 1
  )
    return null;
  try {
    const web = Platform.OS === "web";
    const environment = web
      ? undefined
      : nativeCommandEnvironment(
          process.env.EXPO_PUBLIC_API_URL ?? "",
          process.env.EXPO_PUBLIC_IDENTITY_URL ?? "",
        );
    return {
      scope,
      storeId,
      storage: web ? webCommandStorage : nativeCommandStorage,
      environment,
    };
  } catch {
    return null;
  }
}

export function merchantCatalogueSlot<K extends CatalogueCommandKind>(
  kind: K,
  scope: string | undefined,
  storeId: number,
) {
  const context = commandContext(scope, storeId);
  return context
    ? catalogueCommandSlot(
        kind,
        context.scope,
        context.storeId,
        context.storage,
        context.environment,
      )
    : null;
}

export function merchantMeasuredOfferSlot(
  scope: string | undefined,
  storeId: number,
) {
  const context = commandContext(scope, storeId);
  return context
    ? measuredOfferSlot(
        context.scope,
        context.storeId,
        context.storage,
        context.environment,
      )
    : null;
}

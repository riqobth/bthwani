import { Platform } from "react-native";
import * as SecureStore from "expo-secure-store";

type Base = { requestId: string };
export type GiftAction =
  | (Base & {
      kind: "issue";
      amountMinor: number;
      currency: string;
      recipientPersonId: number | null;
    })
  | (Base & { kind: "confirm"; giftId: number; recipientPersonId: number })
  | (Base & { kind: "redeem"; giftId: number; amountMinor: number })
  | (Base & { kind: "cancel"; giftId: number; reason: string | null });

const keychain = {
  keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY,
};
const partition =
  Platform.OS === "web"
    ? globalThis.location.origin
    : JSON.stringify([
        process.env.EXPO_PUBLIC_API_URL,
        process.env.EXPO_PUBLIC_IDENTITY_URL,
      ]);

function positive(value: unknown): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value > 0;
}

function validAction(value: unknown): value is GiftAction {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const action = value as Record<string, unknown>;
  if (
    typeof action.requestId !== "string" ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(
      action.requestId,
    ) ||
    action.requestId === "00000000-0000-0000-0000-000000000000"
  )
    return false;
  switch (action.kind) {
    case "issue":
      return (
        Object.keys(action).length === 5 &&
        positive(action.amountMinor) &&
        typeof action.currency === "string" &&
        /^[A-Z]{3}$/.test(action.currency) &&
        (action.recipientPersonId === null ||
          positive(action.recipientPersonId))
      );
    case "confirm":
      return (
        Object.keys(action).length === 4 &&
        positive(action.giftId) &&
        positive(action.recipientPersonId)
      );
    case "redeem":
      return (
        Object.keys(action).length === 4 &&
        positive(action.giftId) &&
        positive(action.amountMinor)
      );
    case "cancel":
      return (
        Object.keys(action).length === 4 &&
        positive(action.giftId) &&
        (action.reason === null ||
          (typeof action.reason === "string" && action.reason.length <= 240))
      );
    default:
      return false;
  }
}

// Keep one unresolved write per account and environment. A failed storage
// operation prevents a new financial write from being sent.
export function giftActionSlot(scope: string) {
  if (!/^[a-f0-9]{64}$/.test(scope) || !partition || partition.length > 512) {
    throw new Error("Invalid account scope");
  }
  const environment = Array.from({ length: partition.length }, (_, i) =>
    partition.charCodeAt(i).toString(16).padStart(4, "0"),
  ).join("");
  const key = `bthwani.customer.gift-actions.v1.${scope}.${environment}`;
  const readRaw = () =>
    Platform.OS === "web"
      ? globalThis.localStorage.getItem(key)
      : SecureStore.getItem(key, keychain) || null;
  function writeRaw(raw: string | null) {
    if (Platform.OS === "web") {
      if (raw === null) globalThis.localStorage.removeItem(key);
      else globalThis.localStorage.setItem(key, raw);
    } else {
      SecureStore.setItem(key, raw ?? "", keychain);
    }
  }
  function read(): GiftAction | null {
    const raw = readRaw();
    if (!raw) return null;
    const value: unknown = JSON.parse(raw);
    if (!validAction(value)) throw new Error("Invalid gift checkpoint");
    return value;
  }
  return {
    key,
    read,
    save(action: GiftAction) {
      if (!validAction(action) || read() !== null) return false;
      const raw = JSON.stringify(action);
      writeRaw(raw);
      return readRaw() === raw;
    },
    clear(requestId: string) {
      if (read()?.requestId !== requestId) return false;
      writeRaw(null);
      return readRaw() === null;
    },
  };
}

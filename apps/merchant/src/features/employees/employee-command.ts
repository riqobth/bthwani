import { validPendingEmployeeCreate, type PendingEmployeeCreate } from "./employee-create-state";
export type { PendingEmployeeCreate } from "./employee-create-state";
import { Platform } from "react-native";
import { createCommandSlot, nativeCommandEnvironment } from "../../commands/command-slot";
import { nativeCommandStorage, webCommandStorage } from "../../commands/command-storage";

export function employeeCreateSlot(scope: string | undefined, storeId: number) {
  if (!scope || !/^[a-f0-9]{64}$/.test(scope) || !Number.isSafeInteger(storeId) || storeId < 1) return null;
  try {
    return createCommandSlot<PendingEmployeeCreate>({
      prefix: "bthwani.merchant.employee.v1.",
      scope,
      entityKey: storeId,
      storage: Platform.OS === "web" ? webCommandStorage : nativeCommandStorage,
      environment: Platform.OS === "web" ? undefined : nativeCommandEnvironment(
        process.env.EXPO_PUBLIC_API_URL ?? "", process.env.EXPO_PUBLIC_IDENTITY_URL ?? "",
      ),
      validate: (value): value is PendingEmployeeCreate => validPendingEmployeeCreate(value, scope, storeId),
      requestId: item => item.body.commandId,
    });
  } catch { return null; }
}

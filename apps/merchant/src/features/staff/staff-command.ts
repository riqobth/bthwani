import { Platform } from "react-native";
import { useMemo, useRef, useState } from "react";
import { ServiceError } from "@bthwani/api-client";
import {
  createCommandSlot,
  nativeCommandEnvironment,
} from "../../commands/command-slot";
import {
  nativeCommandStorage,
  webCommandStorage,
} from "../../commands/command-storage";
import {
  merchantRequestId,
  supportsMerchantRequestId,
} from "../../commands/request-id";

export type { StaffCommand } from "./staff-command-validation";
import {
  validStaffCommand,
  type StaffCommand,
} from "./staff-command-validation";

// Each account and Store retains its original command until the owner confirms the result.
export function useStaffCommand(
  scope: string | undefined,
  entity: string | number,
  send: (command: StaffCommand) => Promise<unknown>,
  reload: () => Promise<void>,
) {
  const slot = useMemo(() => {
    if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
    try {
      const native = Platform.OS !== "web";
      return createCommandSlot<StaffCommand>({
        prefix: "bthwani.merchant.staff.v2.",
        scope,
        entityKey: entity,
        storage: native ? nativeCommandStorage : webCommandStorage,
        environment: native
          ? nativeCommandEnvironment(
              process.env.EXPO_PUBLIC_API_URL ?? "",
              process.env.EXPO_PUBLIC_IDENTITY_URL ?? "",
            )
          : undefined,
        validate: validStaffCommand,
        requestId: (c) => c.requestId,
      });
    } catch {
      return null;
    }
  }, [scope, entity]);
  const [pending, setPending] = useState<StaffCommand | "unavailable" | null>(
    () => (slot ? slot.read() : "unavailable"),
  );
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const running = useRef(false);
  async function execute(command: StaffCommand) {
    if (running.current || !slot) return;
    const saved = slot.read();
    if (
      saved === "unavailable" ||
      (saved && saved.requestId !== command.requestId) ||
      (!saved && !slot.write(command))
    ) {
      setMessage("تعذّر حفظ محاولة آمنة. حدّث البيانات قبل المتابعة.");
      return;
    }
    running.current = true;
    setBusy(true);
    setPending(command);
    setMessage("");
    try {
      await send(command);
      slot.remove(command.requestId);
      setPending(null);
      await reload();
      setMessage("تم تأكيد العملية وتحديث البيانات.");
    } catch (error) {
      if (
        error instanceof ServiceError &&
        [400, 401, 403, 404, 409].includes(error.status)
      ) {
        slot.remove(command.requestId);
        setPending(null);
        await reload();
        setMessage(
          error.status === 409
            ? "تغيّر إصدار الدعوة. حدّثنا القائمة، راجع الحالة الحالية ثم أعد الإجراء."
            : "لم تُقبل العملية أو تغيّرت الصلاحية. راجع البيانات الحالية.",
        );
      } else
        setMessage(
          "لم تتأكد نتيجة العملية. أعد تأكيد المحاولة نفسها قبل المتابعة.",
        );
    } finally {
      running.current = false;
      setBusy(false);
    }
  }
  return {
    pending,
    busy,
    message,
    available: !!slot && supportsMerchantRequestId() && pending === null,
    createId: merchantRequestId,
    execute,
  };
}

import { Banner, Button, Stack } from "@bthwani/ui-expo/components";
import type { ActiveServiceArea } from "@bthwani/api-client";
import type { TransportAreaRead } from "./transport-locations";

export function TransportAreaStatus({ read, onRetry, disabled }: {
  read: TransportAreaRead<ActiveServiceArea>;
  onRetry: () => void;
  disabled: boolean;
}) {
  if (read.status === "loading")
    return <Banner role="status">جارٍ التحقق من مناطق الخدمة.</Banner>;
  if (read.status === "ready" && read.areas.length) return null;
  return (
    <Stack gap="sm">
      <Banner tone="warning" role="status">
        {read.status === "failed"
          ? "تعذّر تحميل مناطق الخدمة. أعد التحميل قبل إرسال الطلب."
          : "لا توجد مناطق خدمة متاحة حاليًا. يمكنك إعادة التحميل للتحقق."}
      </Banner>
      <Button variant="secondary" disabled={disabled} onPress={onRetry}>
        إعادة تحميل مناطق الخدمة
      </Button>
    </Stack>
  );
}

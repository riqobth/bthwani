import {
  formatMoney,
  measurementUnit,
  type MeasurementKind,
} from "@bthwani/api-client";
import { Banner, Body, Button, Stack } from "@bthwani/ui-expo/components";
import type { MeasuredOfferCommand } from "./measured-offer-slot";

type Props = {
  pending: MeasuredOfferCommand | "unavailable" | null;
  kindLabel: Record<MeasurementKind, string>;
  standardUnit: Record<MeasurementKind, string>;
  disabled: boolean;
  onConfirm: () => void;
};

export function MeasuredOfferPendingBanner({
  pending,
  kindLabel,
  standardUnit,
  disabled,
  onConfirm,
}: Props) {
  if (pending === "unavailable") {
    return (
      <Banner tone="warning">
        تعذر قراءة مرجع العملية السابقة. استعد سياق الحساب قبل إجراء تغيير.
      </Banner>
    );
  }
  if (!pending) return null;
  return (
    <Stack gap="xs">
      <Body emphasis="strong">مراجعة عملية القياس المحفوظة</Body>
      <Body>
        {pending.action === "create"
          ? `إنشاء عرض للمنتج رقم ${pending.input.variantId}`
          : `تعديل العرض رقم ${pending.itemId} · الإصدار ${pending.input.revision}`}
      </Body>
      <Body>
        {kindLabel[pending.input.kind]} ·{" "}
        {formatMoney(pending.input.rateMinor, pending.input.currency)} لكل 1{" "}
        {standardUnit[pending.input.kind]}
      </Body>
      {pending.action === "create" ? (
        <Body>
          الرصيد الأولي {pending.input.availableBase}{" "}
          {measurementUnit(pending.input.kind)}
        </Body>
      ) : null}
      <Body>{pending.input.available ? "متاح للبيع" : "متوقف"}</Body>
      <Button disabled={disabled} onPress={onConfirm}>
        إعادة تأكيد عملية القياس نفسها
      </Button>
    </Stack>
  );
}

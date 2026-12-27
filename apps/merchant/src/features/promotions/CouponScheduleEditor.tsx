import { useState } from "react";
import type {
  StoreCoupon,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
} from "@bthwani/ui-expo/components";
import {
  couponDateAfter,
  couponDayAtAden,
  couponEditedInstant,
  couponScheduleLabel,
} from "./coupon-schedule";

export function CouponScheduleEditor({
  coupon,
  onSave,
  onClose,
}: {
  coupon: StoreCoupon;
  onSave: (coupon: StoreCoupon, startsAt: string | null, expiresAt: string | null) => Promise<boolean>;
  onClose: () => void;
}) {
  const [start, setStart] = useState(() => couponDayAtAden(coupon.startsAt));
  const [end, setEnd] = useState(() => couponDayAtAden(coupon.expiresAt));
  const [review, setReview] = useState(false),
    [busy, setBusy] = useState(false),
    [message, setMessage] = useState("");
  const startsAt = couponEditedInstant(start, coupon.startsAt),
    expiresAt = couponEditedInstant(end, coupon.expiresAt);
  const time = (v: string | null | undefined) => (v ? Date.parse(v) : null);
  const valid =
    startsAt !== undefined &&
    expiresAt !== undefined &&
    (() => {
      const startTime = time(startsAt);
      const endTime = time(expiresAt);
      return (
        (!startsAt || !expiresAt || (endTime !== null && startTime !== null && endTime > startTime)) &&
        (!expiresAt || (endTime !== null && endTime > Date.now())) &&
        (startTime !== time(coupon.startsAt) || endTime !== time(coupon.expiresAt))
      );
    })();
  async function save() {
    if (
      !valid ||
      !review ||
      busy ||
      startsAt === undefined ||
      expiresAt === undefined
    )
      return;
    setBusy(true);
    setMessage("");
    try {
      if (await onSave(coupon, startsAt, expiresAt)) onClose();
      else {
        setReview(false);
        setMessage("تعذّر تأكيد التعديل. راجع الموعد الحالي قبل المحاولة مجددًا.");
      }
    } finally { setBusy(false); }
  }
  const label = (v: string | null | undefined) =>
    v ? couponScheduleLabel(v) : "غير محدد";
  return (
    <Card gap="sm" padding="md" testID="coupon-schedule-editor">
      <Body emphasis="strong">تعديل موعد {coupon.code}</Body>
      <Body>
        الموعد الحالي · {label(coupon.startsAt)} — {label(coupon.expiresAt)}
      </Body>
      <Body size="caption">
        التواريخ الجديدة تبدأ عند منتصف الليل بتوقيت اليمن. يمكن التعديل قبل أول
        استخدام.
      </Body>
      <Field
        label="تاريخ بدء الكوبون"
        placeholder="YYYY-MM-DD"
        value={start}
        maxLength={10}
        disabled={busy}
        onChangeText={(v) => {
          setStart(v);
          setReview(false);
        }}
      />
      <Button
        compact
        variant="secondary"
        disabled={busy}
        onPress={() => {
          setStart("");
          setReview(false);
        }}
      >
        البدء الآن
      </Button>
      <Field
        label="تاريخ توقف الكوبون"
        placeholder="YYYY-MM-DD"
        value={end}
        maxLength={10}
        disabled={busy}
        onChangeText={(v) => {
          setEnd(v);
          setReview(false);
        }}
      />
      <Row gap="xs" flexWrap="wrap">
        <Button
          compact
          variant="secondary"
          disabled={busy}
          onPress={() => {
            setEnd("");
            setReview(false);
          }}
        >
          دون موعد توقف
        </Button>
        <Button
          compact
          variant="secondary"
          disabled={busy}
          onPress={() => {
            setEnd(couponDateAfter(7, start || undefined) ?? "");
            setReview(false);
          }}
        >
          التوقف بعد أسبوع
        </Button>
      </Row>
      {message ? (
        <Banner tone="warning" role="alert">
          {message}
        </Banner>
      ) : null}
      {review ? (
        <>
          <Body>
            تأكيد الموعد · {label(startsAt)} — {label(expiresAt)}
          </Body>
          <Button disabled={busy || !valid} onPress={() => void save()}>
            تأكيد تعديل الموعد
          </Button>
        </>
      ) : (
        <Button disabled={busy || !valid} onPress={() => setReview(true)}>
          مراجعة الموعد
        </Button>
      )}
      <Button variant="ghost" disabled={busy} onPress={onClose}>
        إغلاق تعديل الموعد
      </Button>
    </Card>
  );
}

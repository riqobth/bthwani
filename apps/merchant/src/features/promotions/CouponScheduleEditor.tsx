import { useState } from "react";
import {
  type productClient,
  type Session,
  type StoreCoupon,
  ServiceError,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  Stack,
} from "@bthwani/ui-expo/components";
import {
  couponDateAfter,
  couponDayAtAden,
  couponEditedInstant,
  couponScheduleLabel,
} from "./coupon-schedule";

export function CouponScheduleEditor({
  client,
  session,
  storeId,
  coupon,
  onUpdate,
  onClose,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  coupon: StoreCoupon;
  onUpdate: (coupon: StoreCoupon) => void;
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
    (!startsAt || !expiresAt || time(expiresAt)! > time(startsAt)!) &&
    (!expiresAt || time(expiresAt)! > Date.now()) &&
    (time(startsAt) !== time(coupon.startsAt)! ||
      time(expiresAt) !== time(coupon.expiresAt)!);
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
      const updated = await client.setStoreCouponSchedule(
        session,
        storeId,
        coupon.id,
        { revision: coupon.revision, startsAt, expiresAt },
      );
      onUpdate(updated);
      onClose();
    } catch (error) {
      try {
        const rows = await client.storeCoupons(session, storeId);
        const current = rows.find((c) => c.id === coupon.id);
        if (current) {
          onUpdate(current);
          if (
            current.revision > coupon.revision &&
            time(current.startsAt) === time(startsAt) &&
            time(current.expiresAt) === time(expiresAt)
          ) {
            onClose();
            return;
          }
        }
      } catch {}
      setReview(false);
      setMessage(
        error instanceof ServiceError && error.status === 409
          ? "تعذّر تعديل الموعد. قد يكون الكوبون استُخدم أو تغيّر. حدّث القائمة وراجع حالته."
          : "تعذّر تأكيد التعديل. راجع الموعد الحالي قبل المحاولة مجددًا.",
      );
    } finally {
      setBusy(false);
    }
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

export function couponDateAfter(days: number, fromDay?: string): string | null {
  let day = fromDay;
  if (!day) {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Asia/Aden",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(new Date());
    day = ["year", "month", "day"]
      .map((type) => parts.find((part) => part.type === type)?.value)
      .join("-");
  }
  if (!couponDateInstant(day)) return null;
  const date = new Date(day + "T00:00:00Z");
  date.setUTCDate(date.getUTCDate() + days);
  const result = date.toISOString().slice(0, 10);
  return couponDateInstant(result) ? result : null;
}

export function couponDateInstant(day: string): string | null {
  if (
    !/^\d{4}-\d{2}-\d{2}$/.test(day) ||
    day < "1900-01-01" ||
    day > "2090-12-31"
  )
    return null;
  const date = new Date(day + "T00:00:00Z");
  if (
    !Number.isFinite(date.getTime()) ||
    date.toISOString().slice(0, 10) !== day
  )
    return null;
  return new Date(day + "T00:00:00+03:00").toISOString();
}

export function couponScheduleState(
  coupon: {
    active: boolean;
    startsAt?: string | null;
    expiresAt?: string | null;
  },
  now = Date.now(),
) {
  if (!coupon.active) return "stopped";
  if (coupon.expiresAt && Date.parse(coupon.expiresAt) <= now) return "expired";
  if (coupon.startsAt && Date.parse(coupon.startsAt) > now) return "scheduled";
  return "active";
}

export function couponScheduleLabel(instant: string) {
  return new Intl.DateTimeFormat("ar", {
    timeZone: "Asia/Aden",
    dateStyle: "medium",
    timeStyle: "short",
  }).format(new Date(instant));
}

export function couponDayAtAden(instant?: string | null): string {
  if (!instant) return "";
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Aden",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date(instant));
  return ["year", "month", "day"]
    .map((type) => parts.find((part) => part.type === type)?.value)
    .join("-");
}

export function couponEditedInstant(
  day: string,
  original?: string | null,
): string | null | undefined {
  if (!day) return null;
  if (day === couponDayAtAden(original)) return original ?? null;
  return couponDateInstant(day) ?? undefined;
}

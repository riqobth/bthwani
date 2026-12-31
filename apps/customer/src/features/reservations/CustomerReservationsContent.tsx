import { useCallback, useEffect, useRef, useState } from "react";
import { Pressable } from "react-native";
import { uuid } from "expo";
import { router } from "expo-router";
import {
  formatMoney,
  ServiceError,
  type CustomerReservation,
  type CreateReservationInput,
  type ProductClient,
  type ReservationAvailabilityQuery,
  type ReservationOffer,
  type ReservationOfferDetail,
  type Session,
} from "@bthwani/api-client";
import {
  Banner,
  Badge,
  Body,
  Button,
  Card,
  EmptyState,
  Field,
  ItemTitle,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";

type Form = {
  startDate: string;
  endDate: string;
  time: string;
  quantity: string;
  contactName: string;
  phone: string;
  consent: boolean;
};
const emptyForm = (): Form => ({
  startDate: "",
  endDate: "",
  time: "",
  quantity: "1",
  contactName: "",
  phone: "+967",
  consent: false,
});

function validCalendarDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

function formatDate(value: string, timeZone: string, includeTime = false) {
  try {
    return new Intl.DateTimeFormat("ar-YE", {
      dateStyle: "medium",
      ...(includeTime ? { timeStyle: "short" as const } : {}),
      timeZone,
    }).format(new Date(value));
  } catch {
    return value;
  }
}

function formatRange(
  start: string,
  end: string,
  timeZone: string,
  dateOnly: boolean,
) {
  return `${formatDate(start, timeZone, !dateOnly)} – ${formatDate(end, timeZone, !dateOnly)}`;
}

function reservationStatus(state: CustomerReservation["state"]) {
  switch (state) {
    case "requested":
      return "بانتظار موافقة التاجر";
    case "confirmed":
      return "مؤكد";
    case "declined":
      return "لم يقبل التاجر الطلب";
    case "cancelled":
      return "ملغي";
  }
}

function reservationPriority(state: CustomerReservation["state"]) {
  switch (state) {
    case "requested":
      return 0;
    case "confirmed":
      return 1;
    case "declined":
      return 2;
    case "cancelled":
      return 3;
  }
}

function offerPrice(
  offer: Pick<
    ReservationOffer,
    "unitPriceMinor" | "currency" | "priceUnit" | "appointmentDurationMinutes"
  >,
) {
  const unit =
    offer.priceUnit === "day"
      ? "لليوم"
      : offer.priceUnit === "hour"
        ? "للساعة"
        : "للحجز";
  const duration =
    offer.priceUnit === "hour" && offer.appointmentDurationMinutes
      ? ` · ${offer.appointmentDurationMinutes / 60} ساعة`
      : "";
  return `${formatMoney(offer.unitPriceMinor, offer.currency)} ${unit}${duration}`;
}

function requestError(error: unknown) {
  if (error instanceof ServiceError) {
    if (error.status === 401 || error.status === 403)
      return "يلزم تسجيل الدخول وإكمال بيانات الحساب قبل إرسال طلب الحجز.";
    if (error.status === 404) return "لم يعد هذا العرض متاحًا. اختر عرضًا آخر.";
    if (error.status === 409)
      return "تغيّرت شروط العرض أو لم تعد السعة متاحة. حدّث الصفحة وراجع العرض ثم أرسل طلب حجز جديد.";
    if (error.status >= 500)
      return "لم يصل تأكيد الإرسال. أعد المحاولة لإعادة إرسال الطلب نفسه بأمان.";
  }
  return "تعذر إكمال الطلب. تحقّق من الاتصال ثم أعد المحاولة.";
}

export function CustomerReservationsContent({
  client,
  session,
}: {
  client: ProductClient;
  session?: Session;
}) {
  const [offers, setOffers] = useState<ReservationOffer[] | null>(null);
  const [reservations, setReservations] = useState<
    CustomerReservation[] | null
  >(null);
  const [nextAfter, setNextAfter] = useState(0);
  const [loadedOffset, setLoadedOffset] = useState(0);
  const [loadingMore, setLoadingMore] = useState(false);
  const [selected, setSelected] = useState<ReservationOfferDetail | null>(null);
  const [form, setForm] = useState<Form>(emptyForm);
  const [busy, setBusy] = useState(false);
  const [loadingOffer, setLoadingOffer] = useState<number | null>(null);
  const [reservationsReadFailed, setReservationsReadFailed] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [cancelId, setCancelId] = useState<number | null>(null);
  const pendingCommand = useRef<CreateReservationInput | null>(null);
  const generation = useRef(0);

  const refresh = useCallback(async () => {
    const current = ++generation.current;
    setError("");
    setReservationsReadFailed(false);
    const [offerResult, reservationResult] = await Promise.allSettled([
        client.publicReservationOffers(),
      session ? client.customerReservations(session, 0) : Promise.resolve({ items: [], nextAfter: 0 }),
    ]);
    if (current !== generation.current) return;
    if (offerResult.status === "fulfilled") {
      setOffers(offerResult.value.items);
    } else {
      setOffers((previous) => previous ?? []);
    }
    if (reservationResult.status === "fulfilled") {
      setReservations(reservationResult.value.items);
      setNextAfter(reservationResult.value.nextAfter);
      setLoadedOffset(0);
      setReservationsReadFailed(false);
    } else {
      setReservationsReadFailed(true);
    }
    if (offerResult.status === "rejected" && reservationResult.status === "rejected") {
      setError("تعذر تحميل العروض وحجوزاتك. أعد المحاولة.");
    } else if (offerResult.status === "rejected") {
      setError("تعذر تحميل العروض. أعد المحاولة.");
    } else if (reservationResult.status === "rejected") {
      setError("تعذر تحميل حجوزاتك. أعد المحاولة.");
    }
  }, [client, session]);

  useEffect(() => {
    void refresh();
    return () => {
      generation.current += 1;
    };
  }, [refresh]);

  async function loadMoreReservations() {
    if (!session || loadingMore || nextAfter <= loadedOffset) return;
    const targetOffset = nextAfter;
    setLoadingMore(true);
    setError("");
    try {
      const page = await client.customerReservations(session, targetOffset);
      setReservations((current) => {
        const merged = new Map((current ?? []).map((item) => [item.id, item]));
        for (const item of page.items) merged.set(item.id, item);
        return Array.from(merged.values());
      });
      setNextAfter(page.nextAfter);
      setLoadedOffset(targetOffset);
    } catch {
      setError("تعذر تحميل المزيد من الحجوزات. أعد المحاولة.");
    } finally {
      setLoadingMore(false);
    }
  }

  async function openOffer(offer: ReservationOffer) {
    setLoadingOffer(offer.id);
    setError("");
    try {
      const detail = await client.publicReservationOffer(offer.id);
      setSelected(detail);
      setForm(emptyForm());
      setNotice("");
      pendingCommand.current = null;
    } catch {
      setError("تعذر فتح تفاصيل العرض. أعد المحاولة.");
    } finally {
      setLoadingOffer(null);
    }
  }

  async function submitRequest() {
    if (!selected) return;
    if (!session) {
      setError("سجّل الدخول من إدارة الحساب لإرسال طلب الحجز.");
      return;
    }
    const quantity = Number(form.quantity);
    const validShared =
      Number.isSafeInteger(quantity) &&
      quantity >= 1 &&
      quantity <= selected.capacity &&
      !!form.contactName.trim() &&
      /^\+[1-9][0-9]{7,14}$/.test(form.phone.trim()) &&
      form.consent;
    const validDateRange =
      selected.mode === "date_range" &&
      validCalendarDate(form.startDate) &&
      validCalendarDate(form.endDate) &&
      form.endDate > form.startDate;
    const startLocal = `${form.startDate}T${form.time}`;
    const validAppointment =
      selected.mode === "appointment" &&
      validCalendarDate(form.startDate) &&
      /^\d{2}:\d{2}$/.test(form.time) &&
      Number(form.time.slice(0, 2)) <= 23 &&
      Number(form.time.slice(3, 5)) <= 59;
    if (
      !validShared ||
      (selected.mode === "date_range" && !validDateRange) ||
      (selected.mode === "appointment" && !validAppointment)
    ) {
      setError(
        "أكمل بيانات الموعد والكمية ورقم الهاتف، ثم وافق على مشاركة رقمك مع التاجر.",
      );
      return;
    }

    const replaying = pendingCommand.current !== null;
    const command = pendingCommand.current ?? {
      requestId: uuid.v4(),
      offerId: selected.id,
      expectedOfferRevision: selected.revision,
      mode: selected.mode,
      startDate: selected.mode === "date_range" ? form.startDate : null,
      endDate: selected.mode === "date_range" ? form.endDate : null,
      startLocal: selected.mode === "appointment" ? startLocal : null,
      quantity,
      contactName: form.contactName.trim(),
      phone: form.phone.trim(),
      contactConsentVersion: "reservation-contact-v1" as const,
    };
    pendingCommand.current = command;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      if (!replaying) {
        let availabilityQuery: ReservationAvailabilityQuery | null = null;
        if (
          command.mode === "date_range" &&
          command.startDate &&
          command.endDate
        ) {
          availabilityQuery = {
            mode: command.mode,
            quantity: command.quantity,
            startDate: command.startDate,
            endDate: command.endDate,
          };
        } else if (command.mode === "appointment" && command.startLocal) {
          availabilityQuery = {
            mode: command.mode,
            quantity: command.quantity,
            startLocal: command.startLocal,
          };
        }
        if (!availabilityQuery) {
          pendingCommand.current = null;
          setError("تعذر استعادة بيانات الفترة. اختر الموعد من جديد.");
          return;
        }
        const availability = await client.publicReservationAvailability(
          selected.id,
          availabilityQuery,
        );
        if (!availability.available) {
          pendingCommand.current = null;
          setError(
            "لا تتوفر السعة لهذه المدة حاليًا. اختر مدة أخرى أو تواصل مع التاجر.",
          );
          return;
        }
      }
      await client.createCustomerReservation(session, command);
      pendingCommand.current = null;
      setNotice(
        "تم إرسال طلب الحجز إلى التاجر. لا يوجد دفع عند الإرسال، ويصبح الحجز مؤكدًا بعد موافقة التاجر.",
      );
      setSelected(null);
      setForm(emptyForm());
      await refresh();
    } catch (reason) {
      if (reason instanceof ServiceError && reason.status < 500)
        pendingCommand.current = null;
      setError(requestError(reason));
    } finally {
      setBusy(false);
    }
  }

  async function cancelReservation(id: number, revision: string) {
    if (!session) return;
    setBusy(true);
    setError("");
    try {
      await client.cancelCustomerReservation(session, id, {
        requestId: uuid.v4(),
        expectedRevision: revision,
      });
      setCancelId(null);
      setNotice("تم إلغاء طلب الحجز.");
      await refresh();
    } catch {
      setError("تعذر إلغاء الحجز. حدّث القائمة وتحقق من حالته.");
    } finally {
      setBusy(false);
    }
  }

  const selectedFormLocked = busy || pendingCommand.current !== null;
  const orderedReservations =
    reservations === null
      ? null
      : [...reservations].sort(
          (first, second) =>
            reservationPriority(first.state) -
            reservationPriority(second.state),
        );
  return (
    <Stack gap="lg">
      <Stack gap="xs">
        <SectionTitle>العروض والحجوزات</SectionTitle>
        <Body color="muted">
          اختر عرضًا وأرسل طلبًا للتاجر. لا يتم تحصيل مبلغ عند إرسال الطلب.
        </Body>
      </Stack>
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning">{error}</Banner> : null}

      {session ? (
        <Stack gap="md">
          <SectionTitle>حجوزاتي</SectionTitle>
          {orderedReservations === null ? (
            reservationsReadFailed ? null : (
              <Body color="muted">جارٍ تحميل حجوزاتك…</Body>
            )
          ) : orderedReservations.length === 0 ? (
            <Body color="muted">لا توجد لديك حجوزات بعد.</Body>
          ) : (
            orderedReservations.map((reservation) => (
              <Card
                key={reservation.id}
                testID={`customer-reservation-${reservation.id}`}
                padding="md"
                gap="sm"
              >
                <Row
                  alignItems="center"
                  justifyContent="space-between"
                  gap="sm"
                >
                  <Stack gap="xxs" flex={1}>
                    <ItemTitle>
                      {reservation.offerTitle} · {reservation.storeName}
                    </ItemTitle>
                    <Body color="muted">
                      {reservation.mode === "date_range" ? "إقامة" : "موعد"} ·{" "}
                      {formatRange(
                        reservation.startsAtUtc,
                        reservation.endsAtUtc,
                        reservation.storeTimeZone,
                        reservation.mode === "date_range",
                      )}
                    </Body>
                  </Stack>
                  <Badge
                    tone={
                      reservation.state === "confirmed"
                        ? "success"
                        : reservation.state === "requested"
                          ? "warning"
                          : "neutral"
                    }
                  >
                    {reservationStatus(reservation.state)}
                  </Badge>
                </Row>
                <Body>
                  {formatMoney(reservation.totalMinor, reservation.currency)} ·{" "}
                  {reservation.quantity}{" "}
                  {reservation.quantity === 1 ? "وحدة" : "وحدات"}
                </Body>
                {reservation.state === "requested" ||
                reservation.state === "confirmed" ? (
                  cancelId === reservation.id ? (
                    <Row gap="sm">
                      <Button
                        variant="danger"
                        disabled={busy}
                        onPress={() =>
                          void cancelReservation(
                            reservation.id,
                            reservation.revision,
                          )
                        }
                      >
                        تأكيد الإلغاء
                      </Button>
                      <Button
                        variant="secondary"
                        disabled={busy}
                        onPress={() => setCancelId(null)}
                      >
                        رجوع
                      </Button>
                    </Row>
                  ) : (
                    <Button
                      variant="ghost"
                      disabled={busy}
                      onPress={() => setCancelId(reservation.id)}
                    >
                      إلغاء{" "}
                      {reservation.state === "requested" ? "الطلب" : "الحجز"}
                    </Button>
                  )
                ) : null}
              </Card>
            ))
          )}
          {nextAfter > loadedOffset ? (
            <Button
              variant="secondary"
              disabled={busy || loadingMore}
              onPress={() => void loadMoreReservations()}
            >
              {loadingMore ? "جارٍ التحميل…" : "عرض المزيد من الحجوزات"}
            </Button>
          ) : null}
        </Stack>
      ) : (
        <Banner tone="info">
          <Body>
            يمكنك استعراض العروض دون تسجيل الدخول. يلزم تسجيل الدخول قبل إرسال
            طلب الحجز.
          </Body>
          <Button
            variant="secondary"
            onPress={() =>
              router.push({ pathname: "/", params: { account: "1" } })
            }
          >
            فتح الحساب
          </Button>
        </Banner>
      )}

      {selected ? (
        <Card padding="lg" gap="md">
          <Row alignItems="center" justifyContent="space-between" gap="sm">
            <Stack gap="xxs" flex={1}>
              <ItemTitle>{selected.title}</ItemTitle>
              <Body color="muted">
                {selected.storeName} · {selected.categoryName} · {selected.city}
              </Body>
            </Stack>
            <Badge tone="accent">
              {selected.mode === "date_range" ? "إقامة" : "موعد"}
            </Badge>
          </Row>
          {selected.description ? <Body>{selected.description}</Body> : null}
          <Body emphasis="strong">{offerPrice(selected)}</Body>
          <Stack background="tint" radius="card" padding="md" gap="xs">
            <Body emphasis="strong">شروط العرض</Body>
            <Body>{selected.terms}</Body>
          </Stack>
          <Field
            label={
              selected.mode === "date_range" ? "تاريخ الوصول" : "تاريخ الموعد"
            }
            placeholder="YYYY-MM-DD"
            value={form.startDate}
            onChangeText={(startDate) =>
              setForm((value) => ({ ...value, startDate }))
            }
            disabled={selectedFormLocked}
            autoCapitalize="none"
          />
          {selected.mode === "date_range" ? (
            <Field
              label="تاريخ المغادرة"
              placeholder="YYYY-MM-DD"
              value={form.endDate}
              onChangeText={(endDate) =>
                setForm((value) => ({ ...value, endDate }))
              }
              disabled={selectedFormLocked}
              autoCapitalize="none"
            />
          ) : (
            <Field
              label={`وقت الموعد بتوقيت ${selected.city}`}
              placeholder="HH:MM"
              value={form.time}
              onChangeText={(time) => setForm((value) => ({ ...value, time }))}
              disabled={selectedFormLocked}
              keyboardType="numbers-and-punctuation"
              autoCapitalize="none"
            />
          )}
          <Field
            label={
              selected.mode === "date_range"
                ? "عدد الوحدات"
                : "عدد الأشخاص أو الوحدات"
            }
            value={form.quantity}
            onChangeText={(quantity) =>
              setForm((value) => ({ ...value, quantity }))
            }
            disabled={selectedFormLocked}
            keyboardType="number-pad"
          />
          <Field
            label="اسم صاحب الطلب"
            value={form.contactName}
            onChangeText={(contactName) =>
              setForm((value) => ({ ...value, contactName }))
            }
            disabled={selectedFormLocked}
            autoComplete="name"
          />
          <Field
            label="رقم الهاتف مع مفتاح الدولة"
            value={form.phone}
            onChangeText={(phone) => setForm((value) => ({ ...value, phone }))}
            disabled={selectedFormLocked}
            keyboardType="phone-pad"
            autoComplete="tel"
          />
          <Card padding="md" gap="sm">
            <Body>
              سيظهر رقم هاتفك للتاجر ليتابع طلب الحجز. لا يوجد دفع عند الإرسال.
            </Body>
            <Consent
              checked={form.consent}
              disabled={selectedFormLocked}
              onPress={() =>
                setForm((value) => ({ ...value, consent: !value.consent }))
              }
            />
          </Card>
          <Button
            variant="primary"
            disabled={busy}
            onPress={() => void submitRequest()}
          >
            {busy
              ? "جارٍ إرسال الطلب…"
              : pendingCommand.current
                ? "إعادة المحاولة الآمنة"
                : "إرسال طلب الحجز"}
          </Button>
          <Button
            variant="ghost"
            disabled={busy || pendingCommand.current !== null}
            onPress={() => {
              setSelected(null);
              setError("");
              pendingCommand.current = null;
            }}
          >
            العودة إلى العروض
          </Button>
        </Card>
      ) : (
        <Stack gap="md">
          <SectionTitle>العروض المتاحة</SectionTitle>
          {offers === null ? (
            <Body color="muted">جارٍ تحميل العروض…</Body>
          ) : offers.length === 0 ? (
            <EmptyState
              title="لا توجد عروض منشورة حاليًا"
              description="تحقق لاحقًا من العروض المتاحة في مدينتك."
            />
          ) : (
            offers.map((offer) => (
              <Card
                key={offer.id}
                testID={`customer-reservation-offer-${offer.id}`}
                padding="md"
                gap="sm"
              >
                <Row
                  alignItems="center"
                  justifyContent="space-between"
                  gap="sm"
                >
                  <Stack gap="xxs" flex={1}>
                    <ItemTitle>{offer.title}</ItemTitle>
                    <Body color="muted">
                      {offer.storeName} · {offer.categoryName} · {offer.city}
                    </Body>
                  </Stack>
                  <Badge tone="accent">
                    {offer.mode === "date_range" ? "إقامة" : "موعد"}
                  </Badge>
                </Row>
                {offer.summary ? <Body>{offer.summary}</Body> : null}
                <Body emphasis="strong">{offerPrice(offer)}</Body>
                <Button
                  variant="secondary"
                  disabled={loadingOffer !== null}
                  onPress={() => void openOffer(offer)}
                >
                  {loadingOffer === offer.id
                    ? "جارٍ فتح العرض…"
                    : "عرض التفاصيل والحجز"}
                </Button>
              </Card>
            ))
          )}
          <Button
            variant="ghost"
            disabled={busy}
            onPress={() => void refresh()}
          >
            تحديث العروض والحجوزات
          </Button>
        </Stack>
      )}
    </Stack>
  );
}

function Consent({
  checked,
  disabled,
  onPress,
}: {
  checked: boolean;
  disabled: boolean;
  onPress: () => void;
}) {
  return (
    <Pressable
      accessibilityRole="checkbox"
      accessibilityState={{ checked, disabled }}
      aria-checked={checked}
      disabled={disabled}
      onPress={onPress}
      style={({ pressed }) => ({
        minHeight: 44,
        justifyContent: "center",
        borderRadius: 8,
        opacity: disabled ? 0.55 : pressed ? 0.75 : 1,
      })}
    >
      <Row alignItems="center" gap="sm">
        <Body color={checked ? "accent" : "muted"}>{checked ? "☑" : "☐"}</Body>
        <Body>أوافق على مشاركة رقم هاتفي مع التاجر بخصوص هذا الطلب.</Body>
      </Row>
    </Pressable>
  );
}

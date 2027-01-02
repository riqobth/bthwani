import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Platform } from "react-native";
import {
  formatMoney,
  isDefiniteWriteRejection,
  parseMoneyInput,
  ServiceError,
  type CreateReservationBlockInput,
  type CreateReservationOfferInput,
  type MerchantReservation,
  type MerchantReservationOffer,
  type MerchantReservationWorkspace,
  type ProductClient,
  type RemoveReservationBlockInput,
  type ReservationTransitionInput,
  type Session,
  type UpdateReservationOfferInput,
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
  MetricTile,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { localTimeToUtc } from "./reservation-local-time";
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
import {
  isMerchantReservationCommand,
  type MerchantReservationCommand,
} from "./reservation-commands";

type OfferForm = {
  title: string;
  description: string;
  terms: string;
  mode: "date_range" | "appointment";
  duration: string;
  price: string;
  currency: "YER-SANAA" | "YER-ADEN";
  capacity: string;
  amenities: string;
  bookingDeposit: string;
  securityDeposit: string;
  securityDepositNote: string;
  weekendSurcharge: string;
};
const newOfferForm = (): OfferForm => ({
  title: "",
  description: "",
  terms: "",
  mode: "date_range",
  duration: "60",
  price: "",
  currency: "YER-SANAA",
  capacity: "1",
  amenities: "",
  bookingDeposit: "",
  securityDeposit: "",
  securityDepositNote: "",
  weekendSurcharge: "",
});

function stateLabel(state: MerchantReservation["state"]) {
  switch (state) {
    case "requested":
      return "طلب جديد";
    case "confirmed":
      return "مؤكد";
    case "declined":
      return "مرفوض";
    case "cancelled":
      return "ملغي";
  }
}

function reservationPriority(state: MerchantReservation["state"]) {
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

function formatRange(
  start: string,
  end: string,
  timeZone: string,
  dateOnly: boolean,
) {
  const options: Intl.DateTimeFormatOptions = {
    timeZone,
    dateStyle: "medium",
    ...(dateOnly ? {} : { timeStyle: "short" as const }),
  };
  try {
    return `${new Intl.DateTimeFormat("ar-YE", options).format(new Date(start))} – ${new Intl.DateTimeFormat("ar-YE", options).format(new Date(end))}`;
  } catch {
    return `${start} – ${end}`;
  }
}

function explain(error: unknown) {
  if (error instanceof ServiceError && error.status === 409)
    return "تغيرت بيانات الحجز أو التوفر. حدّث القائمة ثم أعد المحاولة.";
  if (error instanceof ServiceError && error.status === 403)
    return "لم تعد لديك صلاحية إدارة حجوزات هذا المتجر.";
  return "تعذر تنفيذ العملية. حدّث البيانات قبل المحاولة مجددًا.";
}

function reservationCommandSlot(
  client: ProductClient,
  session: Session,
  storeId: number,
) {
  const scope = client.context(session);
  if (!scope || !/^[a-f0-9]{64}$/.test(scope)) return null;
  try {
    return createCommandSlot<MerchantReservationCommand>({
      prefix: "bthwani.merchant.reservations.v1.",
      scope,
      entityKey: storeId,
      storage: Platform.OS === "web" ? webCommandStorage : nativeCommandStorage,
      environment:
        Platform.OS === "web"
          ? undefined
          : nativeCommandEnvironment(
              process.env.EXPO_PUBLIC_API_URL ?? "",
              process.env.EXPO_PUBLIC_IDENTITY_URL ?? "",
            ),
      validate: isMerchantReservationCommand,
      requestId: (command) => command.input.requestId,
    });
  } catch {
    return null;
  }
}

export function MerchantReservationsPanel({
  client,
  session,
  storeId,
  disabled = false,
}: {
  client: ProductClient;
  session: Session;
  storeId: number;
  disabled?: boolean;
}) {
  const slot = useMemo(
    () => reservationCommandSlot(client, session, storeId),
    [client, session, storeId],
  );
  const [workspace, setWorkspace] =
    useState<MerchantReservationWorkspace | null>(null);
  const [pending, setPending] = useState<
    MerchantReservationCommand | "unavailable" | null
  >(() => (slot ? slot.read() : "unavailable"));
  const [form, setForm] = useState<OfferForm>(newOfferForm);
  const [blockOfferId, setBlockOfferId] = useState<number | null>(null);
  const [blockStart, setBlockStart] = useState("");
  const [blockEnd, setBlockEnd] = useState("");
  const [blockQuantity, setBlockQuantity] = useState("1");
  const [declineReason, setDeclineReason] = useState("");
  const [decliningId, setDecliningId] = useState<number | null>(null);
  const [tab, setTab] = useState<"requests" | "offers" | "new">("requests");
  const [confirmCancel, setConfirmCancel] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [loadedOffset, setLoadedOffset] = useState(0);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const generation = useRef(0);
  const running = useRef(false);

  const load = useCallback(async () => {
    const current = ++generation.current;
    setError("");
    try {
      const value = await client.merchantReservationWorkspace(session, storeId, 0);
      if (current !== generation.current) return false;
      setWorkspace(value);
      setLoadedOffset(0);
      return true;
    } catch (reason) {
      if (current === generation.current) setError(explain(reason));
      return false;
    }
  }, [client, session, storeId]);

  const loadMore = useCallback(async () => {
    if (!workspace || loadingMore || workspace.nextAfter <= loadedOffset) return;
    const targetOffset = workspace.nextAfter;
    setLoadingMore(true);
    setError("");
    try {
      const next = await client.merchantReservationWorkspace(session, storeId, targetOffset);
      setWorkspace((current) => {
        if (!current) return next;
        const merged = new Map(current.reservations.map((item) => [item.id, item]));
        for (const item of next.reservations) merged.set(item.id, item);
        return {
          ...current,
          eligible: next.eligible,
          shoppingEnabled: next.shoppingEnabled,
          categoryId: next.categoryId,
          storeTimeZone: next.storeTimeZone,
          offers: next.offers,
          blocks: next.blocks,
          reservations: Array.from(merged.values()),
          nextAfter: next.nextAfter,
        };
      });
      setLoadedOffset(targetOffset);
    } catch (reason) {
      setError(explain(reason));
    } finally {
      setLoadingMore(false);
    }
  }, [client, session, storeId, workspace, loadingMore, loadedOffset]);

  useEffect(() => {
    void load();
    return () => {
      generation.current += 1;
    };
  }, [load]);

  function successText(command: MerchantReservationCommand) {
    switch (command.kind) {
      case "create_offer":
        return "نُشر العرض وأصبح ظاهرًا للعملاء.";
      case "update_offer":
        return command.input.state === "published"
          ? "تم نشر العرض للعملاء."
          : "تم إيقاف العرض عن الظهور للعملاء.";
      case "create_block":
        return "تم تحديث التوفر لهذا العرض.";
      case "remove_block":
        return "تمت إعادة هذه المدة إلى التوفر.";
      case "decision":
        return command.input.action === "confirm"
          ? "تم تأكيد الحجز."
          : command.input.action === "decline"
            ? "تم رفض الطلب."
            : "تم إلغاء الحجز.";
    }
  }

  async function sendCommand(command: MerchantReservationCommand) {
    if (running.current || disabled || !slot) return;
    running.current = true;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      switch (command.kind) {
        case "create_offer":
          await client.createMerchantReservationOffer(
            session,
            storeId,
            command.input,
          );
          break;
        case "update_offer":
          await client.updateMerchantReservationOffer(
            session,
            storeId,
            command.offerId,
            command.input,
          );
          break;
        case "create_block":
          await client.createMerchantReservationBlock(
            session,
            storeId,
            command.offerId,
            command.input,
          );
          break;
        case "remove_block":
          await client.removeMerchantReservationBlock(
            session,
            storeId,
            command.offerId,
            command.blockId,
            command.input,
          );
          break;
        case "decision":
          await client.decideMerchantReservation(
            session,
            storeId,
            command.reservationId,
            command.input,
          );
          break;
      }
      slot.remove(command.input.requestId);
      setPending(slot.read());
      if (command.kind === "create_offer") setForm(newOfferForm());
      if (command.kind === "decision" && command.input.action === "decline")
        setDeclineReason("");
      const refreshed = await load();
      setNotice(
        refreshed
          ? successText(command)
          : "تم تنفيذ العملية، لكن تعذر تحديث العرض الحالي. أعد تحميل البيانات.",
      );
    } catch (reason) {
      if (isDefiniteWriteRejection(reason)) {
        slot.remove(command.input.requestId);
        setPending(slot.read());
        await load();
        setError(explain(reason));
      } else {
        setPending(command);
        setError("لم نتأكد من نتيجة العملية. أعد محاولة العملية نفسها بأمان.");
      }
    } finally {
      running.current = false;
      setBusy(false);
    }
  }

  function enqueue(command: MerchantReservationCommand) {
    if (!slot || pending === "unavailable") {
      setError("تعذر حفظ محاولة آمنة. لم يُرسل الطلب.");
      return;
    }
    if (!supportsMerchantRequestId()) {
      setError("تعذر إنشاء معرّف آمن للعملية على هذا الجهاز.");
      return;
    }
    if (!slot.write(command)) {
      setPending(slot.read());
      setError("توجد عملية سابقة تحتاج إلى استعادة نتيجتها أولًا.");
      return;
    }
    setPending(command);
    void sendCommand(command);
  }

  function createOffer() {
    if (!workspace?.eligible || workspace.categoryId === null) return;
    const price = parseMoneyInput(form.price, form.currency),
      capacity = Number(form.capacity),
      duration = Number(form.duration);
    const bookingDeposit = form.bookingDeposit.trim() ? parseMoneyInput(form.bookingDeposit, form.currency) : null;
    const securityDeposit = form.securityDeposit.trim() ? parseMoneyInput(form.securityDeposit, form.currency) : null;
    const weekendSurcharge = form.weekendSurcharge.trim() ? parseMoneyInput(form.weekendSurcharge, form.currency) : null;
    const amenities = form.amenities
      .split(/[،,]/)
      .map((item) => item.trim())
      .filter((item) => item.length > 0)
      .slice(0, 30);
    if (
      !form.title.trim() ||
      !form.terms.trim() ||
      price === null ||
      (form.bookingDeposit.trim() && bookingDeposit === null) ||
      (form.securityDeposit.trim() && securityDeposit === null) ||
      (form.weekendSurcharge.trim() && weekendSurcharge === null) ||
      !Number.isSafeInteger(capacity) ||
      capacity < 1 ||
      capacity > 1_000_000 ||
      (form.mode === "appointment" &&
        (!Number.isSafeInteger(duration) || duration < 1 || duration > 1440))
    ) {
      setError("أكمل اسم العرض والشروط والسعر والسعة، وتأكد من مدة الموعد والمبالغ الإضافية.");
      return;
    }
    const input: CreateReservationOfferInput = {
      requestId: merchantRequestId(),
      title: form.title.trim(),
      description: form.description.trim(),
      terms: form.terms.trim(),
      categoryId: workspace.categoryId,
      mode: form.mode,
      appointmentDurationMinutes:
        form.mode === "appointment" ? duration : null,
      priceUnit:
        form.mode === "date_range"
          ? "day"
          : duration % 60 === 0
            ? "hour"
            : "booking",
      unitPriceMinor: price,
      currency: form.currency,
      capacity,
      state: "published",
      ...(amenities.length > 0 ? { amenities } : {}),
      ...(bookingDeposit !== null ? { bookingDepositMinor: bookingDeposit } : {}),
      ...(securityDeposit !== null ? { securityDepositMinor: securityDeposit } : {}),
      ...(form.securityDepositNote.trim() ? { securityDepositNote: form.securityDepositNote.trim() } : {}),
      ...(weekendSurcharge !== null ? { weekendSurchargeMinor: weekendSurcharge } : {}),
    };
    enqueue({ kind: "create_offer", input });
  }

  function toggleOffer(offer: MerchantReservationOffer) {
    const input: UpdateReservationOfferInput = {
      requestId: merchantRequestId(),
      expectedRevision: offer.revision,
      title: offer.title,
      description: offer.description,
      terms: offer.terms,
      categoryId: offer.categoryId,
      mode: offer.mode,
      appointmentDurationMinutes: offer.appointmentDurationMinutes,
      priceUnit: offer.priceUnit,
      unitPriceMinor: offer.unitPriceMinor,
      currency: offer.currency,
      capacity: offer.capacity,
      state: offer.state === "published" ? "paused" : "published",
    };
    enqueue({ kind: "update_offer", offerId: offer.id, input });
  }

  function addBlock() {
    const offer = workspace?.offers.find((item) => item.id === blockOfferId);
    const quantity = Number(blockQuantity);
    if (
      !offer ||
      !workspace?.storeTimeZone ||
      !Number.isSafeInteger(quantity) ||
      quantity < 1 ||
      quantity > offer.capacity
    ) {
      setError("اختر عرضًا وأدخل كمية صحيحة ضمن سعة العرض.");
      return;
    }
    const startsAtUtc = localTimeToUtc(blockStart, workspace.storeTimeZone);
    const endsAtUtc = localTimeToUtc(blockEnd, workspace.storeTimeZone);
    if (
      !startsAtUtc ||
      !endsAtUtc ||
      Date.parse(endsAtUtc) <= Date.parse(startsAtUtc)
    ) {
      setError("أدخل وقت بداية ونهاية صحيحين حسب توقيت المتجر.");
      return;
    }
    const input: CreateReservationBlockInput = {
      requestId: merchantRequestId(),
      startsAtUtc,
      endsAtUtc,
      quantity,
      expectedAvailabilityRevision: offer.availabilityRevision,
    };
    enqueue({ kind: "create_block", offerId: offer.id, input });
  }

  function removeBlock(block: MerchantReservationWorkspace["blocks"][number]) {
    const offer = workspace?.offers.find((item) => item.id === block.offerId);
    if (!offer) return;
    const input: RemoveReservationBlockInput = {
      requestId: merchantRequestId(),
      expectedRevision: block.revision,
      expectedAvailabilityRevision: offer.availabilityRevision,
    };
    enqueue({
      kind: "remove_block",
      offerId: block.offerId,
      blockId: block.id,
      input,
    });
  }

  function decide(
    reservation: MerchantReservation,
    action: "confirm" | "decline" | "cancel",
  ) {
    if (action === "decline" && !declineReason.trim()) {
      setError("اكتب سببًا مختصرًا لرفض الطلب.");
      return;
    }
    const input: ReservationTransitionInput = {
      requestId: merchantRequestId(),
      expectedRevision: reservation.revision,
      action,
      reason: action === "decline" ? declineReason.trim() : "",
    };
    enqueue({ kind: "decision", reservationId: reservation.id, input });
  }

  const controlsLocked =
    busy || disabled || pending !== null || !slot || !supportsMerchantRequestId();
  const pendingControls =
    pending === "unavailable" || !slot ? (
      <Banner tone="warning" role="alert">
        تعذر الوصول إلى محاولة الحجز المحفوظة. لم يُرسل طلب جديد.
      </Banner>
    ) : pending ? (
      <Stack gap="xs">
        <Banner tone="warning" role="alert">
          توجد عملية لم نتأكد من نتيجتها.
        </Banner>
        <Button
          variant="secondary"
          disabled={busy || disabled}
          onPress={() => void sendCommand(pending)}
        >
          إعادة تأكيد العملية نفسها
        </Button>
      </Stack>
    ) : null;

  if (!workspace)
    return (
      <Stack gap="md">
        {pendingControls}
        {error ? (
          <Banner tone="warning">{error}</Banner>
        ) : (
          <Body color="muted">جارٍ تحميل بيانات الحجوزات…</Body>
        )}
        <Button disabled={busy || disabled} onPress={() => void load()}>
          إعادة تحميل الحجوزات
        </Button>
      </Stack>
    );

  if ((!workspace.eligible || workspace.categoryId === null) && !workspace.reservations.length && !workspace.offers.length)
    return (
      <Stack gap="md">
        {pendingControls}
        <EmptyState title="الحجوزات غير مفعّلة لهذا المتجر"
          description="تظهر أدوات الحجوزات بعد اعتماد نشاط الحجوزات للمتجر." />
      </Stack>
    );

  const activeOffers = workspace.offers.filter(
    (offer) => offer.state !== "draft",
  );
  const orderedReservations = [...workspace.reservations].sort(
    (first, second) =>
      reservationPriority(first.state) - reservationPriority(second.state),
  );
  const pendingCount = orderedReservations.filter((r) => r.state === "requested").length;
  const confirmedCount = orderedReservations.filter((r) => r.state === "confirmed").length;
  const publishedCount = activeOffers.filter((o) => o.state === "published").length;
  return (
    <Stack gap="lg" testID="merchant-reservations-workspace">
      <Stack gap="xs">
        <SectionTitle>العروض والحجوزات</SectionTitle>
        <Body color="muted">
          أدر عروض هذا المتجر، وراجع طلبات العملاء وقراراتها. طلب الحجز لا يخصم
          مبلغًا.
        </Body>
      </Stack>
      <Row gap="sm" flexWrap="wrap">
        <Stack flex={1}><MetricTile label="طلبات معلقة" value={pendingCount} tone={pendingCount > 0 ? "warning" : "neutral"} /></Stack>
        <Stack flex={1}><MetricTile label="حجوزات مؤكدة" value={confirmedCount} tone={confirmedCount > 0 ? "success" : "neutral"} /></Stack>
        <Stack flex={1}><MetricTile label="عروض منشورة" value={publishedCount} tone="accent" /></Stack>
      </Row>
      <Row gap="xs" flexWrap="wrap">
        <Button compact selected={tab === "requests"} variant={tab === "requests" ? "tonal" : "secondary"} onPress={() => setTab("requests")}>
          {`الطلبات${pendingCount > 0 ? ` (${pendingCount})` : ""}`}
        </Button>
        <Button compact selected={tab === "offers"} variant={tab === "offers" ? "tonal" : "secondary"} onPress={() => setTab("offers")}>
          {`عروضي (${activeOffers.length})`}
        </Button>
        {workspace.eligible ? (
          <Button compact selected={tab === "new"} variant={tab === "new" ? "tonal" : "secondary"} onPress={() => setTab("new")}>
            + عرض جديد
          </Button>
        ) : null}
      </Row>
      {notice ? <Banner tone="success">{notice}</Banner> : null}
      {error ? <Banner tone="warning">{error}</Banner> : null}
      {!workspace.eligible ? (
        <Banner tone="info">
          استقبال طلبات الحجز الجديدة متوقف حاليًا لهذا المتجر. تبقى السجلات السابقة متاحة للمتابعة والرفض أو الإلغاء عند الحاجة.
        </Banner>
      ) : null}
      {pendingControls}

      {tab === "requests" ? <Stack gap="md">
        <SectionTitle>طلبات الحجوزات</SectionTitle>
        {orderedReservations.length === 0 ? (
          <EmptyState
            title="لا توجد طلبات حجز بعد"
            description="ستظهر هنا عند إرسال عميل طلبًا لأحد عروضك."
          />
        ) : (
          orderedReservations.map((reservation) => (
            <Card
              key={reservation.id}
              testID={`merchant-reservation-${reservation.id}`}
              padding="md"
              gap="sm"
            >
              <Row alignItems="center" justifyContent="space-between" gap="sm">
                <Stack flex={1} gap="xxs">
                  <ItemTitle>طلب #{reservation.id}</ItemTitle>
                  <Body color="muted">
                    العرض #{reservation.offerId} ·{" "}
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
                    reservation.state === "requested"
                      ? "warning"
                      : reservation.state === "confirmed"
                        ? "success"
                        : "neutral"
                  }
                >
                  {stateLabel(reservation.state)}
                </Badge>
              </Row>
              {reservation.contactName ? (
                <Body>
                  {reservation.contactName} · {reservation.contactPhone}
                </Body>
              ) : null}
              <Body>
                {formatMoney(reservation.totalMinor, reservation.currency)} ·
                الكمية {reservation.quantity}
              </Body>
              {reservation.state === "requested" ? (
                decliningId === reservation.id ? (
                  <Stack gap="xs">
                    <Field
                      label="سبب الرفض عند الحاجة"
                      value={declineReason}
                      onChangeText={setDeclineReason}
                      disabled={controlsLocked}
                      maxLength={500}
                    />
                    <Row gap="sm">
                      <Button
                        flex={1}
                        variant="danger"
                        disabled={controlsLocked}
                        onPress={() => {
                          decide(reservation, "decline");
                          setDecliningId(null);
                        }}
                      >
                        تأكيد الرفض
                      </Button>
                      <Button
                        flex={1}
                        variant="secondary"
                        disabled={controlsLocked}
                        onPress={() => {
                          setDecliningId(null);
                          setDeclineReason("");
                        }}
                      >
                        رجوع
                      </Button>
                    </Row>
                  </Stack>
                ) : (
                  <Row gap="sm">
                    {workspace.eligible ? (
                      <Button
                        flex={1}
                        compact
                        variant="primary"
                        disabled={controlsLocked}
                        onPress={() => decide(reservation, "confirm")}
                      >
                        تأكيد الحجز
                      </Button>
                    ) : null}
                    <Button
                      flex={1}
                      compact
                      variant="secondary"
                      disabled={controlsLocked}
                      onPress={() => {
                        setDecliningId(reservation.id);
                        setDeclineReason("");
                      }}
                    >
                      رفض الطلب
                    </Button>
                  </Row>
                )
              ) : reservation.state === "confirmed" ? (
                confirmCancel === reservation.id ? (
                  <Row gap="sm">
                    <Button
                      variant="danger"
                      disabled={controlsLocked}
                      onPress={() => {
                        decide(reservation, "cancel");
                        setConfirmCancel(null);
                      }}
                    >
                      تأكيد الإلغاء
                    </Button>
                    <Button
                      variant="secondary"
                      disabled={controlsLocked}
                      onPress={() => setConfirmCancel(null)}
                    >
                      رجوع
                    </Button>
                  </Row>
                ) : (
                  <Button
                    compact
                    variant="secondary"
                    disabled={controlsLocked}
                    onPress={() => setConfirmCancel(reservation.id)}
                  >
                    إلغاء الحجز
                  </Button>
                )
              ) : null}
            </Card>
          ))
        )}
        {workspace.nextAfter > loadedOffset ? (
          <Button
            variant="secondary"
            disabled={busy || disabled || loadingMore}
            onPress={() => void loadMore()}
          >
            {loadingMore ? "جارٍ التحميل…" : "عرض المزيد من الحجوزات"}
          </Button>
        ) : null}
        <Button
          compact
          variant="secondary"
          disabled={busy || disabled || loadingMore}
          onPress={() => void load()}
        >
          تحديث الحجوزات
        </Button>
      </Stack> : null}

      {workspace.eligible && tab === "new" ? (
      <Card padding="lg" gap="md">
        <SectionTitle>إضافة عرض</SectionTitle>
        <Field
          label="اسم العرض"
          value={form.title}
          onChangeText={(title) => setForm((value) => ({ ...value, title }))}
          disabled={controlsLocked}
          maxLength={120}
        />
        <Field
          label="وصف العرض"
          value={form.description}
          onChangeText={(description) =>
            setForm((value) => ({ ...value, description }))
          }
          disabled={controlsLocked}
          multiline
          numberOfLines={3}
          maxLength={5000}
        />
        <Field
          label="الشروط"
          value={form.terms}
          onChangeText={(terms) => setForm((value) => ({ ...value, terms }))}
          disabled={controlsLocked}
          multiline
          numberOfLines={3}
          maxLength={5000}
        />
        <Row gap="sm" flexWrap="wrap">
          <Button
            selected={form.mode === "date_range"}
            variant={form.mode === "date_range" ? "tonal" : "secondary"}
            disabled={controlsLocked}
            onPress={() =>
              setForm((value) => ({ ...value, mode: "date_range" }))
            }
          >
            إقامة بعدة أيام
          </Button>
          <Button
            selected={form.mode === "appointment"}
            variant={form.mode === "appointment" ? "tonal" : "secondary"}
            disabled={controlsLocked}
            onPress={() =>
              setForm((value) => ({ ...value, mode: "appointment" }))
            }
          >
            موعد بمدة
          </Button>
        </Row>
        {form.mode === "appointment" ? (
          <Field
            label="مدة الموعد بالدقائق"
            value={form.duration}
            onChangeText={(duration) =>
              setForm((value) => ({ ...value, duration }))
            }
            disabled={controlsLocked}
            keyboardType="number-pad"
          />
        ) : null}
        <Row gap="sm" flexWrap="wrap">
          <Button
            selected={form.currency === "YER-SANAA"}
            variant={form.currency === "YER-SANAA" ? "tonal" : "secondary"}
            disabled={controlsLocked}
            onPress={() => setForm((value) => ({ ...value, currency: "YER-SANAA" }))}
          >
            ر.ي قديم
          </Button>
          <Button
            selected={form.currency === "YER-ADEN"}
            variant={form.currency === "YER-ADEN" ? "tonal" : "secondary"}
            disabled={controlsLocked}
            onPress={() => setForm((value) => ({ ...value, currency: "YER-ADEN" }))}
          >
            ر.ي جديد
          </Button>
        </Row>
        <Field
          label={
            form.mode === "date_range"
              ? `السعر لكل يوم (${form.currency === "YER-SANAA" ? "ر.ي قديم" : "ر.ي جديد"})`
              : `السعر لكل موعد أو ساعة (${form.currency === "YER-SANAA" ? "ر.ي قديم" : "ر.ي جديد"})`
          }
          value={form.price}
          onChangeText={(price) => setForm((value) => ({ ...value, price }))}
          disabled={controlsLocked}
          keyboardType="decimal-pad"
          hint="اكتب المبلغ بالريال، مثل 28000."
        />
        <Field
          label="وسائل الراحة والمرافق (اختياري)"
          placeholder="مسبح كبار، جاكوزي، حديقة، ألعاب أطفال"
          value={form.amenities}
          onChangeText={(amenities) => setForm((value) => ({ ...value, amenities }))}
          disabled={controlsLocked}
          hint="افصل بين كل مرفق بفاصلة."
        />
        <Field
          label={`العربون (اختياري · ${form.currency === "YER-SANAA" ? "ر.ي قديم" : "ر.ي جديد"})`}
          value={form.bookingDeposit}
          onChangeText={(bookingDeposit) => setForm((value) => ({ ...value, bookingDeposit }))}
          disabled={controlsLocked}
          keyboardType="decimal-pad"
        />
        <Field
          label={`التأمين على الممتلكات (اختياري · ${form.currency === "YER-SANAA" ? "ر.ي قديم" : "ر.ي جديد"})`}
          value={form.securityDeposit}
          onChangeText={(securityDeposit) => setForm((value) => ({ ...value, securityDeposit }))}
          disabled={controlsLocked}
          keyboardType="decimal-pad"
        />
        <Field
          label="ملاحظة الضمان العيني عند الوصول (اختياري)"
          placeholder="مثل: أو خاتم ذهب يُرجَع عند المغادرة"
          value={form.securityDepositNote}
          onChangeText={(securityDepositNote) => setForm((value) => ({ ...value, securityDepositNote }))}
          disabled={controlsLocked}
          maxLength={240}
        />
        <Field
          label={`زيادة الخميس والجمعة (اختياري · ${form.currency === "YER-SANAA" ? "ر.ي قديم" : "ر.ي جديد"})`}
          value={form.weekendSurcharge}
          onChangeText={(weekendSurcharge) => setForm((value) => ({ ...value, weekendSurcharge }))}
          disabled={controlsLocked}
          keyboardType="decimal-pad"
        />
        <Field
          label="السعة المتاحة لهذا العرض"
          value={form.capacity}
          onChangeText={(capacity) =>
            setForm((value) => ({ ...value, capacity }))
          }
          disabled={controlsLocked}
          keyboardType="number-pad"
          hint="تُدار السعة لكل عرض، ولا تُشاركها العروض الأخرى."
        />
        <Button
          variant="primary"
          disabled={controlsLocked}
          onPress={createOffer}
        >
          نشر العرض
        </Button>
      </Card>
      ) : null}

      {tab === "offers" ? <Stack gap="md">
        <SectionTitle>عروضي</SectionTitle>
        {activeOffers.length === 0 ? (
          <EmptyState
            title="لا توجد عروض بعد"
            description="أضف عرضًا ليظهر في تطبيق العميل ضمن فئته."
          />
        ) : (
          activeOffers.map((offer) => (
            <Card
              key={offer.id}
              testID={`merchant-reservation-offer-${offer.id}`}
              padding="md"
              gap="sm"
            >
              <Row alignItems="center" justifyContent="space-between" gap="sm">
                <Stack flex={1} gap="xxs">
                  <ItemTitle>{offer.title}</ItemTitle>
                  <Body color="muted">
                    {offer.mode === "date_range"
                      ? "حسب الأيام"
                      : `موعد · ${offer.appointmentDurationMinutes} دقيقة`}{" "}
                    · السعة {offer.capacity}
                  </Body>
                </Stack>
                <Badge
                  tone={offer.state === "published" ? "success" : "neutral"}
                >
                  {offer.state === "published" ? "منشور" : "متوقف"}
                </Badge>
              </Row>
              <Body>
                {formatMoney(offer.unitPriceMinor, offer.currency)} ·{" "}
                {offer.priceUnit === "day"
                  ? "لليوم"
                  : offer.priceUnit === "hour"
                    ? "للساعة"
                    : "للحجز"}
              </Body>
              {offer.state === "published" || workspace.eligible ? (
                <Button
                  variant="secondary"
                  disabled={controlsLocked}
                  onPress={() => toggleOffer(offer)}
                >
                  {offer.state === "published"
                    ? "إيقاف العرض"
                    : "إعادة نشر العرض"}
                </Button>
              ) : null}
              {offer.state === "published" ? (
                <Button
                  compact
                  variant="secondary"
                  disabled={controlsLocked}
                  onPress={() =>
                    setBlockOfferId(blockOfferId === offer.id ? null : offer.id)
                  }
                >
                  {blockOfferId === offer.id
                    ? "إغلاق إدارة المواعيد"
                    : "حظر مدة غير متاحة"}
                </Button>
              ) : null}
              {blockOfferId === offer.id ? (
                <Card padding="md" gap="sm">
                  <Body color="muted">
                    الأوقات بتوقيت {workspace.storeTimeZone}. الحظر ينطبق على
                    هذا العرض فقط.
                  </Body>
                  <Field
                    label="بداية الفترة غير المتاحة"
                    placeholder="YYYY-MM-DDTHH:MM"
                    value={blockStart}
                    onChangeText={setBlockStart}
                    disabled={controlsLocked}
                    autoCapitalize="none"
                  />
                  <Field
                    label="نهاية الفترة غير المتاحة"
                    placeholder="YYYY-MM-DDTHH:MM"
                    value={blockEnd}
                    onChangeText={setBlockEnd}
                    disabled={controlsLocked}
                    autoCapitalize="none"
                  />
                  <Field
                    label="عدد الوحدات المحظورة"
                    value={blockQuantity}
                    onChangeText={setBlockQuantity}
                    disabled={controlsLocked}
                    keyboardType="number-pad"
                  />
                  <Button
                    variant="secondary"
                    disabled={controlsLocked}
                    onPress={addBlock}
                  >
                    حفظ الفترة غير المتاحة
                  </Button>
                  {workspace.blocks
                    .filter(
                      (block) => block.offerId === offer.id && block.active,
                    )
                    .map((block) => (
                      <Row
                        key={block.id}
                        alignItems="center"
                        justifyContent="space-between"
                        gap="sm"
                      >
                        <Body>
                          {workspace.storeTimeZone
                            ? formatRange(
                                block.startsAtUtc,
                                block.endsAtUtc,
                                workspace.storeTimeZone,
                                offer.mode === "date_range",
                              )
                            : "المنطقة الزمنية للمتجر غير متاحة"}{" "}
                          · {block.quantity} وحدة
                        </Body>
                        <Button
                          compact
                          variant="secondary"
                          disabled={controlsLocked}
                          onPress={() => removeBlock(block)}
                        >
                          إزالة
                        </Button>
                      </Row>
                    ))}
                </Card>
              ) : null}
            </Card>
          ))
        )}
      </Stack> : null}

    </Stack>
  );
}

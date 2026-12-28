import { useCallback, useEffect, useState } from "react";
import { router } from "expo-router";
import {
  formatMoney,
  productClient,
  ServiceError,
  type DraftOrder,
  type Session,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { DeliveryBoard } from "@bthwani/ui/delivery-board";
import { formatProductDateTime } from "@bthwani/ui/shared/product-date-time";
import { openOrderReceipt } from "./CustomerOrderReceipt";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const statusLabels: Record<DraftOrder["status"], string> = {
  open: "مفتوحة · بانتظار موافقتك",
  expired: "منتهية الصلاحية",
  cancelled: "ملغاة",
  converted: "تم تأكيدها وتحويلها إلى طلب",
};

const statusTone: Record<
  DraftOrder["status"],
  "warning" | "neutral" | "success"
> = {
  open: "warning",
  expired: "neutral",
  cancelled: "neutral",
  converted: "success",
};

function newRequestId(): string {
  if (typeof globalThis.crypto?.randomUUID === "function") {
    return globalThis.crypto.randomUUID();
  }
  return "00000000-0000-4000-8000-000000000001";
}

function DraftOrderBody({
  token,
  client,
  session,
}: {
  token: string;
  client: ReturnType<typeof productClient>;
  session?: Session;
}) {
  const [draft, setDraft] = useState<DraftOrder | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [handoverMethod, setHandoverMethod] = useState<"pickup" | "delivery">(
    "pickup",
  );
  const [deliveryAddress, setDeliveryAddress] = useState("");
  const [recipientName, setRecipientName] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [requestId, setRequestId] = useState<string>(() => newRequestId());
  const [actionError, setActionError] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (!uuidPattern.test(token)) {
      setError("رابط مسودة الطلب غير صالح.");
      setLoading(false);
      return;
    }
    setLoading(true);
    setError(null);
    try {
      const value = await client.getDraftOrderByToken(token);
      setDraft(value);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 404) {
        setError("مسودة الطلب غير موجودة أو انتهى رابطها.");
      } else {
        setError("تعذر تحميل مسودة الطلب. أعد المحاولة.");
      }
    } finally {
      setLoading(false);
    }
  }, [client, token]);

  useEffect(() => {
    void load();
  }, [load]);

  async function confirm() {
    if (!session || !draft || draft.status !== "open" || submitting) return;
    if (handoverMethod === "delivery" && !deliveryAddress.trim()) {
      setActionError("أدخل عنوان التوصيل قبل تأكيد الطلب.");
      return;
    }
    setSubmitting(true);
    setActionError(null);
    try {
      const result = await client.confirmDraftOrder(session, token, {
        requestId,
        handoverMethod,
        ...(handoverMethod === "delivery"
          ? {
              deliveryAddress: deliveryAddress.trim(),
              ...(recipientName.trim()
                ? { recipientName: recipientName.trim() }
                : {}),
              deliverySource: "bthwani" as const,
            }
          : {}),
      });
      openOrderReceipt(result.orderId);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setRequestId(newRequestId());
        setActionError("تغيّرت حالة المسودة أو تم تأكيدها مسبقًا. حدّث الصفحة.");
        await load();
      } else if (err instanceof ServiceError && err.status === 400) {
        setActionError("تحقق من بيانات الاستلام أو التوصيل ثم أعد المحاولة.");
      } else {
        setActionError(
          "تعذر تأكيد المسودة الآن. يمكنك إعادة المحاولة بنفس المرجع.",
        );
      }
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <Stack gap="md" testID="customer-draft-order-review">
      <Card gap="sm">
        <Row
          justifyContent="space-between"
          alignItems="center"
          gap="sm"
          flexWrap="wrap"
        >
          <SectionTitle>مراجعة مسودة الطلب</SectionTitle>
          <Button
            compact
            variant="ghost"
            disabled={loading || submitting}
            onPress={() => void load()}
          >
            تحديث
          </Button>
        </Row>
        <Banner tone="info" role="status">
          هذه المسودة لا تحجز أي مخزون أو مال قبل موافقتك وتأكيد الطلب.
        </Banner>
        {loading ? (
          <Body color="muted">جارٍ تحميل تفاصيل المسودة…</Body>
        ) : error ? (
          <Stack gap="sm">
            <Banner tone="warning" role="alert">
              {error}
            </Banner>
            <Button variant="secondary" onPress={() => router.replace("/")}>
              تصفح المتاجر
            </Button>
          </Stack>
        ) : draft ? (
          <Stack gap="md">
            <Row
              justifyContent="space-between"
              alignItems="center"
              gap="sm"
              flexWrap="wrap"
            >
              <Body emphasis="strong">{draft.storeName}</Body>
              <Badge tone={statusTone[draft.status]}>
                {statusLabels[draft.status]}
              </Badge>
            </Row>
            <Body color="muted">
              {`رقم المسودة #${draft.id} · صالحة حتى ${formatProductDateTime(draft.expiresAt)}`}
            </Body>
            {draft.note ? (
              <Banner tone="info">{`ملاحظة المتجر: ${draft.note}`}</Banner>
            ) : null}
            <Stack gap="xs">
              <SectionTitle>الأصناف</SectionTitle>
              {draft.items.map((item) => (
                <Row
                  key={item.itemId}
                  justifyContent="space-between"
                  alignItems="center"
                  gap="sm"
                >
                  <Body>{`${item.title} × ${item.quantity}`}</Body>
                  <Body emphasis="strong">
                    {formatMoney(item.lineTotalMinor, draft.currency)}
                  </Body>
                </Row>
              ))}
              <Row
                justifyContent="space-between"
                alignItems="center"
                gap="sm"
              >
                <Body emphasis="strong">الإجمالي الفرعي</Body>
                <Body emphasis="strong">
                  {formatMoney(draft.subtotalMinor, draft.currency)}
                </Body>
              </Row>
            </Stack>
            {draft.status === "converted" && draft.convertedOrderId ? (
              <Button
                variant="primary"
                onPress={() => openOrderReceipt(draft.convertedOrderId!)}
              >
                عرض إيصال الطلب المؤكد
              </Button>
            ) : draft.status === "open" ? (
              session ? (
                <Stack gap="sm">
                  <SectionTitle>طريقة الاستلام</SectionTitle>
                  <Row gap="sm" flexWrap="wrap">
                    <Button
                      compact
                      variant={
                        handoverMethod === "pickup" ? "tonal" : "secondary"
                      }
                      selected={handoverMethod === "pickup"}
                      disabled={submitting}
                      onPress={() => setHandoverMethod("pickup")}
                    >
                      استلام من المتجر
                    </Button>
                    <Button
                      compact
                      variant={
                        handoverMethod === "delivery" ? "tonal" : "secondary"
                      }
                      selected={handoverMethod === "delivery"}
                      disabled={submitting}
                      onPress={() => setHandoverMethod("delivery")}
                    >
                      توصيل
                    </Button>
                  </Row>
                  {handoverMethod === "delivery" ? (
                    <Stack gap="xs">
                      <Field
                        aria-label="عنوان التوصيل"
                        placeholder="أدخل عنوان التوصيل"
                        value={deliveryAddress}
                        onChangeText={setDeliveryAddress}
                        disabled={submitting}
                      />
                      <Field
                        aria-label="اسم المستلم (اختياري)"
                        placeholder="اسم المستلم (اختياري)"
                        value={recipientName}
                        onChangeText={setRecipientName}
                        disabled={submitting}
                      />
                    </Stack>
                  ) : null}
                  {actionError ? (
                    <Banner tone="warning" role="alert">
                      {actionError}
                    </Banner>
                  ) : null}
                  <Button
                    variant="primary"
                    disabled={submitting}
                    onPress={() => void confirm()}
                  >
                    {submitting ? "جارٍ التأكيد…" : "تأكيد الطلب"}
                  </Button>
                </Stack>
              ) : (
                <Banner tone="info" role="status">
                  سجّل الدخول لتأكيد مسودة الطلب وإتمامها.
                </Banner>
              )
            ) : null}
          </Stack>
        ) : null}
      </Card>
    </Stack>
  );
}

function GuestDraftOrderPreview({
  token,
  onSignIn,
}: {
  token: string;
  onSignIn: () => void;
}) {
  const [client] = useState(() =>
    typeof window !== "undefined"
      ? productClient(window.location.origin, window.location.origin, "browser")
      : null,
  );
  const [draft, setDraft] = useState<DraftOrder | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!client) return;
    if (!uuidPattern.test(token)) {
      setError("رابط مسودة الطلب غير صالح.");
      setLoading(false);
      return;
    }
    let active = true;
    setLoading(true);
    setError(null);
    void client
      .getDraftOrderByToken(token)
      .then((value) => {
        if (active) setDraft(value);
      })
      .catch((err) => {
        if (!active) return;
        if (err instanceof ServiceError && err.status === 404) {
          setError("مسودة الطلب غير موجودة أو انتهى رابطها.");
        } else {
          setError("تعذر تحميل مسودة الطلب. أعد المحاولة.");
        }
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [client, token]);

  return (
    <Stack gap="md" padding="lg" testID="customer-draft-order-guest-preview">
      <Card gap="sm">
        <SectionTitle>مراجعة مسودة الطلب</SectionTitle>
        <Banner tone="info" role="status">
          هذه المسودة لا تحجز أي مخزون أو مال قبل موافقتك وتأكيد الطلب.
        </Banner>
        {loading ? (
          <Body color="muted">جارٍ تحميل تفاصيل المسودة…</Body>
        ) : error ? (
          <Banner tone="warning" role="alert">
            {error}
          </Banner>
        ) : draft ? (
          <Stack gap="sm">
            <Row
              justifyContent="space-between"
              alignItems="center"
              gap="sm"
              flexWrap="wrap"
            >
              <Body emphasis="strong">{draft.storeName}</Body>
              <Badge tone={statusTone[draft.status]}>
                {statusLabels[draft.status]}
              </Badge>
            </Row>
            <Body color="muted">
              {`رقم المسودة #${draft.id} · صالحة حتى ${formatProductDateTime(draft.expiresAt)}`}
            </Body>
            {draft.note ? (
              <Banner tone="info">{`ملاحظة المتجر: ${draft.note}`}</Banner>
            ) : null}
            {draft.items.map((item) => (
              <Row
                key={item.itemId}
                justifyContent="space-between"
                alignItems="center"
                gap="sm"
              >
                <Body>{`${item.title} × ${item.quantity}`}</Body>
                <Body emphasis="strong">
                  {formatMoney(item.lineTotalMinor, draft.currency)}
                </Body>
              </Row>
            ))}
            <Row justifyContent="space-between" alignItems="center" gap="sm">
              <Body emphasis="strong">الإجمالي الفرعي</Body>
              <Body emphasis="strong">
                {formatMoney(draft.subtotalMinor, draft.currency)}
              </Body>
            </Row>
          </Stack>
        ) : null}
        <Row gap="sm" flexWrap="wrap">
          {draft?.status === "open" ? (
            <Button variant="primary" onPress={onSignIn}>
              تسجيل الدخول لتأكيد الطلب
            </Button>
          ) : null}
          <Button variant="secondary" onPress={() => router.replace("/")}>
            تصفح المتاجر
          </Button>
        </Row>
      </Card>
    </Stack>
  );
}

export function DraftOrderReview({
  token,
  onLogout,
}: {
  token: string;
  onLogout: () => void;
}) {
  const [authRequested, setAuthRequested] = useState(false);
  if (!authRequested && typeof window !== "undefined") {
    return (
      <GuestDraftOrderPreview
        token={token}
        onSignIn={() => setAuthRequested(true)}
      />
    );
  }
  return (
    <DeliveryBoard<null>
      workspacePage
      enrollmentRole="customer"
      title="مسودة طلب"
      subtitle="راجع الأصناف والسعر قبل تأكيد الطلب."
      empty=""
      load={async () => [null]}
      onLogout={onLogout}
      render={(_rows, _send, _busy, _commit, reader) => (
        <DraftOrderBody
          key={token}
          token={token}
          client={reader.client}
          session={reader.scope ? reader.session : undefined}
        />
      )}
    />
  );
}

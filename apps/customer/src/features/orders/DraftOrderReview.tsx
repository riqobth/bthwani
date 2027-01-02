import {
  type CustomerAddress,
  type DraftOrder,
  formatMoney,
  type HandoverMethod,
  productClient,
  type ReviewedCheckout,
  ServiceError,
  type Session,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import { DeliveryBoard } from "@bthwani/ui/delivery-board";
import { useDeviceActionVerification } from "@bthwani/ui/device-action";
import { formatProductDateTime } from "@bthwani/ui/shared/product-date-time";
import { uuid } from "expo";
import { router } from "expo-router";
import { useCallback, useEffect, useState } from "react";
import { type Cart, reviewCart } from "../cart/cart";
import {
  CartReview,
  type CheckoutChoice,
  useCartReviewDraft,
} from "../checkout/CartReview";
import { recoverCheckoutReceipt } from "../checkout/recover-checkout";
import { useStorePolicyReview } from "../checkout/StorePolicyReview";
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

type Client = ReturnType<typeof productClient>;

function ReviewedDraft({
  draft,
  client,
  session,
  scope,
}: {
  draft: DraftOrder;
  client: Client;
  session: Session;
  scope: string;
}) {
  const [shop, setShop] = useState<Awaited<ReturnType<Client["shop"]>>>();
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [pending, setPending] = useState<ReviewedCheckout>();
  const [otherAttempt, setOtherAttempt] = useState(false);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [method, setMethod] = useState<HandoverMethod>("pickup");
  const [addresses, setAddresses] = useState<CustomerAddress[]>([]);
  const [addressAttempt, setAddressAttempt] = useState(0);
  const [addressFailed, setAddressFailed] = useState(false);
  const checkoutDraft = useCartReviewDraft(undefined,`${scope}:draft:${draft.id}`);
  const policies = useStorePolicyReview(client, draft.storeId, scope, busy);
  const verifyDeviceAction = useDeviceActionVerification();

  useEffect(() => {
    let active = true;
    void addressAttempt;
    setAddressFailed(false);
    void client.customerAddresses(session).then(
      (value) => {
        if (active) setAddresses(value);
      },
      () => {
        if (active) setAddressFailed(true);
      },
    );
    return () => {
      active = false;
    };
  }, [client, session, addressAttempt]);

  useEffect(() => {
    let active = true;
    void attempt;
    setFailed(false);
    setReady(false);
    void Promise.all([
      client.shop(
        draft.storeId,
        true,
        draft.items.map((item) => item.itemId),
      ),
      client.listCheckoutAttempts(session),
    ])
      .then(([result, attempts]) => {
        if (!active) return;
        setShop(result);
        setPending(
          attempts.find((value) => value.draftToken === draft.reviewToken),
        );
        setOtherAttempt(
          attempts.some(
            (value) =>
              value.storeId === draft.storeId &&
              value.draftToken !== draft.reviewToken,
          ),
        );
        setReady(true);
      })
      .catch(() => {
        if (active) setFailed(true);
      });
    return () => {
      active = false;
    };
  }, [client, session, draft, attempt]);

  async function submit(body: ReviewedCheckout, reconcile = false) {
    if (busy) return;
    setBusy(true);
    setMessage("");
    try {
      const receipt = reconcile ? await client.checkoutReceipt(session, body) : null;
      if (receipt) {
        try {
          await client.closeCheckoutAttempt(session, body.requestId);
        } catch {}
        openOrderReceipt(receipt.id);
        return;
      }
      if (!(await verifyDeviceAction())) {
        setMessage("لم يكتمل تحقق الجهاز. لم يُرسل الطلب.");
        return;
      }
      setPending(body);
      const saved = await client.saveCheckoutAttempt(session, body);
      let order: Awaited<ReturnType<Client["checkout"]>>;
      try {
        order = await client.checkout(session, saved);
      } catch (error) {
        if (
          error instanceof ServiceError &&
          [400, 404, 409].includes(error.status)
        ) {
          await client.closeCheckoutAttempt(session, saved.requestId);
          const receipt = await client.checkoutReceipt(session, saved);
          if (receipt) {
            openOrderReceipt(receipt.id);
            return;
          }
          setPending(undefined);
          setAttempt((n) => n + 1);
          setMessage(
            "تغيّرت تفاصيل الطلب أو تعذّر قبوله. راجع العرض الحالي قبل التأكيد.",
          );
          return;
        }
        if (error instanceof ServiceError && [401, 403].includes(error.status))
          throw error;
        const receipt = await recoverCheckoutReceipt(timeout =>
          client.checkoutReceipt(session, saved, timeout),
        );
        if (!receipt) {
          setMessage("لم تظهر نتيجة الطلب بعد. يمكنك التحقق مجددًا من المحاولة المحفوظة.");
          return;
        }
        order = receipt;
      }
      try {
        await client.closeCheckoutAttempt(session, saved.requestId);
      } catch {}
      openOrderReceipt(order.id);
    } catch {
      setMessage(
        "تعذّر تأكيد النتيجة. استعد المحاولة نفسها أو أغلقها بعد التحقق.",
      );
    } finally {
      setBusy(false);
    }
  }

  async function checkReceipt(body: ReviewedCheckout) {
    if (busy) return;
    setBusy(true);
    setMessage("");
    try {
      const receipt = await client.checkoutReceipt(session, body);
      if (receipt) {
        try {
          await client.closeCheckoutAttempt(session, body.requestId);
        } catch {}
        openOrderReceipt(receipt.id);
      } else {
        setMessage("لم تظهر نتيجة الطلب بعد. ما زالت المحاولة محفوظة.");
      }
    } catch {
      setMessage("تعذّر التحقق من المحاولة المحفوظة. أعد التحقق لاحقًا.");
    } finally {
      setBusy(false);
    }
  }

  async function close() {
    if (!pending || busy) return;
    setBusy(true);
    try {
      const attempts = await client.listCheckoutAttempts(session);
      if (!attempts.some((value) => value.requestId === pending.requestId)) {
        const receipt = await client.checkoutReceipt(session, pending);
        if (receipt) {
          openOrderReceipt(receipt.id);
          return;
        }
        await client.saveCheckoutAttempt(session, pending);
      }
      await client.closeCheckoutAttempt(session, pending.requestId);
      const receipt = await client.checkoutReceipt(session, pending);
      if (receipt) openOrderReceipt(receipt.id);
      else {
        setPending(undefined);
        setMessage("أُغلقت المحاولة دون تسجيل طلب.");
      }
    } catch {
      setMessage("تعذّر التحقق من إغلاق المحاولة. أعد المحاولة.");
    } finally {
      setBusy(false);
    }
  }

  if (failed)
    return (
      <Stack gap="sm">
        <Banner tone="warning" role="alert">
          تعذّر تحميل تفاصيل الدفع.
        </Banner>
        <Button onPress={() => setAttempt((n) => n + 1)}>إعادة المحاولة</Button>
      </Stack>
    );
  if (!ready || !shop)
    return <Body role="status">جارٍ تحميل تفاصيل الدفع…</Body>;
  const cart: Cart = {};
  for (const item of draft.items) {
    cart[item.itemId] = {
      itemId: item.itemId,
      raw: String(item.quantity),
      expected: {
        title: item.title,
        unit: item.unit ?? "",
        priceMinor: item.unitPriceMinor,
        currency: draft.currency,
      },
    };
  }
  const review = reviewCart(cart, shop.offers);
  if (otherAttempt && !pending)
    return (
      <Stack gap="sm">
        <Banner tone="info" role="status">
          توجد محاولة شراء محفوظة لهذا المتجر. راجع نتيجتها قبل تأكيد المسودة.
        </Banner>
        <Button onPress={() => router.replace("/")}>
          مراجعة المحاولة المحفوظة
        </Button>
        <Button variant="secondary" onPress={() => setAttempt((n) => n + 1)}>
          تحديث المحاولات
        </Button>
      </Stack>
    );
  if (pending)
    return (
      <Stack gap="sm">
        <Banner tone="info" role="status">
          توجد محاولة تأكيد محفوظة لهذا الطلب.
        </Banner>
        <Body>{formatMoney(pending.expectedTotalMinor, draft.currency)}</Body>
        {message ? (
          <Banner tone="warning" role="alert">
            {message}
          </Banner>
        ) : null}
        <Button variant="primary" disabled={busy} onPress={() => void checkReceipt(pending)}>
          التحقق من نتيجة الطلب
        </Button>
        <Button variant="secondary" disabled={busy} onPress={() => void submit(pending, true)}>
          إعادة إرسال المحاولة نفسها
        </Button>
        <Button
          variant="secondary"
          disabled={busy}
          onPress={() => void close()}
        >
          إغلاق المحاولة والتحقق
        </Button>
      </Stack>
    );
  return (
    <Stack gap="sm">
      {message ? (
        <Banner tone="warning" role="alert">
          {message}
        </Banner>
      ) : null}
      {addressFailed && method === "delivery" ? (
        <Button
          variant="secondary"
          onPress={() => setAddressAttempt((n) => n + 1)}
        >
          إعادة تحميل العناوين المحفوظة
        </Button>
      ) : null}
      <CartReview
        onRefreshOffers={() => setAttempt(n=>n+1)}
        policies={policies}
        api={client}
        session={session}
        scope={scope}
        review={review}
        busy={busy}
        locked={false}
        canCheckout={review.valid}
        signedIn
        store={shop.store}
        draft={checkoutDraft}
        handoverMethod={method}
        onHandoverMethodChange={setMethod}
        savedAddresses={addresses}
        onRefreshSavedAddresses={() => setAddressAttempt((n) => n + 1)}
        fixedItems
        onRemove={() => {}}
        onClear={() => {}}
        onApplyBudget={() => false}
        onCheckout={(choice: CheckoutChoice) => {
          if (
            busy ||
            !review.valid ||
            !review.items.length ||
            choice.expectedTotalMinor === undefined
          )
            return;
          void submit({
            storeId: draft.storeId,
            requestId: uuid.v4(),
            draftToken: draft.reviewToken,
            items: review.items,
            ...choice,
            expectedTotalMinor: choice.expectedTotalMinor,
          });
        }}
      />
    </Stack>
  );
}

function DraftOrderBody({
  token,
  client,
  session,
  scope,
}: {
  token: string;
  client: Client;
  session?: Session;
  scope?: string;
}) {
  const [draft, setDraft] = useState<DraftOrder>();
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const load = useCallback(async () => {
    if (!uuidPattern.test(token)) {
      setError("رابط مسودة الطلب غير صالح.");
      setLoading(false);
      return;
    }
    setLoading(true);
    setError("");
    try {
      setDraft(await client.getDraftOrderByToken(token));
    } catch {
      setError("تعذر تحميل مسودة الطلب. أعد المحاولة.");
    } finally {
      setLoading(false);
    }
  }, [client, token]);
  useEffect(() => {
    void load();
  }, [load]);
  return (
    <Stack gap="md" testID="customer-draft-order-review">
      <Card gap="sm">
        <Row justifyContent="space-between" alignItems="center">
          <SectionTitle>مراجعة مسودة الطلب</SectionTitle>
          <Button
            compact
            variant="ghost"
            disabled={loading}
            onPress={() => void load()}
          >
            تحديث
          </Button>
        </Row>
        <Banner tone="info" role="status">
          هذه المسودة لا تحجز المخزون أو المال قبل تأكيدك.
        </Banner>
        {loading ? (
          <Body color="muted">جارٍ تحميل تفاصيل المسودة…</Body>
        ) : error ? (
          <Banner tone="warning" role="alert">
            {error}
          </Banner>
        ) : draft ? (
          <>
            <Body emphasis="strong">{draft.storeName}</Body>
            <Badge tone={statusTone[draft.status]}>
              {statusLabels[draft.status]}
            </Badge>
            <Body color="muted">{formatProductDateTime(draft.expiresAt)}</Body>
            {draft.note ? <Body>{draft.note}</Body> : null}
            {draft.status === "converted" && draft.convertedOrderId ? (
              <Button
                onPress={() => {
                  if (draft.convertedOrderId)
                    openOrderReceipt(draft.convertedOrderId);
                }}
              >
                عرض إيصال الطلب المؤكد
              </Button>
            ) : draft.status === "open" && session && scope ? (
              <ReviewedDraft
                key={`${scope}${token}`}
                draft={draft}
                client={client}
                session={session}
                scope={scope}
              />
            ) : null}
          </>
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
      showRefresh={false}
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
          scope={reader.scope}
        />
      )}
    />
  );
}

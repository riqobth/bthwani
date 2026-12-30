import { useEffect, useRef, useState } from "react";
import {
  formatMoney,
  ServiceError,
  type GiftCredit,
  type GiftCreditState,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import { Body, Button, Field, SectionTitle, Stack } from "@bthwani/ui/components";

type GiftCreditsClient = Pick<
  ProductClient,
  "issueGiftCredit" | "readGiftCredit" | "verifyGiftCreditRecipient" | "redeemGiftCredit" | "cancelGiftCredit"
>;

type Props = {
  client: GiftCreditsClient;
  session: Session;
};

const stateLabels: Record<GiftCreditState, string> = {
  pending_recipient_verification: "بانتظار توثيق المستلم (لم يُخصم من المشتري)",
  active: "نشط وجاهز للاستخدام",
  partially_redeemed: "مُستخدم جزئيًا",
  fully_redeemed: "مُستخدم بالكامل",
  cancelled: "ملغى",
  exceptional_review: "قيد مراجعة استثنائية لدى الدعم والمالية",
};

function makeRequestId() {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID().toLowerCase();
  }
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
    const r = Math.floor(Math.random() * 16);
    const v = c === "x" ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
}

function parsePositiveInt(raw: string): number | null {
  const trimmed = raw.trim();
  if (!/^[1-9][0-9]*$/.test(trimmed)) return null;
  const n = Number(trimmed);
  return Number.isSafeInteger(n) && n >= 1 ? n : null;
}

function errorMessage(cause: unknown, fallback: string): string {
  if (!(cause instanceof ServiceError)) return fallback;
  if (cause.status === 400) return "تحقق من صحة البيانات المدخلة (الخصومات العامة غير مسموحة).";
  if (cause.status === 401 || cause.status === 403) return "ليس لديك صلاحية لتنفيذ هذا الإجراء.";
  if (cause.status === 404) return "لم نعثر على رصيد الهدية المطلوب.";
  if (cause.status === 409) return "لا يمكن تنفيذ الإجراء في الحالة الحالية أو يوجد تعارض.";
  return fallback;
}

export function CustomerGiftCreditsPanel({ client, session }: Props) {
  const [credit, setCredit] = useState<GiftCredit>();
  const [lookupId, setLookupId] = useState("");
  const [amountInput, setAmountInput] = useState("10000");
  const [currency, setCurrency] = useState("YER");
  const [recipientInput, setRecipientInput] = useState("");

  const [verifyRecipientInput, setVerifyRecipientInput] = useState("");
  const [redeemAmountInput, setRedeemAmountInput] = useState("");
  const [cancelReason, setCancelReason] = useState("");

  const [statusMessage, setStatusMessage] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const requestRef = useRef(0);
  const issueRequest = useRef<{
    requestId: string;
    amountMinor: number;
    currency: string;
    recipientPersonId: number | null;
  } | undefined>(undefined);
  const confirmationRequest = useRef<{
    requestId: string;
    giftId: number;
    recipientPersonId: number;
  } | undefined>(undefined);

  // biome-ignore lint/correctness/useExhaustiveDependencies: clear state when session changes
  useEffect(() => {
    setCredit(undefined);
    setStatusMessage("");
    setError("");
    setBusy(false);
    issueRequest.current = undefined;
    confirmationRequest.current = undefined;
    return () => {
      requestRef.current += 1;
    };
  }, [session]);

  function clearFeedback() {
    setError("");
    setStatusMessage("");
  }

  async function runAction(
    action: () => Promise<GiftCredit>,
    successText: string,
    fallbackError: string,
    onSuccess?: () => void,
  ) {
    const current = ++requestRef.current;
    setBusy(true);
    clearFeedback();
    try {
      const next = await action();
      if (requestRef.current !== current) return;
      onSuccess?.();
      setCredit(next);
      setLookupId(String(next.id));
      setStatusMessage(successText);
    } catch (cause) {
      if (requestRef.current !== current) return;
      setError(errorMessage(cause, fallbackError));
    } finally {
      if (requestRef.current === current) setBusy(false);
    }
  }

  function handleIssue() {
    const amountMinor = parsePositiveInt(amountInput);
    const code = currency.trim().toUpperCase();
    if (!amountMinor) {
      setError("أدخل قيمة رصيد صالحة بوحدة العملة الصغرى.");
      return;
    }
    if (!/^[A-Z]{3}$/.test(code)) {
      setError("أدخل رمز عملة مكوّنًا من 3 أحرف إنجليزية كبيرة.");
      return;
    }
    const rawRec = recipientInput.trim();
    const recipientPersonId = rawRec ? parsePositiveInt(rawRec) : null;
    if (rawRec && !recipientPersonId) {
      setError("معرّف المستلم يجب أن يكون رقمًا صحيحًا موجبًا.");
      return;
    }
    let request = issueRequest.current;
    if (
      !request ||
      request.amountMinor !== amountMinor ||
      request.currency !== code ||
      request.recipientPersonId !== recipientPersonId
    ) {
      request = { requestId: makeRequestId(), amountMinor, currency: code, recipientPersonId };
      issueRequest.current = request;
    }
    const input = request;
    void runAction(
      () => client.issueGiftCredit(session, input),
      "أُنشئت الهدية بانتظار تأكيد المستلم والدفع.",
      "تعذّر إصدار رصيد الهدية. أعد المحاولة.",
      () => { issueRequest.current = undefined; },
    );
  }

  function handleLookup() {
    const id = parsePositiveInt(lookupId);
    if (!id) {
      setError("أدخل رقم رصيد هدية صالحًا.");
      return;
    }
    void runAction(
      () => client.readGiftCredit(session, id),
      "تم تحديث بيانات رصيد الهدية.",
      "تعذّر تحميل رصيد الهدية. أعد المحاولة.",
    );
  }

  function handleVerifyRecipient() {
    if (!credit) return;
    const recipientPersonId = credit.recipientPersonId ?? parsePositiveInt(verifyRecipientInput);
    if (!recipientPersonId) {
      setError("أدخل معرّف مستلم صالحًا لتوثيق الرصيد.");
      return;
    }
    const giftId = credit.id;
    let request = confirmationRequest.current;
    if (!request || request.giftId !== giftId || request.recipientPersonId !== recipientPersonId) {
      request = { requestId: makeRequestId(), giftId, recipientPersonId };
      confirmationRequest.current = request;
    }
    const { requestId } = request;
    void runAction(
      () =>
        client.verifyGiftCreditRecipient(session, giftId, {
          requestId,
          recipientPersonId,
        }),
      "تم توثيق المستلم وتفعيل رصيد الهدية.",
      "تعذّر توثيق المستلم. أعد المحاولة.",
      () => { confirmationRequest.current = undefined; },
    );
  }

  function handleRedeem() {
    if (!credit) return;
    const amountMinor = parsePositiveInt(redeemAmountInput);
    if (!amountMinor) {
      setError("أدخل مبلغ استخدام صالحًا.");
      return;
    }
    void runAction(
      () =>
        client.redeemGiftCredit(session, credit.id, {
          requestId: makeRequestId(),
          amountMinor,
        }),
      "تم استخدام المبلغ من رصيد الهدية.",
      "تعذّر استخدام رصيد الهدية. أعد المحاولة.",
    );
  }

  function handleCancel() {
    if (!credit) return;
    const reason = cancelReason.trim() || null;
    void runAction(
      () =>
        client.cancelGiftCredit(session, credit.id, {
          requestId: makeRequestId(),
          reason,
        }),
      credit.state === "pending_recipient_verification"
        ? "أُلغيت الهدية دون خصم أي مبلغ."
        : credit.remainingMinor === credit.amountMinor
        ? "تم إلغاء الرصيد غير المستخدم وإعادته بالكامل للمشتري."
        : "تم فتح مراجعة استثنائية لدى الدعم والمالية للرصيد المتبقي.",
      "تعذّر إلغاء رصيد الهدية. أعد المحاولة.",
    );
  }

  const canCancel =
    credit &&
    (credit.state === "pending_recipient_verification" ||
      credit.state === "active" ||
      credit.state === "partially_redeemed");

  return (
    <Stack gap="md">
      <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
        <SectionTitle>إصدار رصيد هدية</SectionTitle>
        <Body color="muted">
          لا تنطبق الخصومات العامة على شراء أرصدة الهدايا، ولا تنتهي صلاحيتها تلقائيًا.
        </Body>
        <Field
          label="قيمة الهدية (الوحدة الصغرى)"
          value={amountInput}
          keyboardType="number-pad"
          onChangeText={(v) => {
            clearFeedback();
            setAmountInput(v);
          }}
        />
        <Field
          label="رمز العملة"
          value={currency}
          autoCapitalize="characters"
          maxLength={3}
          onChangeText={(v) => {
            clearFeedback();
            setCurrency(v);
          }}
        />
        <Field
          label="معرّف المستلم (اختياري)"
          value={recipientInput}
          keyboardType="number-pad"
          placeholder="اتركه فارغًا للتوثيق لاحقًا"
          onChangeText={(v) => {
            clearFeedback();
            setRecipientInput(v);
          }}
        />
        <Button variant="primary" disabled={busy || !amountInput.trim()} onPress={handleIssue}>
          {busy ? "جارٍ التنفيذ…" : "إصدار رصيد الهدية"}
        </Button>
      </Stack>

      <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
        <SectionTitle>الاستعلام عن رصيد هدية</SectionTitle>
        <Field
          label="رقم رصيد الهدية"
          value={lookupId}
          keyboardType="number-pad"
          placeholder="مثال: 1"
          onChangeText={(v) => {
            clearFeedback();
            setLookupId(v);
          }}
          onSubmitEditing={() => {
            if (!busy) handleLookup();
          }}
        />
        <Button variant="secondary" disabled={busy || !lookupId.trim()} onPress={handleLookup}>
          {busy ? "جارٍ التحميل…" : "عرض رصيد الهدية"}
        </Button>
      </Stack>

      {error ? (
        <Body role="alert" color="warning">
          {error}
        </Body>
      ) : null}
      {statusMessage ? <Body role="status">{statusMessage}</Body> : null}

      {credit ? (
        <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
          <SectionTitle>رصيد هدية #{credit.id}</SectionTitle>
          <Body role="status">{stateLabels[credit.state]}</Body>
          <Body>القيمة الأصلية: {formatMoney(credit.amountMinor, credit.currency)}</Body>
          <Body>المتبقي: {formatMoney(credit.remainingMinor, credit.currency)}</Body>
          <Body>الخصم العام: {formatMoney(credit.discountMinor, credit.currency)} (غير متاح)</Body>
          <Body>الصلاحية: بدون انتهاء تلقائي</Body>
          <Body>حالة الخصم من المشتري: {credit.payerDebited ? "تم الخصم" : "لم يُخصم بعد"}</Body>
          {credit.recipientPersonId ? (
            <Body>
              المستلم #{credit.recipientPersonId} ({credit.recipientVerified ? "موثّق" : "غير موثّق"})
            </Body>
          ) : (
            <Body color="muted">المستلم غير محدد بعد.</Body>
          )}
          {credit.events ? <Body color="muted">عدد الأحداث المسجلة: {credit.events.length}</Body> : null}

          {credit.state === "pending_recipient_verification" ? (
            <Stack gap="xs">
              {credit.recipientPersonId === null ? <Field
                label="معرّف المستلم للتوثيق"
                value={verifyRecipientInput}
                keyboardType="number-pad"
                onChangeText={(v) => {
                  clearFeedback();
                  setVerifyRecipientInput(v);
                }}
              /> : null}
              <Body color="muted">
                بعد تسجيل المستلم، يؤكد المشتري خصم {formatMoney(credit.amountMinor, credit.currency)} من رصيده.
              </Body>
              <Button
                variant="primary"
                disabled={busy || (credit.recipientPersonId === null && !verifyRecipientInput.trim())}
                onPress={handleVerifyRecipient}
              >
                تأكيد الدفع وتفعيل الهدية
              </Button>
            </Stack>
          ) : null}

          {credit.state === "active" || credit.state === "partially_redeemed" ? (
            <Stack gap="xs">
              <Field
                label="مبلغ الاستخدام (الوحدة الصغرى)"
                value={redeemAmountInput}
                keyboardType="number-pad"
                onChangeText={(v) => {
                  clearFeedback();
                  setRedeemAmountInput(v);
                }}
              />
              <Button
                variant="secondary"
                disabled={busy || !redeemAmountInput.trim()}
                onPress={handleRedeem}
              >
                استخدام من رصيد الهدية
              </Button>
            </Stack>
          ) : null}

          {canCancel ? (
            <Stack gap="xs">
              <Body color="muted">
                {credit.state === "pending_recipient_verification"
                  ? "إلغاء الهدية المعلقة لا يخصم أو يسترد أي مبلغ."
                  : credit.remainingMinor === credit.amountMinor
                  ? "إلغاء الرصيد غير المستخدم يُعيد المبلغ كاملًا للمشتري الأصلي."
                  : "إلغاء الرصيد المستخدم جزئيًا يُحال لمراجعة استثنائية لدى الدعم والمالية دون استرداد تلقائي."}
              </Body>
              <Field
                label="سبب الإلغاء (اختياري)"
                value={cancelReason}
                maxLength={240}
                onChangeText={(v) => {
                  clearFeedback();
                  setCancelReason(v);
                }}
              />
              <Button variant="ghost" disabled={busy} onPress={handleCancel}>
                إلغاء رصيد الهدية
              </Button>
            </Stack>
          ) : null}
        </Stack>
      ) : null}
    </Stack>
  );
}

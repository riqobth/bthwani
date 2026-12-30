import { useEffect, useRef, useState } from "react";
import { uuid } from "expo";
import { Platform } from "react-native";
import {
  formatMoney,
  isDefiniteWriteRejection,
  ServiceError,
  type GiftCredit,
  type GiftCreditState,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import {
  Body,
  Button,
  Field,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";

import { giftActionSlot, type GiftAction } from "./gift-action";
import { CustomerGiftCreditList } from "./CustomerGiftCreditList";
import {GiftInvitationClaim,GiftInvitationShare} from "./CustomerGiftInvitation";

type GiftCreditsClient = Pick<
  ProductClient,
  | "context"
  | "me"
  | "issueGiftCreditInvitation"
  | "claimGiftCreditInvitation"
  | "verificationStart"
  | "verificationSend"
  | "verificationComplete"
  | "readMyGiftCredits"
  | "issueGiftCredit"
  | "readGiftCredit"
  | "verifyGiftCreditRecipient"
  | "redeemGiftCredit"
  | "cancelGiftCredit"
>;

type Props = {
  client: GiftCreditsClient;
  session: Session;
  scope: string;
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
  return uuid.v4();
}

function describePending(action: GiftAction): string {
  switch (action.kind) {
    case "issue":
      return `إصدار هدية بقيمة ${formatMoney(action.amountMinor, action.currency)}`;
    case "confirm":
      return `تأكيد دفع الهدية #${action.giftId} للمستلم #${action.recipientPersonId}`;
    case "redeem":
      return `استخدام ${action.amountMinor} وحدة صغرى من الهدية #${action.giftId}`;
    case "cancel":
      return `إلغاء الهدية #${action.giftId}`;
  }
}

function parsePositiveInt(raw: string): number | null {
  const trimmed = raw.trim();
  if (!/^[1-9][0-9]*$/.test(trimmed)) return null;
  const n = Number(trimmed);
  return Number.isSafeInteger(n) && n >= 1 ? n : null;
}

function errorMessage(cause: unknown, fallback: string): string {
  if (!(cause instanceof ServiceError)) return fallback;
  if (cause.status === 400)
    return "تحقق من صحة البيانات المدخلة (الخصومات العامة غير مسموحة).";
  if (cause.status === 401 || cause.status === 403)
    return "ليس لديك صلاحية لتنفيذ هذا الإجراء.";
  if (cause.status === 404) return "لم نعثر على رصيد الهدية المطلوب.";
  if (cause.status === 409)
    return "لا يمكن تنفيذ الإجراء في الحالة الحالية أو يوجد تعارض.";
  return fallback;
}

export function CustomerGiftCreditsPanel({ client, session, scope }: Props) {
  const [listRevision, setListRevision] = useState(0);
  const [credit, setCredit] = useState<GiftCredit>();
  const [lookupId, setLookupId] = useState("");
  const [amountInput, setAmountInput] = useState("10000");
  const [currency, setCurrency] = useState("YER");
  const [recipientInput, setRecipientInput] = useState("");

  const [profile, setProfile] = useState<{session: Session; attempt: number; personId?: number; failed?: boolean}>();
  const [profileAttempt, setProfileAttempt] = useState(0);
  const currentProfile = profile?.session === session && profile.attempt === profileAttempt ? profile : undefined;
  const personId = currentProfile?.personId;
  const [redeemAmountInput, setRedeemAmountInput] = useState("");
  const [cancelReason, setCancelReason] = useState("");

  const [statusMessage, setStatusMessage] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const requestRef = useRef(0);
  const [pending, setPending] = useState<GiftAction | null>(null);
  const [storageReady, setStorageReady] = useState(false);
  const writing = useRef(false);

  useEffect(() => {
    let active = true;
    void client.me(session).then(
      result => { if (active) setProfile({session, attempt: profileAttempt, personId: result.personId}); },
      () => { if (active) setProfile({session, attempt: profileAttempt, failed: true}); },
    );
    return () => { active = false; };
  }, [client, session, profileAttempt]);

  useEffect(() => {
    setCredit(undefined);
    setStatusMessage("");
    setError("");
    setBusy(false);
    setStorageReady(false);
    setPending(null);
    writing.current = false;
    try {
      if (client.context(session) !== scope)
        throw new Error("Invalid account scope");
      setPending(giftActionSlot(scope).read());
      setStorageReady(true);
    } catch {
      setError(
        "تعذّر قراءة سجل العملية المحفوظ. أعد فتح الشاشة قبل تنفيذ عملية مالية.",
      );
    }
    function syncCheckpoint(event: StorageEvent) {
      if (Platform.OS !== "web" || (event.key !== null && event.key !== giftActionSlot(scope).key)) return;
      try {
        const saved = giftActionSlot(scope).read();
        setPending(saved);
        setStorageReady(true);
        if (!saved) setStatusMessage("تغيّر سجل العملية في نافذة أخرى. حدّث بيانات الهدية للتحقق من النتيجة.");
      } catch {
        setStorageReady(false);
        setError("تعذّر قراءة سجل العملية المحفوظ.");
      }
    }
    if (Platform.OS === "web") globalThis.addEventListener("storage", syncCheckpoint);
    return () => {
      if (Platform.OS === "web") globalThis.removeEventListener("storage", syncCheckpoint);
      requestRef.current += 1;
    };
  }, [client, session, scope]);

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

  async function executeLocked(action: GiftAction, retry = false) {
    if (writing.current || !storageReady || client.context(session) !== scope)
      return;
    const current = ++requestRef.current;
    let slot: ReturnType<typeof giftActionSlot>;
    try {
      slot = giftActionSlot(scope);
      if (retry) {
        const saved = slot.read();
        if (!saved || JSON.stringify(saved) !== JSON.stringify(action)) {
          setPending(saved);
          setError("تغيّر سجل العملية في نافذة أخرى. حدّث بيانات الهدية قبل المتابعة.");
          return;
        }
      } else if (!slot.save(action)) {
        setPending(slot.read());
        setError("توجد عملية معلّقة. استعد نتيجتها قبل بدء عملية جديدة.");
        return;
      }
      setPending(action);
    } catch {
      setError("تعذّر حفظ العملية بأمان. أعد فتح الشاشة وحاول مجددًا.");
      return;
    }

    writing.current = true;
    setBusy(true);
    clearFeedback();
    try {
      let next: GiftCredit;
      switch (action.kind) {
        case "issue":
          next = await client.issueGiftCredit(session, {
            requestId: action.requestId,
            amountMinor: action.amountMinor,
            currency: action.currency,
            recipientPersonId: action.recipientPersonId,
          });
          break;
        case "confirm":
          next = await client.verifyGiftCreditRecipient(
            session,
            action.giftId,
            {
              requestId: action.requestId,
              recipientPersonId: action.recipientPersonId,
            },
          );
          break;
        case "redeem":
          next = await client.redeemGiftCredit(session, action.giftId, {
            requestId: action.requestId,
            amountMinor: action.amountMinor,
          });
          break;
        case "cancel":
          next = await client.cancelGiftCredit(session, action.giftId, {
            requestId: action.requestId,
            reason: action.reason,
          });
          break;
      }
      if (requestRef.current !== current) return;
      if (!slot.clear(action.requestId))
        throw new Error("Checkpoint could not be cleared");
      setPending(null);
      setListRevision(v => v + 1);
      setCredit(next);
      setLookupId(String(next.id));
      setStatusMessage("تم تأكيد نتيجة العملية وتحديث بيانات الهدية.");
    } catch (cause) {
      if (requestRef.current !== current) return;
      if (isDefiniteWriteRejection(cause) && (!retry || cause.giftRequestFenced)) {
        try {
          if (slot.clear(action.requestId)) setPending(null);
        } catch {
          // Keep the checkpoint until it can be recovered safely.
        }
      }
      setError(
        errorMessage(
          cause,
          "تعذّر تأكيد نتيجة العملية. استعد النتيجة باستخدام إعادة المحاولة.",
        ),
      );
    } finally {
      if (requestRef.current === current) {
        writing.current = false;
        setBusy(false);
      }
    }
  }

  async function execute(action: GiftAction, retry = false) {
    if (Platform.OS !== "web") {
      await executeLocked(action, retry);
      return;
    }
    try {
      const slot = giftActionSlot(scope);
      if (!globalThis.navigator?.locks)
        throw new Error("Web Locks unavailable");
      await navigator.locks.request(
        slot.key,
        { ifAvailable: true },
        async (lock) => {
          if (!lock) {
            setError("توجد عملية هدية قيد التنفيذ في نافذة أخرى.");
            return;
          }
          await executeLocked(action, retry);
        },
      );
    } catch {
      setError("تعذّر تأمين العملية بين النوافذ. أعد فتح الشاشة وحاول مجددًا.");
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
    void execute({
      kind: "issue",
      requestId: makeRequestId(),
      amountMinor,
      currency: code,
      recipientPersonId,
    });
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
    const recipientPersonId = credit.recipientPersonId;
    if (!recipientPersonId) {
      setError("أدخل معرّف مستلم صالحًا لتوثيق الرصيد.");
      return;
    }
    void execute({
      kind: "confirm",
      requestId: makeRequestId(),
      giftId: credit.id,
      recipientPersonId,
    });
  }

  function handleRedeem() {
    if (!credit) return;
    const amountMinor = parsePositiveInt(redeemAmountInput);
    if (!amountMinor) {
      setError("أدخل مبلغ استخدام صالحًا.");
      return;
    }
    void execute({
      kind: "redeem",
      requestId: makeRequestId(),
      giftId: credit.id,
      amountMinor,
    });
  }

  function handleCancel() {
    if (!credit) return;
    const reason = cancelReason.trim() || null;
    void execute({
      kind: "cancel",
      requestId: makeRequestId(),
      giftId: credit.id,
      reason,
    });
  }

  const canCancel =
    credit && personId === credit.payerPersonId &&
    (credit.state === "pending_recipient_verification" ||
      credit.state === "active" ||
      credit.state === "partially_redeemed");

  return (
    <Stack gap="md">
      {currentProfile?.failed ? <Stack gap="sm">
        <Body role="alert" color="danger">تعذّر تحميل هوية الحساب اللازمة لإدارة رصيد الهدية.</Body>
        <Button variant="secondary" onPress={() => setProfileAttempt(n => n + 1)}>إعادة تحميل الحساب</Button>
      </Stack> : null}
      {!credit ? <>
      <GiftInvitationClaim key={scope} client={client} session={session} disabled={busy}/>
      <CustomerGiftCreditList key={`${scope}:${listRevision}`} client={client} session={session} disabled={busy}
        onSelect={id => {
          setLookupId(String(id));
          void runAction(() => client.readGiftCredit(session, id),
            "تم تحديث بيانات رصيد الهدية.", "تعذّر تحميل رصيد الهدية. أعد المحاولة.");
        }} />
      <Stack
        background="surface"
        borderWidth={1}
        borderColor="border"
        radius="card"
        padding="lg"
        gap="sm"
      >
        <SectionTitle>إصدار رصيد هدية</SectionTitle>
        <Body color="muted">
          لا تنطبق الخصومات العامة على شراء أرصدة الهدايا، ولا تنتهي صلاحيتها
          تلقائيًا.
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
        <Button
          variant="primary"
          disabled={busy || !storageReady || !!pending || !amountInput.trim()}
          onPress={handleIssue}
        >
          {busy ? "جارٍ التنفيذ…" : "إصدار رصيد الهدية"}
        </Button>
      </Stack>

      <Stack
        background="surface"
        borderWidth={1}
        borderColor="border"
        radius="card"
        padding="lg"
        gap="sm"
      >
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
        <Button
          variant="secondary"
          disabled={busy || !lookupId.trim()}
          onPress={handleLookup}
        >
          {busy ? "جارٍ التحميل…" : "عرض رصيد الهدية"}
        </Button>
      </Stack>

      </> : null}
      {pending ? (
        <Stack
          background="surface"
          borderWidth={1}
          borderColor="border"
          radius="card"
          padding="lg"
          gap="sm"
        >
          <SectionTitle>استعادة عملية الهدية</SectionTitle>
          <Body role="status">
            توجد عملية لم تُؤكّد نتيجتها. أعد إرسال الطلب نفسه لاستعادة النتيجة.
          </Body>
          <Body>{describePending(pending)}</Body>
          <Button
            variant="secondary"
            disabled={busy || !storageReady}
            onPress={() => void execute(pending, true)}
          >
            استعادة نتيجة العملية
          </Button>
        </Stack>
      ) : null}
      {error ? (
        <Body role="alert" color="warning">
          {error}
        </Body>
      ) : null}
      {statusMessage ? <Body role="status">{statusMessage}</Body> : null}

      {credit ? (
        <Stack
          background="surface"
          borderWidth={1}
          borderColor="border"
          radius="card"
          padding="lg"
          gap="sm"
        >
          <Button variant="ghost" disabled={busy} onPress={() => {
            setCredit(undefined);
            clearFeedback();
          }}>العودة إلى أرصدة هداياي</Button>
          <SectionTitle>رصيد هدية #{credit.id}</SectionTitle>
          <Body role="status">{stateLabels[credit.state]}</Body>
          <Body>
            القيمة الأصلية: {formatMoney(credit.amountMinor, credit.currency)}
          </Body>
          <Body>
            المتبقي: {formatMoney(credit.remainingMinor, credit.currency)}
          </Body>
          <Body>
            الخصم العام: {formatMoney(credit.discountMinor, credit.currency)}{" "}
            (غير متاح)
          </Body>
          <Body>الصلاحية: بدون انتهاء تلقائي</Body>
          <Body>
            حالة الخصم من المشتري:{" "}
            {credit.payerDebited ? "تم الخصم" : "لم يُخصم بعد"}
          </Body>
          {credit.recipientPersonId ? (
            <Body>
              المستلم #{credit.recipientPersonId} (
              {credit.recipientVerified ? "موثّق" : "غير موثّق"})
            </Body>
          ) : (
            <Body color="muted">المستلم غير محدد بعد.</Body>
          )}
          {credit.events ? (
            <Body color="muted">
              عدد الأحداث المسجلة: {credit.events.length}
            </Body>
          ) : null}

          {credit.state === "pending_recipient_verification" && personId === credit.payerPersonId ? (
            <Stack gap="xs">
              <Button variant="secondary" disabled={busy} onPress={() => void runAction(
                () => client.readGiftCredit(session, credit.id),
                "تم تحديث حالة الدعوة.", "تعذّر تحديث حالة الدعوة. أعد المحاولة.",
              )}>تحديث حالة الدعوة</Button>
              {!credit.invitationClaimed ? <GiftInvitationShare key={credit.id} client={client} session={session}
                giftId={credit.id} disabled={busy||!!pending}/> : null}
              <Body color="muted">
                تحقق من معرّف المستلم معه قبل التأكيد. بعد تسجيله، يؤكد المشتري خصم{" "}
                {formatMoney(credit.amountMinor, credit.currency)} من رصيده.
              </Body>
              <Button
                variant="primary"
                disabled={
                  busy ||
                  !storageReady ||
                  !!pending ||
                  !credit.invitationClaimed || credit.recipientPersonId === null
                }
                onPress={handleVerifyRecipient}
              >
                تأكيد الدفع وتفعيل الهدية
              </Button>
            </Stack>
          ) : null}

          {personId === credit.recipientPersonId && (credit.state === "active" ||
          credit.state === "partially_redeemed") ? (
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
                disabled={
                  busy ||
                  !storageReady ||
                  !!pending ||
                  !redeemAmountInput.trim()
                }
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
              <Button
                variant="ghost"
                disabled={busy || !storageReady || !!pending}
                onPress={handleCancel}
              >
                إلغاء رصيد الهدية
              </Button>
            </Stack>
          ) : null}
        </Stack>
      ) : null}
    </Stack>
  );
}

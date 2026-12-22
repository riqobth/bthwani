import { useEffect, useRef, useState } from "react";
import {
  formatMoney,
  ServiceError,
  type productClient,
  type Session,
  type SyntheticProvider,
  type SyntheticTopupReceipt,
} from "@bthwani/api-client";
import { Body, Button, Field, SectionTitle, Stack } from "@bthwani/ui-expo/components";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
};

function validReference(value: string) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value) &&
    value !== "00000000-0000-0000-0000-000000000000";
}

const statusLabels = {
  pending: "قيد الانتظار",
  failed: "لم يكتمل التحويل",
  confirmed: "تم تأكيد الشحن",
};

export function WalletReceiptLookup({ client, session }: Props) {
  const [provider, setProvider] = useState<SyntheticProvider>("synthetic-a");
  const [reference, setReference] = useState("");
  const [receipt, setReceipt] = useState<SyntheticTopupReceipt>();
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const request = useRef(0);

  // biome-ignore lint/correctness/useExhaustiveDependencies: discard results when the session changes
  useEffect(() => {
    setReceipt(undefined);
    setError("");
    setLoading(false);
    return () => { request.current += 1; };
  }, [session]);

  function resetResult() {
    request.current += 1;
    setReceipt(undefined);
    setError("");
    setLoading(false);
  }

  async function lookup() {
    const ref = reference.trim().toLowerCase();
    if (!validReference(ref)) {
      setError("أدخل مرجع تحويل صالحًا بصيغة UUID.");
      return;
    }
    const current = ++request.current;
    setLoading(true);
    setError("");
    try {
      const result = await client.customerSyntheticTopup(session, provider, ref);
      if (request.current === current) setReceipt(result);
    } catch (cause) {
      if (request.current !== current) return;
      setReceipt(undefined);
      setError(cause instanceof ServiceError && cause.status === 404
        ? "لم نعثر على إيصال لهذا المرجع في حسابك."
        : cause instanceof ServiceError && [401, 403].includes(cause.status)
          ? "تعذّر التحقق من صلاحية الجلسة. سجّل الدخول مجددًا."
          : "تعذّر تحميل الإيصال. أعد المحاولة.");
    } finally {
      if (request.current === current) setLoading(false);
    }
  }

  return (
    <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
      <SectionTitle>إيصال شحن تجريبي</SectionTitle>
      <Body color="muted">ابحث عن تحويل تجريبي مرتبط بحسابك باستخدام المزود والمرجع الأصلي.</Body>
      <Stack gap="xs">
        <Body>المزود التجريبي</Body>
        {(["synthetic-a", "synthetic-b"] as const).map(value => (
          <Button key={value} selected={provider === value} onPress={() => {
            if (provider !== value) { resetResult(); setProvider(value); }
          }}>{value === "synthetic-a" ? "المزود التجريبي A" : "المزود التجريبي B"}</Button>
        ))}
      </Stack>
      <Field label="مرجع التحويل" value={reference} autoCapitalize="none" autoCorrect={false}
        maxLength={36} placeholder="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
        onChangeText={value => { resetResult(); setReference(value); }}
        onSubmitEditing={() => { if (!loading) void lookup(); }} />
      <Button variant="primary" disabled={loading || !reference.trim()} onPress={() => void lookup()}>
        {loading ? "جارٍ تحميل الإيصال…" : receipt ? "تحديث الإيصال" : "عرض الإيصال"}
      </Button>
      {error ? <Body role="alert" color="warning">{error}</Body> : null}
      {receipt ? (
        <Stack gap="xs">
          <Body role="status">{statusLabels[receipt.status]}</Body>
          <Body>المرجع {receipt.reference}</Body>
          <Body>مبلغ الشحن {formatMoney(receipt.grossMinor, receipt.currency)}</Body>
          <Body>رسوم المزود على المنصة {formatMoney(receipt.feeMinor, receipt.currency)}</Body>
          <Body>صافي التحويل {formatMoney(receipt.netMinor, receipt.currency)}</Body>
          {receipt.entryId !== null ? <Body>رقم القيد {receipt.entryId}</Body> : null}
        </Stack>
      ) : null}
    </Stack>
  );
}

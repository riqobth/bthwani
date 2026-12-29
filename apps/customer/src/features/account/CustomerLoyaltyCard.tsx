import { useEffect, useRef, useState } from "react";
import {
  ServiceError,
  type LoyaltyAccount,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import { Body, Button, Field, SectionTitle, Stack } from "@bthwani/ui/components";

type Props = {
  client: ProductClient;
  session: Session;
  personId?: number;
};

function parsePersonId(raw: string): number | null {
  const trimmed = raw.trim();
  if (!/^[1-9][0-9]*$/.test(trimmed)) return null;
  const value = Number(trimmed);
  return Number.isSafeInteger(value) && value >= 1 ? value : null;
}

export function CustomerLoyaltyCard({ client, session, personId }: Props) {
  const hasPropPersonId =
    typeof personId === "number" && Number.isSafeInteger(personId) && personId >= 1;
  const [personInput, setPersonInput] = useState(hasPropPersonId ? String(personId) : "");
  const [account, setAccount] = useState<LoyaltyAccount | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const request = useRef(0);

  async function fetchAccount(targetPersonId: number) {
    const current = ++request.current;
    setLoading(true);
    setError("");
    try {
      const result = await client.readLoyaltyAccount(session, {
        programScope: "platform",
        personId: targetPersonId,
      });
      if (request.current === current) setAccount(result);
    } catch (cause) {
      if (request.current !== current) return;
      setAccount(null);
      if (cause instanceof ServiceError && cause.status === 404) {
        setError("لا يوجد رصيد نقاط ولاء مسجل لهذا الحساب بعد.");
      } else if (cause instanceof ServiceError && [401, 403].includes(cause.status)) {
        setError("تعذّر التحقق من صلاحية الجلسة. سجّل الدخول مجددًا.");
      } else {
        setError("تعذّر تحميل رصيد نقاط الولاء. أعد المحاولة.");
      }
    } finally {
      if (request.current === current) setLoading(false);
    }
  }

  // biome-ignore lint/correctness/useExhaustiveDependencies: reset and optionally refetch when session or personId changes
  useEffect(() => {
    setAccount(null);
    setError("");
    if (hasPropPersonId) {
      setPersonInput(String(personId));
      void fetchAccount(personId);
    } else {
      setLoading(false);
    }
    return () => {
      request.current += 1;
    };
  }, [session, personId, hasPropPersonId]);

  function handleLookup() {
    const parsed = parsePersonId(personInput);
    if (parsed === null) {
      setError("أدخل معرّف حساب صحيحًا مكوّنًا من أرقام.");
      return;
    }
    void fetchAccount(parsed);
  }

  return (
    <Stack
      background="surface"
      borderWidth={1}
      borderColor="border"
      radius="card"
      padding="lg"
      gap="sm"
      testID="customer-loyalty-card"
    >
      <SectionTitle>نقاط الولاء</SectionTitle>
      <Body color="muted">
        نقاط الولاء أعداد صحيحة منفصلة تمامًا عن الرصيد النقدي في المحفظة ولا تمثل أموالًا.
      </Body>

      {!hasPropPersonId ? (
        <Stack gap="xs">
          <Field
            label="معرّف الحساب"
            value={personInput}
            keyboardType="number-pad"
            autoCapitalize="none"
            autoCorrect={false}
            placeholder="مثال: 7101"
            onChangeText={(value) => {
              request.current += 1;
              setPersonInput(value);
              setAccount(null);
              setError("");
              setLoading(false);
            }}
            onSubmitEditing={() => {
              if (!loading) handleLookup();
            }}
          />
          <Button
            variant="primary"
            disabled={loading || !personInput.trim()}
            onPress={handleLookup}
          >
            {loading ? "جارٍ تحميل النقاط…" : account ? "تحديث الرصيد" : "عرض رصيد النقاط"}
          </Button>
        </Stack>
      ) : (
        <Button variant="secondary" disabled={loading} onPress={() => void fetchAccount(personId)}>
          {loading ? "جارٍ التحديث…" : "تحديث رصيد النقاط"}
        </Button>
      )}

      {error ? (
        <Body role="alert" color="warning">
          {error}
        </Body>
      ) : null}

      {account ? (
        <Stack gap="xs">
          <Body role="status">الرصيد المتاح: {account.pointsBalance} نقطة</Body>
          <Body color="muted">
            النطاق: برنامج ولاء المنصة • المراجعة #{account.revision}
          </Body>
        </Stack>
      ) : null}
    </Stack>
  );
}

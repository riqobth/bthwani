import { useEffect, useState } from "react";
import {
  ServiceError,
  type LoyaltyAccount,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import { Body, Button, SectionTitle, Stack } from "@bthwani/ui/components";

type LoadResult =
  { account: LoyaltyAccount } | { empty: true } | { error: string };

export function CustomerLoyaltyCard({
  client,
  session,
}: {
  client: ProductClient;
  session: Session;
}) {
  const [attempt, setAttempt] = useState(0);
  const [loaded, setLoaded] = useState<{
    session: Session;
    attempt: number;
    result: LoadResult;
  }>();
  const result =
    loaded?.session === session && loaded.attempt === attempt
      ? loaded.result
      : undefined;

  useEffect(() => {
    let current = true;
    function show(result: LoadResult) {
      if (current) setLoaded({ session, attempt, result });
    }
    void client.readLoyaltyAccount(session, { programScope: "platform" }).then(
      (account) => show({ account }),
      (error: unknown) => {
        if (error instanceof ServiceError && error.status === 404) {
          show({ empty: true });
        } else if (
          error instanceof ServiceError &&
          [401, 403].includes(error.status)
        ) {
          show({ error: "انتهى الوصول إلى رصيد النقاط. سجّل الدخول مجددًا." });
        } else {
          show({ error: "تعذّر تحميل رصيد نقاط الولاء." });
        }
      },
    );
    return () => {
      current = false;
    };
  }, [attempt, client, session]);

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
      <Body color="muted">نقاط برنامج ولاء المنصة منفصلة عن رصيد المحفظة.</Body>
      {!result ? <Body role="status">جارٍ تحميل النقاط…</Body> : null}
      {result && "empty" in result ? (
        <Body role="status">لا توجد نقاط ولاء في حسابك بعد.</Body>
      ) : null}
      {result && "account" in result ? (
        <Body role="status">
          الرصيد المتاح: {result.account.pointsBalance} نقطة
        </Body>
      ) : null}
      {result && "error" in result ? (
        <>
          <Body role="alert" color="warning">
            {result.error}
          </Body>
          <Button
            variant="secondary"
            onPress={() => setAttempt((previous) => previous + 1)}
          >
            أعد تحميل النقاط
          </Button>
        </>
      ) : null}
    </Stack>
  );
}

import { useEffect, useState } from "react";
import {
  ServiceError,
  type LoyaltyAccountPage,
  type ProductClient,
  type Session,
} from "@bthwani/api-client";
import { Body, Button, SectionTitle, Stack } from "@bthwani/ui/components";

type LoadResult = { page: LoyaltyAccountPage } | { error: string };

type Props = { client: ProductClient; session: Session };

export function CustomerLoyaltyCard(props: Props) {
  return <LoyaltyBalances key={props.client.context(props.session)} {...props} />;
}

function LoyaltyBalances({ client, session }: Props) {
  const [attempt, setAttempt] = useState(0);
  const [cursors, setCursors] = useState<(number | undefined)[]>([undefined]);
  const [loaded, setLoaded] = useState<{
    session: Session;
    client: ProductClient;
    attempt: number;
    cursor: number | undefined;
    result: LoadResult;
  }>();
  const cursor = cursors[cursors.length - 1];
  const result = loaded?.session === session && loaded.client === client &&
    loaded.attempt === attempt && loaded.cursor === cursor ? loaded.result : undefined;

  useEffect(() => {
    let current = true;
    function show(result: LoadResult) {
      if (current) setLoaded({ session, client, attempt, cursor, result });
    }
    void client.readMyLoyaltyAccounts(session, cursor).then(
      page => show({ page }),
      (error: unknown) => {
        if (error instanceof ServiceError && [401, 403].includes(error.status)) {
          show({ error: "انتهى الوصول إلى رصيد النقاط. سجّل الدخول مجددًا." });
        } else {
          show({ error: "تعذّر تحميل أرصدة نقاط الولاء." });
        }
      },
    );
    return () => { current = false; };
  }, [attempt, client, session, cursor]);

  return (
    <Stack background="surface" borderWidth={1} borderColor="border" radius="card"
      padding="lg" gap="sm" testID="customer-loyalty-card">
      <SectionTitle>نقاط الولاء</SectionTitle>
      <Body color="muted">نقاط كل برنامج منفصلة عن رصيد المحفظة.</Body>
      {!result ? <Body role="status">جارٍ تحميل النقاط…</Body> : null}
      {result && "error" in result ? <Body role="alert" color="warning">{result.error}</Body> : null}
      {result && "page" in result ? <>
        {!result.page.accounts.length ? <Body role="status">لا توجد نقاط ولاء في حسابك بعد.</Body> : null}
        {result.page.accounts.map(account => <Stack key={account.id} gap="xs">
          <Body>{account.programScope === "platform" ? "برنامج المنصة" : `برنامج المتجر #${account.storeId}`}</Body>
          <Body>{`الرصيد المتاح: ${account.pointsBalance} نقطة`}</Body>
        </Stack>)}
        {cursors.length > 1 ? <Button variant="secondary" onPress={() => setCursors(v => v.slice(0, -1))}>
          الصفحة السابقة
        </Button> : null}
        {result.page.nextBeforeId !== null ? <Button variant="secondary" onPress={() => {
          const next = result.page.nextBeforeId;
          if (next !== null) setCursors(v => [...v, next]);
        }}>أرصدة أقدم</Button> : null}
      </> : null}
      <Button variant="secondary" disabled={!result} onPress={() => {
        setCursors([undefined]);
        setAttempt(v => v + 1);
      }}>{result && "error" in result ? "إعادة المحاولة" : "تحديث الأرصدة"}</Button>
    </Stack>
  );
}

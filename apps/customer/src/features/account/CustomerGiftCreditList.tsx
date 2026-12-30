import { useEffect, useState } from "react";
import { formatMoney, type GiftCreditPage, type ProductClient, type Session } from "@bthwani/api-client";
import { Body, Button, Row, SectionTitle, Stack } from "@bthwani/ui/components";

const giftStateLabels = {
  pending_recipient_verification: "بانتظار التوثيق",
  active: "نشط",
  partially_redeemed: "مستخدم جزئيًا",
  fully_redeemed: "مستخدم بالكامل",
  cancelled: "ملغى",
  exceptional_review: "قيد المراجعة",
};

type Client = Pick<ProductClient, "readMyGiftCredits">;

export function CustomerGiftCreditList({ client, session, onSelect, disabled }: {
  client: Client;
  session: Session;
  onSelect: (id: number) => void;
  disabled: boolean;
}) {
  const [cursors, setCursors] = useState<(number | undefined)[]>([undefined]);
  const [attempt, setAttempt] = useState(0);
  const [loaded, setLoaded] = useState<{
    client: Client; session: Session; cursor: number | undefined; attempt: number;
    result: { page: GiftCreditPage } | { error: true };
  }>();
  const cursor = cursors[cursors.length - 1];
  const result = loaded?.client === client && loaded.session === session &&
    loaded.cursor === cursor && loaded.attempt === attempt ? loaded.result : undefined;

  useEffect(() => {
    let active = true;
    function show(result: { page: GiftCreditPage } | { error: true }) {
      if (active) setLoaded({ client, session, cursor, attempt, result });
    }
    void client.readMyGiftCredits(session, cursor).then(page => show({ page }), () => show({ error: true }));
    return () => { active = false; };
  }, [client, session, cursor, attempt]);

  return <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
    <SectionTitle>أرصدة هداياي</SectionTitle>
    {!result ? <Body role="status">جارٍ تحميل أرصدة الهدايا…</Body> : null}
    {result && "error" in result ? <Body role="alert" color="warning">تعذّر تحميل الأرصدة. أعد المحاولة.</Body> : null}
    {result && "page" in result ? <>
      {!result.page.credits.length ? <Body role="status">لا توجد أرصدة هدايا في حسابك بعد.</Body> : null}
      {result.page.credits.map(credit => <Row key={credit.id} alignItems="center" gap="sm"
        justifyContent="space-between" borderTopWidth={1} borderColor="border" padding="sm">
        <Stack flex={1} gap="xs">
          <Body emphasis="strong">{`هدية #${credit.id}`}</Body>
          <Body color="muted">{`${giftStateLabels[credit.state]} · المتبقي ${formatMoney(credit.remainingMinor, credit.currency)}`}</Body>
        </Stack>
        <Button variant="secondary" compact disabled={disabled} aria-label={`عرض هدية #${credit.id}`}
          onPress={() => onSelect(credit.id)}>عرض</Button>
      </Row>)}
      {cursors.length > 1 ? <Button variant="secondary" onPress={() => setCursors(v => v.slice(0, -1))}>
        الصفحة السابقة
      </Button> : null}
      {result.page.nextBeforeId !== null ? <Button variant="secondary" onPress={() => {
        const next = result.page.nextBeforeId;
        if (next !== null) setCursors(v => [...v, next]);
      }}>هدايا أقدم</Button> : null}
    </> : null}
    <Button variant="secondary" disabled={!result} onPress={() => {
      setCursors([undefined]);
      setAttempt(v => v + 1);
    }}>تحديث الأرصدة</Button>
  </Stack>;
}

import { useState } from "react";
import Feather from "@expo/vector-icons/Feather";
import {
  formatMoney,
  type CaptainCodCustodySummary,
  type CodDiscrepancy,
  type Session,
} from "@bthwani/api-client";
import {CodCollectionForm} from './CodCollectionForm';
import {CodAttemptRecovery} from './CodAttemptRecovery';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  EmptyState,
  MetricTile,
  Row,
  SectionTitle,
  Stack,
} from "@bthwani/ui/components";
import type { ProductClient as Client } from "@bthwani/api-client";
import { useDesignTheme } from "@bthwani/ui/theme";
import { useProductDateTime } from "@bthwani/ui/date-time";


type Props = {
  client: Client;
  session: Session;
  initialSummary: CaptainCodCustodySummary;
};

export function CodCustodyPanel({ client, session, initialSummary }: Props) {
  const theme = useDesignTheme();
  const formatDate = useProductDateTime();
  const [summary, setSummary] = useState<CaptainCodCustodySummary>(initialSummary);
  const [refreshing, setRefreshing] = useState(false);
  const [older, setOlder] = useState<CodDiscrepancy[]>([]);
  const [more, setMore] = useState(initialSummary.discrepancies.length===100);
  const [loadingOlder, setLoadingOlder] = useState(false);
  const [notice, setNotice] = useState<{ tone: "success" | "warning" | "danger"; text: string } | null>(null);

  async function refresh() {
    setRefreshing(true);
    try {
      const next=await client.captainCodCustody(session);
      setSummary(next);
      setOlder([]);
      setMore(next.discrepancies.length===100);
    } catch {
      setNotice({ tone: "warning", text: "تعذر تحديث سجل العهدة النقدية." });
    } finally {
      setRefreshing(false);
    }
  }

  async function loadOlder() {
    const last=older[older.length-1]??summary.discrepancies[summary.discrepancies.length-1];
    if(!last||loadingOlder)return;
    setLoadingOlder(true);
    try{
      const page=await client.captainCodDiscrepancies(session,last.orderId);
      setOlder(prev=>[...prev,...page]);
      setMore(page.length===100);
    }catch{setNotice({tone:'warning',text:'تعذّر تحميل الفروق السابقة. أعد المحاولة.'})}
    finally{setLoadingOlder(false)}
  }

  const openCount = summary.records.filter((r) => r.status === "collected" && r.collectionMode !== "retain").length;

  return (
    <Stack gap="lg" testID="captain-cod-custody">
      <Row gap="md" flexWrap="wrap">
        <MetricTile
          label="طلبات بانتظار تأكيد النقد"
          value={summary.pendingOrders.length}
          tone={summary.pendingOrders.length > 0 ? "warning" : "neutral"}
        />
        <MetricTile
          label="مبالغ قيد العهدة"
          value={openCount}
          tone={openCount > 0 ? "accent" : "success"}
        />
        {summary.balances.map((b) => (
          <MetricTile
            key={b.currency}
            label={`الرصيد غير المسلّم (${b.currency})`}
            value={formatMoney(b.balanceMinor, b.currency)}
            tone="warning"
          />
        ))}
        {summary.coverage?.map((b) => (
          <MetricTile
            key={b.currency}
            label={`تغطية الطلبات المتاحة (${b.currency})`}
            value={formatMoney(b.availableMinor, b.currency)}
            tone="accent"
          />
        ))}
        {summary.coverage?.filter((b) => b.reservedMinor > 0).map((b) => (
          <MetricTile
            key={b.currency}
            label={`تغطية محجوزة للطلبات (${b.currency})`}
            value={formatMoney(b.reservedMinor, b.currency)}
            tone="neutral"
          />
        ))}
      </Row>

      {notice ? <Banner tone={notice.tone}>{notice.text}</Banner> : null}

      <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
        <SectionTitle>طلبات مسلّمة بانتظار تأكيد الاستلام النقدي</SectionTitle>
        <Button compact touchTarget variant="ghost" disabled={refreshing} onPress={() => void refresh()}>
          {refreshing ? "جارٍ التحديث…" : "تحديث العهدة"}
        </Button>
      </Row>

      {summary.pendingOrders.length ? (
        summary.pendingOrders.map((order) => (
          <Card key={order.orderId} padding="lg" gap="sm" testID={`captain-cod-order-${order.orderId}`}>
            <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
              <Stack gap="xxs">
                <Body emphasis="strong">{`طلب #${order.orderId}`}</Body>
                <Body size="caption" color="muted">{`المتجر #${order.storeId}`}</Body>
              </Stack>
              <Badge tone="warning">{formatMoney(order.totalMinor, order.currency)}</Badge>
            </Row>
            <Body size="caption" color="muted">
              لا يُفترض تحصيل النقد بمجرد إتمام التسليم. اضغط للتأكيد فقط بعد استلام المبلغ فعليًا من العميل.
            </Body>
            <CodCollectionForm order={order} client={client} session={session} onSaved={refresh}/>
          </Card>
        ))
      ) : (
        <EmptyState
          icon={<Feather name="check-circle" size={24} color={theme.accent} />}
          title="لا توجد طلبات معلقة لتأكيد النقد"
          description="ستظهر الطلبات المسلّمة غير المدفوعة بالمحفظة هنا لتأكيد استلامها النقدي."
        />
      )}

      <CodAttemptRecovery client={client} session={session} pendingIds={summary.pendingOrders.map(o=>o.orderId)} revision={summary} onSaved={refresh}/>

      {summary.discrepancies.length ? <>
        <SectionTitle>فروق النقد قيد المراجعة</SectionTitle>
        {[...summary.discrepancies,...older].map(row=><Card key={row.orderId} padding="lg" gap="xs">
          <Body emphasis="strong">{`طلب #${row.orderId}`}</Body>
          <Body>{`المستحق ${formatMoney(row.expectedMinor,row.currency)} · الصافي ${formatMoney(row.netCashMinor,row.currency)}`}</Body>
          <Body>{`الفرق ${formatMoney(row.differenceMinor,row.currency)}`}</Body>
          <Badge tone="warning">لدى الدعم والمالية</Badge>
        </Card>)}
        {more?<Button variant="ghost" disabled={loadingOlder} onPress={()=>void loadOlder()}>تحميل فروق سابقة</Button>:null}
      </> : null}

      <SectionTitle>سجل العهدة النقدية</SectionTitle>
      {summary.records.length ? (
        summary.records.map((rec) => (
          <Card key={rec.orderId} padding="lg" gap="xs">
            <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
              <Body emphasis="strong">{`طلب #${rec.orderId} · ${formatMoney(rec.amountMinor, rec.currency)}`}</Body>
              <Badge tone={rec.status === "handed_over" ? "success" : "warning"}>
                {rec.collectionMode === "retain" ? "النقد يحتفظ به الكابتن" : rec.status === "handed_over" ? "تم التسليم للمشغل" : "في عهدة الكابتن"}
              </Badge>
            </Row>
            <Body size="caption" color="muted">{`تاريخ التحصيل: ${formatDate(rec.collectedAt)} · قيد #${rec.collectEntryId}`}</Body>
            {rec.handedOverAt && rec.handoverEntryId ? (
              <Body size="caption" color="success">{`تاريخ التسليم: ${formatDate(rec.handedOverAt)} · قيد #${rec.handoverEntryId}`}</Body>
            ) : null}
          </Card>
        ))
      ) : (
        <EmptyState
          icon={<Feather name="briefcase" size={24} color={theme.accent} />}
          title="لا توجد سجلات عهدة نقدية بعد"
          description="ستظهر هنا جميع المبالغ التي أكدت استلامها وحالة تسليمها للمشغل."
        />
      )}
    </Stack>
  );
}

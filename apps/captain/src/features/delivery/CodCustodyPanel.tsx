import { useRef, useState } from "react";
import Feather from "@expo/vector-icons/Feather";
import {
  formatMoney,
  ServiceError,
  type CaptainCodCustodySummary,
  type Session,
} from "@bthwani/api-client";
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
} from "@bthwani/ui-expo/components";
import type { Client } from "@bthwani/ui-expo/delivery-board";
import { useDesignTheme } from "@bthwani/ui-expo/theme";
import { useProductDateTime } from "@bthwani/ui-expo/date-time";

function makeRequestId(): string {
  if (typeof globalThis.crypto?.randomUUID === "function") {
    return globalThis.crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) bytes[i] = Math.floor(Math.random() * 256);
  bytes[6] = ((bytes[6] ?? 0) & 0x0f) | 0x40;
  bytes[8] = ((bytes[8] ?? 0) & 0x3f) | 0x80;
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

type Props = {
  client: Client;
  session: Session;
  initialSummary: CaptainCodCustodySummary;
};

export function CodCustodyPanel({ client, session, initialSummary }: Props) {
  const theme = useDesignTheme();
  const formatDate = useProductDateTime();
  const [summary, setSummary] = useState<CaptainCodCustodySummary>(initialSummary);
  const [busyOrder, setBusyOrder] = useState<number | null>(null);
  const [refreshing, setRefreshing] = useState(false);
  const [notice, setNotice] = useState<{ tone: "success" | "warning" | "danger"; text: string } | null>(null);
  // Retain one requestId per order until confirmed so retries are idempotent.
  const requestIds = useRef<Map<number, string>>(new Map());

  async function refresh() {
    setRefreshing(true);
    try {
      setSummary(await client.captainCodCustody(session));
    } catch {
      setNotice({ tone: "warning", text: "تعذر تحديث سجل العهدة النقدية." });
    } finally {
      setRefreshing(false);
    }
  }

  async function confirmCollected(orderId: number) {
    let reqId = requestIds.current.get(orderId);
    if (!reqId) {
      reqId = makeRequestId();
      requestIds.current.set(orderId, reqId);
    }
    setBusyOrder(orderId);
    setNotice(null);
    try {
      await client.recordCaptainCodCollection(session, orderId, reqId);
      requestIds.current.delete(orderId);
      setNotice({ tone: "success", text: `تم تسجيل تحصيل النقد للطلب #${orderId}.` });
      setSummary(await client.captainCodCustody(session));
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        requestIds.current.delete(orderId);
        setNotice({ tone: "warning", text: `تم تسجيل تحصيل هذا الطلب مسبقًا أو لا يقبل التحصيل النقدي.` });
        await refresh();
      } else {
        setNotice({ tone: "danger", text: `تعذر تسجيل التحصيل النقدي للطلب #${orderId}. يمكنك إعادة المحاولة بأمان.` });
      }
    } finally {
      setBusyOrder(null);
    }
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
        <Button compact touchTarget variant="ghost" disabled={refreshing || busyOrder !== null} onPress={() => void refresh()}>
          {refreshing ? "جارٍ التحديث…" : "تحديث العهدة"}
        </Button>
      </Row>

      {summary.pendingOrders.length ? (
        summary.pendingOrders.map((order) => (
          <Card key={order.orderId} padding="lg" gap="sm">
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
            <Button
              variant="primary"
              touchTarget
              disabled={busyOrder !== null}
              onPress={() => void confirmCollected(order.orderId)}
            >
              {busyOrder === order.orderId ? "جارٍ التسجيل…" : "تأكيد استلام النقد"}
            </Button>
          </Card>
        ))
      ) : (
        <EmptyState
          icon={<Feather name="check-circle" size={24} color={theme.accent} />}
          title="لا توجد طلبات معلقة لتأكيد النقد"
          description="ستظهر الطلبات المسلّمة غير المدفوعة بالمحفظة هنا لتأكيد استلامها النقدي."
        />
      )}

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

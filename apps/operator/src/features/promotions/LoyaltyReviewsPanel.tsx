import { useEffect, useRef, useState } from "react";
import { Alert, Button, Card, Empty, Space, Tag, Typography } from "antd";
import {
  ServiceError, formatMoney, type LoyaltyReview, type LoyaltyReviewPage, type productClient, type Session,
} from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const reasonLabels: Record<LoyaltyReview["reasons"][number], string> = {
  overlap_review: "تداخل برامج الولاء",
  currency_review: "اختلاف العملة",
  range_review: "النقاط خارج النطاق المدعوم",
  shortfall_review: "رصيد غير كافٍ للتسوية",
  evidence_review: "أدلة الاسترداد تحتاج مراجعة",
};

export function LoyaltyReviewsPanel(props: Props) {
  return <ReviewQueue key={props.client.context(props.session)} {...props} />;
}

function ReviewQueue({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [cursors, setCursors] = useState<(number | undefined)[]>([undefined]);
  const [page, setPage] = useState<LoyaltyReviewPage>();
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  const [refresh, setRefresh] = useState(0);
  const sequence = useRef(0);
  const before = cursors[cursors.length - 1];

  // biome-ignore lint/correctness/useExhaustiveDependencies: Refresh explicitly reloads the current page.
  useEffect(() => {
    const request = ++sequence.current;
    setPage(undefined);
    setError("");
    setLoading(true);
    void client.readLoyaltyReviewPage(session, before).then(data => {
      if (request === sequence.current) setPage(data);
    }).catch(err => {
      if (request !== sequence.current) return;
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handle(err);
        setError("لا تتوفر صلاحية عرض مراجعات الولاء.");
      } else setError("تعذر تحميل مراجعات الولاء.");
    }).finally(() => {
      if (request === sequence.current) setLoading(false);
    });
    return () => { sequence.current++; };
  }, [client, session, before, refresh, handle]);

  return <Card title="مراجعات الولاء المعلقة" extra={
    <Button loading={loading} onClick={() => { setCursors([undefined]); setRefresh(v => v + 1); }}>تحديث</Button>
  }>
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      <Typography.Text type="secondary">حالات غير محسومة للعرض والمراجعة. لا تتغير الأرصدة من هذه الشاشة.</Typography.Text>
      {error ? <Alert type="warning" showIcon title={error} action={
        <Button onClick={() => setRefresh(v => v + 1)}>إعادة المحاولة</Button>
      } /> : null}
      {page && !page.items.length ? <Empty description="لا توجد مراجعات ولاء معلقة في هذه الصفحة" /> : null}
      {page?.items.map(row => <Card key={row.orderId} size="small" title={`طلب #${row.orderId} · متجر #${row.storeId}`}
        extra={<Tag color="warning">غير محسوم</Tag>}>
        <Space orientation="vertical" size="small">
          {row.reasons.map(reason => <Typography.Text key={reason}>{reasonLabels[reason]}</Typography.Text>)}
          <Typography.Text>{`قيمة السلع ${formatMoney(row.goodsSubtotalMinor, row.currency)} · الخصم ${formatMoney(row.discountMinor, row.currency)}`}</Typography.Text>
          {row.candidateRevisionIds.length ? <Typography.Text>{`نسخ البرامج: ${row.candidateRevisionIds.map(id => `#${id}`).join("، ")}`}</Typography.Text> : null}
          {row.shortfallPoints > 0 ? <Typography.Text>{`النقاط غير المغطاة: ${row.shortfallPoints}`}</Typography.Text> : null}
          {row.reviewCount > 1 ? <Typography.Text>{`عدد سجلات المراجعة: ${row.reviewCount}`}</Typography.Text> : null}
        </Space>
      </Card>)}
      {page ? <Space>
        {cursors.length > 1 ? <Button onClick={() => setCursors(v => v.slice(0, -1))}>الصفحة السابقة</Button> : null}
        {page.nextBeforeOrderId !== null ? <Button onClick={() => {
          const next = page.nextBeforeOrderId;
          if (next !== null) setCursors(v => [...v, next]);
        }}>مراجعات أقدم</Button> : null}
      </Space> : null}
    </Space>
  </Card>;
}

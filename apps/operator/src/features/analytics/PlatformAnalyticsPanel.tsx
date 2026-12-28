import { useCallback, useEffect, useRef, useState } from "react";
import {
  Alert,
  Button,
  Card,
  Col,
  Empty,
  Row,
  Segmented,
  Skeleton,
  Space,
  Table,
  Tag,
  Typography,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  formatMoney,
  type OperatorPlatformAnalytics,
  type OperatorTopStore,
  type OperatorOrderMonitorFilters,
  type Session,
  type StorePerformanceDays,
  type productClient,
} from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";
import { spacing } from "@bthwani/design-system";
import { OperatorIcon } from "../../ui/OperatorIcon";
import type {OperatorSectionView} from "../../ui/operator-destination";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onNavigate: (key: string, targetId?: number, storeId?: number, orderStatus?: OperatorOrderMonitorFilters['status'],view?:OperatorSectionView) => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const timeSlotLabels: Record<OperatorPlatformAnalytics["demandHeatmap"][number]["timeSlot"], string> = {
  overnight: "الليل (00–06)",
  morning: "الصباح (06–12)",
  afternoon: "الظهيرة (12–18)",
  evening: "المساء (18–24)",
};

const statusLabels: Record<keyof OperatorPlatformAnalytics["counts"], { label: string; color: string }> = {
  pending: { label: "بانتظار القبول", color: "warning" },
  accepted: { label: "قيد التحضير", color: "processing" },
  ready: { label: "جاهز للتسليم", color: "processing" },
  completed: { label: "مكتمل", color: "success" },
  cancelled: { label: "ملغي", color: "default" },
  rejected: { label: "مرفوض", color: "error" },
};
const statusKeys = Object.keys(statusLabels) as (keyof OperatorPlatformAnalytics["counts"])[];
const windowDate = new Intl.DateTimeFormat("ar-YE", {
  timeZone: "Asia/Aden", year: "numeric", month: "short", day: "numeric",
  hour: "2-digit", minute: "2-digit", second: "2-digit",
});

export function PlatformAnalyticsPanel({
  client,
  session,
  onNavigate,
  onUnauthorized,
  onForbidden,
}: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [days, setDays] = useState<StorePerformanceDays>(7);
  const [heatSlot, setHeatSlot] = useState<"all" | OperatorPlatformAnalytics["demandHeatmap"][number]["timeSlot"]>("all");
  const [snapshot, setSnapshot] = useState<{ days: StorePerformanceDays; client: Props["client"]; session: Session; data: OperatorPlatformAnalytics; receivedAt: string } | null>(null);
  const data = snapshot?.days === days && snapshot.client === client && snapshot.session === session ? snapshot.data : null;
  const request = useRef(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async (selectedDays: StorePerformanceDays) => {
    const read = ++request.current;
    setLoading(true);
    setError(null);
    try {
      const result = await client.operatorPlatformAnalytics(session, selectedDays);
      if (read === request.current) setSnapshot({ days: selectedDays, client, session, data: result, receivedAt: new Date().toISOString() });
    } catch (err) {
      if (read !== request.current) return;
      setSnapshot(null);
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية عرض تحليلات المنصة لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل تحليلات المنصة حاليًا.");
    } finally {
      if (read === request.current) setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load(days);
    return () => { request.current++; };
  }, [days, load]);

  const totalOrders = data
    ? statusKeys.reduce((sum, key) => sum + data.counts[key], 0)
    : 0;
  const completionRate = data && totalOrders > 0
    ? `${Math.round((data.counts.completed / totalOrders) * 100)}%`
    : "—";

  const topStoreColumns: ColumnsType<OperatorTopStore> = [
    {
      title: "المتجر",
      dataIndex: "storeName",
      render: (name: string, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{name}</Typography.Text>
          <Typography.Text type="secondary">#{row.storeId}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الطلبات المكتملة",
      dataIndex: "completedOrders",
    },
    {
      title: "إجمالي المبيعات",
      key: "total",
      render: (_, row) => (
        <Typography.Text strong>
          {formatMoney(row.totalMinor, row.currency)}
        </Typography.Text>
      ),
    },
    {
      title: "الإجراء",
      key: "action",
      render: (_, row) => (
        <Button size="small" onClick={() => onNavigate("order-monitor", undefined, row.storeId, "completed")}>
          عرض الطلبات المكتملة
        </Button>
      ),
    },
  ];

  const platformCards: {label:string;value:number;target:string;view?:OperatorSectionView;action:string}[] = data
    ? [
        { label: "المتاجر المنشورة", value: data.platform.publishedStores, target: "stores", view:"published", action:"عرض المتاجر المنشورة" },
        { label: "متاجر بانتظار المراجعة", value: data.platform.pendingStores, target: "stores", action:"عرض طلبات النشر" },
        { label: "كباتن نشطون", value: data.platform.activeCaptains, target: "captains", view:"active", action:"عرض الكباتن النشطين" },
        { label: "حالات دعم مفتوحة", value: data.platform.openSupportCases, target: "support", view:"open", action:"عرض الحالات المفتوحة" },
        { label: "طلبات بانتظار التسوية", value: data.platform.unsettledOrders, target: "ledger", view:"unsettled", action:"عرض طلبات التسوية" },
      ]
    : [];

  return (
    <Space orientation="vertical" size="large" style={{ width: "100%" }}>
      <Card styles={{ body: { padding: spacing.lg } }}>
        <Space wrap style={{ width: "100%", justifyContent: "space-between" }}>
          <Space wrap>
            <Segmented<StorePerformanceDays>
              value={days}
              onChange={(value) => {
                if (value === days) return;
                request.current++;
                setError(null);
                setLoading(true);
                setDays(value);
              }}
              options={[
                { label: "آخر 7 أيام", value: 7 },
                { label: "آخر 30 يومًا", value: 30 },
              ]}
            />
            {data ? (
              <Typography.Text type="secondary" data-testid="analytics-window">
                من <time dateTime={data.from}>{windowDate.format(new Date(data.from))}</time>{" "}
                إلى <time dateTime={data.until}>{windowDate.format(new Date(data.until))}</time> (النهاية غير مشمولة)
              </Typography.Text>
            ) : null}
            {data && snapshot?.receivedAt ? (
              <Typography.Text type="secondary" data-testid="analytics-received-at">
                وقت استلام قراءة التحليلات{" "}
                <time dateTime={snapshot.receivedAt}>{windowDate.format(new Date(snapshot.receivedAt))}</time>
              </Typography.Text>
            ) : null}
          </Space>
          <Button
            icon={<OperatorIcon name="refresh" size={16} />}
            loading={loading}
            onClick={() => void load(days)}
          >
            تحديث التحليلات
          </Button>
        </Space>
      </Card>

      {error ? (
        <Alert
          type="warning"
          showIcon
          title={error}
          action={
            <Button size="small" onClick={() => void load(days)}>
              إعادة المحاولة
            </Button>
          }
        />
      ) : null}

      {data ? (
        <Card title="أعمال تحتاج مراجعة">
          <Space orientation="vertical" size="small" style={{ width: "100%" }}>
            {[
              { count: data.platform.unsettledOrders, label: "طلبات بانتظار التسوية", action: "مراجعة التسويات", target: "ledger", view:"unsettled" as const },
              { count: data.platform.pendingStores, label: "متاجر بانتظار المراجعة", action: "مراجعة المتاجر", target: "stores", view:undefined },
              { count: data.platform.openSupportCases, label: "حالات دعم مفتوحة", action: "مراجعة حالات الدعم", target: "support", view:"open" as const },
            ].filter(item => item.count > 0).map(item => (
              <Space key={item.target} style={{ width: "100%", justifyContent: "space-between" }}>
                <Typography.Text>{item.label} · {item.count}</Typography.Text>
                <Button size="small" onClick={() => onNavigate(item.target,undefined,undefined,undefined,item.view)}>{item.action}</Button>
              </Space>
            ))}
            {data.platform.pendingStores + data.platform.openSupportCases + data.platform.unsettledOrders === 0
              ? <Typography.Text type="secondary">لا توجد عناصر معلقة في هذه الأقسام حاليًا.</Typography.Text>
              : null}
          </Space>
        </Card>
      ) : null}

      <Card title="ملخص المنصة المباشر">
        {data ? (
          <Typography.Paragraph type="secondary" data-testid="platform-snapshot-time">
            أعداد المنصة عند <time dateTime={data.until}>{windowDate.format(new Date(data.until))}</time> بتوقيت عدن، لجميع الفترات
          </Typography.Paragraph>
        ) : null}
        {loading && !data ? (
          <Skeleton active paragraph={{ rows: 2 }} />
        ) : (
          <Row gutter={[16, 16]}>
            {platformCards.map((card) => (
              <Col xs={24} sm={12} md={8} xl={4} key={card.label} style={{ flex: "1 1 180px" }}>
                <Card size="small" styles={{ body: { padding: spacing.md } }}>
                  <Space orientation="vertical" size={4} style={{ width: "100%" }}>
                    <Typography.Text type="secondary">{card.label}</Typography.Text>
                    <Typography.Title level={3} style={{ margin: 0 }}>
                      {card.value}
                    </Typography.Title>
                    <Button
                      type="link"
                      size="small"
                      style={{ paddingInline: 0 }}
                      onClick={() => onNavigate(card.target,undefined,undefined,undefined,card.view)}
                    >
                      {card.action}
                    </Button>
                  </Space>
                </Card>
              </Col>
            ))}
          </Row>
        )}
      </Card>

      <Card
        title="حركة الطلبات خلال الفترة"
        extra={<Typography.Text type="secondary">نسبة المكتمل من الطلبات المنشأة: {completionRate}</Typography.Text>}
      >
        {loading && !data ? (
          <Skeleton active paragraph={{ rows: 3 }} />
        ) : data ? (
          <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
            <Row gutter={[12, 12]}>
              <Col xs={12} sm={8} md={6}>
                <Card size="small">
                  <Typography.Text type="secondary">إجمالي الطلبات</Typography.Text>
                  <Typography.Title level={4} style={{ margin: 0 }}>
                    {totalOrders}
                  </Typography.Title>
                </Card>
              </Col>
              {statusKeys.map((key) => (
                <Col xs={12} sm={8} md={6} key={key}>
                  <Card size="small">
                    <Space orientation="vertical" size={4}>
                      <Tag color={statusLabels[key].color}>{statusLabels[key].label}</Tag>
                      <Typography.Title level={4} style={{ margin: 0 }}>
                        {data.counts[key]}
                      </Typography.Title>
                    </Space>
                  </Card>
                </Col>
              ))}
            </Row>
            <Typography.Text type="secondary">
              الأرقام تمثل الحالة الحالية للطلبات المنشأة خلال الفترة المحددة. النسبة هي الطلبات المكتملة
              {" "}({data.counts.completed}) من جميع الطلبات المنشأة ({totalOrders})، بما فيها الطلبات الجارية والملغاة والمرفوضة.
            </Typography.Text>
          </Space>
        ) : null}
      </Card>

      <Row gutter={[16, 16]}>
        <Col xs={24} lg={10}>
          <Card title="المبيعات المكتملة حسب العملة" style={{ height: "100%" }}>
            {loading && !data ? (
              <Skeleton active paragraph={{ rows: 3 }} />
            ) : data && data.completedSales.length > 0 ? (
              <Space orientation="vertical" size="small" style={{ width: "100%" }}>
                {data.completedSales.map((sale) => (
                  <Card size="small" key={sale.currency}>
                    <Space style={{ width: "100%", justifyContent: "space-between" }}>
                      <Typography.Text strong>
                        {formatMoney(sale.totalMinor, sale.currency)}
                      </Typography.Text>
                      <Typography.Text type="secondary">
                        {sale.orderCount} طلب مكتمل
                      </Typography.Text>
                    </Space>
                  </Card>
                ))}
                <Typography.Text type="secondary">
                  لا تشمل رسوم التوصيل أو التسويات أو المرتجعات.
                </Typography.Text>
              </Space>
            ) : data ? (
              <Empty description="لا توجد مبيعات مكتملة خلال الفترة" />
            ) : null}
          </Card>
        </Col>
        <Col xs={24} lg={14}>
          <Card title="أعلى المتاجر نشاطًا" style={{ height: "100%" }}>
            <Typography.Paragraph type="secondary">تفتح الطلبات المكتملة للمتجر عبر جميع الفترات والعملات.</Typography.Paragraph>
            {data || loading ? <Table
              rowKey={(row) => `${row.storeId}-${row.currency}`}
              columns={topStoreColumns}
              dataSource={data?.topStores ?? []}
              loading={loading}
              pagination={false}
              scroll={{ x: 420 }}
              locale={{ emptyText: <Empty description="لا توجد طلبات مكتملة للمتاجر خلال الفترة" /> }}
            /> : null}
          </Card>
        </Col>
      </Row>
      <Card
        data-testid="operator-demand-heatmap"
        title="خريطة تجمعات الطلب (Demand Heatmap)"
        extra={
          <Segmented
            size="small"
            value={heatSlot}
            onChange={(value) => setHeatSlot(value as typeof heatSlot)}
            options={[
              { label: "الكل", value: "all" },
              { label: "الصباح", value: "morning" },
              { label: "الظهيرة", value: "afternoon" },
              { label: "المساء", value: "evening" },
              { label: "الليل", value: "overnight" },
            ]}
          />
        }
      >
        <Typography.Paragraph type="secondary">
          كثافة طلبات التوصيل مجمّعة حسب المنطقة والوقت (بتوقيت عدن) خلال آخر {days} يومًا دون كشف مواقع عملاء فردية (القرار #278).
        </Typography.Paragraph>
        {loading && !data ? (
          <Skeleton active paragraph={{ rows: 2 }} />
        ) : data ? (() => {
          const cells = heatSlot === "all"
            ? data.demandHeatmap
            : data.demandHeatmap.filter((cell) => cell.timeSlot === heatSlot);
          if (cells.length === 0) {
            return <Empty description="لا توجد تجمعات طلبات ضمن المنطقة والوقت المحددين" />;
          }
          const maxOrders = Math.max(1, ...cells.map((cell) => cell.orderCount));
          return (
            <Row gutter={[12, 12]}>
              {cells.map((cell) => {
                const intensity = Math.round((cell.orderCount / maxOrders) * 100);
                return (
                  <Col xs={24} sm={12} md={8} lg={6} key={`heat-${cell.serviceAreaId}-${cell.timeSlot}`}>
                    <Card size="small" className="operator-volume-card">
                      <Space orientation="vertical" size={2} style={{ width: "100%" }}>
                        <Typography.Text strong>{cell.cityName} — {cell.areaName}</Typography.Text>
                        <Space style={{ width: "100%", justifyContent: "space-between" }}>
                          <Tag>{timeSlotLabels[cell.timeSlot]}</Tag>
                          <Tag>{intensity}%</Tag>
                        </Space>
                        <Typography.Text type="secondary">
                          {cell.orderCount} طلب · {cell.completedOrders} مكتمل
                        </Typography.Text>
                        <div className="operator-volume-track" aria-hidden="true"><span style={{ width: `${intensity}%` }} /></div>
                      </Space>
                    </Card>
                  </Col>
                );
              })}
            </Row>
          );
        })() : null}
      </Card>
    </Space>
  );
}

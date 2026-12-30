import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Card, Empty, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  formatMoney,
  type OperatorStoreCoupon,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { OperatorIcon } from "../../ui/OperatorIcon";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";
import { PlatformLoyaltyProgram } from "./PlatformLoyaltyProgram";
import { LoyaltyBudgetPanel } from "./LoyaltyBudgetPanel";
import { LoyaltyReviewsPanel } from "./LoyaltyReviewsPanel";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onNavigate: (key: string, targetId?: number) => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

function formatDiscount(row: OperatorStoreCoupon) {
  if (row.discountType !== "fixed_minor") {
    const percent = `${(row.discountValue / 100).toFixed(row.discountValue % 100 === 0 ? 0 : 2)}%`;
    return row.discountType === "buy_x_get_y" ? `${percent} للمكافأة` : percent;
  }
  return formatMoney(row.discountValue, row.currency ?? "YER");
}

export function PromotionsPanel({
  client,
  session,
  onNavigate,
  onUnauthorized,
  onForbidden,
}: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<OperatorStoreCoupon[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const data = await client.operatorCoupons(session);
      setRows(data);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setRows([]);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية عرض الكوبونات لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل قائمة الكوبونات.");
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  const columns: ColumnsType<OperatorStoreCoupon> = [
    {
      title: "الرمز والعنوان",
      key: "code",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{row.code}</Typography.Text>
          <Typography.Text type="secondary">{row.title}</Typography.Text>
          {row.customerBound?<Tag color="processing">مخصص لعميل واحد</Tag>:null}
        </Space>
      ),
    },
    {
      title: "المتجر",
      key: "store",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text>{row.storeName}</Typography.Text>
          <Typography.Text type="secondary">#{row.storeId}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الخصم",
      key: "discount",
      render: (_, row) => <Typography.Text strong>{formatDiscount(row)}</Typography.Text>,
    },
    {
      title: "التمويل",
      key: "funding",
      render: () => <Tag color="processing">تمويل التاجر</Tag>,
    },
    {
      title: "الاستخدام",
      key: "usage",
      render: (_, row) =>
        row.maxRedemptions !== null && row.maxRedemptions !== undefined
          ? `${row.redeemedCount} / ${row.maxRedemptions}`
          : `${row.redeemedCount}`,
    },
    {
      title: "الحالة",
      dataIndex: "active",
      render: (active: boolean) =>
        active ? <Tag color="success">نشط</Tag> : <Tag color="default">متوقف</Tag>,
    },
    {
      title: "الإجراء",
      key: "action",
      render: (_, row) => (
        <Button size="small" onClick={() => onNavigate("stores", row.storeId)}>
          مراجعة المتجر
        </Button>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
    <Card
      title="كوبونات المتاجر المفعّلة بتمويل التاجر"
      extra={
        <Button
          icon={<OperatorIcon name="refresh" size={16} />}
          loading={loading}
          onClick={() => void load()}
        >
          تحديث القائمة
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Alert
          type="info"
          showIcon
          title="هذا العرض للقراءة فقط من مالك العروض (promotions). التمويل الحالي مقتصر على التاجر ولا يسمح بالتكديس التلقائي."
        />
        {error ? (
          <Alert
            type="warning"
            showIcon
            title={error}
            action={
              <Button size="small" onClick={() => void load()}>
                إعادة المحاولة
              </Button>
            }
          />
        ) : null}
        {!error?<Table
          rowKey="id"
          columns={columns}
          dataSource={rows}
          loading={loading}
          scroll={{ x: 760 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          locale={{ emptyText: <Empty description="لا توجد كوبونات مسجلة حتى الآن" /> }}
        />:null}
      </Space>
    </Card>
    <PlatformLoyaltyProgram client={client} session={session} />
    <LoyaltyReviewsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />
    <LoyaltyBudgetPanel
      client={client}
      session={session}
      onUnauthorized={onUnauthorized}
      onForbidden={onForbidden}
    />
    </Space>
  );
}

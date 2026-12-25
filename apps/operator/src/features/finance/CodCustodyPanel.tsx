import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, Button, Card, Popconfirm, Space, Statistic, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  formatMoney,
  ServiceError,
  type CodCustodyRecord,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};


export function CodCustodyPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<CodCustodyRecord[]>([]);
  const [loading, setLoading] = useState(false);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [notice, setNotice] = useState<{ type: "success" | "warning" | "error"; text: string } | null>(null);
  const requestIds = useRef<Map<number, string>>(new Map());

  const load = useCallback(async () => {
    setLoading(true);
    try {
      setRows(await client.operatorCodCustody(session));
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setRows([]);
        handleScopedError(err);
        if (err.status === 403) {
          setNotice({ type: "warning", text: "لا تتوفر صلاحية عرض عهدة الدفع عند الاستلام لهذا الحساب." });
        }
        return;
      }
      setNotice({ type: "error", text: "تعذر تحميل سجل العهدة النقدية (COD)." });
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function settleHandover(orderId: number) {
    setBusyId(orderId);
    setNotice(null);
    try {
      let reqId = requestIds.current.get(orderId);
      if (!reqId) {
        reqId = globalThis.crypto.randomUUID();
        requestIds.current.set(orderId, reqId);
      }
      const updated = await client.settleOperatorCodHandover(session, orderId, reqId);
      requestIds.current.delete(orderId);
      setRows((prev) => prev.map((r) => (r.orderId === updated.orderId ? updated : r)));
      setNotice({ type: "success", text: `تم تأكيد تسليم النقد للطلب #${orderId} (قيد #${updated.handoverEntryId}).` });
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setRows([]);
        handleScopedError(err);
        if (err.status === 403) {
          setNotice({ type: "warning", text: "لا تتوفر صلاحية تأكيد تسليم النقد لهذا الحساب." });
        }
      } else if (err instanceof ServiceError && err.status === 409) {
        requestIds.current.delete(orderId);
        setNotice({ type: "warning", text: `تعذر تأكيد التسليم بالحالة الحالية. جارٍ تحديث القائمة.` });
        await load();
      } else {
        setNotice({ type: "error", text: `تعذر تأكيد تسليم النقد للطلب #${orderId}.` });
      }
    } finally {
      setBusyId(null);
    }
  }

  const openRows = rows.filter((r) => r.status === "collected" && r.collectionMode !== "retain");
  const columns: ColumnsType<CodCustodyRecord> = [
    { title: "الطلب", dataIndex: "orderId", key: "orderId", render: (id: number) => `#${id}` },
    { title: "الكابتن", dataIndex: "captainPersonId", key: "captainPersonId", render: (id: number) => `#${id}` },
    { title: "المتجر", dataIndex: "storeId", key: "storeId", render: (id: number) => `#${id}` },
    {
      title: "المبلغ",
      key: "amount",
      render: (_, r) => <Typography.Text strong>{formatMoney(r.amountMinor, r.currency)}</Typography.Text>,
    },
    {
      title: "الحالة",
      key: "status",
      render: (_, r) => (
        <Tag color={r.status === "handed_over" ? "success" : "warning"}>
          {r.collectionMode === "retain" ? "يحتفظ الكابتن بالنقد" : r.status === "handed_over" ? "تم التسليم" : "في عهدة الكابتن"}
        </Tag>
      ),
    },
    {
      title: "القيود",
      key: "entries",
      render: (_, r) => (
        <Space size="small">
          <Typography.Text type="secondary">{`تحصيل #${r.collectEntryId}`}</Typography.Text>
          {r.handoverEntryId ? (
            <Typography.Text type="success">{`تسليم #${r.handoverEntryId}`}</Typography.Text>
          ) : null}
        </Space>
      ),
    },
    {
      title: "إجراء",
      key: "action",
      render: (_, r) =>
        r.collectionMode === "retain" ? (
          <Typography.Text type="secondary">لا يتطلب تسليماً نقدياً</Typography.Text>
        ) : r.status === "collected" ? (
          <Popconfirm
            title="تأكيد استلام النقد من الكابتن"
            description={`سيتم ترحيل ${formatMoney(r.amountMinor, r.currency)} من حساب عهدة الكابتن إلى المقاصة.`}
            okText="تأكيد التسليم"
            cancelText="إلغاء"
            onConfirm={() => void settleHandover(r.orderId)}
          >
            <Button type="primary" size="small" loading={busyId === r.orderId} disabled={busyId !== null && busyId !== r.orderId}>
              تأكيد تسليم النقد
            </Button>
          </Popconfirm>
        ) : (
          <Typography.Text type="secondary">مكتمل</Typography.Text>
        ),
    },
  ];

  return (
    <Card
      role="region"
      aria-label="تسوية عهدة الدفع عند الاستلام (COD)"
      size="small"
      title="تسوية عهدة الدفع عند الاستلام (COD)"
      extra={
        <Button size="small" loading={loading} onClick={() => void load()}>
          تحديث
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Space size="large" wrap>
          <Statistic title="عهد مفتوحة بانتظار التسليم" value={openRows.length} />
          <Statistic title="إجمالي السجلات" value={rows.length} />
        </Space>
        {notice ? <Alert type={notice.type} showIcon title={notice.text} /> : null}
        <Table<CodCustodyRecord>
          rowKey="orderId"
          columns={columns}
          dataSource={rows}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true, showSizeChanger: false }}
          scroll={{ x: "max-content" }}
          locale={{ emptyText: <Typography.Text type="secondary">لا توجد سجلات عهدة نقدية حاليًا.</Typography.Text> }}
        />
      </Space>
    </Card>
  );
}

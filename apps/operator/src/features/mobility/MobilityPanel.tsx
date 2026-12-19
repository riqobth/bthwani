import { useEffect, useState } from "react";
import { Alert, Button, Card, Empty, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type Ride,
  type RideStatus,
  type RideVehicleClass,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { OperatorIcon } from "../../ui/OperatorIcon";

const classLabels: Record<RideVehicleClass, string> = {
  economy: "اقتصادية",
  comfort: "مريحة",
  motorcycle: "دراجة نارية",
};
const statusMeta: Record<RideStatus, { label: string; color: string }> = {
  requested: { label: "بانتظار كابتن", color: "warning" },
  assigned: { label: "تم قبول الرحلة", color: "processing" },
  arrived: { label: "وصل الكابتن", color: "processing" },
  in_progress: { label: "الرحلة جارية", color: "processing" },
  completed: { label: "مكتملة", color: "success" },
  cancelled: { label: "ملغاة", color: "default" },
};

type Props = {
  active: boolean;
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function MobilityPanel({ active, client, session, onUnauthorized, onForbidden }: Props) {
  const [rows, setRows] = useState<Ride[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [refresh, setRefresh] = useState(0);

  // biome-ignore lint/correctness/useExhaustiveDependencies: Manual refresh restarts and fences the current read cycle.
  useEffect(() => {
    let stopped = false;
    let generation = 0;
    let timer: ReturnType<typeof setTimeout> | undefined;

    async function read(current: number) {
      try {
        const rides = await client.operatorRides(session);
        if (stopped || current !== generation) return;
        setRows(rides);
        setError(null);
      } catch (err) {
        if (stopped || current !== generation) return;
        if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
          setRows([]);
          if (err.status === 401) onUnauthorized();
          else onForbidden();
          return;
        }
        setError("تعذّر تحديث رحلات الركاب. قد تكون القائمة المعروضة قديمة.");
      } finally {
        if (!stopped && current === generation) setLoading(false);
      }
      if (!stopped && current === generation) timer = setTimeout(() => void read(current), 15000);
    }

    function visibilityChanged() {
      generation++;
      clearTimeout(timer);
      if (active && document.visibilityState === "visible") void read(generation);
    }

    if (active) {
      visibilityChanged();
      document.addEventListener("visibilitychange", visibilityChanged);
    } else {
      setRows([]);
      setLoading(false);
      setError(null);
    }
    return () => {
      stopped = true;
      clearTimeout(timer);
      document.removeEventListener("visibilitychange", visibilityChanged);
    };
  }, [active, client, session, onUnauthorized, onForbidden, refresh]);

  function reload() {
    setLoading(true);
    setRefresh(value => value + 1);
  }

  const columns: ColumnsType<Ride> = [
    {
      title: "الرحلة",
      key: "id",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>#{row.id}</Typography.Text>
          <Typography.Text type="secondary">راكب #{row.customerPersonId}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "المسار",
      key: "route",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text>{`من: ${row.pickupAddress}`}</Typography.Text>
          <Typography.Text type="secondary">{`إلى: ${row.dropoffAddress}`}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الفئة",
      dataIndex: "vehicleClass",
      render: (vc: RideVehicleClass) => <Tag color="processing">{classLabels[vc]}</Tag>,
    },
    {
      title: "الكابتن",
      dataIndex: "captainPersonId",
      render: (id?: number | null) => (id ? `#${id}` : "—"),
    },
    {
      title: "الحالة",
      dataIndex: "status",
      render: (status: RideStatus) => <Tag color={statusMeta[status].color}>{statusMeta[status].label}</Tag>,
    },
  ];

  return (
    <Card
      title="رحلات نقل الركاب المستقلة"
      extra={
        <Button icon={<OperatorIcon name="refresh" size={16} />} loading={loading} onClick={reload}>
          تحديث الرحلات
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Alert
          type="info"
          showIcon
          title="الأسعار التقديرية والنهائية غير مفعّلة في هذه المرحلة الأولية حتى اعتماد التعرفة التجارية."
        />
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Table
          rowKey="id"
          columns={columns}
          dataSource={rows}
          loading={loading}
          scroll={{ x: 640 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          locale={{ emptyText: <Empty description="لا توجد رحلات ركاب مسجلة بعد" /> }}
        />
      </Space>
    </Card>
  );
}

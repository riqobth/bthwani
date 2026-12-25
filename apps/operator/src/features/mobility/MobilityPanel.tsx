import { RouteMapPreview } from '../geography/RouteMapPreview';
import { useEffect, useMemo, useState } from "react";
import { Alert, Button, Card, Empty, Form, Input, Modal, Segmented, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  formatMoney,
  moneyInputText,
  parseMoneyInput,
  type Ride,
  type RideStatus,
  type RideVehicleClass,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { OperatorIcon } from "../../ui/OperatorIcon";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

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
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<Ride[]>([]);
  const [filter, setFilter] = useState<"all" | "waiting" | "active" | "completed" | "cancelled">("all");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [refresh, setRefresh] = useState(0);
  const [quote, setQuote] = useState<Ride | null>(null);
  const [amount, setAmount] = useState("");
  const [currency, setCurrency] = useState("YER");
  const [saving, setSaving] = useState(false);
  const [quoteError, setQuoteError] = useState("");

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
          handleScopedError(err);
          if (err.status === 403) setError("لا تتوفر صلاحية عرض رحلات الركاب لهذا الحساب.");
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
  }, [active, client, session, handleScopedError, refresh]);

  function reload() {
    setLoading(true);
    setRefresh(value => value + 1);
  }

  function openQuote(row: Ride) {
    const curr = row.fareCurrency ?? "YER";
    setCurrency(curr);
    setAmount(row.fareMinor == null ? "" : moneyInputText(row.fareMinor, curr) ?? "");
    setQuoteError("");
    setQuote(row);
  }

  async function saveQuote() {
    if (!quote || saving) return;
    const minor = parseMoneyInput(amount, currency);
    if (minor == null) {
      setQuoteError("أدخل مبلغًا صالحًا ورمز عملة معتمدًا.");
      return;
    }
    setSaving(true);
    try {
      await client.quoteOperatorRide(session, quote.id, quote.revision, minor, currency);
      setQuote(null);
      setError(null);
    } catch {
      setQuote(null);
      setError("لم يتأكد تحديث الأجرة. راجع بيانات الرحلة المحدّثة قبل المحاولة.");
    } finally {
      setSaving(false);
      reload();
    }
  }

  const counts = useMemo(() => {
    const out = { all: rows.length, waiting: 0, active: 0, completed: 0, cancelled: 0 };
    for (const row of rows) {
      if (row.status === "requested") out.waiting += 1;
      else if (row.status === "assigned" || row.status === "arrived" || row.status === "in_progress") out.active += 1;
      else if (row.status === "completed") out.completed += 1;
      else if (row.status === "cancelled") out.cancelled += 1;
    }
    return out;
  }, [rows]);

  const visibleRows = useMemo(() => {
    if (filter === "all") return rows;
    if (filter === "waiting") return rows.filter((r) => r.status === "requested");
    if (filter === "active") return rows.filter((r) => r.status === "assigned" || r.status === "arrived" || r.status === "in_progress");
    return rows.filter((r) => r.status === filter);
  }, [rows, filter]);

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
          {row.pickupAccessNote ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>{`تفاصيل الانطلاق: ${row.pickupAccessNote}`}</Typography.Text>
          ) : null}
          {row.pickupLatitude != null && row.pickupLongitude != null ? (
            <Typography.Text type="secondary" style={{ fontSize: 11 }}>{`دبوس الانطلاق: ${row.pickupLatitude.toFixed(5)}, ${row.pickupLongitude.toFixed(5)}`}</Typography.Text>
          ) : null}
          <Typography.Text type="secondary">{`إلى: ${row.dropoffAddress}`}</Typography.Text>
          {row.dropoffAccessNote ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>{`تفاصيل الوصول: ${row.dropoffAccessNote}`}</Typography.Text>
          ) : null}
          {row.dropoffLatitude != null && row.dropoffLongitude != null ? (
            <Typography.Text type="secondary" style={{ fontSize: 11 }}>{`دبوس الوصول: ${row.dropoffLatitude.toFixed(5)}, ${row.dropoffLongitude.toFixed(5)}`}</Typography.Text>
          ) : null}
          <RouteMapPreview points={[
            { latitude: row.pickupLatitude, longitude: row.pickupLongitude, label: 'الاستلام' },
            { latitude: row.dropoffLatitude, longitude: row.dropoffLongitude, label: 'الوصول' },
          ]} />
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
      title: "الأجرة",
      key: "fare",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text>{row.fareMinor != null && row.fareCurrency ? formatMoney(row.fareMinor, row.fareCurrency) : "لم تحدد"}</Typography.Text>
          {row.status === "requested" && row.fareApproved ? <Tag color="success">وافق العميل</Tag> : null}
          {row.status === "requested" ? <Button size="small" onClick={() => openQuote(row)}>تحديد الأجرة</Button> : null}
        </Space>
      ),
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
        <Segmented
          value={filter}
          onChange={(value) => setFilter(value as "all" | "waiting" | "active" | "completed" | "cancelled")}
          options={[
            { value: "all", label: `الكل (${counts.all})` },
            { value: "waiting", label: `بانتظار كابتن (${counts.waiting})` },
            { value: "active", label: `نشطة (${counts.active})` },
            { value: "completed", label: `مكتملة (${counts.completed})` },
            { value: "cancelled", label: `ملغاة (${counts.cancelled})` },
          ]}
        />
        <Modal title={quote ? `أجرة الرحلة #${quote.id}` : "أجرة الرحلة"} open={quote !== null}
        onCancel={() => { if (!saving) setQuote(null); }} onOk={() => void saveQuote()}
        okText="إرسال عرض الأجرة" cancelText="رجوع" confirmLoading={saving}>
        <Form layout="vertical">
          <Form.Item label="رمز العملة" htmlFor="ride-fare-currency">
            <Input id="ride-fare-currency" value={currency} maxLength={3} disabled={saving}
              onChange={event => setCurrency(event.target.value.toUpperCase())} />
          </Form.Item>
          <Form.Item label="المبلغ" htmlFor="ride-fare-amount">
            <Input id="ride-fare-amount" value={amount} inputMode="decimal" disabled={saving} onChange={event => setAmount(event.target.value)} />
          </Form.Item>
          {quoteError ? <Alert type="warning" role="alert" message={quoteError} /> : null}
          <Typography.Text type="secondary">تتطلب الأجرة الجديدة موافقة العميل قبل إسناد الرحلة.</Typography.Text>
        </Form>
      </Modal>
      <Table
          rowKey="id"
          columns={columns}
          dataSource={visibleRows}
          loading={loading}
          scroll={{ x: 640 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          locale={{ emptyText: <Empty description={filter === "all" ? "لا توجد رحلات ركاب مسجلة بعد" : "لا توجد رحلات بهذه الحالة"} /> }}
        />
      </Space>
    </Card>
  );
}

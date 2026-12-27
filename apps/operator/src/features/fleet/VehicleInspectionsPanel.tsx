import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Empty, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { ServiceError, type Session, type VehicleInspectionReport, type productClient } from "@bthwani/api-client";
import { vehicleTypeLabels } from "./vehicle-labels";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const dateFormat = new Intl.DateTimeFormat("ar", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Aden" });
const columns: ColumnsType<VehicleInspectionReport> = [
  { title: "الكابتن", key: "captain", render: (_, row) => <Typography.Text strong>{`#${row.captainPersonId}`}</Typography.Text> },
  { title: "المركبة", key: "vehicle", render: (_, row) => <Space orientation="vertical" size={0}>
    <Typography.Text strong>{row.plateNumber}</Typography.Text>
    <Typography.Text type="secondary">{`${vehicleTypeLabels[row.vehicleType]} · ${row.makeModel}`}</Typography.Text>
  </Space> },
  { title: "الملاحظات", key: "findings", render: (_, row) => <Space orientation="vertical" size={0}>
    <Tag color={row.findings === "reported" ? "warning" : "default"}>
      {row.findings === "reported" ? "توجد ملاحظات" : "لا ملاحظات"}
    </Tag>
    {row.notes ? <Typography.Text>{row.notes}</Typography.Text> : null}
  </Space> },
  { title: "وقت التسجيل", key: "date", render: (_, row) => dateFormat.format(new Date(row.reportedAt)) },
];

export function VehicleInspectionsPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  const [reports, setReports] = useState<VehicleInspectionReport[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [denied, setDenied] = useState(false);
  const [hasOlder, setHasOlder] = useState(false);
  const load = useCallback(async () => {
    setLoading(true);
    setError(false);
    setDenied(false);
    try {
      const page = await client.operatorVehicleInspections(session);
      setReports(page);
      setHasOlder(page.length === 100);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setReports([]);
        handleScopedError(err);
        if (err.status === 403) { setDenied(true); setError(true); }
        return;
      }
      setError(true);
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);
  useEffect(() => { void load(); }, [load]);
  async function loadOlder() {
    const cursor = reports.at(-1)?.id;
    if (!cursor || loading) return;
    setLoading(true);
    setError(false);
    setDenied(false);
    try {
      const page = await client.operatorVehicleInspections(session, cursor);
      if (page.some(item => reports.some(previous => previous.id === item.id))) throw new Error('Duplicate report');
      setReports(previous => [...previous, ...page]);
      setHasOlder(page.length === 100);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setReports([]);
        handleScopedError(err);
        if (err.status === 403) { setDenied(true); setError(true); }
        return;
      }
      setError(true);
    } finally { setLoading(false); }
  }
  return <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
    <Typography.Text type="secondary">تقارير الفحص من الأحدث إلى الأقدم. الملاحظات لا تمنح اعتمادًا للقيادة.</Typography.Text>
    <Button loading={loading} onClick={() => void load()}>تحديث التقارير</Button>
    {error ? <Alert type="warning" showIcon title={denied ? "لا تتوفر صلاحية عرض تقارير الفحص لهذا الحساب." : "تعذر تحميل تقارير الفحص."} /> : null}
    <Table rowKey="id" columns={columns} dataSource={reports} loading={loading} scroll={{ x: 700 }}
      pagination={{ pageSize: 10, hideOnSinglePage: true }}
      locale={{ emptyText: <Empty description="لا توجد تقارير فحص مسجلة" /> }} />
    {hasOlder ? <Button disabled={loading} onClick={() => void loadOlder()}>تحميل تقارير أقدم</Button> : null}
  </Space>;
}

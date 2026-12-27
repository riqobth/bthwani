import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Card, Empty, Input, Modal, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type OperatorCaptainVehicle,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";
import { OperatorIcon } from "../../ui/OperatorIcon";
import { VehicleDocumentsPanel } from "./VehicleDocumentsPanel";
import { VehicleFuelPanel } from "./VehicleFuelPanel";
import { VehicleInspectionsPanel } from "./VehicleInspectionsPanel";
import { VehicleSafetyHoldsPanel } from "./VehicleSafetyHoldsPanel";
import { vehicleTypeLabels } from "./vehicle-labels";
import { VehicleRegistryPanel } from "./VehicleRegistryPanel";
import { VehicleAssignmentPanel } from "./VehicleAssignmentPanel";
const stateLabels: Record<OperatorCaptainVehicle["verificationState"], { label: string; color: string }> = {
  pending: { label: "بانتظار المراجعة", color: "warning" },
  verified: { label: "موثقة", color: "success" },
  rejected: { label: "مرفوضة", color: "error" },
};

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function FleetPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<OperatorCaptainVehicle[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [rejectTarget, setRejectTarget] = useState<OperatorCaptainVehicle | null>(null);
  const [rejectNote, setRejectNote] = useState("");
  const [showFuel, setShowFuel] = useState(false);
  const [showInspections, setShowInspections] = useState(false);
  const [showSafetyHolds, setShowSafetyHolds] = useState(false);

  const load = useCallback(async (message: string | null = null) => {
    setLoading(true);
    setError(null);
    try {
      setRows(await client.operatorVehicles(session));
      setError(message);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setRows([]);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية عرض مركبات الأسطول لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل قائمة مركبات الأسطول.");
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function review(row: OperatorCaptainVehicle, state: "verified" | "rejected", note: string) {
    setBusyId(row.captainPersonId);
    setError(null);
    try {
      const updated = await client.reviewOperatorVehicle(session, row.captainPersonId, {
        revision: row.revision,
        state,
        note: note.trim(),
      });
      setRows((prev) => prev.map((r) => (r.captainPersonId === updated.captainPersonId ? updated : r)));
      setRejectTarget(null);
      setRejectNote("");
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setRejectTarget(null);
        setRejectNote("");
        await load("تغيّرت بيانات المركبة. تم تحديث القائمة.");
      } else {
        setError("تعذر حفظ نتيجة مراجعة المركبة.");
      }
    } finally {
      setBusyId(null);
    }
  }

  const columns: ColumnsType<OperatorCaptainVehicle> = [
    {
      title: "الكابتن",
      key: "captain",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>#{row.captainPersonId}</Typography.Text>
          <Tag color={row.captainActive ? "success" : "default"}>
            {row.captainActive ? "كابتن نشط" : "موقوف"}
          </Tag>
        </Space>
      ),
    },
    {
      title: "المركبة",
      key: "vehicle",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{`${vehicleTypeLabels[row.vehicleType]} · ${row.makeModel}`}</Typography.Text>
          <Typography.Text type="secondary">{`${row.plateNumber} · ${row.color}`}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الحالة",
      key: "state",
      render: (_, row) => (
        <Space orientation="vertical" size={2}>
          <Tag color={stateLabels[row.verificationState].color}>
            {stateLabels[row.verificationState].label}
          </Tag>
          {row.reviewNote ? <Typography.Text type="secondary">{row.reviewNote}</Typography.Text> : null}
        </Space>
      ),
    },
    {
      title: "الإجراء",
      key: "action",
      render: (_, row) => (
        <Space wrap>
          <Button
            size="small"
            type="primary"
            loading={busyId === row.captainPersonId}
            disabled={row.verificationState === "verified"}
            onClick={() => void review(row, "verified", "")}
          >
            توثيق
          </Button>
          <Button
            size="small"
            danger
            disabled={busyId === row.captainPersonId}
            onClick={() => {
              setRejectTarget(row);
              setRejectNote(row.reviewNote ?? "");
            }}
          >
            رفض
          </Button>
        </Space>
      ),
    },
  ];

  return (
    <Space orientation="vertical" size="large" style={{ width: "100%" }}>
    <VehicleRegistryPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />
    <Card
      title="الملف التشغيلي الحالي لمركبات الكباتن"
      extra={
        <Button icon={<OperatorIcon name="refresh" size={16} />} loading={loading} onClick={() => void load()}>
          تحديث الأسطول
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Table
          rowKey="captainPersonId"
          columns={columns}
          dataSource={rows}
          loading={loading}
          scroll={{ x: 680 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          locale={{ emptyText: <Empty description="لا توجد مركبات مسجلة بعد" /> }}
        />
      </Space>
      <Modal
        open={!!rejectTarget}
        title={rejectTarget ? `رفض مركبة الكابتن #${rejectTarget.captainPersonId}` : "رفض المركبة"}
        okText="تأكيد الرفض"
        cancelText="إلغاء"
        okButtonProps={{ danger: true, disabled: !rejectNote.trim(), loading: rejectTarget !== null && busyId === rejectTarget.captainPersonId }}
        onCancel={() => {
          setRejectTarget(null);
          setRejectNote("");
        }}
        onOk={() => {
          if (rejectTarget) void review(rejectTarget, "rejected", rejectNote);
        }}
      >
        <Input.TextArea
          rows={3}
          maxLength={240}
          placeholder="اذكر سبب رفض المركبة بوضوح"
          value={rejectNote}
          onChange={(e) => setRejectNote(e.target.value)}
        />
      </Modal>
    </Card>
    <VehicleDocumentsPanel
      client={client}
      session={session}
      onUnauthorized={onUnauthorized}
      onForbidden={onForbidden}
    />
    <Card title="إيقافات سلامة المركبات" extra={
      <Button onClick={() => setShowSafetyHolds(value => !value)}>
        {showSafetyHolds ? "إخفاء الإيقافات" : "إدارة الإيقافات"}
      </Button>
    }>
      {showSafetyHolds ? <VehicleSafetyHoldsPanel client={client} session={session} vehicles={rows}
        onUnauthorized={onUnauthorized} onForbidden={onForbidden} /> : null}
    </Card>
    <VehicleAssignmentPanel
      client={client}
      session={session}
      onUnauthorized={onUnauthorized}
      onForbidden={onForbidden}
    />
    <Card title="تقارير وقود المركبات" extra={
      <Button onClick={() => setShowFuel(value => !value)}>{showFuel ? "إخفاء الوقود" : "عرض الوقود"}</Button>
    }>
      {showFuel ? <VehicleFuelPanel client={client} session={session} vehicles={rows}
        onUnauthorized={onUnauthorized} onForbidden={onForbidden} /> : null}
    </Card>
    <Card title="تقارير فحص المركبات" extra={
      <Button onClick={() => setShowInspections(value => !value)}>
        {showInspections ? "إخفاء التقارير" : "عرض التقارير"}
      </Button>
    }>
      {showInspections ? <VehicleInspectionsPanel client={client} session={session}
        onUnauthorized={onUnauthorized} onForbidden={onForbidden} /> : null}
    </Card>
    </Space>
  );
}

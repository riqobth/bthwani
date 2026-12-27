import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Empty, Input, Modal, Select, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type OperatorCaptainVehicle,
  type Session,
  type VehicleSafetyHold,
  type productClient,
} from "@bthwani/api-client";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  vehicles: OperatorCaptainVehicle[];
  onUnauthorized: () => void;
  onForbidden: () => void;
};

function makeRequestId(): string {
  return crypto.randomUUID();
}

export function VehicleSafetyHoldsPanel({
  client,
  session,
  vehicles,
  onUnauthorized,
  onForbidden,
}: Props) {
  const { handle: handleScopedError } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  const [holds, setHolds] = useState<VehicleSafetyHold[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [placeOpen, setPlaceOpen] = useState(false);
  const [placeCaptainId, setPlaceCaptainId] = useState<number | null>(null);
  const [placeReason, setPlaceReason] = useState("");
  const [placeConditions, setPlaceConditions] = useState("");
  const [placeRequestId, setPlaceRequestId] = useState<string>(() => makeRequestId());
  const [releaseTarget, setReleaseTarget] = useState<VehicleSafetyHold | null>(null);
  const [releaseNote, setReleaseNote] = useState("");
  const [releaseRequestId, setReleaseRequestId] = useState<string>(() => makeRequestId());
  const [submitting, setSubmitting] = useState(false);

  const load = useCallback(async (message: string | null = null) => {
    setLoading(true);
    setError(null);
    try {
      setHolds(await client.operatorVehicleSafetyHolds(session));
      setError(message);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setHolds([]);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية عرض إيقافات سلامة المركبات لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل سجل إيقافات سلامة المركبات.");
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  const vehicleByCaptain = new Map(vehicles.map((v) => [v.captainPersonId, v]));
  const activeCaptainIds = new Set(holds.filter((h) => h.active).map((h) => h.captainPersonId));
  const selectableVehicles = vehicles.filter((v) => !activeCaptainIds.has(v.captainPersonId));

  async function submitPlace() {
    if (placeCaptainId === null) return;
    const vehicle = vehicleByCaptain.get(placeCaptainId);
    if (!vehicle) return;
    setSubmitting(true);
    setError(null);
    try {
      const created = await client.placeOperatorVehicleSafetyHold(session, placeCaptainId, {
        requestId: placeRequestId,
        vehicleRevision: vehicle.revision,
        reason: placeReason.trim(),
        returnConditions: placeConditions.trim(),
      });
      setHolds((prev) => [created, ...prev.filter((h) => h.id !== created.id)]);
      setPlaceOpen(false);
      setPlaceCaptainId(null);
      setPlaceReason("");
      setPlaceConditions("");
      setPlaceRequestId(makeRequestId());
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        await load("تغيّرت نسخة المركبة أو يوجد إيقاف نشط بالفعل. تم تحديث القائمة.");
        setPlaceOpen(false);
      } else {
        setError("تعذر تسجيل إيقاف السلامة.");
      }
    } finally {
      setSubmitting(false);
    }
  }

  async function submitRelease() {
    if (!releaseTarget) return;
    const vehicle = vehicleByCaptain.get(releaseTarget.captainPersonId);
    const revision = vehicle?.revision ?? releaseTarget.placedVehicleRevision;
    setSubmitting(true);
    setError(null);
    try {
      const updated = await client.releaseOperatorVehicleSafetyHold(session, releaseTarget.id, {
        requestId: releaseRequestId,
        vehicleRevision: revision,
        releaseNote: releaseNote.trim(),
      });
      setHolds((prev) => prev.map((h) => (h.id === updated.id ? updated : h)));
      setReleaseTarget(null);
      setReleaseNote("");
      setReleaseRequestId(makeRequestId());
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        await load("تغيّرت نسخة المركبة أو تم رفع الإيقاف مسبقًا. تم تحديث القائمة.");
        setReleaseTarget(null);
      } else {
        setError("تعذر رفع إيقاف السلامة.");
      }
    } finally {
      setSubmitting(false);
    }
  }

  const columns: ColumnsType<VehicleSafetyHold> = [
    {
      title: "الكابتن / المركبة",
      key: "vehicle",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{`كابتن #${row.captainPersonId}`}</Typography.Text>
          <Typography.Text type="secondary">{`${row.makeModel} · ${row.plateNumber}`}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الحالة",
      key: "status",
      render: (_, row) => (
        <Tag color={row.active ? "error" : "success"}>
          {row.active ? "إيقاف نشط" : "تم الرفع"}
        </Tag>
      ),
    },
    {
      title: "السبب وشروط الإعادة",
      key: "details",
      render: (_, row) => (
        <Space orientation="vertical" size={2}>
          <Typography.Text>{row.reason}</Typography.Text>
          <Typography.Text type="secondary">{`الشروط: ${row.returnConditions}`}</Typography.Text>
          {row.releaseNote ? (
            <Typography.Text type="success">{`ملاحظة الرفع: ${row.releaseNote}`}</Typography.Text>
          ) : null}
        </Space>
      ),
    },
    {
      title: "الإجراء",
      key: "action",
      render: (_, row) =>
        row.active ? (
          <Button
            size="small"
            type="primary"
            onClick={() => {
              setReleaseTarget(row);
              setReleaseNote("");
              setReleaseRequestId(makeRequestId());
            }}
          >
            رفع الإيقاف
          </Button>
        ) : (
          <Typography.Text type="secondary">مغلق</Typography.Text>
        ),
    },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      {error ? <Alert type="warning" showIcon title={error} /> : null}
      <Space wrap>
        <Button
          type="primary"
          danger
          disabled={selectableVehicles.length === 0}
          onClick={() => {
            setPlaceRequestId(makeRequestId());
            setPlaceOpen(true);
          }}
        >
          فرض إيقاف سلامة
        </Button>
        <Button loading={loading} onClick={() => void load()}>
          تحديث السجل
        </Button>
      </Space>
      <Table
        rowKey="id"
        columns={columns}
        dataSource={holds}
        loading={loading}
        scroll={{ x: 640 }}
        pagination={{ pageSize: 10, hideOnSinglePage: true }}
        locale={{ emptyText: <Empty description="لا توجد إيقافات سلامة مسجلة" /> }}
      />
      <Modal
        open={placeOpen}
        title="فرض إيقاف سلامة على مركبة"
        okText="تأكيد الإيقاف"
        cancelText="إلغاء"
        okButtonProps={{
          danger: true,
          loading: submitting,
          disabled: placeCaptainId === null || !placeReason.trim() || !placeConditions.trim(),
        }}
        onCancel={() => setPlaceOpen(false)}
        onOk={() => void submitPlace()}
      >
        <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
          <Select
            style={{ width: "100%" }}
            placeholder="اختر مركبة الكابتن"
            value={placeCaptainId}
            onChange={(value) => setPlaceCaptainId(value)}
            options={selectableVehicles.map((v) => ({
              value: v.captainPersonId,
              label: `كابتن #${v.captainPersonId} — ${v.makeModel} (${v.plateNumber})`,
            }))}
          />
          <Input.TextArea
            rows={2}
            maxLength={500}
            placeholder="سبب الإيقاف (مثال: عطل في المكابح)"
            value={placeReason}
            onChange={(e) => setPlaceReason(e.target.value)}
          />
          <Input.TextArea
            rows={2}
            maxLength={500}
            placeholder="شروط إعادة التفعيل المطلوبة"
            value={placeConditions}
            onChange={(e) => setPlaceConditions(e.target.value)}
          />
        </Space>
      </Modal>
      <Modal
        open={!!releaseTarget}
        title={releaseTarget ? `رفع إيقاف سلامة مركبة الكابتن #${releaseTarget.captainPersonId}` : "رفع الإيقاف"}
        okText="تأكيد الرفع"
        cancelText="إلغاء"
        okButtonProps={{ loading: submitting, disabled: !releaseNote.trim() }}
        onCancel={() => setReleaseTarget(null)}
        onOk={() => void submitRelease()}
      >
        <Input.TextArea
          rows={3}
          maxLength={500}
          placeholder="ملاحظة التحقق من استيفاء شروط السلامة"
          value={releaseNote}
          onChange={(e) => setReleaseNote(e.target.value)}
        />
      </Modal>
    </Space>
  );
}

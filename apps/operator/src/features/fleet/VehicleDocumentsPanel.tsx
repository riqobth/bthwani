import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Card, Empty, Input, Modal, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type CaptainVehicleDocument,
  type CaptainVehicleDocumentType,
  type OperatorVehicleDocumentContext,
  type Session,
  type productClient,
} from "@bthwani/api-client";
import { OperatorIcon } from "../../ui/OperatorIcon";
import { vehicleTypeLabels } from "./vehicle-labels";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";

const docTypeLabels: Record<CaptainVehicleDocumentType, string> = {
  driver_license: "رخصة القيادة",
  vehicle_registration: "استمارة المركبة",
  insurance: "التأمين",
};
const stateLabels: Record<CaptainVehicleDocument["verificationState"], { label: string; color: string }> = {
  pending: { label: "بانتظار المراجعة", color: "warning" },
  verified: { label: "موثقة", color: "success" },
  rejected: { label: "مرفوضة", color: "error" },
};

function isExpired(expiresOn?: string | null): boolean {
  if (!expiresOn) return false;
  return expiresOn < new Date().toISOString().slice(0, 10);
}

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function VehicleDocumentsPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<OperatorVehicleDocumentContext[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [rejectTarget, setRejectTarget] = useState<CaptainVehicleDocument | null>(null);
  const [rejectNote, setRejectNote] = useState("");

  const load = useCallback(async (message: string | null = null) => {
    setLoading(true);
    setError(null);
    try {
      setRows(await client.operatorVehicleDocumentContexts(session));
      setError(message);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setRows([]);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية عرض وثائق تأهيل المركبات لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل وثائق تأهيل المركبات.");
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function review(row: CaptainVehicleDocument, state: "verified" | "rejected", note: string) {
    const key = `${row.captainPersonId}-${row.docType}`;
    setBusyKey(key);
    setError(null);
    try {
      const updated = await client.reviewOperatorVehicleDocument(session, row.captainPersonId, {
        docType: row.docType,
        revision: row.revision,
        state,
        note: note.trim(),
      });
      setRows((prev) =>
        prev.map((r) => (r.document.captainPersonId === updated.captainPersonId && r.document.docType === updated.docType
          ? { ...r, document: updated } : r)),
      );
      setRejectTarget(null);
      setRejectNote("");
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setRejectTarget(null);
        setRejectNote("");
        await load("تغيّرت بيانات الوثيقة. تم تحديث القائمة.");
      } else {
        setError("تعذر حفظ نتيجة مراجعة الوثيقة.");
      }
    } finally {
      setBusyKey(null);
    }
  }

  const columns: ColumnsType<OperatorVehicleDocumentContext> = [
    {
      title: "الكابتن",
      key: "captainPersonId",
      render: (_, { document: row }) => <Typography.Text strong>{`#${row.captainPersonId}`}</Typography.Text>,
    },
    {
      title: "المركبة",
      key: "vehicle",
      render: (_, { vehicle, document: row }) => row.docType === "driver_license"
        ? <Typography.Text type="secondary">رخصة الكابتن</Typography.Text>
        : <Space orientation="vertical" size={0}>
            <Typography.Text strong>{vehicle.plateNumber}</Typography.Text>
            <Typography.Text type="secondary">{`${vehicleTypeLabels[vehicle.vehicleType]} · ${vehicle.makeModel}`}</Typography.Text>
          </Space>,
    },
    {
      title: "الوثيقة",
      key: "docType",
      render: (_, { document: row }) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{docTypeLabels[row.docType]}</Typography.Text>
          <Typography.Text type="secondary">{row.documentNumber}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الانتهاء",
      key: "expiresOn",
      render: (_, { document: row }) =>
        row.expiresOn ? (
          <Space size="small">
            <Typography.Text>{row.expiresOn}</Typography.Text>
            {isExpired(row.expiresOn) ? <Tag color="error">منتهية</Tag> : null}
          </Space>
        ) : (
          <Typography.Text type="secondary">غير محدد</Typography.Text>
        ),
    },
    {
      title: "الحالة",
      key: "state",
      render: (_, { document: row }) => (
        <Space orientation="vertical" size={2}>
          <Tag color={stateLabels[row.verificationState].color}>
            {stateLabels[row.verificationState].label}
          </Tag>
          {row.reviewNote ? <Typography.Text type="secondary">{row.reviewNote}</Typography.Text> : null}
        </Space>
      ),
    },
    {
      title: "إجراءات",
      key: "actions",
      render: (_, { document: row }) => {
        const key = `${row.captainPersonId}-${row.docType}`;
        return (
          <Space size="small">
            <Button
              size="small"
              type="primary"
              loading={busyKey === key}
              disabled={row.verificationState === "verified"}
              onClick={() => void review(row, "verified", "")}
            >
              اعتماد
            </Button>
            <Button
              size="small"
              danger
              disabled={busyKey === key}
              onClick={() => {
                setRejectTarget(row);
                setRejectNote(row.reviewNote ?? "");
              }}
            >
              رفض
            </Button>
          </Space>
        );
      },
    },
  ];

  return (
    <Card
      title="وثائق تأهيل المركبات"
      extra={
        <Button icon={<OperatorIcon name="refresh" size={16} />} loading={loading} onClick={() => void load()}>
          تحديث الوثائق
        </Button>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Table
          rowKey={(r) => `${r.document.captainPersonId}-${r.document.docType}`}
          columns={columns}
          dataSource={rows}
          loading={loading}
          scroll={{ x: 850 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          locale={{ emptyText: <Empty description="لا توجد وثائق مركبات مسجلة بعد" /> }}
        />
      </Space>
      <Modal
        open={!!rejectTarget}
        title={rejectTarget ? `رفض ${docTypeLabels[rejectTarget.docType]} — الكابتن #${rejectTarget.captainPersonId}` : "رفض الوثيقة"}
        okText="تأكيد الرفض"
        cancelText="إلغاء"
        okButtonProps={{
          danger: true,
          disabled: !rejectNote.trim(),
          loading: rejectTarget !== null && busyKey === `${rejectTarget.captainPersonId}-${rejectTarget.docType}`,
        }}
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
          placeholder="اذكر سبب رفض الوثيقة بوضوح"
          value={rejectNote}
          onChange={(e) => setRejectNote(e.target.value)}
        />
      </Modal>
    </Card>
  );
}

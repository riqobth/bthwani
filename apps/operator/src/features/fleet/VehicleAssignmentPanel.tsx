import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Card, Input, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type AssignmentDocument,
  type RegisteredVehicleHold,
  type Session,
  type VehicleAssignmentActivation,
  type VehicleServicePolicy,
  type VehicleServicePolicyService,
  type productClient,
} from "@bthwani/api-client";

const serviceLabels: Record<VehicleServicePolicyService, string> = {
  store: "توصيل المتاجر",
  ride: "الرحلات",
  parcel: "الطرود",
};
const docStateColors: Record<AssignmentDocument["state"], string> = {
  pending: "warning",
  verified: "success",
  rejected: "error",
};

function newRequestId(): string {
  return crypto.randomUUID().toLowerCase();
}

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function VehicleAssignmentPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const [activation, setActivation] = useState<VehicleAssignmentActivation | null>(null);
  const [docs, setDocs] = useState<AssignmentDocument[]>([]);
  const [policies, setPolicies] = useState<Partial<Record<VehicleServicePolicyService, VehicleServicePolicy>>>({});
  const [vehicleIdInput, setVehicleIdInput] = useState("");
  const [holds, setHolds] = useState<RegisteredVehicleHold[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const handleAuthError = useCallback((err: unknown): boolean => {
    if (err instanceof ServiceError) {
      if (err.status === 401) { onUnauthorized(); return true; }
      if (err.status === 403) { onForbidden(); return true; }
    }
    return false;
  }, [onUnauthorized, onForbidden]);

  const load = useCallback(async () => {
    setBusy(true);
    setError(null);
    try {
      const [actRes, docsRes, storeP, rideP, parcelP] = await Promise.allSettled([
        client.vehicleAssignmentActivation(session),
        client.operatorAssignmentDocuments(session),
        client.operatorVehicleServicePolicy(session, "store"),
        client.operatorVehicleServicePolicy(session, "ride"),
        client.operatorVehicleServicePolicy(session, "parcel"),
      ]);
      if (actRes.status === "fulfilled") setActivation(actRes.value);
      if (docsRes.status === "fulfilled") setDocs(docsRes.value.items);
      const nextPolicies: Partial<Record<VehicleServicePolicyService, VehicleServicePolicy>> = {};
      if (storeP.status === "fulfilled") nextPolicies.store = storeP.value;
      if (rideP.status === "fulfilled") nextPolicies.ride = rideP.value;
      if (parcelP.status === "fulfilled") nextPolicies.parcel = parcelP.value;
      setPolicies(nextPolicies);
    } catch (err) {
      if (!handleAuthError(err)) setError("تعذر تحميل حالة تعيين المركبات.");
    } finally {
      setBusy(false);
    }
  }, [client, session, handleAuthError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function reviewDoc(doc: AssignmentDocument, decision: "verified" | "rejected") {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await client.reviewAssignmentDocument(session, doc.id, {
        requestId: newRequestId(),
        revision: doc.revision,
        decision,
        note: decision === "verified" ? "تم التحقق" : "مرفوض ويحتاج تحديث",
      });
      setNotice("تم تحديث قرار مراجعة المستند.");
      await load();
    } catch (err) {
      if (!handleAuthError(err)) setError("تعذر تحديث مراجعة المستند.");
    } finally {
      setBusy(false);
    }
  }

  async function lookupHolds() {
    const id = Number(vehicleIdInput);
    if (!Number.isSafeInteger(id) || id < 1) {
      setError("أدخل معرّف مركبة صالح.");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const page = await client.operatorRegisteredVehicleHolds(session, id);
      setHolds(page.items);
    } catch (err) {
      if (!handleAuthError(err)) setError("تعذر تحميل إيقافات المركبة.");
    } finally {
      setBusy(false);
    }
  }

  async function activate() {
    if (!activation || activation.active) return;
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const next = await client.activateVehicleAssignment(session, {
        requestId: newRequestId(),
        revision: activation.revision,
      });
      setActivation(next);
      setNotice("تم تفعيل بوابة تعيين المركبات.");
    } catch (err) {
      if (!handleAuthError(err)) setError("تعذر التفعيل. تأكد من نشر جميع سياسات الخدمات الثلاث ومن توفر الصلاحية.");
    } finally {
      setBusy(false);
    }
  }

  const columns: ColumnsType<AssignmentDocument> = [
    { title: "المعرّف", dataIndex: "id", key: "id", width: 80 },
    { title: "الكابتن", dataIndex: "captainPersonId", key: "captainPersonId", width: 90 },
    { title: "المركبة", dataIndex: "vehicleId", key: "vehicleId", render: (v: number | null) => v ?? "—" },
    { title: "النوع", dataIndex: "type", key: "type" },
    { title: "الرقم", dataIndex: "number", key: "number" },
    { title: "الحالة", dataIndex: "state", key: "state", render: (s: AssignmentDocument["state"]) => <Tag color={docStateColors[s]}>{s}</Tag> },
    {
      title: "إجراء",
      key: "action",
      render: (_, doc) => (
        <Space>
          <Button size="small" type="primary" disabled={busy} onClick={() => void reviewDoc(doc, "verified")}>قبول</Button>
          <Button size="small" danger disabled={busy} onClick={() => void reviewDoc(doc, "rejected")}>رفض</Button>
        </Space>
      ),
    },
  ];

  return (
    <Card
      title="تعيين المركبات والسياسات وإيقافات السلامة"
      extra={<Button onClick={() => void load()} loading={busy}>تحديث</Button>}
    >
      <Space direction="vertical" style={{ width: "100%" }} size="middle">
        {notice ? <Alert type="success" message={notice} showIcon /> : null}
        {error ? <Alert type="warning" message={error} showIcon /> : null}
        <Space wrap>
          <Tag color={activation?.active ? "success" : "warning"}>
            {activation ? (activation.active ? "البوابة مفعّلة" : "البوابة غير مفعّلة") : "غير مصرح/غير محمّل"}
          </Tag>
          {activation ? <Typography.Text type="secondary">إصدار البوابة: {activation.revision}</Typography.Text> : null}
          {activation && !activation.active ? (
            <Button type="primary" disabled={busy} onClick={() => void activate()}>تفعيل البوابة</Button>
          ) : null}
        </Space>
        <Space wrap>
          {(["store", "ride", "parcel"] as VehicleServicePolicyService[]).map((svc) => (
            <Tag key={svc} color={policies[svc]?.version ? "success" : "default"}>
              {serviceLabels[svc]}: {policies[svc]?.version ? `v${policies[svc]?.version}` : "غير منشورة"}
            </Tag>
          ))}
        </Space>
        <Table rowKey="id" size="small" loading={busy} dataSource={docs} columns={columns} pagination={false} />
        <Space wrap>
          <Input
            placeholder="معرّف المركبة لعرض الإيقافات"
            value={vehicleIdInput}
            onChange={(e) => setVehicleIdInput(e.target.value)}
            style={{ width: 240 }}
          />
          <Button disabled={busy} onClick={() => void lookupHolds()}>عرض إيقافات المركبة</Button>
        </Space>
        {holds.map((h) => (
          <Alert
            key={h.id}
            type={h.active ? "error" : "success"}
            message={`إيقاف #${h.id} — مركبة #${h.vehicleId} (هوية ${h.identityRevision}): ${h.reason}`}
            description={`شروط الإرجاع: ${h.returnConditions}${h.releaseNote ? ` — ملاحظة الإفراج: ${h.releaseNote}` : ""}`}
          />
        ))}
      </Space>
    </Card>
  );
}

import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, Button, Card, Input, Select, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type AssignmentDocument,
  type RegisteredVehicleHold,
  type Session,
  type VehicleAssignmentActivation,
  type VehicleServicePolicy,
  type VehicleServicePolicyRules,
  type VehicleServicePolicyService,
  type productClient,
} from "@bthwani/api-client";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";
import { VehiclePolicyEditor } from "./VehiclePolicyEditor";

const serviceLabels: Record<VehicleServicePolicyService, string> = {
  store: "توصيل المتاجر",
  ride: "الرحلات",
  parcel: "وصل لي",
  shopping: "التسوق العالمي",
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
  const [canReviewDocs, setCanReviewDocs] = useState(false);
  const [safetyAccess, setSafetyAccess] = useState(false);
  const [holdVehicleId, setHoldVehicleId] = useState<number | null>(null);
  const [policies, setPolicies] = useState<Partial<Record<VehicleServicePolicyService, VehicleServicePolicy>>>({});
  const [vehicleIdInput, setVehicleIdInput] = useState("");
  const [holds, setHolds] = useState<RegisteredVehicleHold[]>([]);

  // Hold placement & release state
  const [holdIdentityRev, setHoldIdentityRev] = useState("1");
  const [holdReason, setHoldReason] = useState("");
  const [holdConditions, setHoldConditions] = useState("");
  const [releaseNote, setReleaseNote] = useState("");

  // Legacy hold reconciliation state
  const [legacyHoldId, setLegacyHoldId] = useState("");
  const [legacyVehicleId, setLegacyVehicleId] = useState("");
  const [legacyIdentityRev, setLegacyIdentityRev] = useState("1");
  const [legacyNote, setLegacyNote] = useState("");

  // Policy publication state
  const [policyService, setPolicyService] = useState<VehicleServicePolicyService>("store");
  const pendingPolicy = useRef<{ fingerprint: string; requestId: string } | null>(null);

  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const { capture, handle: handleScopedError } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  type Area = "activation" | "documents" | "safety" | VehicleServicePolicyService;
  const clearSafety = useCallback(() => {
    setSafetyAccess(false); setHoldVehicleId(null); setHolds([]);
    setHoldReason(""); setHoldConditions(""); setReleaseNote("");
    setLegacyHoldId(""); setLegacyVehicleId(""); setLegacyNote("");
  }, []);
  const clearAccess = useCallback(() => {
    setActivation(null); setDocs([]); setCanReviewDocs(false); setPolicies({});
    pendingPolicy.current = null;
    clearSafety();
  }, [clearSafety]);
  const handleAuthError = useCallback((err: unknown, area: Area): boolean => {
    if (!(err instanceof ServiceError) || ![401, 403].includes(err.status)) return false;
    if (err.status === 401) clearAccess();
    else if (area === "activation") setActivation(null);
    else if (area === "documents") { setDocs([]); setCanReviewDocs(false); }
    else if (area === "safety") clearSafety();
    else setPolicies(prev => { const next = { ...prev }; delete next[area]; return next; });
    if (err.status === 403) {
      setNotice(null);
      setError("لا تملك صلاحية هذا الإجراء أو تغيّرت صلاحيتك. يمكنك تحديث البيانات.");
    }
    return handleScopedError(err);
  }, [clearAccess, clearSafety, handleScopedError]);

  const load = useCallback(async () => {
    const current = capture();
    clearAccess(); setBusy(true); setError(null);
    const results = await Promise.allSettled([
      client.vehicleAssignmentActivation(session),
      client.operatorAssignmentDocuments(session),
      client.operatorVehicleServicePolicy(session, "store"),
      client.operatorVehicleServicePolicy(session, "ride"),
      client.operatorVehicleServicePolicy(session, "parcel"),
      client.operatorVehicleServicePolicy(session, "shopping"),
    ] as const);
    if (!current()) return;
    const [actRes, docsRes, storeP, rideP, parcelP, shoppingP] = results;
    if (actRes.status === "fulfilled") setActivation(actRes.value);
    if (docsRes.status === "fulfilled") { setDocs(docsRes.value.items); setCanReviewDocs(true); }
    const nextPolicies: Partial<Record<VehicleServicePolicyService, VehicleServicePolicy>> = {};
    if (storeP.status === "fulfilled") nextPolicies.store = storeP.value;
    if (rideP.status === "fulfilled") nextPolicies.ride = rideP.value;
    if (parcelP.status === "fulfilled") nextPolicies.parcel = parcelP.value;
    if (shoppingP.status === "fulfilled") nextPolicies.shopping = shoppingP.value;
    setPolicies(nextPolicies);
    const areas: Area[] = ["activation", "documents", "store", "ride", "parcel", "shopping"];
    results.forEach((result, i) => {
      if (result.status === "rejected" && !handleAuthError(result.reason, areas[i]!)) {
        setError("تعذر تحميل بعض بيانات تعيين المركبات. حدّث البيانات للمحاولة مجددًا.");
      }
    });
    setBusy(false);
  }, [client, session, capture, clearAccess, handleAuthError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function reviewDoc(doc: AssignmentDocument, decision: "verified" | "rejected") {
    const current = capture();
    if (!canReviewDocs) return;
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
      if (!current()) return;
      setNotice("تم تحديث قرار مراجعة المستند.");
      await load();
    } catch (err) {
      if (!current()) return;
      if (!handleAuthError(err, "documents")) setError("تعذر تحديث مراجعة المستند.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  async function lookupHolds() {
    const current = capture();
    const id = Number(vehicleIdInput);
    if (!Number.isSafeInteger(id) || id < 1) {
      setError("أدخل معرّف مركبة صالح.");
      return;
    }
    setHolds([]); setHoldVehicleId(null);
    setBusy(true);
    setError(null);
    try {
      const page = await client.operatorRegisteredVehicleHolds(session, id);
      if (!current()) return;
      setHolds(page.items); setHoldVehicleId(id); setSafetyAccess(true);
    } catch (err) {
      if (!current()) return;
      if (!handleAuthError(err, "safety")) setError("تعذر تحميل إيقافات المركبة.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  async function placeHold() {
    const current = capture();
    if (!safetyAccess || holdVehicleId !== Number(vehicleIdInput)) return;
    const vehicleId = Number(vehicleIdInput);
    const identityRevision = Number(holdIdentityRev);
    if (!Number.isSafeInteger(vehicleId) || vehicleId < 1 || !Number.isSafeInteger(identityRevision) || identityRevision < 1) {
      setError("أدخل معرّف مركبة وإصدار هوية صالحين.");
      return;
    }
    if (!holdReason.trim() || !holdConditions.trim()) {
      setError("أدخل سبب الإيقاف وشروط الإرجاع.");
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await client.placeRegisteredVehicleHold(session, {
        requestId: newRequestId(),
        vehicleId,
        identityRevision,
        reason: holdReason.trim(),
        returnConditions: holdConditions.trim(),
      });
      if (!current()) return;
      setHoldReason("");
      setHoldConditions("");
      setNotice("تم وضع إيقاف سلامة على المركبة.");
      await lookupHolds();
    } catch (err) {
      if (!current()) return;
      if (!handleAuthError(err, "safety")) setError("تعذر وضع إيقاف السلامة على المركبة.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  async function releaseHold(hold: RegisteredVehicleHold) {
    const current = capture();
    if (!safetyAccess || holdVehicleId !== hold.vehicleId) return;
    if (!releaseNote.trim()) {
      setError("أدخل ملاحظة الإفراج قبل فك الإيقاف.");
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await client.releaseRegisteredVehicleHold(session, hold.id, {
        requestId: newRequestId(),
        revision: hold.revision,
        note: releaseNote.trim(),
      });
      if (!current()) return;
      setReleaseNote("");
      setNotice("تم الإفراج عن إيقاف السلامة.");
      await lookupHolds();
    } catch (err) {
      if (!current()) return;
      if (!handleAuthError(err, "safety")) setError("تعذر الإفراج عن إيقاف السلامة.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  async function reconcileLegacy() {
    const current = capture();
    if (!safetyAccess) return;
    const holdId = Number(legacyHoldId);
    const vehicleId = Number(legacyVehicleId);
    const identityRevision = Number(legacyIdentityRev);
    if (!Number.isSafeInteger(holdId) || holdId < 1 || !Number.isSafeInteger(vehicleId) || vehicleId < 1 ||
        !Number.isSafeInteger(identityRevision) || identityRevision < 1 || !legacyNote.trim()) {
      setError("أكمل حقول مصالحة الإيقاف القديم.");
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await client.reconcileLegacyVehicleHold(session, holdId, {
        requestId: newRequestId(),
        vehicleId,
        identityRevision,
        note: legacyNote.trim(),
      });
      if (!current()) return;
      setLegacyHoldId("");
      setLegacyVehicleId("");
      setLegacyNote("");
      setNotice("تم ربط مصالحة الإيقاف القديم بالمركبة.");
    } catch (err) {
      if (!current()) return;
      if (!handleAuthError(err, "safety")) setError("تعذر مصالحة الإيقاف القديم.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  async function publishPolicy(rules: VehicleServicePolicyRules) {
    const current = capture();
    if (!selectedPolicyService) return;
    const version = policies[selectedPolicyService]!.version;
    if (!rules.timeZone.trim()) {
      setError("أدخل المنطقة الزمنية للسياسة.");
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    const fingerprint = JSON.stringify([selectedPolicyService, version, rules]);
    if (pendingPolicy.current?.fingerprint !== fingerprint) {
      pendingPolicy.current = { fingerprint, requestId: newRequestId() };
    }
    try {
      const next = await client.publishVehicleServicePolicy(session, selectedPolicyService, {
        requestId: pendingPolicy.current.requestId,
        version,
        policy: rules,
      });
      if (!current()) return;
      pendingPolicy.current = null;
      setPolicies((prev) => ({ ...prev, [selectedPolicyService]: next }));
      setNotice(`تم نشر سياسة ${serviceLabels[selectedPolicyService]} بإصدار v${next.version}.`);
    } catch (err) {
      if (!current()) return;
      if (handleAuthError(err, selectedPolicyService)) return;
      try {
        const latest = await client.operatorVehicleServicePolicy(session, selectedPolicyService);
        if (!current()) return;
        if (latest.version > version) {
          pendingPolicy.current = null;
          setPolicies((prev) => ({ ...prev, [selectedPolicyService]: latest }));
          setNotice("تغير إصدار السياسة. راجع السياسة الحالية قبل نشر إصدار آخر.");
          return;
        }
      } catch (readError) {
        if (!current() || handleAuthError(readError, selectedPolicyService)) return;
      }
      setError("تعذر تأكيد نشر السياسة. احتفظنا بالمدخلات؛ يمكنك إعادة المحاولة.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  async function activate() {
    const current = capture();
    if (!activation || activation.active) return;
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const next = await client.activateVehicleAssignment(session, {
        requestId: newRequestId(),
        revision: activation.revision,
      });
      if (!current()) return;
      setActivation(next);
      setNotice("تم تفعيل بوابة تعيين المركبات.");
    } catch (err) {
      if (!current()) return;
      if (!handleAuthError(err, "activation")) setError("تعذر التفعيل. تأكد من نشر جميع سياسات الخدمات الثلاث ومن توفر الصلاحية.");
    } finally {
      if (current()) setBusy(false);
    }
  }

  const availablePolicies = (["store", "ride", "parcel", "shopping"] as VehicleServicePolicyService[]).filter(svc => !!policies[svc]);
  const selectedPolicyService = availablePolicies.includes(policyService) ? policyService : availablePolicies[0];
  const currentHoldVehicle = Number(vehicleIdInput);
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
    <div data-testid="operator-vehicle-assignment">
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
        {availablePolicies.length ? <Space wrap>
          {availablePolicies.map((svc) => (
            <Tag key={svc} color={policies[svc]?.version ? "success" : "default"}>
              {serviceLabels[svc]}: {policies[svc]?.version ? `v${policies[svc]?.version}` : "غير منشورة"}
            </Tag>
          ))}
        </Space> : null}

        {selectedPolicyService ? <Card type="inner" size="small" title="نشر سياسة خدمة (إصدار ثابت)">
          <Space direction="vertical" style={{ width: "100%" }}>
            <Space wrap>
              <Select
                value={selectedPolicyService}
                onChange={(v) => setPolicyService(v)}
                style={{ width: 160 }}
                options={availablePolicies.map((s) => ({
                  value: s,
                  label: serviceLabels[s],
                }))}
              />
            </Space>
            <VehiclePolicyEditor key={`${selectedPolicyService}:${policies[selectedPolicyService]!.version}`}
              policy={policies[selectedPolicyService]!} busy={busy} onPublish={rules => void publishPolicy(rules)} />
          </Space>
        </Card> : null}

        {canReviewDocs ? <Table rowKey="id" size="small" loading={busy} dataSource={docs} columns={columns} pagination={false} /> : null}

        <Card type="inner" size="small" title="إيقافات سلامة المركبة المسجلة">
          <Space direction="vertical" style={{ width: "100%" }}>
            <Space wrap>
              <Input
                placeholder="معرّف المركبة"
                value={vehicleIdInput}
                disabled={busy}
                onChange={(e) => { setVehicleIdInput(e.target.value); setHoldVehicleId(null); setHolds([]); }}
                style={{ width: 160 }}
              />
              <Button disabled={busy} onClick={() => void lookupHolds()}>عرض الإيقافات</Button>
            </Space>
            {safetyAccess && holdVehicleId === currentHoldVehicle ? <Space wrap>
              <Input
                placeholder="إصدار الهوية"
                value={holdIdentityRev}
                onChange={(e) => setHoldIdentityRev(e.target.value)}
                style={{ width: 120 }}
              />
              <Input
                placeholder="سبب الإيقاف"
                value={holdReason}
                onChange={(e) => setHoldReason(e.target.value)}
                style={{ width: 220 }}
              />
              <Input
                placeholder="شروط الإرجاع"
                value={holdConditions}
                onChange={(e) => setHoldConditions(e.target.value)}
                style={{ width: 220 }}
              />
              <Button danger disabled={busy} onClick={() => void placeHold()}>وضع إيقاف</Button>
            </Space> : null}
            {safetyAccess && holds.some(h => h.active) ? <Input
              placeholder="ملاحظة الإفراج (تُستخدم عند فك إيقاف نشط)"
              value={releaseNote}
              onChange={(e) => setReleaseNote(e.target.value)}
              style={{ maxWidth: 460 }}
            /> : null}
            {holds.map((h) => (
              <Alert
                key={h.id}
                type={h.active ? "error" : "success"}
                message={`إيقاف #${h.id} — مركبة #${h.vehicleId} (هوية ${h.identityRevision}): ${h.reason}`}
                description={`شروط الإرجاع: ${h.returnConditions}${h.releaseNote ? ` — ملاحظة الإفراج: ${h.releaseNote}` : ""}`}
                action={h.active ? (
                  <Button size="small" disabled={busy} onClick={() => void releaseHold(h)}>الإفراج</Button>
                ) : undefined}
              />
            ))}
          </Space>
        </Card>

        {safetyAccess ? <Card type="inner" size="small" title="مصالحة إيقاف قديم بمركبة مسجلة">
          <Space wrap>
            <Input placeholder="معرّف الإيقاف القديم" value={legacyHoldId} onChange={(e) => setLegacyHoldId(e.target.value)} style={{ width: 160 }} />
            <Input placeholder="معرّف المركبة" value={legacyVehicleId} onChange={(e) => setLegacyVehicleId(e.target.value)} style={{ width: 140 }} />
            <Input placeholder="إصدار الهوية" value={legacyIdentityRev} onChange={(e) => setLegacyIdentityRev(e.target.value)} style={{ width: 120 }} />
            <Input placeholder="ملاحظة المصالحة" value={legacyNote} onChange={(e) => setLegacyNote(e.target.value)} style={{ width: 220 }} />
            <Button disabled={busy} onClick={() => void reconcileLegacy()}>ربط المصالحة</Button>
          </Space>
        </Card> : null}
      </Space>
    </Card>
    </div>
  );
}

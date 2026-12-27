import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, Button, Card, Empty, Form, Input, InputNumber, Modal, Select, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { ServiceError, type Session, type productClient } from "@bthwani/api-client";
import { vehicleTypeLabels } from "./vehicle-labels";
import { useOperatorScopedAccess as useFleetScopedAccess } from "../session/useOperatorScopedAccess";

type Client = ReturnType<typeof productClient>;
type Vehicle = Awaited<ReturnType<Client["operatorVehicleRegistry"]>>["items"][number];
type Authority = Awaited<ReturnType<Client["vehicleIdentityAuthorities"]>>[number];
type Decision = "verified" | "rejected" | "duplicate";
type Command = { id: number; requestId: string; revision: number; decision: Decision; note: string;
  identityNamespace?: string; identityReference?: string; canonicalVehicleId?: number };
type Marker = Omit<Command, "identityReference"> & { referenceHash?: string };
async function referenceHash(value: string) {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, "0")).join("");
}
function readMarker(key: string): Marker | null {
  const raw = sessionStorage.getItem(key);
  if (!raw) return null;
  const m = JSON.parse(raw) as Marker;
  if (!m || !Number.isSafeInteger(m.id) || m.id < 1 || !Number.isSafeInteger(m.revision) || m.revision < 1 ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(m.requestId) ||
      !["verified", "rejected", "duplicate"].includes(m.decision) || typeof m.note !== "string" ||
      (m.decision !== "rejected" && (typeof m.identityNamespace !== "string" || !/^[0-9a-f]{64}$/.test(m.referenceHash ?? ""))) ||
      (m.decision === "duplicate" && (!Number.isSafeInteger(m.canonicalVehicleId) || (m.canonicalVehicleId ?? 0) < 1))) {
    throw new Error("Invalid saved review");
  }
  return m;
}
const states = {
  pending: { label: "بانتظار المراجعة", color: "warning" },
  verified: { label: "تم التحقق", color: "success" },
  rejected: { label: "مرفوضة", color: "error" },
  duplicate: { label: "تكرار محتمل", color: "warning" },
};

export function VehicleRegistryPanel({ client, session, onUnauthorized, onForbidden }: {
  client: Client; session: Session; onUnauthorized: () => void; onForbidden: () => void;
}) {
  const [items, setItems] = useState<Vehicle[]>([]);
  const [authorities, setAuthorities] = useState<Authority[]>([]);
  const [more, setMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [denied, setDenied] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [target, setTarget] = useState<Vehicle | null>(null);
  const [decision, setDecision] = useState<Decision>("verified");
  const [note, setNote] = useState("");
  const [namespace, setNamespace] = useState<string>();
  const [reference, setReference] = useState("");
  const [canonical, setCanonical] = useState<number>();
  const [pending, setPending] = useState<Marker | null>(null);
  const [storageKey, setStorageKey] = useState("");
  const lock = useRef(false);
  const reads = useRef(0);
  const scopeRef = useRef({ client, session, active: true, epoch: 0 });
  if (scopeRef.current.client !== client || scopeRef.current.session !== session) {
    scopeRef.current = { client, session, active: true, epoch: 0 };
  }
  const scope = scopeRef.current;
  const [loadedScope, setLoadedScope] = useState<typeof scope | null>(null);
  const epoch = scope.epoch;
  const current = () => scopeRef.current === scope && scope.active && scope.epoch === epoch;
  const clear = useCallback(() => {
    setItems([]); setAuthorities([]); setMore(false); setTarget(null); setPending(null);
    setStorageKey(""); setReference(""); setNamespace(undefined); setNote(""); setCanonical(undefined);
  }, []);
  const { handle: handleAuth } = useFleetScopedAccess(client, session, onUnauthorized, onForbidden);
  const handleRegistryError = useCallback((err: unknown) => {
    if (err instanceof ServiceError && err.status === 403) setDenied(true);
    return handleAuth(err);
  }, [handleAuth]);

  const load = useCallback(async () => {
    if (scopeRef.current !== scope || !scope.active) return;
    const request = ++reads.current;
    clear(); setDenied(false); setLoading(true); setError("");
    try {
      const [pageRes, scopesRes, profileRes] = await Promise.allSettled([
        client.operatorVehicleRegistry(session),
        client.vehicleIdentityAuthorities(session),
        client.me(session),
      ]);
      if (scopeRef.current !== scope || !scope.active || request !== reads.current) return;
      const authError = [pageRes, scopesRes, profileRes].find(
        (r): r is PromiseRejectedResult =>
          r.status === "rejected" &&
          r.reason instanceof ServiceError &&
          (r.reason.status === 401 || r.reason.status === 403),
      );
      if (authError) throw authError.reason;
      if (profileRes.status === "rejected") throw profileRes.reason;
      const profile = profileRes.value;
      if (!profile.isOperator) throw new ServiceError(403);
      const key = `bthwani:vehicle-registry-review:v1:${profile.personId}`;
      const saved = readMarker(key);
      if (scopeRef.current !== scope || !scope.active || request !== reads.current) return;
      setStorageKey(key); setPending(saved);
      const failedLabels: string[] = [];
      if (pageRes.status === "fulfilled") { setItems(pageRes.value.items); setMore(pageRes.value.more); }
      else { setItems([]); setMore(false); failedLabels.push("سجل المركبات"); }
      if (scopesRes.status === "fulfilled") { setAuthorities(scopesRes.value); }
      else { setAuthorities([]); failedLabels.push("صلاحيات المراجعة"); }
      if (failedLabels.length > 0) {
        setError(`تعذر تحميل: ${failedLabels.join("، ")}.`);
      }
    } catch (err) {
      if (scopeRef.current !== scope || !scope.active || request !== reads.current) return;
      clear();
      if (!handleRegistryError(err)) setError("تعذر تحميل سجل المركبات وصلاحيات المراجعة.");
    } finally {
      if (scopeRef.current === scope && scope.active && request === reads.current) {
        setLoadedScope(scope); setLoading(false);
      }
    }
  }, [client, session, scope, clear, handleRegistryError]);
  useEffect(() => {
    scope.active = true; clear(); setBusy(false); setNotice(""); lock.current = false;
    void load();
    return () => { scope.active = false; scope.epoch++; reads.current++; };
  }, [load, scope, clear]);

  async function older() {
    const last = items.at(-1);
    if (!current() || loadedScope !== scope || lock.current || !last) return;
    const request = ++reads.current;
    lock.current = true; setBusy(true); setError("");
    try {
      const page = await client.operatorVehicleRegistry(session, last.id);
      if (!current() || request !== reads.current) return;
      setItems(prev => [...prev, ...page.items.filter(item => !prev.some(old => old.id === item.id))]); setMore(page.more);
    } catch (err) {
      if (!current() || request !== reads.current) return;
      if (err instanceof ServiceError && [401, 403].includes(err.status)) clear();
      if (!handleRegistryError(err)) setError("تعذر تحميل المركبات الأقدم.");
    } finally { if (current() && request === reads.current) { lock.current = false; setBusy(false); } }
  }
  function open(row: Vehicle) {
    if (!current() || loadedScope !== scope || lock.current || !storageKey) return;
    setTarget(row); setDecision("verified"); setNote(""); setNamespace(undefined); setReference(""); setCanonical(undefined);
    setError(""); setNotice("");
  }
  async function submit() {
    if (!current() || loadedScope !== scope || !storageKey || lock.current) return;
    lock.current = true; setBusy(true); setError(""); setNotice("");
    let submitted = false;
    try {
      if (!pending && !target) return;
      const command: Command | null = pending
        ? { ...pending, ...(pending.decision !== "rejected" ? { identityReference: reference.trim() } : {}) }
        : target ? {
            id: target.id, requestId: crypto.randomUUID(), revision: target.revision, decision, note: note.trim(),
            ...(decision !== "rejected" ? { identityNamespace: namespace, identityReference: reference.trim() } : {}),
            ...(decision === "duplicate" ? { canonicalVehicleId: canonical } : {}),
          } : null;
      if (!command) return;
      if (pending && pending.decision !== "rejected" && await referenceHash(reference.trim()) !== pending.referenceHash) {
        if (current()) setError("أدخل مرجع الهوية نفسه لإعادة إرسال الطلب."); return;
      }
      if (!current()) return;
      if (!pending) {
        const { identityReference, ...metadata } = command;
        const marker: Marker = { ...metadata, ...(identityReference ? { referenceHash: await referenceHash(identityReference) } : {}) };
        if (!current()) return;
        sessionStorage.setItem(storageKey, JSON.stringify(marker)); setPending(marker);
      }
      if (!current()) return;
      submitted = true;
      await client.reviewRegisteredVehicle(session, command.id, {
        requestId: command.requestId, revision: command.revision, decision: command.decision, note: command.note,
        ...(command.identityNamespace ? { identityNamespace: command.identityNamespace, identityReference: command.identityReference } : {}),
        ...(command.canonicalVehicleId ? { canonicalVehicleId: command.canonicalVehicleId } : {}),
      });
      if (!current()) return;
      sessionStorage.removeItem(storageKey); setPending(null); setTarget(null); setReference("");
      setNotice("تم تأكيد نتيجة المراجعة."); await load();
    } catch (err) {
      if (!current()) return;
      if (err instanceof ServiceError && [401, 403].includes(err.status)) clear();
      if (handleRegistryError(err)) return;
      if (submitted && err instanceof ServiceError && [400, 409].includes(err.status)) {
        sessionStorage.removeItem(storageKey); setPending(null); setTarget(null); setReference("");
        await load(); setError("لم يُقبل الطلب. راجع أحدث بيانات المركبة.");
      } else setError(submitted ? "لم تتأكد النتيجة. أعد إرسال الطلب نفسه للتحقق." : "تعذر حفظ محاولة المراجعة. لم تُرسل العملية.");
    } finally { if (current()) { lock.current = false; setBusy(false); } }
  }
  const valid = decision === "verified" ? !!namespace && /^[A-Z0-9]{1,160}$/.test(reference.trim()) : decision === "duplicate" ? !!namespace && /^[A-Z0-9]{1,160}$/.test(reference.trim()) && !!canonical && !!note.trim() : !!note.trim();
  const columns: ColumnsType<Vehicle> = [
    { title: "المركبة", key: "vehicle", render: (_, row) => <Space orientation="vertical" size={0}>
      <Typography.Text strong>{vehicleTypeLabels[row.vehicleType]} · {row.makeModel}</Typography.Text>
      <Typography.Text type="secondary">{row.plateNumber} · {row.color}</Typography.Text>
      <Typography.Text type="secondary">#{row.id} · الكابتن #{row.captainPersonId} · نسخة الهوية {row.identityRevision} · نسخة السجل {row.revision}</Typography.Text>
    </Space> },
    { title: "مراجعة الهوية", key: "state", render: (_, row) => <Space orientation="vertical" size={0}>
      <Tag color={states[row.verificationState].color}>{states[row.verificationState].label}</Tag>
      {row.reviewNote ? <Typography.Text type="secondary">{row.reviewNote}</Typography.Text> : null}
      {row.canonicalVehicleId ? <Typography.Text type="secondary">مرجع #{row.canonicalVehicleId}</Typography.Text> : null}
    </Space> },
    { title: "الإجراء", key: "action", render: (_, row) => <Button disabled={busy || !!pending} onClick={() => open(row)}>مراجعة الهوية</Button> },
  ];
  if (loadedScope !== scope) return <Card loading />;
  if (denied) return <Card data-testid="operator-vehicle-registry" title="سجل هويات المركبات"
    extra={<Button aria-label="تحديث السجل" loading={loading} onClick={() => void load()}>تحديث السجل</Button>}>
    <Alert type="info" showIcon title="لا تملك صلاحية مراجعة هويات المركبات." />
  </Card>;
  return <Card data-testid="operator-vehicle-registry" title="سجل هويات المركبات" extra={<Button aria-label="تحديث السجل" loading={loading} disabled={busy} onClick={() => void load()}>تحديث السجل</Button>}>
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      <Typography.Text type="secondary">تتطلب مراجعة الهوية دليلًا من مصدر موثوق مخوّل. لا يغيّر السجل أهلية التكليف الحالية.</Typography.Text>
      {error ? <Alert type="warning" showIcon title={error} /> : null}
      {notice ? <Alert type="success" showIcon title={notice} /> : null}
      <Table rowKey="id" columns={columns} dataSource={items} loading={loading} scroll={{ x: 650 }}
        pagination={{ pageSize: 10, hideOnSinglePage: true }} locale={{ emptyText: <Empty description="لا توجد مركبات مسجلة" /> }} />
      {more ? <Button disabled={busy} onClick={() => void older()}>تحميل مركبات أقدم</Button> : null}
    </Space>
    <Modal open={!!target || !!pending} title={`مراجعة هوية المركبة #${pending?.id ?? target?.id ?? ""}`}
      okText={pending ? "إعادة إرسال الطلب نفسه" : "تأكيد المراجعة"} cancelText="إلغاء"
      okButtonProps={{ loading: busy, disabled: pending ? pending.decision !== "rejected" && !reference.trim() : !valid }}
      cancelButtonProps={{ disabled: !!pending }} onCancel={() => { if (!pending) setTarget(null); }} onOk={() => void submit()}
      mask={{ closable: false }} closable={!pending}>
      {pending ? <Space orientation="vertical" style={{ width: "100%" }}>
        <Alert type="warning" title="توجد مراجعة لم تتأكد نتيجتها. أعد إرسال الطلب نفسه." />
        {pending.decision !== "rejected" ? <Input.Password visibilityToggle={false} aria-label="مرجع الهوية نفسه" placeholder="مرجع الهوية نفسه"
          value={reference} onChange={e => setReference(e.target.value)} /> : null}
      </Space> : <Form layout="vertical">
        <Form.Item label="قرار المراجعة"><Select aria-label="قرار المراجعة" value={decision} onChange={setDecision} options={[
          { value: "verified", label: "التحقق من الهوية" }, { value: "rejected", label: "رفض" }, { value: "duplicate", label: "تسجيل تكرار" },
        ]} /></Form.Item>
        {decision !== "rejected" ? <>
          <Form.Item label="مصدر الهوية المخوّل"><Select aria-label="مصدر الهوية المخوّل" value={namespace} onChange={setNamespace} options={authorities.map(a => ({ value: a.namespace, label: a.label }))} /></Form.Item>
          <Form.Item label="مرجع الهوية في المصدر"><Input aria-label="مرجع الهوية في المصدر" value={reference} maxLength={160} onChange={e => setReference(e.target.value)} /></Form.Item>
        </> : null}
        {decision === "duplicate" ? <Form.Item label="معرّف المركبة المرجعية"><InputNumber aria-label="معرّف المركبة المرجعية" min={1} precision={0} value={canonical} onChange={v => setCanonical(v ?? undefined)} /></Form.Item> : null}
        <Form.Item label="ملاحظة المراجعة"><Input.TextArea aria-label="ملاحظة المراجعة" rows={3} maxLength={240} value={note} onChange={e => setNote(e.target.value)} /></Form.Item>
      </Form>}
      {error && pending ? <Alert type="warning" title={error} /> : null}
    </Modal>
  </Card>;
}

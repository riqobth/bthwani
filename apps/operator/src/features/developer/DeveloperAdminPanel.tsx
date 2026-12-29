import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, Button, Card, Form, Input, Modal, Popconfirm, Space, Table, Tabs, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { isDefiniteWriteRejection, ServiceError, type Session, type productClient } from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";
import { OperatorWriteScope } from "../session/OperatorWriteScope";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

type CredentialItem = {
  id: number;
  ownerScope: string;
  keyPrefix: string;
  scopes: string[];
  state: string;
  revision: number;
  createdAt: string;
  expiresAt?: string | null;
  replacementId?: number;
  revokedAt?: string | null;
};

type WebhookEndpointItem = {
  id: number;
  ownerScope: string;
  destinationUrl: string;
  events: string[];
  state: string;
  revision: number;
  createdAt: string;
  updatedAt: string;
};

type DeliveryItem = {
  id: number;
  endpointId: number;
  eventId: string;
  eventType: string;
  attempt: number;
  status: string;
  httpStatus?: number | null;
  diagnosticCode?: string | null;
  nextRetryAt?: string | null;
};

type CreationRequest = { id: string; kind: "credential" | "webhook" };
type CreationOutcome = {
  state: "absent" | "abandoned" | "created";
  resourceState?: string;
  resourceId?: number;
  revision?: number;
  keyPrefix?: string | null;
};

function requestHeaders(session: Session): HeadersInit {
  if (session.mode === "native") {
    return { "Content-Type": "application/json", Authorization: `Bearer ${session.token}` };
  }
  return { "Content-Type": "application/json" };
}

async function apiJson<T>(path: string, session: Session, init?: RequestInit): Promise<T> {
  const res = await fetch(path, {
    ...init,
    credentials: "include",
    headers: { ...requestHeaders(session), ...(init?.headers ?? {}) },
  });
  if (!res.ok) throw new ServiceError(res.status);
  return (await res.json()) as T;
}

export function DeveloperAdminPanel(props: Props) {
  return <OperatorWriteScope {...props} active>{scope => <DeveloperWorkspace key={scope} scope={scope} {...props} />}</OperatorWriteScope>;
}

function DeveloperWorkspace({ client, session, onUnauthorized, onForbidden, scope }: Props & { scope: string }) {
  const checkpoint = `bthwani:developer-write:${scope}`;
  const rotationCheckpoint = checkpoint + ":rotation";
  const creationCheckpoint = checkpoint + ":creation";
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [credentials, setCredentials] = useState<CredentialItem[]>([]);
  const [webhooks, setWebhooks] = useState<WebhookEndpointItem[]>([]);
  const [moreCredentials, setMoreCredentials] = useState(false);
  const [moreWebhooks, setMoreWebhooks] = useState(false);
  const [deliveries, setDeliveries] = useState<DeliveryItem[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [writing, setWriting] = useState(false);
  const writeInFlight = useRef(false);
  const [recovery, setRecovery] = useState(() => {
    try { return sessionStorage.getItem(checkpoint) === "pending"; } catch { return false; }
  });
  const [recoveryRead, setRecoveryRead] = useState(false);
  const [rotationId, setRotationId] = useState<number | null>(() => {
    try {
      const id = Number(sessionStorage.getItem(rotationCheckpoint));
      return Number.isSafeInteger(id) && id > 0 ? id : null;
    } catch { return null; }
  });
  const rotationRef = useRef(rotationId);
  const [creationRequest, setCreationRequest] = useState<CreationRequest | null>(() => {
    try {
      const value = JSON.parse(sessionStorage.getItem(creationCheckpoint) ?? "null") as CreationRequest | null;
      return value && typeof value.id === "string" && ["credential", "webhook"].includes(value.kind) ? value : null;
    } catch { return null; }
  });
  const creationRef = useRef(creationRequest);
  const [creationRead, setCreationRead] = useState<CreationOutcome>();
  const creationReadGeneration = useRef(0);
  const [rotationRead, setRotationRead] = useState<{ original: CredentialItem; replacement?: CredentialItem }>();
  const rotationReadGeneration = useRef(0);
  const [secretModal, setSecretModal] = useState<{ title: string; value: string } | null>(null);
  const [credForm] = Form.useForm<{ ownerScope: string; scopes: string; expiresAt?: string }>();
  const [webhookForm] = Form.useForm<{ ownerScope: string; destinationUrl: string; events: string }>();

  function markPending(pending: boolean) {
    try {
      if (pending) sessionStorage.setItem(checkpoint, "pending");
      else {
        sessionStorage.removeItem(checkpoint);
        sessionStorage.removeItem(rotationCheckpoint);
        sessionStorage.removeItem(creationCheckpoint);
        rotationRef.current = null;
        setRotationId(null);
        setRotationRead(undefined);
        setCreationRequest(null);
        creationRef.current = null;
        ++creationReadGeneration.current;
        setCreationRead(undefined);
      }
    } catch { /* Recovery remains available in the current view. */ }
  }

  function markRotation(id: number) {
    rotationRef.current = id;
    setRotationId(id);
    try { sessionStorage.setItem(rotationCheckpoint, String(id)); } catch { /* Current view retains the ID. */ }
  }

  function markCreation(kind: CreationRequest["kind"]) {
    const request = { id: crypto.randomUUID(), kind };
    ++creationReadGeneration.current;
    creationRef.current = request;
    setCreationRead(undefined);
    setCreationRequest(request);
    try { sessionStorage.setItem(creationCheckpoint, JSON.stringify(request)); } catch { /* Retain in this view. */ }
    return request.id;
  }

  function closeSecret() {
    markPending(false);
    setSecretModal(null);
  }

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const [c, w, d] = await Promise.allSettled([
        apiJson<{ items: CredentialItem[] }>("/operator/developer/credentials", session),
        apiJson<{ items: WebhookEndpointItem[] }>("/operator/developer/webhooks", session),
        apiJson<{ items: DeliveryItem[] }>("/operator/developer/deliveries", session),
      ]);
      if (c.status === "fulfilled") setCredentials(c.value.items ?? []);
      else setCredentials([]);
      setMoreCredentials(c.status === "fulfilled" && c.value.items.length === 200);
      if (w.status === "fulfilled") setWebhooks(w.value.items ?? []);
      else setWebhooks([]);
      setMoreWebhooks(w.status === "fulfilled" && w.value.items.length === 200);
      if (d.status === "fulfilled") setDeliveries(d.value.items ?? []);
      else setDeliveries([]);
      const failures = [c, w, d].filter((result): result is PromiseRejectedResult => result.status === "rejected");
      for (const failure of failures) {
        if (failure.reason instanceof ServiceError && (failure.reason.status === 401 || failure.reason.status === 403)) {
          handleScopedError(failure.reason);
        }
      }
      if (failures.length) setError("تعذر تحميل بعض بيانات المطورين. تحقق من الصلاحيات أو أعد التحديث.");
      if (c.status === "fulfilled" && w.status === "fulfilled" && rotationRef.current === null && creationRef.current === null) setRecoveryRead(true);
      return c.status === "fulfilled" && w.status === "fulfilled";
    } finally {
      setLoading(false);
    }
  }, [session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  const readRotation = useCallback(async () => {
    if (rotationId === null) return;
    const generation = ++rotationReadGeneration.current;
    setRecoveryRead(false);
    setRotationRead(undefined);
    try {
      const original = (await apiJson<{ items: CredentialItem[] }>(
        `/operator/developer/credentials?id=${rotationId}`, session)).items[0];
      if (!original) return;
      const replacement = original.replacementId
        ? (await apiJson<{ items: CredentialItem[] }>(
          `/operator/developer/credentials?id=${original.replacementId}`, session)).items[0] : undefined;
      if (generation !== rotationReadGeneration.current || original.replacementId && !replacement) return;
      setRotationRead({ original, replacement });
      setRecoveryRead(true);
    } catch { /* Keep recovery blocked until the scoped read succeeds. */ }
  }, [rotationId, session]);

  useEffect(() => {
    if (recovery) void readRotation();
    return () => { ++rotationReadGeneration.current; };
  }, [recovery, readRotation]);

  const readCreation = useCallback(async (abandon = false) => {
    if (!creationRequest || creationRef.current?.id !== creationRequest.id) return;
    const generation = ++creationReadGeneration.current;
    try {
      const result = await apiJson<CreationOutcome>(
        `/operator/developer/management-requests/${creationRequest.id}/resolve`, session, {
          method: "POST", body: JSON.stringify({ kind: creationRequest.kind, abandon }),
        });
      if (generation !== creationReadGeneration.current || creationRef.current?.id !== creationRequest.id) return;
      setCreationRead(result);
      setRecoveryRead(true);
    } catch {
      if (generation !== creationReadGeneration.current || creationRef.current?.id !== creationRequest.id) return;
      setRecoveryRead(false);
      setError("تعذر التحقق من محاولة الإنشاء. أعد التحقق.");
    }
  }, [creationRequest, session]);

  useEffect(() => {
    if (recovery) void readCreation();
  }, [recovery, readCreation]);

  async function closeCreation() {
    if (!creationRequest || !creationRead?.resourceId || !creationRead.revision || writeInFlight.current) return;
    writeInFlight.current = true;
    setWriting(true);
    try {
      const collection = creationRequest.kind === "credential" ? "credentials" : "webhooks";
      await apiJson(`/operator/developer/${collection}/${creationRead.resourceId}/revoke`, session, {
        method: "POST", body: JSON.stringify({ revision: creationRead.revision }),
      });
      markPending(false);
      setRecovery(false);
      await load();
    } catch {
      setError("تعذر تأكيد الإلغاء. تحقق من حالة العنصر المحدد.");
      await readCreation();
    } finally {
      writeInFlight.current = false;
      setWriting(false);
    }
  }

  async function loadOlder(kind: "credentials" | "webhooks") {
    if (loading || writing || recovery) return;
    setLoading(true);
    try {
      if (kind === "credentials") {
        const before = credentials.at(-1)?.id;
        if (!before) return;
        const page = await apiJson<{ items: CredentialItem[] }>(
          "/operator/developer/credentials?before=" + before, session);
        setCredentials(old => [...old, ...page.items]);
        setMoreCredentials(page.items.length === 200);
      } else {
        const before = webhooks.at(-1)?.id;
        if (!before) return;
        const page = await apiJson<{ items: WebhookEndpointItem[] }>(
          "/operator/developer/webhooks?before=" + before, session);
        setWebhooks(old => [...old, ...page.items]);
        setMoreWebhooks(page.items.length === 200);
      }
    } catch { setError("تعذر تحميل السجلات السابقة."); }
    finally { setLoading(false); }
  }

  async function createCredential(values: { ownerScope: string; scopes: string; expiresAt?: string }) {
    if (writeInFlight.current || recovery) return;
    writeInFlight.current = true;
    setWriting(true);
    markPending(true);
    setError("");
    try {
      const requestId = markCreation("credential");
      const scopes = values.scopes.split(",").map((s) => s.trim()).filter(Boolean);
      const created = await apiJson<{ token: string; keyPrefix: string }>("/operator/developer/credentials", session, {
        method: "POST",
        body: JSON.stringify({
          requestId, ownerScope: values.ownerScope.trim(), scopes,
          expiresAt: values.expiresAt ? new Date(values.expiresAt).toISOString() : undefined,
        }),
      });
      setSecretModal({ title: `مفتاح API جديد (${created.keyPrefix}) — يظهر مرة واحدة فقط`, value: created.token });
      credForm.resetFields();
      await load();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        markPending(false);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية إنشاء مفاتيح API لهذا الحساب.");
        return;
      }
      if (!isDefiniteWriteRejection(err)) {
        setRecovery(true);
        setRecoveryRead(false);
        await load();
        return;
      }
      markPending(false);
      setError("تعذر إنشاء مفتاح API. تحقق من النطاق والمجالات.");
    } finally {
      writeInFlight.current = false;
      setWriting(false);
    }
  }

  async function rotateCredential(row: CredentialItem, retry = false) {
    if (writeInFlight.current || recovery && !retry) return;
    writeInFlight.current = true;
    setWriting(true);
    markRotation(row.id);
    markPending(true);
    setError("");
    try {
      const created = await apiJson<{ token: string; keyPrefix: string }>(`/operator/developer/credentials/${row.id}/rotate`, session, {
        method: "POST",
        body: JSON.stringify({ revision: row.revision }),
      });
      setSecretModal({ title: `مفتاح API بديل (${created.keyPrefix}) يظهر مرة واحدة فقط`, value: created.token });
      setRecovery(false);
      await load();
    } catch (err) {
      if (retry && err instanceof ServiceError && err.status === 409) {
        setRecovery(true);
        void readRotation();
        return;
      }
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        markPending(false);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية تدوير المفتاح لهذا الحساب.");
        return;
      }
      if (!isDefiniteWriteRejection(err)) {
        setRecovery(true);
        setRecoveryRead(false);
        void readRotation();
        await load();
        return;
      }
      markPending(false);
      if (err instanceof ServiceError && err.status === 409) await load();
      setError("تعذر تدوير المفتاح أو تغيّر إصداره. حدّث القائمة.");
    } finally {
      writeInFlight.current = false;
      setWriting(false);
    }
  }

  async function revokeCredential(row: CredentialItem) {
    if (writeInFlight.current || recovery) return;
    writeInFlight.current = true;
    setWriting(true);
    markPending(true);
    setError("");
    try {
      await apiJson(`/operator/developer/credentials/${row.id}/revoke`, session, {
        method: "POST",
        body: JSON.stringify({ revision: row.revision }),
      });
      markPending(false);
      await load();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        markPending(false);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية إلغاء مفاتيح API لهذا الحساب.");
        return;
      }
      if (!isDefiniteWriteRejection(err)) {
        setRecovery(true);
        setRecoveryRead(false);
        await load();
        return;
      }
      markPending(false);
      if (err instanceof ServiceError && err.status === 409) await load();
      setError("تعذر إلغاء المفتاح أو تغيّر إصداره. حدّث القائمة.");
    } finally {
      writeInFlight.current = false;
      setWriting(false);
    }
  }

  async function createWebhook(values: { ownerScope: string; destinationUrl: string; events: string }) {
    if (writeInFlight.current || recovery) return;
    writeInFlight.current = true;
    setWriting(true);
    markPending(true);
    setError("");
    try {
      const requestId = markCreation("webhook");
      const events = values.events.split(",").map((s) => s.trim()).filter(Boolean);
      const created = await apiJson<{ id: number; signingSecret: string }>("/operator/developer/webhooks", session, {
        method: "POST",
        body: JSON.stringify({
          requestId,
          ownerScope: values.ownerScope.trim(),
          destinationUrl: values.destinationUrl.trim(),
          events,
        }),
      });
      setSecretModal({ title: `سر توقيع Webhook (#${created.id}) — يظهر مرة واحدة فقط`, value: created.signingSecret });
      webhookForm.resetFields();
      await load();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        markPending(false);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية تسجيل نقاط Webhook لهذا الحساب.");
        return;
      }
      if (!isDefiniteWriteRejection(err)) {
        setRecovery(true);
        setRecoveryRead(false);
        await load();
        return;
      }
      markPending(false);
      if (err instanceof ServiceError && err.status === 503) {
        setError("خدمة مفاتيح توقيع Webhook غير مهيأة على الخادم.");
      } else {
        setError("تعذر تسجيل نقطة Webhook. تحقق من النطاق والرابط والأحداث.");
      }
    } finally {
      writeInFlight.current = false;
      setWriting(false);
    }
  }

  async function revokeWebhook(row: WebhookEndpointItem) {
    if (writeInFlight.current || recovery) return;
    writeInFlight.current = true;
    setWriting(true);
    markPending(true);
    setError("");
    try {
      await apiJson(`/operator/developer/webhooks/${row.id}/revoke`, session, {
        method: "POST",
        body: JSON.stringify({ revision: row.revision }),
      });
      markPending(false);
      await load();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        markPending(false);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية تعطيل نقاط Webhook لهذا الحساب.");
        return;
      }
      if (!isDefiniteWriteRejection(err)) {
        setRecovery(true);
        setRecoveryRead(false);
        await load();
        return;
      }
      markPending(false);
      if (err instanceof ServiceError && err.status === 409) await load();
      setError("تعذر تعطيل نقطة Webhook أو تغيّر إصدارها. حدّث القائمة.");
    } finally {
      writeInFlight.current = false;
      setWriting(false);
    }
  }

  const credColumns: ColumnsType<CredentialItem> = [
    { title: "البادئة", dataIndex: "keyPrefix", render: (v: string) => <Typography.Text code>{v}</Typography.Text> },
    { title: "النطاق", dataIndex: "ownerScope" },
    { title: "المجالات", dataIndex: "scopes", render: (list: string[]) => list.map((s) => <Tag key={s}>{s}</Tag>) },
    { title: "الحالة", dataIndex: "state", render: (s: string) => <Tag color={s === "active" ? "success" : "default"}>{s}</Tag> },
    { title: "انتهاء الصلاحية", dataIndex: "expiresAt", render: (v?: string | null) => v ? new Date(v).toLocaleString("ar") : "دون تاريخ محدد" },
    {
      title: "إجراء",
      render: (_, row) =>
        row.state === "active" ? (
          <Space>
            <Popconfirm title="إنشاء بديل وإيقاف المفتاح الحالي فورًا؟" onConfirm={() => void rotateCredential(row)}>
              <Button size="small" disabled={writing || loading || recovery}>تدوير</Button>
            </Popconfirm>
            <Popconfirm title="إلغاء هذا المفتاح نهائيًا؟" onConfirm={() => void revokeCredential(row)}>
              <Button danger size="small" disabled={writing || loading || recovery}>إلغاء</Button>
            </Popconfirm>
          </Space>
        ) : null,
    },
  ];

  const webhookColumns: ColumnsType<WebhookEndpointItem> = [
    { title: "المعرّف", dataIndex: "id" },
    { title: "النطاق", dataIndex: "ownerScope" },
    { title: "الرابط", dataIndex: "destinationUrl", render: (v: string) => <Typography.Text code>{v}</Typography.Text> },
    { title: "الأحداث", dataIndex: "events", render: (list: string[]) => list.map((e) => <Tag key={e}>{e}</Tag>) },
    { title: "الحالة", dataIndex: "state", render: (s: string) => <Tag color={s === "active" ? "success" : "default"}>{s}</Tag> },
    {
      title: "إجراء",
      render: (_, row) =>
        row.state === "active" ? (
          <Popconfirm title="تعطيل نقطة Webhook نهائيًا؟" onConfirm={() => void revokeWebhook(row)}>
            <Button danger size="small" disabled={writing || loading || recovery}>تعطيل</Button>
          </Popconfirm>
        ) : null,
    },
  ];

  const deliveryColumns: ColumnsType<DeliveryItem> = [
    { title: "الحدث", dataIndex: "eventId", render: (v: string) => <Typography.Text code>{v}</Typography.Text> },
    { title: "النوع", dataIndex: "eventType" },
    { title: "المحاولة", dataIndex: "attempt" },
    { title: "الحالة", dataIndex: "status", render: (s: string) => <Tag color={s === "delivered" ? "success" : s === "unknown" ? "warning" : "error"}>{s}</Tag> },
    { title: "HTTP", dataIndex: "httpStatus", render: (v: number | null | undefined) => v ?? "—" },
    { title: "التشخيص (محجوب)", dataIndex: "diagnosticCode", render: (v: string | null | undefined) => v ?? "—" },
  ];

  return (
    <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
      {error ? <Alert type="warning" showIcon title={error} /> : null}
      {recovery && <Alert type="warning" showIcon
        title="تعذر تأكيد نتيجة الإجراء"
        description={creationRequest
          ? creationRead?.state === "created"
            ? `العنصر #${creationRead.resourceId}${creationRead.keyPrefix ? " (" + creationRead.keyPrefix + ")" : ""}، حالته ${creationRead.resourceState}. إذا فُقد سره، ألغِ هذا العنصر المحدد.`
            : creationRead?.state === "abandoned"
              ? "أُغلقت محاولة الإنشاء ولم تنشئ عنصرًا."
              : "تحقق من محاولة الإنشاء المحددة. يمكنك إغلاق المحاولة المعلقة بأمان إذا لم تُنشئ عنصرًا."
          : rotationId === null
          ? "راجع قوائم المفاتيح ونقاط Webhook وحالتها قبل أي إجراء جديد. إذا أُنشئ عنصر دون ظهور سره، ألغِه أو عطّله بعد تأكيد حالته ثم أنشئ بديلًا."
          : rotationRead?.replacement
            ? `المفتاح البديل للمفتاح #${rotationId} هو #${rotationRead.replacement.id} (${rotationRead.replacement.keyPrefix}). إذا فُقد سره، ألغِ هذا البديل بعد مراجعة حالته.`
            : "تحقق من حالة المفتاح الأصلي قبل إعادة محاولة التدوير."}
        action={creationRequest
          ? creationRead?.state === "absent"
            ? <Button disabled={writing} onClick={() => void readCreation(true)}>إغلاق المحاولة المعلقة</Button>
            : creationRead?.state === "created" && creationRead.resourceState === "active"
              ? <Popconfirm title="إلغاء العنصر المحدد الذي فُقد سره؟" onConfirm={() => void closeCreation()}>
                  <Button disabled={writing}>إلغاء العنصر المحدد</Button>
                </Popconfirm>
              : <Button disabled={!recoveryRead || writing || !creationRead} onClick={() => { markPending(false); setRecovery(false); }}>راجعت القائمة</Button>
          : rotationId !== null && rotationRead?.original.state === "active" && !rotationRead.replacement
          ? <Button disabled={!recoveryRead || writing} onClick={() => void rotateCredential(rotationRead.original, true)}>إعادة محاولة التدوير</Button>
          : <Button disabled={!recoveryRead || loading || writing} onClick={() => {
            if (rotationRead?.replacement) {
              const replacement = rotationRead.replacement;
              setCredentials(old => [replacement, ...old.filter(item => item.id !== replacement.id)].sort((a,b) => b.id-a.id));
            }
            markPending(false); setRecovery(false);
          }}>راجعت القائمة</Button>} />}
      <Button loading={loading} disabled={writing} onClick={() => {
        setRecoveryRead(false); void readRotation(); void readCreation(); void load();
      }}>تحديث بيانات المطورين</Button>
      <Tabs
        items={[
          {
            key: "credentials",
            label: "مفاتيح API",
            children: (
              <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
                <Card size="small" title="إنشاء مفتاح API جديد">
                  <Form form={credForm} layout="inline" onFinish={(v) => void createCredential(v)}>
                    <Form.Item name="ownerScope" rules={[{ required: true, message: "مطلوب" }]}>
                      <Input placeholder="نطاق المتجر (مثال: store:123)" />
                    </Form.Item>
                    <Form.Item name="scopes" rules={[{ required: true, message: "مطلوب" }]}>
                      <Input placeholder="orders:read, webhooks:manage" />
                    </Form.Item>
                    <Form.Item name="expiresAt">
                      <Input type="datetime-local" aria-label="انتهاء الصلاحية (اختياري)" />
                    </Form.Item>
                    <Button type="primary" htmlType="submit" loading={writing} disabled={loading || recovery}>إنشاء مفتاح</Button>
                  </Form>
                </Card>
                <Table rowKey="id" loading={loading} dataSource={credentials} columns={credColumns} scroll={{ x: "max-content" }} />
                {moreCredentials && <Button disabled={loading || recovery} onClick={() => void loadOlder("credentials")}>تحميل مفاتيح أقدم</Button>}
              </Space>
            ),
          },
          {
            key: "webhooks",
            label: "نقاط Webhook",
            children: (
              <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
                <Card size="small" title="تسجيل نقطة Webhook جديدة">
                  <Form form={webhookForm} layout="inline" onFinish={(v) => void createWebhook(v)}>
                    <Form.Item name="ownerScope" rules={[{ required: true, message: "مطلوب" }]}>
                      <Input placeholder="نطاق المتجر (مثال: store:123)" />
                    </Form.Item>
                    <Form.Item name="destinationUrl" rules={[{ required: true, message: "مطلوب" }]}>
                      <Input placeholder="https://hooks.example.com/events" style={{ minWidth: 260 }} />
                    </Form.Item>
                    <Form.Item name="events" rules={[{ required: true, message: "مطلوب" }]}>
                      <Input placeholder="order.created, order.status_changed" />
                    </Form.Item>
                    <Button type="primary" htmlType="submit" loading={writing} disabled={loading || recovery}>تسجيل نقطة</Button>
                  </Form>
                </Card>
                <Table rowKey="id" loading={loading} dataSource={webhooks} columns={webhookColumns} scroll={{ x: "max-content" }} />
                {moreWebhooks && <Button disabled={loading || recovery} onClick={() => void loadOlder("webhooks")}>تحميل نقاط أقدم</Button>}
              </Space>
            ),
          },
          {
            key: "deliveries",
            label: "سجل التسليم المحجوب",
            children: <Table rowKey="id" loading={loading} dataSource={deliveries} columns={deliveryColumns} scroll={{ x: "max-content" }} />,
          },
        ]}
      />
      <Modal
        open={secretModal !== null}
        title={secretModal?.title}
        onOk={closeSecret}
        onCancel={closeSecret}
        okText="تم الحفظ"
        cancelButtonProps={{ style: { display: "none" } }}
      >
        <Alert type="warning" showIcon title="لن يظهر هذا السر مرة أخرى بعد إغلاق النافذة." />
        <Typography.Paragraph copyable code style={{ marginTop: 12, wordBreak: "break-all" }}>
          {secretModal?.value}
        </Typography.Paragraph>
      </Modal>
    </Space>
  );
}

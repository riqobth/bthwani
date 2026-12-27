import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, Button, Card, Form, Input, Modal, Popconfirm, Space, Table, Tabs, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { ServiceError, type Session, type productClient } from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";
import { OperatorWriteScope } from "../session/OperatorWriteScope";
import { developerWriteNeedsReadback } from "./developer-write-recovery";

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
  revokedAt?: string | null;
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
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [credentials, setCredentials] = useState<CredentialItem[]>([]);
  const [deliveries, setDeliveries] = useState<DeliveryItem[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [writing, setWriting] = useState(false);
  const writeInFlight = useRef(false);
  const [recovery, setRecovery] = useState(() => {
    try { return sessionStorage.getItem(checkpoint) === "pending"; } catch { return false; }
  });
  const [recoveryRead, setRecoveryRead] = useState(false);
  const [secretModal, setSecretModal] = useState<{ title: string; value: string } | null>(null);
  const [credForm] = Form.useForm<{ ownerScope: string; scopes: string }>();

  function markPending(pending: boolean) {
    try {
      if (pending) sessionStorage.setItem(checkpoint, "pending");
      else sessionStorage.removeItem(checkpoint);
    } catch { /* Recovery remains available in the current view. */ }
  }

  function closeSecret() {
    markPending(false);
    setSecretModal(null);
  }

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const [c, d] = await Promise.allSettled([
        apiJson<{ items: CredentialItem[] }>("/operator/developer/credentials", session),
        apiJson<{ items: DeliveryItem[] }>("/operator/developer/deliveries", session),
      ]);
      if (c.status === "fulfilled") setCredentials(c.value.items ?? []);
      else setCredentials([]);
      if (d.status === "fulfilled") setDeliveries(d.value.items ?? []);
      else setDeliveries([]);
      const failures = [c, d].filter((result): result is PromiseRejectedResult => result.status === "rejected");
      for (const failure of failures) {
        if (failure.reason instanceof ServiceError && (failure.reason.status === 401 || failure.reason.status === 403)) {
          handleScopedError(failure.reason);
        }
      }
      if (failures.length) setError("تعذر تحميل بعض بيانات المطورين. تحقق من الصلاحيات أو أعد التحديث.");
      if (c.status === "fulfilled") setRecoveryRead(true);
      return c.status === "fulfilled";
    } finally {
      setLoading(false);
    }
  }, [session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function createCredential(values: { ownerScope: string; scopes: string }) {
    if (writeInFlight.current || recovery) return;
    writeInFlight.current = true;
    setWriting(true);
    markPending(true);
    setError("");
    try {
      const scopes = values.scopes.split(",").map((s) => s.trim()).filter(Boolean);
      const created = await apiJson<{ token: string; keyPrefix: string }>("/operator/developer/credentials", session, {
        method: "POST",
        body: JSON.stringify({ ownerScope: values.ownerScope.trim(), scopes }),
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
      if (developerWriteNeedsReadback(err instanceof ServiceError ? err.status : undefined)) {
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
      if (developerWriteNeedsReadback(err instanceof ServiceError ? err.status : undefined)) {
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


  const credColumns: ColumnsType<CredentialItem> = [
    { title: "البادئة", dataIndex: "keyPrefix", render: (v: string) => <Typography.Text code>{v}</Typography.Text> },
    { title: "النطاق", dataIndex: "ownerScope" },
    { title: "المجالات", dataIndex: "scopes", render: (list: string[]) => list.map((s) => <Tag key={s}>{s}</Tag>) },
    { title: "الحالة", dataIndex: "state", render: (s: string) => <Tag color={s === "active" ? "success" : "default"}>{s}</Tag> },
    {
      title: "إجراء",
      render: (_, row) =>
        row.state === "active" ? (
          <Popconfirm title="إلغاء هذا المفتاح نهائيًا؟" onConfirm={() => void revokeCredential(row)}>
            <Button danger size="small" disabled={writing || loading || recovery}>إلغاء</Button>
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
        description="راجع قائمة المفاتيح وحالتها قبل أي إجراء جديد. إذا أُنشئ مفتاح دون ظهور سره، ألغِه بعد تأكيد حالته ثم أنشئ بديلًا."
        action={<Button disabled={!recoveryRead || loading || writing} onClick={() => { markPending(false); setRecovery(false); }}>راجعت القائمة</Button>} />}
      <Button loading={loading} disabled={writing} onClick={() => { setRecoveryRead(false); void load(); }}>تحديث بيانات المطورين</Button>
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
                      <Input placeholder="نطاق المالك (مثال: tenant-a)" />
                    </Form.Item>
                    <Form.Item name="scopes" rules={[{ required: true, message: "مطلوب" }]}>
                      <Input placeholder="orders:read, webhooks:manage" />
                    </Form.Item>
                    <Button type="primary" htmlType="submit" loading={writing} disabled={loading || recovery}>إنشاء مفتاح</Button>
                  </Form>
                </Card>
                <Table rowKey="id" loading={loading} dataSource={credentials} columns={credColumns} scroll={{ x: "max-content" }} />
              </Space>
            ),
          },
          {
            key: "webhooks",
            label: "نقاط Webhook",
            children: (
              <Alert type="info" showIcon title="تسجيل Webhook غير متاح حتى تهيئة خدمة مفاتيح التوقيع والتسليم." />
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

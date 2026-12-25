import { useCallback, useEffect, useState } from "react";
import { Alert, Button, Card, Form, Input, Modal, Popconfirm, Space, Table, Tabs, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { ServiceError, type Session, type productClient } from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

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

export function DeveloperAdminPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [credentials, setCredentials] = useState<CredentialItem[]>([]);
  const [deliveries, setDeliveries] = useState<DeliveryItem[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [secretModal, setSecretModal] = useState<{ title: string; value: string } | null>(null);
  const [credForm] = Form.useForm<{ ownerScope: string; scopes: string }>();
  const [hookForm] = Form.useForm<{ ownerScope: string; url: string; events: string }>();

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const [c, d] = await Promise.all([
        apiJson<{ items: CredentialItem[] }>("/operator/developer/credentials", session),
        apiJson<{ items: DeliveryItem[] }>("/operator/developer/deliveries", session),
      ]);
      setCredentials(c.items ?? []);
      setDeliveries(d.items ?? []);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setCredentials([]);
        setDeliveries([]);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية إدارة المطورين أو التشخيصات لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل بيانات المطورين.");
    } finally {
      setLoading(false);
    }
  }, [session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  async function createCredential(values: { ownerScope: string; scopes: string }) {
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
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية إنشاء مفاتيح API لهذا الحساب.");
        return;
      }
      setError("تعذر إنشاء مفتاح API. تحقق من النطاق والمجالات.");
    }
  }

  async function revokeCredential(row: CredentialItem) {
    setError("");
    try {
      await apiJson(`/operator/developer/credentials/${row.id}/revoke`, session, {
        method: "POST",
        body: JSON.stringify({ revision: row.revision }),
      });
      await load();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية إلغاء مفاتيح API لهذا الحساب.");
        return;
      }
      setError("تعذر إلغاء المفتاح أو تغيّر إصداره. حدّث القائمة.");
    }
  }

  async function createWebhook(values: { ownerScope: string; url: string; events: string }) {
    setError("");
    try {
      const events = values.events.split(",").map((s) => s.trim()).filter(Boolean);
      const created = await apiJson<{ signingSecret: string; id: number }>("/operator/developer/webhooks", session, {
        method: "POST",
        body: JSON.stringify({ ownerScope: values.ownerScope.trim(), url: values.url.trim(), events }),
      });
      setSecretModal({ title: `سر توقيع Webhook #${created.id} — يظهر مرة واحدة فقط`, value: created.signingSecret });
      hookForm.resetFields();
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية إدارة نقاط Webhook لهذا الحساب.");
        return;
      }
      setError("تعذر إنشاء نقطة Webhook. تحقق من الرابط (HTTPS فقط) والأحداث.");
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
            <Button danger size="small">إلغاء</Button>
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
      <Button loading={loading} onClick={() => void load()}>تحديث بيانات المطورين</Button>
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
                    <Button type="primary" htmlType="submit">إنشاء مفتاح</Button>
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
              <Card size="small" title="تسجيل نقطة Webhook جديدة">
                <Form form={hookForm} layout="vertical" onFinish={(v) => void createWebhook(v)}>
                  <Form.Item name="ownerScope" label="نطاق المالك" rules={[{ required: true, message: "مطلوب" }]}>
                    <Input placeholder="tenant-a" />
                  </Form.Item>
                  <Form.Item name="url" label="الرابط (HTTPS)" rules={[{ required: true, message: "مطلوب" }]}>
                    <Input dir="ltr" placeholder="https://hooks.example.com/bthwani" />
                  </Form.Item>
                  <Form.Item name="events" label="الأحداث" rules={[{ required: true, message: "مطلوب" }]}>
                    <Input placeholder="order.completed, parcel.delivered" />
                  </Form.Item>
                  <Button type="primary" htmlType="submit">تسجيل نقطة Webhook</Button>
                </Form>
              </Card>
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
        onOk={() => setSecretModal(null)}
        onCancel={() => setSecretModal(null)}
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

import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Select,
  Space,
  Tag,
  Typography,
} from "antd";
import {
  ServiceError,
  type OperatorPeakDispatchCandidates,
  type Session,
  type productClient,
  validPeakAssignReason,
} from "@bthwani/api-client";
import { useCallback, useEffect, useState } from "react";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  orderId: number;
  revision: string;
  onAssigned: () => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function PeakDispatchAssignment({
  client,
  session,
  orderId,
  revision,
  onAssigned,
  onUnauthorized,
  onForbidden,
}: Props) {
  const [data, setData] = useState<OperatorPeakDispatchCandidates | null>(null);
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [form] = Form.useForm<{ captainId: number; reason: string }>();

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const next = await client.operatorPeakDispatchCandidates(session, orderId);
      setData(next);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError("تعذر تحميل الكباتن المؤهلين لإسناد الذروة.");
    } finally {
      setLoading(false);
    }
  }, [client, session, orderId, onUnauthorized, onForbidden]);

  useEffect(() => {
    void load();
  }, [load]);

  async function submit(values: { captainId: number; reason: string }) {
    if (!validPeakAssignReason(values.reason)) {
      setError("أدخل سببًا واضحًا بين 3 و300 حرف دون محارف تحكم.");
      return;
    }
    setSubmitting(true);
    setError(null);
    setNotice(null);
    try {
      const result = await client.operatorAssignPeakDelivery(session, orderId, {
        captainId: values.captainId,
        revision: data?.revision ?? revision,
        reason: values.reason.trim(),
      });
      setNotice(
        `تم إسناد الطلب #${result.orderId} للكابتن #${result.captainId} (مهام نشطة: ${result.activeDeliveries}/${data?.maxPeakActive ?? 3}).`,
      );
      form.resetFields();
      onAssigned();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      if (err instanceof ServiceError && err.status === 409) {
        setError("تغيرت حالة الطلب أو الكابتن؛ حدّث القائمة وأعد المحاولة.");
        void load();
        return;
      }
      if (err instanceof ServiceError && err.status === 422) {
        setError("سياسة أجر الكابتن غير متاحة لعملة هذا الطلب.");
        return;
      }
      setError("تعذر تنفيذ إسناد الذروة حاليًا.");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <Card size="small" title="إسناد ذروة لكابتن (استثناء المشغل)">
      <Space orientation="vertical" size="small" style={{ width: "100%" }}>
        <Alert
          type="info"
          showIcon
          title="التوزيع الافتراضي يبقى طلبًا واحدًا لكل كابتن. يُستخدم هذا الإسناد فقط عند الذروة مع حفظ حيازة وتسليم مستقلين لكل طلب (حتى 3 طلبات نشطة)."
        />
        {notice ? <Alert type="success" showIcon title={notice} /> : null}
        {error ? (
          <Alert
            type="warning"
            showIcon
            title={error}
            action={<Button onClick={() => void load()}>إعادة المحاولة</Button>}
          />
        ) : null}
        {!loading && data && data.candidates.length === 0 ? (
          <Typography.Text type="secondary">
            لا يوجد كباتن متاحون ومؤهلون لهذا الطلب حاليًا.
          </Typography.Text>
        ) : null}
        <Form form={form} layout="vertical" onFinish={(v) => void submit(v)}>
          <Form.Item
            name="captainId"
            label="الكابتن المؤهل"
            rules={[{ required: true, message: "اختر كابتنًا مؤهلًا." }]}
          >
            <Select
              loading={loading}
              disabled={loading || submitting || !data?.candidates.length}
              placeholder="اختر كابتنًا"
              options={(data?.candidates ?? []).map((c) => ({
                value: c.captainId,
                label: (
                  <Space size="small">
                    <span>الكابتن #{c.captainId}</span>
                    <Tag color={c.activeDeliveries > 0 ? "warning" : "success"}>
                      نشطة: {c.activeDeliveries}/{c.peakCap}
                    </Tag>
                  </Space>
                ),
              }))}
            />
          </Form.Item>
          <Form.Item
            name="reason"
            label="سبب إسناد الذروة"
            rules={[
              { required: true, message: "السبب مطلوب للتوثيق." },
              { min: 3, max: 300, message: "بين 3 و300 حرف." },
            ]}
          >
            <Input.TextArea
              rows={2}
              maxLength={300}
              showCount
              placeholder="مثال: ضغط ذروة في المنطقة الوسطى مع توفر الكابتن"
            />
          </Form.Item>
          <Button
            type="primary"
            htmlType="submit"
            loading={submitting}
            disabled={loading || !data?.candidates.length}
          >
            إسناد ذروة للكابتن
          </Button>
        </Form>
      </Space>
    </Card>
  );
}

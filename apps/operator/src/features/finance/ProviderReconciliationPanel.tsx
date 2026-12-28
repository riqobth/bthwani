import {
  Alert,
  Button,
  Card,
  Form,
  Input,
  Modal,
  Select,
  Space,
  Table,
  Tag,
  Typography,
} from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  type ProviderReconciliationDiscrepancy,
  type ProviderReconciliationRun,
  type Session,
  type productClient,
  formatMoney,
  validReconciliationNote,
} from "@bthwani/api-client";
import { useCallback, useEffect, useState } from "react";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const kindLabels: Record<ProviderReconciliationDiscrepancy["discrepancyKind"], string> = {
  stale_pending_payout: "صرف معلّق متجاوز للمهلة",
  payout_ledger_mismatch: "فرق قيد صرف",
  stale_pending_topup: "شحن معلّق بانتظار المزود",
  topup_ledger_mismatch: "فرق قيد شحن",
};

export function ProviderReconciliationPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: Props) {
  const [runs, setRuns] = useState<ProviderReconciliationRun[]>([]);
  const [loading, setLoading] = useState(false);
  const [running, setRunning] = useState(false);
  const [provider, setProvider] = useState<"all" | "synthetic-a" | "synthetic-b">("all");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [ackTarget, setAckTarget] = useState<ProviderReconciliationDiscrepancy | null>(null);
  const [ackNote, setAckNote] = useState("");
  const [acking, setAcking] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const next = await client.listProviderReconciliationRuns(session, 20);
      setRuns(next);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError("تعذر تحميل سجل مطابقة مزودي الدفع.");
    } finally {
      setLoading(false);
    }
  }, [client, session, onUnauthorized, onForbidden]);

  useEffect(() => {
    void load();
  }, [load]);

  async function triggerRun() {
    setRunning(true);
    setError(null);
    setNotice(null);
    try {
      const run = await client.runProviderReconciliation(session, { provider });
      setNotice(
        run.discrepancyCount === 0
          ? `اكتملت المطابقة #${run.id} (${run.runDate}) دون فروقات.`
          : `اكتملت المطابقة #${run.id} (${run.runDate}) وتم رصد ${run.discrepancyCount} فرق دون أي تعديل تلقائي على الأرصدة.`,
      );
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError("تعذر تشغيل مهمة المطابقة حاليًا.");
    } finally {
      setRunning(false);
    }
  }

  async function submitAck() {
    if (!ackTarget) return;
    if (!validReconciliationNote(ackNote)) {
      setError("أدخل ملاحظة مراجعة واضحة بين 3 و300 حرف دون محارف تحكم.");
      return;
    }
    setAcking(true);
    setError(null);
    try {
      await client.acknowledgeProviderReconciliationDiscrepancy(
        session,
        ackTarget.id,
        ackNote,
      );
      setAckTarget(null);
      setAckNote("");
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      setError(
        err instanceof ServiceError && err.status === 409
          ? "تم إقرار هذا الفرق مسبقًا بملاحظة مختلفة."
          : "تعذر توثيق مراجعة الفرق.",
      );
    } finally {
      setAcking(false);
    }
  }

  const latest = runs[0] ?? null;

  const discColumns: ColumnsType<ProviderReconciliationDiscrepancy> = [
    { title: "المزود", dataIndex: "provider", width: 120 },
    {
      title: "النوع",
      dataIndex: "discrepancyKind",
      render: (k: ProviderReconciliationDiscrepancy["discrepancyKind"]) => (
        <Tag color="warning">{kindLabels[k]}</Tag>
      ),
    },
    {
      title: "المرجع",
      dataIndex: "referenceKey",
      render: (ref: string) => <Typography.Text code>{ref.slice(0, 12)}</Typography.Text>,
    },
    {
      title: "المتوقع / الدفتر",
      key: "amounts",
      render: (_, d) =>
        `${formatMoney(d.expectedMinor, d.currency)} / ${formatMoney(d.ledgerMinor, d.currency)}`,
    },
    {
      title: "الحالة",
      key: "status",
      render: (_, d) =>
        d.acknowledgedAt ? (
          <Tag color="success">تمت المراجعة</Tag>
        ) : (
          <Button size="small" onClick={() => { setAckTarget(d); setAckNote(""); }}>
            توثيق المراجعة
          </Button>
        ),
    },
  ];

  const runColumns: ColumnsType<ProviderReconciliationRun> = [
    { title: "#", dataIndex: "id", width: 70 },
    { title: "التاريخ", dataIndex: "runDate", width: 110 },
    { title: "المزود", dataIndex: "provider", width: 110 },
    {
      title: "المشغّل",
      dataIndex: "triggerKind",
      width: 120,
      render: (k: ProviderReconciliationRun["triggerKind"]) => (
        <Tag color={k === "scheduled_daily" ? "processing" : "default"}>
          {k === "scheduled_daily" ? "يومية آلية" : "يدوية"}
        </Tag>
      ),
    },
    {
      title: "السجلات",
      key: "counts",
      render: (_, r) => `صرف: ${r.checkedPayouts} · شحن: ${r.checkedTopups}`,
    },
    {
      title: "النتيجة",
      dataIndex: "status",
      render: (s: ProviderReconciliationRun["status"], r) => (
        <Tag color={s === "clean" ? "success" : "warning"}>
          {s === "clean" ? "مطابقة نظيفة" : `فروقات (${r.discrepancyCount})`}
        </Tag>
      ),
    },
  ];

  return (
    <Card
      title="المطابقة اليومية مع مزودي الدفع"
      extra={
        <Space wrap>
          <Select
            aria-label="مزود الدفع للمطابقة"
            value={provider}
            style={{ width: 150 }}
            onChange={setProvider}
            options={[
              { value: "all", label: "جميع المزودين" },
              { value: "synthetic-a", label: "synthetic-a" },
              { value: "synthetic-b", label: "synthetic-b" },
            ]}
          />
          <Button type="primary" loading={running} onClick={() => void triggerRun()}>
            تشغيل مطابقة قراءة فقط
          </Button>
          <Button loading={loading} onClick={() => void load()}>
            تحديث
          </Button>
        </Space>
      }
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Alert
          type="info"
          showIcon
          title="تكشف هذه المهمة فروقات الصرف والشحن مع مزودي الدفع للمشغل المالي دون تعديل تلقائي لأي رصيد أو قيد."
        />
        {notice ? <Alert type="success" showIcon title={notice} /> : null}
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        {latest && latest.discrepancies.length > 0 ? (
          <Card size="small" title={`فروقات أحدث مطابقة (#${latest.id} — ${latest.runDate})`}>
            <Table<ProviderReconciliationDiscrepancy>
              rowKey="id"
              size="small"
              columns={discColumns}
              dataSource={latest.discrepancies}
              pagination={false}
              scroll={{ x: "max-content" }}
            />
          </Card>
        ) : null}
        <Table<ProviderReconciliationRun>
          rowKey="id"
          size="small"
          columns={runColumns}
          dataSource={runs}
          loading={loading}
          pagination={{ pageSize: 5 }}
          scroll={{ x: "max-content" }}
          locale={{ emptyText: "لا توجد دورات مطابقة مسجّلة بعد." }}
        />
      </Space>

      <Modal
        open={ackTarget !== null}
        title={ackTarget ? `توثيق مراجعة الفرق #${ackTarget.id}` : ""}
        okText="حفظ الإقرار"
        cancelText="إغلاق"
        confirmLoading={acking}
        onOk={() => void submitAck()}
        onCancel={() => setAckTarget(null)}
      >
        <Form layout="vertical">
          <Form.Item label="ملاحظة المراجعة المالية (لا تعدّل أي رصيد)">
            <Input.TextArea
              rows={3}
              maxLength={300}
              showCount
              value={ackNote}
              onChange={(e) => setAckNote(e.target.value)}
              placeholder="مثال: تمت مطابقة المرجع مع كشف المزود وتصعيده للمتابعة"
            />
          </Form.Item>
        </Form>
      </Modal>
    </Card>
  );
}

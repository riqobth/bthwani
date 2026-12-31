import {
  ServiceError,
  type AccountingBookSummary,
  type AccountingEntry,
  type AccountingEntryKind,
  type AccountingPartyKind,
  type Session,
  formatMoney,
  type productClient,
} from "@bthwani/api-client";
import {
  Alert,
  Button,
  Card,
  Empty,
  Form,
  Input,
  InputNumber,
  Modal,
  Select,
  Space,
  Statistic,
  Table,
  Tag,
  Typography,
} from "antd";
import { useCallback, useEffect, useState } from "react";

const ENTRY_LABELS: Record<AccountingEntryKind, string> = {
  sale_invoice: "فاتورة مبيعات",
  supplier_bill: "فاتورة مورد",
  receipt: "قبض",
  payment: "صرف",
  expense: "مصروف",
  wage_accrual: "استحقاق أجر",
  wage_payment: "دفعة أجر",
  advance: "سلفة",
  opening_balance: "رصيد افتتاحي",
  transfer: "تحويل داخلي",
  reversal: "قيد عكسي",
};

const PARTY_LABELS: Record<AccountingPartyKind, string> = {
  customer: "عميل",
  supplier: "مورد",
  employee: "موظف",
  other: "أخرى",
};

export function CompanyAccountingPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}) {
  const [currency, setCurrency] = useState("YER");
  const [period, setPeriod] = useState(() => new Date().toISOString().slice(0, 7));
  const [summary, setSummary] = useState<AccountingBookSummary | null>(null);
  const [entries, setEntries] = useState<AccountingEntry[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [entryOpen, setEntryOpen] = useState(false);
  const [partyOpen, setPartyOpen] = useState(false);
  const [cashboxOpen, setCashboxOpen] = useState(false);
  const [saving, setSaving] = useState(false);

  const [entryForm] = Form.useForm();
  const [partyForm] = Form.useForm();
  const [cashboxForm] = Form.useForm();

  const handleFailure = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          onUnauthorized();
          return;
        }
        if (err.status === 403) {
          onForbidden();
          return;
        }
        if (err.status === 409) {
          setError("تم عكس هذا القيد مسبقًا أو حدث تعارض في الطلب.");
          return;
        }
      }
      setError(fallback);
    },
    [onForbidden, onUnauthorized],
  );

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [sum, page] = await Promise.all([
        client.getCompanyAccountingSummary(session, { currency, period }),
        client.listCompanyAccountingEntries(session, { currency, period }),
      ]);
      setSummary(sum);
      setEntries(page.items);
    } catch (err) {
      handleFailure(err, "تعذر تحميل بيانات المالية الداخلية للشركة.");
    } finally {
      setLoading(false);
    }
  }, [client, currency, handleFailure, period, session]);

  useEffect(() => {
    void load();
  }, [load]);

  const submitEntry = async () => {
    try {
      const v = await entryForm.validateFields();
      setSaving(true);
      setError(null);
      await client.postCompanyAccountingEntry(session, {
        commandId: crypto.randomUUID(),
        entryKind: v.entryKind,
        direction: v.direction,
        partyId: v.partyId || undefined,
        cashboxId: v.cashboxId || undefined,
        employeeId: v.employeeId ? Number(v.employeeId) : undefined,
        entryDate: v.entryDate.trim(),
        amountMinor: Number(v.amountMinor),
        currency,
        description: v.description || "",
        referenceCode: v.referenceCode || "",
      });
      setEntryOpen(false);
      entryForm.resetFields();
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر تسجيل القيد.");
    } finally {
      setSaving(false);
    }
  };

  const submitParty = async () => {
    try {
      const v = await partyForm.validateFields();
      setSaving(true);
      await client.createCompanyAccountingParty(session, {
        commandId: crypto.randomUUID(),
        currency,
        kind: v.kind,
        name: v.name.trim(),
        phone: v.phone?.trim() || "",
        notes: v.notes || "",
      });
      setPartyOpen(false);
      partyForm.resetFields();
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر إضافة الطرف.");
    } finally {
      setSaving(false);
    }
  };

  const submitCashbox = async () => {
    try {
      const v = await cashboxForm.validateFields();
      setSaving(true);
      await client.createCompanyAccountingCashbox(session, {
        commandId: crypto.randomUUID(),
        name: v.name.trim(),
        kind: v.kind,
        currency,
        openingBalanceMinor: Number(v.openingBalanceMinor || 0),
        openingBalanceKnown: Boolean(v.openingBalanceKnown),
      });
      setCashboxOpen(false);
      cashboxForm.resetFields();
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر إضافة الصندوق.");
    } finally {
      setSaving(false);
    }
  };

  const reverseEntry = async (entry: AccountingEntry) => {
    setError(null);
    try {
      await client.reverseCompanyAccountingEntry(session, entry.id, {
        commandId: crypto.randomUUID(),
        currency,
        reason: "تصحيح يدوي مرتبط",
      });
      await load();
    } catch (err) {
      handleFailure(err, "تعذر عكس القيد.");
    }
  };

  const totals = summary?.totalsByCurrency ?? [];

  return (
    <Space direction="vertical" size="middle" style={{ width: "100%" }}>
      <Alert
        type="info"
        showIcon
        message="مالية الشركة الداخلية — منفصلة عن دفاتر التجار الخاصة ومالية المنصة"
        description="لا يعرض هذا القسم دفاتر التجار الخاصة، ولا ينفّذ حركات أموال فعلية عبر المنصة. العملات لا تُجمع معًا، والتحويلات لا تُحتسب إيرادًا."
      />
      {summary && summary.missingOpeningBalances > 0 ? (
        <Alert
          type="warning"
          showIcon
          message={`تنبيه: يوجد ${summary.missingOpeningBalances} صندوق بدون رصيد افتتاحي مؤكد.`}
        />
      ) : null}
      {error ? <Alert type="error" showIcon message={error} /> : null}

      <Card
        title="ملخص الفترة المالية للشركة"
        extra={
          <Space wrap>
            <Select
              value={currency}
              style={{ width: 100 }}
              onChange={setCurrency}
              options={[
                { value: "YER", label: "YER" },
                { value: "SAR", label: "SAR" },
                { value: "USD", label: "USD" },
              ]}
            />
            <Input
              dir="ltr"
              value={period}
              style={{ width: 120 }}
              placeholder="YYYY-MM"
              onChange={(e) => setPeriod(e.target.value)}
            />
            <Button onClick={() => void load()} loading={loading}>
              تحديث
            </Button>
            <Button onClick={() => setCashboxOpen(true)}>إضافة صندوق</Button>
            <Button onClick={() => setPartyOpen(true)}>إضافة طرف</Button>
            <Button
              type="primary"
              onClick={() => {
                entryForm.resetFields();
                entryForm.setFieldsValue({
                  entryKind: "expense",
                  direction: "credit",
                  entryDate: new Date().toISOString().slice(0, 10),
                });
                setEntryOpen(true);
              }}
            >
              تسجيل قيد
            </Button>
          </Space>
        }
      >
        {totals.length === 0 ? (
          <Empty description="لا توجد قيود في هذه الفترة بهذه العملة" />
        ) : (
          totals.map((t) => (
            <Space key={t.currency} wrap size="large">
              <Statistic title={`المبيعات (${t.currency})`} value={formatMoney(t.salesMinor, t.currency)} />
              <Statistic title={`المقبوضات (${t.currency})`} value={formatMoney(t.receiptsMinor, t.currency)} />
              <Statistic title={`فواتير الموردين (${t.currency})`} value={formatMoney(t.billsMinor, t.currency)} />
              <Statistic title={`المصروفات والأجور (${t.currency})`} value={formatMoney(t.expensesMinor, t.currency)} />
              <Statistic title={`السلف (${t.currency})`} value={formatMoney(t.advancesMinor, t.currency)} />
              <Statistic title={`التحويلات المستبعدة (${t.currency})`} value={formatMoney(t.transfersMinor, t.currency)} />
              <Statistic title={`صافي الفترة (${t.currency})`} value={formatMoney(t.netPeriodMinor, t.currency)} />
            </Space>
          ))
        )}
      </Card>

      <Card title={`القيود المسجلة (${entries.length})`}>
        <Table<AccountingEntry>
          rowKey="id"
          loading={loading}
          dataSource={entries}
          pagination={false}
          locale={{ emptyText: <Empty description="لا توجد قيود" /> }}
          columns={[
            { title: "التاريخ", dataIndex: "entryDate" },
            {
              title: "النوع",
              dataIndex: "entryKind",
              render: (k: AccountingEntryKind) => <Tag>{ENTRY_LABELS[k]}</Tag>,
            },
            {
              title: "المبلغ",
              render: (_, r) => (
                <Typography.Text strong>
                  {formatMoney(r.amountMinor, r.currency)}
                </Typography.Text>
              ),
            },
            { title: "الطرف", dataIndex: "partyName", render: (v?: string | null) => v || "—" },
            { title: "الوصف", dataIndex: "description", render: (v: string) => v || "—" },
            {
              title: "الحالة",
              render: (_, r) =>
                r.reversedByEntryId ? (
                  <Tag color="warning">معكوس #{r.reversedByEntryId}</Tag>
                ) : r.entryKind === "reversal" ? (
                  <Tag color="purple">عكس #{r.reversesEntryId}</Tag>
                ) : (
                  <Tag color="success">مرحل</Tag>
                ),
            },
            {
              title: "إجراء",
              render: (_, r) =>
                r.entryKind !== "reversal" && !r.reversedByEntryId ? (
                  <Button size="small" danger onClick={() => void reverseEntry(r)}>
                    عكس القيد
                  </Button>
                ) : null,
            },
          ]}
        />
      </Card>

      <Modal
        title="تسجيل قيد جديد (غير قابل للتعديل بعد الترحيل)"
        open={entryOpen}
        onCancel={() => setEntryOpen(false)}
        onOk={() => void submitEntry()}
        confirmLoading={saving}
        okText="ترحيل"
        cancelText="إلغاء"
      >
        <Form form={entryForm} layout="vertical">
          <Form.Item name="entryKind" label="نوع القيد" rules={[{ required: true }]}>
            <Select
              options={(Object.keys(ENTRY_LABELS) as AccountingEntryKind[])
                .filter((k) => k !== "reversal")
                .map((value) => ({ value, label: ENTRY_LABELS[value] }))}
            />
          </Form.Item>
          <Form.Item name="direction" label="الاتجاه" rules={[{ required: true }]}>
            <Select
              options={[
                { value: "debit", label: "مدين / داخل" },
                { value: "credit", label: "دائن / خارج" },
              ]}
            />
          </Form.Item>
          <Form.Item name="amountMinor" label={`المبلغ بالوحدة الصغرى (${currency})`} rules={[{ required: true }]}>
            <InputNumber min={1} style={{ width: "100%" }} />
          </Form.Item>
          <Form.Item name="entryDate" label="التاريخ (YYYY-MM-DD)" rules={[{ required: true }]}>
            <Input dir="ltr" placeholder="2026-12-31" />
          </Form.Item>
          <Form.Item name="partyId" label="الطرف (اختياري)">
            <Select
              allowClear
              options={(summary?.parties ?? []).map((p) => ({
                value: p.id,
                label: `${p.name} (${PARTY_LABELS[p.kind]})`,
              }))}
            />
          </Form.Item>
          <Form.Item name="cashboxId" label="الصندوق (اختياري)">
            <Select
              allowClear
              options={(summary?.cashboxes ?? [])
                .filter((c) => c.currency === currency)
                .map((c) => ({ value: c.id, label: c.name }))}
            />
          </Form.Item>
          <Form.Item name="employeeId" label="معرّف الموظف من سجل #110 (للأجور/السلف اختياريًا)">
            <Input dir="ltr" />
          </Form.Item>
          <Form.Item name="description" label="الوصف">
            <Input.TextArea rows={2} maxLength={500} />
          </Form.Item>
          <Form.Item name="referenceCode" label="مرجع (اختياري)">
            <Input maxLength={100} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title="إضافة طرف (مورد / عميل / موظف)"
        open={partyOpen}
        onCancel={() => setPartyOpen(false)}
        onOk={() => void submitParty()}
        confirmLoading={saving}
        okText="حفظ"
        cancelText="إلغاء"
      >
        <Form form={partyForm} layout="vertical" initialValues={{ kind: "supplier" }}>
          <Form.Item name="kind" label="النوع" rules={[{ required: true }]}>
            <Select
              options={(Object.keys(PARTY_LABELS) as AccountingPartyKind[]).map((value) => ({
                value,
                label: PARTY_LABELS[value],
              }))}
            />
          </Form.Item>
          <Form.Item name="name" label="الاسم" rules={[{ required: true }]}>
            <Input maxLength={120} />
          </Form.Item>
          <Form.Item name="phone" label="الهاتف (اختياري +967...)">
            <Input dir="ltr" />
          </Form.Item>
          <Form.Item name="notes" label="ملاحظات">
            <Input.TextArea rows={2} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title="إضافة صندوق / حساب تتبع"
        open={cashboxOpen}
        onCancel={() => setCashboxOpen(false)}
        onOk={() => void submitCashbox()}
        confirmLoading={saving}
        okText="حفظ"
        cancelText="إلغاء"
      >
        <Form form={cashboxForm} layout="vertical" initialValues={{ kind: "cash", openingBalanceKnown: true }}>
          <Form.Item name="name" label="اسم الصندوق" rules={[{ required: true }]}>
            <Input maxLength={80} />
          </Form.Item>
          <Form.Item name="kind" label="النوع" rules={[{ required: true }]}>
            <Select
              options={[
                { value: "cash", label: "نقدي" },
                { value: "bank", label: "بنكي (تتبع دفتري فقط)" },
                { value: "other", label: "أخرى" },
              ]}
            />
          </Form.Item>
          <Form.Item name="openingBalanceMinor" label={`الرصيد الافتتاحي (${currency})`}>
            <InputNumber style={{ width: "100%" }} />
          </Form.Item>
          <Form.Item name="openingBalanceKnown" label="هل الرصيد الافتتاحي مؤكد؟">
            <Select
              options={[
                { value: true, label: "نعم مؤكد" },
                { value: false, label: "لا (غير مؤكد — سيظهر تنبيه)" },
              ]}
            />
          </Form.Item>
        </Form>
      </Modal>
    </Space>
  );
}

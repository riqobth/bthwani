import {
  ServiceError,
  type AccountingAllocation,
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
import { useCallback, useEffect, useRef, useState } from "react";
import {
  AccountingCommandPending, browserAccountingPorts, clearAccountingCommand,
  pendingAccountingCommands, runAccountingCommand,
} from "./accounting-command";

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
  const [entriesMore, setEntriesMore] = useState(false);
  const [entriesLoadingMore, setEntriesLoadingMore] = useState(false);
  const [allocationEntries, setAllocationEntries] = useState<AccountingEntry[]>([]);
  const [allocationMore, setAllocationMore] = useState(false);
  const [allocationLoading, setAllocationLoading] = useState(false);
  const [allocations, setAllocations] = useState<AccountingAllocation[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [entryOpen, setEntryOpen] = useState(false);
  const [partyOpen, setPartyOpen] = useState(false);
  const [cashboxOpen, setCashboxOpen] = useState(false);
  const [allocOpen, setAllocOpen] = useState(false);
  const [receiptTarget, setReceiptTarget] = useState<AccountingEntry | null>(null);
  const [saving, setSaving] = useState(false);
  const [commandRevision, setCommandRevision] = useState(0);
  const scope = client.context(session);
  const pendingCommands = (() => {
    void commandRevision;
    if (typeof scope !== "string") return [];
    try { return pendingAccountingCommands(scope, localStorage); } catch { return []; }
  })();

  useEffect(() => {
    const changed = () => setCommandRevision(n => n + 1);
    window.addEventListener("storage", changed);
    return () => window.removeEventListener("storage", changed);
  }, []);

  const execute = async <T,>(operation: string, payload: unknown, send: (id: string) => Promise<T>) => {
    if (typeof scope !== "string") throw new Error("تعذر التحقق من حساب المشغل.");
    try {
      const request = runAccountingCommand(scope, operation, payload, send, browserAccountingPorts());
      setCommandRevision(n => n + 1);
      return await request;
    } catch (err) {
      if (err instanceof AccountingCommandPending) Modal.warning({ title: "محاولة مالية معلقة", content: err.message });
      throw err;
    } finally {
      setCommandRevision(n => n + 1);
    }
  };
  const readVersion = useRef(0);
  const allocationVersion = useRef(0);

  const [entryForm] = Form.useForm();
  const [partyForm] = Form.useForm();
  const [cashboxForm] = Form.useForm();
  const [allocForm] = Form.useForm();
  const [receiptForm] = Form.useForm();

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
    const version = ++readVersion.current;
    setLoading(true);
    setError(null);
    setSummary(null);
    setEntries([]);
    setEntriesMore(false);
    setEntriesLoadingMore(false);
    setAllocations([]);
    try {
      const [sum, page, alloc] = await Promise.all([
        client.getCompanyAccountingSummary(session, { currency, period }),
        client.listCompanyAccountingEntries(session, { currency, period }),
        client.listCompanyAccountingAllocations(session, { currency }),
      ]);
      if (version !== readVersion.current) return;
      setSummary(sum);
      setEntries(page.items);
      setEntriesMore(page.hasMore);
      setAllocations(alloc.items);
    } catch (err) {
      if (version === readVersion.current) handleFailure(err, "تعذر تحميل بيانات المالية الداخلية للشركة.");
    } finally {
      if (version === readVersion.current) setLoading(false);
    }
  }, [client, currency, handleFailure, period, session]);

  useEffect(() => {
    void load();
    return () => { ++readVersion.current; };
  }, [load]);

  const loadMoreEntries = async () => {
    const version = readVersion.current;
    setEntriesLoadingMore(true);
    try {
      const page = await client.listCompanyAccountingEntries(session, { currency, period, after: entries.length });
      if (version !== readVersion.current) return;
      setEntries((current) => [...current, ...page.items]);
      setEntriesMore(page.hasMore);
    } catch (err) {
      if (version === readVersion.current) handleFailure(err, "تعذر تحميل المزيد من القيود.");
    } finally {
      if (version === readVersion.current) setEntriesLoadingMore(false);
    }
  };

  const loadAllocationEntries = useCallback(async (after = 0) => {
    const version = ++allocationVersion.current;
    setAllocationLoading(true);
    try {
      // A payment and its invoice can belong to different periods.
      const page = await client.listCompanyAccountingEntries(session, { currency, after });
      if (version !== allocationVersion.current) return;
      setAllocationEntries((current) => after ? [...current, ...page.items] : page.items);
      setAllocationMore(page.hasMore);
    } catch (err) {
      if (version === allocationVersion.current) handleFailure(err, "تعذر تحميل قيود التخصيص.");
    } finally {
      if (version === allocationVersion.current) setAllocationLoading(false);
    }
  }, [client, currency, handleFailure, session]);

  useEffect(() => {
    if (allocOpen) {
      setAllocationEntries([]);
      setAllocationMore(false);
      void loadAllocationEntries();
    }
    return () => { ++allocationVersion.current; };
  }, [allocOpen, loadAllocationEntries]);

  const submitEntry = async () => {
    try {
      const v = await entryForm.validateFields();
      setSaving(true);
      setError(null);
      const payload = {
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
      };
      await execute("entry", payload, commandId => client.postCompanyAccountingEntry(session, { ...payload, commandId }));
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
      const payload = {
        currency,
        kind: v.kind,
        name: v.name.trim(),
        phone: v.phone?.trim() || "",
        notes: v.notes || "",
      };
      await execute("party", payload, commandId => client.createCompanyAccountingParty(session, { ...payload, commandId }));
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
      const payload = {
        name: v.name.trim(),
        kind: v.kind,
        currency,
        openingBalanceMinor: Number(v.openingBalanceMinor || 0),
        openingBalanceKnown: Boolean(v.openingBalanceKnown),
      };
      await execute("cashbox", payload, commandId => client.createCompanyAccountingCashbox(session, { ...payload, commandId }));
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
      const payload = {
        currency,
        reason: "تصحيح يدوي مرتبط",
      };
      await execute(`reverse_${entry.id}`, payload, commandId => client.reverseCompanyAccountingEntry(session, entry.id, { ...payload, commandId }));
      await load();
    } catch (err) {
      handleFailure(err, "تعذر عكس القيد — تأكد من عدم وجود تخصيصات نشطة.");
    }
  };

  const submitAllocation = async () => {
    try {
      const v = await allocForm.validateFields();
      setSaving(true);
      const payload = {
        currency,
        invoiceEntryId: Number(v.invoiceEntryId),
        paymentEntryId: Number(v.paymentEntryId),
        amountMinor: Number(v.amountMinor),
        note: v.note || "",
      };
      await execute("allocate", payload, commandId => client.allocateCompanyAccountingEntry(session, { ...payload, commandId }));
      setAllocOpen(false);
      allocForm.resetFields();
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر تخصيص الدفعة.");
    } finally {
      setSaving(false);
    }
  };

  const releaseAllocation = async (id: number) => {
    setError(null);
    try {
      const payload = {
        currency,
        reason: "إعادة تخصيص",
      };
      await execute(`release_${id}`, payload, commandId => client.releaseCompanyAccountingAllocation(session, id, { ...payload, commandId }));
      await load();
    } catch (err) {
      handleFailure(err, "تعذر فك التخصيص.");
    }
  };

  const submitReceiptLink = async () => {
    if (!receiptTarget) return;
    try {
      const v = await receiptForm.validateFields();
      setSaving(true);
      const payload = {
        currency,
        inventoryReceiptRef: v.inventoryReceiptRef.trim(),
        receivedNote: v.receivedNote || "",
        linkedAmountMinor: v.linkedAmountMinor ? Number(v.linkedAmountMinor) : undefined,
      };
      await execute(`receipt_${receiptTarget.id}`, payload, commandId => client.linkCompanyAccountingReceipt(session, receiptTarget.id, { ...payload, commandId }));
      setReceiptTarget(null);
      receiptForm.resetFields();
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر ربط استلام المخزون.");
    } finally {
      setSaving(false);
    }
  };

  const totals = summary?.totalsByCurrency ?? [];

  return (
    <Space direction="vertical" size="middle" style={{ width: "100%" }}>
      {pendingCommands.map((command) => (
        <Alert
          key={command.key}
          type="warning"
          showIcon
          message={`محاولة مالية غير مؤكدة · ${command.operation}`}
          description="أعد إرسال البيانات نفسها لاستعادة نتيجة المحاولة. راجع السجل قبل إغلاقها يدويًا."
          action={
            <Button size="small" onClick={() => Modal.confirm({
              title: "إغلاق المحاولة بعد مراجعة السجل؟",
              content: "قد يكون القيد قد سُجل بالفعل. تأكد من النتيجة في السجل قبل السماح بمحاولة جديدة.",
              okText: "راجعت السجل، أغلق المحاولة",
              cancelText: "إلغاء",
              onOk: async () => {
                const ports = browserAccountingPorts();
                await clearAccountingCommand(command.key, command.id, ports.storage, ports.lock);
                setCommandRevision(n => n + 1);
              },
            })}>
              مراجعة وإغلاق
            </Button>
          }
        />
      ))}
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
            <Button onClick={() => setAllocOpen(true)}>تخصيص دفعة</Button>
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
              render: (_, r) => (
                <Space size={4} wrap>
                  {r.reversedByEntryId ? (
                    <Tag color="warning">معكوس #{r.reversedByEntryId}</Tag>
                  ) : r.entryKind === "reversal" ? (
                    <Tag color="processing">عكس #{r.reversesEntryId}</Tag>
                  ) : (
                    <Tag color="success">مرحل</Tag>
                  )}
                  {r.allocatedMinor > 0 ? (
                    <Tag color="processing">مخصص {formatMoney(r.allocatedMinor, r.currency)}</Tag>
                  ) : null}
                  {r.receiptLinkCount > 0 ? (
                    <Tag color="default">استلام ({r.receiptLinkCount})</Tag>
                  ) : null}
                </Space>
              ),
            },
            {
              title: "إجراء",
              render: (_, r) => (
                <Space size={4} wrap>
                  {r.entryKind === "supplier_bill" && !r.reversedByEntryId ? (
                    <Button
                      size="small"
                      onClick={() => {
                        receiptForm.resetFields();
                        setReceiptTarget(r);
                      }}
                    >
                      ربط استلام
                    </Button>
                  ) : null}
                  {r.entryKind !== "reversal" && !r.reversedByEntryId ? (
                    <Button size="small" danger onClick={() => void reverseEntry(r)}>
                      عكس القيد
                    </Button>
                  ) : null}
                </Space>
              ),
            },
          ]}
        />
        {entriesMore ? (
          <Button loading={entriesLoadingMore} onClick={() => void loadMoreEntries()}>
            تحميل قيود إضافية
          </Button>
        ) : null}
      </Card>

      <Card title={`التخصيصات النشطة (${allocations.filter((a) => !a.releasedAt).length})`}>
        <Table<AccountingAllocation>
          rowKey="id"
          dataSource={allocations.filter((a) => !a.releasedAt)}
          pagination={false}
          locale={{ emptyText: <Empty description="لا توجد تخصيصات نشطة" /> }}
          columns={[
            { title: "الفاتورة", dataIndex: "invoiceEntryId", render: (v: number) => `#${v}` },
            { title: "الدفعة / السلفة", dataIndex: "paymentEntryId", render: (v: number) => `#${v}` },
            { title: "المبلغ", render: (_, a) => formatMoney(a.amountMinor, a.currency) },
            { title: "ملاحظة", dataIndex: "note", render: (v: string) => v || "—" },
            {
              title: "إجراء",
              render: (_, a) => (
                <Button size="small" onClick={() => void releaseAllocation(a.id)}>
                  فك التخصيص
                </Button>
              ),
            },
          ]}
        />
      </Card>

      <Modal
        title="تخصيص دفعة على فاتورة (دون حركة نقد ثانية)"
        open={allocOpen}
        onCancel={() => setAllocOpen(false)}
        onOk={() => void submitAllocation()}
        confirmLoading={saving}
        okText="تخصيص"
        cancelText="إلغاء"
      >
        <Form form={allocForm} layout="vertical">
          <Form.Item name="invoiceEntryId" label="الفاتورة / استحقاق الأجر" rules={[{ required: true }]}>
            <Select
              options={allocationEntries
                .filter((e) => !e.reversedByEntryId && (e.entryKind === "sale_invoice" || e.entryKind === "supplier_bill" || e.entryKind === "wage_accrual"))
                .map((e) => ({
                  value: e.id,
                  label: `#${e.id} ${ENTRY_LABELS[e.entryKind]} — ${formatMoney(e.amountMinor - e.allocatedMinor, e.currency)} متاح`,
                }))}
            />
          </Form.Item>
          <Form.Item name="paymentEntryId" label="الدفعة / القبض / السلفة" rules={[{ required: true }]}>
            <Select
              options={allocationEntries
                .filter((e) => !e.reversedByEntryId && (e.entryKind === "receipt" || e.entryKind === "payment" || e.entryKind === "advance" || e.entryKind === "wage_payment"))
                .map((e) => ({
                  value: e.id,
                  label: `#${e.id} ${ENTRY_LABELS[e.entryKind]} — ${formatMoney(e.amountMinor - e.allocatedMinor, e.currency)} متاح`,
                }))}
            />
          </Form.Item>
          {allocationMore ? (
            <Button loading={allocationLoading} onClick={() => void loadAllocationEntries(allocationEntries.length)}>
              تحميل قيود إضافية للتخصيص
            </Button>
          ) : allocationLoading ? <Typography.Text>جارٍ تحميل القيود…</Typography.Text> : null}
          <Form.Item name="amountMinor" label={`المبلغ المخصص (${currency})`} rules={[{ required: true }]}>
            <InputNumber min={1} style={{ width: "100%" }} />
          </Form.Item>
          <Form.Item name="note" label="ملاحظة">
            <Input maxLength={300} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title={receiptTarget ? `ربط استلام مخزون بفاتورة #${receiptTarget.id}` : "ربط استلام مخزون"}
        open={Boolean(receiptTarget)}
        onCancel={() => setReceiptTarget(null)}
        onOk={() => void submitReceiptLink()}
        confirmLoading={saving}
        okText="ربط"
        cancelText="إلغاء"
      >
        <Form form={receiptForm} layout="vertical">
          <Form.Item name="inventoryReceiptRef" label="مرجع استلام المخزون" rules={[{ required: true }]}>
            <Input dir="ltr" placeholder="GRN-2026-001" maxLength={120} />
          </Form.Item>
          <Form.Item name="linkedAmountMinor" label={`المبلغ المرتبط (اختياري — ${currency})`}>
            <InputNumber min={1} style={{ width: "100%" }} />
          </Form.Item>
          <Form.Item name="receivedNote" label="ملاحظة الاستلام">
            <Input.TextArea rows={2} maxLength={300} />
          </Form.Item>
        </Form>
      </Modal>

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

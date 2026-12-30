import { formatProductDateTime } from "@bthwani/ui/shared/product-date-time";
import {
  formatMoney,
  ServiceError,
  type AccountingPeriod,
  type PeriodAdjustment,
  type PostPeriodAdjustmentInput,
  type productClient,
  type Session,
  validLockAccountingPeriodInput,
  validPostPeriodAdjustmentInput,
} from "@bthwani/api-client";
import { Alert, Button, Card, Input, Popconfirm, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import { useCallback, useEffect, useRef, useState } from "react";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

type OperatorClient = ReturnType<typeof productClient>;

interface Props {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

function monthWindow(periodKey: string): { startsAt: string; endsAt: string } | null {
  if (!/^[0-9]{4}-(0[1-9]|1[0-2])$/.test(periodKey)) return null;
  const [yStr, mStr] = periodKey.split("-");
  const y = Number(yStr);
  const m = Number(mStr);
  const startsAt = new Date(Date.UTC(y, m - 1, 1, 0, 0, 0)).toISOString();
  const endsAt = new Date(Date.UTC(y, m, 1, 0, 0, 0)).toISOString();
  return { startsAt, endsAt };
}

function adjustmentCheckpoint(client: OperatorClient, session: Session): string | null {
  const scope = client.context(session);
  return typeof scope === "string" && /^[a-f0-9]{64}$/.test(scope) ? `bthwani.accounting.adjustment.${scope}` : null;
}

async function clearAdjustmentCheckpoint(key: string, request: string): Promise<void> {
  if (!navigator.locks) return;
  await navigator.locks.request(key, () => {
    const raw = localStorage.getItem(key);
    if (!raw) return;
    const saved: unknown = JSON.parse(raw);
    if (validPostPeriodAdjustmentInput(saved) && saved.requestId === request) localStorage.removeItem(key);
  });
}

function requestId(): string {
  return crypto.randomUUID();
}

export function AccountingPeriodsPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: Props) {
  const [periods, setPeriods] = useState<AccountingPeriod[]>([]);
  const [adjustments, setAdjustments] = useState<PeriodAdjustment[]>([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<{ type: "success" | "error" | "warning"; text: string } | null>(null);

  const [periodKey, setPeriodKey] = useState("");
  const [lockNote, setLockNote] = useState("");

  const [origEntryId, setOrigEntryId] = useState("");
  const [debitAccountId, setDebitAccountId] = useState("");
  const [creditAccountId, setCreditAccountId] = useState("");
  const [amountMinor, setAmountMinor] = useState("");
  const [adjReason, setAdjReason] = useState("");
  const [pendingAdjustment, setPendingAdjustment] = useState<PostPeriodAdjustmentInput | null>(null);
  const adjusting = useRef(false);
  const { capture } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);

  useEffect(() => {
    adjusting.current = false;
    setBusy(false);
    setPendingAdjustment(null);
    setOrigEntryId("");
    setDebitAccountId("");
    setCreditAccountId("");
    setAmountMinor("");
    setAdjReason("");
    try {
      const key = adjustmentCheckpoint(client, session);
      if (!key) return;
      const raw = localStorage.getItem(key);
      if (!raw) return;
      const saved: unknown = JSON.parse(raw);
      if (!validPostPeriodAdjustmentInput(saved)) throw new Error("Invalid adjustment checkpoint");
      setPendingAdjustment(saved);
      setOrigEntryId(String(saved.originalEntryId));
      setDebitAccountId(String(saved.debitAccountId));
      setCreditAccountId(String(saved.creditAccountId));
      setAmountMinor(String(saved.amountMinor));
      setAdjReason(saved.reason);
      setNotice({ type: "warning", text: "توجد تسوية لم تتأكد نتيجتها. أعد التحقق منها قبل ترحيل تسوية أخرى." });
    } catch {
      setNotice({ type: "error", text: "تعذر استعادة بيانات التسوية المعلقة." });
    }
  }, [client, session]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [p, a] = await Promise.all([
        client.operatorAccountingPeriods(session),
        client.operatorPeriodAdjustments(session),
      ]);
      setPeriods(p);
      setAdjustments(a);
    } catch (err) {
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          onUnauthorized();
          return;
        }
        if (err.status === 403) {
          onForbidden();
          return;
        }
      }
      setNotice({ type: "error", text: "تعذّر تحميل الفترات المحاسبية أو قيود التسوية." });
    } finally {
      setLoading(false);
    }
  }, [client, session, onUnauthorized, onForbidden]);

  useEffect(() => {
    void load();
  }, [load]);

  async function handleLock() {
    const win = monthWindow(periodKey.trim());
    const note = lockNote.trim();
    if (!win || !note) {
      setNotice({ type: "warning", text: "أدخل شهرًا بصيغة YYYY-MM وملاحظة إقفال واضحة." });
      return;
    }
    const body = {
      requestId: requestId(),
      periodKey: periodKey.trim(),
      startsAt: win.startsAt,
      endsAt: win.endsAt,
      lockNote: note,
    };
    if (!validLockAccountingPeriodInput(body)) {
      setNotice({ type: "warning", text: "بيانات قفل الفترة غير صالحة." });
      return;
    }
    setBusy(true);
    setNotice(null);
    try {
      await client.lockOperatorAccountingPeriod(session, body);
      setPeriodKey("");
      setLockNote("");
      setNotice({ type: "success", text: `تم قفل الفترة المحاسبية ${body.periodKey} نهائيًا.` });
      await load();
    } catch (err) {
      setNotice({
        type: "error",
        text:
          err instanceof ServiceError && err.status === 409
            ? "الفترة مقفلة مسبقًا أو متداخلة مع فترة مغلقة."
            : err instanceof ServiceError && err.status === 400
              ? "لا يمكن قفل فترة جارية أو مستقبلية أو بيانات غير صالحة."
              : "تعذّر قفل الفترة المحاسبية.",
      });
    } finally {
      setBusy(false);
    }
  }

  async function handleAdjust() {
    if (adjusting.current) return;
    const current = capture();
    const body = pendingAdjustment ?? {
      requestId: requestId(),
      originalEntryId: Number(origEntryId.trim()),
      debitAccountId: Number(debitAccountId.trim()),
      creditAccountId: Number(creditAccountId.trim()),
      amountMinor: Number(amountMinor.trim()),
      reason: adjReason.trim(),
    };
    if (!validPostPeriodAdjustmentInput(body)) {
      setNotice({ type: "warning", text: "تحقق من أرقام القيود والحسابات المختلفة والمبلغ والسبب." });
      return;
    }
    const key = adjustmentCheckpoint(client, session);
    if (!key || !navigator.locks) {
      setNotice({ type: "error", text: "تعذر تأمين استعادة التسوية. لم يتم الترحيل." });
      return;
    }
    adjusting.current = true;
    let submission: PostPeriodAdjustmentInput;
    try {
      submission = await navigator.locks.request(key, () => {
        const raw = localStorage.getItem(key);
        if (raw) {
          const saved: unknown = JSON.parse(raw);
          if (!validPostPeriodAdjustmentInput(saved)) throw new Error("Invalid adjustment checkpoint");
          return saved;
        }
        localStorage.setItem(key, JSON.stringify(body));
        return body;
      });
      if (!current()) return;
      setPendingAdjustment(submission);
      setOrigEntryId(String(submission.originalEntryId));
      setDebitAccountId(String(submission.debitAccountId));
      setCreditAccountId(String(submission.creditAccountId));
      setAmountMinor(String(submission.amountMinor));
      setAdjReason(submission.reason);
      if (submission.requestId !== body.requestId) {
        setNotice({ type: "warning", text: "توجد تسوية معلقة لهذا الحساب. تحقق من بياناتها وأعد المحاولة." });
        adjusting.current = false;
        return;
      }
    } catch {
      if (current()) {
        adjusting.current = false;
        setNotice({ type: "error", text: "تعذر حفظ بيانات استعادة التسوية. لم يتم الترحيل." });
      }
      return;
    }
    setBusy(true);
    setNotice(null);
    try {
      await client.postOperatorPeriodAdjustment(session, submission);
      await clearAdjustmentCheckpoint(key, submission.requestId);
      if (!current()) return;
      setPendingAdjustment(null);
      setOrigEntryId("");
      setDebitAccountId("");
      setCreditAccountId("");
      setAmountMinor("");
      setAdjReason("");
      setNotice({ type: "success", text: "تم ترحيل قيد التسوية في الفترة المفتوحة." });
      await load();
    } catch (err) {
      if (!current()) return;
      if (err instanceof ServiceError && [400, 404, 409, 422].includes(err.status)) {
        await clearAdjustmentCheckpoint(key, submission.requestId);
        if (!current()) return;
        setPendingAdjustment(null);
      }
      setNotice({
        type: "error",
        text:
          err instanceof ServiceError && err.status === 409
            ? "تأكد أن القيد الأصلي داخل فترة مغلقة، وأن العملة متطابقة، والرصيد كافٍ."
            : err instanceof ServiceError && err.status === 404
              ? "القيد الأصلي أو أحد الحسابات غير موجود."
              : "تعذّر ترحيل قيد التسوية.",
      });
    } finally {
      if (current()) {
        adjusting.current = false;
        setBusy(false);
      }
    }
  }

  const periodColumns: ColumnsType<AccountingPeriod> = [
    { title: "الفترة", dataIndex: "periodKey", key: "periodKey", render: (v: string) => <Tag color="processing">{v}</Tag> },
    { title: "من", dataIndex: "startsAt", key: "startsAt", render: (v: string) => formatProductDateTime(v) },
    { title: "إلى", dataIndex: "endsAt", key: "endsAt", render: (v: string) => formatProductDateTime(v) },
    { title: "المُغلق", dataIndex: "lockedBy", key: "lockedBy" },
    { title: "تاريخ القفل", dataIndex: "lockedAt", key: "lockedAt", render: (v: string) => formatProductDateTime(v) },
    { title: "ملاحظة القفل", dataIndex: "lockNote", key: "lockNote" },
  ];

  const adjustmentColumns: ColumnsType<PeriodAdjustment> = [
    { title: "رقم القيد", dataIndex: "entryId", key: "entryId" },
    { title: "القيد الأصلي المغلق", dataIndex: "originalEntryId", key: "originalEntryId" },
    { title: "المدين", dataIndex: "debitAccountId", key: "debitAccountId" },
    { title: "الدائن", dataIndex: "creditAccountId", key: "creditAccountId" },
    {
      title: "المبلغ",
      key: "amount",
      render: (_, r) => formatMoney(r.amountMinor, r.currency),
    },
    { title: "السبب", dataIndex: "reason", key: "reason" },
    { title: "بواسطة", dataIndex: "postedBy", key: "postedBy" },
    { title: "التاريخ", dataIndex: "postedAt", key: "postedAt", render: (v: string) => formatProductDateTime(v) },
  ];

  return (
    <Card
      title="إقفال الفترات المحاسبية وقيود التسوية"
      extra={<Button size="small" onClick={() => void load()} loading={loading}>تحديث</Button>}
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        <Typography.Text type="secondary">
          قفل الفترة يمنع نهائيًا إضافة أو تعديل أو حذف القيود داخلها. تتم التصحيحات فقط بقيد تسوية متوازن في الفترة المفتوحة مرتبط بالقيد الأصلي.
        </Typography.Text>
        {notice ? <Alert type={notice.type} message={notice.text} showIcon closable onClose={() => setNotice(null)} /> : null}
        <Space wrap>
          <Input
            aria-label="الشهر المراد قفله"
            placeholder="YYYY-MM مثل 2026-11"
            value={periodKey}
            onChange={(e) => setPeriodKey(e.target.value)}
            style={{ width: 180 }}
          />
          <Input
            aria-label="ملاحظة قفل الفترة"
            placeholder="ملاحظة القفل"
            value={lockNote}
            onChange={(e) => setLockNote(e.target.value)}
            style={{ width: 260 }}
          />
          <Popconfirm
            title="قفل الفترة المحاسبية نهائيًا؟"
            description="لا يمكن التراجع عن قفل الفترة بعد تنفيذه."
            okText="تأكيد القفل"
            cancelText="إلغاء"
            onConfirm={() => void handleLock()}
          >
            <Button type="primary" danger loading={busy} disabled={!periodKey.trim() || !lockNote.trim()}>
              قفل الفترة
            </Button>
          </Popconfirm>
        </Space>
        <Table<AccountingPeriod>
          rowKey="id"
          columns={periodColumns}
          dataSource={periods}
          loading={loading}
          size="small"
          pagination={{ pageSize: 10, hideOnSinglePage: true, showSizeChanger: false }}
          scroll={{ x: "max-content" }}
          locale={{ emptyText: <Typography.Text type="secondary">لا توجد فترات محاسبية مقفلة بعد.</Typography.Text> }}
        />
        <Typography.Title level={2} style={{ marginBottom: 0 }}>ترحيل قيد تسوية في الفترة المفتوحة</Typography.Title>
        <Space wrap>
          <Input aria-label="رقم القيد الأصلي المغلق" placeholder="القيد الأصلي" value={origEntryId} disabled={!!pendingAdjustment} onChange={(e) => setOrigEntryId(e.target.value)} style={{ width: 130 }} />
          <Input aria-label="رقم حساب المدين" placeholder="حساب المدين" value={debitAccountId} disabled={!!pendingAdjustment} onChange={(e) => setDebitAccountId(e.target.value)} style={{ width: 130 }} />
          <Input aria-label="رقم حساب الدائن" placeholder="حساب الدائن" value={creditAccountId} disabled={!!pendingAdjustment} onChange={(e) => setCreditAccountId(e.target.value)} style={{ width: 130 }} />
          <Input aria-label="مبلغ التسوية بالوحدة الصغرى" placeholder="المبلغ" value={amountMinor} disabled={!!pendingAdjustment} onChange={(e) => setAmountMinor(e.target.value)} style={{ width: 120 }} />
          <Input aria-label="سبب قيد التسوية" placeholder="سبب التسوية" value={adjReason} disabled={!!pendingAdjustment} onChange={(e) => setAdjReason(e.target.value)} style={{ width: 220 }} />
          <Button
            type="primary"
            loading={busy}
            disabled={!pendingAdjustment && (!origEntryId.trim() || !debitAccountId.trim() || !creditAccountId.trim() || !amountMinor.trim() || !adjReason.trim())}
            onClick={() => void handleAdjust()}
          >
            {pendingAdjustment ? "التحقق من التسوية المعلقة" : "ترحيل التسوية"}
          </Button>
        </Space>
        <Table<PeriodAdjustment>
          rowKey="id"
          columns={adjustmentColumns}
          dataSource={adjustments}
          loading={loading}
          size="small"
          pagination={{ pageSize: 10, hideOnSinglePage: true, showSizeChanger: false }}
          scroll={{ x: "max-content" }}
          locale={{ emptyText: <Typography.Text type="secondary">لا توجد قيود تسوية مرحّلة بعد.</Typography.Text> }}
        />
      </Space>
    </Card>
  );
}

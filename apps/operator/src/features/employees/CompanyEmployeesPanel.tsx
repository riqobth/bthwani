import {
  ServiceError,
  formatMoney,
  type AccountingEmployeeWageSummary,
  type Session,
  type WorkforceDocumentKind,
  type WorkforceEmployee,
  type WorkforceEmploymentStatus,
  type productClient,
} from "@bthwani/api-client";
import {
  Alert,
  Button,
  Card,
  Empty,
  Form,
  Input,
  Modal,
  Select,
  Space,
  Table,
  Tag,
  Typography,
} from "antd";
import { useCallback, useEffect, useRef, useState } from "react";
import { companyEmployeeRequest, employeeCommand, type CompanyEmployeeFields } from "./employee-edit";

const STATUS_META: Record<WorkforceEmploymentStatus, { label: string; color: string }> = {
  active: { label: "على رأس العمل", color: "success" },
  on_leave: { label: "في إجازة", color: "warning" },
  ended: { label: "منتهي الخدمة", color: "default" },
};

const DOC_KINDS: { value: WorkforceDocumentKind; label: string }[] = [
  { value: "id_card", label: "هوية" },
  { value: "contract", label: "عقد عمل" },
  { value: "license", label: "رخصة" },
  { value: "certificate", label: "شهادة" },
  { value: "other", label: "أخرى" },
];

const DAYS = ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"];

function newCommandId(): string {
  return crypto.randomUUID();
}

export function CompanyEmployeesPanel({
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
  const [items, setItems] = useState<WorkforceEmployee[]>([]);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [statusFilter, setStatusFilter] = useState<WorkforceEmploymentStatus | undefined>();
  const [query, setQuery] = useState("");
  const [selected, setSelected] = useState<WorkforceEmployee | null>(null);
  const [wageSummary, setWageSummary] = useState<AccountingEmployeeWageSummary | null>(null);
  const [editorOpen, setEditorOpen] = useState(false);
  const [editing, setEditing] = useState<WorkforceEmployee | null>(null);
  const [actionTarget, setActionTarget] = useState<{
    kind: "end" | "shift";
    employee: WorkforceEmployee;
    commandId: string;
  } | null>(null);
  const [saving, setSaving] = useState(false);
  const [editorError, setEditorError] = useState<string | null>(null);
  const [editConflict, setEditConflict] = useState(false);
  const attempt = useRef<ReturnType<typeof employeeCommand> | null>(null);

  const [form] = Form.useForm();
  const [endForm] = Form.useForm();
  const [shiftForm] = Form.useForm();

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
          setError("تعارض في نسخة السجل أو حالة الموظف. حدّث القائمة وحاول مجددًا.");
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
      const page = await client.listCompanyEmployees(session, {
        status: statusFilter,
        q: query.trim() || undefined,
      });
      setItems(page.items);
      setTotal(page.total);
    } catch (err) {
      handleFailure(err, "تعذر تحميل سجل موظفي الشركة.");
    } finally {
      setLoading(false);
    }
  }, [client, handleFailure, query, session, statusFilter]);

  useEffect(() => {
    void load();
  }, [load]);

  const openDetail = useCallback(
    async (id: number) => {
      setError(null);
      setWageSummary(null);
      try {
        const [detail, wages] = await Promise.all([
          client.getCompanyEmployee(session, id),
          client.getCompanyEmployeeWageSummary(session, id, {
            currency: "YER",
            period: new Date().toISOString().slice(0, 7),
          }).catch(() => null),
        ]);
        setSelected(detail);
        setWageSummary(wages);
      } catch (err) {
        handleFailure(err, "تعذر تحميل تفاصيل الموظف.");
      }
    },
    [client, handleFailure, session],
  );

  const openCreate = () => {
    attempt.current = null;
    setEditorError(null);
    setEditConflict(false);
    setEditing(null);
    form.resetFields();
    form.setFieldsValue({
      employmentStatus: "active",
      startDate: new Date().toISOString().slice(0, 10),
    });
    setEditorOpen(true);
  };

  const openEdit = (emp: WorkforceEmployee) => {
    attempt.current = null;
    setEditorError(null);
    setEditConflict(false);
    setEditing(emp);
    form.resetFields();
    form.setFieldsValue({
      fullName: emp.fullName,
      jobTitle: emp.jobTitle,
      department: emp.department,
      phone: emp.phone,
      employmentStatus: emp.employmentStatus === "ended" ? "active" : emp.employmentStatus,
      startDate: emp.startDate,
      notes: emp.notes,
      docTitle: emp.documents[0]?.title ?? "",
      docKind: emp.documents[0]?.kind ?? "id_card",
      docRef: emp.documents[0]?.refCode ?? "",
    });
    setEditorOpen(true);
  };

  const submitEmployee = async () => {
    if (editConflict) return;
    try {
      const values: CompanyEmployeeFields = await form.validateFields();
      setSaving(true);
      setError(null);
      setEditorError(null);
      attempt.current = employeeCommand(attempt.current, values, editing, newCommandId);
      const payload = companyEmployeeRequest(values, editing, attempt.current.commandId);
      const saved = editing
        ? await client.updateCompanyEmployee(session, editing.id, payload)
        : await client.createCompanyEmployee(session, payload);
      attempt.current = null;
      setEditorOpen(false);
      setSelected(saved);
      setWageSummary(null);
      await openDetail(saved.id);
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      if (err instanceof ServiceError && err.status === 409 && editing) {
        setEditConflict(true);
        setEditorError("تغير السجل أو تعارض الطلب. حمّل النسخة الحديثة قبل التعديل مجددًا.");
      } else if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setEditorError("انتهت الجلسة أو لم تعد لديك صلاحية تعديل السجل.");
        handleFailure(err, "تعذر حفظ سجل الموظف.");
      } else {
        setEditorError("تعذر تأكيد الحفظ. أعد المحاولة بالبيانات نفسها للتحقق من النتيجة.");
      }
    } finally {
      setSaving(false);
    }
  };

  const reloadEmployee = async () => {
    if (!editing) return;
    setSaving(true);
    try {
      const latest = await client.getCompanyEmployee(session, editing.id);
      if (latest.employmentStatus === "ended") {
        setEditorOpen(false);
        setSelected(latest);
        setWageSummary(null);
        setError("انتهت خدمة الموظف. عُرضت النسخة الحديثة.");
        await load();
      } else {
        openEdit(latest);
      }
    } catch (err) {
      setEditorError("تعذر تحميل النسخة الحديثة.");
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleFailure(err, "تعذر تحميل النسخة الحديثة.");
      }
    } finally {
      setSaving(false);
    }
  };

  const submitEnd = async () => {
    if (actionTarget?.kind !== "end") return;
    const employee = actionTarget.employee;
    try {
      const values = await endForm.validateFields();
      setSaving(true);
      setError(null);
      const updated = await client.endCompanyEmployee(session, employee.id, {
        commandId: actionTarget.commandId,
        expectedRevision: employee.revision,
        endDate: values.endDate.trim(),
        reason: values.reason?.trim() || "",
      });
      setActionTarget(null);
      setSelected((current) => current?.id === employee.id ? updated : current);
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر إنهاء خدمة الموظف.");
    } finally {
      setSaving(false);
    }
  };

  const submitShift = async () => {
    if (actionTarget?.kind !== "shift") return;
    const employee = actionTarget.employee;
    try {
      const values = await shiftForm.validateFields();
      setSaving(true);
      setError(null);
      await client.createCompanyEmployeeShift(session, employee.id, {
        commandId: actionTarget.commandId,
        dayOfWeek: values.dayOfWeek,
        startTime: values.startTime.trim(),
        endTime: values.endTime.trim(),
        label: values.label?.trim() || "",
        active: true,
      });
      setActionTarget(null);
      shiftForm.resetFields();
      try {
        const refreshed = await client.getCompanyEmployee(session, employee.id);
        setSelected((current) => current?.id === employee.id ? refreshed : current);
      } catch (err) {
        handleFailure(err, "حُفظت المناوبة، وتعذر تحديث تفاصيل الموظف.");
      }
      await load();
    } catch (err) {
      if (err && typeof err === "object" && "errorFields" in err) return;
      handleFailure(err, "تعذر حفظ المناوبة.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <Space direction="vertical" size="middle" style={{ width: "100%" }}>
      <Alert
        type="info"
        showIcon
        message="سجل العمل معزول عن حسابات الدخول والصلاحيات"
        description="إضافة موظف هنا لا تنشئ حساب دخول ولا تمنح صلاحية تشغيل أو مالية أو توزيع. الأجور والدفعات والسلف تُدار من «المالية الداخلية» (#109)."
      />
      {error ? <Alert type="error" showIcon message={error} /> : null}
      <Card
        title={`موظفو الشركة (${total})`}
        extra={
          <Space wrap>
            <Input.Search
              allowClear
              placeholder="بحث بالاسم أو الوظيفة أو القسم"
              style={{ width: 220 }}
              onSearch={(val) => setQuery(val)}
            />
            <Select
              allowClear
              aria-label="تصفية الموظفين حسب الحالة"
              placeholder="الحالة"
              style={{ width: 150 }}
              value={statusFilter}
              onChange={(val) => setStatusFilter(val)}
              options={[
                { value: "active", label: "على رأس العمل" },
                { value: "on_leave", label: "في إجازة" },
                { value: "ended", label: "منتهي الخدمة" },
              ]}
            />
            <Button onClick={() => void load()} loading={loading}>
              تحديث
            </Button>
            <Button type="primary" onClick={openCreate}>
              إضافة موظف
            </Button>
          </Space>
        }
      >
        <Table<WorkforceEmployee>
          rowKey="id"
          loading={loading}
          dataSource={items}
          locale={{ emptyText: <Empty description="لا يوجد موظفون مطابقون" /> }}
          pagination={false}
          columns={[
            { title: "الاسم", dataIndex: "fullName" },
            { title: "المسمى الوظيفي", dataIndex: "jobTitle" },
            { title: "القسم", dataIndex: "department", render: (v: string) => v || "—" },
            { title: "بداية العمل", dataIndex: "startDate" },
            { title: "المناوبات", dataIndex: "shiftCount" },
            {
              title: "الحالة",
              dataIndex: "employmentStatus",
              render: (st: WorkforceEmploymentStatus) => (
                <Tag color={STATUS_META[st].color}>{STATUS_META[st].label}</Tag>
              ),
            },
            {
              title: "إجراءات",
              render: (_, row) => (
                <Space>
                  <Button size="small" onClick={() => void openDetail(row.id)}>
                    التفاصيل
                  </Button>
                  {row.employmentStatus !== "ended" ? (
                    <Button size="small" onClick={() => openEdit(row)}>
                      تعديل
                    </Button>
                  ) : null}
                </Space>
              ),
            },
          ]}
        />
      </Card>

      {selected ? (
        <Card
          title={`بطاقة الموظف: ${selected.fullName}`}
          extra={
            <Space>
              {selected.employmentStatus !== "ended" ? (
                <>
                  <Button
                    onClick={() => {
                      shiftForm.resetFields();
                      shiftForm.setFieldsValue({ dayOfWeek: 0, startTime: "09:00", endTime: "17:00" });
                      setActionTarget({ kind: "shift", employee: selected, commandId: newCommandId() });
                    }}
                  >
                    إضافة مناوبة
                  </Button>
                  <Button
                    danger
                    onClick={() => {
                      endForm.resetFields();
                      endForm.setFieldsValue({ endDate: new Date().toISOString().slice(0, 10) });
                      setActionTarget({ kind: "end", employee: selected, commandId: newCommandId() });
                    }}
                  >
                    إنهاء الخدمة
                  </Button>
                </>
              ) : null}
              <Button onClick={() => setSelected(null)}>إغلاق</Button>
            </Space>
          }
        >
          <Space direction="vertical" size="small" style={{ width: "100%" }}>
            <Typography.Text>
              <strong>الوظيفة:</strong> {selected.jobTitle} | <strong>القسم:</strong>{" "}
              {selected.department || "—"} | <strong>الهاتف:</strong> {selected.phone || "—"}
            </Typography.Text>
            <Typography.Text>
              <strong>الحالة:</strong>{" "}
              <Tag color={STATUS_META[selected.employmentStatus].color}>
                {STATUS_META[selected.employmentStatus].label}
              </Tag>{" "}
              <strong>تاريخ البدء:</strong> {selected.startDate}
              {selected.endDate ? ` | تاريخ الانتهاء: ${selected.endDate}` : ""}
            </Typography.Text>
            {selected.documents.length > 0 ? (
              <div>
                <Typography.Text strong>المستندات:</Typography.Text>{" "}
                {selected.documents.map((doc) => (
                  <Tag key={JSON.stringify(doc)}>
                    {doc.title} ({doc.refCode || "بدون مرجع"})
                  </Tag>
                ))}
              </div>
            ) : null}
            <div>
              <Typography.Text strong>المناوبات ({selected.shifts?.length ?? 0}):</Typography.Text>
              <Space wrap style={{ marginInlineStart: 8 }}>
                {(selected.shifts ?? []).map((s) => (
                  <Tag key={s.id} color={s.active ? "processing" : "default"}>
                    {DAYS[s.dayOfWeek]} {s.startTime}–{s.endTime}
                    {s.label ? ` (${s.label})` : ""}
                    {!s.active ? " [موقوفة]" : ""}
                  </Tag>
                ))}
              </Space>
            </div>
            {wageSummary && wageSummary.byCurrency.length > 0 ? (
              <Alert
                type="success"
                showIcon
                message={`ملخص الأجر والدفعات والسلف (${wageSummary.periodKey ?? "كل الفترات"}) — من «المالية الداخلية» (#109)`}
                description={wageSummary.byCurrency
                  .map(
                    (c) =>
                      `${c.currency}: مستحق ${formatMoney(c.accruedMinor, c.currency)} | مدفوع ${formatMoney(c.paidMinor, c.currency)} | سلف ${formatMoney(c.advancesMinor, c.currency)}`,
                  )
                  .join(" — ")}
              />
            ) : (
              <Alert
                type="info"
                showIcon
                message="لا توجد قيود أجور أو سلف مسجلة لهذا الموظف في الفترة الحالية."
              />
            )}
          </Space>
        </Card>
      ) : null}

      <Modal
        title={editing ? "تعديل سجل موظف الشركة" : "إضافة موظف شركة"}
        open={editorOpen}
        onCancel={() => setEditorOpen(false)}
        onOk={() => void submitEmployee()}
        confirmLoading={saving}
        okButtonProps={{ disabled: editConflict }}
        okText="حفظ"
        cancelText="إلغاء"
      >
        {editorError ? (
          <Alert
            type="warning"
            showIcon
            message={editorError}
            action={editConflict && editing ? (
              <Button size="small" loading={saving} onClick={() => void reloadEmployee()}>
                تحميل النسخة الحديثة وإلغاء المسودة
              </Button>
            ) : undefined}
          />
        ) : null}
        <Form form={form} layout="vertical">
          <Form.Item name="fullName" label="الاسم الكامل" rules={[{ required: true, message: "مطلوب" }]}>
            <Input maxLength={120} />
          </Form.Item>
          <Form.Item name="jobTitle" label="المسمى الوظيفي" rules={[{ required: true, message: "مطلوب" }]}>
            <Input maxLength={120} />
          </Form.Item>
          <Form.Item name="department" label="القسم">
            <Input maxLength={100} />
          </Form.Item>
          <Form.Item name="phone" label="رقم الهاتف (صيغة دولية اختيارية +967...)">
            <Input dir="ltr" placeholder="+967771234567" />
          </Form.Item>
          <Form.Item name="employmentStatus" label="الحالة">
            <Select
              options={[
                { value: "active", label: "على رأس العمل" },
                { value: "on_leave", label: "في إجازة" },
              ]}
            />
          </Form.Item>
          <Form.Item name="startDate" label="تاريخ البدء (YYYY-MM-DD)" rules={[{ required: true, message: "مطلوب" }]}>
            <Input dir="ltr" placeholder="2026-01-15" />
          </Form.Item>
          <Form.Item name="docTitle" label="المستند الأول (اختياري): الاسم">
            <Input maxLength={100} />
          </Form.Item>
          <Form.Item name="docKind" label="نوع المستند">
            <Select options={DOC_KINDS} />
          </Form.Item>
          <Form.Item name="docRef" label="مرجع المستند">
            <Input maxLength={100} />
          </Form.Item>
          <Form.Item name="notes" label="ملاحظات">
            <Input.TextArea rows={2} maxLength={2000} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title={`إنهاء خدمة الموظف (مع حفظ التاريخ) — ${actionTarget?.kind === "end" ? actionTarget.employee.fullName : ""}`}
        open={actionTarget?.kind === "end"}
        onCancel={() => setActionTarget(null)}
        onOk={() => void submitEnd()}
        confirmLoading={saving}
        okText="تأكيد الإنهاء"
        okButtonProps={{ danger: true }}
        cancelText="إلغاء"
      >
        <Form form={endForm} layout="vertical">
          <Form.Item name="endDate" label="تاريخ الانتهاء (YYYY-MM-DD)" rules={[{ required: true, message: "مطلوب" }]}>
            <Input dir="ltr" placeholder="2026-12-31" />
          </Form.Item>
          <Form.Item name="reason" label="السبب">
            <Input.TextArea rows={2} maxLength={500} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title={`إضافة مناوبة عمل — ${actionTarget?.kind === "shift" ? actionTarget.employee.fullName : ""}`}
        open={actionTarget?.kind === "shift"}
        onCancel={() => setActionTarget(null)}
        onOk={() => void submitShift()}
        confirmLoading={saving}
        okText="حفظ المناوبة"
        cancelText="إلغاء"
      >
        <Form form={shiftForm} layout="vertical">
          <Form.Item name="dayOfWeek" label="اليوم" rules={[{ required: true }]}>
            <Select options={DAYS.map((label, value) => ({ value, label }))} />
          </Form.Item>
          <Form.Item name="startTime" label="من الساعة (HH:MM)" rules={[{ required: true }]}>
            <Input dir="ltr" placeholder="09:00" />
          </Form.Item>
          <Form.Item name="endTime" label="إلى الساعة (HH:MM)" rules={[{ required: true }]}>
            <Input dir="ltr" placeholder="17:00" />
          </Form.Item>
          <Form.Item name="label" label="وصف المناوبة (اختياري)">
            <Input maxLength={80} placeholder="صباحي" />
          </Form.Item>
        </Form>
      </Modal>
    </Space>
  );
}

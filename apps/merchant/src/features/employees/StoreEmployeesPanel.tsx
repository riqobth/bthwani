import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  ServiceError,
  type Session,
  type WorkforceEmployee,
  type WorkforceEmploymentStatus,
  type productClient,
} from "@bthwani/api-client";
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Field,
  Row,
  SectionTitle,
  Stack,
  Title,
} from "@bthwani/ui/components";
import { employeeEditRequest, type EmployeeEditFields } from "./employee-edit";
import { merchantRequestId as commandId } from "../../commands/request-id";
import { employeeCreateSlot, type PendingEmployeeCreate } from "./employee-command";

const STATUS_LABELS: Record<WorkforceEmploymentStatus, string> = {
  active: "على رأس العمل",
  on_leave: "في إجازة",
  ended: "منتهي الخدمة",
};

const DAYS = ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"];

export function StoreEmployeesPanel({
  client,
  session,
  storeId,
  disabled = false,
  active = true,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  disabled?: boolean;
  active?: boolean;
}) {
  const [items, setItems] = useState<WorkforceEmployee[]>([]);
  const [selected, setSelected] = useState<WorkforceEmployee | null>(null);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [editFields, setEditFields] = useState<EmployeeEditFields | null>(null);
  const [editConflict, setEditConflict] = useState(false);
  const editAttempt = useRef<{ signature: string; commandId: string } | null>(null);
  const scope = client.context(session);
  const createSlot = useMemo(() => employeeCreateSlot(scope, storeId), [scope, storeId]);
  const [pendingCreate, setPendingCreate] = useState<PendingEmployeeCreate | "unavailable" | null>(null);
  const [reviewPending, setReviewPending] = useState(false);
  const createGeneration = useRef(0);

  useEffect(() => {
    ++createGeneration.current;
    setPendingCreate(createSlot ? createSlot.read() : "unavailable");
    setReviewPending(false);
    setBusy(false);
    setSelected(null);
    setEditFields(null);
    setFullName("");
    setJobTitle("");
    setDepartment("");
    setPhone("");
    return () => { ++createGeneration.current; };
  }, [createSlot]);

  const [fullName, setFullName] = useState("");
  const [jobTitle, setJobTitle] = useState("");
  const [department, setDepartment] = useState("");
  const [phone, setPhone] = useState("");
  const [startDate, setStartDate] = useState(() => new Date().toISOString().slice(0, 10));

  const [shiftDay, setShiftDay] = useState("0");
  const [shiftStart, setShiftStart] = useState("09:00");
  const [shiftEnd, setShiftEnd] = useState("17:00");
  const [shiftLabel, setShiftLabel] = useState("");

  const [endDate, setEndDate] = useState(() => new Date().toISOString().slice(0, 10));
  const [endReason, setEndReason] = useState("");

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const page = await client.listStoreEmployees(session, storeId);
      setItems(page.items);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 403) {
        setError("ليس لديك صلاحية لإدارة سجل موظفي هذا المتجر.");
      } else {
        setError("تعذر تحميل سجل موظفي المتجر.");
      }
    } finally {
      setLoading(false);
    }
  }, [client, session, storeId]);

  useEffect(() => {
    if (active) void load();
  }, [active, load]);

  const createEmployee = async (retry?: PendingEmployeeCreate) => {
    if (!createSlot || !scope) return;
    const saved = createSlot.read();
    if (retry ? !saved || saved === "unavailable" || saved.body.commandId !== retry.body.commandId : saved !== null) return;
    if (!retry && (!fullName.trim() || !jobTitle.trim() || !startDate.trim())) {
      setError("أكمل الاسم والمسمى الوظيفي وتاريخ البدء.");
      return;
    }
    setBusy(true);
    setError(null);
    setMessage(null);
    const generation = createGeneration.current;
    try {
      const pending: PendingEmployeeCreate = retry ?? { scope, storeId, body: {
        commandId: commandId(),
        fullName: fullName.trim(),
        jobTitle: jobTitle.trim(),
        department: department.trim(),
        phone: phone.trim(),
        employmentStatus: "active",
        startDate: startDate.trim(),
        notes: "",
        documents: [],
      }};
      if (!retry && !createSlot.write(pending)) throw new Error("checkpoint unavailable");
      setPendingCreate(pending);
      const result = await client.createStoreEmployee(session, storeId, pending.body);
      createSlot.remove(pending.body.commandId);
      if (generation !== createGeneration.current) return;
      setPendingCreate(createSlot.read());
      setReviewPending(false);
      setFullName("");
      setJobTitle("");
      setDepartment("");
      setPhone("");
      setSelected(result);
      setMessage("تم حفظ سجل الموظف دون إنشاء حساب دخول أو منح صلاحيات.");
      await load();
    } catch (err) {
      if (generation !== createGeneration.current) return;
      if (err instanceof ServiceError && err.status === 409) {
        setError("تعارض في البيانات. حدّث القائمة وحاول مجددًا.");
      } else {
        setError("تعذر تأكيد الإضافة. أعد المحاولة المعلقة للتحقق من النتيجة.");
      }
    } finally {
      if (generation === createGeneration.current) setBusy(false);
    }
  };

  const openDetail = async (id: number) => {
    setError(null);
    try {
      const detail = await client.getStoreEmployee(session, storeId, id);
      setSelected(detail);
      setEditFields(null);
      setEditConflict(false);
      editAttempt.current = null;
    } catch {
      setError("تعذر تحميل تفاصيل الموظف.");
    }
  };

  const startEdit = () => {
    if (!selected || selected.employmentStatus === "ended") return;
    setEditFields({
      fullName: selected.fullName,
      jobTitle: selected.jobTitle,
      department: selected.department,
      phone: selected.phone,
      startDate: selected.startDate,
      notes: selected.notes,
      employmentStatus: selected.employmentStatus,
    });
    setEditConflict(false);
    editAttempt.current = null;
    setError(null);
    setMessage(null);
  };

  const saveEdit = async () => {
    if (!selected || !editFields || editConflict) return;
    if (!editFields.fullName.trim() || !editFields.jobTitle.trim() || !editFields.startDate.trim()) {
      setError("أكمل الاسم والمسمى الوظيفي وتاريخ البدء.");
      return;
    }
    const signature = JSON.stringify([selected.id, employeeEditRequest(selected, editFields, "")]);
    if (editAttempt.current?.signature !== signature) {
      editAttempt.current = { signature, commandId: commandId() };
    }
    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      const updated = await client.updateStoreEmployee(
        session, storeId, selected.id,
        employeeEditRequest(selected, editFields, editAttempt.current.commandId),
      );
      setSelected(updated);
      setEditFields(null);
      editAttempt.current = null;
      setMessage("تم تحديث سجل الموظف.");
      await load();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setEditConflict(true);
        setError("تغير السجل منذ فتحه. حمّل النسخة الحديثة قبل التعديل مجددًا.");
      } else if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setError("انتهت الجلسة أو لم تعد لديك صلاحية تعديل هذا السجل.");
      } else {
        setError("تعذر تأكيد الحفظ. أعد المحاولة بالبيانات نفسها للتحقق من النتيجة.");
      }
    } finally {
      setBusy(false);
    }
  };

  const addShift = async () => {
    if (!selected) return;
    setBusy(true);
    setError(null);
    try {
      await client.createStoreEmployeeShift(session, storeId, selected.id, {
        commandId: commandId(),
        dayOfWeek: Number(shiftDay) || 0,
        startTime: shiftStart.trim(),
        endTime: shiftEnd.trim(),
        label: shiftLabel.trim(),
        active: true,
      });
      setShiftLabel("");
      await openDetail(selected.id);
      await load();
    } catch {
      setError("تعذر إضافة المناوبة. تأكد من صيغة الوقت HH:MM.");
    } finally {
      setBusy(false);
    }
  };

  const endEmployment = async () => {
    if (!selected) return;
    setBusy(true);
    setError(null);
    try {
      const updated = await client.endStoreEmployee(session, storeId, selected.id, {
        commandId: commandId(),
        expectedRevision: selected.revision,
        endDate: endDate.trim(),
        reason: endReason.trim(),
      });
      setSelected(updated);
      setEndReason("");
      setMessage("تم إنهاء الخدمة مع حفظ السجل والمناوبات السابقة.");
      await load();
    } catch {
      setError("تعذر إنهاء الخدمة.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <Stack gap="md" testID="store-employees-panel">
      <SectionTitle>سجل عمل موظفي المتجر</SectionTitle>
      <Banner tone="info">
        منفصل عن صلاحيات الدخول والتطبيق: إضافة موظف هنا توثّق الوظيفة والمناوبات فقط، ولا تنشئ حسابًا أو تمنح صلاحية الطلبات أو المنتجات أو المالية.
      </Banner>
      {error ? <Banner tone="danger" role="alert">{error}</Banner> : null}
      {message ? <Banner tone="success" role="status">{message}</Banner> : null}
      {pendingCreate === "unavailable" ? <Banner tone="danger">تعذر قراءة محاولة الإضافة المحفوظة.</Banner> : null}
      {pendingCreate && pendingCreate !== "unavailable" ? (
        <Card>
          <Stack gap="sm">
            <Body>إضافة غير مؤكدة للموظف {pendingCreate.body.fullName}. أعد المحاولة بالبيانات نفسها للتحقق.</Body>
            <Button disabled={disabled || busy} onPress={() => void createEmployee(pendingCreate)}>إعادة المحاولة</Button>
            {reviewPending ? (
              <>
                <Body>راجع سجل الموظفين أولًا. قد تكون الإضافة قد نجحت بالفعل.</Body>
                <Button variant="secondary" disabled={busy} onPress={() => {
                  createSlot?.remove(pendingCreate.body.commandId);
                  setPendingCreate(createSlot?.read() ?? null);
                  setReviewPending(false);
                }}>راجعت السجل، أغلق المحاولة</Button>
              </>
            ) : <Button variant="secondary" disabled={busy} onPress={() => setReviewPending(true)}>مراجعة وإغلاق</Button>}
          </Stack>
        </Card>
      ) : null}

      <Card>
        <Stack gap="sm">
          <Title>إضافة موظف جديد</Title>
          <Field label="الاسم الكامل" value={fullName} onChangeText={setFullName} />
          <Field label="المسمى الوظيفي" value={jobTitle} onChangeText={setJobTitle} />
          <Field label="القسم (اختياري)" value={department} onChangeText={setDepartment} />
          <Field label="الهاتف (اختياري +967...)" value={phone} onChangeText={setPhone} />
          <Field label="تاريخ البدء (YYYY-MM-DD)" value={startDate} onChangeText={setStartDate} />
          <Button disabled={disabled || busy || !!editFields || !!pendingCreate || !createSlot} onPress={() => void createEmployee()}>
            {busy ? "جارٍ الحفظ..." : "حفظ سجل الموظف"}
          </Button>
        </Stack>
      </Card>

      <Card>
        <Stack gap="sm">
          <Row justifyContent="space-between" alignItems="center">
            <Title>القائمة ({items.length})</Title>
            <Button variant="secondary" disabled={loading} onPress={() => void load()}>
              {loading ? "جارٍ التحديث..." : "تحديث"}
            </Button>
          </Row>
          {items.length === 0 ? (
            <Body color="muted">لا يوجد موظفون مسجلون لهذا المتجر بعد.</Body>
          ) : (
            items.map((emp) => (
              <Card key={emp.id}>
                <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
                  <Stack gap="xs">
                    <Title>{emp.fullName}</Title>
                    <Body color="muted">
                      {emp.jobTitle}
                      {emp.department ? ` • ${emp.department}` : ""} • بدء: {emp.startDate}
                    </Body>
                  </Stack>
                  <Row gap="sm" alignItems="center">
                    <Badge tone={emp.employmentStatus === "active" ? "success" : "neutral"}>
                      {STATUS_LABELS[emp.employmentStatus]}
                    </Badge>
                    <Button variant="secondary" disabled={busy || !!editFields} onPress={() => void openDetail(emp.id)}>
                      التفاصيل
                    </Button>
                  </Row>
                </Row>
              </Card>
            ))
          )}
        </Stack>
      </Card>

      {selected ? (
        <Card>
          <Stack gap="sm">
            <Row justifyContent="space-between" alignItems="center">
              <Title>بطاقة: {selected.fullName}</Title>
              <Button variant="secondary" disabled={busy || !!editFields} onPress={() => setSelected(null)}>
                إغلاق
              </Button>
            </Row>
            <Body>
              {selected.jobTitle} • الحالة: {STATUS_LABELS[selected.employmentStatus]}
              {selected.endDate ? ` • انتهاء: ${selected.endDate}` : ""}
            </Body>
            {selected.employmentStatus !== "ended" && !editFields ? (
              <Button variant="secondary" disabled={disabled || busy} onPress={startEdit}>
                تعديل السجل
              </Button>
            ) : null}
            {editFields ? (
              <Stack gap="sm" testID="store-employee-editor">
                <Title>تعديل بيانات الموظف</Title>
                <Field
                  label="الاسم الكامل"
                  disabled={busy}
                  value={editFields.fullName}
                  onChangeText={(fullName) => setEditFields({ ...editFields, fullName })}
                />
                <Field
                  label="المسمى الوظيفي"
                  disabled={busy}
                  value={editFields.jobTitle}
                  onChangeText={(jobTitle) => setEditFields({ ...editFields, jobTitle })}
                />
                <Field
                  label="القسم"
                  disabled={busy}
                  value={editFields.department}
                  onChangeText={(department) => setEditFields({ ...editFields, department })}
                />
                <Field
                  label="الهاتف (اختياري)"
                  disabled={busy}
                  value={editFields.phone}
                  onChangeText={(phone) => setEditFields({ ...editFields, phone })}
                />
                <Field
                  label="تاريخ البدء (YYYY-MM-DD)"
                  disabled={busy}
                  value={editFields.startDate}
                  onChangeText={(startDate) => setEditFields({ ...editFields, startDate })}
                />
                <Field
                  label="ملاحظات"
                  disabled={busy}
                  value={editFields.notes}
                  onChangeText={(notes) => setEditFields({ ...editFields, notes })}
                />
                <Row gap="sm" flexWrap="wrap">
                  <Button
                    variant={editFields.employmentStatus === "active" ? "primary" : "secondary"}
                    disabled={busy || editConflict}
                    onPress={() => setEditFields({ ...editFields, employmentStatus: "active" })}
                  >
                    على رأس العمل
                  </Button>
                  <Button
                    variant={editFields.employmentStatus === "on_leave" ? "primary" : "secondary"}
                    disabled={busy || editConflict}
                    onPress={() => setEditFields({ ...editFields, employmentStatus: "on_leave" })}
                  >
                    في إجازة
                  </Button>
                </Row>
                <Row gap="sm" flexWrap="wrap">
                  {editConflict ? (
                    <Button disabled={busy} onPress={() => void openDetail(selected.id)}>تحميل النسخة الحديثة وترك التعديل</Button>
                  ) : (
                    <Button disabled={disabled || busy} onPress={() => void saveEdit()}>{busy ? "جارٍ الحفظ..." : "حفظ التعديل"}</Button>
                  )}
                  <Button
                    variant="secondary"
                    disabled={busy}
                    onPress={() => {
                      setEditFields(null);
                      setEditConflict(false);
                      editAttempt.current = null;
                      setError(null);
                    }}
                  >
                    إلغاء التعديل
                  </Button>
                </Row>
              </Stack>
            ) : null}
            <Body color="muted">المناوبات ({selected.shifts?.length ?? 0}):</Body>
            {(selected.shifts ?? []).map((s) => (
              <Body key={s.id}>
                • {DAYS[s.dayOfWeek]} {s.startTime}–{s.endTime}
                {s.label ? ` (${s.label})` : ""}
                {!s.active ? " [موقوفة]" : ""}
              </Body>
            ))}
            {selected.employmentStatus !== "ended" && !editFields ? (
              <>
                <Row gap="sm" flexWrap="wrap">
                  <Field label="اليوم (0=الأحد..6=السبت)" value={shiftDay} onChangeText={setShiftDay} />
                  <Field label="من (HH:MM)" value={shiftStart} onChangeText={setShiftStart} />
                  <Field label="إلى (HH:MM)" value={shiftEnd} onChangeText={setShiftEnd} />
                  <Field label="وصف" value={shiftLabel} onChangeText={setShiftLabel} />
                </Row>
                <Button variant="secondary" disabled={busy} onPress={() => void addShift()}>
                  إضافة مناوبة
                </Button>
                <Row gap="sm" flexWrap="wrap">
                  <Field label="تاريخ الإنهاء" value={endDate} onChangeText={setEndDate} />
                  <Field label="السبب" value={endReason} onChangeText={setEndReason} />
                </Row>
                <Button variant="secondary" disabled={busy} onPress={() => void endEmployment()}>
                  إنهاء الخدمة (حفظ التاريخ)
                </Button>
              </>
            ) : null}
          </Stack>
        </Card>
      ) : null}
    </Stack>
  );
}

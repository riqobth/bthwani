import { RouteMapPreview } from '../geography/RouteMapPreview';
import { useCallback, useEffect, useMemo, useState } from "react";
import { Alert, Button, Card, Checkbox, Empty, Input, Modal, Segmented, Select, Space, Table, Tag, Typography } from "antd";
import type { ColumnsType } from "antd/es/table";
import {
  ServiceError,
  formatMoney,
  parseIntegerInput,
  parcelQuoteTimeInput,
  parcelQuoteTimeInstant,
  formatParcelWeight,
  parcelQuoteTimeLabel,
  parcelReturnAllowed,
  type ParcelExceptionReason,
  type ParcelItemType,
  type ParcelPolicy,
  type ParcelRequest,
  type ParcelSizeClass,
  type ParcelStatus,
  type ResolveOperatorParcelExceptionInput,
  type Session,
  type UpdateOperatorParcelInput,
  type productClient,
} from "@bthwani/api-client";
import { OperatorIcon } from "../../ui/OperatorIcon";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

const statusMeta: Record<ParcelStatus, { label: string; color: string }> = {
  requested: { label: "طلب جديد", color: "warning" },
  quoted: { label: "تم التسعير", color: "processing" },
  accepted: { label: "مقبول", color: "processing" },
  in_transit: { label: "في الطريق", color: "processing" },
  exception: { label: "تعذّر التسليم", color: "error" },
  delivered: { label: "تم التسليم", color: "success" },
  returned: { label: "مرتجع", color: "default" },
  cancelled: { label: "ملغي", color: "default" },
};

const statusOptions: { label: string; value: UpdateOperatorParcelInput["status"] }[] = [
  { label: "تم التسعير", value: "quoted" },
  { label: "ملغي", value: "cancelled" },
];

const itemTypeLabels: Record<ParcelItemType, string> = {
  documents: "مستندات",
  food: "أطعمة",
  electronics: "إلكترونيات",
  clothing: "ملابس",
  other: "أخرى",
};

const sizeClassLabels: Record<ParcelSizeClass, string> = {
  small: "صغير",
  medium: "متوسط",
  large: "كبير",
  oversized: "كبير جدًا",
};


const exceptionReasonLabels: Record<ParcelExceptionReason, string> = {
  recipient_unavailable: "المستلم غير متاح",
  invalid_address: "العنوان غير واضح أو غير صحيح",
  recipient_refused: "رفض المستلم الاستلام",
  damaged: "تلف الغرض",
  other: "سبب آخر",
};

const resolveStatusOptions: { label: string; value: ResolveOperatorParcelExceptionInput["status"] }[] = [
  { label: "تم الإرجاع للمرسل", value: "returned" },
  { label: "إلغاء الطلب", value: "cancelled" },
];

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

export function LogisticsPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<ParcelRequest[]>([]);
  const [policy, setPolicy] = useState<ParcelPolicy | null>(null);
  const [statusFilter, setStatusFilter] = useState<"all" | ParcelStatus>("all");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState<ParcelRequest | null>(null);
  const [nextStatus, setNextStatus] = useState<UpdateOperatorParcelInput["status"]>("quoted");
  const [quoteInput, setQuoteInput] = useState("");
  const [currencyInput, setCurrencyInput] = useState("YER");
  const [noteInput, setNoteInput] = useState("");
  const [expiryInput, setExpiryInput] = useState("");
  const [itemTypeInput, setItemTypeInput] = useState<ParcelItemType | undefined>();
  const [sizeClassInput, setSizeClassInput] = useState<ParcelSizeClass | undefined>();
  const [weightKgInput, setWeightKgInput] = useState("");
  const [fragileInput, setFragileInput] = useState(false);
  const [saving, setSaving] = useState(false);
  const [resolving, setResolving] = useState<ParcelRequest | null>(null);
  const [resolveStatus, setResolveStatus] = useState<ResolveOperatorParcelExceptionInput["status"]>("returned");
  const [resolveNote, setResolveNote] = useState("");
  const [resolveError, setResolveError] = useState<string | null>(null);
  const [resolvingBusy, setResolvingBusy] = useState(false);

  const load = useCallback(async (message: string | null = null) => {
    setLoading(true);
    setError(null);
    try {
      setRows(await client.operatorParcels(session));
      setError(message);
    } catch (err) {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        setRows([]);
        handleScopedError(err);
        if (err.status === 403) setError("لا تتوفر صلاحية عرض طلبات وصل لي لهذا الحساب.");
        return;
      }
      setError("تعذر تحميل طلبات وصل لي.");
    } finally {
      setLoading(false);
    }
  }, [client, session, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    let active = true;
    void client.operatorParcelPolicy(session).then(value => {
      if (active) setPolicy(value);
    }).catch(() => {
      if (active) setPolicy(null);
    });
    return () => { active = false; };
  }, [client, session]);

  function openEdit(row: ParcelRequest) {
    setError(null);
    setEditing(row);
    setNextStatus(row.paymentStatus === "held" ? "cancelled" : "quoted");
    setQuoteInput(row.quoteMinor !== null && row.quoteMinor !== undefined ? String(row.quoteMinor) : "");
    setCurrencyInput(row.quoteCurrency ?? "YER");
    setNoteInput(row.operatorNote ?? "");
    setExpiryInput(parcelQuoteTimeInput(row.quoteExpiresAt));
    setItemTypeInput(row.itemType ?? undefined);
    setSizeClassInput(row.sizeClass ?? undefined);
    setWeightKgInput(row.weightGrams ? String(row.weightGrams / 1000) : "");
    setFragileInput(row.fragile ?? false);
  }

  async function saveUpdate() {
    if (!editing) return;
    const trimmedQuote = nextStatus === "quoted" ? quoteInput.trim() : "";
    const parsedQuote = trimmedQuote ? parseIntegerInput(trimmedQuote, 0, Number.MAX_SAFE_INTEGER) : null;
    if (nextStatus === "quoted" && parsedQuote === null) {
      setError("أدخل قيمة عرض سعر صالحة.");
      return;
    }
    const parsedWeightKg = weightKgInput.trim() ? Number(weightKgInput.trim()) : Number.NaN;
    const parsedWeightGrams = Number.isFinite(parsedWeightKg) ? Math.round(parsedWeightKg * 1000) : 0;
    if (nextStatus === "quoted" && (!itemTypeInput || !sizeClassInput || parsedWeightGrams < 1 || parsedWeightGrams > 500000)) {
      setError("أكمل نوع الغرض وحجمه ووزنه التقريبي قبل إرسال السعر.");
      return;
    }
    const curr = trimmedQuote ? currencyInput.trim().toUpperCase() : null;
    if (trimmedQuote && (!curr || !/^[A-Z]{3}$/.test(curr))) {
      setError("أدخل رمز عملة من 3 أحرف كبيرة مثل YER.");
      return;
    }
    const expiresAt=nextStatus==="quoted"&&expiryInput?parcelQuoteTimeInstant(expiryInput):null;
    if(nextStatus==="quoted"&&expiryInput&&(!expiresAt||Date.parse(expiresAt)<=Date.now())){
      setError("اختر موعد انتهاء لاحقًا بتوقيت اليمن.");
      return;
    }
    setSaving(true);
    setError(null);
    try {
      const updated = await client.updateOperatorParcel(session, editing.id, {
        revision: editing.revision,
        status: nextStatus,
        quoteMinor: parsedQuote,
        quoteCurrency: curr,
        operatorNote: noteInput.trim(),
        ...(expiresAt?{quoteExpiresAt:expiresAt}:{}),
        ...(nextStatus === "quoted" ? {itemType:itemTypeInput,sizeClass:sizeClassInput,weightGrams:parsedWeightGrams,fragile:fragileInput} : {}),
      });
      setRows((prev) => prev.map((r) => (r.id === updated.id ? updated : r)));
      setEditing(null);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 409) {
        setEditing(null);
        await load(
          nextStatus === "quoted"
            ? "تغيّرت بيانات الغرض أو لم تعد إحدى منطقتي الخدمة متاحة للتسعير. تم تحديث القائمة."
            : "تغيّرت بيانات الغرض. تم تحديث القائمة.",
        );
      } else {
        setError(err instanceof ServiceError && err.status === 400
          ? "تحقق من السعر وتصنيف الغرض وفق سياسة وصل لي الحالية."
          : "تعذر تحديث حالة طلب وصل لي.");
      }
    } finally {
      setSaving(false);
    }
  }

  function openResolve(row: ParcelRequest) {
    setResolveError(null);
    setResolving(row);
    setResolveStatus(parcelReturnAllowed(row.exceptionReason, row.parcelPolicyReturnReasons) ? "returned" : "cancelled");
    setResolveNote(row.operatorNote ?? "");
  }

  async function saveResolution() {
    if (!resolving) return;
    setResolvingBusy(true);
    setResolveError(null);
    try {
      const updated = await client.resolveOperatorParcelException(session, resolving.id, {
        revision: resolving.revision,
        status: resolveStatus,
        ...(resolveNote.trim() ? { operatorNote: resolveNote.trim() } : {}),
      });
      setRows((prev) => prev.map((r) => (r.id === updated.id ? updated : r)));
      setResolving(null);
    } catch (err) {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          if (err.status === 403) {
            setResolving(null);
            setError("لا تتوفر صلاحية معالجة استثناءات طلبات وصل لي لهذا الحساب.");
          }
          return;
        }
        if (err.status === 409) {
          setResolving(null);
          await load("تغيّرت بيانات الغرض أو لم يعد في حالة تعذّر التسليم. تم تحديث القائمة.");
          return;
        }
      }
      setResolveError("تعذر إغلاق حالة التعذّر.");
    } finally {
      setResolvingBusy(false);
    }
  }

  const counts = useMemo(() => {
    const out: Record<"all" | ParcelStatus, number> = {
      all: rows.length,
      requested: 0,
      quoted: 0,
      accepted: 0,
      in_transit: 0,
      exception: 0,
      delivered: 0,
      returned: 0,
      cancelled: 0,
    };
    for (const row of rows) out[row.status] += 1;
    return out;
  }, [rows]);

  const visibleRows = useMemo(
    () => (statusFilter === "all" ? rows : rows.filter((row) => row.status === statusFilter)),
    [rows, statusFilter],
  );

  const columns: ColumnsType<ParcelRequest> = [
    {
      title: "الطلب",
      key: "id",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>#{row.id}</Typography.Text>
          <Typography.Text type="secondary">عميل #{row.customerPersonId}</Typography.Text>
        </Space>
      ),
    },
    {
      title: "الوصف والمستلم",
      key: "desc",
      render: (_, row) => (
        <Space orientation="vertical" size={2}>
          <Typography.Text strong>{row.parcelDescription}</Typography.Text>
          <Typography.Text type="secondary">{row.recipientName}</Typography.Text>
          {row.itemType || row.sizeClass || row.weightGrams || row.fragile ? (
            <Space size={4} wrap>
              {row.itemType ? <Tag>{itemTypeLabels[row.itemType]}</Tag> : null}
              {row.sizeClass ? <Tag>{sizeClassLabels[row.sizeClass]}</Tag> : null}
              {row.weightGrams ? <Tag>{formatParcelWeight(row.weightGrams)}</Tag> : null}
              {row.fragile ? <Tag color="warning">قابل للكسر</Tag> : null}
            </Space>
          ) : null}
        </Space>
      ),
    },
    {
      title: "المسار",
      key: "route",
      render: (_, row) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text>{`من: ${row.pickupAddress}`}</Typography.Text>
          {row.pickupAccessNote ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>{`وصول الاستلام: ${row.pickupAccessNote}`}</Typography.Text>
          ) : null}
          {row.pickupLatitude != null && row.pickupLongitude != null ? (
            <Typography.Text type="secondary" style={{ fontSize: 11 }}>{`دبوس الاستلام: ${row.pickupLatitude.toFixed(5)}, ${row.pickupLongitude.toFixed(5)}`}</Typography.Text>
          ) : null}
          <Typography.Text type="secondary">{`إلى: ${row.dropoffAddress}`}</Typography.Text>
          {row.dropoffAccessNote ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>{`وصول التسليم: ${row.dropoffAccessNote}`}</Typography.Text>
          ) : null}
          {row.dropoffLatitude != null && row.dropoffLongitude != null ? (
            <Typography.Text type="secondary" style={{ fontSize: 11 }}>{`دبوس التسليم: ${row.dropoffLatitude.toFixed(5)}, ${row.dropoffLongitude.toFixed(5)}`}</Typography.Text>
          ) : null}
          <RouteMapPreview points={[
            { latitude: row.pickupLatitude, longitude: row.pickupLongitude, label: 'الاستلام' },
            { latitude: row.dropoffLatitude, longitude: row.dropoffLongitude, label: 'الوصول' },
          ]} />
        </Space>
      ),
    },
    {
      title: "عرض السعر",
      key: "quote",
      render: (_, row) => row.quoteMinor !== null && row.quoteMinor !== undefined && row.quoteCurrency
        ? <Space orientation="vertical" size={0}>{formatMoney(row.quoteMinor, row.quoteCurrency)}
          {row.quoteExpiresAt?<Typography.Text type="secondary">ينتهي {parcelQuoteTimeLabel(row.quoteExpiresAt)}</Typography.Text>:null}
          </Space> : "—",
    },
    {
      title: "الكابتن",
      key: "captain",
      render: (_, row) =>
        row.captainPersonId ? (
          <Tag color="processing">{`كابتن #${row.captainPersonId}`}</Tag>
        ) : (
          <Typography.Text type="secondary">غير مسند</Typography.Text>
        ),
    },
    {
      title: "الحالة",
      key: "status",
      render: (_, row) => (
        <Space orientation="vertical" size={2}>
          <Tag color={statusMeta[row.status].color}>{statusMeta[row.status].label}</Tag>
          {row.paymentStatus && row.paymentStatus !== 'unpaid' ? (
            <Tag color={row.paymentStatus === 'settled' ? 'success' : 'default'}>
              {{held:'مدفوع ومحجوز',refunded:'مسترد',settled:'تمت التسوية'}[row.paymentStatus]}
            </Tag>
          ) : null}
          {(row.exceptionCount ?? 0) > 0 && row.exceptionReason ? (
            <Typography.Text type="secondary" style={{ fontSize: 12 }}>
              {`${exceptionReasonLabels[row.exceptionReason]} (${row.exceptionCount})`}
              {row.exceptionNote ? ` — ${row.exceptionNote}` : ""}
            </Typography.Text>
          ) : null}
        </Space>
      ),
    },
    {
      title: "الإجراء",
      key: "action",
      render: (_, row) =>
        row.status === "exception" ? (
          <Button size="small" danger onClick={() => openResolve(row)}>
            إغلاق التعذّر
          </Button>
        ) : (
          <Button size="small" disabled={row.status !== "requested" && row.status !== "quoted"} onClick={() => openEdit(row)}>
            تسعير / تحديث
          </Button>
        ),
    },
  ];

  const filterOptions=[
    { value: "all", label: `الكل (${counts.all})` },
    { value: "requested", label: `جديد (${counts.requested})` },
    { value: "quoted", label: `مسعّر (${counts.quoted})` },
    { value: "accepted", label: `مقبول (${counts.accepted})` },
    { value: "in_transit", label: `في الطريق (${counts.in_transit})` },
    { value: "exception", label: `تعذّر (${counts.exception})` },
    { value: "delivered", label: `مسلّم (${counts.delivered})` },
    { value: "returned", label: `مرتجع (${counts.returned})` },
    { value: "cancelled", label: `ملغي (${counts.cancelled})` },
  ];
  return (
    <Card
      title="طلبات وصل لي"
      extra={
        <Button icon={<OperatorIcon name="refresh" size={16} />} loading={loading} onClick={() => void load()}>
          تحديث الطلبات
        </Button>
      }
    >
      <Space className="operator-logistics-content" orientation="vertical" size="middle" style={{ width: "100%" }}>
        {error&&!editing ? <Alert type="warning" showIcon title={error} /> : null}
        <div className="operator-logistics-status">
          <div className="operator-logistics-segments">
           <Segmented aria-label="تصفية طلبات وصل لي حسب الحالة" value={statusFilter}
            onChange={value=>setStatusFilter(value as "all" | ParcelStatus)} options={filterOptions}/>
          </div>
          <div className="operator-logistics-select">
           <label htmlFor="parcel-status-filter">الحالة</label>
           <Select id="parcel-status-filter" aria-label="تصفية طلبات وصل لي حسب الحالة" value={statusFilter}
            onChange={value=>setStatusFilter(value as "all" | ParcelStatus)} options={filterOptions}/>
          </div>
        </div>
        <Table
          rowKey="id"
          columns={columns}
          dataSource={visibleRows}
          loading={loading}
          scroll={{ x: 840 }}
          pagination={{ pageSize: 10, hideOnSinglePage: true }}
          locale={{ emptyText: <Empty description={statusFilter === "all" ? "لا توجد طلبات وصل لي بعد" : "لا توجد طلبات وصل لي بهذه الحالة"} /> }}
        />
      </Space>
      <Modal
        open={!!editing}
        title={editing ? `تحديث طلب وصل لي #${editing.id}` : "تحديث طلب وصل لي"}
        okText="حفظ التحديث"
        cancelText="إلغاء"
        okButtonProps={{ loading: saving }}
        onCancel={() => setEditing(null)}
        onOk={() => void saveUpdate()}
      >
        <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
          {error?<Alert type="warning" showIcon title={error}/>:null}
          {editing?.paymentStatus === "held" ? <Alert type="info" showIcon title="العرض مدفوع"
            description="يمكن إلغاء الطلب قبل الاستلام وإعادة المبلغ إلى رصيد العميل." /> : null}
          <Select aria-label="حالة طلب وصل لي" style={{ width: "100%" }} value={nextStatus} onChange={setNextStatus}
            options={editing?.paymentStatus === "held" ? statusOptions.filter(option => option.value === "cancelled") : statusOptions} />
          {nextStatus === "quoted" ? <>
            {editing?.parcelPolicyVersion != null ? <Alert type="info" showIcon
              title={`التصنيف المثبت وفق السياسة رقم ${editing.parcelPolicyVersion}`}
              description={`${editing.itemType ? itemTypeLabels[editing.itemType] : 'النوع غير محدد'} · ${editing.sizeClass ? sizeClassLabels[editing.sizeClass] : 'الحجم غير محدد'} · ${editing.weightGrams ? formatParcelWeight(editing.weightGrams) : 'الوزن غير محدد'} · ${editing.fragile ? 'قابل للكسر' : 'غير قابل للكسر'}`} />
              : policy ? <Alert type="info" showIcon title="حدود السياسة التي ستطبق قبل إرسال السعر"
                description={`الأنواع المسموحة: ${policy.allowedItemTypes.map(value=>itemTypeLabels[value]).join('، ')} · الأحجام: ${policy.allowedSizeClasses.map(value=>sizeClassLabels[value]).join('، ')} · الحد ${formatParcelWeight(policy.maxWeightGrams)} · ${policy.allowFragile?'تقبل القابل للكسر':'لا تقبل القابل للكسر'}`} /> : null}
            <Select aria-label="نوع الغرض" placeholder="نوع الغرض" value={itemTypeInput}
              disabled={editing?.parcelPolicyVersion != null}
              onChange={value=>setItemTypeInput(value as ParcelItemType)}
              options={Object.entries(itemTypeLabels).map(([value,label])=>({value,label}))}/>
            <Select aria-label="الحجم التقريبي" placeholder="الحجم التقريبي" value={sizeClassInput}
              disabled={editing?.parcelPolicyVersion != null}
              onChange={value=>setSizeClassInput(value as ParcelSizeClass)}
              options={Object.entries(sizeClassLabels).map(([value,label])=>({value,label}))}/>
            <Input aria-label="الوزن التقريبي بالكيلوجرام" inputMode="decimal" placeholder="الوزن التقريبي بالكيلوجرام"
              disabled={editing?.parcelPolicyVersion != null}
              value={weightKgInput} onChange={e=>setWeightKgInput(e.target.value)}/>
            <Checkbox disabled={editing?.parcelPolicyVersion != null} checked={fragileInput} onChange={e=>setFragileInput(e.target.checked)}>قابل للكسر</Checkbox>
          </> : null}
          <Input aria-label="قيمة عرض السعر بالوحدة الصغرى" disabled={nextStatus !== "quoted"} placeholder="قيمة عرض السعر بالوحدة الصغرى (إلزامي عند التسعير)" value={quoteInput} onChange={(e) => setQuoteInput(e.target.value)} />
          <Input aria-label="عملة العرض" disabled={nextStatus !== "quoted"} placeholder="العملة (مثل YER)" maxLength={3} value={currencyInput} onChange={(e) => setCurrencyInput(e.target.value)} />
          <label htmlFor="parcel-quote-expiry">انتهاء العرض اختياريًا بتوقيت اليمن
            <Input id="parcel-quote-expiry" type="datetime-local" dir="ltr" disabled={nextStatus!=="quoted"} value={expiryInput}
              onChange={e=>setExpiryInput(e.target.value)} />
          </label>
          <Input.TextArea aria-label="ملاحظة تشغيلية للعميل" rows={3} maxLength={240} placeholder="ملاحظة تشغيلية للعميل" value={noteInput} onChange={(e) => setNoteInput(e.target.value)} />
        </Space>
      </Modal>
      <Modal
        open={!!resolving}
        title={resolving ? `إغلاق تعذّر طلب وصل لي #${resolving.id}` : "إغلاق حالة تعذّر التسليم"}
        okText="تأكيد الإغلاق"
        cancelText="إلغاء"
        okButtonProps={{ loading: resolvingBusy }}
        onCancel={() => setResolving(null)}
        onOk={() => void saveResolution()}
      >
        <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
          {resolveError ? <Alert type="warning" showIcon title={resolveError} /> : null}
          {resolving?.exceptionReason ? (
            <Alert
              type="error"
              showIcon
              title={`سبب التعذّر: ${exceptionReasonLabels[resolving.exceptionReason]} (محاولة ${resolving.exceptionCount})`}
              description={resolving.exceptionNote || undefined}
            />
          ) : null}
          <Select aria-label="نتيجة تعذّر التسليم" style={{ width: "100%" }} value={resolveStatus} onChange={setResolveStatus}
            options={resolveStatusOptions.filter(option => option.value !== "returned" ||
              !!resolving && parcelReturnAllowed(resolving.exceptionReason, resolving.parcelPolicyReturnReasons))} />
          {resolving && !parcelReturnAllowed(resolving.exceptionReason, resolving.parcelPolicyReturnReasons) ?
            <Alert type="info" showIcon title="سياسة وصل لي لا تسمح بالإرجاع لهذا السبب." /> : null}
          <Input.TextArea aria-label="ملاحظة تشغيلية اختيارية للعميل" rows={3} maxLength={240} placeholder="ملاحظة تشغيلية اختيارية للعميل" value={resolveNote} onChange={(e) => setResolveNote(e.target.value)} />
        </Space>
      </Modal>
    </Card>
  );
}

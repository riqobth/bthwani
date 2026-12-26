import {
  isNonNilUuid,
  measurementUnit,
  parseIntegerInput,
  validMeasuredPurchaseCommand,
  validMeasurementKind,
  validOfferRevision,
  validSupplierInput,
  type MeasuredPurchaseCommand,
  type MeasuredStockView,
  type MeasurementKind,
  type PurchaseDeliveryRejection,
  type PurchaseOrderProgress,
  type ReplenishmentEvidence,
  type Supplier,
} from "@bthwani/api-client";
import {
  Banner,
  Body,
  Button,
  Field,
  Stack,
} from "@bthwani/ui-expo/components";
import { useEffect, useRef, useState } from "react";
import { PurchaseReceiptHistoryPanel } from "../inventory/PurchaseReceiptHistoryPanel";
import { ReplenishmentPanel } from "../inventory/ReplenishmentPanel";
import { merchantRequestId, supportsMerchantRequestId } from "../request-id";
import type { GTINAccess } from "./GTINLookup";

export type LocalSupplierCommand =
  | {
      action: "supplier";
      kind: MeasurementKind;
      requestId: string;
      name: string;
    }
  | {
      action: "supplier_status";
      kind: MeasurementKind;
      requestId: string;
      supplierId: string;
      revision: string;
      active: boolean;
    };

export function validLocalSupplierCommand(
  v: unknown,
): v is LocalSupplierCommand {
  if (
    !v ||
    typeof v !== "object" ||
    !("action" in v) ||
    !("kind" in v) ||
    !validMeasurementKind(v.kind) ||
    !("requestId" in v) ||
    !isNonNilUuid(v.requestId)
  )
    return false;
  if (v.action === "supplier")
    return (
      Object.keys(v).length === 4 &&
      "name" in v &&
      validSupplierInput({ requestId: v.requestId, name: v.name })
    );
  return (
    v.action === "supplier_status" &&
    Object.keys(v).length === 6 &&
    "supplierId" in v &&
    isNonNilUuid(v.supplierId) &&
    "revision" in v &&
    validOfferRevision(v.revision) &&
    "active" in v &&
    typeof v.active === "boolean"
  );
}

export function measuredPurchaseSummary(
  c: MeasuredPurchaseCommand | LocalSupplierCommand,
  includeId = true,
): string[] {
  const names = {
    create: "إنشاء أمر شراء",
    receive: "استلام من أمر الشراء",
    receive_lot: "استلام دفعة من أمر الشراء",
    cancel: "إلغاء المتبقي",
    reject: "تسجيل رفض تسليم",
    supplier: "إضافة مورد",
    supplier_status: "تغيير حالة المورد",
  };
  const lines = [names[c.action]];
  if (includeId) lines.push(`مرجع العملية · ${c.requestId}`);
  if ("orderId" in c) lines.push(`أمر الشراء · ${c.orderId}`);
  if ("quantity" in c)
    lines.push(`الكمية · ${c.quantity} ${measurementUnit(c.kind)}`);
  if ("supplier" in c) lines.push(`المورد · ${c.supplier}`);
  if (c.action === "supplier") lines.push(`المورد · ${c.name}`);
  if (c.action === "supplier_status")
    lines.push(
      `المورد · ${c.supplierId}`,
      c.active ? "تفعيل المورد" : "تعطيل المورد",
    );
  if ("reference" in c) lines.push(`مرجع التسليم · ${c.reference}`);
  if ("branchId" in c)
    lines.push(c.branchId ? `الفرع · ${c.branchId}` : "الرصيد المركزي");
  if (c.action === "receive_lot")
    lines.push(
      `الدفعة · ${c.lotCode}`,
      `الصلاحية · ${c.expiresOn ?? "دون تاريخ"}`,
    );
  if (c.action === "reject") lines.push(`سبب الرفض · ${c.reason}`);
  return lines;
}

type Mode =
  "create" | "receive" | "reject" | "cancel" | "supplier" | "supplier_status";
export function MeasuredPurchasesPanel({
  access,
  locations,
  revision,
  disabled,
  submit,
}: {
  access: GTINAccess;
  locations: MeasuredStockView["locations"];
  revision: number;
  disabled: boolean;
  submit: (command: MeasuredPurchaseCommand | LocalSupplierCommand) => void;
}) {
  const { storeId, client, session, active } = access;
  const { itemId, stockId, kind, baseUnit: unit } = locations;
  const [orders, setOrders] = useState<PurchaseOrderProgress[] | null>(null);
  const [suppliers, setSuppliers] = useState<Supplier[] | null>(null);
  const [basis, setBasis] = useState<ReplenishmentEvidence | null>(null);
  const [supplierId, setSupplierId] = useState("");
  const [selected, setSelected] = useState("");
  const [mode, setMode] = useState<Mode>("create");
  const [quantity, setQuantity] = useState("");
  const [reference, setReference] = useState("");
  const [reason, setReason] = useState("");
  const [branch, setBranch] = useState("");
  const [lot, setLot] = useState(false);
  const [code, setCode] = useState("");
  const [expiry, setExpiry] = useState("");
  const [supplierName, setSupplierName] = useState("");
  const [statusTarget, setStatusTarget] = useState<Supplier | null>(null);
  const [review, setReview] = useState(false);
  const [message, setMessage] = useState("");
  const [loading, setLoading] = useState(false);
  const [reload, setReload] = useState(0);
  const [orderMore, setOrderMore] = useState(false);
  const [supplierMore, setSupplierMore] = useState(false);
  const [showSuppliers, setShowSuppliers] = useState(false);
  const [rejections, setRejections] = useState<{
    orderId: string;
    rows: PurchaseDeliveryRejection[];
    more: boolean;
  } | null>(null);
  const generation = useRef(0),
    lock = useRef(false);
  const order = orders?.find((p) => p.id === selected);
  const supplier = suppliers?.find((s) => s.id === supplierId && s.active);
  const remaining = order
    ? order.quantity - order.received - order.cancelled
    : 0;
  const units = parseIntegerInput(quantity, 1, 2147483647);
  const branchName = locations.branches.find(
    (b) => b.id === branch && b.enabled,
  )?.name;
  const blocked =
    disabled || loading || !active || !supportsMerchantRequestId();

  useEffect(() => {
    // Refresh after a successful command or an explicit reload.
    void revision;
    void reload;
    const n = ++generation.current;
    if (!active) return;
    setLoading(true);
    setMessage("");
    setBasis(null);
    setOrders(null);
    setSuppliers(null);
    setReview(false);
    void Promise.allSettled([
      client.measuredPurchases(session, storeId, itemId, kind, "orders"),
      client.suppliers(session, storeId),
      client.replenishmentEvidence(session, storeId, itemId),
    ])
      .then(([pageRes, suppliersRes, evidenceRes]) => {
        if (n !== generation.current) return;
        const failedLabels: string[] = [];
        let preferredSupplierId: string | undefined;
        if (pageRes.status === "fulfilled" && pageRes.value.view === "orders") {
          preferredSupplierId = pageRes.value.records[0]?.supplierId;
          setOrders(pageRes.value.records);
          setOrderMore(pageRes.value.records.length === 100);
        } else {
          setOrders(null);
          setOrderMore(false);
          failedLabels.push("أوامر الشراء");
        }
        if (suppliersRes.status === "fulfilled") {
          const s = suppliersRes.value;
          setSuppliers(s);
          setSupplierMore(s.length === 100);
          const activeSuppliers = s.filter((x) => x.active);
          const preferred = activeSuppliers.find(
            (x) => x.id === preferredSupplierId,
          );
          setSupplierId((old) =>
            activeSuppliers.some((x) => x.id === old)
              ? old
              : (preferred?.id ??
                (activeSuppliers.length === 1
                  ? (activeSuppliers[0]?.id ?? "")
                  : "")),
          );
        } else {
          setSuppliers(null);
          setSupplierMore(false);
          failedLabels.push("الموردين");
        }
        if (
          evidenceRes.status === "fulfilled" &&
          evidenceRes.value.stockId === stockId &&
          evidenceRes.value.unit === unit
        ) {
          setBasis(evidenceRes.value);
        } else {
          setBasis(null);
          failedLabels.push("أساس التزويد");
        }
        if (failedLabels.length > 0) {
          setMessage(`تعذر تحميل: ${failedLabels.join("، ")}. أعد المحاولة.`);
        }
      })
      .finally(() => {
        if (n === generation.current) setLoading(false);
      });
    return () => {
      generation.current++;
    };
  }, [
    client,
    session,
    storeId,
    itemId,
    stockId,
    kind,
    unit,
    active,
    revision,
    reload,
  ]);

  function change(next: Mode, id = "") {
    setMode(next);
    setSelected(id);
    setReview(false);
    setMessage("");
    setReference("");
    setReason("");
    setBranch("");
    setLot(false);
    setCode("");
    setExpiry("");
    setStatusTarget(null);
    const p = orders?.find((x) => x.id === id);
    setQuantity(
      p && next === "receive"
        ? String(p.quantity - p.received - p.cancelled)
        : "",
    );
  }
  function edit(set: (v: string) => void, value: string) {
    set(value);
    setReview(false);
  }
  function build(
    requestId: string,
  ): MeasuredPurchaseCommand | LocalSupplierCommand | null {
    const common = { kind, requestId, stockId };
    let c: MeasuredPurchaseCommand | LocalSupplierCommand;
    if (mode === "supplier")
      c = { action: "supplier", kind, requestId, name: supplierName.trim() };
    else if (mode === "supplier_status") {
      if (!statusTarget) return null;
      c = {
        action: "supplier_status",
        kind,
        requestId,
        supplierId: statusTarget.id,
        revision: statusTarget.revision,
        active: !statusTarget.active,
      };
    } else if (mode === "create") {
      if (
        !supplier ||
        !basis ||
        basis.stockId !== stockId ||
        basis.unit !== unit ||
        units === null
      )
        return null;
      c = {
        ...common,
        action: "create",
        supplierId: supplier.id,
        supplier: supplier.name,
        unitEpoch: basis.unitEpoch,
        quantity: units,
      };
    } else {
      if (!order || remaining < 1) return null;
      if (mode === "cancel")
        c = {
          ...common,
          action: "cancel",
          orderId: order.id,
          quantity: remaining,
        };
      else {
        if (units === null || units > remaining) return null;
        if (mode === "reject")
          c = {
            ...common,
            action: "reject",
            orderId: order.id,
            quantity: units,
            reference: reference.trim(),
            reason: reason.trim(),
          };
        else {
          if (branch && !branchName) return null;
          const receipt = {
            ...common,
            orderId: order.id,
            quantity: units,
            reference: reference.trim(),
            branchId: branch || null,
          };
          c = lot
            ? {
                ...receipt,
                action: "receive_lot",
                lotCode: code.trim(),
                expiresOn: expiry.trim() || null,
              }
            : { ...receipt, action: "receive" };
        }
      }
    }
    return validMeasuredPurchaseCommand(c) || validLocalSupplierCommand(c)
      ? c
      : null;
  }
  const draft = build(stockId);
  async function startReview() {
    if (blocked || !draft || lock.current) return;
    if (draft.action !== "create") {
      setReview(true);
      return;
    }
    lock.current = true;
    setLoading(true);
    try {
      const fresh = await client.replenishmentEvidence(
        session,
        storeId,
        itemId,
      );
      if (fresh.stockId !== stockId || fresh.unit !== unit)
        throw new Error("Stock changed");
      if (fresh.unitEpoch !== basis?.unitEpoch) {
        setBasis(fresh);
        setMessage("تغير أساس وحدة المخزون. راجع أمر الشراء مجددًا.");
        return;
      }
      setBasis(fresh);
      setMessage("");
      setReview(true);
    } catch {
      setMessage("تعذر تحديث أساس الشراء. أعد المحاولة.");
    } finally {
      lock.current = false;
      setLoading(false);
    }
  }
  function confirm() {
    if (blocked || !review) return;
    const c = build(merchantRequestId());
    if (c) {
      setReview(false);
      submit(c);
    }
  }
  async function moreOrders() {
    if (lock.current || !orders?.length) return;
    lock.current = true;
    setLoading(true);
    try {
      const page = await client.measuredPurchases(
        session,
        storeId,
        itemId,
        kind,
        "orders",
        undefined,
        orders.at(-1)?.id,
      );
      if (page.view !== "orders") throw new Error("Invalid page");
      setOrders((old) => [...(old ?? []), ...page.records]);
      setOrderMore(page.records.length === 100);
    } catch {
      setMessage("تعذر تحميل الأوامر الأقدم. أعد المحاولة.");
    } finally {
      lock.current = false;
      setLoading(false);
    }
  }
  async function moreSuppliers() {
    if (lock.current || !suppliers?.length) return;
    lock.current = true;
    setLoading(true);
    try {
      const page = await client.suppliers(
        session,
        storeId,
        suppliers.at(-1)?.id,
      );
      setSuppliers((old) => [...(old ?? []), ...page]);
      setSupplierMore(page.length === 100);
    } catch {
      setMessage("تعذر تحميل الموردين الإضافيين. أعد المحاولة.");
    } finally {
      lock.current = false;
      setLoading(false);
    }
  }
  async function loadRejections(id: string, before?: string) {
    if (lock.current) return;
    lock.current = true;
    setLoading(true);
    try {
      const page = await client.measuredPurchases(
        session,
        storeId,
        itemId,
        kind,
        "rejections",
        id,
        before,
      );
      if (page.view !== "rejections") throw new Error("Invalid page");
      setRejections((old) => ({
        orderId: id,
        rows:
          before && old?.orderId === id
            ? [...old.rows, ...page.records]
            : page.records,
        more: page.records.length === 100,
      }));
    } catch {
      setMessage("تعذر تحميل سجل الرفض. أعد المحاولة.");
    } finally {
      lock.current = false;
      setLoading(false);
    }
  }
  const form = (
    <Stack
      gap="sm"
      padding="md"
      radius="card"
      background="surface"
      borderWidth={1}
      borderColor="border"
    >
      <Body emphasis="strong">
        {mode === "create"
          ? "إنشاء أمر شراء"
          : mode === "supplier"
            ? "إضافة مورد"
            : mode === "supplier_status"
              ? "حالة المورد"
              : mode === "receive"
                ? "استلام من أمر الشراء"
                : mode === "reject"
                  ? "تسجيل رفض تسليم"
                  : "إلغاء المتبقي"}
      </Body>
      {mode === "supplier" ? (
        <Field
          label="اسم المورد"
          value={supplierName}
          disabled={blocked}
          onChangeText={(v) => edit(setSupplierName, v)}
        />
      ) : null}
      {mode === "supplier_status" && statusTarget ? (
        <Body>
          {statusTarget.active ? "تعطيل" : "تفعيل"} {statusTarget.name}
        </Body>
      ) : null}
      {mode === "create" ? (
        <Body>المورد المختار · {supplier?.name ?? "اختر موردًا نشطًا"}</Body>
      ) : null}
      {order && ["receive", "reject", "cancel"].includes(mode) ? (
        <Body>
          الأمر · {order.supplier} · متبقٍ {remaining} {unit}
        </Body>
      ) : null}
      {mode === "create" || mode === "receive" || mode === "reject" ? (
        <Field
          label={`الكمية ${unit}`}
          keyboardType="numeric"
          value={quantity}
          disabled={blocked}
          onChangeText={(v) => edit(setQuantity, v)}
        />
      ) : null}
      {mode === "receive" || mode === "reject" ? (
        <Field
          label="مرجع التسليم"
          value={reference}
          disabled={blocked}
          onChangeText={(v) => edit(setReference, v)}
        />
      ) : null}
      {mode === "reject" ? (
        <Field
          label="سبب الرفض"
          value={reason}
          disabled={blocked}
          onChangeText={(v) => edit(setReason, v)}
        />
      ) : null}
      {mode === "receive" ? (
        <>
          <Body>موقع الاستلام · {branchName ?? "الرصيد المركزي"}</Body>
          <Button
            variant={!branch ? "primary" : "ghost"}
            disabled={blocked}
            onPress={() => {
              setBranch("");
              setReview(false);
            }}
          >
            الرصيد المركزي
          </Button>
          {locations.branches
            .filter((b) => b.enabled)
            .map((b) => (
              <Button
                key={b.id}
                variant={branch === b.id ? "primary" : "ghost"}
                disabled={blocked}
                onPress={() => {
                  setBranch(b.id);
                  setReview(false);
                }}
              >
                {b.name}
              </Button>
            ))}
          <Button
            variant="secondary"
            disabled={blocked}
            onPress={() => {
              setLot((v) => !v);
              setReview(false);
            }}
          >
            {lot ? "استلام دون دفعة" : "تتبع دفعة"}
          </Button>
          {lot ? (
            <>
              <Field
                label="رمز الدفعة"
                value={code}
                disabled={blocked}
                onChangeText={(v) => edit(setCode, v)}
              />
              <Field
                label="تاريخ الصلاحية اختياري YYYY-MM-DD"
                value={expiry}
                disabled={blocked}
                onChangeText={(v) => edit(setExpiry, v)}
              />
            </>
          ) : null}
        </>
      ) : null}
      {review && draft ? (
        <>
          <Body emphasis="strong">مراجعة العملية</Body>
          {measuredPurchaseSummary(draft, false).map((line) => (
            <Body key={line}>{line}</Body>
          ))}
          {mode === "receive" ? (
            <Body>الموقع · {branchName ?? "الرصيد المركزي"}</Body>
          ) : null}
          <Button variant="primary" disabled={blocked} onPress={confirm}>
            تأكيد العملية
          </Button>
          <Button
            variant="ghost"
            disabled={blocked}
            onPress={() => setReview(false)}
          >
            رجوع
          </Button>
        </>
      ) : (
        <Button
          variant="primary"
          disabled={blocked || !draft}
          onPress={() => void startReview()}
        >
          مراجعة العملية
        </Button>
      )}
    </Stack>
  );
  return (
    <Stack gap="sm" testID={`measured-purchases-${itemId}`}>
      <Body emphasis="strong">أوامر شراء الموردين</Body>
      <Body>
        تُسجّل الكميات بوحدة {unit}. الاستلام يزيد المخزون، والرفض يسجل الملاحظة
        دون زيادة الرصيد.
      </Body>
      {message ? (
        <Banner tone="warning" role="status">
          {message}
        </Banner>
      ) : null}
      {loading ? <Body role="status">جارٍ تحميل بيانات الشراء…</Body> : null}
      <Button
        variant="secondary"
        disabled={blocked}
        onPress={() => {
          change("create");
          setReload((n) => n + 1);
        }}
      >
        تحديث بيانات الشراء
      </Button>
      {basis && orders && suppliers ? (
        <>
          <ReplenishmentPanel
            storeId={storeId}
            itemId={itemId}
            stockId={stockId}
            disabled={blocked}
            canUse={mode === "create" && !quantity && !review}
            read={(id) => client.replenishmentEvidence(session, storeId, id)}
            onUse={(v, e) => {
              if (e.stockId === stockId) {
                change("create");
                setBasis(e);
                setQuantity(v);
              }
            }}
          />
          <Button
            variant="secondary"
            expanded={showSuppliers}
            disabled={blocked}
            onPress={() => setShowSuppliers((v) => !v)}
          >
            اختيار وإدارة الموردين
          </Button>
          {showSuppliers ? (
            <>
              {suppliers.map((s) => (
                <Stack key={s.id} gap="xs">
                  <Button
                    variant={
                      mode === "create" && supplierId === s.id
                        ? "tonal"
                        : "ghost"
                    }
                    selected={mode === "create" && supplierId === s.id}
                    disabled={blocked || !s.active}
                    onPress={() => {
                      if (mode !== "create") change("create");
                      else setReview(false);
                      setSupplierId(s.id);
                      setShowSuppliers(false);
                    }}
                  >
                    {s.name}
                    {s.active ? "" : " · متوقف"}
                  </Button>
                  <Button
                    variant="ghost"
                    disabled={blocked}
                    onPress={() => {
                      change("supplier_status");
                      setStatusTarget(s);
                      setShowSuppliers(false);
                    }}
                  >
                    {s.active ? "تعطيل المورد" : "تفعيل المورد"} · {s.name}
                  </Button>
                </Stack>
              ))}
              {supplierMore ? (
                <Button
                  variant="ghost"
                  disabled={blocked}
                  onPress={() => void moreSuppliers()}
                >
                  موردون أقدم
                </Button>
              ) : null}
              <Button
                variant="secondary"
                disabled={blocked}
                onPress={() => {
                  change("supplier");
                  setShowSuppliers(false);
                }}
              >
                إضافة مورد
              </Button>
            </>
          ) : null}
          {mode !== "create" ? (
            <Button
              variant="secondary"
              disabled={blocked}
              onPress={() => change("create")}
            >
              إنشاء أمر شراء
            </Button>
          ) : null}
          {["create", "supplier", "supplier_status"].includes(mode)
            ? form
            : null}
          <Body emphasis="strong">الأوامر</Body>
          {orders.map((p) => (
            <Stack
              key={p.id}
              gap="sm"
              padding="md"
              radius="card"
              borderWidth={1}
              borderColor="border"
            >
              <Body>
                {p.supplier} · استُلم {p.received} من {p.quantity} {unit}
              </Body>
              <Body>
                المتبقي {p.quantity - p.received - p.cancelled} {unit} · الملغى{" "}
                {p.cancelled} {unit}
              </Body>
              {p.quantity > p.received + p.cancelled ? (
                <>
                  <Button
                    variant="secondary"
                    disabled={blocked}
                    onPress={() => change("receive", p.id)}
                  >
                    استلام من هذا الأمر
                  </Button>
                  <Button
                    variant="ghost"
                    disabled={blocked}
                    onPress={() => change("reject", p.id)}
                  >
                    تسجيل رفض تسليم
                  </Button>
                  <Button
                    variant="ghost"
                    disabled={blocked}
                    onPress={() => change("cancel", p.id)}
                  >
                    إلغاء المتبقي
                  </Button>
                </>
              ) : null}
              {selected === p.id &&
              ["receive", "reject", "cancel"].includes(mode)
                ? form
                : null}
              <PurchaseReceiptHistoryPanel
                orderId={p.id}
                busy={blocked}
                read={async (id, before) => {
                  const page = await client.measuredPurchases(
                    session,
                    storeId,
                    itemId,
                    kind,
                    "receipts",
                    id,
                    before,
                  );
                  if (page.view !== "receipts") throw new Error("Invalid page");
                  return page.records;
                }}
              />
              <Button
                variant="ghost"
                disabled={blocked}
                onPress={() => void loadRejections(p.id)}
              >
                سجل الرفض
              </Button>
              {rejections?.orderId === p.id ? (
                <>
                  {rejections.rows.length ? (
                    rejections.rows.map((r) => (
                      <Body key={r.requestId}>
                        {r.reference} · {r.quantity} {unit} · {r.reason}
                      </Body>
                    ))
                  ) : (
                    <Body>لا توجد عمليات رفض.</Body>
                  )}
                  {rejections.more ? (
                    <Button
                      variant="ghost"
                      disabled={blocked}
                      onPress={() =>
                        void loadRejections(
                          p.id,
                          rejections.rows.at(-1)?.requestId,
                        )
                      }
                    >
                      سجل أقدم
                    </Button>
                  ) : null}
                </>
              ) : null}
            </Stack>
          ))}
          {!orders.length ? <Body>لا توجد أوامر شراء لهذا الصنف.</Body> : null}
          {orderMore ? (
            <Button
              variant="ghost"
              disabled={blocked}
              onPress={() => void moreOrders()}
            >
              أوامر أقدم
            </Button>
          ) : null}
        </>
      ) : null}
    </Stack>
  );
}

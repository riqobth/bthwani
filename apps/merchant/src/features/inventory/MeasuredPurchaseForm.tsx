import {
  Body,
  Button,
  Field,
  Stack,
} from "@bthwani/ui-expo/components";
import type {
  MeasuredPurchaseCommand,
  MeasuredStockView,
  PurchaseOrderProgress,
  Supplier,
} from "@bthwani/api-client";
import {
  measuredPurchaseSummary,
  type LocalSupplierCommand,
} from "./measured-purchase-command";

export type MeasuredPurchaseMode =
  | "create"
  | "receive"
  | "reject"
  | "cancel"
  | "supplier"
  | "supplier_status";

type Props = {
  mode: MeasuredPurchaseMode;
  unit: string;
  blocked: boolean;
  supplierName: string;
  setSupplierName: (v: string) => void;
  statusTarget: Supplier | null;
  supplier: Supplier | undefined;
  order: PurchaseOrderProgress | undefined;
  remaining: number;
  quantity: string;
  setQuantity: (v: string) => void;
  reference: string;
  setReference: (v: string) => void;
  reason: string;
  setReason: (v: string) => void;
  branch: string;
  setBranch: (v: string) => void;
  branchName: string | undefined;
  branches: MeasuredStockView["locations"]["branches"];
  lot: boolean;
  setLot: (fn: (v: boolean) => boolean) => void;
  code: string;
  setCode: (v: string) => void;
  expiry: string;
  setExpiry: (v: string) => void;
  review: boolean;
  setReview: (v: boolean) => void;
  draft: MeasuredPurchaseCommand | LocalSupplierCommand | null;
  onEdit: (set: (v: string) => void, value: string) => void;
  onStartReview: () => void;
  onConfirm: () => void;
};

export function MeasuredPurchaseForm({
  mode,
  unit,
  blocked,
  supplierName,
  setSupplierName,
  statusTarget,
  supplier,
  order,
  remaining,
  quantity,
  setQuantity,
  reference,
  setReference,
  reason,
  setReason,
  branch,
  setBranch,
  branchName,
  branches,
  lot,
  setLot,
  code,
  setCode,
  expiry,
  setExpiry,
  review,
  setReview,
  draft,
  onEdit,
  onStartReview,
  onConfirm,
}: Props) {
  return (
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
          onChangeText={(v) => onEdit(setSupplierName, v)}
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
          onChangeText={(v) => onEdit(setQuantity, v)}
        />
      ) : null}
      {mode === "receive" || mode === "reject" ? (
        <Field
          label="مرجع التسليم"
          value={reference}
          disabled={blocked}
          onChangeText={(v) => onEdit(setReference, v)}
        />
      ) : null}
      {mode === "reject" ? (
        <Field
          label="سبب الرفض"
          value={reason}
          disabled={blocked}
          onChangeText={(v) => onEdit(setReason, v)}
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
          {branches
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
                onChangeText={(v) => onEdit(setCode, v)}
              />
              <Field
                label="تاريخ الصلاحية اختياري YYYY-MM-DD"
                value={expiry}
                disabled={blocked}
                onChangeText={(v) => onEdit(setExpiry, v)}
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
          <Button variant="primary" disabled={blocked} onPress={onConfirm}>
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
          onPress={onStartReview}
        >
          مراجعة العملية
        </Button>
      )}
    </Stack>
  );
}

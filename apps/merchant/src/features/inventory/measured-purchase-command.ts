import {
  isNonNilUuid,
  measurementUnit,
  validMeasurementKind,
  validOfferRevision,
  validSupplierInput,
  type MeasuredPurchaseCommand,
  type MeasurementKind,
} from "@bthwani/api-client";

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

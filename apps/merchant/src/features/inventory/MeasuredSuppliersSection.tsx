import type { Supplier } from "@bthwani/api-client";
import { Button, Stack } from "@bthwani/ui-expo/components";
import type { MeasuredPurchaseMode as Mode } from "./MeasuredPurchaseForm";

type Props = {
  suppliers: Supplier[];
  supplierId: string;
  supplierMore: boolean;
  mode: Mode;
  blocked: boolean;
  expanded: boolean;
  onToggleExpanded: () => void;
  onSelectSupplier: (id: string) => void;
  onToggleSupplierStatus: (supplier: Supplier) => void;
  onAddSupplier: () => void;
  onLoadMore: () => void;
};

export function MeasuredSuppliersSection({
  suppliers,
  supplierId,
  supplierMore,
  mode,
  blocked,
  expanded,
  onToggleExpanded,
  onSelectSupplier,
  onToggleSupplierStatus,
  onAddSupplier,
  onLoadMore,
}: Props) {
  return (
    <>
      <Button
        variant="secondary"
        expanded={expanded}
        disabled={blocked}
        onPress={onToggleExpanded}
      >
        اختيار وإدارة الموردين
      </Button>
      {expanded ? (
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
                onPress={() => onSelectSupplier(s.id)}
              >
                {s.name}
                {s.active ? "" : " · متوقف"}
              </Button>
              <Button
                variant="ghost"
                disabled={blocked}
                onPress={() => onToggleSupplierStatus(s)}
              >
                {s.active ? "تعطيل المورد" : "تفعيل المورد"} · {s.name}
              </Button>
            </Stack>
          ))}
          {supplierMore ? (
            <Button variant="ghost" disabled={blocked} onPress={onLoadMore}>
              موردون أقدم
            </Button>
          ) : null}
          <Button variant="secondary" disabled={blocked} onPress={onAddSupplier}>
            إضافة مورد
          </Button>
        </>
      ) : null}
    </>
  );
}

import type {
  MeasurementKind,
  PurchaseDeliveryRejection,
  PurchaseOrderProgress,
  Session,
  productClient,
} from "@bthwani/api-client";
import { Body, Button, Stack } from "@bthwani/ui/components";
import type { ReactNode } from "react";
import { PurchaseReceiptHistoryPanel } from "../receiving/PurchaseReceiptHistoryPanel";
import type { MeasuredPurchaseMode as Mode } from "./MeasuredPurchaseForm";

type Props = {
  order: PurchaseOrderProgress;
  unit: string;
  blocked: boolean;
  selected: boolean;
  mode: Mode;
  form: ReactNode;
  client: ReturnType<typeof productClient>;
  session: Session;
  storeId: number;
  itemId: number;
  kind: MeasurementKind;
  rejections: {
    orderId: string;
    rows: PurchaseDeliveryRejection[];
    more: boolean;
  } | null;
  onChangeMode: (next: Mode, id: string) => void;
  onLoadRejections: (id: string, before?: string) => void;
};

export function MeasuredPurchaseOrderCard({
  order: p,
  unit,
  blocked,
  selected,
  mode,
  form,
  client,
  session,
  storeId,
  itemId,
  kind,
  rejections,
  onChangeMode,
  onLoadRejections,
}: Props) {
  return (
    <Stack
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
            onPress={() => onChangeMode("receive", p.id)}
          >
            استلام من هذا الأمر
          </Button>
          <Button
            variant="ghost"
            disabled={blocked}
            onPress={() => onChangeMode("reject", p.id)}
          >
            تسجيل رفض تسليم
          </Button>
          <Button
            variant="ghost"
            disabled={blocked}
            onPress={() => onChangeMode("cancel", p.id)}
          >
            إلغاء المتبقي
          </Button>
        </>
      ) : null}
      {selected && ["receive", "reject", "cancel"].includes(mode) ? form : null}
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
        onPress={() => onLoadRejections(p.id)}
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
                onLoadRejections(p.id, rejections.rows.at(-1)?.requestId)
              }
            >
              سجل أقدم
            </Button>
          ) : null}
        </>
      ) : null}
    </Stack>
  );
}

import type { Order } from "@bthwani/api-client";
import { Banner, Body, Button, Card, ItemTitle, Row } from "@bthwani/ui/components";
import { localSimulation } from "@bthwani/ui/local-simulation";
import { useState } from "react";
import { shareCatalogCSV } from "../catalog/imports/share-offers";
import {
  DEFAULT_ORDER_EXPORT_COLUMNS,
  orderExportChunks,
  type OrderExportColumn,
} from "./order-export";

const columnLabels: Record<OrderExportColumn, string> = {
  id: "رقم الطلب",
  status: "الحالة",
  handoverMethod: "طريقة التسليم",
  deliveryStatus: "حالة التوصيل",
  deliverySource: "جهة التوصيل",
  totalMinor: "الإجمالي",
  currency: "العملة",
  itemCount: "عدد الأصناف",
};

export function OrderExportPanel({
  orders,
  busy,
}: {
  orders: readonly Order[];
  busy: boolean;
}) {
  const [selectedColumns, setSelectedColumns] = useState<OrderExportColumn[]>([
    ...DEFAULT_ORDER_EXPORT_COLUMNS,
  ]);
  const [message, setMessage] = useState("");
  const [preview, setPreview] = useState("");
  const [exporting, setExporting] = useState(false);

  function toggleColumn(col: OrderExportColumn) {
    setSelectedColumns((prev) => {
      if (prev.includes(col)) {
        if (prev.length === 1) return prev;
        return prev.filter((c) => c !== col);
      }
      return DEFAULT_ORDER_EXPORT_COLUMNS.filter((c) => c === col || prev.includes(c));
    });
    setPreview("");
    setMessage("");
  }

  async function handleExport() {
    if (busy || exporting || orders.length === 0) return;
    setExporting(true);
    setMessage("");
    try {
      const chunks = orderExportChunks(orders, selectedColumns);
      if (!chunks.length) {
        setMessage("لا توجد طلبات للتصدير.");
        return;
      }
      if (localSimulation) {
        setPreview(chunks[0] ?? "");
        return;
      }
      for (let i = 0; i < chunks.length; i++) {
        const csv = chunks[i];
        if (csv) {
          await shareCatalogCSV(csv, `bthwani-store-orders-${i + 1}.csv`);
        }
      }
      setMessage(`تم تجهيز ${chunks.length} ملف CSV تشغيلي دون بيانات تواصل شخصية.`);
    } catch {
      setMessage("تعذر تصدير الطلبات. تحقق من البيانات المعروضة.");
    } finally {
      setExporting(false);
    }
  }

  return (
    <Card gap="sm" testID="merchant-order-export">
      <ItemTitle>تصدير طلبات المتجر (CSV)</ItemTitle>
      <Body color="muted">
        تصدير سجل الطلبات المعروض باختيار الأعمدة، دون تصدير جماعي لجهات اتصال العملاء.
      </Body>
      <Row gap="xs" flexWrap="wrap">
        {DEFAULT_ORDER_EXPORT_COLUMNS.map((col) => {
          const on = selectedColumns.includes(col);
          return (
            <Button
              key={col}
              compact
              selected={on}
              variant={on ? "tonal" : "ghost"}
              disabled={busy || exporting}
              onPress={() => toggleColumn(col)}
            >
              {columnLabels[col]}
            </Button>
          );
        })}
      </Row>
      {message ? (
        <Banner tone="info" role="status">
          {message}
        </Banner>
      ) : null}
      <Button
        variant="secondary"
        disabled={busy || exporting || orders.length === 0}
        onPress={() => void handleExport()}
      >
        تصدير CSV ({orders.length})
      </Button>
      {preview ? (
        <>
          <Body>{preview}</Body>
          <Button variant="ghost" onPress={() => setPreview("")}>
            إخفاء المعاينة
          </Button>
        </>
      ) : null}
    </Card>
  );
}

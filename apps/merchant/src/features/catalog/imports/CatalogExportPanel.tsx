import { useEffect, useRef, useState } from "react";
import { Banner, Body, Button, Card, ItemTitle, Row } from "@bthwani/ui/components";
import { localSimulation } from "@bthwani/ui/local-simulation";
import type { GTINAccess } from "../identity/GTINLookup";
import {
  catalogExportChunks,
  DEFAULT_CATALOG_EXPORT_COLUMNS,
  type CatalogExportColumn,
} from "./catalog-export";
import { readCatalogBarcodes } from "./catalog-export-barcodes";
import { shareCatalogCSV } from "./share-offers";

const columnLabels: Record<CatalogExportColumn, string> = {
  title: "الاسم",
  unit: "الوحدة",
  priceMinor: "السعر",
  currency: "العملة",
  stockQty: "المخزون",
  available: "التوفر",
};

export function CatalogExportPanel({
  access,
  busy,
}: {
  access: GTINAccess;
  busy: boolean;
}) {
  const [chunks, setChunks] = useState<{ number: number; csv: string }[] | null>(null);
  const [message, setMessage] = useState("");
  const [loading, setLoading] = useState(false);
  const [includeBarcodes, setIncludeBarcodes] = useState(false);
  const [selectedColumns, setSelectedColumns] = useState<CatalogExportColumn[]>([
    ...DEFAULT_CATALOG_EXPORT_COLUMNS,
  ]);
  const [preview, setPreview] = useState("");
  const generation = useRef(0);
  const { client, session, storeId, active } = access;
  // biome-ignore lint/correctness/useExhaustiveDependencies: Discard the snapshot on identity or Store changes.
  useEffect(() => {
    generation.current++;
    setChunks(null);
    setMessage("");
    setLoading(false);
    setIncludeBarcodes(false);
    setSelectedColumns([...DEFAULT_CATALOG_EXPORT_COLUMNS]);
    setPreview("");
    return () => {
      generation.current++;
    };
  }, [client, session, storeId, active]);

  function toggleColumn(col: CatalogExportColumn) {
    setSelectedColumns((prev) => {
      if (prev.includes(col)) {
        if (prev.length === 1) return prev;
        return prev.filter((c) => c !== col);
      }
      return DEFAULT_CATALOG_EXPORT_COLUMNS.filter((c) => c === col || prev.includes(c));
    });
    setChunks(null);
    setPreview("");
    setMessage("");
  }

  async function prepare(index?: number) {
    if (busy || loading || !active) return;
    const current = generation.current;
    setLoading(true);
    setMessage("");
    try {
      const items = await client.items(session, storeId);
      const next = catalogExportChunks(items, undefined, selectedColumns);
      if (current !== generation.current) return;
      const files = next.map((csv, i) => ({ number: i + 1, csv }));
      if (index === undefined) {
        setChunks(files);
        if (!next.length) setMessage("لا توجد أصناف للتصدير.");
        return;
      }
      if (
        !chunks ||
        next.length !== chunks.length ||
        next.some((v, i) => v !== chunks[i]?.csv)
      ) {
        setChunks(files);
        setMessage("تغير الكتالوج. راجع عدد الملفات ثم اختر الملف مجددًا.");
        return;
      }
      let csv = next[index];
      if (!csv) return;
      if (includeBarcodes) {
        const selected = items.slice(index * 80, (index + 1) * 80);
        const codes = await readCatalogBarcodes(
          selected.map((item) => item.id),
          (id) => client.ownerGTIN(session, storeId, id),
          () => current === generation.current,
        );
        if (current !== generation.current) return;
        csv = catalogExportChunks(selected, codes, selectedColumns)[0];
        if (!csv) return;
      }
      if (current !== generation.current) return;
      if (localSimulation) {
        setPreview(csv);
        return;
      }
      await shareCatalogCSV(csv, `bthwani-store-offers-${index + 1}.csv`);
    } catch {
      if (current === generation.current) {
        setChunks(null);
        setMessage(
          "تعذر التصدير. تحقق من الصلاحية والبيانات. النصوص التي تبدأ بعلامات الصيغ غير مدعومة.",
        );
      }
    } finally {
      if (current === generation.current) setLoading(false);
    }
  }

  return (
    <Card gap="sm">
      <ItemTitle>تصدير عروض المتجر</ItemTitle>
      <Body color="muted">اختر الأعمدة المطلوبة لتصدير عروض المتجر بصيغة CSV.</Body>
      <Row gap="xs" flexWrap="wrap">
        {DEFAULT_CATALOG_EXPORT_COLUMNS.map((col) => {
          const on = selectedColumns.includes(col);
          return (
            <Button
              key={col}
              compact
              selected={on}
              variant={on ? "tonal" : "ghost"}
              disabled={busy || loading || !active}
              onPress={() => toggleColumn(col)}
            >
              {columnLabels[col]}
            </Button>
          );
        })}
      </Row>
      <Button
        variant={includeBarcodes ? "tonal" : "secondary"}
        selected={includeBarcodes}
        disabled={busy || loading || !active}
        onPress={() => {
          setIncludeBarcodes((v) => !v);
          setChunks(null);
          setMessage("");
        }}
      >
        {includeBarcodes ? "تضمين الباركودات مفعّل" : "تضمين الباركودات"}
      </Button>
      {includeBarcodes ? (
        <Body color="muted">
          تُقرأ باركودات الملف عند التنزيل. احفظ عمود gtin كنص في برامج الجداول للحفاظ على الأصفار الأولى.
        </Body>
      ) : null}
      {message ? (
        <Banner tone="info" role="status">
          {message}
        </Banner>
      ) : null}
      <Button disabled={busy || loading || !active} onPress={() => void prepare()}>
        تحضير تصدير عروض المتجر
      </Button>
      {chunks?.map((file) => (
        <Button
          key={file.number}
          disabled={busy || loading || !active}
          onPress={() => void prepare(file.number - 1)}
        >
          {localSimulation ? "معاينة الملف" : "تنزيل أو مشاركة الملف"} {file.number} من {chunks.length}
        </Button>
      ))}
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

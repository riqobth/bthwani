import type { CatalogItem } from "@bthwani/api-client";

export type CatalogExportColumn =
  | "title"
  | "unit"
  | "priceMinor"
  | "currency"
  | "stockQty"
  | "available";

export const DEFAULT_CATALOG_EXPORT_COLUMNS: readonly CatalogExportColumn[] = [
  "title",
  "unit",
  "priceMinor",
  "currency",
  "stockQty",
  "available",
];

const ALLOWED_COLUMNS = new Set<string>(DEFAULT_CATALOG_EXPORT_COLUMNS);

type ExportItem = Pick<
  CatalogItem,
  "title" | "unit" | "priceMinor" | "currency" | "stockQty" | "available"
>;
const quote = (value: string) => `"${value.replace(/"/g, '""')}"`;

// Spreadsheet programs can interpret quoted cells as formulas. Reject dangerous
// prefixes instead of silently changing product data during a round trip.
export function safeCsvText(value: string) {
  return (
    typeof value === "string" &&
    !/^[\s\p{Cf}']*[=+\-@＝＋－＠]/u.test(value) &&
    // biome-ignore lint/suspicious/noControlCharactersInRegex: Reject control characters in exported cells.
    !/[\x00-\x1f\x7f-\x9f\uFFFD]/.test(value)
  );
}

export function utf8CsvLength(text: string) {
  let size = 0;
  for (const c of text) {
    const n = c.codePointAt(0) ?? 0;
    size += n < 0x80 ? 1 : n < 0x800 ? 2 : n < 0x10000 ? 3 : 4;
  }
  return size;
}

function validateColumns(columns: readonly CatalogExportColumn[]) {
  if (!Array.isArray(columns) || columns.length === 0) throw Error("columns");
  const seen = new Set<string>();
  for (const col of columns) {
    if (!ALLOWED_COLUMNS.has(col) || seen.has(col)) throw Error("columns");
    seen.add(col);
  }
}

export function catalogExportChunks(
  items: readonly ExportItem[],
  gtins?: readonly string[],
  columns: readonly CatalogExportColumn[] = DEFAULT_CATALOG_EXPORT_COLUMNS,
): string[] {
  validateColumns(columns);
  if (
    gtins &&
    (gtins.length !== items.length ||
      Array.from(gtins).some((code) => code !== "" && !/^[0-9]{14}$/.test(code)))
  ) {
    throw Error("barcode");
  }
  const chunks: string[] = [];
  const header = columns.join(",") + (gtins ? ",gtin" : "");
  for (let offset = 0; offset < items.length; offset += 80) {
    const rows = items.slice(offset, offset + 80);
    if (
      rows.some(
        (row) =>
          !safeCsvText(row.title) ||
          !safeCsvText(row.unit) ||
          !/^[A-Z]{3}$/.test(row.currency) ||
          typeof row.available !== "boolean" ||
          !Number.isSafeInteger(row.priceMinor) ||
          row.priceMinor < 0 ||
          !Number.isInteger(row.stockQty) ||
          row.stockQty < 0 ||
          row.stockQty > 2147483647,
      )
    ) {
      throw Error("invalid");
    }
    const body = rows
      .map((row, index) => {
        const values: Record<CatalogExportColumn, string | number> = {
          title: quote(row.title),
          unit: quote(row.unit),
          priceMinor: row.priceMinor,
          currency: row.currency,
          stockQty: row.stockQty,
          available: String(row.available),
        };
        const cells = columns.map((col) => values[col]);
        if (gtins) cells.push(gtins[offset + index] ?? "");
        return cells.join(",");
      })
      .join("\r\n");
    const csv = `\uFEFF${header}\r\n${body}\r\n`;
    // Bound each exported file.
    if (utf8CsvLength(csv) > 65536) throw Error("size");
    chunks.push(csv);
  }
  return chunks;
}

import type { Order } from "@bthwani/api-client";
import { safeCsvText, utf8CsvLength } from "../catalog/imports/catalog-export";

// Strict operational allowlist. Customer contact details (name, phone, email,
// address, coordinates, notes) are never read or exported.
export type OrderExportColumn =
  | "id"
  | "status"
  | "handoverMethod"
  | "deliveryStatus"
  | "deliverySource"
  | "totalMinor"
  | "currency"
  | "itemCount";

export const DEFAULT_ORDER_EXPORT_COLUMNS: readonly OrderExportColumn[] = [
  "id",
  "status",
  "handoverMethod",
  "deliveryStatus",
  "deliverySource",
  "totalMinor",
  "currency",
  "itemCount",
];

const ALLOWED_COLUMNS = new Set<string>(DEFAULT_ORDER_EXPORT_COLUMNS);
const quote = (value: string) => `"${value.replace(/"/g, '""')}"`;

export type ExportOrder = Pick<
  Order,
  | "id"
  | "status"
  | "handoverMethod"
  | "deliveryStatus"
  | "deliverySource"
  | "totalMinor"
  | "currency"
  | "items"
>;

function validateColumns(columns: readonly OrderExportColumn[]) {
  if (!Array.isArray(columns) || columns.length === 0) throw Error("columns");
  const seen = new Set<string>();
  for (const col of columns) {
    if (!ALLOWED_COLUMNS.has(col) || seen.has(col)) throw Error("columns");
    seen.add(col);
  }
}

export type OrderExportRow = Omit<ExportOrder, "items"> & { itemCount: number };

export function orderExportRow(order: ExportOrder): OrderExportRow {
  return {
    id: order.id, status: order.status, handoverMethod: order.handoverMethod,
    deliveryStatus: order.deliveryStatus, deliverySource: order.deliverySource,
    totalMinor: order.totalMinor, currency: order.currency, itemCount: order.items.length,
  };
}

export function orderExportChunks(
  orders: readonly ExportOrder[],
  columns: readonly OrderExportColumn[] = DEFAULT_ORDER_EXPORT_COLUMNS,
): string[] {
  return orderExportRowChunks(orders.map(orderExportRow), columns);
}

export function orderExportRowChunks(
  orders: readonly OrderExportRow[],
  columns: readonly OrderExportColumn[] = DEFAULT_ORDER_EXPORT_COLUMNS,
): string[] {
  validateColumns(columns);
  const chunks: string[] = [];
  const header = columns.join(",");
  for (let offset = 0; offset < orders.length; offset += 80) {
    const rows = orders.slice(offset, offset + 80);
    if (
      rows.some(
        (row) =>
          !Number.isSafeInteger(row.id) ||
          row.id < 1 ||
          !safeCsvText(row.status) ||
          (row.handoverMethod !== undefined && !safeCsvText(row.handoverMethod)) ||
          (row.deliveryStatus !== undefined && !safeCsvText(row.deliveryStatus)) ||
          (row.deliverySource !== undefined && !safeCsvText(row.deliverySource)) ||
          !Number.isSafeInteger(row.totalMinor) ||
          row.totalMinor < 0 ||
          !/^[A-Z]{3}$/.test(row.currency) ||
          !Number.isSafeInteger(row.itemCount) || row.itemCount < 0,
      )
    ) {
      throw Error("invalid");
    }
    const body = rows
      .map((row) => {
        const values: Record<OrderExportColumn, string | number> = {
          id: row.id,
          status: quote(row.status),
          handoverMethod: quote(row.handoverMethod ?? ""),
          deliveryStatus: quote(row.deliveryStatus ?? ""),
          deliverySource: quote(row.deliverySource ?? ""),
          totalMinor: row.totalMinor,
          currency: row.currency,
          itemCount: row.itemCount,
        };
        return columns.map((col) => values[col]).join(",");
      })
      .join("\r\n");
    const csv = `\uFEFF${header}\r\n${body}\r\n`;
    if (utf8CsvLength(csv) > 65536) throw Error("size");
    chunks.push(csv);
  }
  return chunks;
}

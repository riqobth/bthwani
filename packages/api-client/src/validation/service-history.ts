import { ServiceError } from "../service-error";
import { storeId } from "./primitives";

export type HistoryQuery = { before?: number; id?: number };
export type ServiceHistoryPage<T> = { active: T[]; items: T[]; more: boolean };

export function validateHistoryQuery(query: HistoryQuery) {
  if ((query.before !== undefined && !storeId(query.before)) ||
      (query.id !== undefined && !storeId(query.id)) ||
      (query.before !== undefined && query.id !== undefined)) throw new ServiceError(400);
}

export function parseServiceHistory<T extends { id: number; status: string }>(
  value: unknown, parse: (value: unknown) => T, terminal: readonly string[], query: HistoryQuery,
): ServiceHistoryPage<T> {
  if (!value || typeof value !== "object") throw new ServiceError(503);
  const page = value as Record<string, unknown>;
  if (!Array.isArray(page.active) || !Array.isArray(page.items) ||
      page.items.length > 20 || typeof page.more !== "boolean") throw new ServiceError(503);
  const active = page.active.map(parse), items = page.items.map(parse);
  const ids = new Set<number>();
  for (const row of [...active, ...items]) {
    if (ids.has(row.id)) throw new ServiceError(503);
    ids.add(row.id);
  }
  if (active.some(row => terminal.includes(row.status)) ||
      items.some((row, index) => !terminal.includes(row.status) ||
        (index > 0 && (items[index-1]?.id ?? 0) <= row.id) ||
        (query.before !== undefined && row.id >= query.before) ||
        (query.id !== undefined && row.id !== query.id)) ||
      (page.more && items.length !== 20)) throw new ServiceError(503);
  return {active, items, more: page.more};
}

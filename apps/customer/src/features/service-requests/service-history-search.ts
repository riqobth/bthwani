import {parseIntegerInput} from '@bthwani/api-client';

// Keep current services visible while searching completed or cancelled history.
export function searchServiceHistory<T extends {id:number;status:string}>(items:T[], query:string):T[] {
  if (!query.trim()) return items;
  const id = parseIntegerInput(query, 1, Number.MAX_SAFE_INTEGER);
  return items.filter(item => !['completed','delivered','cancelled'].includes(item.status) || item.id === id);
}

export const SERVICE_HISTORY_PAGE_SIZE = 20;

export function serviceHistoryPage<T extends {id:number;status:string}>(items:T[], query:string, limit:number) {
  const matches = searchServiceHistory(items, query);
  let previous = 0;
  const visible = matches.filter(item => {
    if (!['completed','delivered','cancelled'].includes(item.status)) return true;
    return ++previous <= limit;
  });
  return {visible, hasMore: previous > limit};
}

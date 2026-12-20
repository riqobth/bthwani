import {parseIntegerInput} from '@bthwani/api-client';

// Keep current services visible while searching completed or cancelled history.
export function searchServiceHistory<T extends {id:number;status:string}>(items:T[], query:string):T[] {
  if (!query.trim()) return items;
  const id = parseIntegerInput(query, 1, Number.MAX_SAFE_INTEGER);
  return items.filter(item => !['completed','delivered','cancelled'].includes(item.status) || item.id === id);
}

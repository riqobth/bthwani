export type ServiceRow = { id: number; status: string };
export const isTerminalService = (row: ServiceRow) =>
  ['completed','delivered','cancelled'].includes(row.status);

// Retain loaded history while replacing the active set with the latest read.
export function mergeServiceHistory<T extends ServiceRow>(previous: T[] | null, incoming: T[]): T[] {
  const byId = new Map((previous ?? []).filter(isTerminalService).map(row => [row.id, row]));
  for (const row of incoming) byId.set(row.id, row);
  return [...byId.values()].sort((a,b) => b.id-a.id);
}

// An older active request may finish outside the first history page.
export async function readServiceRefresh<T extends ServiceRow>(
  fetchPage: (query?: {id?: number}) => Promise<{active:T[];items:T[]}>,
  previous: T[] | null,
): Promise<T[]> {
  const page=await fetchPage();
  const incoming=[...page.active,...page.items];
  const present=new Set(incoming.map(row=>row.id));
  const missing=(previous??[]).filter(row=>!isTerminalService(row)&&!present.has(row.id));
  const recovered=await Promise.all(missing.map(row=>fetchPage({id:row.id})));
  for(const result of recovered) {
    for(const row of result.items) if(!present.has(row.id)){incoming.push(row);present.add(row.id)}
  }
  return incoming;
}

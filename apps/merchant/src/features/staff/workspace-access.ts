export type WorkspaceAccess = "owner" | "manager" | "orders" | "catalog";
type Workspace = { storeId: number; name: string; access: WorkspaceAccess };

// A Store appears once, with owner precedence determined by Identity.
export function readWorkspaceAccess(rows: readonly Workspace[]) {
  const access = new Map<number, WorkspaceAccess>();
  const stores: { id: number; name: string }[] = [];
  for (const row of rows) {
    if (
      !Number.isSafeInteger(row.storeId) ||
      row.storeId <= 0 ||
      typeof row.name !== "string" ||
      !row.name.trim() ||
      !["owner", "manager", "orders", "catalog"].includes(row.access) ||
      access.has(row.storeId)
    )
      throw Error("Invalid workspace");
    access.set(row.storeId, row.access);
    stores.push({ id: row.storeId, name: row.name });
  }
  return { access, stores };
}

export type CustomerServiceKey = "shopping" | "rides";

export function parseCustomerServiceKey(
  value: unknown,
): CustomerServiceKey | null {
  return value === "shopping" || value === "rides" ? value : null;
}

export function customerServiceRoute(
  service: CustomerServiceKey,
): "/" | "/?rides=1" {
  return service === "rides" ? "/?rides=1" : "/";
}

export function canRestoreCustomerServicePreference(
  pathname: string,
  params: object,
): boolean {
  if (pathname !== "/") return false;
  return Object.values(params).every((value) => value === undefined);
}

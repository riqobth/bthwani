export type CustomerServiceKey =
  "shopping" | "rides" | "market" | "reservations";

export const customerServiceOptions = [
  { key: "shopping", label: "التسوق والتوصيل" },
  { key: "rides", label: "نقل الركاب" },
  { key: "market", label: "السوق المفتوح" },
  { key: "reservations", label: "العروض والحجوزات" },
] as const satisfies readonly { key: CustomerServiceKey; label: string }[];

const serviceRoutes = {
  shopping: "/",
  rides: "/?rides=1",
  market: "/?market=1",
  reservations: "/?reservations=1",
} as const satisfies Record<CustomerServiceKey, string>;

export function parseCustomerServiceKey(
  value: unknown,
): CustomerServiceKey | null {
  return value === "shopping" ||
    value === "rides" ||
    value === "market" ||
    value === "reservations"
    ? value
    : null;
}

export function isIncompleteCustomerServiceRoute(
  _params: { market?: unknown; reservations?: unknown },
  _pathname?: string,
): boolean {
  return false;
}

export function customerServiceRoute(
  service: CustomerServiceKey,
): (typeof serviceRoutes)[CustomerServiceKey] {
  return serviceRoutes[service];
}

export function canRestoreCustomerServicePreference(
  pathname: string,
  params: object,
): boolean {
  if (pathname !== "/") return false;
  return Object.values(params).every((value) => value === undefined);
}

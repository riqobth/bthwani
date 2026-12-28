// A captain pay policy applies to its currency. Revisions in another currency
// cannot supersede it.
export function latestPoliciesByCurrency<T extends {currency: string; version: number}>(policies: readonly T[]): T[] {
  const latest = new Map<string, T>();
  for (const policy of policies) {
    const previous = latest.get(policy.currency);
    if (!previous || policy.version > previous.version) latest.set(policy.currency, policy);
  }
  return [...latest.values()].sort((a, b) => a.currency.localeCompare(b.currency));
}

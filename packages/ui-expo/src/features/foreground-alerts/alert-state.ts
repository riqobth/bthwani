// An initial snapshot is silent. Subsequent unseen events can produce an alert.
export function observeAlerts(previous: ReadonlySet<string> | undefined, keys: readonly string[]) {
  const seen = new Set(previous ?? []);
  const fresh = previous === undefined ? [] : keys.filter(key => !seen.has(key));
  for (const key of keys) seen.add(key);
  while (seen.size > 2048) {
    const oldest = seen.values().next().value;
    if (oldest === undefined) break;
    seen.delete(oldest);
  }
  return { seen, fresh: [...new Set(fresh)] };
}

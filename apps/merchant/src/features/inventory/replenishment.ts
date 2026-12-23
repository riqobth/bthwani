import {
  normalizeDecimalDigits,
  parseIntegerInput,
  type ReplenishmentEvidence,
} from '@bthwani/api-client';

export type ReplenishmentEstimate =
  | { kind: 'invalid' }
  | { kind: 'no-history' }
  | { kind: 'estimate'; demand: bigint; suggested: bigint; canPrefill: boolean };

// The observed period contains complete rolling days. All quantities use the
// same stock unit and integer arithmetic, including the ceiling division.
export function replenishmentEstimate(
  e: ReplenishmentEvidence,
  lead: string,
  coverage: string,
  incoming: string,
): ReplenishmentEstimate {
  const leadDays = parseIntegerInput(lead, 0, 365),
    coverageDays = parseIntegerInput(coverage, 1, 365);
  const normalized = normalizeDecimalDigits(incoming.trim());
  if (leadDays === null || coverageDays === null || !/^[0-9]{1,30}$/.test(normalized))
    return { kind: 'invalid' };
  const expected = BigInt(normalized);
  if (expected > BigInt(e.incoming)) return { kind: 'invalid' };
  if (e.historyDays < 1) return { kind: 'no-history' };
  const numerator = BigInt(e.consumed) * BigInt(leadDays + coverageDays);
  const denominator = BigInt(e.historyDays);
  const demand = (numerator + denominator - 1n) / denominator;
  const gap = demand - BigInt(e.available) - expected;
  const suggested = gap > 0n ? gap : 0n;
  return {
    kind: 'estimate',
    demand,
    suggested,
    canPrefill: suggested > 0n && suggested <= 2147483647n,
  };
}

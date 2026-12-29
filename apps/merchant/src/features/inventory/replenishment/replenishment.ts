import { parseIntegerInput } from '@bthwani/api-client/integer-input';
import type { ReplenishmentEvidence } from '@bthwani/api-client';

export type ReplenishmentEstimate =
  | { kind: 'invalid' }
  | { kind: 'no-history' }
  | { kind: 'estimate'; demand: bigint; suggested: bigint };

// Quantities share the current stock unit. Round demand up using integer arithmetic.
export function replenishmentEstimate(
  evidence: ReplenishmentEvidence,
  lead: string,
  coverage: string,
): ReplenishmentEstimate {
  const leadDays = parseIntegerInput(lead, 0, 365);
  const coverageDays = parseIntegerInput(coverage, 1, 365);
  if (leadDays === null || coverageDays === null) return { kind: 'invalid' };
  if (evidence.historyDays < 1) return { kind: 'no-history' };
  const numerator = BigInt(evidence.consumed) * BigInt(leadDays + coverageDays);
  const denominator = BigInt(evidence.historyDays);
  const demand = (numerator + denominator - 1n) / denominator;
  const gap = demand - BigInt(evidence.available) - BigInt(evidence.confirmedTransfers);
  return { kind: 'estimate', demand, suggested: gap > 0n ? gap : 0n };
}

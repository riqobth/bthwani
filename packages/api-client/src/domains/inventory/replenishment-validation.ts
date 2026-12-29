import type {ReplenishmentEvidence} from './contracts';
import { isNonNilUuid, record, storeId } from '../../validation/primitives';

function isCount(value: unknown): value is string {
  return typeof value === 'string' && /^(0|[1-9][0-9]{0,29})$/.test(value);
}

export function parseReplenishmentEvidence(value: unknown): ReplenishmentEvidence {
  if (
    !record(value) ||
    Object.keys(value).length !== 11 ||
    !storeId(value.storeId) ||
    !storeId(value.itemId) ||
    !isNonNilUuid(value.stockId) ||
    typeof value.unit !== 'string' ||
    !value.unit.trim() ||
    value.unit !== value.unit.trim() ||
    Array.from(value.unit).length > 40 ||
    !Number.isInteger(value.historyDays) ||
    Number(value.historyDays) < 0 ||
    Number(value.historyDays) > 28 ||
    !isCount(value.unitEpoch) ||
    !isCount(value.available) ||
    !isCount(value.consumed) ||
    !isCount(value.confirmedTransfers) ||
    !isCount(value.incoming) ||
    !isCount(value.unverifiedOrders)
  ) {
    throw new Error('Invalid replenishment evidence');
  }
  return value as ReplenishmentEvidence;
}

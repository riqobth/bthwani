import type { ClientContext } from '../../client-context';
import type { Session } from '../identity/contracts';
import type { components } from '../../generated/api.generated';
import { ServiceError } from '../../service-error';
import { record, storeId, validCurrencyCode } from '../../validation/primitives';

export type LoyaltyReview = components['schemas']['LoyaltyReview'];
export type LoyaltyReviewPage = components['schemas']['LoyaltyReviewPage'];

const reasons = new Set(['overlap_review', 'currency_review', 'range_review', 'shortfall_review', 'evidence_review']);
const nonnegative = (v: unknown): v is number => typeof v === 'number' && Number.isSafeInteger(v) && v >= 0;
const invalid = (): never => { throw new ServiceError(503); };

function parsePage(value: unknown, before?: number): LoyaltyReviewPage {
  if (!record(value) || Object.keys(value).length !== 2 || !Array.isArray(value.items) ||
      value.items.length > 100 || (value.nextBeforeOrderId !== null && !storeId(value.nextBeforeOrderId))) return invalid();
  let previous = before;
  for (const row of value.items) {
    if (!record(row) || Object.keys(row).length !== 9 || !storeId(row.orderId) || !storeId(row.storeId) ||
        (previous !== undefined && row.orderId >= previous) || typeof row.currency !== 'string' ||
        !validCurrencyCode(row.currency) || !nonnegative(row.goodsSubtotalMinor) || !nonnegative(row.discountMinor) ||
        row.discountMinor > row.goodsSubtotalMinor || !nonnegative(row.shortfallPoints) || !storeId(row.reviewCount) ||
        !Array.isArray(row.candidateRevisionIds) || row.candidateRevisionIds.length > 2 ||
        !row.candidateRevisionIds.every(storeId) || new Set(row.candidateRevisionIds).size !== row.candidateRevisionIds.length ||
        !Array.isArray(row.reasons) || row.reasons.length < 1 ||
        !row.reasons.every(reason => typeof reason === 'string' && reasons.has(reason)) ||
        new Set(row.reasons).size !== row.reasons.length) return invalid();
    previous = row.orderId;
  }
  if (value.nextBeforeOrderId !== null &&
      (value.items.length !== 100 || value.nextBeforeOrderId !== previous)) return invalid();
  return value as LoyaltyReviewPage;
}

export function loyaltyReviewOperations({ api, writeHeaders, bounded }: ClientContext) {
  return {
    readLoyaltyReviewPage: (session: Session, beforeOrderId?: number) => bounded(async signal => {
      if (beforeOrderId !== undefined && !storeId(beforeOrderId)) throw new ServiceError(400);
      const response = await api.GET('/promotions/loyalty/reviews', {
        signal, headers: writeHeaders(session), params: { query: { beforeOrderId } },
      });
      if (!response.response.ok) throw new ServiceError(response.response.status);
      return parsePage(response.data, beforeOrderId);
    }),
  };
}

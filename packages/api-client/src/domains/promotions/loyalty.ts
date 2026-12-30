import type { ClientContext } from '../../client-context';
import type { Session } from '../identity/contracts';
import type { components } from '../../generated/api.generated.ts';
import { ServiceError } from '../../service-error';
import {
  isNonNilUuid,
  isTimestamp,
  nonnegativeMinor,
  record,
  storeId,
  validCurrencyCode,
  validDraftText,
} from '../../validation/primitives';

type Schemas = components['schemas'];
export type LoyaltyProgramScope = Schemas['LoyaltyProgramScope'];
export type FundingParty = Schemas['FundingParty'];
export type LoyaltyAccount = Schemas['LoyaltyAccount'];
export type LoyaltyEntry = Schemas['LoyaltyEntry'];
export type LoyaltyMutationResult = Schemas['LoyaltyMutationResult'];
export type CampaignBudgetPool = Schemas['CampaignBudgetPool'];
export type CampaignBudgetReservation = Schemas['CampaignBudgetReservation'];
export type CampaignBudgetResult = Schemas['CampaignBudgetResult'];
export type EarnLoyaltyPointsInput = Schemas['EarnLoyaltyPointsInput'];
export type RedeemLoyaltyPointsInput = Schemas['RedeemLoyaltyPointsInput'];
export type ReverseLoyaltyPointsInput = Schemas['ReverseLoyaltyPointsInput'];
export type ReserveCampaignBudgetInput = Schemas['CampaignBudgetMutationInput'];
export type ReleaseCampaignBudgetInput = Schemas['CampaignBudgetMutationInput'];

const invalid = (): never => {
  throw new ServiceError(503);
};

const uuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();
const signedNonZeroInt = (v: unknown): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v !== 0;

function validScope(scope: unknown, targetStoreId: unknown): scope is LoyaltyProgramScope {
  if (scope === 'platform') return targetStoreId === undefined || targetStoreId === null;
  if (scope === 'store') return storeId(targetStoreId);
  return false;
}

function validFundingParty(v: unknown): v is FundingParty {
  return v === 'platform' || v === 'store' || v === 'shared';
}

function validCampaignKey(v: unknown): v is string {
  return (
    typeof v === 'string' &&
    v.length >= 1 &&
    Array.from(v).length <= 128 &&
    v === v.trim() &&
    validDraftText(v)
  );
}

function validOptionalId(v: unknown): v is number | null | undefined {
  return v === undefined || v === null || storeId(v);
}

function parseAccount(v: unknown): LoyaltyAccount {
  if (
    !record(v) ||
    Object.keys(v).length !== 8 ||
    !storeId(v.id) ||
    !validScope(v.programScope, v.storeId) ||
    (v.programScope === 'platform' && v.storeId !== null) ||
    !storeId(v.personId) ||
    !nonnegativeMinor(v.pointsBalance) ||
    !storeId(v.revision) ||
    !isTimestamp(v.createdAt) ||
    !isTimestamp(v.updatedAt)
  ) {
    return invalid();
  }
  return v as LoyaltyAccount;
}

function parseEntry(v: unknown): LoyaltyEntry {
  if (
    !record(v) ||
    Object.keys(v).length !== 8 ||
    !storeId(v.id) ||
    !uuid(v.requestId) ||
    !storeId(v.accountId) ||
    !['earn', 'redeem', 'reverse'].includes(String(v.entryKind)) ||
    !signedNonZeroInt(v.pointsDelta) ||
    (v.entryKind === 'earn' && v.pointsDelta <= 0) ||
    (v.entryKind === 'redeem' && v.pointsDelta >= 0) ||
    !validFundingParty(v.fundingParty) ||
    !(v.orderId === null || storeId(v.orderId)) ||
    !isTimestamp(v.createdAt)
  ) {
    return invalid();
  }
  return v as LoyaltyEntry;
}

function parseMutationResult(v: unknown): LoyaltyMutationResult {
  if (
    !record(v) ||
    Object.keys(v).length !== 3 ||
    typeof v.replayed !== 'boolean'
  ) {
    return invalid();
  }
  const account = parseAccount(v.account);
  const entry = parseEntry(v.entry);
  if (entry.accountId !== account.id) return invalid();
  return { account, entry, replayed: v.replayed };
}

function parsePool(v: unknown): CampaignBudgetPool {
  if (
    !record(v) ||
    Object.keys(v).length !== 8 ||
    !validCampaignKey(v.campaignKey) ||
    !validFundingParty(v.fundingParty) ||
    !nonnegativeMinor(v.budgetLimitMinor) ||
    !nonnegativeMinor(v.reservedMinor) ||
    v.reservedMinor > v.budgetLimitMinor ||
    !validCurrencyCode(v.currency) ||
    !storeId(v.revision) ||
    !isTimestamp(v.createdAt) ||
    !isTimestamp(v.updatedAt)
  ) {
    return invalid();
  }
  return v as CampaignBudgetPool;
}

function parseReservation(v: unknown): CampaignBudgetReservation {
  if (
    !record(v) ||
    Object.keys(v).length !== 8 ||
    !storeId(v.id) ||
    !uuid(v.requestId) ||
    !validCampaignKey(v.campaignKey) ||
    !storeId(v.orderId) ||
    (v.action !== 'reserve' && v.action !== 'release') ||
    !storeId(v.amountMinor) ||
    !validFundingParty(v.fundingParty) ||
    !isTimestamp(v.createdAt)
  ) {
    return invalid();
  }
  return v as CampaignBudgetReservation;
}

function parseBudgetResult(v: unknown): CampaignBudgetResult {
  if (
    !record(v) ||
    Object.keys(v).length !== 3 ||
    typeof v.replayed !== 'boolean'
  ) {
    return invalid();
  }
  const pool = parsePool(v.pool);
  const reservation = parseReservation(v.reservation);
  if (
    reservation.campaignKey !== pool.campaignKey ||
    reservation.fundingParty !== pool.fundingParty
  ) {
    return invalid();
  }
  return { pool, reservation, replayed: v.replayed };
}

function checkLoyaltyBase(b: unknown): asserts b is Record<string, unknown> {
  if (
    !record(b) ||
    !uuid(b.requestId) ||
    !validScope(b.programScope, b.storeId) ||
    !storeId(b.personId) ||
    !validFundingParty(b.fundingParty) ||
    !validOptionalId(b.orderId)
  ) {
    throw new ServiceError(400);
  }
}

function checkBudgetInput(b: unknown): asserts b is ReserveCampaignBudgetInput {
  if (
    !record(b) ||
    Object.keys(b).length !== 5 ||
    !uuid(b.requestId) ||
    !validCampaignKey(b.campaignKey) ||
    !storeId(b.orderId) ||
    !storeId(b.amountMinor) ||
    !validFundingParty(b.fundingParty)
  ) {
    throw new ServiceError(400);
  }
}

function verifyAccountMatchesQuery(
  account: LoyaltyAccount,
  scope: LoyaltyProgramScope,
  personId: number | undefined,
  targetStoreId?: number | null,
) {
  const expectedStoreId = scope === 'store' ? (targetStoreId ?? null) : null;
  if (
    account.programScope !== scope ||
    (personId !== undefined && account.personId !== personId) ||
    account.storeId !== expectedStoreId
  ) {
    return invalid();
  }
}

function verifyMutationMatches(
  res: LoyaltyMutationResult,
  b: {
    requestId: string;
    programScope: LoyaltyProgramScope;
    storeId?: number | null;
    personId: number;
    fundingParty: FundingParty;
    orderId?: number | null;
  },
  expectedKind: LoyaltyEntry['entryKind'],
  expectedDelta: number,
) {
  verifyAccountMatchesQuery(res.account, b.programScope, b.personId, b.storeId);
  const expectedOrderId = b.orderId ?? null;
  if (
    res.entry.requestId !== b.requestId ||
    res.entry.entryKind !== expectedKind ||
    res.entry.pointsDelta !== expectedDelta ||
    res.entry.fundingParty !== b.fundingParty ||
    res.entry.orderId !== expectedOrderId
  ) {
    return invalid();
  }
}

function verifyBudgetMatches(
  res: CampaignBudgetResult,
  b: ReserveCampaignBudgetInput,
  expectedAction: CampaignBudgetReservation['action'],
) {
  if (
    res.reservation.requestId !== b.requestId ||
    res.reservation.campaignKey !== b.campaignKey ||
    res.reservation.orderId !== b.orderId ||
    res.reservation.amountMinor !== b.amountMinor ||
    res.reservation.fundingParty !== b.fundingParty ||
    res.reservation.action !== expectedAction
  ) {
    return invalid();
  }
}

export function loyaltyOperations({ api, writeHeaders, bounded }: ClientContext) {
  return {
    readOperatorLoyaltyAccount: (
      s: Session,
      query: { programScope: LoyaltyProgramScope; personId: number; storeId?: number },
    ) =>
      bounded(async (signal) => {
        if (!record(query) || !validScope(query.programScope, query.storeId) || !storeId(query.personId)) {
          throw new ServiceError(400);
        }
        const r = await api.GET('/promotions/loyalty/operator-account', {
          signal,
          headers: writeHeaders(s),
          params: { query },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const account = parseAccount(r.data);
        verifyAccountMatchesQuery(account, query.programScope, query.personId, query.storeId);
        return account;
      }),

    readLoyaltyAccount: (
      s: Session,
      query: { programScope: LoyaltyProgramScope; personId?: number; storeId?: number },
    ) =>
      bounded(async (signal) => {
        if (
          !record(query) ||
          !validScope(query.programScope, query.storeId) ||
          (query.personId !== undefined && !storeId(query.personId))
        ) {
          throw new ServiceError(400);
        }
        const params = {
          programScope: query.programScope,
          ...(query.personId !== undefined ? { personId: query.personId } : {}),
          ...(query.programScope === 'store' ? { storeId: query.storeId } : {}),
        };
        const r = await api.GET('/promotions/loyalty/account', {
          signal,
          headers: writeHeaders(s),
          params: { query: params },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const account = parseAccount(r.data);
        verifyAccountMatchesQuery(account, query.programScope, query.personId, query.storeId);
        return account;
      }),

    earnLoyaltyPoints: (s: Session, b: EarnLoyaltyPointsInput) =>
      bounded(async (signal) => {
        checkLoyaltyBase(b);
        if (!storeId(b.points)) throw new ServiceError(400);
        const r = await api.POST('/promotions/loyalty/earn', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result = parseMutationResult(r.data);
        verifyMutationMatches(result, b, 'earn', b.points);
        return result;
      }),

    redeemLoyaltyPoints: (s: Session, b: RedeemLoyaltyPointsInput) =>
      bounded(async (signal) => {
        checkLoyaltyBase(b);
        if (!storeId(b.points)) throw new ServiceError(400);
        const r = await api.POST('/promotions/loyalty/redeem', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result = parseMutationResult(r.data);
        verifyMutationMatches(result, b, 'redeem', -b.points);
        return result;
      }),

    reverseLoyaltyPoints: (s: Session, b: ReverseLoyaltyPointsInput) =>
      bounded(async (signal) => {
        checkLoyaltyBase(b);
        if (!signedNonZeroInt(b.pointsDelta)) throw new ServiceError(400);
        const r = await api.POST('/promotions/loyalty/reverse', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result = parseMutationResult(r.data);
        verifyMutationMatches(result, b, 'reverse', b.pointsDelta);
        return result;
      }),

    reserveCampaignBudget: (s: Session, b: ReserveCampaignBudgetInput) =>
      bounded(async (signal) => {
        checkBudgetInput(b);
        const r = await api.POST('/promotions/campaigns/budget/reserve', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result = parseBudgetResult(r.data);
        verifyBudgetMatches(result, b, 'reserve');
        return result;
      }),

    releaseCampaignBudget: (s: Session, b: ReleaseCampaignBudgetInput) =>
      bounded(async (signal) => {
        checkBudgetInput(b);
        const r = await api.POST('/promotions/campaigns/budget/release', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result = parseBudgetResult(r.data);
        verifyBudgetMatches(result, b, 'release');
        return result;
      }),
  };
}

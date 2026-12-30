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
export type LoyaltyAccountPage = Schemas['LoyaltyAccountPage'];
export type CampaignBudgetPool = Schemas['CampaignBudgetPool'];
export type CampaignBudgetReservation = Schemas['CampaignBudgetReservation'];
export type CampaignBudgetResult = Schemas['CampaignBudgetResult'];
export type ReserveCampaignBudgetInput = Schemas['CampaignBudgetMutationInput'];
export type ReleaseCampaignBudgetInput = Schemas['CampaignBudgetMutationInput'];

const invalid = (): never => {
  throw new ServiceError(503);
};

const uuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();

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

function parseAccountPage(v: unknown, beforeId?: number): LoyaltyAccountPage {
  if (!record(v) || Object.keys(v).length !== 2 || !Array.isArray(v.accounts) ||
      v.accounts.length > 100 || (v.nextBeforeId !== null && !storeId(v.nextBeforeId))) return invalid();
  const accounts = v.accounts.map(parseAccount);
  const scopes = new Set<string>();
  let previous = beforeId;
  const person = accounts[0]?.personId;
  for (const account of accounts) {
    const scope = `${account.programScope}:${account.storeId ?? 0}`;
    if (account.personId !== person || (previous !== undefined && account.id >= previous) || scopes.has(scope)) return invalid();
    previous = account.id;
    scopes.add(scope);
  }
  if (v.nextBeforeId !== null && (accounts.length !== 100 || v.nextBeforeId !== previous)) return invalid();
  return { accounts, nextBeforeId: v.nextBeforeId as number | null };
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
    readMyLoyaltyAccounts: (s: Session, beforeId?: number) =>
      bounded(async (signal) => {
        if (beforeId !== undefined && !storeId(beforeId)) throw new ServiceError(400);
        const r = await api.GET('/promotions/loyalty/my-accounts', {
          signal,
          headers: writeHeaders(s),
          params: { query: { beforeId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAccountPage(r.data, beforeId);
      }),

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

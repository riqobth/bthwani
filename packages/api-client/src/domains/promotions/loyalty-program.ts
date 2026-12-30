import type { ClientContext } from '../../client-context';
import type { Session } from '../identity/contracts';
import type { components } from '../../generated/api.generated';
import { ServiceError } from '../../service-error';
import { isNonNilUuid, isTimestamp, record, storeId, validCurrencyCode } from '../../validation/primitives';

export type LoyaltyProgram = components['schemas']['LoyaltyProgram'];
export type LoyaltyProgramUpdate = components['schemas']['LoyaltyProgramUpdate'];

function parseProgram(v: unknown, expectedStore?: number): LoyaltyProgram {
  if (!record(v) || Object.keys(v).length !== 12 || !isNonNilUuid(v.requestId) || !storeId(v.id) || !storeId(v.revision) ||
    typeof v.active !== 'boolean' || !validCurrencyCode(v.currency) || !storeId(v.pointsPerUnit) ||
    !storeId(v.eligibleMinorPerUnit) || !isTimestamp(v.createdAt) ||
    (expectedStore === undefined
      ? v.programScope !== 'platform' || v.storeId !== null || v.fundingParty !== 'platform'
      : v.programScope !== 'store' || v.storeId !== expectedStore || v.fundingParty !== 'store') ||
    !Array.isArray(v.eligibleStoreIds) || v.eligibleStoreIds.length < 1 || v.eligibleStoreIds.length > 1000 ||
    !v.eligibleStoreIds.every(storeId) || new Set(v.eligibleStoreIds).size !== v.eligibleStoreIds.length ||
    (expectedStore !== undefined && (v.eligibleStoreIds.length !== 1 || v.eligibleStoreIds[0] !== expectedStore))) {
    throw new ServiceError(503);
  }
  return v as LoyaltyProgram;
}

function checkUpdate(body: LoyaltyProgramUpdate, expectedStore?: number) {
  if (!record(body) || !isNonNilUuid(body.requestId) || body.fundingParty !== (expectedStore === undefined ? 'platform' : 'store') || !Number.isSafeInteger(body.expectedRevision) || body.expectedRevision < 0 ||
    typeof body.active !== 'boolean' || !validCurrencyCode(body.currency) || !storeId(body.pointsPerUnit) ||
    !storeId(body.eligibleMinorPerUnit) || !Array.isArray(body.eligibleStoreIds) ||
    body.eligibleStoreIds.length < 1 || body.eligibleStoreIds.length > 1000 ||
    !body.eligibleStoreIds.every(storeId) || new Set(body.eligibleStoreIds).size !== body.eligibleStoreIds.length ||
    (expectedStore !== undefined && (body.eligibleStoreIds.length !== 1 || body.eligibleStoreIds[0] !== expectedStore))) {
    throw new ServiceError(400);
  }
}

export function loyaltyProgramOperations({ api, writeHeaders, bounded }: ClientContext) {
  return {
    readPlatformLoyaltyProgram: (s: Session) => bounded(async signal => {
      const r = await api.GET('/promotions/loyalty/platform-program', { signal, headers: writeHeaders(s) });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseProgram(r.data);
    }),
    writePlatformLoyaltyProgram: (s: Session, body: LoyaltyProgramUpdate) => bounded(async signal => {
      checkUpdate(body);
      const r = await api.PUT('/promotions/loyalty/platform-program', { signal, headers: writeHeaders(s), body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseProgram(r.data);
    }),
    readStoreLoyaltyProgram: (s: Session, id: number) => bounded(async signal => {
      if (!storeId(id)) throw new ServiceError(400);
      const r = await api.GET('/stores/{id}/loyalty-program', { signal, headers: writeHeaders(s), params: { path: { id } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseProgram(r.data, id);
    }),
    writeStoreLoyaltyProgram: (s: Session, id: number, body: LoyaltyProgramUpdate) => bounded(async signal => {
      if (!storeId(id)) throw new ServiceError(400);
      checkUpdate(body, id);
      const r = await api.PUT('/stores/{id}/loyalty-program', { signal, headers: writeHeaders(s), params: { path: { id } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseProgram(r.data, id);
    }),
  };
}

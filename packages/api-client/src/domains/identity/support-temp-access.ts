import type { ClientContext } from '../../client-context';
import type { Session } from './contracts';
import type { components } from '../../generated/api.generated.ts';
import { ServiceError } from '../../service-error';
import { isNonNilUuid, isTimestamp, record, storeId, trimmedText } from '../../validation/primitives';

type Schemas = components['schemas'];
export type SupportTempAccessScopeKind = Schemas['SupportTempAccessScopeKind'];
export type SupportTempAccessGrant = Schemas['SupportTempAccessGrant'];
export type GrantSupportTempAccessInput = Schemas['GrantSupportTempAccessInput'];
export type RevokeSupportTempAccessInput = Schemas['RevokeSupportTempAccessInput'];

const MIN_TTL_SECONDS = 60;
const MAX_TTL_SECONDS = 14400;
const SCOPE_KINDS: ReadonlySet<string> = new Set(['account', 'order', 'store']);
const GRANT_STATES: ReadonlySet<string> = new Set(['active', 'expired', 'revoked']);

const invalid = (): never => {
  throw new ServiceError(503);
};

const uuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();
const scopeKind = (v: unknown): v is SupportTempAccessScopeKind =>
  typeof v === 'string' && SCOPE_KINDS.has(v);
const ttlSeconds = (v: unknown): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v >= MIN_TTL_SECONDS && v <= MAX_TTL_SECONDS;

function checkReason(v: unknown, status: number): string {
  if (typeof v !== 'string' || v.includes('\uFFFD')) throw new ServiceError(status);
  return trimmedText(v, 240, status);
}

function checkPositiveId(v: unknown, status = 400): asserts v is number {
  if (!storeId(v)) throw new ServiceError(status);
}

function parseGrant(v: unknown): SupportTempAccessGrant {
  if (
    !record(v) ||
    Object.keys(v).length !== 14 ||
    !storeId(v.id) ||
    !uuid(v.requestId) ||
    !storeId(v.supportPersonId) ||
    !storeId(v.targetPersonId) ||
    !storeId(v.grantedByPersonId) ||
    !scopeKind(v.scopeKind) ||
    !storeId(v.scopeId) ||
    v.readOnly !== true ||
    !isTimestamp(v.expiresAt) ||
    (v.revokedAt !== null && !isTimestamp(v.revokedAt)) ||
    !storeId(v.revision) ||
    typeof v.state !== 'string' ||
    !GRANT_STATES.has(v.state) ||
    !isTimestamp(v.createdAt)
  ) {
    return invalid();
  }
  try {
    checkReason(v.reason, 503);
  } catch {
    return invalid();
  }
  if ((v.state === 'revoked') !== (v.revokedAt !== null)) {
    return invalid();
  }
  if (Date.parse(v.expiresAt) <= Date.parse(v.createdAt)) {
    return invalid();
  }
  return v as SupportTempAccessGrant;
}

export function supportTempAccessOperations({ api, writeHeaders, bounded }: ClientContext) {
  return {
    listSupportTempAccess: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET('/identity/support-access', {
          signal,
          headers: writeHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) return invalid();
        return r.data.map(parseGrant);
      }),

    grantSupportTempAccess: (s: Session, b: GrantSupportTempAccessInput) =>
      bounded(async (signal) => {
        if (!record(b) || Object.keys(b).length !== 7 || !uuid(b.requestId)) {
          throw new ServiceError(400);
        }
        checkPositiveId(b.supportPersonId, 400);
        checkPositiveId(b.targetPersonId, 400);
        if (!scopeKind(b.scopeKind)) throw new ServiceError(400);
        checkPositiveId(b.scopeId, 400);
        if (!ttlSeconds(b.ttlSeconds)) throw new ServiceError(400);
        checkReason(b.reason, 400);
        const r = await api.POST('/identity/support-access', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const grant = parseGrant(r.data);
        if (
          grant.requestId !== b.requestId ||
          grant.supportPersonId !== b.supportPersonId ||
          grant.targetPersonId !== b.targetPersonId ||
          grant.scopeKind !== b.scopeKind ||
          grant.scopeId !== b.scopeId ||
          grant.reason !== b.reason
        ) {
          return invalid();
        }
        return grant;
      }),

    verifySupportTempAccess: (s: Session, kind: SupportTempAccessScopeKind, id: number) =>
      bounded(async (signal) => {
        if (!scopeKind(kind)) throw new ServiceError(400);
        checkPositiveId(id, 400);
        const r = await api.GET('/identity/support-access/verify', {
          signal,
          headers: writeHeaders(s),
          params: { query: { scopeKind: kind, scopeId: id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const grant = parseGrant(r.data);
        if (grant.scopeKind !== kind || grant.scopeId !== id || grant.state !== 'active') {
          return invalid();
        }
        return grant;
      }),

    revokeSupportTempAccess: (s: Session, id: number, b: RevokeSupportTempAccessInput) =>
      bounded(async (signal) => {
        checkPositiveId(id, 400);
        if (!record(b) || Object.keys(b).length !== 3 || !uuid(b.requestId)) {
          throw new ServiceError(400);
        }
        checkPositiveId(b.expectedRevision, 400);
        checkReason(b.reason, 400);
        const r = await api.POST('/identity/support-access/{id}/revoke', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const grant = parseGrant(r.data);
        if (grant.id !== id || grant.state !== 'revoked' || grant.revision < b.expectedRevision) {
          return invalid();
        }
        return grant;
      }),
  };
}

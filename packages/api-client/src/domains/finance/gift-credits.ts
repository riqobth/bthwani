import type { ClientContext } from '../../client-context';
import type { Session } from '../identity/contracts';
import type { components } from '../../generated/api.generated.ts';
import { ServiceError } from '../../service-error';
import {
  isNonNilUuid,
  record,
  storeId,
  trimmedText,
  validCurrencyCode,
  validDraftText,
} from '../../validation/primitives';

type Schemas = components['schemas'];
export type GiftCredit = Schemas['GiftCredit'];
export type GiftCreditEvent = Schemas['GiftCreditEvent'];
export type GiftCreditPage = Schemas['GiftCreditPage'];
export type GiftCreditState = GiftCredit['state'];
export type IssueGiftCreditInput = Omit<Schemas['IssueGiftCreditInput'], 'recipientVerified'>;
export type VerifyGiftCreditRecipientInput = Schemas['VerifyGiftCreditRecipientInput'];
export type RedeemGiftCreditInput = Schemas['RedeemGiftCreditInput'];
export type CancelGiftCreditInput = Schemas['CancelGiftCreditInput'];

const MAX_MINOR = 9007199254740991;
const MAX_REASON = 240;
const VALID_STATES: readonly GiftCreditState[] = [
  'pending_recipient_verification',
  'active',
  'partially_redeemed',
  'fully_redeemed',
  'cancelled',
  'exceptional_review',
];

const invalid = (): never => {
  throw new ServiceError(503);
};

const uuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();
const invitationToken = (v: unknown): v is string => typeof v === 'string' && /^[A-Za-z0-9_-]{43}$/.test(v);
const positiveId = (v: unknown): v is number => storeId(v) && v <= MAX_MINOR;
const positiveMinor = (v: unknown): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v >= 1 && v <= MAX_MINOR;
const nonNegativeMinor = (v: unknown): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v >= 0 && v <= MAX_MINOR;
const isoDate = (v: unknown): v is string =>
  typeof v === 'string' && v.length > 0 && !Number.isNaN(Date.parse(v));

function checkReason(v: unknown, status: number): string | null {
  if (v === null || v === undefined) return null;
  if (typeof v !== 'string' || v.includes('\uFFFD') || !validDraftText(v)) {
    throw new ServiceError(status);
  }
  const trimmed = v.trim();
  if (!trimmed) return null;
  return trimmedText(trimmed, MAX_REASON, status);
}

function checkStoreIds(v: unknown, status: number): number[] | null {
  if (v === null || v === undefined) return null;
  if (!Array.isArray(v) || v.length === 0) throw new ServiceError(status);
  for (const item of v) {
    if (!positiveId(item)) throw new ServiceError(status);
  }
  return v as number[];
}

function parseEvent(v: unknown): GiftCreditEvent {
  if (
    !record(v) ||
    !positiveId(v.id) ||
    !uuid(v.requestId) ||
    typeof v.eventKind !== 'string' ||
    !v.eventKind ||
    !positiveId(v.actorPersonId) ||
    !nonNegativeMinor(v.amountMinor) ||
    !nonNegativeMinor(v.remainingAfterMinor) ||
    (v.storeId !== null && !positiveId(v.storeId)) ||
    (v.orderId !== null && !positiveId(v.orderId)) ||
    !isoDate(v.createdAt)
  ) {
    return invalid();
  }
  if (v.reason !== null) {
    try {
      trimmedText(v.reason, MAX_REASON, 503);
    } catch {
      return invalid();
    }
  }
  return v as unknown as GiftCreditEvent;
}

function parseGiftCredit(v: unknown, expectedId?: number): GiftCredit {
  if (!record(v)) return invalid();
  const keys = Object.keys(v);
  const allowedKeys = new Set([
    'id',
    'requestId',
    'payerPersonId',
    'recipientPersonId',
    'recipientVerified',
    'invitationClaimed',
    'amountMinor',
    'remainingMinor',
    'discountMinor',
    'currency',
    'noAutoExpiry',
    'eligibleStoreIds',
    'payerDebited',
    'state',
    'revision',
    'createdAt',
    'updatedAt',
    'events',
  ]);
  for (const k of keys) {
    if (!allowedKeys.has(k)) return invalid();
  }
  if (
    !positiveId(v.id) ||
    (expectedId !== undefined && v.id !== expectedId) ||
    !uuid(v.requestId) ||
    !positiveId(v.payerPersonId) ||
    (v.recipientPersonId !== null && !positiveId(v.recipientPersonId)) ||
    typeof v.recipientVerified !== 'boolean' ||
    typeof v.invitationClaimed !== 'boolean' ||
    !positiveMinor(v.amountMinor) ||
    !nonNegativeMinor(v.remainingMinor) ||
    v.remainingMinor > v.amountMinor ||
    v.discountMinor !== 0 ||
    !validCurrencyCode(v.currency) ||
    v.noAutoExpiry !== true ||
    typeof v.payerDebited !== 'boolean' ||
    !VALID_STATES.includes(v.state as GiftCreditState) ||
    !positiveId(v.revision) ||
    !isoDate(v.createdAt) ||
    !isoDate(v.updatedAt)
  ) {
    return invalid();
  }
  try {
    checkStoreIds(v.eligibleStoreIds, 503);
  } catch {
    return invalid();
  }
  if (v.events !== undefined) {
    if (!Array.isArray(v.events)) return invalid();
    for (const ev of v.events) {
      parseEvent(ev);
    }
  }
  return v as unknown as GiftCredit;
}

function checkId(id: number) {
  if (!positiveId(id)) throw new ServiceError(400);
}

function parseGiftCreditPage(v: unknown, beforeId?: number): GiftCreditPage {
  if (!record(v) || Object.keys(v).length !== 2 || !Array.isArray(v.credits) ||
      v.credits.length > 100 || (v.nextBeforeId !== null && !positiveId(v.nextBeforeId))) return invalid();
  const credits = v.credits.map(item => parseGiftCredit(item));
  let previous = beforeId;
  for (const credit of credits) {
    if (credit.events !== undefined || (previous !== undefined && credit.id >= previous)) return invalid();
    previous = credit.id;
  }
  if (v.nextBeforeId !== null && (credits.length !== 100 || v.nextBeforeId !== previous)) return invalid();
  return { credits, nextBeforeId: v.nextBeforeId as number | null };
}

export function giftCreditOperations({ api, writeHeaders, bounded }: ClientContext) {
  return {
    readMyGiftCredits: (s: Session, beforeId?: number) =>
      bounded(async (signal) => {
        if (beforeId !== undefined && !positiveId(beforeId)) throw new ServiceError(400);
        const r = await api.GET('/finance/gift-credits', {
          signal, headers: writeHeaders(s), params: { query: { beforeId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseGiftCreditPage(r.data, beforeId);
      }),

    issueGiftCredit: (s: Session, b: IssueGiftCreditInput) =>
      bounded(async (signal) => {
        if (
          !record(b) ||
          !uuid(b.requestId) ||
          !positiveMinor(b.amountMinor) ||
          !validCurrencyCode(b.currency)
        ) {
          throw new ServiceError(400);
        }
        if (b.recipientPersonId !== undefined && b.recipientPersonId !== null && !positiveId(b.recipientPersonId)) {
          throw new ServiceError(400);
        }
        if (b.discountMinor !== undefined && b.discountMinor !== 0) {
          throw new ServiceError(400);
        }
        checkStoreIds(b.eligibleStoreIds, 400);
        const r = await api.POST('/finance/gift-credits', {
          signal,
          headers: writeHeaders(s),
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status, r.response.headers?.get("X-Gift-Request-Fenced") === "true");
        const c = parseGiftCredit(r.data);
        if (
          c.requestId !== b.requestId ||
          c.amountMinor !== b.amountMinor ||
          c.currency !== b.currency ||
          c.discountMinor !== 0
        ) {
          return invalid();
        }
        return c;
      }),

    issueGiftCreditInvitation: (s: Session, id: number, requestId: string) =>
      bounded(async (signal) => {
        checkId(id);
        if (!uuid(requestId)) throw new ServiceError(400);
        const r = await api.POST('/finance/gift-credits/{id}/invitation', {
          signal, headers: writeHeaders(s), params: { path: { id } }, body: { requestId },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!record(r.data) || Object.keys(r.data).length !== 1 ||
          (r.data.token !== null && !invitationToken(r.data.token))) return invalid();
        return r.data.token;
      }),

    claimGiftCreditInvitation: (s: Session, token: string) =>
      bounded(async (signal) => {
        if (!invitationToken(token)) throw new ServiceError(400);
        const r = await api.POST('/finance/gift-credit-invitations/claim', {
          signal, headers: writeHeaders(s), body: { token },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!record(r.data) || Object.keys(r.data).length !== 1 || !positiveId(r.data.giftId)) return invalid();
        return r.data.giftId;
      }),

    readGiftCredit: (s: Session, id: number) =>
      bounded(async (signal) => {
        checkId(id);
        const r = await api.GET('/finance/gift-credits/{id}', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseGiftCredit(r.data, id);
      }),

    verifyGiftCreditRecipient: (s: Session, id: number, b: VerifyGiftCreditRecipientInput) =>
      bounded(async (signal) => {
        checkId(id);
        if (!record(b) || !uuid(b.requestId) || !positiveId(b.recipientPersonId)) {
          throw new ServiceError(400);
        }
        const r = await api.POST('/finance/gift-credits/{id}/verify-recipient', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status, r.response.headers?.get("X-Gift-Request-Fenced") === "true");
        const c = parseGiftCredit(r.data, id);
        if (c.recipientPersonId !== b.recipientPersonId || !c.recipientVerified) {
          return invalid();
        }
        return c;
      }),

    redeemGiftCredit: (s: Session, id: number, b: RedeemGiftCreditInput) =>
      bounded(async (signal) => {
        checkId(id);
        if (!record(b) || !uuid(b.requestId) || !positiveMinor(b.amountMinor)) {
          throw new ServiceError(400);
        }
        if (b.storeId !== undefined && b.storeId !== null && !positiveId(b.storeId)) {
          throw new ServiceError(400);
        }
        if (b.orderId !== undefined && b.orderId !== null && !positiveId(b.orderId)) {
          throw new ServiceError(400);
        }
        const r = await api.POST('/finance/gift-credits/{id}/redeem', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status, r.response.headers?.get("X-Gift-Request-Fenced") === "true");
        return parseGiftCredit(r.data, id);
      }),

    cancelGiftCredit: (s: Session, id: number, b: CancelGiftCreditInput) =>
      bounded(async (signal) => {
        checkId(id);
        if (!record(b) || !uuid(b.requestId)) {
          throw new ServiceError(400);
        }
        checkReason(b.reason, 400);
        const r = await api.POST('/finance/gift-credits/{id}/cancel', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: b,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status, r.response.headers?.get("X-Gift-Request-Fenced") === "true");
        const c = parseGiftCredit(r.data, id);
        if (c.state !== 'cancelled' && c.state !== 'exceptional_review') {
          return invalid();
        }
        return c;
      }),
  };
}

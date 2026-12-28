import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated";
import { ServiceError } from "../../service-error";
import {
  isNonNilUuid,
  isTimestamp,
  record,
  storeId,
  trimmedText,
} from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type AccountingPeriod = components["schemas"]["AccountingPeriod"];
export type LockAccountingPeriodInput =
  components["schemas"]["LockAccountingPeriodInput"];
export type PeriodAdjustment = components["schemas"]["PeriodAdjustment"];
export type PostPeriodAdjustmentInput =
  components["schemas"]["PostPeriodAdjustmentInput"];

const PERIOD_KEY = /^[0-9]{4}-(0[1-9]|1[0-2])$/;
const DECIMAL_ID = /^[1-9][0-9]*$/;
const CURRENCY = /^[A-Z]{3}$/;

export function validLockAccountingPeriodInput(
  value: unknown,
): value is LockAccountingPeriodInput {
  if (!record(value)) return false;
  if (!isNonNilUuid(value.requestId)) return false;
  if (typeof value.periodKey !== "string" || !PERIOD_KEY.test(value.periodKey))
    return false;
  if (!isTimestamp(value.startsAt) || !isTimestamp(value.endsAt)) return false;
  if (Date.parse(value.endsAt) <= Date.parse(value.startsAt)) return false;
  if (typeof value.lockNote !== "string") return false;
  try {
    return trimmedText(value.lockNote, 240, 400) === value.lockNote;
  } catch {
    return false;
  }
}

export function validPostPeriodAdjustmentInput(
  value: unknown,
): value is PostPeriodAdjustmentInput {
  if (!record(value)) return false;
  if (!isNonNilUuid(value.requestId)) return false;
  if (
    !storeId(value.originalEntryId) ||
    !storeId(value.debitAccountId) ||
    !storeId(value.creditAccountId) ||
    value.debitAccountId === value.creditAccountId ||
    !storeId(value.amountMinor)
  ) {
    return false;
  }
  if (typeof value.reason !== "string") return false;
  try {
    return trimmedText(value.reason, 240, 400) === value.reason;
  } catch {
    return false;
  }
}

export function parseAccountingPeriod(value: unknown): AccountingPeriod {
  if (
    !record(value) ||
    !storeId(value.id) ||
    typeof value.periodKey !== "string" ||
    !PERIOD_KEY.test(value.periodKey) ||
    !isTimestamp(value.startsAt) ||
    !isTimestamp(value.endsAt) ||
    Date.parse(value.endsAt) <= Date.parse(value.startsAt) ||
    value.status !== "closed" ||
    typeof value.lockedBy !== "string" ||
    !DECIMAL_ID.test(value.lockedBy) ||
    !isTimestamp(value.lockedAt) ||
    !isNonNilUuid(value.requestId)
  ) {
    throw new ServiceError(503);
  }
  const note = trimmedText(value.lockNote, 240, 503);
  if (note !== value.lockNote) throw new ServiceError(503);
  return value as unknown as AccountingPeriod;
}

export function parsePeriodAdjustment(value: unknown): PeriodAdjustment {
  if (
    !record(value) ||
    !storeId(value.id) ||
    !isNonNilUuid(value.requestId) ||
    !storeId(value.entryId) ||
    !storeId(value.originalEntryId) ||
    !storeId(value.closedPeriodId) ||
    !storeId(value.debitAccountId) ||
    !storeId(value.creditAccountId) ||
    value.debitAccountId === value.creditAccountId ||
    typeof value.currency !== "string" ||
    !CURRENCY.test(value.currency) ||
    !storeId(value.amountMinor) ||
    typeof value.postedBy !== "string" ||
    !DECIMAL_ID.test(value.postedBy) ||
    !isTimestamp(value.postedAt)
  ) {
    throw new ServiceError(503);
  }
  const reason = trimmedText(value.reason, 240, 503);
  if (reason !== value.reason) throw new ServiceError(503);
  return value as unknown as PeriodAdjustment;
}

export function accountingPeriodOperations({
  api,
  headers,
  writeHeaders,
  bounded,
}: ClientContext) {
  return {
    operatorAccountingPeriods: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/finance/accounting-periods", {
          signal,
          cache: "no-store",
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseAccountingPeriod);
      }),
    lockOperatorAccountingPeriod: (
      s: Session,
      body: LockAccountingPeriodInput,
    ) =>
      bounded(async (signal) => {
        if (!validLockAccountingPeriodInput(body)) throw new ServiceError(400);
        const r = await api.POST("/operator/finance/accounting-periods", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseAccountingPeriod(r.data);
        if (out.requestId !== body.requestId) throw new ServiceError(503);
        return out;
      }),
    operatorPeriodAdjustments: (s: Session, before?: number) =>
      bounded(async (signal) => {
        if (before !== undefined && !storeId(before))
          throw new ServiceError(400);
        const r = await api.GET("/operator/finance/period-adjustments", {
          signal,
          cache: "no-store",
          headers: headers(s),
          params: { query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 100)
          throw new ServiceError(503);
        return r.data.map(parsePeriodAdjustment);
      }),
    postOperatorPeriodAdjustment: (
      s: Session,
      body: PostPeriodAdjustmentInput,
    ) =>
      bounded(async (signal) => {
        if (!validPostPeriodAdjustmentInput(body)) throw new ServiceError(400);
        const r = await api.POST("/operator/finance/period-adjustments", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parsePeriodAdjustment(r.data);
        if (out.requestId !== body.requestId) throw new ServiceError(503);
        return out;
      }),
  };
}

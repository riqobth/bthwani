import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import {
  isNonNilUuid,
  isTimestamp,
  record,
  storeId,
  trimmedText,
} from "../../validation/primitives";
import type { Session } from "../identity/contracts";

type Schemas = components["schemas"];
export type CaptainAppeal = Schemas["CaptainAppeal"];
export type CaptainAppealPage = Schemas["CaptainAppealPage"];
export type CaptainAppealState = Schemas["CaptainAppealState"];
export type CaptainAppealTargetType = Schemas["CaptainAppealTargetType"];
export type SubmitCaptainAppealRequest = Schemas["SubmitCaptainAppealRequest"];
export type ReviewCaptainAppealRequest = Schemas["ReviewCaptainAppealRequest"];

const targetTypes = new Set<string>([
  "rating",
  "decision",
  "delivery_review",
  "ride_decision",
]);
const appealStates = new Set<string>([
  "submitted",
  "under_review",
  "upheld",
  "overturned",
]);
const reviewStates = new Set<string>(["under_review", "upheld", "overturned"]);

function isValidText(v: unknown, max: number): v is string {
  try {
    return !!trimmedText(v, max, 503);
  } catch {
    return false;
  }
}

export function parseCaptainAppeal(value: unknown): CaptainAppeal {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    !storeId(value.captainPersonId) ||
    typeof value.targetType !== "string" ||
    !targetTypes.has(value.targetType) ||
    !isValidText(value.targetRef, 120) ||
    !isValidText(value.originalDecision, 1000) ||
    !isValidText(value.reason, 1000) ||
    typeof value.state !== "string" ||
    !appealStates.has(value.state) ||
    !isTimestamp(value.createdAt) ||
    !isTimestamp(value.updatedAt)
  ) {
    throw new ServiceError(503);
  }
  const resolved = value.state === "upheld" || value.state === "overturned";
  if (resolved) {
    if (
      !isValidText(value.outcomeNote, 1000) ||
      !storeId(value.reviewedBy) ||
      !isTimestamp(value.reviewedAt)
    ) {
      throw new ServiceError(503);
    }
  } else if (
    value.outcomeNote !== null ||
    value.reviewedBy !== null ||
    value.reviewedAt !== null
  ) {
    throw new ServiceError(503);
  }
  return value as CaptainAppeal;
}

function parseCaptainAppealPage(value: unknown, maxLen: number): CaptainAppealPage {
  if (!record(value) || !Array.isArray(value.items) || typeof value.more !== "boolean") {
    throw new ServiceError(503);
  }
  if (value.items.length > maxLen || (value.more && value.items.length !== maxLen)) {
    throw new ServiceError(503);
  }
  const items = value.items.map(parseCaptainAppeal);
  return { items, more: value.more };
}

export function captainAppealOperations({ api, writeHeaders, bounded }: ClientContext) {
  return {
    listCaptainAppeals: (s: Session, before?: number) =>
      bounded(async (signal) => {
        if (before !== undefined && !storeId(before)) throw new ServiceError(400);
        const r = await api.GET("/captain/appeals", {
          signal,
          headers: writeHeaders(s),
          params: { query: before === undefined ? {} : { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainAppealPage(r.data, 20);
      }),
    submitCaptainAppeal: (s: Session, body: SubmitCaptainAppealRequest) =>
      bounded(async (signal) => {
        if (!isNonNilUuid(body.requestId) || !targetTypes.has(body.targetType)) {
          throw new ServiceError(400);
        }
        trimmedText(body.targetRef, 120, 400);
        trimmedText(body.originalDecision, 1000, 400);
        trimmedText(body.reason, 1000, 400);
        const r = await api.POST("/captain/appeals", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainAppeal(r.data);
      }),
    listOperatorCaptainAppeals: (
      s: Session,
      options?: { before?: number; state?: CaptainAppealState },
    ) =>
      bounded(async (signal) => {
        if (options?.before !== undefined && !storeId(options.before)) {
          throw new ServiceError(400);
        }
        if (options?.state !== undefined && !appealStates.has(options.state)) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/operator/support/captain-appeals", {
          signal,
          headers: writeHeaders(s),
          params: {
            query: {
              ...(options?.before !== undefined ? { before: options.before } : {}),
              ...(options?.state !== undefined ? { state: options.state } : {}),
            },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainAppealPage(r.data, 50);
      }),
    reviewOperatorCaptainAppeal: (
      s: Session,
      appealId: number,
      body: ReviewCaptainAppealRequest,
    ) =>
      bounded(async (signal) => {
        if (!storeId(appealId) || !reviewStates.has(body.state)) {
          throw new ServiceError(400);
        }
        if (body.state === "under_review" && body.outcomeNote != null) {
          throw new ServiceError(400);
        }
        if (body.state === "upheld" || body.state === "overturned") {
          trimmedText(body.outcomeNote, 1000, 400);
        }
        const r = await api.POST("/operator/support/captain-appeals/{appealId}/review", {
          signal,
          headers: writeHeaders(s),
          params: { path: { appealId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainAppeal(r.data);
      }),
  };
}

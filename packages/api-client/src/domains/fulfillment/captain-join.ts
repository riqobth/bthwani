import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type CaptainJoinVehicleType = components["schemas"]["CaptainJoinVehicleType"];
export type CaptainJoinStatus = components["schemas"]["CaptainJoinStatus"];
export type CaptainJoinContactChannel = components["schemas"]["CaptainJoinContactChannel"];
export type CaptainJoinContactOutcome = components["schemas"]["CaptainJoinContactOutcome"];
export type CaptainJoinDecision = components["schemas"]["CaptainJoinDecision"];
export type CaptainJoinContactAttempt = components["schemas"]["CaptainJoinContactAttempt"];
export type CaptainJoinRequest = components["schemas"]["CaptainJoinRequest"];
export type CaptainJoinReceipt = components["schemas"]["CaptainJoinReceipt"];
export type SubmitCaptainJoinRequestInput = components["schemas"]["SubmitCaptainJoinRequestBody"];
export type RecordCaptainJoinContactAttemptInput = components["schemas"]["RecordCaptainJoinContactAttemptBody"];
export type DecideCaptainJoinRequestInput = components["schemas"]["DecideCaptainJoinRequestBody"];

const vehicleTypes = new Set<string>(["motorcycle", "car", "van", "bicycle", "other"]);
const statuses = new Set<string>(["new", "contacted", "eligible_for_onboarding", "rejected", "archived"]);
const channels = new Set<string>(["phone", "whatsapp", "sms"]);
const outcomes = new Set<string>(["answered", "no_answer", "invalid_number", "callback_requested"]);
const decisions = new Set<string>(["eligible_for_onboarding", "rejected", "archived"]);
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function parseCaptainJoinContactAttempt(value: unknown): CaptainJoinContactAttempt {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    !storeId(value.operatorPersonId) ||
    typeof value.channel !== "string" ||
    !channels.has(value.channel) ||
    typeof value.outcome !== "string" ||
    !outcomes.has(value.outcome) ||
    (value.note !== null && typeof value.note !== "string") ||
    typeof value.createdAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as CaptainJoinContactAttempt;
}

export function parseCaptainJoinRequest(value: unknown): CaptainJoinRequest {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    typeof value.fullName !== "string" ||
    typeof value.phone !== "string" ||
    typeof value.city !== "string" ||
    !["delivery","passenger",null].includes(value.requestedService as string|null) ||
    typeof value.vehicleType !== "string" ||
    !vehicleTypes.has(value.vehicleType) ||
    (value.experienceNote !== null && typeof value.experienceNote !== "string") ||
    typeof value.purposeAcknowledged !== "boolean" ||
    typeof value.status !== "string" ||
    !statuses.has(value.status) ||
    typeof value.revision !== "number" ||
    !Number.isInteger(value.revision) ||
    value.revision < 1 ||
    (value.decidedByPersonId !== null && !storeId(value.decidedByPersonId)) ||
    (value.decidedAt !== null && typeof value.decidedAt !== "string") ||
    (value.decisionNote !== null && typeof value.decisionNote !== "string") ||
    typeof value.createdAt !== "string" ||
    typeof value.updatedAt !== "string" ||
    !Array.isArray(value.contactAttempts)
  ) {
    throw new ServiceError(503);
  }
  return {
    ...(value as Omit<CaptainJoinRequest, "contactAttempts">),
    contactAttempts: value.contactAttempts.map(parseCaptainJoinContactAttempt),
  };
}

export function parseCaptainJoinReceipt(value: unknown): CaptainJoinReceipt {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    typeof value.status !== "string" ||
    !statuses.has(value.status) ||
    typeof value.createdAt !== "string" ||
    value.nextStep !== "awaiting_operations_review"
  ) {
    throw new ServiceError(503);
  }
  return value as CaptainJoinReceipt;
}

export function captainJoinOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    submitCaptainJoinRequest: (input: SubmitCaptainJoinRequestInput) =>
      bounded(async (signal) => {
        if (
          !uuidPattern.test(input.requestId) ||
          input.fullName.trim().length < 2 ||
          input.phone.trim().length < 6 ||
          input.city.trim().length < 2 ||
          !vehicleTypes.has(input.vehicleType) ||
          !["delivery","passenger"].includes(input.requestedService) ||
          input.purposeAcknowledged !== true
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/captains/join-requests", {
          signal,
          body: {
            requestId: input.requestId,
            fullName: input.fullName.trim(),
            phone: input.phone.trim(),
            city: input.city.trim(),
            vehicleType: input.vehicleType,
            requestedService: input.requestedService,
            ...(input.experienceNote?.trim()
              ? { experienceNote: input.experienceNote.trim() }
              : {}),
            purposeAcknowledged: true,
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainJoinReceipt(r.data);
      }),
    operatorCaptainJoinRequests: (
      s: Session,
      status?: CaptainJoinStatus,
      limit = 50,
    ) =>
      bounded(async (signal) => {
        if (
          (status !== undefined && !statuses.has(status)) ||
          !Number.isInteger(limit) ||
          limit < 1 ||
          limit > 100
        ) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/captains/join-requests", {
          signal,
          headers: headers(s),
          params: { query: { status, limit } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCaptainJoinRequest);
      }),
    recordCaptainJoinContactAttempt: (
      s: Session,
      joinRequestId: number,
      input: RecordCaptainJoinContactAttemptInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(joinRequestId) ||
          !Number.isInteger(input.expectedRevision) ||
          input.expectedRevision < 1 ||
          !channels.has(input.channel) ||
          !outcomes.has(input.outcome)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/captains/join-requests/{joinRequestId}/contact-attempts",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { joinRequestId } },
            body: {
              expectedRevision: input.expectedRevision,
              channel: input.channel,
              outcome: input.outcome,
              ...(input.note?.trim() ? { note: input.note.trim() } : {}),
            },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainJoinRequest(r.data);
      }),
    decideCaptainJoinRequest: (
      s: Session,
      joinRequestId: number,
      input: DecideCaptainJoinRequestInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(joinRequestId) ||
          !Number.isInteger(input.expectedRevision) ||
          input.expectedRevision < 1 ||
          !decisions.has(input.decision) ||
          (input.decision === "rejected" && !input.note?.trim())
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/captains/join-requests/{joinRequestId}/decision",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { joinRequestId } },
            body: {
              expectedRevision: input.expectedRevision,
              decision: input.decision,
              ...(input.note?.trim() ? { note: input.note.trim() } : {}),
            },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainJoinRequest(r.data);
      }),
  };
}

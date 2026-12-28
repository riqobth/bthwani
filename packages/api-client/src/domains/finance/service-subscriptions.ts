import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type SubscriptionInvoice = components["schemas"]["SubscriptionInvoice"];
export type ServiceSubscription = components["schemas"]["ServiceSubscription"];

export interface CreateServiceSubscriptionInput {
  requestId: string;
  subscriberKind: "store" | "customer";
  subscriberId: number;
  planCode: string;
  planLabel: string;
  currency: string;
  priceMinor: number;
  gracePeriodDays?: number;
}

const currencyPattern = /^[A-Z]{3}$/;
const planCodePattern = /^[a-z0-9][a-z0-9_-]*$/;
const entitlementStates = new Set([
  "active",
  "grace_period",
  "suspended",
  "cancelled",
]);
const invoiceStates = new Set(["open", "past_due", "paid", "void"]);

function hasControlChar(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return false;
}

export function validSubscriptionReason(raw: unknown): raw is string {
  if (typeof raw !== "string") return false;
  const trimmed = raw.trim();
  return trimmed.length >= 3 && trimmed.length <= 240 && !hasControlChar(trimmed);
}

export function parseSubscriptionInvoice(value: unknown): SubscriptionInvoice {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    !storeId(value.subscriptionId) ||
    typeof value.periodStart !== "string" ||
    typeof value.periodEnd !== "string" ||
    typeof value.amountMinor !== "number" ||
    !Number.isSafeInteger(value.amountMinor) ||
    value.amountMinor < 0 ||
    typeof value.currency !== "string" ||
    !currencyPattern.test(value.currency) ||
    typeof value.invoiceState !== "string" ||
    !invoiceStates.has(value.invoiceState) ||
    typeof value.dueAt !== "string" ||
    (value.paidAt !== null && typeof value.paidAt !== "string") ||
    (value.pastDueAt !== null && typeof value.pastDueAt !== "string") ||
    (value.voidedAt !== null && typeof value.voidedAt !== "string") ||
    (value.failureReason !== null && typeof value.failureReason !== "string") ||
    typeof value.createdAt !== "string" ||
    typeof value.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as SubscriptionInvoice;
}

export function parseServiceSubscription(value: unknown): ServiceSubscription {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    (value.subscriberKind !== "store" && value.subscriberKind !== "customer") ||
    !storeId(value.subscriberId) ||
    typeof value.planCode !== "string" ||
    !planCodePattern.test(value.planCode) ||
    typeof value.planLabel !== "string" ||
    typeof value.currency !== "string" ||
    !currencyPattern.test(value.currency) ||
    typeof value.priceMinor !== "number" ||
    !Number.isSafeInteger(value.priceMinor) ||
    value.priceMinor < 0 ||
    typeof value.entitlementState !== "string" ||
    !entitlementStates.has(value.entitlementState) ||
    typeof value.entitlementActive !== "boolean" ||
    typeof value.gracePeriodDays !== "number" ||
    !Number.isInteger(value.gracePeriodDays) ||
    value.gracePeriodDays < 1 ||
    value.gracePeriodDays > 60 ||
    typeof value.currentPeriodStart !== "string" ||
    typeof value.currentPeriodEnd !== "string" ||
    (value.graceEndsAt !== null && typeof value.graceEndsAt !== "string") ||
    typeof value.revision !== "number" ||
    !Number.isInteger(value.revision) ||
    value.revision < 1 ||
    typeof value.createdAt !== "string" ||
    typeof value.updatedAt !== "string" ||
    !Array.isArray(value.invoices)
  ) {
    throw new ServiceError(503);
  }
  value.invoices.forEach(parseSubscriptionInvoice);
  return value as ServiceSubscription;
}

export function serviceSubscriptionOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    listServiceSubscriptions: (s: Session, limit = 30, before?: number) =>
      bounded(async (signal) => {
        if (!Number.isInteger(limit) || limit < 1 || limit > 100 || (before !== undefined && (!Number.isSafeInteger(before) || before < 1))) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/operator/finance/subscriptions", {
          signal,
          headers: headers(s),
          params: { query: { limit, before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseServiceSubscription);
      }),
    createServiceSubscription: (
      s: Session,
      input: CreateServiceSubscriptionInput,
    ) =>
      bounded(async (signal) => {
        if (
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(input.requestId) ||
          input.requestId === '00000000-0000-0000-0000-000000000000' ||
          !storeId(input.subscriberId) ||
          !planCodePattern.test(input.planCode.trim()) ||
          !currencyPattern.test(input.currency) ||
          !Number.isSafeInteger(input.priceMinor) ||
          input.priceMinor < 0 ||
          (input.gracePeriodDays !== undefined &&
            (!Number.isInteger(input.gracePeriodDays) ||
              input.gracePeriodDays < 1 ||
              input.gracePeriodDays > 60))
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/finance/subscriptions", {
          signal,
          headers: writeHeaders(s),
          body: {
            ...input,
            planCode: input.planCode.trim(),
            planLabel: input.planLabel.trim(),
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceSubscription(r.data);
      }),
    markSubscriptionInvoicePastDue: (
      s: Session,
      invoiceId: number,
      failureReason: string,
    ) =>
      bounded(async (signal) => {
        if (!storeId(invoiceId) || !validSubscriptionReason(failureReason)) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/operator/finance/subscription-invoices/{invoiceId}/past-due",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { invoiceId } },
            body: { failureReason: failureReason.trim() },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceSubscription(r.data);
      }),
    markSubscriptionInvoicePaid: (s: Session, invoiceId: number) =>
      bounded(async (signal) => {
        if (!storeId(invoiceId)) throw new ServiceError(400);
        const r = await api.POST(
          "/operator/finance/subscription-invoices/{invoiceId}/paid",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { invoiceId } },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceSubscription(r.data);
      }),
    suspendExpiredGraceSubscription: (
      s: Session,
      subscriptionId: number,
      expectedRevision: number,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(subscriptionId) ||
          !Number.isInteger(expectedRevision) ||
          expectedRevision < 1
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/operator/finance/subscriptions/{subscriptionId}/suspend-expired-grace",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { subscriptionId } },
            body: { expectedRevision },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceSubscription(r.data);
      }),
  };
}

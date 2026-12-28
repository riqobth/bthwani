import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type ProviderReconciliationDiscrepancy =
  components["schemas"]["ProviderReconciliationDiscrepancy"];
export type ProviderReconciliationRun =
  components["schemas"]["ProviderReconciliationRun"];
export type RunProviderReconciliationInput =
  components["schemas"]["RunProviderReconciliationInput"];

const datePattern = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const currencyPattern = /^[A-Z]{3}$/;
const providers = new Set(["all", "synthetic-a", "synthetic-b"]);
const discProviders = new Set(["synthetic-a", "synthetic-b"]);
const discKinds = new Set([
  "stale_pending_payout",
  "payout_ledger_mismatch",
  "stale_pending_topup",
  "topup_ledger_mismatch",
]);

function hasControlChar(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return false;
}

export function validReconciliationNote(raw: unknown): raw is string {
  if (typeof raw !== "string") return false;
  const trimmed = raw.trim();
  return trimmed.length >= 3 && trimmed.length <= 300 && !hasControlChar(trimmed);
}

export function parseProviderReconciliationDiscrepancy(
  value: unknown,
): ProviderReconciliationDiscrepancy {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    !storeId(value.runId) ||
    typeof value.provider !== "string" ||
    !discProviders.has(value.provider) ||
    (value.flowKind !== "payout" && value.flowKind !== "topup") ||
    typeof value.referenceKey !== "string" ||
    typeof value.discrepancyKind !== "string" ||
    !discKinds.has(value.discrepancyKind) ||
    typeof value.currency !== "string" ||
    !currencyPattern.test(value.currency) ||
    typeof value.expectedMinor !== "number" ||
    !Number.isSafeInteger(value.expectedMinor) ||
    value.expectedMinor < 0 ||
    typeof value.ledgerMinor !== "number" ||
    !Number.isSafeInteger(value.ledgerMinor) ||
    value.ledgerMinor < 0 ||
    typeof value.detail !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as ProviderReconciliationDiscrepancy;
}

export function parseProviderReconciliationRun(
  value: unknown,
): ProviderReconciliationRun {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    typeof value.runDate !== "string" ||
    !datePattern.test(value.runDate) ||
    typeof value.provider !== "string" ||
    !providers.has(value.provider) ||
    (value.triggerKind !== "scheduled_daily" &&
      value.triggerKind !== "operator_manual") ||
    typeof value.checkedPayouts !== "number" ||
    !Number.isInteger(value.checkedPayouts) ||
    value.checkedPayouts < 0 ||
    typeof value.checkedTopups !== "number" ||
    !Number.isInteger(value.checkedTopups) ||
    value.checkedTopups < 0 ||
    typeof value.discrepancyCount !== "number" ||
    !Number.isInteger(value.discrepancyCount) ||
    value.discrepancyCount < 0 ||
    (value.status !== "clean" && value.status !== "discrepancies_found") ||
    typeof value.createdAt !== "string" ||
    !Array.isArray(value.discrepancies)
  ) {
    throw new ServiceError(503);
  }
  value.discrepancies.forEach(parseProviderReconciliationDiscrepancy);
  return value as ProviderReconciliationRun;
}

export function providerReconciliationOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    listProviderReconciliationRuns: (s: Session, limit = 20) =>
      bounded(async (signal) => {
        if (!Number.isInteger(limit) || limit < 1 || limit > 50) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/operator/finance/provider-reconciliation/runs", {
          signal,
          headers: headers(s),
          params: { query: { limit } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseProviderReconciliationRun);
      }),
    runProviderReconciliation: (
      s: Session,
      input: RunProviderReconciliationInput,
    ) =>
      bounded(async (signal) => {
        if (
          !providers.has(input.provider) ||
          (input.runDate !== undefined && !datePattern.test(input.runDate))
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/finance/provider-reconciliation/runs", {
          signal,
          headers: writeHeaders(s),
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseProviderReconciliationRun(r.data);
      }),
    acknowledgeProviderReconciliationDiscrepancy: (
      s: Session,
      id: number,
      note: string,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validReconciliationNote(note)) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/operator/finance/provider-reconciliation/discrepancies/{id}/acknowledge",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id } },
            body: { note: note.trim() },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseProviderReconciliationDiscrepancy(r.data);
      }),
  };
}

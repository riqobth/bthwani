import type { ClientContext } from "../../client-context";
import { ServiceError } from "../../service-error";
import type { Session } from "../identity/contracts";
import type {
  AccountingBookSummary,
  AccountingCashbox,
  AccountingCreateCashboxRequest,
  AccountingCreatePartyRequest,
  AccountingEmployeeWageSummary,
  AccountingEntry,
  AccountingEntryPage,
  AccountingParty,
  AccountingPostEntryRequest,
  AccountingReverseEntryRequest,
} from "./contracts";

export interface AccountingQuery {
  currency?: string;
  period?: string;
  kind?: string;
  after?: number;
}

function fail(status = 502): never {
  throw new ServiceError(status);
}

function assertScope(data: unknown, expected: "merchant_private" | "company"): asserts data is AccountingBookSummary {
  if (!data || typeof data !== "object") fail(503);
  if ((data as AccountingBookSummary).scope !== expected) fail(502);
}

function assertEntryPage(data: unknown): asserts data is AccountingEntryPage {
  if (!data || typeof data !== "object" || !Array.isArray((data as AccountingEntryPage).items)) fail(503);
}

export function accountingOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;

  return {
    // --- Merchant private book ---
    getMyAccountingSummary: (session: Session, query: { currency?: string; period?: string } = {}): Promise<AccountingBookSummary> =>
      bounded(async (signal) => {
        const r = await api.GET("/me/accounting/summary", { signal, cache: "no-store", headers: headers(session), params: { query } });
        if (!r.response.ok) fail(r.response.status);
        assertScope(r.data, "merchant_private");
        return r.data;
      }),

    listMyAccountingEntries: (session: Session, query: AccountingQuery = {}): Promise<AccountingEntryPage> =>
      bounded(async (signal) => {
        const r = await api.GET("/me/accounting/entries", { signal, cache: "no-store", headers: headers(session), params: { query } });
        if (!r.response.ok) fail(r.response.status);
        assertEntryPage(r.data);
        return r.data;
      }),

    createMyAccountingParty: (session: Session, body: AccountingCreatePartyRequest): Promise<AccountingParty> =>
      bounded(async (signal) => {
        const r = await api.POST("/me/accounting/parties", { signal, headers: writeHeaders(session), body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    createMyAccountingCashbox: (session: Session, body: AccountingCreateCashboxRequest): Promise<AccountingCashbox> =>
      bounded(async (signal) => {
        const r = await api.POST("/me/accounting/cashboxes", { signal, headers: writeHeaders(session), body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    postMyAccountingEntry: (session: Session, body: AccountingPostEntryRequest): Promise<AccountingEntry> =>
      bounded(async (signal) => {
        const r = await api.POST("/me/accounting/entries", { signal, headers: writeHeaders(session), body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    reverseMyAccountingEntry: (session: Session, id: number, body: AccountingReverseEntryRequest): Promise<AccountingEntry> =>
      bounded(async (signal) => {
        const r = await api.POST("/me/accounting/entries/{id}/reverse", { signal, headers: writeHeaders(session), params: { path: { id } }, body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    // --- Company internal finance (Operator only) ---
    getCompanyAccountingSummary: (session: Session, query: { currency?: string; period?: string } = {}): Promise<AccountingBookSummary> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/company/accounting/summary", { signal, cache: "no-store", headers: headers(session), params: { query } });
        if (!r.response.ok) fail(r.response.status);
        assertScope(r.data, "company");
        return r.data;
      }),

    listCompanyAccountingEntries: (session: Session, query: AccountingQuery = {}): Promise<AccountingEntryPage> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/company/accounting/entries", { signal, cache: "no-store", headers: headers(session), params: { query } });
        if (!r.response.ok) fail(r.response.status);
        assertEntryPage(r.data);
        return r.data;
      }),

    createCompanyAccountingParty: (session: Session, body: AccountingCreatePartyRequest): Promise<AccountingParty> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/accounting/parties", { signal, headers: writeHeaders(session), body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    createCompanyAccountingCashbox: (session: Session, body: AccountingCreateCashboxRequest): Promise<AccountingCashbox> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/accounting/cashboxes", { signal, headers: writeHeaders(session), body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    postCompanyAccountingEntry: (session: Session, body: AccountingPostEntryRequest): Promise<AccountingEntry> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/accounting/entries", { signal, headers: writeHeaders(session), body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    reverseCompanyAccountingEntry: (session: Session, id: number, body: AccountingReverseEntryRequest): Promise<AccountingEntry> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/company/accounting/entries/{id}/reverse", { signal, headers: writeHeaders(session), params: { path: { id } }, body });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    getCompanyEmployeeWageSummary: (session: Session, employeeId: number, query: { currency?: string; period?: string } = {}): Promise<AccountingEmployeeWageSummary> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/company/accounting/employees/{id}/wages", { signal, cache: "no-store", headers: headers(session), params: { path: { id: employeeId }, query } });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || !Array.isArray(r.data.byCurrency)) fail(503);
        return r.data;
      }),
  };
}

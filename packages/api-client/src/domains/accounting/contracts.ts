import type { components } from "../../generated/api.generated";

export type AccountingParty = components["schemas"]["AccountingParty"];
export type AccountingPartyKind = AccountingParty["kind"];
export type AccountingCashbox = components["schemas"]["AccountingCashbox"];
export type AccountingCashboxKind = AccountingCashbox["kind"];
export type AccountingCurrencyTotals =
  components["schemas"]["AccountingCurrencyTotals"];
export type AccountingBookSummary =
  components["schemas"]["AccountingBookSummary"];
export type AccountingEntry = components["schemas"]["AccountingEntry"];
export type AccountingEntryKind = AccountingEntry["entryKind"];
export type AccountingEntryPage = components["schemas"]["AccountingEntryPage"];
export type AccountingCreatePartyRequest =
  components["schemas"]["AccountingCreatePartyRequest"];
export type AccountingCreateCashboxRequest =
  components["schemas"]["AccountingCreateCashboxRequest"];
export type AccountingPostEntryRequest =
  components["schemas"]["AccountingPostEntryRequest"];
export type AccountingReverseEntryRequest =
  components["schemas"]["AccountingReverseEntryRequest"];
export type AccountingEmployeeWageCurrency =
  components["schemas"]["AccountingEmployeeWageCurrency"];
export type AccountingEmployeeWageSummary =
  components["schemas"]["AccountingEmployeeWageSummary"];
export type AccountingAllocation =
  components["schemas"]["AccountingAllocation"];
export type AccountingAllocationList =
  components["schemas"]["AccountingAllocationList"];
export type AccountingAllocateRequest =
  components["schemas"]["AccountingAllocateRequest"];
export type AccountingReleaseAllocationRequest =
  components["schemas"]["AccountingReleaseAllocationRequest"];
export type AccountingReceiptLink =
  components["schemas"]["AccountingReceiptLink"];
export type AccountingReceiptLinkList =
  components["schemas"]["AccountingReceiptLinkList"];
export type AccountingLinkReceiptRequest =
  components["schemas"]["AccountingLinkReceiptRequest"];

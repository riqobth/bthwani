package accounting

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/accounting/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func toPGUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: [16]byte(id), Valid: id != uuid.Nil}
}

func currencyOrDefault(v *string) string {
	if v == nil {
		return "YER"
	}
	c := strings.ToUpper(strings.TrimSpace(*v))
	if c == "" {
		return "YER"
	}
	return c
}

func optText(v *string) pgtype.Text {
	if v == nil {
		return pgtype.Text{}
	}
	s := strings.TrimSpace(*v)
	if s == "" {
		return pgtype.Text{}
	}
	return pgtype.Text{String: s, Valid: true}
}

func safeOffset(after *int) int32 {
	if after == nil || *after < 0 {
		return 0
	}
	if *after > 1000000 {
		return 1000000
	}
	return int32(*after)
}

func writeResult(w http.ResponseWriter, raw []byte, err error, successStatus int) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 403)
	case "400":
		httpapi.WriteError(w, 400)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(successStatus)
		_, _ = w.Write(raw)
	}
}

func decodeBody(w http.ResponseWriter, r *http.Request, limit int, target any) bool {
	if !httpapi.DecodeJSONBody(r, limit, target) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func marshalPayload(w http.ResponseWriter, body any) ([]byte, bool) {
	raw, err := json.Marshal(body)
	if err != nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	return raw, true
}

func partyMap(req httpapi.AccountingCreatePartyRequest) map[string]any {
	m := map[string]any{
		"kind": string(req.Kind),
		"name": strings.TrimSpace(req.Name),
	}
	if req.Phone != nil {
		m["phone"] = strings.TrimSpace(*req.Phone)
	}
	if req.Notes != nil {
		m["notes"] = *req.Notes
	}
	if req.EmployeeId != nil {
		m["employeeId"] = *req.EmployeeId
	}
	return m
}

func cashboxMap(req httpapi.AccountingCreateCashboxRequest) map[string]any {
	m := map[string]any{
		"name":                strings.TrimSpace(req.Name),
		"kind":                string(req.Kind),
		"currency":            strings.ToUpper(strings.TrimSpace(req.Currency)),
		"openingBalanceMinor": int64(0),
		"openingBalanceKnown": false,
	}
	if req.OpeningBalanceMinor != nil {
		m["openingBalanceMinor"] = *req.OpeningBalanceMinor
	}
	if req.OpeningBalanceKnown != nil {
		m["openingBalanceKnown"] = *req.OpeningBalanceKnown
	}
	return m
}

func entryMap(req httpapi.AccountingPostEntryRequest) map[string]any {
	m := map[string]any{
		"entryKind":   string(req.EntryKind),
		"direction":   string(req.Direction),
		"entryDate":   strings.TrimSpace(req.EntryDate),
		"amountMinor": req.AmountMinor,
		"currency":    strings.ToUpper(strings.TrimSpace(req.Currency)),
	}
	if req.PartyId != nil {
		m["partyId"] = *req.PartyId
	}
	if req.CashboxId != nil {
		m["cashboxId"] = *req.CashboxId
	}
	if req.EmployeeId != nil {
		m["employeeId"] = *req.EmployeeId
	}
	if req.Description != nil {
		m["description"] = *req.Description
	}
	if req.ReferenceCode != nil {
		m["referenceCode"] = strings.TrimSpace(*req.ReferenceCode)
	}
	return m
}

// --- Merchant private book (/me/accounting/*) ---

func (a Accounting) GetMyAccountingSummary(w http.ResponseWriter, r *http.Request, params httpapi.GetMyAccountingSummaryParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.MerchantBookSummary(r.Context(), queries.MerchantBookSummaryParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetPeriod: optText(params.Period),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) ListMyAccountingEntries(w http.ResponseWriter, r *http.Request, params httpapi.ListMyAccountingEntriesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.MerchantEntriesPage(r.Context(), queries.MerchantEntriesPageParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetPeriod: optText(params.Period),
		FilterKind:   optText(params.Kind),
		AfterOffset:  safeOffset(params.After),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) CreateMyAccountingParty(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var req httpapi.AccountingCreatePartyRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, partyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.MerchantCreateParty(r.Context(), queries.MerchantCreatePartyParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) CreateMyAccountingCashbox(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var req httpapi.AccountingCreateCashboxRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, cashboxMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.MerchantCreateCashbox(r.Context(), queries.MerchantCreateCashboxParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(&req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) PostMyAccountingEntry(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var req httpapi.AccountingPostEntryRequest
	if !decodeBody(w, r, 8192, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, entryMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.MerchantPostEntry(r.Context(), queries.MerchantPostEntryParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(&req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) ReverseMyAccountingEntry(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.AccountingReverseEntryRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	reason := ""
	if req.Reason != nil {
		reason = strings.TrimSpace(*req.Reason)
	}
	raw, err := a.queries.MerchantReverseEntry(r.Context(), queries.MerchantReverseEntryParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		TargetEntry:  id,
		ReasonText:   reason,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

// --- Company internal finance (/operator/company/accounting/*) ---

func (a Accounting) GetCompanyAccountingSummary(w http.ResponseWriter, r *http.Request, params httpapi.GetCompanyAccountingSummaryParams) {
	if _, ok := a.requireOperatorPermission(w, r, "company_finance:read"); !ok {
		return
	}
	raw, err := a.queries.CompanyBookSummary(r.Context(), queries.CompanyBookSummaryParams{
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetPeriod: optText(params.Period),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) ListCompanyAccountingEntries(w http.ResponseWriter, r *http.Request, params httpapi.ListCompanyAccountingEntriesParams) {
	if _, ok := a.requireOperatorPermission(w, r, "company_finance:read"); !ok {
		return
	}
	raw, err := a.queries.CompanyEntriesPage(r.Context(), queries.CompanyEntriesPageParams{
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetPeriod: optText(params.Period),
		FilterKind:   optText(params.Kind),
		AfterOffset:  safeOffset(params.After),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) CreateCompanyAccountingParty(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	var req httpapi.AccountingCreatePartyRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, partyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanyCreateParty(r.Context(), queries.CompanyCreatePartyParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) CreateCompanyAccountingCashbox(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	var req httpapi.AccountingCreateCashboxRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, cashboxMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanyCreateCashbox(r.Context(), queries.CompanyCreateCashboxParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(&req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) PostCompanyAccountingEntry(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	var req httpapi.AccountingPostEntryRequest
	if !decodeBody(w, r, 8192, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, entryMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanyPostEntry(r.Context(), queries.CompanyPostEntryParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(&req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) ReverseCompanyAccountingEntry(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.AccountingReverseEntryRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	reason := ""
	if req.Reason != nil {
		reason = strings.TrimSpace(*req.Reason)
	}
	raw, err := a.queries.CompanyReverseEntry(r.Context(), queries.CompanyReverseEntryParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		TargetEntry:  id,
		ReasonText:   reason,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) GetCompanyEmployeeWageSummary(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetCompanyEmployeeWageSummaryParams) {
	if _, ok := a.requireOperatorPermission(w, r, "company_finance:read"); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CompanyEmployeeWageSummary(r.Context(), queries.CompanyEmployeeWageSummaryParams{
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetEmp:    id,
		TargetPeriod: optText(params.Period),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func optBigint(v *int64) pgtype.Int8 {
	if v == nil || *v < 1 {
		return pgtype.Int8{}
	}
	return pgtype.Int8{Int64: *v, Valid: true}
}

func allocateMap(req httpapi.AccountingAllocateRequest) map[string]any {
	m := map[string]any{
		"invoiceEntryId": req.InvoiceEntryId,
		"paymentEntryId": req.PaymentEntryId,
		"amountMinor":    req.AmountMinor,
	}
	if req.Note != nil {
		m["note"] = *req.Note
	}
	return m
}

func receiptLinkMap(req httpapi.AccountingLinkReceiptRequest) map[string]any {
	m := map[string]any{
		"inventoryReceiptRef": strings.TrimSpace(req.InventoryReceiptRef),
	}
	if req.ReceivedNote != nil {
		m["receivedNote"] = *req.ReceivedNote
	}
	if req.LinkedAmountMinor != nil {
		m["linkedAmountMinor"] = *req.LinkedAmountMinor
	}
	return m
}

// --- Merchant allocations & receipt links ---

func (a Accounting) ListMyAccountingAllocations(w http.ResponseWriter, r *http.Request, params httpapi.ListMyAccountingAllocationsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.MerchantListAllocations(r.Context(), queries.MerchantListAllocationsParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(params.Currency),
		FilterEntry:  optBigint(params.EntryId),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) AllocateMyAccountingEntry(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var req httpapi.AccountingAllocateRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, allocateMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.MerchantAllocateEntry(r.Context(), queries.MerchantAllocateEntryParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) ReleaseMyAccountingAllocation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.AccountingReleaseAllocationRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	reason := ""
	if req.Reason != nil {
		reason = strings.TrimSpace(*req.Reason)
	}
	raw, err := a.queries.MerchantReleaseAllocation(r.Context(), queries.MerchantReleaseAllocationParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		TargetAlloc:  id,
		ReasonText:   reason,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) ListMyAccountingReceiptLinks(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ListMyAccountingReceiptLinksParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MerchantListReceiptLinks(r.Context(), queries.MerchantListReceiptLinksParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetEntry:  id,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) LinkMyAccountingReceipt(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.AccountingLinkReceiptRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, receiptLinkMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.MerchantLinkReceipt(r.Context(), queries.MerchantLinkReceiptParams{
		Subject:      toPGUUID(subject),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		TargetEntry:  id,
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

// --- Company allocations & receipt links ---

func (a Accounting) ListCompanyAccountingAllocations(w http.ResponseWriter, r *http.Request, params httpapi.ListCompanyAccountingAllocationsParams) {
	if _, ok := a.requireOperatorPermission(w, r, "company_finance:read"); !ok {
		return
	}
	raw, err := a.queries.CompanyListAllocations(r.Context(), queries.CompanyListAllocationsParams{
		CurrencyCode: currencyOrDefault(params.Currency),
		FilterEntry:  optBigint(params.EntryId),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) AllocateCompanyAccountingEntry(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	var req httpapi.AccountingAllocateRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, allocateMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanyAllocateEntry(r.Context(), queries.CompanyAllocateEntryParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Accounting) ReleaseCompanyAccountingAllocation(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.AccountingReleaseAllocationRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	reason := ""
	if req.Reason != nil {
		reason = strings.TrimSpace(*req.Reason)
	}
	raw, err := a.queries.CompanyReleaseAllocation(r.Context(), queries.CompanyReleaseAllocationParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		TargetAlloc:  id,
		ReasonText:   reason,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) ListCompanyAccountingReceiptLinks(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ListCompanyAccountingReceiptLinksParams) {
	if _, ok := a.requireOperatorPermission(w, r, "company_finance:read"); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CompanyListReceiptLinks(r.Context(), queries.CompanyListReceiptLinksParams{
		CurrencyCode: currencyOrDefault(params.Currency),
		TargetEntry:  id,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Accounting) LinkCompanyAccountingReceipt(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_finance:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.AccountingLinkReceiptRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, receiptLinkMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanyLinkReceipt(r.Context(), queries.CompanyLinkReceiptParams{
		Actor:        toPGUUID(actor),
		CurrencyCode: currencyOrDefault(req.Currency),
		CommandID:    toPGUUID(req.CommandId),
		TargetEntry:  id,
		Body:         body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

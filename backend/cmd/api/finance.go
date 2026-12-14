package main

import (
	"errors"
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeCreditWallet(body io.Reader) (httpapi.CreditWalletInput, bool) {
	var out httpapi.CreditWalletInput
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "requestId", "personId", "amountMinor", "currency")
	if !ok {
		return out, false
	}
	reqStr, okR := fields["requestId"].(string)
	reqID, err := uuid.Parse(reqStr)
	personID, okP := httpapi.ParseStrictInt64(fields["personId"], 1, 9007199254740991)
	amountMinor, okA := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	currency, okC := fields["currency"].(string)
	if !okR || err != nil || reqID == uuid.Nil || len(reqStr) != 36 || !okP || !okA || !okC || !httpapi.ValidCurrencyCodeSyntax(currency) {
		return out, false
	}
	return httpapi.CreditWalletInput{
		RequestId:   reqID,
		PersonId:    personID,
		AmountMinor: amountMinor,
		Currency:    currency,
	}, true
}

func decodeOrderPay(body io.Reader) (httpapi.OrderPayInput, bool) {
	var out httpapi.OrderPayInput
	f, ok := httpapi.DecodeStringFields(body, 4096, "requestId")
	if !ok {
		return out, false
	}
	reqID, err := uuid.Parse(f["requestId"])
	if err != nil || reqID == uuid.Nil || len(f["requestId"]) != 36 {
		return out, false
	}
	return httpapi.OrderPayInput{RequestId: reqID}, true
}

func decodeOrderSettle(body io.Reader) (int32, bool) {
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "commissionBps")
	if !ok {
		return 0, false
	}
	return httpapi.ParseStrictInt32(fields["commissionBps"], 0, 5000)
}

func ledgerEntryFromRow(row financequeries.FinanceEntrySummary) httpapi.LedgerEntrySummary {
	return httpapi.LedgerEntrySummary{
		EntryId:       row.EntryID,
		ReferenceType: httpapi.LedgerEntrySummaryReferenceType(row.ReferenceType),
		ReferenceId:   row.ReferenceID,
		Currency:      row.Currency,
		AmountMinor:   row.AmountMinor,
	}
}

func (a api) respondLedgerEntry(w http.ResponseWriter, r *http.Request, entryID int64) {
	row, err := a.financeQueries.GetLedgerEntrySummary(r.Context(), entryID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, ledgerEntryFromRow(row))
}

func (a api) ListOperatorLedgerAccounts(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.financeQueries.ListOperatorLedgerAccounts(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.LedgerAccount, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.LedgerAccount{
			Id:           v.ID,
			OwnerType:    httpapi.LedgerAccountOwnerType(v.OwnerType),
			OwnerId:      v.OwnerID,
			AccountKind:  httpapi.LedgerAccountAccountKind(v.AccountKind),
			Currency:     v.Currency,
			BalanceMinor: v.BalanceMinor,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) ListOperatorLedgerEntries(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.financeQueries.ListOperatorLedgerEntries(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.LedgerEntrySummary, 0, len(rows))
	for _, v := range rows {
		out = append(out, ledgerEntryFromRow(v))
	}
	httpapi.WriteJSON(w, 200, out)
}

func storeCommissionFromRow(v financequeries.FinanceOperatorStoreCommission) httpapi.StoreCommission {
	return httpapi.StoreCommission{
		StoreId:       v.StoreID,
		StoreName:     v.StoreName,
		CommissionBps: v.CommissionBps,
	}
}

func (a api) ListOperatorStoreCommissions(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.financeQueries.ListOperatorStoreCommissions(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.StoreCommission, 0, len(rows))
	for _, v := range rows {
		out = append(out, storeCommissionFromRow(v))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) SetStoreCommission(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	bps, ok := decodeOrderSettle(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	res, err := a.financeQueries.SetStoreCommission(r.Context(), financequeries.SetStoreCommissionParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:     id,
		Bps:             bps,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case res == -2:
		httpapi.WriteError(w, 403)
	case res == -3:
		httpapi.WriteError(w, 400)
	case res == 0:
		httpapi.WriteError(w, 404)
	default:
		row, err := a.financeQueries.GetOperatorStoreCommission(r.Context(), id)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, storeCommissionFromRow(row))
	}
}

func (a api) ListUnsettledOrders(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.financeQueries.ListUnsettledOrders(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.UnsettledOrder, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.UnsettledOrder{
			OrderId:       v.OrderID,
			StoreId:       v.StoreID,
			Currency:      v.Currency,
			TotalMinor:    v.TotalMinor,
			CommissionBps: v.CommissionBps,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) SettleOrderByPolicy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.financeQueries.SettleOrderByPolicy(r.Context(), financequeries.SettleOrderByPolicyParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder:     id,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == -2:
		httpapi.WriteError(w, 403)
	case entryID == -3:
		httpapi.WriteError(w, 400)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

func (a api) CreditCustomerWallet(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeCreditWallet(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.financeQueries.CreditCustomerWallet(r.Context(), financequeries.CreditCustomerWalletParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetPerson:    input.PersonId,
		RequestKey:      pgtype.UUID{Bytes: input.RequestId, Valid: true},
		CreditAmount:    input.AmountMinor,
		Curr:            input.Currency,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == -2:
		httpapi.WriteError(w, 403)
	case entryID == -3:
		httpapi.WriteError(w, 400)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

func (a api) GetCustomerWallets(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	rows, err := a.financeQueries.ListCustomerWallets(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.WalletBalance, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.WalletBalance{
			AccountId:    v.AccountID,
			Currency:     v.Currency,
			BalanceMinor: v.BalanceMinor,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) GetMerchantWallets(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	rows, err := a.financeQueries.ListMerchantWallets(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.WalletBalance, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.WalletBalance{
			AccountId:    v.AccountID,
			Currency:     v.Currency,
			BalanceMinor: v.BalanceMinor,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) PayCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeOrderPay(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.financeQueries.HoldOrderPayment(r.Context(), financequeries.HoldOrderPaymentParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

func (a api) RefundOrderHold(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.financeQueries.ReleaseOrderHold(r.Context(), financequeries.ReleaseOrderHoldParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

func (a api) SettleStoreOrder(w http.ResponseWriter, r *http.Request, id int64, orderId int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	bps, ok := decodeOrderSettle(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.financeQueries.SettleCompletedOrder(r.Context(), financequeries.SettleCompletedOrderParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:   id,
		TargetOrder:   orderId,
		CommissionBps: bps,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == -3:
		httpapi.WriteError(w, 400)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

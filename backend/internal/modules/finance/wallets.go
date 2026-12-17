package finance

import (
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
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

func (a Finance) CreditCustomerWallet(w http.ResponseWriter, r *http.Request) {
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
	entryID, err := a.queries.CreditCustomerWallet(r.Context(), financequeries.CreditCustomerWalletParams{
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

func (a Finance) GetCustomerWallets(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	rows, err := a.queries.ListCustomerWallets(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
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

func (a Finance) GetMerchantWallets(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	rows, err := a.queries.ListMerchantWallets(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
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

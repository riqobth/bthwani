package finance

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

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

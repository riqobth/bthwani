package finance

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func ledgerEntryFromRow(row financequeries.FinanceEntrySummary) httpapi.LedgerEntrySummary {
	return httpapi.LedgerEntrySummary{
		EntryId:       row.EntryID,
		ReferenceType: httpapi.LedgerEntrySummaryReferenceType(row.ReferenceType),
		ReferenceId:   row.ReferenceID,
		Currency:      row.Currency,
		AmountMinor:   row.AmountMinor,
	}
}

func (a Finance) respondLedgerEntry(w http.ResponseWriter, r *http.Request, entryID int64) {
	row, err := a.queries.GetLedgerEntrySummary(r.Context(), entryID)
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

func (a Finance) ListOperatorLedgerAccounts(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListOperatorLedgerAccounts(r.Context())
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

func (a Finance) ListOperatorLedgerEntries(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListOperatorLedgerEntries(r.Context())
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

package finance

import (
	"encoding/json"
	"math/big"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validEntryReconciliation(v httpapi.LedgerEntryReconciliation, id int64) bool {
	debit, a := exactLedgerInteger(v.DebitMinor)
	credit, b := exactLedgerInteger(v.CreditMinor)
	count, c := exactLedgerInteger(v.PostingCount)
	mismatch, d := exactLedgerInteger(v.CurrencyMismatchCount)
	if v.EntryId != id || !httpapi.ValidCurrencyCodeSyntax(v.Currency) || !a || !b || !c || !d ||
		debit.Sign() < 0 || credit.Sign() < 0 || count.Sign() < 0 || mismatch.Sign() < 0 || mismatch.Cmp(count) > 0 {
		return false
	}
	expected := httpapi.LedgerEntryReconciliationStatusBalanced
	if mismatch.Sign() > 0 {
		expected = httpapi.LedgerEntryReconciliationStatusCurrencyMismatch
	} else if count.Cmp(big.NewInt(2)) < 0 {
		expected = httpapi.LedgerEntryReconciliationStatusMissingPostings
	} else if debit.Cmp(credit) != 0 || debit.Sign() == 0 {
		expected = httpapi.LedgerEntryReconciliationStatusUnbalanced
	}
	return v.Status == expected
}

func (a Finance) GetOperatorLedgerEntryReconciliation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorEntryReconciliation(r.Context(), queries.OperatorEntryReconciliationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetEntry: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.LedgerEntryReconciliation
	if json.Unmarshal(raw, &result) != nil || !validEntryReconciliation(result, id) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, result)
}

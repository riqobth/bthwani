package finance

import (
	"encoding/json"
	"math/big"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func exactLedgerInteger(s string) (*big.Int, bool) {
	if len(s) == 0 || len(s) > 100 {
		return nil, false
	}
	n, ok := new(big.Int).SetString(s, 10)
	return n, ok && n.String() == s
}

func validAccountReconciliation(v httpapi.LedgerAccountReconciliation, id int64) bool {
	recorded, ok1 := exactLedgerInteger(v.RecordedMinor)
	posted, ok2 := exactLedgerInteger(v.PostedMinor)
	difference, ok3 := exactLedgerInteger(v.DifferenceMinor)
	mismatches, ok4 := exactLedgerInteger(v.CurrencyMismatchCount)
	if v.AccountId != id || !httpapi.ValidCurrencyCodeSyntax(v.Currency) || !ok1 || !ok2 || !ok3 || !ok4 ||
		mismatches.Sign() < 0 || new(big.Int).Sub(recorded, posted).Cmp(difference) != 0 {
		return false
	}
	expected := httpapi.LedgerAccountReconciliationStatusMatched
	if mismatches.Sign() > 0 {
		expected = httpapi.LedgerAccountReconciliationStatusCurrencyMismatch
	} else if difference.Sign() != 0 {
		expected = httpapi.LedgerAccountReconciliationStatusBalanceMismatch
	}
	return v.Status == expected
}

func (a Finance) GetOperatorLedgerAccountReconciliation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorLedgerAccountReconciliation(r.Context(), financequeries.OperatorLedgerAccountReconciliationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetAccount: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(data) == 0 || string(data) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.LedgerAccountReconciliation
	if json.Unmarshal(data, &result) != nil || !validAccountReconciliation(result, id) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, result)
}

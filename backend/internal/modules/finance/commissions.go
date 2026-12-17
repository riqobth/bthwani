package finance

import (
	"errors"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeOrderSettle(body io.Reader) (int32, bool) {
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "commissionBps")
	if !ok {
		return 0, false
	}
	return httpapi.ParseStrictInt32(fields["commissionBps"], 0, 5000)
}

func storeCommissionFromRow(v financequeries.FinanceOperatorStoreCommission) httpapi.StoreCommission {
	return httpapi.StoreCommission{
		StoreId:       v.StoreID,
		StoreName:     v.StoreName,
		CommissionBps: v.CommissionBps,
	}
}

func (a Finance) ListOperatorStoreCommissions(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListOperatorStoreCommissions(r.Context())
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

func (a Finance) SetStoreCommission(w http.ResponseWriter, r *http.Request, id int64) {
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
	res, err := a.queries.SetStoreCommission(r.Context(), financequeries.SetStoreCommissionParams{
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
		row, err := a.queries.GetOperatorStoreCommission(r.Context(), id)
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

package finance

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func returnPageCursor(r *http.Request, key string) (pgtype.Int8, bool) {
	query := r.URL.Query()
	values, present := query[key]
	if !present {
		return pgtype.Int8{}, true
	}
	if len(values) != 1 {
		return pgtype.Int8{}, false
	}
	id, err := strconv.ParseInt(values[0], 10, 64)
	if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != values[0] {
		return pgtype.Int8{}, false
	}
	return pgtype.Int8{Int64: id, Valid: true}, true
}

func (a Finance) ListReturnPaymentEvidence(w http.ResponseWriter, r *http.Request, _ httpapi.ListReturnPaymentEvidenceParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	beforeOrder, orderOK := returnPageCursor(r, "beforeOrder")
	beforeItem, itemOK := returnPageCursor(r, "beforeItem")
	if !orderOK || !itemOK || beforeOrder.Valid != beforeItem.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadReturnPaymentEvidence(r.Context(), financequeries.ReadReturnPaymentEvidenceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeOrder: beforeOrder, BeforeItem: beforeItem,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	}
	var page httpapi.ReturnPaymentEvidencePage
	if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}

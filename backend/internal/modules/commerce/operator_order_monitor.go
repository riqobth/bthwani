package commerce

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func monitorFilters(r *http.Request, p httpapi.ListOperatorOrderMonitorParams) (queries.OperatorOrderMonitorParams, bool) {
	var out queries.OperatorOrderMonitorParams
	values := r.URL.Query()
	for key, entries := range values {
		if len(entries) != 1 {
			return out, false
		}
		switch key {
		case "before", "orderId", "storeId":
			n, err := strconv.ParseInt(entries[0], 10, 64)
			if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != entries[0] {
				return out, false
			}
		case "status", "stage":
		default:
			return out, false
		}
	}
	for _, f := range []struct {
		in  *int64
		out *pgtype.Int8
	}{{p.Before, &out.BeforeID}, {p.OrderId, &out.OrderID}, {p.StoreId, &out.StoreID}} {
		if f.in != nil {
			if !httpapi.ValidSafeID(*f.in) {
				return out, false
			}
			*f.out = pgtype.Int8{Int64: *f.in, Valid: true}
		}
	}
	if p.Status != nil {
		if !p.Status.Valid() {
			return out, false
		}
		out.OrderStatus = pgtype.Text{String: string(*p.Status), Valid: true}
	}
	if p.Stage != nil {
		if !p.Stage.Valid() {
			return out, false
		}
		out.DeliveryStage = pgtype.Text{String: string(*p.Stage), Valid: true}
	}
	return out, true
}

func (a Commerce) ListOperatorOrderMonitor(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorOrderMonitorParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Add("Vary", "X-BTHWANI-Mixed-Tender")
	filters, ok := monitorFilters(r, p)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	filters.OperatorSubject = pgtype.UUID{Bytes: subject, Valid: true}
	filters.IncludeMixed = mixedTenderRequested(r)
	docs, err := a.queries.OperatorOrderMonitor(r.Context(), filters)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	page := httpapi.OperatorOrderMonitorPage{Items: make([]httpapi.OperatorOrderMonitorRow, 0), More: len(docs) > 20}
	if page.More {
		docs = docs[:20]
	}
	for _, doc := range docs {
		var row httpapi.OperatorOrderMonitorRow
		if json.Unmarshal(doc, &row) != nil || !httpapi.ValidSafeID(row.Id) || !httpapi.ValidSafeID(row.StoreId) || row.StoreName == "" {
			httpapi.WriteError(w, 503)
			return
		}
		if row.PaymentSplit != nil {
			order := httpapi.Order{Currency: row.Currency, TotalMinor: row.TotalMinor, HandoverMethod: row.HandoverMethod, DeliverySource: row.DeliverySource}
			raw, err := json.Marshal(row.PaymentSplit)
			if err != nil || attachPaymentSplit(&order, raw) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		}
		page.Items = append(page.Items, row)
	}
	httpapi.WriteJSON(w, 200, page)
}

package commerce

import (
	"errors"
	"net/http"
	"slices"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const orderPageSize = 20

func (a Commerce) ListCustomerOrderPage(w http.ResponseWriter, r *http.Request, params httpapi.ListCustomerOrderPageParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	filter := string(params.State)
	before, ok := parseOrderPage(r, params.Before)
	if !ok || !standardOrderPageFilter(filter) {
		httpapi.WriteError(w, 400)
		return
	}
	rows, err := a.readCustomerOrderRows(r.Context(), commercequeries.ReadCustomerOrdersParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, PageState: filter, BeforeID: before,
	}, customerPaymentCapabilities(r))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Add("Vary", "X-BTHWANI-Order-Payment")
	writeOrderPage(w, rows, r)
}

func (a Commerce) ListStoreOrderPage(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ListStoreOrderPageParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	filter := string(params.State)
	before, ok := parseOrderPage(r, params.Before)
	if !ok || (!standardOrderPageFilter(filter) && filter != "follow_up" && filter != "pending") || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	owned, err := a.ownsStore(r.Context(), subject, id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !owned {
		httpapi.WriteError(w, 404)
		return
	}
	rows, err := a.readStoreOrderRows(r.Context(), commercequeries.ReadStoreOrdersParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
		PageState: filter, BeforeID: before, IncludeReview: true, IncludeReturns: true,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	writeOrderPage(w, rows, r)
}

func (a Commerce) GetStoreOrder(w http.ResponseWriter, r *http.Request, id, orderID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderID) {
		httpapi.WriteError(w, 400)
		return
	}
	out, err := oneOrder(a.readStoreOrders(r.Context(), pgtype.UUID{Bytes: subject, Valid: true}, id, pgtype.Int8{Int64: orderID, Valid: true}, true, true))
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		httpapi.WriteError(w, 404)
	case err != nil:
		httpapi.WriteError(w, 503)
	default:
		writePackOrderJSON(w, out, r)
	}
}

func standardOrderPageFilter(filter string) bool {
	return filter == "all" || filter == "active" || filter == "past"
}

func parseOrderPage(r *http.Request, cutoff *int64) (pgtype.Int8, bool) {
	query := r.URL.Query()
	if len(query["state"]) != 1 ||
		(cutoff == nil && len(query["before"]) != 0) {
		return pgtype.Int8{}, false
	}
	if cutoff == nil {
		return pgtype.Int8{}, true
	}
	n := *cutoff
	if !httpapi.ValidSafeID(n) || len(query["before"]) != 1 || query.Get("before") != strconv.FormatInt(n, 10) {
		return pgtype.Int8{}, false
	}
	return pgtype.Int8{Int64: n, Valid: true}, true
}

func writeOrderPage(w http.ResponseWriter, rows []httpapi.Order, requests ...*http.Request) {
	slices.Reverse(rows)
	more := len(rows) > orderPageSize
	if more {
		rows = rows[:orderPageSize]
	}
	writePackOrderJSON(w, httpapi.OrderPage{Items: rows, More: more}, requests...)
}

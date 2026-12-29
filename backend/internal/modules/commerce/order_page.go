package commerce

import (
	"errors"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const orderPageSize = 20

// Search and handover are validated before the scoped order projection.
func customerOrderHandover(r *http.Request) (string, bool) {
	values, present := r.URL.Query()["handover"]
	if !present {
		return "", true
	}
	if len(values) != 1 || (values[0] != "delivery" && values[0] != "pickup") {
		return "", false
	}
	return values[0], true
}

// Search is bounded before it reaches the scoped order projection.
func customerOrderSearch(r *http.Request, value *string) (string, bool) {
	query := r.URL.Query()
	for key, entries := range query {
		if (key != "state" && key != "before" && key != "search" && key != "handover") || len(entries) != 1 {
			return "", false
		}
	}
	if value == nil {
		return "", len(query["search"]) == 0
	}
	text := *value
	if len(query["search"]) != 1 || query.Get("search") != text || !utf8.ValidString(text) ||
		utf8.RuneCountInString(text) > 80 || strings.TrimSpace(text) != text ||
		strings.IndexFunc(text, unicode.IsControl) >= 0 {
		return "", false
	}
	terms := strings.Fields(text)
	if len(terms) == 0 || len(terms) > 8 {
		return "", false
	}
	return strings.Join(terms, " "), true
}

func (a Commerce) ListCustomerOrderPage(w http.ResponseWriter, r *http.Request, params httpapi.ListCustomerOrderPageParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	filter := string(params.State)
	before, ok := parseOrderPage(r, params.Before)
	search, validSearch := customerOrderSearch(r, params.Search)
	handover, validHandover := customerOrderHandover(r)
	if !ok || !validSearch || !validHandover || !standardOrderPageFilter(filter) {
		httpapi.WriteError(w, 400)
		return
	}
	rows, err := a.readCustomerOrderRows(r.Context(), commercequeries.ReadCustomerOrdersParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, PageState: filter, BeforeID: before, SearchText: search, HandoverMethod: handover,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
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
	owned, err := a.queries.CanReadStoreOrders(r.Context(), commercequeries.CanReadStoreOrdersParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
	})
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
		httpapi.WriteJSON(w, 200, out)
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
	httpapi.WriteJSON(w, 200, httpapi.OrderPage{Items: rows, More: more})
}

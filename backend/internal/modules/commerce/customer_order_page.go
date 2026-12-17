package commerce

import (
	"net/http"
	"slices"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const customerOrderPageSize = 20

func (a Commerce) ListCustomerOrderPage(w http.ResponseWriter, r *http.Request, params httpapi.ListCustomerOrderPageParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	filter := string(params.State)
	query := r.URL.Query()
	if (filter != "all" && filter != "active" && filter != "past") || len(query["state"]) != 1 || len(query["before"]) > 1 ||
		(params.Before == nil && len(query["before"]) != 0) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if params.Before != nil {
		n := *params.Before
		if !httpapi.ValidSafeID(n) || len(query["before"]) != 1 || query.Get("before") != strconv.FormatInt(n, 10) {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: n, Valid: true}
	}
	rows, err := a.readCustomerOrderRows(r.Context(), commercequeries.ReadCustomerOrdersParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, PageState: filter, BeforeID: before,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	slices.Reverse(rows)
	more := len(rows) > customerOrderPageSize
	if more {
		rows = rows[:customerOrderPageSize]
	}
	httpapi.WriteJSON(w, 200, httpapi.CustomerOrderPage{Items: rows, More: more})
}

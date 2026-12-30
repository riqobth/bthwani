package promotions

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type loyaltyAccountPage struct {
	Accounts     []LoyaltyAccount `json:"accounts"`
	NextBeforeID *int64           `json:"nextBeforeId"`
}

func (a Promotions) ReadMyLoyaltyAccounts(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var cursor pgtype.Int8
	if values, found := r.URL.Query()["beforeId"]; found {
		if len(values) != 1 {
			httpapi.WriteError(w, 400)
			return
		}
		n, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != values[0] {
			httpapi.WriteError(w, 400)
			return
		}
		cursor = pgtype.Int8{Int64: n, Valid: true}
	}
	raw, err := a.queries.ReadMyLoyaltyAccounts(r.Context(), queries.ReadMyLoyaltyAccountsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeAccount: cursor,
	})
	if err != nil {
		writeLoyaltyError(w, err)
		return
	}
	var page loyaltyAccountPage
	if json.Unmarshal(raw, &page) != nil || page.Accounts == nil || len(page.Accounts) > 100 ||
		(page.NextBeforeID != nil && (!httpapi.ValidSafeID(*page.NextBeforeID) || len(page.Accounts) != 100)) {
		httpapi.WriteError(w, 503)
		return
	}
	var previous, person int64
	for _, account := range page.Accounts {
		valid := httpapi.ValidSafeID(account.ID) && httpapi.ValidSafeID(account.PersonID) &&
			validProgramScope(account.ProgramScope, account.StoreID) && account.PointsBalance >= 0 &&
			account.PointsBalance <= 9007199254740991 && httpapi.ValidSafeID(account.Revision) &&
			!account.CreatedAt.IsZero() && !account.UpdatedAt.IsZero()
		if account.StoreID != nil {
			valid = valid && httpapi.ValidSafeID(*account.StoreID)
		}
		if !valid || (previous != 0 && account.ID >= previous) || (cursor.Valid && account.ID >= cursor.Int64) ||
			(person != 0 && account.PersonID != person) {
			httpapi.WriteError(w, 503)
			return
		}
		previous, person = account.ID, account.PersonID
	}
	if page.NextBeforeID != nil && *page.NextBeforeID != previous {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}

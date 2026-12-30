package finance

import (
	"encoding/json"
	"net/http"
	"net/url"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type giftCreditPage struct {
	Credits      []httpapi.GiftCredit `json:"credits"`
	NextBeforeID *int64               `json:"nextBeforeId"`
}

// ReadMyGiftCredits lists only gifts visible to the linked payer or recipient.
func (f *Finance) ReadMyGiftCredits(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := f.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	values, err := url.ParseQuery(r.URL.RawQuery)
	if err != nil || (len(values) > 0 && (len(values) != 1 || values["beforeId"] == nil)) {
		httpapi.WriteError(w, 400)
		return
	}
	var cursor pgtype.Int8
	if values, found := values["beforeId"]; found {
		if len(values) != 1 {
			httpapi.WriteError(w, 400)
			return
		}
		id, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != values[0] {
			httpapi.WriteError(w, 400)
			return
		}
		cursor = pgtype.Int8{Int64: id, Valid: true}
	}
	raw, err := f.queries.ReadMyGiftCredits(r.Context(), queries.ReadMyGiftCreditsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeCredit: cursor,
	})
	if err != nil {
		writeGiftCreditPageError(w, err)
		return
	}
	var page giftCreditPage
	if json.Unmarshal(raw, &page) != nil || page.Credits == nil || len(page.Credits) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	var previous int64
	for _, credit := range page.Credits {
		if !httpapi.ValidSafeID(credit.Id) || (previous != 0 && credit.Id >= previous) ||
			(cursor.Valid && credit.Id >= cursor.Int64) {
			httpapi.WriteError(w, 503)
			return
		}
		previous = credit.Id
	}
	if page.NextBeforeID != nil && (len(page.Credits) != 100 || *page.NextBeforeID != previous) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}

func writeGiftCreditPageError(w http.ResponseWriter, err error) {
	if httpapi.PGCode(err) == "42501" {
		httpapi.WriteError(w, 403)
		return
	}
	if httpapi.PGCode(err) == "22023" {
		httpapi.WriteError(w, 400)
		return
	}
	httpapi.WriteError(w, 503)
}

package logistics

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Logistics) ListOperatorParcels(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListParcels(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.ParcelRequest
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Logistics) UpdateOperatorParcel(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.UpdateOperatorParcelInput
	if !decodeParcelBody(w, r, &body) {
		return
	}
	if body.Revision < 1 || !body.Status.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	var qMinor pgtype.Int8
	if body.QuoteMinor != nil {
		if *body.QuoteMinor < 0 {
			httpapi.WriteError(w, 400)
			return
		}
		qMinor = pgtype.Int8{Int64: *body.QuoteMinor, Valid: true}
	}
	var qCurr pgtype.Text
	if body.QuoteCurrency != nil && strings.TrimSpace(*body.QuoteCurrency) != "" {
		qCurr = pgtype.Text{String: strings.ToUpper(strings.TrimSpace(*body.QuoteCurrency)), Valid: true}
	}
	if qMinor.Valid != qCurr.Valid || (body.Status == httpapi.UpdateOperatorParcelInputStatusQuoted && !qMinor.Valid) {
		httpapi.WriteError(w, 400)
		return
	}
	var itemType, sizeClass pgtype.Text
	var weightGrams pgtype.Int4
	var fragile pgtype.Bool
	if body.ItemType != nil {
		itemType = pgtype.Text{String: string(*body.ItemType), Valid: true}
	}
	if body.SizeClass != nil {
		sizeClass = pgtype.Text{String: string(*body.SizeClass), Valid: true}
	}
	if body.WeightGrams != nil {
		weightGrams = pgtype.Int4{Int32: *body.WeightGrams, Valid: true}
	}
	if body.Fragile != nil {
		fragile = pgtype.Bool{Bool: *body.Fragile, Valid: true}
	}
	if body.Status == httpapi.UpdateOperatorParcelInputStatusQuoted &&
		(!itemType.Valid || !sizeClass.Valid || !weightGrams.Valid || !fragile.Valid) {
		httpapi.WriteError(w, 400)
		return
	}
	var expires pgtype.Timestamptz
	if body.QuoteExpiresAt != nil {
		if body.Status != httpapi.UpdateOperatorParcelInputStatusQuoted {
			httpapi.WriteError(w, 400)
			return
		}
		expires = pgtype.Timestamptz{Time: *body.QuoteExpiresAt, Valid: true}
	}
	raw, err := a.queries.OperatorUpdateParcel(r.Context(), queries.OperatorUpdateParcelParams{
		TargetID:         id,
		ExpectedRevision: body.Revision,
		NextStatus:       string(body.Status),
		QuoteMinor:       qMinor,
		QuoteCurrency:    qCurr,
		OperatorNote:     strings.TrimSpace(body.OperatorNote),
		QuoteExpiresAt:   expires,
		ItemType:         itemType,
		SizeClass:        sizeClass,
		WeightGrams:      weightGrams,
		Fragile:          fragile,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var updated httpapi.ParcelRequest
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}

package catalog

import (
	"encoding/json"
	"net/http"
	"slices"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validComplementCandidates(rows []httpapi.ComplementCandidate, max int) bool {
	if rows == nil || len(rows) > max {
		return false
	}
	seen := map[int64]bool{}
	for _, c := range rows {
		if !httpapi.ValidSafeID(c.Id) || !httpapi.ValidSafeID(c.ProductId) || c.Title == "" ||
			!httpapi.ValidTextField(c.Title, 243) || seen[c.Id] {
			return false
		}
		seen[c.Id] = true
	}
	return true
}

func (a Catalog) readOfferComplements(w http.ResponseWriter, r *http.Request, subject [16]byte, store, item, after int64) (httpapi.OfferComplements, bool) {
	var state httpapi.OfferComplements
	raw, err := a.queries.OwnerOfferComplements(r.Context(), queries.OwnerOfferComplementsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Target: item, AfterID: after})
	if err != nil {
		httpapi.WriteError(w, 503)
		return state, false
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return state, false
	}
	if json.Unmarshal(raw, &state) != nil || state.StoreId != store || state.ItemId != item ||
		!validComplementCandidates(state.Selected, 6) || !validComplementCandidates(state.Candidates, 50) {
		httpapi.WriteError(w, 503)
		return state, false
	}
	if _, err := strconv.ParseInt(state.Revision, 10, 64); err != nil {
		httpapi.WriteError(w, 503)
		return state, false
	}
	return state, true
}

func (a Catalog) GetOfferComplements(w http.ResponseWriter, r *http.Request, store, item int64, p httpapi.GetOfferComplementsParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var after int64
	if p.After != nil {
		after = *p.After
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || after < 0 || after > 9007199254740991 || len(r.URL.Query()["after"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	if state, ok := a.readOfferComplements(w, r, subject, store, item, after); ok {
		httpapi.WriteJSON(w, 200, state)
	}
}

func (a Catalog) SetOfferComplements(w http.ResponseWriter, r *http.Request, store, item int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "revision", "items")
	revision, _ := f["revision"].(string)
	expected, err := strconv.ParseInt(revision, 10, 64)
	raw, marshalErr := json.Marshal(f["items"])
	var items []int64
	if !ok || err != nil || expected < 1 || strconv.FormatInt(expected, 10) != revision || marshalErr != nil ||
		json.Unmarshal(raw, &items) != nil || items == nil || len(items) > 6 {
		httpapi.WriteError(w, 400)
		return
	}
	seen := map[int64]bool{}
	for _, id := range items {
		if !httpapi.ValidSafeID(id) || seen[id] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[id] = true
	}
	next, err := a.queries.SetOfferComplements(r.Context(), queries.SetOfferComplementsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Target: item, Expected: expected, Choices: items})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next == -2:
		httpapi.WriteError(w, 400)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		state, ok := a.readOfferComplements(w, r, subject, store, item, 0)
		if !ok {
			return
		}
		ids := make([]int64, 0, len(state.Selected))
		for _, c := range state.Selected {
			ids = append(ids, c.Id)
		}
		if state.Revision != strconv.FormatInt(next, 10) || !slices.Equal(ids, items) {
			httpapi.WriteError(w, 409)
			return
		}
		httpapi.WriteJSON(w, 200, state)
	}
}

func (a Catalog) GetPublicOfferComplements(w http.ResponseWriter, r *http.Request, store, item int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicOfferComplements(r.Context(), queries.PublicOfferComplementsParams{TargetStore: store, Target: item})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var entries []struct {
		Kind  string          `json:"kind"`
		Offer json.RawMessage `json:"offer"`
	}
	if json.Unmarshal(raw, &entries) != nil || entries == nil || len(entries) > 6 {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.PublicOfferComplement, 0, len(entries))
	for _, entry := range entries {
		var result httpapi.PublicOfferComplement
		switch entry.Kind {
		case "fixed":
			var offer stockSnapshotOffer
			if json.Unmarshal(entry.Offer, &offer) != nil || offer.StoreId != store || offer.Id == item || !httpapi.ValidSafeID(offer.Id) {
				httpapi.WriteError(w, 503)
				return
			}
			if result.FromPublicOfferComplement0(httpapi.PublicOfferComplement0{Kind: "fixed", Offer: offer.public()}) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		case "measured":
			var offer measuredStockSnapshot
			if json.Unmarshal(entry.Offer, &offer) != nil || offer.StoreId != store || offer.ItemId == item || !httpapi.ValidSafeID(offer.ItemId) {
				httpapi.WriteError(w, 503)
				return
			}
			if result.FromPublicOfferComplement1(httpapi.PublicOfferComplement1{Kind: "measured", Offer: offer.public()}) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		default:
			httpapi.WriteError(w, 503)
			return
		}
		out = append(out, result)
	}
	httpapi.WriteJSON(w, 200, out)
}

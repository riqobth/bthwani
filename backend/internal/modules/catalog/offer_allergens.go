package catalog

import (
	"bytes"
	"encoding/json"
	"net/http"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validAllergenDeclaration(d *httpapi.AllergenDeclaration) bool {
	if d == nil {
		return true
	}
	if d.Contains == nil || d.MayContain == nil || len(d.Contains)+len(d.MayContain) < 1 || len(d.Contains)+len(d.MayContain) > 20 {
		return false
	}
	seen := make(map[string]bool)
	for _, list := range [][]string{d.Contains, d.MayContain} {
		for _, name := range list {
			key := strings.ToLower(name)
			if name == "" || !httpapi.ValidTextField(name, 80) || seen[key] {
				return false
			}
			seen[key] = true
		}
	}
	return true
}

func validAllergenState(s httpapi.OfferAllergenState, store, item int64) bool {
	i := s.Identity
	return s.StoreId == store && s.ItemId == item && httpapi.ValidProductReportVersion(s.IdentityVersion) &&
		httpapi.ValidSafeID(i.ProductId) && httpapi.ValidSafeID(i.VariantId) &&
		i.Title != "" && i.Label != "" && i.Unit != "" && httpapi.ValidTextField(i.Title, 120) &&
		httpapi.ValidTextField(i.Label, 120) && httpapi.ValidTextField(i.Unit, 40) &&
		s.Revision >= 0 && s.Revision <= 9007199254740991 && validAllergenDeclaration(s.Declaration) &&
		(s.Revision != 0 || s.Declaration == nil && !s.Stale) && (!s.Stale || s.Declaration != nil)
}

func sameAllergenDeclaration(a, b *httpapi.AllergenDeclaration) bool {
	if a == nil || b == nil {
		return a == b
	}
	return slices.Equal(a.Contains, b.Contains) && slices.Equal(a.MayContain, b.MayContain)
}

func (a Catalog) GetStoreOfferAllergens(w http.ResponseWriter, r *http.Request, store, item int64, _ httpapi.GetStoreOfferAllergensParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerOfferAllergens(r.Context(), queries.OwnerOfferAllergensParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Target: item})
	reportResponse(w, raw, err, func(s httpapi.OfferAllergenState) bool { return validAllergenState(s, store, item) })
}

func (a Catalog) SaveStoreOfferAllergens(w http.ResponseWriter, r *http.Request, store, item int64, _ httpapi.SaveStoreOfferAllergensParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, ok := httpapi.ReadJSONObject(r, 8192)
	var fields map[string]json.RawMessage
	if !ok || json.Unmarshal(raw, &fields) != nil || len(fields) != 4 ||
		fields["requestId"] == nil || fields["expectedRevision"] == nil || fields["identityVersion"] == nil || fields["declaration"] == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var request string
	var expected int64
	var version string
	if bytes.Equal(bytes.TrimSpace(fields["expectedRevision"]), []byte("null")) ||
		json.Unmarshal(fields["requestId"], &request) != nil || json.Unmarshal(fields["expectedRevision"], &expected) != nil ||
		json.Unmarshal(fields["identityVersion"], &version) != nil || expected < 0 || expected > 9007199254740990 ||
		!httpapi.ValidProductReportVersion(version) {
		httpapi.WriteError(w, 400)
		return
	}
	key, valid := httpapi.ParseCanonicalUUID(request)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	var declaration *httpapi.AllergenDeclaration
	if !bytes.Equal(bytes.TrimSpace(fields["declaration"]), []byte("null")) {
		var nested map[string]json.RawMessage
		if json.Unmarshal(fields["declaration"], &nested) != nil || len(nested) != 2 ||
			nested["contains"] == nil || nested["mayContain"] == nil ||
			json.Unmarshal(fields["declaration"], &declaration) != nil || !validAllergenDeclaration(declaration) {
			httpapi.WriteError(w, 400)
			return
		}
	}
	var value []byte
	if declaration != nil {
		value, _ = json.Marshal(declaration)
	}
	result, err := a.queries.SaveOfferAllergens(r.Context(), queries.SaveOfferAllergensParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Target: item,
		RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Expected: expected, Version: version, Declaration: value})
	reportResponse(w, result, err, func(s httpapi.OfferAllergenReceipt) bool {
		return s.StoreId == store && s.ItemId == item && s.Revision == expected+1 &&
			s.IdentityVersion == version && validAllergenDeclaration(s.Declaration) &&
			sameAllergenDeclaration(s.Declaration, declaration)
	})
}

func (a Catalog) GetPublicOfferAllergens(w http.ResponseWriter, r *http.Request, store, item int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicOfferAllergens(r.Context(), queries.PublicOfferAllergensParams{TargetStore: store, Target: item})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var result struct {
		Kind        string                       `json:"kind"`
		Offer       json.RawMessage              `json:"offer"`
		Declaration *httpapi.AllergenDeclaration `json:"declaration"`
	}
	if json.Unmarshal(raw, &result) != nil || !validAllergenDeclaration(result.Declaration) {
		httpapi.WriteError(w, 503)
		return
	}
	switch result.Kind {
	case "fixed":
		var offer stockSnapshotOffer
		if json.Unmarshal(result.Offer, &offer) != nil || offer.Id != item || offer.StoreId != store ||
			offer.Title == "" || offer.Unit == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, httpapi.FixedOfferAllergenDetail{Kind: "fixed", Offer: offer.public(), Declaration: result.Declaration})
	case "measured":
		var offer measuredStockSnapshot
		if json.Unmarshal(result.Offer, &offer) != nil || offer.ItemId != item || offer.StoreId != store || offer.Title == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, httpapi.MeasuredOfferAllergenDetail{Kind: "measured", Offer: offer.public(), Declaration: result.Declaration})
	default:
		httpapi.WriteError(w, 503)
	}
}

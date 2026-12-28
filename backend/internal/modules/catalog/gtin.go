package catalog

import (
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validGTIN(s string) bool {
	if len(s) != 14 || s == strings.Repeat("0", 14) {
		return false
	}
	sum := 0
	for i, c := range s {
		if c < '0' || c > '9' {
			return false
		}
		weight := 1
		if i%2 == 0 {
			weight = 3
		}
		sum += int(c-'0') * weight
	}
	return sum%10 == 0
}

func (a Catalog) GetOwnerGTIN(w http.ResponseWriter, r *http.Request, id, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	code, err := a.queries.GetOwnerGTIN(r.Context(), queries.GetOwnerGTINParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: item,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if code == "!" {
		httpapi.WriteError(w, 404)
		return
	}
	if code != "" && !validGTIN(code) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.OwnerGTIN{Gtin: code})
}

func (a Catalog) GetOwnerBarcodeLabel(w http.ResponseWriter, r *http.Request, id, item int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerBarcodeLabel(r.Context(), queries.OwnerBarcodeLabelParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: item,
	})
	reportResponse(w, raw, err, func(label httpapi.OwnerBarcodeLabel) bool {
		return label.StoreId == id && label.ItemId == item && validCatalogOfferIdentity(label.Identity) &&
			(label.Gtin == "" || validGTIN(label.Gtin))
	})
}

func (a Catalog) FindOwnerGTIN(w http.ResponseWriter, r *http.Request, id int64, code string) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !validGTIN(code) {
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
	ids, err := a.queries.FindOwnerGTIN(r.Context(), queries.FindOwnerGTINParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Code: code,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if ids == nil {
		ids = []int64{}
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.OwnerGTINMatches{ItemIds: ids})
}

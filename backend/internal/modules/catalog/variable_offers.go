package catalog

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func variableKind(value any) (string, bool) {
	kind, ok := value.(string)
	return kind, ok && (kind == "mass" || kind == "volume" || kind == "length")
}
func variablePage(after int64) bool { return after >= 0 && after <= 9007199254740991 }
func variableListResponse(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	var rows []json.RawMessage
	if err != nil || json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 24 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
func publicVariableListResponse(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	var rows []measuredStockSnapshot
	if err != nil || json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 24 {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.VariableOffer, 0, len(rows))
	for _, row := range rows {
		out = append(out, row.public())
	}
	httpapi.WriteJSON(w, 200, out)
}
func validMeasuredSearch(value string) bool {
	trimmed := strings.TrimSpace(value)
	return utf8.ValidString(value) && trimmed != "" && utf8.RuneCountInString(value) <= 120 &&
		!strings.ContainsFunc(value, unicode.IsControl)
}

func (a Catalog) ListPublicVariableOffers(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListPublicVariableOffersParams) {
	if !httpapi.ValidSafeID(id) || !variablePage(p.After) || len(r.URL.Query()["gtin"]) > 1 ||
		len(r.URL.Query()["q"]) > 1 || p.Gtin != nil && !validGTIN(*p.Gtin) ||
		p.Q != nil && !validMeasuredSearch(*p.Q) {
		httpapi.WriteError(w, 400)
		return
	}
	var code pgtype.Text
	if p.Gtin != nil {
		code = pgtype.Text{String: *p.Gtin, Valid: true}
	}
	var query pgtype.Text
	if p.Q != nil {
		query = pgtype.Text{String: strings.TrimSpace(*p.Q), Valid: true}
	}
	raw, err := a.queries.PublicVariableOffers(r.Context(), queries.PublicVariableOffersParams{TargetStore: id, AfterID: p.After, Code: code, Query: query})
	publicVariableListResponse(w, raw, err)
}
func (a Catalog) SearchDiscoveryVariableBarcode(w http.ResponseWriter, r *http.Request, p httpapi.SearchDiscoveryVariableBarcodeParams) {
	if !validGTIN(p.Gtin) || !variablePage(p.After) || len(r.URL.Query()["gtin"]) != 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DiscoveryVariableBarcodeOffers(r.Context(), queries.DiscoveryVariableBarcodeOffersParams{Code: p.Gtin, AfterID: p.After})
	publicVariableListResponse(w, raw, err)
}
func (a Catalog) ListOwnerVariableOffers(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListOwnerVariableOffersParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !variablePage(p.After) {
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
	raw, err := a.queries.OwnerVariableOffers(r.Context(), queries.OwnerVariableOffersParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, AfterID: p.After,
	})
	variableListResponse(w, raw, err)
}
func (a Catalog) CreateVariableOffer(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "variantId", "kind", "rateMinor", "currency", "availableBase", "available")
	key, k := stockVariableRequest(f["requestId"])
	variant, v := httpapi.ParseStrictInt64(f["variantId"], 1, 9007199254740991)
	kind, t := variableKind(f["kind"])
	rate, p := httpapi.ParseStrictInt64(f["rateMinor"], 1, 9007199254740991)
	currency, c := f["currency"].(string)
	base, b := httpapi.ParseStrictInt32(f["availableBase"], 0, 2147483647)
	available, av := f["available"].(bool)
	if !ok || !k || !v || !t || !p || !c || !httpapi.ValidCurrencyCodeSyntax(currency) || !b || !av {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CreateVariableOffer(r.Context(), queries.CreateVariableOfferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Variant: variant, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Kind: kind, Rate: rate, Currency: currency, AvailableBase: base, Available: available,
	})
	variableCommandResponse(w, raw, err)
}
func stockVariableRequest(v any) (uuid.UUID, bool) {
	return httpapi.ParseNonNilUUID(v)
}
func (a Catalog) UpdateVariableOffer(w http.ResponseWriter, r *http.Request, id, itemID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemID) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "revision", "kind", "rateMinor", "currency", "available")
	key, k := stockVariableRequest(f["requestId"])
	revision, v := parseCatalogueRevision(f["revision"])
	kind, t := variableKind(f["kind"])
	rate, p := httpapi.ParseStrictInt64(f["rateMinor"], 1, 9007199254740991)
	currency, c := f["currency"].(string)
	available, av := f["available"].(bool)
	if !ok || !k || !v || !t || !p || !c || !httpapi.ValidCurrencyCodeSyntax(currency) || !av {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.UpdateVariableOffer(r.Context(), queries.UpdateVariableOfferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: itemID, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Expected: revision, Kind: kind, Rate: rate, Currency: currency, Available: available,
	})
	variableCommandResponse(w, raw, err)
}
func variableCommandResponse(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	if !json.Valid(raw) || len(raw) == 0 || raw[0] != '{' {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

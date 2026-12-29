package finance

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/url"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type deliveryFundingVersion struct {
	VersionID       uuid.UUID  `json:"versionId"`
	PreviousVersion *uuid.UUID `json:"previousVersion"`
	Sponsor         string     `json:"sponsor"`
	Scope           string     `json:"scope"`
	Consented       bool       `json:"consented"`
	Activated       bool       `json:"activated"`
}

type deliveryFundingView struct {
	StoreID        int64                    `json:"storeId"`
	Currency       string                   `json:"currency"`
	CurrentVersion *uuid.UUID               `json:"currentVersion"`
	Versions       []deliveryFundingVersion `json:"versions"`
}

// deliveryFundingResponse preserves the database's explicit status results.
func deliveryFundingResponse(w http.ResponseWriter, raw []byte, err error) bool {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 404, 409:
			httpapi.WriteError(w, status)
		default:
			httpapi.WriteError(w, 503)
		}
		return false
	}
	return true
}

func deliveryFundingCurrency(query url.Values) (string, bool) {
	values := query["currency"]
	return query.Get("currency"), len(query) == 1 && len(values) == 1 && httpapi.ValidCurrencyCodeSyntax(values[0])
}

func decodeDeliveryFundingView(w http.ResponseWriter, raw []byte, err error, id int64, currency string) {
	if !deliveryFundingResponse(w, raw, err) {
		return
	}
	var fields map[string]json.RawMessage
	var view deliveryFundingView
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 4 ||
		fields["storeId"] == nil || fields["currency"] == nil || fields["currentVersion"] == nil || fields["versions"] == nil ||
		json.Unmarshal(raw, &view) != nil || view.StoreID != id || view.Currency != currency ||
		(view.CurrentVersion != nil && *view.CurrentVersion == uuid.Nil) || view.Versions == nil || len(view.Versions) > 50 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := make(map[uuid.UUID]bool, len(view.Versions))
	// Check required fields, including booleans and the nullable predecessor.
	var rows []map[string]json.RawMessage
	if json.Unmarshal(fields["versions"], &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for i, v := range view.Versions {
		row := rows[i]
		if len(row) != 6 || row["versionId"] == nil || row["previousVersion"] == nil || row["sponsor"] == nil ||
			row["scope"] == nil || row["consented"] == nil || row["activated"] == nil ||
			bytes.Equal(row["consented"], []byte("null")) || bytes.Equal(row["activated"], []byte("null")) ||
			v.VersionID == uuid.Nil || seen[v.VersionID] || (v.PreviousVersion != nil && *v.PreviousVersion == uuid.Nil) ||
			(v.Sponsor != "platform" && v.Sponsor != "store") || v.Scope != "synthetic_threshold_exemption" ||
			(v.Activated && !v.Consented) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[v.VersionID] = true
	}
	httpapi.WriteJSON(w, 200, view)
}

func writeDeliveryFundingReceipt(w http.ResponseWriter, raw []byte, err error, field string, expected uuid.UUID) {
	if !deliveryFundingResponse(w, raw, err) {
		return
	}
	fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(raw), 1024, field)
	text, isString := fields[field].(string)
	id, valid := httpapi.ParseCanonicalUUID(text)
	if !ok || !isString || !valid || (expected != uuid.Nil && id != expected) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, map[string]uuid.UUID{field: id})
}

func (a Finance) GetOperatorStoreDeliveryFunding(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetOperatorStoreDeliveryFundingParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	currency, valid := deliveryFundingCurrency(r.URL.Query())
	if !httpapi.ValidSafeID(id) || !valid || currency != params.Currency {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorDeliveryFunding(r.Context(), queries.OperatorDeliveryFundingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Curr: currency,
	})
	decodeDeliveryFundingView(w, raw, err, id, currency)
}

func (a Finance) GetStoreDeliveryFunding(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreDeliveryFundingParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	currency, valid := deliveryFundingCurrency(r.URL.Query())
	if !httpapi.ValidSafeID(id) || !valid || currency != params.Currency {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerDeliveryFunding(r.Context(), queries.OwnerDeliveryFundingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Curr: currency,
	})
	decodeDeliveryFundingView(w, raw, err, id, currency)
}

func (a Finance) ProposeOperatorStoreDeliveryFunding(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeNullableObjectFields(r.Body, 2048, []string{"previousVersionId"},
		"requestId", "currency", "previousVersionId", "sponsor")
	request, _ := fields["requestId"].(string)
	requestID, validRequest := httpapi.ParseCanonicalUUID(request)
	currency, _ := fields["currency"].(string)
	sponsor, _ := fields["sponsor"].(string)
	var previous pgtype.UUID
	if fields["previousVersionId"] != nil {
		text, _ := fields["previousVersionId"].(string)
		parsed, ok := httpapi.ParseCanonicalUUID(text)
		if !ok {
			valid = false
		} else {
			previous = pgtype.UUID{Bytes: parsed, Valid: true}
		}
	}
	if !valid || !validRequest || !httpapi.ValidCurrencyCodeSyntax(currency) || (sponsor != "platform" && sponsor != "store") {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ProposeDeliveryFunding(r.Context(), queries.ProposeDeliveryFundingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Curr: currency,
		RequestKey: pgtype.UUID{Bytes: requestID, Valid: true}, Previous: previous, SponsorKind: sponsor,
	})
	writeDeliveryFundingReceipt(w, raw, err, "versionId", requestID)
}

func (a Finance) ConsentStoreDeliveryFunding(w http.ResponseWriter, r *http.Request, id int64, versionID uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 1))
	if !httpapi.ValidSafeID(id) || versionID == uuid.Nil || len(r.URL.Query()) != 0 || err != nil || len(body) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ConsentDeliveryFunding(r.Context(), queries.ConsentDeliveryFundingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Version: pgtype.UUID{Bytes: versionID, Valid: true},
	})
	writeDeliveryFundingReceipt(w, raw, err, "evidenceRef", uuid.Nil)
}

func (a Finance) ActivateOperatorDeliveryFunding(w http.ResponseWriter, r *http.Request, versionID uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if versionID == uuid.Nil || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeStringFields(r.Body, 1024, "requestId")
	requestID, validRequest := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !valid || !validRequest {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ActivateDeliveryFunding(r.Context(), queries.ActivateDeliveryFundingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Version: pgtype.UUID{Bytes: versionID, Valid: true},
		RequestKey: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	writeDeliveryFundingReceipt(w, raw, err, "evidenceRef", uuid.Nil)
}

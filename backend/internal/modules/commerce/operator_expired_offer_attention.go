package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func parseOperatorExpiredOfferAttention(raw []byte) (httpapi.OperatorExpiredOfferAttention, bool) {
	var result httpapi.OperatorExpiredOfferAttention
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 3 ||
		fields["asOf"] == nil || fields["items"] == nil || fields["more"] == nil ||
		string(fields["more"]) == "null" {
		return result, false
	}
	var rows []map[string]json.RawMessage
	if json.Unmarshal(fields["items"], &rows) != nil || rows == nil {
		return result, false
	}
	for _, row := range rows {
		if len(row) != 4 {
			return result, false
		}
		for _, key := range []string{"id", "storeId", "storeName", "createdAt"} {
			if row[key] == nil || string(row[key]) == "null" {
				return result, false
			}
		}
	}
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&result) != nil || result.AsOf.IsZero() || result.Items == nil ||
		len(result.Items) > 5 || (result.More && len(result.Items) != 5) {
		return result, false
	}
	seen := make(map[int64]bool)
	for i, item := range result.Items {
		if !httpapi.ValidSafeID(item.Id) || !httpapi.ValidSafeID(item.StoreId) ||
			item.StoreName == "" || item.CreatedAt.IsZero() || seen[item.Id] {
			return result, false
		}
		if i > 0 {
			previous := result.Items[i-1]
			if item.CreatedAt.Before(previous.CreatedAt) ||
				(item.CreatedAt.Equal(previous.CreatedAt) && item.Id <= previous.Id) {
				return result, false
			}
		}
		seen[item.Id] = true
	}
	return result, true
}

func (a Commerce) GetOperatorExpiredOfferAttention(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorExpiredOfferAttention(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	result, ok := parseOperatorExpiredOfferAttention(raw)
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

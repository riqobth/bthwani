package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type orderStorePreparationEstimate struct {
	OrderID  int64  `json:"orderId"`
	Revision string `json:"revision"`
	Minutes  *int32 `json:"minutes"`
}

func (a Commerce) GetOrderStorePreparationEstimate(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OrderStorePreparationEstimate(r.Context(), queries.OrderStorePreparationEstimateParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		w.WriteHeader(204)
		return
	}
	fields, valid := httpapi.DecodeNullableObjectFields(bytes.NewReader(raw), 1024, []string{"minutes"}, "orderId", "revision", "minutes")
	var value orderStorePreparationEstimate
	revision, _ := fields["revision"].(string)
	n, revOK := httpapi.ParseStrictInt64(json.Number(revision), 0, 9007199254740991)
	if !valid || !revOK || strconv.FormatInt(n, 10) != revision || json.Unmarshal(raw, &value) != nil ||
		value.OrderID != id || value.Revision != revision || (value.Minutes != nil && (n == 0 || *value.Minutes < 1)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, value)
}

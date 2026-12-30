package commerce

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeCancellationPolicy(w http.ResponseWriter, raw []byte, err error, allowNull bool) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	case "null":
		if allowNull {
			httpapi.WriteJSON(w, 200, nil)
			return
		}
	}
	var p httpapi.CancellationPolicy
	if json.Unmarshal(raw, &p) != nil || !httpapi.ValidSafeID(p.Version) || p.PublishedAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, p)
}

func (a Commerce) GetOperatorCancellationPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOperatorCancellationPolicy(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeCancellationPolicy(w, raw, err, true)
}

func (a Commerce) GetOperatorOrderCancellationPolicy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOperatorOrderCancellationPolicy(r.Context(), queries.GetOperatorOrderCancellationPolicyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.OrderCancellationPolicySnapshot
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 2 || fields["policy"] == nil ||
		json.Unmarshal(raw, &result) != nil || result.OrderId != id ||
		(result.Policy != nil && (!httpapi.ValidSafeID(result.Policy.Version) || result.Policy.PublishedAt.IsZero())) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Commerce) PublishOperatorCancellationPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedVersion", "customerPending", "customerAccepted", "customerReady", "merchantRejectPending")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, _ := f["requestId"].(string)
	id, kOK := httpapi.ParseCanonicalUUID(key)
	version, vOK := httpapi.ParseStrictInt64(f["expectedVersion"], 0, 9007199254740990)
	pending, pOK := f["customerPending"].(bool)
	accepted, aOK := f["customerAccepted"].(bool)
	ready, rOK := f["customerReady"].(bool)
	reject, jOK := f["merchantRejectPending"].(bool)
	if !kOK || !vOK || !pOK || !aOK || !rOK || !jOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublishOperatorCancellationPolicy(r.Context(), queries.PublishOperatorCancellationPolicyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: id, Valid: true}, ExpectedVersion: version,
		CustomerPending: pending, CustomerAccepted: accepted, CustomerReady: ready, MerchantRejectPending: reject,
	})
	writeCancellationPolicy(w, raw, err, false)
}

func (a Commerce) cancellationPreview(w http.ResponseWriter, r *http.Request, order int64, store *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(order) || (store != nil && !httpapi.ValidSafeID(*store)) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	var targetStore pgtype.Int8
	if store != nil {
		targetStore = pgtype.Int8{Int64: *store, Valid: true}
	}
	raw, err := a.queries.OrderCancellationPreview(r.Context(), queries.OrderCancellationPreviewParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: order, TargetStore: targetStore,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	}
	var p httpapi.OrderCancellationPreview
	if json.Unmarshal(raw, &p) != nil || p.OrderId != order || (p.PolicyVersion != nil && !httpapi.ValidSafeID(*p.PolicyVersion)) {
		httpapi.WriteError(w, 503)
		return
	}
	revision, err := strconv.ParseInt(p.Revision, 10, 64)
	valid := err == nil && revision > 0 && strconv.FormatInt(revision, 10) == p.Revision
	reason := string(p.Reason)
	effect := ""
	if p.Effect != nil {
		effect = string(*p.Effect)
	}
	valid = valid && ((p.Allowed && reason == "allowed" && p.PolicyVersion != nil && (effect == "unpaid" || effect == "release_hold")) ||
		(!p.Allowed && ((reason == "financial_review" && effect == "review") ||
			((reason == "unconfigured" || reason == "policy" || reason == "phase" || reason == "custody") && effect == ""))))
	if !valid {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, p)
}
func (a Commerce) GetCustomerOrderCancellationPreview(w http.ResponseWriter, r *http.Request, id int64) {
	a.cancellationPreview(w, r, id, nil)
}
func (a Commerce) GetMerchantOrderCancellationPreview(w http.ResponseWriter, r *http.Request, store, order int64) {
	a.cancellationPreview(w, r, order, &store)
}

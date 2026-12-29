package commerce

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// The raw bearer token is never passed to SQL or included in an HTTP URL.
func deliveryTrackingHash(value any) (string, bool) {
	s, ok := value.(string)
	if !ok || len(s) != 64 {
		return "", false
	}
	raw, err := hex.DecodeString(s)
	if err != nil || hex.EncodeToString(raw) != s {
		return "", false
	}
	digest := sha256.Sum256([]byte(s))
	return hex.EncodeToString(digest[:]), true
}

func writeDeliveryTrackingState(w http.ResponseWriter, raw []byte, err error) {
	writeSafetyResult(w, raw, err, 3, func(v httpapi.DeliveryTrackingState) bool {
		return v.Version >= 0 && v.Version <= 9007199254740991 &&
			((v.Version == 0 && v.ExpiresAt == nil && !v.Active) ||
				(v.Version > 0 && v.ExpiresAt != nil && !v.ExpiresAt.IsZero()))
	})
}

func (a Commerce) GetCustomerDeliveryTracking(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetCustomerDeliveryTracking(r.Context(), queries.GetCustomerDeliveryTrackingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	writeDeliveryTrackingState(w, raw, err)
}

func (a Commerce) ChangeCustomerDeliveryTracking(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"expectedVersion", "action"}, []string{"token"})
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	version, valid := httpapi.ParseStrictInt64(fields["expectedVersion"], 0, 9007199254740990)
	action, _ := fields["action"].(string)
	var hash pgtype.Text
	switch action {
	case "create":
		h, validToken := deliveryTrackingHash(fields["token"])
		if !validToken {
			httpapi.WriteError(w, 400)
			return
		}
		hash = pgtype.Text{String: h, Valid: true}
	case "revoke":
		if _, exists := fields["token"]; exists {
			httpapi.WriteError(w, 400)
			return
		}
	default:
		httpapi.WriteError(w, 400)
		return
	}
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ChangeCustomerDeliveryTracking(r.Context(), queries.ChangeCustomerDeliveryTrackingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: version, Hash: hash,
	})
	writeDeliveryTrackingState(w, raw, err)
}

func (a Commerce) ReadPublicDeliveryTracking(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	if len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "token")
	hash, valid := deliveryTrackingHash(fields["token"])
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadPublicDeliveryTracking(r.Context(), hash)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.PublicDeliveryTracking
	var keys map[string]json.RawMessage
	if json.Unmarshal(raw, &keys) != nil || len(keys) != 2 || json.Unmarshal(raw, &result) != nil ||
		!result.Stage.Valid() || result.ExpiresAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

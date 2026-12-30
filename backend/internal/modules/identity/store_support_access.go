package identity

import (
	"bytes"
	"encoding/json"
	"net/http"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type storeSupportGrant struct {
	ID              int64      `json:"id"`
	CaseID          int64      `json:"caseId"`
	SupportPersonID int64      `json:"supportPersonId"`
	TTLSeconds      int32      `json:"ttlSeconds"`
	Reason          string     `json:"reason"`
	ExpiresAt       time.Time  `json:"expiresAt"`
	RevokedAt       *time.Time `json:"revokedAt"`
	Revision        int64      `json:"revision"`
	State           string     `json:"state"`
	CreatedAt       time.Time  `json:"createdAt"`
}
type storeSupportCase struct {
	RequestID       int64     `json:"requestId"`
	SupportPersonID int64     `json:"supportPersonId"`
	RequestedAt     time.Time `json:"requestedAt"`
	CaseID          int64     `json:"caseId"`
	OrderID         int64     `json:"orderId"`
}
type storeSupportPage struct {
	NextRequestID *int64              `json:"nextRequestId"`
	NextGrantID   *int64              `json:"nextGrantId"`
	Requests      []storeSupportCase  `json:"requests"`
	Grants        []storeSupportGrant `json:"grants"`
}
type storeSupportItem struct {
	ID       int64  `json:"id"`
	Unit     string `json:"unit"`
	Name     string `json:"name"`
	Quantity int64  `json:"quantity"`
}
type storeSupportProjection struct {
	ExpiresAt time.Time          `json:"expiresAt"`
	CaseID    int64              `json:"caseId"`
	OrderID   int64              `json:"orderId"`
	StoreID   int64              `json:"storeId"`
	Status    string             `json:"status"`
	Items     []storeSupportItem `json:"items"`
}

func validStoreSupportGrant(g storeSupportGrant) bool {
	return httpapi.ValidSafeID(g.ID) && httpapi.ValidSafeID(g.CaseID) && httpapi.ValidSafeID(g.SupportPersonID) &&
		httpapi.ValidSafeID(g.Revision) && g.TTLSeconds >= 60 && g.TTLSeconds <= 14400 && validSupportReason(g.Reason) &&
		!g.CreatedAt.IsZero() && g.ExpiresAt.After(g.CreatedAt) &&
		((g.State == "active" || g.State == "expired") && g.RevokedAt == nil || g.State == "revoked" && g.RevokedAt != nil)
}

// Only the database fence can return these statuses for a validated command.
func markStoreSupportFence(w http.ResponseWriter, raw []byte) {
	switch string(raw) {
	case "400", "403", "404", "409":
		w.Header().Set("X-Store-Support-Request-Fenced", "true")
	}
}
func writeStoreSupport[T any](w http.ResponseWriter, raw []byte, err error, valid func(T) bool) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "-404":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var result T
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if !json.Valid(raw) || decoder.Decode(&result) != nil || !valid(result) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
func (i *Identity) ListStoreSupportAccess(w http.ResponseWriter, r *http.Request, store int64) {
	w.Header().Set("Cache-Control", "no-store")
	s, ok := i.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) {
		httpapi.WriteError(w, 400)
		return
	}
	parseCursor := func(name string) (pgtype.Int8, bool) {
		values, found := r.URL.Query()[name]
		if !found {
			return pgtype.Int8{}, true
		}
		if len(values) != 1 {
			return pgtype.Int8{}, false
		}
		value, err := strconv.ParseInt(values[0], 10, 64)
		return pgtype.Int8{Int64: value, Valid: err == nil}, err == nil && httpapi.ValidSafeID(value) && strconv.FormatInt(value, 10) == values[0]
	}
	beforeCase, cok := parseCursor("beforeRequest")
	beforeGrant, gok := parseCursor("beforeGrant")
	if !cok || !gok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := i.queries.StoreSupportCases(r.Context(), queries.StoreSupportCasesParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, TargetStore: store, BeforeRequest: beforeCase, BeforeGrant: beforeGrant})
	writeStoreSupport(w, raw, err, func(p storeSupportPage) bool {
		if p.Requests == nil || p.Grants == nil || len(p.Requests) > 100 || len(p.Grants) > 100 || (p.NextRequestID != nil && !httpapi.ValidSafeID(*p.NextRequestID)) || (p.NextGrantID != nil && !httpapi.ValidSafeID(*p.NextGrantID)) {
			return false
		}
		for _, c := range p.Requests {
			if !httpapi.ValidSafeID(c.RequestID) || !httpapi.ValidSafeID(c.SupportPersonID) || c.RequestedAt.IsZero() || !httpapi.ValidSafeID(c.CaseID) || !httpapi.ValidSafeID(c.OrderID) {
				return false
			}
		}
		for _, g := range p.Grants {
			if !validStoreSupportGrant(g) {
				return false
			}
		}
		return true
	})
}
func (i *Identity) GrantStoreSupportAccess(w http.ResponseWriter, r *http.Request, store int64) {
	w.Header().Set("Cache-Control", "no-store")
	s, ok := i.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "caseId", "supportPersonId", "requestId", "ttlSeconds", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	c, cok := httpapi.ParseStrictInt64(f["caseId"], 1, 9007199254740991)
	person, pok := httpapi.ParseStrictInt64(f["supportPersonId"], 1, 9007199254740991)
	key, kok := httpapi.ParseCanonicalUUID(f["requestId"])
	ttl, tok := httpapi.ParseStrictInt32(f["ttlSeconds"], 60, 14400)
	reason, rok := f["reason"].(string)
	if !cok || !pok || !kok || !tok || !rok || !validSupportReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := i.queries.GrantStoreSupport(r.Context(), queries.GrantStoreSupportParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, TargetStore: store, TargetCase: c, SupportPerson: person, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, TtlSeconds: ttl, Reason: reason})
	markStoreSupportFence(w, raw)
	writeStoreSupport(w, raw, err, func(g storeSupportGrant) bool {
		return validStoreSupportGrant(g) && g.CaseID == c && g.SupportPersonID == person && g.TTLSeconds == ttl && g.Reason == reason
	})
}
func (i *Identity) RevokeStoreSupportAccess(w http.ResponseWriter, r *http.Request, store, grant int64) {
	w.Header().Set("Cache-Control", "no-store")
	s, ok := i.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(grant) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedRevision", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, kok := httpapi.ParseCanonicalUUID(f["requestId"])
	revision, vok := httpapi.ParseStrictInt64(f["expectedRevision"], 1, 9007199254740991)
	reason, rok := f["reason"].(string)
	if !kok || !vok || !rok || !validSupportReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := i.queries.RevokeStoreSupport(r.Context(), queries.RevokeStoreSupportParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, TargetStore: store, GrantID: grant, Expected: revision, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Reason: reason})
	markStoreSupportFence(w, raw)
	writeStoreSupport(w, raw, err, func(g storeSupportGrant) bool {
		return validStoreSupportGrant(g) && g.ID == grant && g.State == "revoked"
	})
}
func (i *Identity) ReadStoreSupportAccess(w http.ResponseWriter, r *http.Request, caseID int64) {
	w.Header().Set("Cache-Control", "no-store")
	s, ok := i.RequireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(caseID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := i.queries.ReadStoreSupport(r.Context(), queries.ReadStoreSupportParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, TargetCase: caseID})
	writeStoreSupport(w, raw, err, func(p storeSupportProjection) bool {
		if p.CaseID != caseID || !httpapi.ValidSafeID(p.OrderID) || !httpapi.ValidSafeID(p.StoreID) || p.Status == "" || p.ExpiresAt.IsZero() || p.Items == nil {
			return false
		}
		for _, item := range p.Items {
			if !httpapi.ValidSafeID(item.ID) || !httpapi.ValidTextField(item.Name, 120) || !httpapi.ValidTextField(item.Unit, 40) || item.Quantity < 1 {
				return false
			}
		}
		return true
	})
}
